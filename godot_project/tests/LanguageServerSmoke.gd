extends SceneTree

func _initialize() -> void:
    run.call_deferred()

func settle(panel) -> void:
    var deadline := Time.get_ticks_msec()+8000
    while panel.semantic.busy() and Time.get_ticks_msec()<deadline:
        await process_frame
    assert(not panel.semantic.busy() and panel.semantic_button.button_pressed)

func run() -> void:
    var main = load("res://Main.tscn").instantiate()
    root.add_child(main)
    await process_frame
    var files = main.projects
    var folder: String = files.compiler.root.path_join(".build-local/中文 工程 %d"%OS.get_process_id())
    for name in ["main.c","drivers/led.c","include/led.h","blink.simfw"]:
        var dest := folder.path_join(name)
        var source: String = files.compiler.root.path_join("examples/pc13").path_join(name)
        if DirAccess.make_dir_recursive_absolute(dest.get_base_dir())!=OK or DirAccess.copy_absolute(source,dest)!=OK:
            quit(2)
            return
    files.target = folder.path_join("blink.simfw")
    files.check_changes()
    var panel = main.ui.code_editor
    panel.open()
    await process_frame
    panel.semantic_button.button_pressed = true
    if not panel.semantic_button.button_pressed:
        print("LSP_OPTIONAL_PASS unavailable")
        quit()
        return
    var code: CodeEdit = panel.editor
    code.set_caret_line(5)
    code.set_caret_column(7)
    code.grab_focus()
    var key := InputEventKey.new()
    key.keycode = KEY_F12
    key.pressed = true
    key.shift_pressed = true
    panel._input(key)
    await settle(panel)
    var refs: ItemList = panel.references
    var found := {}
    for i in refs.item_count:
        found[refs.get_item_metadata(i)[0]] = i
    print("references ",found)
    assert(refs.visible and found.has(0) and found.has(1) and found.has(2))
    if "--screens" in OS.get_cmdline_user_args():
        await RenderingServer.frame_post_draw
        root.get_texture().get_image().save_png(files.compiler.root.path_join(".build-local/References%d.png"%root.size.x))
    refs.item_selected.emit(found[2])
    assert(panel.path.ends_with("led.h") and panel.editor.get_caret_line()==3)
    panel.go_back()
    assert(panel.editor==code)
    panel.go_definition()
    await settle(panel)
    assert(panel.path.ends_with("led.c") and panel.editor.get_caret_line()==10)
    panel.go_back()
    code.set_caret_line(2)
    code.set_caret_column(38)
    panel.go_definition()
    await settle(panel)
    assert(panel.path.ends_with("led.h") and panel.editor.get_caret_line()==1)
    panel.go_back()
    panel.find_references()
    await settle(panel)
    var pid: int = panel.semantic.server_pid()
    assert(pid>0)
    if pid<=0 or OS.kill(pid)!=OK:
        quit(2)
        return
    await create_timer(0.4).timeout
    assert(not panel.semantic_button.button_pressed and not refs.visible)
    assert(panel.completion.suggest("","led_",true).has("led_toggle"))
    panel.compile_and_run(false)
    while files.compiler.job.is_started():
        await process_frame
    assert(not files.compiler.error and files.compiler.image)
    print("LSP_NAVIGATION_PASS")
    print("LSP_OPTIONAL_PASS")
    quit()
