extends SceneTree

var main
var desk
var parts
var failed := false

func _initialize() -> void:
    run.call_deferred()

func check(ok: bool, message: String) -> void:
    if not ok:
        failed = true
        push_error("PWM: "+message)

func wait_for(test: Callable, message: String) -> void:
    var end := Time.get_ticks_msec()+3500
    while not test.call() and Time.get_ticks_msec()<end:
        await process_frame
    check(test.call(),message)

func values(color: int, angle: int) -> bool:
    return parts.state(1)==color and parts.state(2)==angle

func send(command: String,color: int,angle: int) -> void:
    check(main.session.send_uart(command.to_utf8_buffer()),"send")
    await wait_for(func(): return values(color,angle),command)
    if desk.view:
        var arm = desk.view.models[2].arm
        await wait_for(func(): return desk.view.models[2].value==angle and absf(angle_difference(arm.rotation.y,deg_to_rad(angle-180)))<0.01,"angle "+command)
        await wait_for(func(): return desk.view.models[1].value==color and desk.view.models[1].lens.emission.is_equal_approx(Color.hex((color<<8)|255)),"lens "+command)
        await RenderingServer.frame_post_draw
        # Also inspect the rendered tip. A transform change alone doesn't refresh UPDATE_ONCE.
        var tip: Vector2 = desk.lab.camera.unproject_position(arm.to_global(Vector3(6,0.32,0)))
        var raster: Image = desk.lab.view.get_texture().get_image()
        var found := false
        for dx in range(-3,4):
            for dy in range(-3,4):
                var color_at_tip := raster.get_pixel(roundi(tip.x)+dx,roundi(tip.y)+dy)
                if color_at_tip.r>0.65 and color_at_tip.r>color_at_tip.b+0.15:
                    found = true
        check(found,"rendered servo tip "+command)

func run() -> void:
    main = load("res://Main.tscn").instantiate()
    root.add_child(main)
    current_scene = main
    await process_frame
    desk = main.desk
    parts = desk.parts
    var files = main.projects
    var path: String = files.folder+"/pwm.simlab"
    check(files.open_path("res://examples/PWM.simlab") and files.save(path) and files.open_path(path),"roundtrip")
    if failed:
        quit(1)
        return
    main._start()
    await wait_for(func(): return values(0x4080bf,90),"mix")
    for pin in 3:
        var ch = parts.meter.channels[pin]
        check(ch.period==1000 and ch.high==250*(pin+1),"RGB duty "+str(pin))
    var timer = main.ui.timing
    timer.select_timer(1)
    check(timer.measured.text.contains("50.00 Hz") and timer.measured.text.contains("1500 µs"),"F3")
    main.ui.analyzer._freeze()
    await send("r",0xff0000,0)
    await send("g",0x00ff00,90)
    await send("b",0x0000ff,180)
    await send("m",0x4080bf,90)
    if desk.view and "--screens" in OS.get_cmdline_user_args():
        await RenderingServer.frame_post_draw
        root.get_texture().get_image().save_png(ProjectSettings.globalize_path("res://../.build-local/pwm-devices.png"))
    main._open_debugger()
    await wait_for(func(): return main.debug_paused,"pause")
    var frozen: int = parts.meter.now
    await create_timer(0.08).timeout
    check(frozen==parts.meter.now and values(0x4080bf,90),"paused meters")
    main.debugger._detach()
    main.debugger.hide()
    main._stop()
    desk.circuit.unplug(40)
    desk.circuit.unplug(44)
    desk.edited()
    desk.record()
    main._picked("res://firmware/pwm_devices.bin")
    main._start()
    await wait_for(func(): return parts.meter.now>65000,"restart")
    check(values(0x0080bf,-1),"unplug signal")
    main._stop()
    desk.circuit.unplug(43)
    desk.circuit.unplug(46)
    desk.edited()
    main._start()
    await wait_for(func(): return parts.meter.now>65000,"power test")
    check(values(0,-2),"unplug power")
    main._stop()
    if not failed:
        print("PWM_DEVICE_PASS colors=4 angles=0,90,180 measured pause disconnect ELF BIN")
    quit(int(failed))
