extends SceneTree

func _initialize() -> void:
    run.call_deferred()

func run() -> void:
    var main = load("res://Main.tscn").instantiate()
    root.add_child(main)
    await process_frame
    var files = main.projects
    files.blank()
    main.ui.toggle_wiring()
    var desk = main.desk
    var view = desk.view
    var dialog = main.ui.auto_wire
    var board: int = desk.parts.add("breadboard",Vector2(0,35))
    var led: int = desk.parts.add("led",Vector2(35,30))
    var t: int = desk.parts.items[board].first
    var a: int = desk.parts.items[led].first
    view.select([led])
    dialog.open()
    assert(dialog.links.size()==2)
    dialog.hide()
    assert(desk.leads.is_empty())
    view.select([])
    dialog.open()
    assert(dialog.links.size()==4)
    if "--screens" in OS.get_cmdline_user_args():
        await process_frame
        await RenderingServer.frame_post_draw
        root.get_texture().get_image().save_png(files.compiler.root.path_join(".build-local/auto.png"))
    dialog.hide()
    dialog.confirmed.emit()
    var graph = desk.circuit
    assert(graph.net_id(t+120)==graph.net_id(37) and graph.net_id(t+132)==graph.net_id(38))
    assert(graph.source(a)==37 and graph.source(a+1)==21)
    desk.travel(-1)
    assert(desk.leads.is_empty())
    desk.travel(1)
    assert(desk.leads.size()==4)
    dialog.open()
    assert(dialog.links.is_empty())
    dialog.hide()
    graph.unplug(a+1)
    var result: String = graph.connect_wire(a+1,25,0)
    assert(result=="ok")
    view.refresh()
    desk.record()
    dialog.open()
    assert(dialog.links.is_empty() and dialog.preview.text.contains("跳过"))
    dialog.mode_picker.select(1)
    dialog.mode_picker.item_selected.emit(1)
    var before = graph.edges()
    dialog.hide()
    dialog.confirmed.emit()
    assert(graph.edges()==before and graph.source(a+1)==25)
    for w in desk.leads.values():
        assert(w.route==2)
    var wires = desk.snapshot().wires
    var file: String = files.folder+"/auto.simlab"
    var ok: bool = files.save(file) and files.open_path(file)
    assert(ok and desk.snapshot().wires==wires)
    main._start()
    dialog.open()
    assert(not dialog.visible)
    main._stop()
    files.blank()
    if not main.ui.lab.editing:
        main.ui.toggle_wiring()
    var large: int = desk.parts.add("breadboard63",Vector2(0,45))
    var base: int = desk.parts.items[large].first
    dialog.mode_picker.select(0)
    dialog.open()
    assert(dialog.links.size()==4)
    dialog.hide()
    dialog.confirmed.emit()
    for col in 63:
        assert(graph.net_id(base+630+col)==graph.net_id(37))
        assert(graph.net_id(base+693+col)==graph.net_id(38))
    print("AUTO_WIRE_PASS cancel selection rails conflicts reroute undo save lock")
    quit()
