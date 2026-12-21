extends SceneTree

func _initialize() -> void:
    _run.call_deferred()

func _must(ok: bool, detail: String) -> bool:
    if not ok:
        push_error(detail)
        quit(2)
    return ok

func _run() -> void:
    if not _must(DisplayServer.get_name() != "headless", "Use Vulkan Forward+ for this UI test."):
        return
    var packed := load("res://Main.tscn") as PackedScene
    if not _must(packed != null, "Native main scene is missing."):
        return
    var main: Node = packed.instantiate()
    root.add_child(main)
    await process_frame
    var panel: Window = main.get("debugger") as Window
    if not _must(is_instance_valid(panel), "Debugger window not created."):
        return
    main.call("_open_debugger")
    for i in range(5):
        await process_frame
    if not _must(panel.visible, "Debugger window did not open."):
        return
    var code_views: Array[Node] = panel.find_children("*", "CodeEdit", true, false)
    if not _must(not code_views.is_empty(), "No native CodeEdit source view."):
        return
    var loaded_source := false
    for view in code_views:
        var editor := view as CodeEdit
        if editor.text.contains("blink_count") and not editor.editable:
            loaded_source = true
    if not _must(loaded_source, "Sample source was not loaded read-only."):
        return
    panel.close_requested.emit()
    await process_frame
    if not _must(not panel.visible, "Debugger window does not hide on close."):
        return
    print("DEBUG_UI_SMOKE_PASS window source read-only close")
    quit(0)
