extends SceneTree

func _initialize() -> void:
    run.call_deferred()

func run() -> void:
    var main = load("res://Main.tscn").instantiate()
    root.add_child(main)
    await process_frame
    var files = main.projects
    var source := "res://examples/PC13.simlab"
    assert(files.isolated and files.open_path(source))
    var before: String = files.fingerprint()
    var generation: int = files.generation
    var path: String = files.folder.path_join("invalid.simlab")
    var valid: Dictionary = files.store.read_json(source)
    var lock_data: Dictionary = main.desk.parts.boards.lock_for(main.desk.parts.board_id)
    var cb := lock_data.duplicate(true)
    cb.mcu = "simlab.mcu.stm32f103cb"
    assert(lock_data.mcu=="simlab.mcu.stm32f103c8")
    for change in [{"board":"STM32F103CBT6"},{"hardware":cb},{"board":"STM32F103CBT6","hardware":cb},
            {"board_offset":[161,0]}, {"parts":range(513)}, {"wires":range(4097)},
            {"hardware":[]}, {"lesson":999}]:
        var doc := valid.duplicate(true)
        doc.merge(change,true)
        assert(files.store.write_json(path,doc))
        assert(not files.open_path(path))
        assert(files.generation==generation and files.fingerprint()==before)
    var library = main.ui.library
    var parts = main.desk.parts
    if DisplayServer.get_name()=="headless":
        # The headless workbench skips UI construction. Bind the validation dependencies.
        library.ui = main.ui
        library.parts = parts
    var catalog: Array = parts.catalog.keys()
    var template: String = files.folder.path_join("invalid.simpart")
    var amber: Dictionary = files.store.read_json(files.compiler.root.path_join("examples/amber.simpart"))
    assert(not amber.is_empty())
    for change in [{"pins":[]},{"name":"x".repeat(17)},{"tint":"#ffeeaa"},{"behavior":"unknown"}]:
        var item := amber.duplicate(true)
        item.merge(change,true)
        assert(files.store.write_json(template,item))
        assert(not library.import_template(template))
    for pair in [[template,4096],[path,files.store.MAX_FILE]]:
        for payload in ["{", " ".repeat(pair[1]+1)]:
            assert(main.mcu.write_atomic(pair[0],payload.to_utf8_buffer()))
            if pair[0]==template:
                assert(not library.import_template(template))
            else:
                assert(not files.open_path(path))
    var folder := OS.get_environment("SIMLAB_BOARD_ROOT")+"-invalid"
    var folders := DirAccess.get_directories_at(folder)
    assert(folders.size()==10 and "executable" in folders and "valid" in folders)
    for name in folders:
        var result: String = parts.boards.reader.load_board(folder.path_join(name),"simlab.board.cross")
        assert((not result.is_empty())==(name=="valid"),name)
    assert(parts.catalog.keys()==catalog and files.fingerprint()==before and files.generation==generation)
    assert(files.current==source)
    main._start()
    while not main.blink:
        await process_frame
    main._stop()
    print("INPUT_LIMITS_PASS")
    quit()
