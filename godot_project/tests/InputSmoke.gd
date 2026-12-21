extends SceneTree

var main
var lab
var desk
var parts
var errors := 0
var file := "user://input-%d.simlab" % OS.get_process_id()

func _initialize() -> void:
    run.call_deferred()

func check(ok: bool,label: String) -> void:
    if not ok:
        push_error("Input failure "+label)
        errors += 1

func wait_for(condition: Callable,label: String) -> void:
    var until := Time.get_ticks_msec()+2400
    while not condition.call() and Time.get_ticks_msec()<until:
        await process_frame
    check(condition.call(),label)

func led(on: bool) -> void:
    await wait_for(func(): return main.driven and main.high!=on and parts.state(parts.items.keys()[2])==int(on),"PC13 "+str(on))

func mouse(p: Dictionary,down: bool,x := 0.0) -> void:
    var event := InputEventMouseButton.new()
    event.button_index = 1
    event.pressed = down
    event.button_mask = 1 if down else 0
    event.position = lab.get_global_transform_with_canvas()*lab._project(Vector3(p.pos.x+x,-4.65,p.pos.y+1))
    root.push_input(event,true)
    await process_frame

func key(code: Key,down: bool) -> void:
    var event := InputEventKey.new()
    event.keycode = code
    event.pressed = down
    root.push_input(event,true)
    await process_frame

func capture(name: String) -> void:
    if "--screens" in OS.get_cmdline_user_args():
        for i in 4:
            await process_frame
        await RenderingServer.frame_post_draw
        root.get_texture().get_image().save_png(ProjectSettings.globalize_path("res://../.build-local/"+name+".png"))

func run() -> void:
    main = load("res://Main.tscn").instantiate()
    root.add_child(main)
    current_scene = main
    lab = main.ui.lab
    desk = main.desk
    parts = lab.parts
    if lab.board:
        main.ui.toggle_wiring()
        for i in 5:
            await process_frame
    desk.lesson_setup(0)
    main._start()
    await led(false)
    var a: Dictionary = parts.items.values()[0]
    var b: Dictionary = parts.items.values()[1]
    if lab.board:
        await mouse(a,true)
        await led(true)
        await wait_for(func(): return main.ui.registers.get("GPIOA_IDR",3)&3==2,"PA0 IDR")
        await capture("gpio")
        check(lab.wiring.models[a.id].controls[0].position.y<2,"press travel")
        await mouse(a,false)
        await led(false)
        await process_frame
        check(lab.wiring.models[a.id].controls[0].position.y>2,"spring")
        await key(KEY_A,true)
        await key(KEY_B,true)
        await wait_for(func(): return main.ui.registers.get("GPIOA_IDR",3)&3==0,"two inputs")
        await key(KEY_A,false)
        await led(true)
        root.focus_exited.emit()
        await led(false)
        check(not b.bits,"focus release")
        await key(KEY_B,false)
    for i in 3:
        desk.actuate(a.id,0,-1)
        await led(true)
        desk.release(-1)
        await led(false)
    desk.actuate(b.id,0,66)
    await led(true)
    await create_timer(0.13).timeout
    check(not main.high,"held")
    main._open_debugger()
    await wait_for(func(): return main.debug_paused,"pause")
    desk.release_all()
    var snapshot: Dictionary = main.mcu.get_peripherals()
    await create_timer(0.08).timeout
    check(main.mcu.get_peripherals()==snapshot and not main.high,"freeze")
    main.debugger._detach()
    await led(false)
    main._stop()
    desk.set_mode(false)
    var original: Dictionary = desk.snapshot()
    check(desk.save_project(file),"save")
    parts.remove([a.id])
    desk.travel(-1)
    check(desk.snapshot()==original,"undo")
    desk.travel(1)
    check(not parts.items.has(a.id),"redo")
    check(desk.load_project(file) and desk.snapshot()==original,"restore")
    var bad := FileAccess.open(file,FileAccess.WRITE)
    bad.store_string('{"version":1,"parts":[[]],"firmware":"res://firmware/key_led.elf"}')
    bad.close()
    check(not desk.load_project(file) and desk.snapshot()==original,"invalid load")
    DirAccess.remove_absolute(ProjectSettings.globalize_path(file))
    var dip: int = parts.add("dip",Vector2(-20,-20))
    var latch: int = parts.add("switch",Vector2(5,-20))
    var level: int = parts.add("level",Vector2(25,-20))
    desk.connect_pads(parts.items[dip],[38,24,25])
    desk.connect_pads(parts.items[latch],[38,24])
    desk.connect_pads(parts.items[level],[27])
    parts.items[latch].pull = 2
    parts.changed.emit()
    if lab.board:
        lab.wiring.select([a.id])
        await capture("gpio-edit")
    desk.set_mode(true)
    main._start()
    await led(false)
    if lab.board:
        await mouse(parts.items[dip],true,4)
        await mouse(parts.items[dip],false,4)
    else:
        desk.actuate(dip,1,-1)
    await led(true)
    check(parts.items[dip].bits==2,"second DIP")
    desk.actuate(dip,1,-1)
    await led(false)
    desk.actuate(latch,0,-1)
    await led(true)
    desk.actuate(level,0,-1)
    await wait_for(func(): return main.mcu.get_peripherals().gpio_logic[3]==1,"level high")
    main._stop()
    main._start()
    await led(true)
    desk.actuate(latch,0,-1)
    await led(false)
    main._stop()
    var second: int = parts.add("level",Vector2(40,-20))
    desk.connect_pads(parts.items[second],[27])
    main._start()
    await wait_for(func(): return main.ui.registers.has("gpio_logic") and main.ui.registers.gpio_logic[3]==-2,"conflict")
    main._stop()
    desk.lesson_setup(1)
    main._start()
    await wait_for(func(): return main.ui.scope.last_interval>=499990,"slow")
    desk.actuate(parts.items.keys()[0],0,-1)
    await wait_for(func(): return abs(main.ui.scope.last_interval-100000)<10,"fast")
    main._stop()
    desk.lesson_setup(2)
    main._start()
    await led(false)
    var button: int = parts.items.keys()[0]
    desk.actuate(button,0,-1)
    await led(true)
    desk.release(-1)
    await create_timer(0.15).timeout
    check(not main.high,"debounced hold")
    desk.actuate(button,0,-1)
    await led(false)
    main._stop()
    if not errors:
        if lab.board:
            print("INPUT_3D_PASS mouse spring keyboard focus multi DIP")
        print("INPUT_PASS IDR PC13 pause conflict latch debounce rate save undo redo")
    quit(errors)
