extends SceneTree

func _initialize() -> void:
    _run.call_deferred()

func _run() -> void:
    var packed := load("res://Main.tscn") as PackedScene
    if packed == null:
        push_error("main scene missing")
        quit(2)
        return
    var main: Node = packed.instantiate()
    root.add_child(main)
    await process_frame
    var editor = main.ui.code_editor
    if not editor is PanelContainer or editor.find_children("*", "CodeEdit", true, false).is_empty():
        push_error("code editor panel missing")
        quit(2)
        return
    var source: String = main.projects.folder + "/editor_test.c"
    var original: String = FileAccess.get_file_as_string("res://firmware/source/blink_uart.c")
    main.mcu.write_atomic(source, original.to_utf8_buffer())
    main.projects.target = source
    editor.open()
    await process_frame
    var code: CodeEdit = editor.find_children("*", "CodeEdit", true, false)[0]
    if code == null or code.text.is_empty() or not code.editable:
        push_error("source was not loaded into editable view")
        quit(2)
        return
    code.text += "\n/* edited in SimLab */\n"
    main.projects.check_changes()
    if not main.projects.modified:
        push_error("editor change was not tracked")
        quit(2)
        return
    code.grab_focus()
    await process_frame
    var shortcut := InputEventKey.new()
    shortcut.pressed = true
    shortcut.ctrl_pressed = true
    shortcut.keycode = KEY_S
    root.push_input(shortcut)
    if editor.is_dirty() or FileAccess.get_file_as_string(source).find("edited in SimLab") < 0:
        push_error("source was not saved")
        quit(2)
        return
    editor.compile_and_run()
    var deadline := Time.get_ticks_msec() + 90000
    while not main.active and Time.get_ticks_msec() < deadline:
        await process_frame
    if not main.active:
        push_error("compiled source did not start")
        quit(2)
        return
    main._stop()
    var files = main.projects
    var compiler = files.compiler
    var button: Button = main.ui.build_run_button
    files.create_from_wizard(0,"Multi")
    editor.open()
    await process_frame
    assert(editor.file_picker.item_count==3 and button.is_visible_in_tree())
    assert(button.get_global_rect().end.x <= root.size.x or DisplayServer.get_name()=="headless")
    if DisplayServer.get_name()!="headless" and "--screens" in OS.get_cmdline_user_args():
        editor.hide()
        await RenderingServer.frame_post_draw
        root.get_texture().get_image().save_png(compiler.root.path_join(".build-local/build-run.png"))
        editor.open()
    editor._choose_file(2)
    code = editor.editor
    assert(editor.path.ends_with("include/led.h"))
    code.text = code.text.replace("250u","100u")
    editor._choose_file(0)
    assert(editor.is_dirty() and editor.file_picker.selected==0 and editor.path.ends_with("main.c"))
    editor.hide()
    editor.open()
    assert(editor.is_dirty())
    editor.hide()
    button.pressed.emit()
    assert(compiler.job.is_started() and button.disabled)
    while compiler.job.is_started():
        await process_frame
    assert(main.active and main.debugger._sources["include/led.h"].contains("100u"))
    var trace = main.ui.analyzer.traces[45]
    while trace.count<5:
        await process_frame
    assert(abs(trace.times[4]-trace.times[3]-100000)<=1)
    main._stop()
    var good: String = main.fw_path
    editor.open()
    editor.editor.text = "int broken = ;"
    editor.build_button.pressed.emit()
    while compiler.job.is_started():
        await process_frame
    assert(compiler.error and not main.active and main.fw_path==good)
    compiler.report.hide()
    files.create_from_wizard(0,"PC13")
    button.pressed.emit()
    assert(compiler.job.is_started())
    files.blank()
    while compiler.job.is_started():
        await process_frame
    assert(not main.active and not files.target and not compiler.error)
    compiler.report.hide()
    files.create_from_wizard(0,"")
    assert(files.target.ends_with("main.c"))
    files.request("build")
    while compiler.job.is_started():
        await process_frame
    assert(not main.active and not compiler.error and main.fw_path.ends_with("main.elf"))
    for template in ["GPIO","Digit","Weather"]:
        files.create_from_wizard(0,template)
        assert(files.target.ends_with(".simfw"))
        files.request("build")
        while compiler.job.is_started():
            await process_frame
        assert(not compiler.error and not main.active)
    print("CODE_EDITOR_PASS save run multi=100ms error stale build-only")
    quit(0)
