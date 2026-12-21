extends SceneTree

func _initialize() -> void:
    run.call_deferred()

func run() -> void:
    var main = load("res://Main.tscn").instantiate()
    root.add_child(main)
    await process_frame
    var files = main.projects
    var panel = main.ui.code_editor
    var dock = main.ui.dock
    files.create_from_wizard(0,"Multi")
    panel.open()
    panel._choose_file(2)
    var code: CodeEdit = panel.editor
    var good := code.text
    code.text = "#warning check_interval\nint broken = ;\n"+good
    panel.compile_and_run(false)
    while files.compiler.job.is_started():
        await process_frame
    assert(files.compiler.error and dock.problems.item_count==2)
    assert(dock.problems.get_item_text(0).begins_with("错误") and dock.problems.get_item_text(1).begins_with("警告"))
    dock.jump_to_issue(0)
    await process_frame
    assert(code.get_caret_line()==1 and code.get_line_background_color(1).a>0)
    var key := InputEventKey.new()
    key.keycode = KEY_F8
    key.alt_pressed = true
    key.pressed = true
    root.push_input(key)
    assert(code.get_caret_line()==0 and not main.debugger.visible)
    if "--screens" in OS.get_cmdline_user_args():
        await RenderingServer.frame_post_draw
        root.get_texture().get_image().save_png(files.compiler.root.path_join(".build-local/diagnostics.png"))
    key.shift_pressed = true
    root.push_input(key)
    assert(code.get_caret_line()==1)
    code.set_caret_column(0)
    code.insert_text_at_caret("\n")
    await process_frame
    assert(code.get_line_background_color(2).a==0)
    code.text = good
    await process_frame
    assert(code.get_line_background_color(1).a==0)
    assert(panel.save())
    panel._choose_file(0)
    dock.jump_to_issue(0)
    assert(panel.path.ends_with("main.c") and dock.output.is_visible_in_tree())
    files.request("build")
    while files.compiler.job.is_started():
        await process_frame
    assert(not files.compiler.error and dock.problems.item_count==0)
    print("DIAGNOSTICS_PASS")
    quit()
