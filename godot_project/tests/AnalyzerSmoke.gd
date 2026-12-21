extends SceneTree

var main
var scope
var failed := false

func _initialize() -> void:
    run.call_deferred()

func check(ok: bool, message: String) -> void:
    if not ok:
        failed = true
        push_error("Analyzer: "+message)

func wait_for(test: Callable, message: String) -> void:
    var until := Time.get_ticks_msec()+6000
    while not test.call() and Time.get_ticks_msec()<until:
        await process_frame
    check(test.call(),message)

func run() -> void:
    main = load("res://Main.tscn").instantiate()
    root.add_child(main)
    current_scene = main
    await process_frame
    scope = main.ui.analyzer
    main._picked(main.PWM_FW)
    main._start()
    await wait_for(func(): return scope.latest>1550000,"PWM duration")
    var event := InputEventKey.new()
    event.keycode = KEY_F12
    event.pressed = true
    main._unhandled_key_input(event)
    check(scope.visible,"F12 open")
    await process_frame
    check(scope.size.x<=root.size.x and scope.size.y<=root.size.y and main.ui.root.size.x<=root.size.x,
        "layout %s %s %s"%[scope.size,root.size,main.ui.root.size])
    scope._freeze()
    var pa = scope.traces[0]
    var widths := {}
    for i in range(2,mini(pa.count,4096)):
        if pa.levels[i]==1 and pa.levels[i-2]==1:
            var period: int = pa.times[i]-pa.times[i-2]
            if period==1000:
                widths[pa.times[i-1]-pa.times[i-2]]=true
    check(widths.has(250) and widths.has(500) and widths.has(750),"pulse lengths")
    var stop: int = scope.latest
    await create_timer(0.05).timeout
    check(scope.latest==stop and scope.live_us>stop,"freeze while running")
    scope._arm()
    await wait_for(func(): return scope.held and scope.fired>=0,"rising trigger")
    check(scope.cursor_time(0)==scope.fired and scope.cursor_time(1)-scope.cursor_time(0)==2500,"cursors")
    var click := InputEventMouseButton.new()
    click.button_index = MOUSE_BUTTON_LEFT
    click.position = Vector2(scope.LEFT+scope.W*0.45,80)
    click.pressed = true
    scope.plot.gui_input.emit(click)
    click.pressed = false
    scope.plot.gui_input.emit(click)
    check(scope.cursor_time(0)-scope.fired==1000,"drag cursor")
    scope.cursors[0] = 0.25
    var previous: int = scope.end_us
    scope._pan(-1)
    check(scope.end_us==previous-2500,"pan")
    scope._pan(1)
    scope.hide()
    main._stop()
    main.desk.lesson_setup(2)
    main._start()
    await wait_for(func(): return scope.latest>30000 and pa.last()==1,"pull-up")
    scope.timebase.select(5)
    scope.timebase.item_selected.emit(5)
    scope.edge.select(1)
    scope._arm()
    main.desk.actuate(main.desk.parts.items.keys()[0],0,-1)
    await wait_for(func(): return scope.held,"falling trigger")
    var transitions := []
    for i in pa.count:
        if pa.times[i]>=scope.fired:
            transitions.append(pa.times[i]-scope.fired)
    check(transitions==[0,2500,5000,7500,10000],"bounce")
    var pc = scope.traces[45]
    var flips := 0
    for i in pc.count:
        if pc.times[i]>=scope.fired and pc.levels[i]==0:
            flips+=1
    check(flips==1,"debounced LED")
    main._open_debugger()
    await wait_for(func(): return main.debug_paused,"pause")
    var paused_at: int = scope.live_us
    await create_timer(0.08).timeout
    check(scope.live_us==paused_at,"pause time")
    main.debugger._detach()
    main.debugger.hide()
    scope.open()
    for i in 4:
        await process_frame
    if main.ui.lab.board and "--screens" in OS.get_cmdline_user_args():
        await RenderingServer.frame_post_draw
        root.get_texture().get_image().save_png(ProjectSettings.globalize_path("res://../.build-local/analyzer.png"))
    main._stop()
    if not failed:
        print("ANALYZER_PASS PWM=250,500,750 trigger cursors bounce=5 LED=1")
    quit(int(failed))
