extends SceneTree
var failed := false
var main
func _initialize() -> void:
    run.call_deferred()
func check(ok: bool, label: String) -> void:
    if not ok:
        failed = true
        push_error("Onboarding: "+label)
func run() -> void:
    main = load("res://Main.tscn").instantiate()
    root.add_child(main)
    current_scene = main
    await process_frame
    var files = main.projects
    var wizard = files.wizard
    wizard.open()
    check(wizard.visible and wizard.board.item_count>=1 and wizard.programming.item_count==2 and wizard.template_values.has("Multi") and wizard.template_values.has("key_dual"),"wizard choices")
    wizard.programming.select(1)
    wizard.programming.item_selected.emit(1)
    check(wizard.summary.text.contains("ELF") and wizard.summary.text.contains("BIN"),"compiled mode help")
    wizard.hide()
    files.create_from_wizard(0,"")
    check(files.current.is_empty() and not main.active,"blank project")
    main.ui.open_library()
    check(main.ui.library.visible and main.ui.library.column.visible,"persistent parts library")
    main.ui.toggle_wiring()
    check(not main.ui.library.visible,"return from library")
    if not failed:
        print("ONBOARDING_PASS wizard=board+mode+template library=topbar compiled=ELF+BIN")
    main.queue_free()
    await process_frame
    quit(int(failed))
