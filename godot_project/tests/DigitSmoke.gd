extends SceneTree

var main
var desk
var failed := false

func _initialize() -> void:
    run.call_deferred()

func check(ok: bool, message: String) -> void:
    if not ok:
        failed = true
        push_error("Digit: "+message)

func show_digit(number: int, expected: int) -> void:
    var panel = main.ui.terminal
    panel.open()
    panel.draft.text = str(number)
    panel.submit()
    panel.hide()
    var end := Time.get_ticks_msec()+2000
    while Time.get_ticks_msec()<end and (not main.serial_text.ends_with("\n"+str(number)+"\n") or desk.parts.state(1)!=expected):
        await process_frame
    check(desk.parts.state(1)==expected and panel.queued>0 and main.serial_text.ends_with(str(number)+"\n"),"GPIO for "+str(number))
    check(not main.serial_text.ends_with("DIGIT 0\n"),"firmware echo")
    if desk.view:
        await process_frame
        for i in 7:
            var segment = desk.view.models[1].segments[i]
            check((segment.emission_energy_multiplier>0)==bool(expected&(1<<i)),"segment "+str(i))

func start() -> void:
    main._start()
    var end := Time.get_ticks_msec()+3000
    while not main.serial_text.contains("DIGIT 0") and Time.get_ticks_msec()<end:
        await process_frame
    check(main.serial_text.contains("DIGIT 0"),"start")

func debug_key(code: Key) -> void:
    var event := InputEventKey.new()
    event.pressed = true
    event.keycode = code
    main.debugger.window_input.emit(event)

func wait_debug(paused: bool) -> void:
    var limit := Time.get_ticks_msec()+3000
    while (main.debug_paused!=paused or main.session.command_pending()) and Time.get_ticks_msec()<limit:
        await process_frame
    check(main.debug_paused==paused and not main.session.command_pending(),"debug transition")

func debug_segments() -> void:
    # Start with 9. Sending 8 turns on segment e (PA4) after the ODR store.
    main._open_debugger()
    await wait_debug(true)
    var debug = main.debugger
    for i in debug._source.get_line_count():
        if debug._source.get_line(i).contains("GPIOA_ODR = digits[input"):
            debug._source.set_caret_line(i)
            debug_key(KEY_F9)
            break
    check(debug._breakpoints.size()==1,"digit source mapping")
    debug_key(KEY_F5)
    await wait_debug(false)
    var scope = main.ui.analyzer
    scope.selectors[0].select(4)
    scope._arm()
    var panel = main.ui.terminal
    panel.open()
    panel.draft.text = "8"
    panel.submit()
    panel.hide()
    await wait_debug(true)
    check(debug._breakpoints.has(debug._pc) and desk.parts.state(1)==111,"pre-store 9")
    debug_key(KEY_F5)
    var end := Time.get_ticks_msec()+4000
    while (not scope.held or desk.parts.state(1)!=127) and Time.get_ticks_msec()<end:
        await process_frame
    check(scope.fired>=0 and scope.held and scope.traces[4].last()==1 and desk.parts.state(1)==127,"PA4 trigger and 8")
    debug._detach()
    debug.hide()

func run() -> void:
    main = load("res://Main.tscn").instantiate()
    root.add_child(main)
    current_scene = main
    desk = main.desk
    await process_frame
    var files = main.projects
    check(files.open_path("res://examples/Digit.simlab"),"example "+files.store.error)
    if failed:
        quit(1)
        return
    var path: String = files.folder+"/digit.simlab"
    check(files.save(path) and files.open_path(path) and desk.leads.size()==8,"roundtrip")
    await start()
    var masks := [63,6,91,79,102,109,125,7,127,111]
    for i in 10:
        await show_digit(i,masks[i])
        if failed:
            quit(1)
            return
        if i==8 and desk.view and "--screens" in OS.get_cmdline_user_args():
            await RenderingServer.frame_post_draw
            root.get_texture().get_image().save_png(ProjectSettings.globalize_path("res://../.build-local/digit.png"))
    await debug_segments()
    main._stop()
    desk.circuit.unplug(46)
    desk.edited()
    desk.record()
    await start()
    await show_digit(8,63)
    main._stop()
    desk.travel(-1)
    main._picked("res://firmware/uart_digit.bin")
    await start()
    await show_digit(8,127)
    main._stop()
    desk.circuit.unplug(47)
    desk.edited()
    await start()
    await show_digit(8,0)
    main._stop()
    if not failed:
        print("DIGIT_PASS 0-9 missing-g undo ground ELF BIN breakpoint PA4 trigger")
    quit(int(failed))
