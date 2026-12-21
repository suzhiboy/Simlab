extends SceneTree

func _initialize() -> void:
    run.call_deferred()

func run() -> void:
    var main = load("res://Main.tscn").instantiate()
    root.add_child(main)
    await process_frame
    var files = main.projects
    var desk = main.desk
    var wizard = files.wizard
    var id := "simlab.board.cross"
    assert(wizard.ids.has(id))
    assert(not desk.parts.boards.load_package("missing",id))
    var bad: String = ProjectSettings.globalize_path(files.folder+"/bad-board")
    assert(DirAccess.make_dir_recursive_absolute(bad)==OK)
    assert(main.mcu.write_atomic(bad+"/active.json","{}".to_utf8_buffer()))
    assert(not desk.parts.boards.load_package(bad,"simlab.board.bad"))
    wizard.board.select(wizard.ids.find(id))
    wizard.template.select(wizard.template_values.find(""))
    if "--screens" in OS.get_cmdline_user_args():
        wizard.open()
        wizard.board.select(wizard.ids.find(id))
        wizard._changed(0)
        for i in 6:
            await process_frame
        await RenderingServer.frame_post_draw
        assert(wizard.size.y<=root.size.y)
        wizard.get_texture().get_image().save_png(files.compiler.root.path_join(".build-local/Cross%d.png"%root.size.x))
    wizard.hide()
    files.blank(false,"demo.board.slate")
    assert(desk.lab.board.has_node("ImportedBody"))
    assert(desk.lab.board.get_node("ImportedBody").mesh.get_aabb().size.x>52)
    if "--screens" in OS.get_cmdline_user_args():
        for i in 6:
            await process_frame
        await RenderingServer.frame_post_draw
        root.get_texture().get_image().save_png(files.compiler.root.path_join(".build-local/Slate%d.png"%root.size.x))
    wizard.board.select(wizard.ids.find(id))
    wizard._create()
    assert(desk.parts.board_id==id)
    assert(desk.parts.slot(21)==24 and desk.parts.slot(24)==21)
    var parts = desk.parts
    var pos := Vector2(0,45)
    var carrier = parts.add("breadboard30",pos,0,false)
    assert(parts.move_board(pos,true))
    var base: int = parts.items[carrier].first+50
    assert(desk.circuit.net_id(21)==desk.circuit.net_id(base+48))
    assert(desk.circuit.net_id(24)==desk.circuit.net_id(base+18))
    var template: String = files.compiler.root.path_join("examples/amber.simpart")
    var library = main.ui.library
    if not desk.lab.editing:
        main.ui.toggle_wiring()
    assert(not library.import_template(template+".bad"))
    var bad_part: String = files.folder+"/bad.simpart"
    var invalid: Dictionary = files.store.read_json(template)
    invalid.behavior = "script"
    assert(files.store.write_json(bad_part,invalid) and not library.import_template(bad_part))
    assert(library.import_template(template) and not library.import_template(template))
    var key := "demo.component.amber"
    assert(library.cards.has(key))
    if "--screens" in OS.get_cmdline_user_args():
        desk.lab.frame_board(carrier)
        library.filter.text = "琥珀"
        library._filter()
        for i in 5:
            await process_frame
        await RenderingServer.frame_post_draw
        root.get_texture().get_image().save_png(files.compiler.root.path_join(".build-local/Amber%d.png"%root.size.x))
    var led = parts.add(key,Vector2(0,85),0,false)
    assert(parts.items[led].kind=="led" and parts.items[led].title=="琥珀指示灯")
    desk.edited()
    var auto_wire = main.ui.auto_wire
    auto_wire.open()
    auto_wire._apply()
    auto_wire.hide()
    var cathode: int = parts.items[led].first+1
    assert(desk.circuit.source(cathode)==21)
    desk.travel(-1)
    assert(parts.board_id==id and desk.circuit.source(cathode)==-1)
    desk.travel(1)
    assert(parts.slot(21)==24 and desk.circuit.source(cathode)==21)
    files.request("notes")
    var notes = files.notes
    assert(notes.visible)
    notes.heading.text = "琥珀灯闪烁"
    notes.steps.text = "1. 检查 J2.5 与 LED 阴极的连接。\n2. 按 F5 启动，查看串口输出。"
    notes.expected.text = "PC13 低电平时指示灯亮，串口显示 LED ON。"
    if "--screens" in OS.get_cmdline_user_args():
        await process_frame
        await RenderingServer.frame_post_draw
        notes.get_texture().get_image().save_png(files.compiler.root.path_join(".build-local/Notes%d.png"%root.size.x))
    notes.apply()
    assert(files.state().instructions.title=="琥珀灯闪烁")
    var path: String = files.folder+"/cross.simlab"
    assert(files.save(path))
    var bundle: String = files.folder+"/cross.simlabpack"
    assert(files.export_package(bundle))
    var original: Dictionary = files.store.read_json(path)
    assert(original.hardware.terminals["J2.5"]=="C13")
    var active: Dictionary = parts.boards.entries[id]
    files.blank()
    assert(files.instructions.is_empty())
    var malformed: Dictionary = original.duplicate(true)
    malformed.instructions.steps = "x".repeat(4097)
    assert(files.store.decode(malformed,path).is_empty())
    var before: String = files.fingerprint()
    parts.boards.entries.erase(id)
    assert(not files.open_path(path) and files.store.error.contains(id))
    assert(not files.import_package(bundle) and files.fingerprint()==before)
    parts.boards.entries[id] = active.duplicate(true)
    parts.boards.entries[id].version = "1.1.0"
    assert(not files.open_path(path) and files.fingerprint()==before)
    parts.boards.entries[id] = active
    var changed: Dictionary = original.duplicate(true)
    changed.hardware.terminals["J2.5"] = "A0"
    assert(files.store.decode(changed,path).is_empty())
    changed = original.duplicate(true)
    changed.hardware.sha256 = "0".repeat(64)
    assert(files.store.decode(changed,path).is_empty())
    assert(files.import_package(bundle) and parts.board_id==id and desk.circuit.source(cathode)==21)
    assert(files.instructions==original.instructions and not main.active)
    files.blank()
    assert(parts.slot(21)==21)
    assert(files.open_path(path) and parts.slot(21)==24 and desk.circuit.source(cathode)==21)
    assert(files.instructions==original.instructions)
    if desk.view:
        var d: Vector3 = desk.view.endpoint(21)-desk.view.endpoint(base+48)
        assert(Vector2(d.x,d.z).length()<0.001)
    assert(parts.items[led].tint.to_html(false)=="ffad39" and parts.items[led].title=="琥珀指示灯")
    main._start()
    var deadline := Time.get_ticks_msec()+5000
    while (not main.driven or main.high) and Time.get_ticks_msec()<deadline:
        await process_frame
    assert(parts.state(led)==1)
    main._stop()
    print("REGISTRY_PASS PC13 J2.5 PA0 J2.2 automatic wiring save reopen LED")
    quit()
