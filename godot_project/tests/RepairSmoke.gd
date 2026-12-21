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
    var template = files.compiler.root.path_join("examples/pc13/drivers/led.c")
    var original = FileAccess.get_sha256(template)
    ui.experiments.open()
    ui.experiments.repair.pressed.emit()
    var guide = ui.first_lab
    assert(guide.visible and guide.step=="wrong")
    assert(guide.report.started==0)
    var old = files.target
    guide.reset_button.pressed.emit()
    files.prompt.custom_action.emit("discard")
    await process_frame
    assert(files.target!=old and guide.step=="wrong")
    var id = guide.fault_wire
    guide.action.pressed.emit()
    assert(desk.view.selected_wire==id)
    var key := InputEventKey.new()
    key.keycode = KEY_DELETE
    key.pressed = true
    root.push_input(key)
    await process_frame
    assert(not desk.leads.has(id))
    guide.refresh()
    assert(guide.step=="wire")
    ui.auto_wire.open()
    ui.auto_wire.hide()
    ui.auto_wire.confirmed.emit()
    guide.refresh()
    assert(guide.step=="inspect")
    guide.action.pressed.emit()
    while files.compiler.job.is_started() or not main.booted or not desk.logic.size():
        await process_frame
    guide.refresh()
    assert(guide.step=="config")
    desk.view.select([4])
    ui.pin_trace.refresh()
    assert("未配置输出" in ui.pin_trace.result.text)
    if "--screens" in OS.get_cmdline_user_args():
        await process_frame
        await RenderingServer.frame_post_draw
        root.get_texture().get_image().save_png(files.compiler.root.path_join(".build-local/Repair.png"))
    guide.action.pressed.emit()
    var panel = ui.code_editor
    assert(panel.path.ends_with("drivers/led.c") and not main.active)
    panel.editor.text = panel.editor.text.replace("4u << 20","2u << 20")
    panel.compile_and_run()
    while files.compiler.job.is_started() or not main.blink or ui.scope.count<5:
        await process_frame
    guide.refresh()
    assert(guide.step=="done" and FileAccess.get_sha256(template)==original)
    guide.exit_button.pressed.emit()
    assert(not guide.visible and main.active)
    main._stop()
    print("REPAIR_PASS")
    quit()
