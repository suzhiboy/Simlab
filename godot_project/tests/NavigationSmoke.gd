extends SceneTree

func _initialize() -> void:
    run.call_deferred()

func run() -> void:
    var main = load("res://Main.tscn").instantiate()
    root.add_child(main)
    await process_frame
    var files = main.projects
    files.create_from_wizard(0,"Multi")
    var panel = main.ui.code_editor
    panel.open()
    var code: CodeEdit = panel.editor
    await process_frame
    code.set_caret_line(5)
    code.set_caret_column(7)
    var key := InputEventKey.new()
    key.keycode = KEY_F12
    key.pressed = true
    root.push_input(key)
    assert(panel.path.ends_with("drivers/led.c") and panel.editor.get_caret_line()==10)
    assert(not main.ui.analyzer.visible)
    panel.go_back()
    assert(panel.path.ends_with("main.c") and code.get_caret_line()==5)
    code.set_caret_line(2)
    code.set_caret_column(38)
    panel.go_definition()
    assert(panel.path.ends_with("include/led.h") and panel.editor.get_caret_line()==1)
    panel.go_back()
    code.text += "\nvoid set_pin(unsigned pin, int value);\nvoid demo(void) {\n    set_pin(read(1, 2), "
    code.set_caret_line(code.get_line_count()-1)
    code.set_caret_column(code.get_line(code.get_caret_line()).length())
    await create_timer(0.3).timeout
    assert(panel.status.text.contains("int value") and panel.status.text.contains("2/2"))
    assert(not panel.completion.signature("// set_pin("))
    assert(not panel.completion.signature("set_pin(1, 2);"))
    if "--screens" in OS.get_cmdline_user_args():
        await RenderingServer.frame_post_draw
        root.get_texture().get_image().save_png(files.compiler.root.path_join(".build-local/navigation.png"))
    code.set_caret_line(5)
    code.set_caret_column(6)
    panel.go_definition()
    assert(panel.path.ends_with("drivers/led.c") and panel.is_dirty())
    panel.go_back()
    assert(panel.editor==code and code.text.contains("set_pin"))
    files.blank()
    assert(not panel.history and not panel.completion.signature("set_pin("))
    print("NAVIGATION_PASS")
    quit()
