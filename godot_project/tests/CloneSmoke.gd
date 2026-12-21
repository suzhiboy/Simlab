extends SceneTree

var main
var files

func _initialize() -> void:
    run.call_deferred()

func build() -> void:
    files.request("build")
    while files.compiler.job.is_started():
        await process_frame

func run() -> void:
    main = load("res://Main.tscn").instantiate()
    root.add_child(main)
    current_scene = main
    await process_frame
    files = main.projects
    files.folder = files.folder.path_join("中文 副本")
    var original := "res://firmware/source/key_dual.c"
    var digest := FileAccess.get_sha256(original)
    main.ui.experiments.sources.key_dual.pressed.emit()
    var first: String = files.target
    assert(first.ends_with(".simfw") and files.store.read_json(first).startup=="custom")
    var panel = main.ui.code_editor
    panel.open()
    assert(FileAccess.get_sha256(panel.path)==digest)
    panel.editor.text = panel.editor.text.replace("EXTI_PR = 2;\n    GPIOC_BSRR = LED;", "EXTI_PR = 2;\n    GPIOC_BSRR = LED << 16;")
    await build()
    assert(not files.compiler.error and main.desk.lesson==4)
    var package: String = files.folder.path_join("双键.simlabpack")
    assert(files.export_package(package,true) and files.import_package(package))
    assert(files.target!=first and files.target.ends_with("workspace/project.simfw"))
    await build()
    assert(not files.compiler.error and main.desk.lesson==4)
    var good: String = main.fw_path
    panel.open()
    panel.editor.text += "\n#error broken"
    await build()
    assert(files.compiler.error and main.fw_path==good and panel.debug_bar.version.text.contains("编译失败"))
    main.ui.show_scene()
    main.desk.set_mode(true)
    var debug = main.debugger
    main._open_debugger()
    assert(debug._source.get_line(14).contains("LED << 16"))
    debug._source.set_caret_line(14)
    var key := InputEventKey.new()
    key.pressed = true
    for code in [KEY_F9,KEY_F5]:
        key.keycode = code
        debug.window_input.emit(key)
    while not main.debug_paused or debug._waiting:
        await process_frame
    debug.window_input.emit(key)
    while main.debug_paused or not main.driven or not main.high:
        await process_frame
    main.desk.actuate(main.desk.parts.items.keys()[1],0,KEY_B)
    while not main.debug_paused:
        await process_frame
    assert(debug._breakpoints.has(debug._pc) and main.session.get_peripherals().ACTIVE_VECTOR==23)
    debug.window_input.emit(key)
    while main.debug_paused or main.high:
        await process_frame
    main.desk.release(KEY_B)
    main._stop()
    assert(FileAccess.get_sha256(original)==digest)
    print("CLONE_PASS custom startup package rebuild fallback EXTI1 B lights LED")
    quit()
