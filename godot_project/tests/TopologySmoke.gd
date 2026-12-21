extends SceneTree

var main
var desk
var lab
var view
var circuit
var parts
var errors := 0
var panel
var temp := "user://net-%d.simlab"%OS.get_process_id()

func _initialize() -> void:
    run.call_deferred()

func check(ok: bool, why: String) -> void:
    if not ok:
        errors += 1
        push_error("Topology: "+why)

func link(a: int,b: int,id: int) -> void:
    check(circuit.connect_wire(a,b,id)=="ok","connect %d -> %d"%[a,b])

func capture(name: String) -> void:
    for i in 4:
        await process_frame
    if "--screens" in OS.get_cmdline_user_args():
        await RenderingServer.frame_post_draw
        root.get_texture().get_image().save_png(ProjectSettings.globalize_path("res://../.build-local/"+name+".png"))

func mouse(point: Vector2,down: bool,motion := false) -> void:
    var e
    if motion:
        e = InputEventMouseMotion.new()
        e.relative = Vector2(14,0)
    else:
        e = InputEventMouseButton.new()
        e.button_index = 1
        e.pressed = down
    e.button_mask = 1 if down else 0
    e.position = lab.get_global_transform_with_canvas()*point
    root.push_input(e,true)
    await process_frame

func ui_check() -> void:
    view.refresh()
    main.ui.library.show_network(true)
    panel = main.ui.library.network
    view.focus_wire(102)
    panel.title.text = "PC13 return"
    panel._rename()
    panel.tint.color = Color("fa764b")
    panel.route.select(2)
    panel.width.value = 0.82
    var w: Dictionary = desk.leads[102]
    check(w.route==2 and w.color=="fa764b" and w.title=="PC13 return" and is_equal_approx(w.radius,0.41),"wire properties")
    var point: Vector2 = lab._project(view.handle_point(w))
    await mouse(point,true)
    await mouse(point+Vector2(75,8),true,true)
    await mouse(point+Vector2(75,8),false)
    check(w.bend.length()>4,"handle drag")
    panel.hide_box.button_pressed=true
    check(not view.cables[102].node.visible,"hidden")
    panel.hide_box.button_pressed=false
    panel.isolate.button_pressed=true
    check(not view.cables[101].node.visible and view.cables[102].node.visible,"isolate")
    panel.isolate.button_pressed=false
    panel._reconnect(0)
    await mouse(view.screen(24),true)
    await mouse(view.screen(24),false)
    check(desk.leads[102].a==24 and desk.leads[102].title=="PC13 return","endpoint replacement")
    circuit.reconnect(102,21,41)
    view.message=""
    view.refresh()
    await capture("network")
    check(panel.size.y<=lab.size.y and main.ui.root.size.y<=root.size.y,"panel overflow")
    var point_on_wire: Vector2 = lab._project(view.handle_point(w))
    check(view.pick_wire(point_on_wire)>0,"wire hit")
    check(view.describe(102).contains("PC13") and view.describe(102).contains("LED"),"wire details")
    view.cut_selected()
    check(not desk.leads.has(102),"delete selection")
    desk.travel(-1)
    check(desk.leads.has(102),"undo wire")

