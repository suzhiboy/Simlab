extends SceneTree

func _initialize() -> void:
    run.call_deferred()

func drag(view, start: Vector2, finish: Vector2, cancel := false) -> void:
    var event := InputEventMouseButton.new()
    event.button_index = 1
    event.pressed = true
    event.position = start
    assert(view.handle(event) and view.moving_board)
    var motion := InputEventMouseMotion.new()
    motion.position = finish
    motion.button_mask = 1
    assert(view.handle(motion) and view.valid)
    if cancel:
        view.cancel()
    event.pressed = false
    event.position = finish
    view.handle(event)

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
    var profile = preload("res://BoardProfile.gd")
    var legacy := [28,29,30,31,8,9,10,11,12,15,19,20,21,22,23,24,25,-2,-2,-3,-1,45,46,47,0,1,2,3,4,5,6,7,16,17,26,27,-1,-3,-2,-1]
    var seat = parts.board_seat("breadboard30",Vector2.ZERO,0,40,2)
    for i in 40:
        assert(desk.pads[i]==legacy[i])
        assert(profile.terminal(i)=="J%d.%d"%[1 if i<20 else 2,1+i%20])
        assert(profile.position(i).is_equal_approx(Vector3(-24.13+i%20*2.54,0.8,-10.16 if i<20 else 10.16)))
        assert(seat.holes[i]==60+i%20*10+(1 if i<20 else 8))
    var pos := Vector2(0,45)
    var mini: int = parts.add("breadboard",pos,0,false)
    assert(not parts.move_board(pos,true) and parts.placement_error.contains("20"))
    parts.remove([mini])
    var id: int = parts.add("breadboard30",pos,0,false)
    var carrier = parts.items[id]
    var base: int = carrier.first+50
    assert(circuit.connect_wire(21,base+1,0)=="ok")
    assert(not parts.move_board(pos,true) and parts.board_mount.is_empty())
    circuit.clear_links()
    desk.record()
    if view:
        main.ui.toggle_wiring()
        for i in 5:
            await process_frame
        lab.frame_board(id)
        var start: Vector2 = lab._project(Vector3.ZERO)
        var end: Vector2 = lab._project(Vector3(0,0,45))
        drag(view,start,end,true)
        assert(parts.board_mount.is_empty() and lab.board.position==Vector3.ZERO)
        drag(view,start,end)
    else:
        assert(parts.move_board(pos,true))
        desk.record()
    assert(parts.board_mount==[id,5] and desk.leads.is_empty())
    desk.travel(-1)
    assert(parts.board_mount.is_empty())
    desk.travel(1)
    assert(parts.board_mount==[id,5])
    var used := {}
    for pin in 40:
        var hole: int = base+(pin%20)*10+(1 if pin<20 else 8)
        assert(not used.has(hole))
        used[hole] = true
        assert(circuit.connect_wire(21,hole,0)=="occupied")
        assert((circuit.net_id(pin)==circuit.net_id(hole))==(desk.pads[pin]!=-1))
        if view:
            var d: Vector3 = view.endpoint(pin)-view.endpoint(hole)
            assert(Vector2(d.x,d.z).length()<0.001)
    if view:
        assert(view.pick(view.screen(base+19))==base+19)
        if "--screens" in OS.get_cmdline_user_args():
            await process_frame
            await RenderingServer.frame_post_draw
            root.get_texture().get_image().save_png(files.compiler.root.path_join(".build-local/bluepill.png"))
    var led: int = parts.add("led",Vector2(0,85),0,false)
    var a: int = parts.items[led].first
    assert(circuit.connect_wire(base+179,a,0)=="ok")
    assert(circuit.connect_wire(base+19,a+1,0)=="ok")
    assert(circuit.net_id(base+189)==circuit.net_id(38))
    desk.edited()
    main._start()
    var deadline := Time.get_ticks_msec()+5000
    while (not main.driven or main.high) and Time.get_ticks_msec()<deadline:
        await process_frame
    assert(parts.state(led)==1 and not parts.move_board(Vector2.ZERO,true))
    main._stop()
    assert(parts.transform_group([id],Vector2(60,-45),true))
    assert(parts.board_turns==1 and parts.board_offset==Vector2(60,0))
    var file: String = files.folder+"/board.simlab"
    assert(files.save(file) and files.open_path(file))
    assert(parts.board_mount==[id,5] and circuit.source(a+1)==21)
    var broken: Dictionary = desk.snapshot()
    broken.board_mount[1] += 1
    assert(not desk.validate(broken))
    if view:
        var d: Vector3 = view.endpoint(21)-view.endpoint(base+18)
        assert(Vector2(d.x,d.z).length()<0.001)
    assert(parts.move_board(Vector2.ZERO,true))
    assert(circuit.source(a+1)==-1 and desk.snapshot().wires.size()==2)
    parts.remove([id])
    var full: int = parts.add("breadboard63",pos,0,false)
    assert(parts.move_board(pos,true) and parts.board_mount[0]==full)
    parts.remove([full])
    assert(parts.board_mount.is_empty() and circuit.members(21).size()==1)
    print("BLUEPILL_PASS 40 pins occupied PC13 LED rails carry rotate save detach")
    quit()
