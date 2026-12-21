extends SceneTree

func _initialize() -> void:
    run.call_deferred()

func run() -> void:
    var main = load("res://Main.tscn").instantiate()
    root.add_child(main)
    await process_frame
    main.ui.experiments.choose("Capture")
    assert(main.desk.circuit.net_id(24)==main.desk.circuit.net_id(30))
    main._start()
    var scope = main.ui.analyzer
    while not main.serial_text.contains("1000 us") or scope.traces[6].count<10:
        await process_frame
    var trace = scope.traces[6]
    var last: int = (trace.count-1)%scope.LIMIT
    var period: int = trace.times[last]-trace.times[posmod(last-2,scope.LIMIT)]
    assert(period==1000 and main.serial_text.contains(str(period)+" us"))
    main._open_debugger()
    while not main.debug_paused or main.session.command_pending():
        await process_frame
    var count: int = main.mcu.get_peripherals().TIM3_IRQ
    await create_timer(0.08).timeout
    assert(count==main.mcu.get_peripherals().TIM3_IRQ)
    main.debugger._detach()
    while count==main.mcu.get_peripherals().TIM3_IRQ:
        await process_frame
    if "--screens" in OS.get_cmdline_user_args():
        scope.open()
        for i in 6:
            await process_frame
        await RenderingServer.frame_post_draw
        root.get_texture().get_image().save_png(main.projects.compiler.root.path_join(".build-local/Capture%d.png"%root.size.x))
        scope.hide()
    main._stop()
    main.desk.circuit.unplug(30)
    main.desk.edited()
    main._start()
    await create_timer(0.3).timeout
    assert(main.booted and main.mcu.get_peripherals().TIM3_IRQ==0)
    main._stop()
    print("CAPTURE_PASS F12 period UART pause resume disconnect")
    quit()
