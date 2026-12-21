extends SceneTree
var failed := false
func _initialize() -> void:
    run.call_deferred()
func check(ok: bool, label: String) -> void:
    if not ok:
        failed = true
        push_error("Load wording: "+label)
func run() -> void:
    var main = load("res://Main.tscn").instantiate()
    root.add_child(main)
    current_scene = main
    await process_frame
    check(main.ui.open_button.text=="加载已编译程序","button")
    check(main.picker.title=="加载已编译程序","dialog title")
    check(main.picker.filters[0].contains("ELF") and main.picker.filters[0].contains("BIN"),"file type summary")
    check(main.picker.filters[1].contains("调试信息") and main.picker.filters[2].contains("程序镜像"),"file type detail")
    print("LOAD_PROGRAM_PASS button=title filters=ELF+BIN")
    quit(int(failed))
