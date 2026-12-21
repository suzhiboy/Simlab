extends SceneTree

var main
var lab
var circuit
var view
var errors := 0

func _initialize() -> void:
    _run.call_deferred()

func _check(ok: bool, detail: String) -> void:
    if not ok:
        errors += 1
        push_error("Wiring: "+detail)

func _link(a: int,b: int,expected := "ok") -> void:
    _check(circuit.begin_drag(a),"origin")
    _check(circuit.drop_on(b)==expected,"link %d to %d"%[a,b])

func _mouse(id: int, button: int, down: bool) -> void:
    var event := InputEventMouseButton.new()
    event.button_index = button
    event.pressed = down
    event.position = lab.get_global_transform_with_canvas()*view.screen(id)
    event.button_mask = MOUSE_BUTTON_MASK_LEFT if down and button==1 else 0
    root.push_input(event,true)
    await process_frame

func _drag(a: int,b: int) -> void:
    await _mouse(a,1,true)
    _check(circuit.origin()==a,"pickup %d"%a)
    var event := InputEventMouseMotion.new()
    event.button_mask = MOUSE_BUTTON_MASK_LEFT
    event.position = lab.get_global_transform_with_canvas()*view.screen(b)
    root.push_input(event,true)
    # push_input dispatches synchronously. Check this event's picked target
    # before a desktop pointer event can change the next hover position.
    _check(view.preview.visible and view.target==b,"preview %d"%b)
    await process_frame
    _check(view.preview.visible and view.preview.mesh!=null and circuit.origin()==a,"preview mesh %d"%b)
    await _mouse(b,1,false)
    _check(not view.preview.visible and circuit.origin()==-1,"drop")

func _wait_level(high: bool) -> void:
    var until := Time.get_ticks_msec()+6000
    while not (main.driven and main.high==high) and Time.get_ticks_msec()<until:
        await process_frame
    _check(main.driven and circuit.output(42)==int(high) and circuit.output(40)==int(not high),"firmware level")

func _run() -> void:
    main = load("res://Main.tscn").instantiate()
    root.add_child(main)
    current_scene = main
    for frame in 6:
        await process_frame
    lab = main.ui.lab
    circuit = lab.circuit
    _check(circuit.get_script().resource_path=="res://WiringCircuit.cs","adapter")
    var path: PackedVector3Array = circuit.wire_path(Vector3.ZERO,Vector3(10,0,0),8.0)
    _check(path.size()==25 and path[0]==Vector3.ZERO and path[12]==Vector3(5,6,0) and path[24]==Vector3(10,0,0),"cable geometry")
    _link(37,40)
    _link(41,21)
    _link(21,42)
    _link(21,42,"duplicate")
    _link(40,41,"pair")
    _link(21,37,"pair")
    _link(39,40,"unsupported")
    _link(19,41,"same")
    _link(40,-1,"cancel")
    _check(circuit.source(40)==37 and circuit.source(41)==21,"rejected connection changed circuit")
    circuit.power(true)
    circuit.drive(45,0)
    _check(circuit.output(40)==1 and circuit.output(42)==0,"active low")
    circuit.drive(45,-1)
    _check(circuit.output(40)==0 and circuit.output(42)==-1,"release")
    circuit.power(false)
    circuit.clear_links()
    _link(24,40)
    _link(38,41)
    _link(24,42)
    circuit.power(true)
    circuit.drive(0,1)
    _check(circuit.output(40)==1 and circuit.output(42)==1,"PA0 active high")
    circuit.drive(0,0)
    _check(circuit.output(40)==0 and circuit.output(42)==0,"PA0 low")
    circuit.power(false)
    circuit.clear_links()
    if lab.board:
        view = lab.wiring
        main.ui.wire_button.pressed.emit()
        for frame in 5:
            await process_frame
        _check(lab.editing and view.visible,"enter")
        for i in 43:
            _check(view.pick(view.screen(i))==i,"endpoint %d"%i)
        await _drag(37,40)
        await _drag(41,21)
        await _drag(24,42)
        await _drag(42,21)
        await _drag(39,40)
        _check(circuit.source(40)==37 and circuit.source(42)==21,"rewire and invalid drag")
        await _mouse(42,2,true)
        await _mouse(42,2,false)
        _check(circuit.source(42)==-1,"unplug")
        await _mouse(40,1,true)
        lab.cancel_drag()
        await _mouse(40,1,false)
        _check(circuit.source(40)==37,"cancel drag")
        lab.angles.x = 0.22
        lab.zoom = 1.04
        lab.update_camera()
        await _drag(21,42)
        lab.reset()
        view.cancel()
        for id in [40,41,42]:
            _check(view.wires[id].visible and view.wires[id].mesh!=null,"wire mesh")
        print("WIRE_DRAG_PASS pick=43 snap reverse rewire reject cancel unplug rotate")
    else:
        _link(37,40)
        _link(41,21)
        _link(21,42)
    main._start()
    await _wait_level(false)
    if lab.board and "--capture" in OS.get_cmdline_user_args():
        for frame in 3:
            await process_frame
        await RenderingServer.frame_post_draw
        root.get_texture().get_image().save_png(ProjectSettings.globalize_path("res://../docs/wiring.png"))
    await _wait_level(true)
    main._open_debugger()
    var until := Time.get_ticks_msec()+5000
    while not main.debug_paused and Time.get_ticks_msec()<until:
        await process_frame
    var frozen: int = circuit.output(42)
    await create_timer(0.32).timeout
    _check(main.debug_paused and circuit.output(42)==frozen and frozen==int(main.high),"paused probe")
    main.debugger._detach()
    until = Time.get_ticks_msec()+5000
    while main.debug_paused and Time.get_ticks_msec()<until:
        await process_frame
    _check(not main.debug_paused,"detach")
    await _wait_level(not bool(frozen))
    main._stop()
    _check(circuit.output(40)==0 and circuit.output(42)==-1 and circuit.source(41)==21,"stop")
    main._start()
    await _wait_level(false)
    main._stop()
    if lab.board:
        view.clear()
        view.example()
        _check(circuit.source(42)==21 and circuit.source(40)==37,"example")
        main.ui.toggle_wiring()
        _check(not lab.editing and not view.visible and lab.angles==lab.HOME,"exit")
    if not errors:
        print("WIRING_PASS led=1->0 probe=0->1 pause=stable stop=Z restart=1")
    quit(errors)