func run() -> void:
    main = load("res://Main.tscn").instantiate()
    root.add_child(main)
    current_scene = main
    desk=main.desk
    lab=main.ui.lab
    view=lab.wiring
    parts=lab.parts
    circuit=lab.circuit
    if view:
        main.ui.toggle_wiring()
        for i in 4:
            await process_frame
    var junction: int = parts.add("junction",Vector2(0,15))
    var pin: int = parts.items[junction].first
    link(37,40,101)
    link(21,41,102)
    link(41,pin,103)
    link(pin,42,104)
    desk.edited()
    check(circuit.net_id(42)==circuit.net_id(21) and circuit.net_id(37)==circuit.net_id(19),"junction and rails")
    check(circuit.connect_wire(42,pin,0)=="duplicate","reverse duplicate")
    lab.power(true)
    lab.drive(45,0)
    check(circuit.output(40)==1 and circuit.output(42)==0,"branch low")
    circuit.cut(103)
    check(circuit.net_id(42)!=circuit.net_id(21) and circuit.output(42)==-1,"split")
    desk.edited()
    check(desk.issues().any(func(i):return i[0]=="提示"),"floating group")
    link(41,pin,103)
    link(38,pin,105)
    link(37,pin,106)
    desk.edited()
    check(circuit.level(42)==-2 and desk.issues().any(func(issue):return issue[2].contains("电源短接")),"rail conflict")
    if view:
        view.refresh()
        main.ui.library.show_network(true)
        var diag = main.ui.library.network
        check(diag.detail.text.contains("电源短接") and diag.detail.text.contains("W105"),"identify fault")
        diag.locate.pressed.emit()
        check(view.focused>=0 and circuit.net_id(view.focused)==circuit.net_id(pin),"focus fault")
        lab.reset()
    circuit.cut(105)
    circuit.cut(106)
    lab.power(false)
    desk.edited()
    desk.record()
    if view:
        await ui_check()
    var saved: Dictionary = desk.snapshot()
    check(desk.save_project(temp),"save v2")
    circuit.clear_links()
    var malformed := saved.duplicate(true)
    malformed.wires.append(malformed.wires[0])
    check(not desk.validate(malformed),"reject duplicate IDs")
    var loaded: bool = desk.load_project(temp)
    check(loaded and desk.snapshot()==saved,"roundtrip IDs and paths")
    DirAccess.remove_absolute(ProjectSettings.globalize_path(temp))
    var old := {"version":1,"firmware":main.DEFAULT_FW,"parts":saved.parts.duplicate(true)}
    old.parts[0][12]=[37,21]
    check(desk.validate(old),"legacy validation")
    desk.restore(old)
    check(circuit.source(41)==21,"legacy links")
    desk.restore(saved)
    # Output PC13 drives PA3 through two intermediate terminals.
    link(42,27,108)
    desk.edited()
    check(desk.issues().any(func(i):return i[0]=="风险"),"potential output collision")
    main._start()
    var deadline := Time.get_ticks_msec()+6000
    var levels := {}
    while Time.get_ticks_msec()<deadline and levels.size()<2:
        await process_frame
        var s: Dictionary = main.mcu.get_peripherals()
        if s.has("gpio_logic") and s.gpio_logic[45]>=0:
            check(s.gpio_logic[3]==s.gpio_logic[45],"resolved IDR")
            levels[s.gpio_logic[3]]=true
    check(levels.size()==2,"shared GPIO net")
    check(circuit.connect_wire(24,42,0)=="locked","running mutation")
    main._open_debugger()
    deadline=Time.get_ticks_msec()+3000
    while not main.debug_paused and Time.get_ticks_msec()<deadline:
        await process_frame
    circuit.cut(108)
    check(main.debug_paused and circuit.net_id(27)==circuit.net_id(42) and circuit.reconnect(108,24,42)=="locked","paused mutation")
    main.debugger._detach()
    main._stop()
    circuit.clear_links()
    parts.remove(parts.items.keys())
    var pins := []
    for i in 30:
        var id: int = parts.add("junction",Vector2((i%10-5)*10,[-20,20,30][int(i/10)]))
        pins.append(parts.items[id].first)
    var serial := 1000
    for group in 3:
        link([24,37,38][group],pins[10*group],serial)
        serial+=1
        var count := 0
        for gap in range(1,10):
            for i in range(10-gap):
                if count<(33 if group==0 else 32):
                    link(pins[10*group+i],pins[10*group+i+gap],serial)
                    serial+=1
                    count+=1
    desk.edited()
    check(desk.leads.size()==100 and desk.groups.size()==3 and parts.items.size()==30,"capacity")
    if view:
        view.refresh()
        check(view.cables.size()==100,"100 live meshes")
        view.focus_wire(1000)
        await capture("net-stress")
    var before: int = view.geometry_updates if view else 0
    main._picked(main.PWM_FW)
    main._start()
    var frames := 0
    deadline = Time.get_ticks_msec()+7000
    while lab.get_tree() and main.ui.timing.views[0].count<2000 and Time.get_ticks_msec()<deadline:
        frames+=1
        await process_frame
    check(main.ui.timing.views[0].count>=2000 and frames>2,"PWM stress timeout")
    main._stop()
    if view:
        check(view.geometry_updates==before,"waveform rebuilt wires")
    print("TOPOLOGY_METRIC frames=",frames," PA0=",main.ui.timing.views[0].count)
    if not errors:
        print("TOPOLOGY_PASS components=30 wires=100 split join save locks PWM")
        if view:
            print("ROUTING_PASS drag style select reconnect hide undo")
    quit(errors)
