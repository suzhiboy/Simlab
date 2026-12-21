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
    var original: String = files.fingerprint()
    guide.offer()
    assert(guide.welcome.visible)
    await capture(main,"welcome")
    guide.welcome.get_cancel_button().pressed.emit()
    await process_frame
    assert(not guide.welcome.visible and not guide.visible and files.fingerprint()==original)
    var config := ConfigFile.new()
    assert(config.load(files.folder.path_join("preferences.cfg"))==OK and config.get_value("files","intro_seen"))
    guide.offer()
    assert(not guide.welcome.visible)
    ui.experiments.open()
    ui.experiments.tutorial.pressed.emit()
    await capture(main,"first-lab")
    assert(guide.visible and files.current=="" and files.modified and guide.step=="wire")
    var report = guide.report
    assert(report.started==1 and report.finished==0 and report.last=="wire")
    var target: String = files.target
    assert(target.ends_with("blink.simfw") and desk.leads.size()==3)
    guide.action.pressed.emit()
    await process_frame
    assert(desk.view.focused==guide.holes[0])
    var pair: Array = guide.holes.duplicate()
    for i in 4:
        await process_frame
    var mouse := InputEventMouseButton.new()
    mouse.button_index = MOUSE_BUTTON_LEFT
    mouse.pressed = true
    mouse.position = desk.lab.get_global_transform_with_canvas()*desk.view.screen(pair[0])
    root.push_input(mouse,true)
    assert(desk.circuit.origin()==pair[0])
    var motion := InputEventMouseMotion.new()
    motion.button_mask = MOUSE_BUTTON_MASK_LEFT
    motion.position = desk.lab.get_global_transform_with_canvas()*desk.view.screen(pair[1])
    root.push_input(motion,true)
    mouse.position = motion.position
    mouse.pressed = false
    root.push_input(mouse,true)
    assert(desk.leads.size()==4)
    guide.refresh()
    assert(guide.step=="edit")
    main._start()
    await process_frame
    guide.refresh()
    assert(guide.step=="stop")
    guide.action.pressed.emit()
    assert(not main.active)
    var power: Dictionary = desk.leads.values()[2]
    desk.circuit.cut(power.id)
    desk.view.refresh()
    guide.refresh()
    assert(guide.step=="wire" and guide.hint.text.contains("3.3"))
    guide.action.pressed.emit()
    await process_frame
    assert(desk.view.focused==guide.holes[0])
    assert(desk.circuit.connect_wire(power.a,power.b,0)=="ok")
    desk.view.refresh()
    guide.refresh()
    guide.action.pressed.emit()
    var editor = ui.code_editor
    assert(editor.path.ends_with("include/led.h"))
    var header: String = editor.path
    var good: String = editor.editor.text
    editor.editor.text = good+"\nint bad = ;"
    editor.compile_and_run()
    while files.compiler.job.is_started():
        await process_frame
    guide.refresh()
    assert(guide.step=="error" and not main.active)
    ui.show_scene()
    guide.action.pressed.emit()
    await process_frame
    assert(editor.visible and editor.path==header and editor.editor.get_caret_line()==good.count("\n")+1)
    editor.editor.text = good.replace("250u","100u")
    editor.compile_and_run()
    var end := Time.get_ticks_msec()+6000
    while Time.get_ticks_msec()<end and guide.step!="done":
        await process_frame
    assert(main.active and guide.step=="done" and guide.hint.text.contains("100"))
    guide.refresh()
    assert(report.finished==1 and report.last=="done")
    await capture(main,"first-success")
    assert(desk.view.guide_holes.is_empty())
    guide.action.pressed.emit()
    assert(ui.analyzer.visible and ui.analyzer.span==1000000 and ui.analyzer.selectors[0].selected==45)
    ui.analyzer.hide()
    main._stop()
    guide.refresh()
    report.open()
    assert(not report.package.disabled)
    report.package.pressed.emit()
    assert(files.preview.visible and not report.visible)
    files.preview.hide()
    editor.editor.text += "\n// unsaved"
    report.open()
    assert(report.package.disabled)
    report.hide()
    editor.editor.text = good.replace("250u","100u")
    guide.reset_button.pressed.emit()
    assert(files.prompt.visible)
    files.prompt.hide()
    files.prompt.canceled.emit()
    assert(guide.visible and files.target==target)
    guide.reset_button.pressed.emit()
    assert(files.prompt.visible)
    files.prompt.custom_action.emit("discard")
    await process_frame
    assert(files.target!=target and desk.leads.size()==3 and FileAccess.get_file_as_string(header).contains("100u"))
    ui.auto_wire.open()
    assert(ui.auto_wire.links.size()==1)
    ui.auto_wire.hide()
    ui.auto_wire.confirmed.emit()
    guide.refresh()
    assert(guide.step=="edit")
    guide.exit_button.pressed.emit()
    assert(not guide.visible and files.target and desk.leads.size()==4)
    assert(report.started==2 and report.finished==1 and report.last=="edit")
    ui.experiments.open()
    ui.experiments.feedback.pressed.emit()
    await process_frame
    assert(report.visible and "50%" in report.summary.text and report.package.disabled)
    report.blocked.select(1)
    report.blocked.item_selected.emit(1)
    assert("接线" in report.describe() and target not in report.describe())
    await capture(main,"Feedback")
    report.hide()
    files.blank()
    files.intro_seen = false
    guide.offer()
    guide.welcome.get_ok_button().pressed.emit()
    await process_frame
    assert(guide.visible and files.intro_seen and guide.step=="wire")
    files.blank()
    assert(not guide.visible and desk.view.guide_holes.is_empty())
    report.reload()
    assert(report.first=="done")
    assert(report.started==3 and report.finished==1 and report.last=="wire")
    report.clear_history()
    report.reload()
    assert(report.started==0 and report.finished==0 and report.last=="")
    print("FEEDBACK_PASS")
    print("FIRST_LAB_PASS")
    quit()
