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
    assert(bar.refresh()=="未构建")
    panel.compile_and_run(false)
    while files.compiler.job.is_started():
        await process_frame
    assert(bar.refresh()=="源码一致")
    var old = main.fw_path
    for file in [panel.file_picker.get_item_metadata(2), files.target]:
        var original := FileAccess.get_file_as_string(file)
        var modified := original.replace("TICKS_PER_MS","OTHER") if file==files.target else original+"\n"
        assert(original!=modified and main.mcu.write_atomic(file,modified.to_utf8_buffer()))
        assert(bar.refresh()=="已修改")
        assert(main.mcu.write_atomic(file,original.to_utf8_buffer()))
    code.text += "\nerror"
    assert(bar.refresh()=="未保存")
    bar.show_snapshot()
    assert(bar.snapshot.visible and not bar.snapshot.editable)
    bar.return_to_source()
    assert(panel.is_dirty())
    panel.compile_and_run(false)
    while files.compiler.job.is_started():
        await process_frame
    assert(main.fw_path==old and bar.refresh()=="已修改" and "编译失败" in bar.version.text)
    files.compiler.report.hide()
    await process_frame
    if "--screens" in OS.get_cmdline_user_args():
        await RenderingServer.frame_post_draw
        root.get_texture().get_image().save_png(files.compiler.root.path_join(".build-local/Version.png"))
    files.blank()
    assert(bar.refresh()=="无法核对")
    print("VERSION_PASS")
    quit()
