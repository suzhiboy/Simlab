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
    await process_frame
    var code: CodeEdit = panel.editor
    code.grab_focus()
    code.text = "int main(void) {\n    "
    code.set_caret_line(1)
    code.set_caret_column(4)
    code.insert_text_at_caret("led_")
    await create_timer(0.35).timeout
    var options := code.get_code_completion_options()
    assert(options.size()==2)
    if DisplayServer.get_name()!="headless" and "--screens" in OS.get_cmdline_user_args():
        await RenderingServer.frame_post_draw
        root.get_texture().get_image().save_png(files.compiler.root.path_join(".build-local/completion.png"))
    code.confirm_code_completion()
    assert(code.get_line(1).strip_edges() in ["led_init","led_toggle"])
    code.insert_text_at_caret("();\n    vol")
    var event := InputEventKey.new()
    event.keycode = KEY_SPACE
    event.pressed = true
    event.ctrl_pressed = true
    root.push_input(event)
    code.confirm_code_completion()
    assert(code.text.ends_with("volatile"))
    assert(panel.completion.suggest("","LED_INT",false).has("LED_INTERVAL_MS"))
    assert(panel.completion.suggest("","/*\n led_",true).is_empty())
    assert(panel.completion.suggest("","// led_",true).is_empty())
    assert(panel.completion.suggest("","\"led_",true).is_empty())
    assert(panel.completion.suggest("int user_value;","user_",false).has("user_value"))
    panel.hide()
    files.blank()
    assert(panel.completion.suggest("","led_",false).is_empty())
    print("COMPLETION_PASS prefix confirm shortcut keyword local header macro comments reset")
    quit()
