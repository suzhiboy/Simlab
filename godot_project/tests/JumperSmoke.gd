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
    var dialog = main.ui.auto_wire
    var view = desk.view
    var graph = desk.circuit
    var parts = desk.parts
    var lab = desk.lab
    for i in 5:
        await process_frame
    var id: int = parts.add("breadboard30",Vector2(0,45),0,false)
    var t: int = parts.items[id].first
    assert(parts.move_board(Vector2(-12,45),true))
    var led: int = parts.add("led",Vector2(30,45),0,false)
    var a: int = parts.items[led].first
    lab.frame_board(id)
    assert(graph.connect_wire(t+300,t+330,0)=="ok")
    view.refresh()
    var manual: Dictionary = desk.leads.values()[0].duplicate()
    assert(manual.route==3)
    dialog.open()
    assert(dialog.links.size()==2 and dialog.preview.text.contains("跳过"))
    dialog.hide()
    dialog.confirmed.emit()
    assert(desk.leads[manual.id].a==manual.a and desk.leads[manual.id].b==manual.b)
    assert(desk.leads[manual.id].route==manual.route and desk.leads[manual.id].color==manual.color)
    graph.clear_links()
    view.refresh()
    dialog.open()
    assert(dialog.links.size()==4 and dialog.preview.text.contains("贴板"))
    var used := {}
    for pair in dialog.links:
        assert(parts.same_board(pair[0],pair[1]))
        for h in pair:
            assert(not used.has(h))
            used[h] = true
    dialog.hide()
    dialog.confirmed.emit()
    assert(graph.net_id(a)==graph.net_id(37) and graph.net_id(a+1)==graph.net_id(21))
    for w in desk.leads.values():
        assert(w.route==3 and not view.cables[w.id].start.visible)
        for point in view.cables[w.id].path:
            assert(point.y<0 and not parts.board_rect().grow(-0.65).has_point(Vector2(point.x,point.z)))
    if "--screens" in OS.get_cmdline_user_args():
        await process_frame
        await RenderingServer.frame_post_draw
        root.get_texture().get_image().save_png(files.compiler.root.path_join(".build-local/jumpers.png"))
    main._start()
    var deadline := Time.get_ticks_msec()+5000
    while (not main.driven or main.high) and Time.get_ticks_msec()<deadline:
        await process_frame
    assert(parts.state(led)==1)
    main._stop()
    var saved: Array = desk.snapshot().wires
    desk.travel(-1)
    assert(desk.leads.is_empty() and parts.board_mount)
    desk.travel(1)
    assert(desk.snapshot().wires==saved)
    var file: String = files.folder+"/jumpers.simlab"
    assert(files.save(file) and files.open_path(file) and desk.snapshot().wires==saved)
    dialog.open()
    assert(dialog.links.is_empty())
    dialog.mode_picker.select(1)
    dialog.mode_picker.item_selected.emit(1)
    var edges = graph.edges()
    dialog.hide()
    dialog.confirmed.emit()
    assert(graph.edges()==edges)
    assert(graph.connect_wire(t+301,t+331,0)=="ok")
    view.refresh()
    dialog.open()
    assert(dialog.preview.text.contains("电源短接") and dialog.get_ok_button().disabled)
    dialog.hide()
    var shorted: Array = desk.issues().filter(func(issue): return issue[2].begins_with("电源短接"))
    assert(shorted.size()==1 and shorted[0][1] in [t+301,t+331] and shorted[0][2].contains("+2"))
    view.locate(shorted[0][1])
    assert(view.focused==shorted[0][1])
    files.blank()
    if not lab.editing:
        main.ui.toggle_wiring()
    var left: int = parts.add("breadboard",Vector2(-40,45),0,false)
    var right: int = parts.add("breadboard",Vector2(40,45),0,false)
    assert(graph.connect_wire(parts.items[left].first,parts.items[right].first,0)=="ok")
    view.refresh()
    var cross_wire = desk.leads.values()[0]
    assert(cross_wire.route!=3 and view.cables[cross_wire.id].path[1].y>0)
    print("JUMPER_PASS route rails free holes conflicts undo save locate")
    quit()
