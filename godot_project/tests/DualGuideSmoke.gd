extends SceneTree

func _initialize() -> void:
    run.call_deferred()

func run() -> void:
    var main = load("res://Main.tscn").instantiate()
    root.add_child(main)
    await process_frame
    var files = main.projects
    var ui = main.ui
    var desk = main.desk
    files.blank()
    files.request("source:key_dual")
    var guide = ui.library.guide
    var a: int = desk.parts.items.keys()[0]
    var b: int = desk.parts.items.keys()[1]
    var led: int = desk.parts.items.keys()[2]
    var button: int = desk.parts.items[a].first+1
    var cathode: int = desk.parts.items[led].first+1
    guide.refresh()
    assert(guide.step=="idle")
    desk.set_mode(false)
    desk.circuit.unplug(button)
    desk.edited()
    desk.record()
    desk.set_mode(true)
    main._start()
    while not main.driven or not main.high:
        await process_frame
    desk.actuate(a,0,KEY_A)
    await create_timer(0.25).timeout
    assert(guide.step=="contact" and not guide.complete)
    assert(ui.root.size.y<=root.size.y)
    if "--screens" in OS.get_cmdline_user_args():
        await RenderingServer.frame_post_draw
        root.get_texture().get_image().save_png(files.compiler.root.path_join(".build-local/Contact.png"))
    main._stop()
    desk.set_mode(false)
    desk.travel(-1)
    desk.circuit.unplug(cathode)
    desk.edited()
    desk.record()
    desk.set_mode(true)
    main._start()
    while not main.driven or not main.high:
        await process_frame
    desk.actuate(a,0,KEY_A)
    await create_timer(0.35).timeout
    assert(guide.step=="led" and not guide.complete)
    main._stop()
    desk.set_mode(false)
    desk.travel(-1)
    ui.library.dual_board.open()
    ui.library.dual_board.hide()
    ui.library.dual_board.confirmed.emit()
    assert(desk.parts.board_mount)
    var panel = ui.code_editor
    panel.open()
    var good: String = panel.editor.text
    for fault in ["irq","output","none"]:
        panel.open()
        if fault=="irq":
            panel.editor.text = good.replace("REG(0x40010400) = 3;","REG(0x40010400) = 2;")
        elif fault=="output":
            panel.editor.text = good.replace("GPIOC_BSRR = LED << 16;","GPIOC_BSRR = LED;")
        else:
            panel.editor.text = good
        desk.set_mode(true)
        files.request("run_build")
        while files.compiler.job.is_started():
            await process_frame
        assert(not files.compiler.error and main.active)
        ui.dock.select_page(-1)
        while not main.high or not main.driven:
            await process_frame
        await create_timer(0.15).timeout
        assert(guide.step=="ready" and not guide.complete)
        if fault=="irq":
            desk.actuate(b,0,KEY_B)
            await create_timer(0.2).timeout
            desk.release(KEY_B)
            assert(guide.stage==0 and not guide.complete)
            await create_timer(0.15).timeout
        desk.actuate(a,0,KEY_A)
        await create_timer(0.4).timeout
        desk.release(KEY_A)
        if fault!="none":
            assert(guide.step==fault and not guide.complete)
            main._stop()
            continue
        assert(guide.stage==1 and not guide.complete)
        main._open_debugger()
        while not main.debug_paused or main.debugger._waiting:
            await process_frame
        assert(guide.stage==1 and not guide.complete)
        main._start()
        while main.debug_paused:
            await process_frame
        main.debugger._detach()
        main.debugger.hide()
        desk.actuate(b,0,KEY_B)
        await create_timer(0.35).timeout
        desk.release(KEY_B)
        await create_timer(0.12).timeout
        assert(guide.complete and guide.step=="done" and desk.parts.state(led)==0)
        if "--screens" in OS.get_cmdline_user_args():
            await RenderingServer.frame_post_draw
            root.get_texture().get_image().save_png(files.compiler.root.path_join(".build-local/DualGuide.png"))
        main._stop()
        main._start()
        await create_timer(0.3).timeout
        assert(guide.stage==0 and not guide.complete)
        main._stop()
    print("DUAL_GUIDE_PASS")
    quit()
