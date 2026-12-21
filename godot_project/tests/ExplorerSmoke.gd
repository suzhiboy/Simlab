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
    files.blank()
    assert(ui.explorer_items.is_empty() and ui.explorer_empty.visible)
    files.create_from_wizard(0,"Multi")
    await process_frame
    assert(ui.explorer_target.text=="blink.simfw" and ui.explorer_items.size()==3)
    assert(ui.explorer_items[1].text=="drivers/led.c" and ui.explorer_items[2].text=="include/led.h")
    var project: String = files.folder.path_join("Navigation.simlab")
    assert(files.save(project))
    assert(ui.explorer_project_caption.text=="Navigation")
    if DisplayServer.get_name()!="headless":
        await RenderingServer.frame_post_draw
        assert(ui.root.size.x<=root.size.x and ui.root.size.y<=root.size.y)
        if "--screens" in OS.get_cmdline_user_args():
            root.get_texture().get_image().save_png(files.compiler.root.path_join(".build-local/explorer.png"))
    ui.explorer_items[2].pressed.emit()
    await process_frame
    assert(editor.path.ends_with("include/led.h"))
    editor.editor.text += "\n// unsaved"
    editor.hide()
    ui._refresh_explorer()
    ui.explorer_items[0].pressed.emit()
    assert(editor.path.ends_with("main.c") and editor.is_dirty())
    ui.explorer_items[2].pressed.emit()
    editor.hide()
    files.request("close")
    assert(files.prompt.visible and editor.is_dirty())
    files.prompt.hide()
    files.prompt.canceled.emit()
    assert(editor.editor.text.ends_with("// unsaved"))
    files.request("close")
    files.prompt.custom_action.emit("discard")
    assert(ui.explorer_empty.visible and ui.explorer_items.is_empty() and not editor.is_dirty())
    files.create_from_wizard(0,"PC13")
    assert(ui.explorer_items.size()==1 and ui.explorer_target.text=="blink_uart.simfw")
    assert(files.open_path(project))
    assert(ui.explorer_items.size()==3 and not ui.explorer_empty.visible)
    var manifest: String = files.target
    var original := FileAccess.get_file_as_bytes(manifest)
    assert(main.mcu.write_atomic(manifest,'{"sources":["missing.c"]}'.to_utf8_buffer()))
    ui.explorer_items[1].pressed.emit()
    assert(editor.path.is_empty() and ui.explorer_items[0].disabled)
    editor.hide()
    assert(main.mcu.write_atomic(manifest,original))
    ui._refresh_explorer()
    assert(ui.explorer_items.size()==3)
    main._start()
    await create_timer(0.1).timeout
    assert(main.active and not main.debug_paused)
    for button in ui.activity_bar.find_children("*","Button",true,false):
        if button.tooltip_text=="调试":
            button.pressed.emit()
    for frame in 120:
        if main.debug_paused:
            break
        await process_frame
    assert(main.debug_paused and ui.run_button.text=="继续")
    ui.run_button.pressed.emit()
    for frame in 120:
        if not main.debug_paused:
            break
        await process_frame
    assert(main.active and not main.debug_paused)
    main._stop()
    await process_frame
    assert(main.debugger.visible and not ui.inspector.visible)
    main.debugger.hide()
    var key := InputEventKey.new()
    key.pressed = true
    key.keycode = KEY_F2
    main._unhandled_key_input(key)
    assert(ui.inspector.visible and not main.debugger.visible)
    ui.inspector.hide()
    key.keycode = KEY_F8
    main._unhandled_key_input(key)
    assert(main.debugger.visible)
    print("EXPLORER_PASS")
    quit()
