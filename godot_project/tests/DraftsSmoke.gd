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
    var base: String = files.target.get_base_dir()
    var config: Dictionary = files.store.read_json(files.target)
    config.sources.append("led.c")
    var duplicate := base.path_join("led.c")
    assert(main.mcu.write_atomic(duplicate,("// local\n".repeat(100)+"int local;\n").to_utf8_buffer()))
    assert(main.mcu.write_atomic(files.target,JSON.stringify(config).to_utf8_buffer()))
    main.ui._refresh_explorer()
    panel.open()
    panel._choose_file(1)
    var driver: String = panel.path
    var before := FileAccess.get_sha256(driver)
    panel.editor.insert_text_at_caret("// driver\n")
    panel._choose_file(2)
    assert(panel.path==duplicate)
    var second: CodeEdit = panel.editor
    second.set_caret_line(60)
    second.insert_text_at_caret("// draft")
    await process_frame
    second.scroll_vertical = 50
    var scroll := second.scroll_vertical
    panel._choose_file(3)
    var header: String = panel.path
    var good := FileAccess.get_file_as_bytes(header)
    panel.editor.insert_text_at_caret("// header\n")
    panel._choose_file(2)
    await process_frame
    assert(panel.editor==second and second.get_caret_line()==60 and second.scroll_vertical==scroll and scroll>0)
    second.undo()
    assert(not second.text.contains("draft") and panel.is_dirty())
    second.redo()
    assert(second.text.contains("draft"))
    panel.close_file()
    assert(panel.close_prompt.visible)
    panel.close_prompt.hide()
    panel.close_prompt.canceled.emit()
    assert(panel.editor==second and second.text.contains("draft"))
    if "--screens" in OS.get_cmdline_user_args():
        await RenderingServer.frame_post_draw
        root.get_texture().get_image().save_png(files.compiler.root.path_join(".build-local/Drafts.png"))
    assert(main.mcu.write_atomic(header,"// external".to_utf8_buffer()))
    files.request("run_build")
    assert(not files.compiler.job.is_started() and panel.is_dirty())
    assert(FileAccess.get_sha256(driver)==before and FileAccess.get_file_as_string(header)=="// external")
    assert(main.mcu.write_atomic(header,good))
    files.request("build")
    while files.compiler.job.is_started():
        await process_frame
    assert(not files.compiler.error and not panel.is_dirty())
    files.compiler.report.hide()
    assert(main.debugger._sources["led.c"].contains("draft"))
    assert(main.debugger._sources["drivers/led.c"].begins_with("// driver"))
    assert(main.debugger._sources["include/led.h"].begins_with("// header"))
    panel.close_file()
    assert(not panel.buffers.has(header))
    panel.editor.insert_text_at_caret("// discard")
    panel.close_file()
    panel.close_prompt.custom_action.emit("discard")
    assert(not panel.is_dirty())
    panel.editor.insert_text_at_caret("// save")
    var saved: String = panel.path
    panel.close_file()
    panel.close_prompt.hide()
    panel.close_prompt.confirmed.emit()
    assert(FileAccess.get_file_as_string(saved).contains("// save") and not panel.buffers.has(saved))
    panel.close_file()
    assert(not panel.visible and panel.buffers.is_empty())
    files.blank()
    assert(panel.buffers.is_empty())
    print("DRAFTS_PASS duplicate names undo scroll save conflict build close")
    quit()
