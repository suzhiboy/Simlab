extends SceneTree

func _initialize() -> void:
    run.call_deferred()

func run() -> void:
    var main = load("res://Main.tscn").instantiate()
    root.add_child(main)
    await process_frame
    var panel = main.ui.timing
    main.ui.experiments.choose("Capture")
    main.desk.circuit.unplug(30)
    main.desk.edited()
    panel.output.select(panel.PINS.find(6))
    panel.period.value = 2000
    panel.duty.value = 35
    panel.enabled.button_pressed = true
    var files = main.projects
    var path: String = files.folder+"/wave.simlab"
    assert(files.save(path))
    files.blank()
    assert(not panel.enabled.button_pressed)
    assert(files.open_path(path) and panel.enabled.button_pressed)
    var bad: Dictionary = files.store.read_json(path)
    bad.layout.generator[2] = 0
    assert(files.store.decode(bad,path).is_empty())
    main._start()
    while not main.serial_text.contains("2000 us"):
        await process_frame
    panel.select_timer(1)
    panel.open()
    for i in 6:
        await process_frame
    var channel = main.desk.parts.meter.channels[6]
    assert(channel.period==2000 and channel.high==700)
    var guide = main.ui.experiments
    main._sample()
    assert(guide.capture.pa0.text=="1000" and guide.capture.pa6.text=="2000" and guide.capture.uart.text=="2000")
    assert(guide.hint.text.contains("信号源") and guide.hint.text.contains("一致"))
    assert(panel.output.disabled and panel.views[6].count>1)
    assert(panel.size.y<=root.size.y)
    if "--screens" in OS.get_cmdline_user_args():
        await RenderingServer.frame_post_draw
        panel.get_texture().get_image().save_png(files.compiler.root.path_join(".build-local/Generator%d.png"%root.size.x))
    panel.hide()
    main._stop()
    panel.period.value = 70000
    main._start()
    while not main.serial_text.contains("4464 us"):
        await process_frame
    main._sample()
    assert(guide.capture.pa6.text=="70000" and guide.hint.text.contains("回绕"))
    main._stop()
    panel.duty.value = 100
    main._start()
    while main.desk.parts.meter.now<5000:
        await process_frame
    main._sample()
    assert(guide.hint.text.contains("恒定") and guide.capture.pa6.text=="—")
    main._stop()
    print("GENERATOR_PASS 500Hz 35% PA6 TIM3 IRQ")
    quit()
