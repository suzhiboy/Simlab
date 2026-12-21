extends SceneTree

func _initialize() -> void:
    run.call_deferred()

func run() -> void:
    var main = load("res://Main.tscn").instantiate()
    root.add_child(main)
    await process_frame
    var files = main.projects
    var panel = main.ui.code_editor
    files.create_from_wizard(0,"Multi")
    panel.open()
    var bar = panel.debug_bar
    var code: CodeEdit = panel.editor
    var base: String = files.target.get_base_dir()
    var config: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(files.target))
    config.sources.append("led.c")
    assert(main.mcu.write_atomic(base.path_join("led.c"),"int unrelated(void){return 1;}".to_utf8_buffer()))
    assert(main.mcu.write_atomic(files.target,JSON.stringify(config).to_utf8_buffer()))
    panel._load_target()
    var debug = main.debugger
    panel._choose_file(1)
    code = panel.editor
    await process_frame
    code.grab_focus()
    code.set_caret_line(11)
    var key := InputEventKey.new()
    key.keycode = KEY_F9
    key.pressed = true
    var prior = debug._breakpoints.duplicate()
    root.push_input(key)

    assert(bar.pending.size()==1 and debug._breakpoints==prior)
    panel.compile_and_run(false)
    while files.compiler.job.is_started():
        await process_frame
    assert(bar.pending.is_empty() and debug._breakpoints.size()==1 and code.is_line_breakpointed(11))
    panel._choose_file(2)
    assert(bar.relative_file()=="led.c" and panel.editor.get_breakpointed_lines().is_empty())
    panel._choose_file(1)
    debug._choose_source(1)
    debug._toggle_line(11)
    assert(not code.is_line_breakpointed(11))
    files.compiler.report.hide()
    code.set_caret_line(11)
    code.center_viewport_to_caret()
    await process_frame
    await process_frame
    var mouse := InputEventMouseButton.new()
    mouse.button_index = MOUSE_BUTTON_LEFT
    mouse.position = code.global_position+Vector2(10,code.get_pos_at_line_column(11,0).y-4)
    mouse.pressed = true
    root.push_input(mouse)
    mouse.pressed = false
    root.push_input(mouse)
    await process_frame
    assert(debug._source.is_line_breakpointed(11))
    code.gutter_clicked.emit(0,0)
    assert(debug._breakpoints.size()==1 and "无法绑定" in panel.status.text)
    if "--screens" in OS.get_cmdline_user_args():
        await RenderingServer.frame_post_draw
        root.get_texture().get_image().save_png(files.compiler.root.path_join(".build-local/Points.png"))
    main._start()
    while not main.debug_paused or debug._waiting:
        await process_frame
    main._start()
    while not main.debug_paused or debug._waiting:
        await process_frame
    assert(debug._breakpoints.has(debug._pc))
    main._stop()
    panel.open()
    code.text = "\n"+code.text
    panel.compile_and_run(false)
    while files.compiler.job.is_started():
        await process_frame
    assert(debug._breakpoints.is_empty() and not code.get_breakpointed_lines().size())
    print("POINTS_PASS")
    quit()
