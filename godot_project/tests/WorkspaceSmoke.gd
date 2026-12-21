extends SceneTree

func _initialize() -> void:
    _run.call_deferred()

func _run() -> void:
    var main = load("res://Main.tscn").instantiate()
    root.add_child(main)
    await process_frame
    var ui = main.ui
    var files = main.projects
    var editor = ui.code_editor
    var code: CodeEdit = editor.editor
    var dock = ui.dock
    files.create_from_wizard(0,"Multi")
    ui.source_tab.pressed.emit()
    await process_frame
    assert(code.has_focus() and not ui.lab.is_visible_in_tree())
    var original := code.text
    code.text += "\n// keep buffer"
    ui.scene_tab.pressed.emit()
    assert(ui.lab.is_visible_in_tree() and not code.has_focus())
    ui.source_tab.pressed.emit()
    assert(code.text.ends_with("keep buffer") and editor.is_dirty())
    code.text = original
    ui.explorer_items[1].pressed.emit()
    code = editor.editor
    var driver: String = editor.path
    var good := code.text
    code.text = "\n\nint broken = ;\n"+good
    ui.side_button.pressed.emit()
    assert(not ui.explorer.visible)
    ui.side_button.pressed.emit()
    assert(ui.explorer.visible)
    code.grab_focus()
    var key := InputEventKey.new()
    key.ctrl_pressed = true
    key.keycode = KEY_B
    key.pressed = true
    root.push_input(key)
    assert(files.compiler.job.is_started() and not editor.is_dirty())
    while files.compiler.job.is_started():
        await process_frame
    assert(files.compiler.error and not files.compiler.report.visible)
    assert(dock.problems.is_visible_in_tree() and dock.problems.item_count>0)
    ui.explorer_items[0].pressed.emit()
    assert(editor.path!=driver)
    await process_frame
    var click := InputEventMouseButton.new()
    click.position = dock.problems.global_position+Vector2(25,10)
    click.button_index = MOUSE_BUTTON_LEFT
    click.pressed = true
    root.push_input(click,true)
    click.pressed = false
    root.push_input(click,true)
    await process_frame
    assert(editor.path==driver and code.get_caret_line()==2 and code.has_focus())
    await RenderingServer.frame_post_draw
    assert(ui.root.size.x<=root.get_visible_rect().size.x+1 and ui.root.size.y<=root.get_visible_rect().size.y+1)
    assert(code.get_global_rect().end.y<=dock.get_global_rect().position.y)
    if "--screens" in OS.get_cmdline_user_args():
        root.get_texture().get_image().save_png(files.compiler.root.path_join(".build-local/workspace%d.png"%root.size.x))
    code.text = good
    key.shift_pressed = true
    root.push_input(key)
    assert(files.compiler.job.is_started())
    while files.compiler.job.is_started():
        await process_frame
    assert(main.active and ui.lab.is_visible_in_tree() and dock.problems.item_count==0)
    assert(dock.output.text.contains(".elf"))
    dock.select_page(2)
    main._clear()
    main._uart_received("UART test".to_utf8_buffer())
    assert(dock.serial.text.contains("UART test"))
    await process_frame
    assert(dock.serial.is_visible_in_tree() and dock.serial.text==main.serial_text)
    await RenderingServer.frame_post_draw
    assert(ui.root.size.x<=root.get_visible_rect().size.x+1 and ui.root.size.y<=root.get_visible_rect().size.y+1)
    assert(ui.lab.get_global_rect().end.y<=dock.get_global_rect().position.y)
    main._stop()
    dock.select_page(2)
    assert(not dock.pages.visible)
    files.blank()
    assert(not dock.target and not dock.problems.item_count)
    ui.monitor_button.pressed.emit()
    assert(not ui.sidebar.visible)
    ui.monitor_button.pressed.emit()
    assert(ui.sidebar.visible)
    files.create_from_wizard(0,"PC13")
    editor.open()
    code = editor.editor
    code.text = "#warning workspace_test\n"+code.text
    editor.compile_and_run(false)
    while files.compiler.job.is_started():
        await process_frame
    assert(not files.compiler.error and dock.output.text.contains("workspace_test") and dock.problems.item_count>0)
    files.blank()
    assert(not dock.problems.item_count and not dock.pages.visible)
    print("WORKSPACE_PASS")
    quit()
