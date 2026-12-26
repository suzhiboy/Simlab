extends SceneTree

func _initialize() -> void:
    run.call_deferred()

func capture(main, name: String) -> void:
    for i in 5:
        await process_frame
    assert(main.ui.root.size.x<=root.get_visible_rect().size.x+1 and main.ui.root.size.y<=root.get_visible_rect().size.y+1)
    if "--screens" in OS.get_cmdline_user_args():
        await RenderingServer.frame_post_draw
        root.get_texture().get_image().save_png(main.projects.compiler.root.path_join(".build-local/"+name+".png"))

func run() -> void:
    var main = load("res://Main.tscn").instantiate()
    root.add_child(main)
    await process_frame
    var ui = main.ui
    var files = main.projects
    var desk = main.desk
    var guide = ui.first_lab
    guide.offer()
    assert(guide.welcome.visible and files.language=="zh")
    guide.welcome.custom_action.emit(&"language")
    assert(files.language=="en" and ui.run_button.tr("运行")=="Run")
    assert(ui.tr("未翻译")=="未翻译")
    guide.welcome.get_cancel_button().pressed.emit()
    var config := ConfigFile.new()
    assert(config.load(files.folder.path_join("preferences.cfg"))==OK)
    assert(config.get_value("files","language")=="en")
    ui.run_button.pressed.emit()
    while not main.blink:
        await process_frame
    await capture(main,"English"+str(root.size.x))
    assert(ui.stop_button.get_global_rect().end.x<=root.size.x)
    main._stop()
    ui.experiments.choose("Capture")
    main._start()
    while main.desk.parts.meter.now<10000 or not main.serial_text.contains("1000 us"):
        await process_frame
    main._sample()
    var hint = ui.experiments.hint
    assert(hint.tr(hint.text).contains("match"))
    var scope = ui.analyzer
    scope.open()
    scope.measure.pressed.emit()
    await process_frame
    assert(scope.note.text.contains("Duty") and scope.size.x<=root.size.x)
    scope.hide()
    main._stop()
    files.blank()
    guide.toggle_language()
    assert(ui.tr("运行")=="运行")
    main._start()
    while not main.blink:
        await process_frame
    main._stop()
    print("LANGUAGE_PASS")
    quit()
