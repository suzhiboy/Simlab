extends SceneTree

func _initialize() -> void:
    run.call_deferred()

func screenshot(main, label: String, viewport) -> void:
    if "--screens" in OS.get_cmdline_user_args():
        for i in 4:
            await process_frame
        await RenderingServer.frame_post_draw
        viewport.get_texture().get_image().save_png(main.projects.compiler.root.path_join(".build-local/%s%d.png"%[label,root.size.x]))

func firmware_faults(main) -> void:
    var files = main.projects
    var guide = main.ui.experiments
    var panel = main.ui.code_editor
    files.blank()
    guide.sources.Capture.pressed.emit()
    panel.open()
    var good: String = panel.editor.text
    for fault in ["irq","uart"]:
        panel.open()
        if fault=="irq":
            panel.editor.text = good.replace("R(IN+0x0c)=2;","R(IN+0x0c)=0;")
        else:
            panel.editor.text = good.replace("R(0x4001380c)=0x2008;","R(0x4001380c)=0;")
        assert(panel.editor.text!=good)
        files.request("run_build")
        while files.compiler.job.is_started():
            await process_frame
        assert(not files.compiler.error and main.active)
        while main.desk.parts.meter.now<10000:
            await process_frame
        main._sample()
        assert(guide.capture.pa6.text=="1000" and guide.capture.uart.text=="—")
        if fault=="irq":
            assert(guide.capture.irq.text=="0" and guide.hint.text.contains("TIM3 中断"))
        else:
            assert(guide.capture.irq.text.to_int()>0 and guide.hint.text.contains("F4"))
        main._stop()
    print("CAPTURE_GUIDE_PASS samples partial UART mismatch stopped disconnected IRQ disabled UART blocked")

func run() -> void:
    var main = load("res://Main.tscn").instantiate()
    root.add_child(main)
    await process_frame
    var guide = main.ui.experiments
    var scope = main.ui.analyzer
    scope.switcher.pressed.emit()
    scope.trigger_pin.select(3)
    guide.choose("Capture")
    assert(scope.waveform.visible and scope.trigger_pin.selected==0)
    assert(scope.selectors[0].selected==0 and scope.selectors[1].selected==6 and scope.selectors[3].selected!=6)
    assert(main.desk.circuit.net_id(24)==main.desk.circuit.net_id(30))
    main._start()
    while not main.serial_text.contains("1000 us") or scope.traces[6].count<10:
        await process_frame
    var trace = scope.traces[6]
    var last: int = (trace.count-1)%scope.LIMIT
    var period: int = trace.times[last]-trace.times[posmod(last-2,scope.LIMIT)]
    assert(period==1000 and main.serial_text.contains(str(period)+" us"))
    main._sample()
    assert(guide.hint.text.contains("一致"))
    assert(guide.capture.pa0.text=="1000" and guide.capture.pa6.text=="1000" and guide.capture.uart.text=="1000")
    main._uart_received("2000 us\r\n10".to_utf8_buffer())
    main._sample()
    assert(guide.capture.uart.text=="2000" and guide.hint.text.contains("不同"))
    main._uart_received("00 us\n".to_utf8_buffer())
    main._sample()
    assert(guide.capture.uart.text=="1000")
    await screenshot(main,"Capture",root)
    guide.heading.pressed.emit()
    assert(not guide.capture.visible)
    guide.heading.pressed.emit()
    assert(guide.capture.visible)
    scope.open()
    scope.measure.pressed.emit()
    assert(scope.held and scope.cursor_time(1)-scope.cursor_time(0)==1000 and scope.note.text.contains("25.0%"))
    await screenshot(main,"Period",scope)
    assert(scope.size.x<=root.size.x and scope.size.y<=root.size.y)
    scope.hide()
    main._open_debugger()
    while not main.debug_paused or main.session.command_pending():
        await process_frame
    var count: int = main.mcu.get_peripherals().TIM3_IRQ
    await create_timer(0.08).timeout
    assert(count==main.mcu.get_peripherals().TIM3_IRQ)
    assert(guide.hint.text.contains("暂停"))
    main.debugger._detach()
    while count==main.mcu.get_peripherals().TIM3_IRQ:
        await process_frame
    main._stop()
    assert(guide.heading.text.contains("上次测量"))
    main.desk.circuit.unplug(30)
    main.desk.edited()
    main._start()
    assert(guide.capture.uart.text=="—" and guide.capture.pa6.text=="—")
    while main.desk.parts.meter.now<10000:
        await process_frame
    main._sample()
    assert(main.booted and main.mcu.get_peripherals().TIM3_IRQ==0)
    assert(guide.capture.pa0.text=="1000" and guide.capture.pa6.text=="—" and guide.capture.irq.text=="0")
    assert(guide.hint.text.contains("跳线"))
    await screenshot(main,"CaptureOpen",root)
    assert(guide.panel.get_global_rect().position.x>=main.ui.lab.get_global_rect().position.x)
    main._stop()
    await firmware_faults(main)
    print("CAPTURE_PASS F12 period UART pause resume disconnect")
    quit()
