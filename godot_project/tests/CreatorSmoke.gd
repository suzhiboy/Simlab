extends SceneTree

func _initialize() -> void:
    run.call_deferred()

func run() -> void:
    var main = load("res://Main.tscn").instantiate()
    root.add_child(main)
    await process_frame
    var files = main.projects
    var kit := OS.get_environment("SIMLAB_BOARD_ROOT")+"-kit/"
    assert(files.open_path(kit+"lesson.simlab"))
    assert(files.instructions.title=="琥珀灯闪烁" and not main.active)
    var parts = main.desk.parts
    assert(parts.board_id=="demo.board.slate" and parts.items[1].title=="琥珀指示灯")
    assert(main.ui.library.import_template(kit+"amber.simpart"))
    var output: String = files.folder+"/demo.simlabpack"
    assert(files.export_package(output))
    files.blank()
    assert(files.import_package(output) and not main.active)
    main._start()
    var deadline := Time.get_ticks_msec()+5000
    while (not main.driven or main.high) and Time.get_ticks_msec()<deadline:
        await process_frame
    assert(parts.state(1)==1)
    main._stop()
    print("CREATOR_PASS Slate + Amber + project + package + PC13")
    quit()
