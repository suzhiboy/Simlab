extends SceneTree

func _initialize() -> void:
    run.call_deferred()

func drag(view, start: Vector2, finish: Vector2) -> void:
    var click := InputEventMouseButton.new()
    click.button_index = 1
    click.pressed = true
    click.position = start
    assert(view.handle(click) and view.moving)
    var motion := InputEventMouseMotion.new()
    motion.position = finish
    motion.button_mask = 1
    assert(view.handle(motion) and view.valid)
    click.pressed = false
    click.position = finish
    assert(view.handle(click))

func run() -> void:
    var main = load("res://Main.tscn").instantiate()
    root.add_child(main)
    await process_frame
    var files = main.projects
    files.blank()
    var desk = main.desk
    var parts = desk.parts
    var circuit = desk.circuit
    var view = desk.view
    var lab = desk.lab
    if view:
        main.ui.toggle_wiring()
        for frame in 5:
            await process_frame
        lab.reset(true)
        lab.pan += lab.size/2-lab._project(Vector3(0,-6,45))
        lab.update_camera()
    var board: int = parts.add("breadboard30",Vector2(0,45),0,false)
    var led: int = parts.add("led",Vector2(-20,45),0,false)
    var button: int = parts.add("button",Vector2(0,45),0,false)
    var rgb: int = parts.add("rgb",Vector2(25,45),0,false)
    assert(parts.items[button].mounted.size()==2 and parts.items[rgb].mounted.size()==4)
    assert(parts.transform_group([rgb],Vector2.ZERO,true))
    assert(parts.items[rgb].turns==2 and parts.items[rgb].mounted.size()==4)
    assert(parts.add("servo",Vector2(0,60),0,false)==-1)
    var p = parts.items[led]
    var old: Array = p.mounted.duplicate()
    assert(circuit.connect_wire(21,old[0],0)=="occupied")
    var dest: Dictionary = parts.placement("led",p.pos+Vector2(0,16),0,[led])
    assert(circuit.connect_wire(21,dest.mounted[1],0)=="ok")
    assert(not parts.transform_group([led],Vector2(0,16)))
    assert(p.mounted==old and circuit.net_id(p.first)==circuit.net_id(old[0]))
    circuit.clear_links()
    assert(circuit.connect_wire(37,old[0]-1,0)=="ok")
    assert(circuit.connect_wire(21,old[1]-1,0)=="ok")
    main._start()
    var deadline := Time.get_ticks_msec()+5000
    while (not main.driven or main.high) and Time.get_ticks_msec()<deadline:
        await process_frame
    assert(parts.state(led)==1 and not parts.transform_group([led],Vector2(0,16)))
    main._stop()
    circuit.clear_links()
    assert(circuit.connect_wire(37,p.first,0)=="ok")
    assert(parts.transform_group([led],Vector2(0,16)))
    assert(p.mounted!=old and circuit.net_id(old[0])!=circuit.net_id(p.first))
    assert(circuit.source(p.first)==37)
    assert(parts.transform_group([led],Vector2(0,-16)))
    assert(parts.transform_group([led],Vector2.ZERO,true))
    assert(p.turns==1 and circuit.net_id(p.first)!=circuit.net_id(p.first+1))
    circuit.clear_links()
    assert(circuit.net_id(p.first)==circuit.net_id(p.mounted[0]))
    if view:
        view.refresh()
        view.select([])
        assert(view.place_at("led",lab._project(Vector3(-20,-6,62))))
        assert(parts.preview_holes.size()==2)
        assert(not view.place_at("led",lab._project(Vector3(0,-6,45))))
        view.cancel()
        assert(view.models[led].legs.visible and view.cables.is_empty())
        if "--screens" in OS.get_cmdline_user_args():
            await process_frame
            await RenderingServer.frame_post_draw
            root.get_texture().get_image().save_png(files.compiler.root.path_join(".build-local/insertion.png"))
        var start: Vector2 = lab._project(view.models[button].body.position)
        drag(view,start,lab._project(Vector3(0,-3,78)))
        assert(parts.items[button].mounted.is_empty())
        drag(view,lab._project(view.models[button].body.position),start)
        assert(parts.items[button].mounted.size()==2)
    var previous: Vector2 = p.pos
    old = p.mounted.duplicate()
    assert(parts.transform_group([board],Vector2(5,0)))
    assert(p.pos.is_equal_approx(previous+Vector2(5,0)) and p.mounted==old)
    assert(parts.transform_group([board],Vector2(55,-45),true))
    for i in p.pins.size():
        var leg: Vector2 = p.pos+parts.header(p.kind,i).rotated(-p.turns*PI/2)
        var hole: Vector2 = parts.items[board].pos+parts.sockets[p.mounted[i]].offset.rotated(-PI/2)
        assert(leg.distance_to(hole)<0.001)
    var path: String = files.folder+"/insert.simlab"
    assert(files.save(path) and files.open_path(path))
    assert(parts.items[led].mounted==old)
    var invalid: Dictionary = desk.snapshot()
    invalid.mounts[0][1][0] = parts.items[board].first+290
    assert(not desk.validate(invalid))
    assert(parts.transform_group([led],Vector2(-110,0)))
    assert(parts.items[led].mounted.is_empty() and circuit.members(p.first).size()==1)
    desk.record()
    desk.travel(-1)
    assert(parts.items[led].mounted==old)
    files.blank()
    var full: int = parts.add("breadboard63",Vector2(0,45),0,false)
    for kind in parts.catalog:
        if parts.is_board(kind) or kind in parts.EXTERNAL:
            continue
        var id: int = parts.add(kind,Vector2(0,45),0,false)
        assert(id>0 and parts.items[id].mounted.size()==parts.catalog[kind].pins.size())
        parts.remove([id])
    assert(parts.items.has(full))
    print("INSERTION_PASS occupied rollback rotate remap carry detach reopen undo")
    quit()
