extends SceneTree

var main
var lab
var parts
var view
var library
var errors := 0

func _initialize() -> void:
    run.call_deferred()

func check(ok: bool, message: String) -> void:
    if not ok:
        push_error(message)
        errors += 1

func link(pad: int, pin: int) -> void:
    check(lab.circuit.begin_drag(pad) and lab.circuit.drop_on(pin)=="ok","link %d -> %d"%[pad,pin])

func mouse(point: Vector2, down: bool, motion := false, shift := false) -> void:
    var event
    if motion:
        event = InputEventMouseMotion.new()
        event.relative = Vector2(18,0)
    else:
        event = InputEventMouseButton.new()
        event.pressed = down
        event.button_index = 1
    event.shift_pressed = shift
    event.button_mask = 1 if down else 0
    event.position = point
    root.push_input(event,true)
    await process_frame

func key(code: Key, ctrl := false) -> void:
    var event := InputEventKey.new()
    event.keycode = code
    event.ctrl_pressed = ctrl
    event.pressed = true
    root.push_input(event,true)
    await process_frame
    event.pressed = false
    root.push_input(event,true)
    await process_frame

func screen(x: float,z: float) -> Vector2:
    return lab.get_global_transform_with_canvas()*lab._project(Vector3(x,-7.25,z))

func capture(name: String) -> void:
    if "--screens" in OS.get_cmdline_user_args():
        for i in 4:
            await process_frame
        await RenderingServer.frame_post_draw
        root.get_texture().get_image().save_png(ProjectSettings.globalize_path("res://../.build-local/"+name+".png"))

func edit() -> void:
    await key(KEY_F7)
    for i in 6:
        await process_frame
    library = main.ui.library
    view = lab.wiring
    check(library.visible and lab.editing,"F7")
    library.filter.text = "探针"
    library._filter()
    check(not library.cards.led.visible and library.cards.probe.visible,"search")
    library.filter.clear()
    library._filter()
    view.example()
    await capture("library")
    var angles: Vector2 = lab.angles
    var start := screen(-10,25)
    var end := screen(-30,25)
    var before: Vector3 = view.endpoint(40)
    await mouse(start,true)
    await mouse(end,true,true)
    check(view.endpoint(40).x==before.x-20 and view.wires[40].visible,"live lead")
    await mouse(end,false)
    check(parts.items[1].pos==Vector2(-30,25),"move")
    await key(KEY_Q)
    check(parts.items[1].turns==1 and view.endpoint(40).z!=before.z,"rotation")
    parts.properties(1,"test",Color.BLUE)
    check(library.title.text=="test" and library.tint.color==Color.BLUE,"properties")
    library._command("reset")
    check(parts.items[1].title=="LED 模块","defaults")
    await mouse(screen(10,25),true,false,true)
    await mouse(screen(10,25),false)
    check(view.selected.size()==2,"multiselect")
    await key(KEY_D,true)
    check(parts.items.size()==4 and view.selected.size()==2 and lab.circuit.source(parts.items[3].first)==-1,"copy")
    await key(KEY_DELETE)
    check(parts.items.size()==2 and lab.circuit.source(40)==37,"delete copies")
    await mouse(end,true)
    await mouse(screen(0,0),true,true)
    await key(KEY_ESCAPE)
    await mouse(screen(0,0),false)
    check(parts.items[1].pos==Vector2(-30,25),"cancel")
    library.category.select(3)
    library._filter()
    check(not library.cards.led.visible and library.cards.button.visible,"category")
    library.category.select(0)
    library._filter()
    library.collapse.pressed.emit()
    await process_frame
    check(not library.column.visible,"collapse")
    library.collapse.pressed.emit()
    for i in 4:
        await process_frame
    var card: Vector2 = library.cards.led.get_global_rect().get_center()
    await mouse(card,true)
    await mouse(card+Vector2(20,0),true,true)
    await mouse(screen(35,25),true,true)
    await mouse(screen(35,25),false)
    check(parts.items.size()==3,"palette drag")
    library.repeat.button_pressed = true
    library.cards.probe.pressed.emit()
    for x in [-40,40]:
        await mouse(screen(x,-20),true)
        await mouse(screen(x,-20),false)
    await key(KEY_ESCAPE)
    check(lab.angles==angles,"editor changed camera")
    check(parts.items.size()==5 and view.placing=="","repeat")
    library.repeat.button_pressed = false
    library.cards.button.pressed.emit()
    check(parts.items.size()==6 and lab.circuit.begin_drag(parts.items[view.selected[0]].first),"button contact")
    check(lab.circuit.drop_on(24)=="rail","COM requires a rail")
    parts.remove(parts.items.keys())
    view.example()
    check(parts.items.size()==2 and not view.wires.has(40) and lab.circuit.source(40)==-1,"recreate example")
    if not errors:
        print("PART_EDITOR_PASS move rotate copy delete drag repeat")

func run() -> void:
    main = load("res://Main.tscn").instantiate()
    root.add_child(main)
    current_scene = main
    lab = main.ui.lab
    parts = lab.parts
    for i in 5:
        await process_frame
    if lab.board:
        await edit()
    lab.circuit.clear_links()
    var a: Dictionary = parts.items.values()[0]
    check(parts.add("led",Vector2.ZERO,0,false)==-1 and parts.add("led",a.pos,0,false)==-1,"collision")
    for i in 18:
        var pos := Vector2(-40+20*(i%5),[-35,-20,20,35][int(i/5)])
        check(parts.add(["led","probe","button","switch"][i%4],pos)>0,"capacity")
    check(parts.items.size()==20,"20 parts")
    var b: Dictionary = parts.items.values()[2]
    link(21,a.first)
    link(38,a.first+1)
    link(24,b.first)
    link(38,b.first+1)
    lab.power(true)
    for level in [0,1]:
        lab.drive(45,level)
        lab.drive(0,1-level)
        check(parts.state(a.id)==level and parts.state(b.id)==1-level,"independent LEDs")
    link(25,b.first)
    lab.drive(1,1)
    check(parts.state(b.id)==1,"rewire")
    var layout: Dictionary = parts.items.duplicate(true)
    if lab.board:
        view.refresh()
        lab.zoom = 0.71
        lab.update_camera()
        view.select([b.id])
        view.message = ""
        await capture("capacity")
    for i in 2:
        main._start()
        var deadline := Time.get_ticks_msec()+4000
        while not main.driven and Time.get_ticks_msec()<deadline:
            await process_frame
        check(main.driven and parts.state(a.id)==int(main.high),"firmware LED")
        main._stop()
        check(parts.items==layout and lab.circuit.source(b.first)==25,"restart layout")
    link(24,b.first)
    main._picked(main.PWM_FW)
    var combinations := {}
    var observe := func(pin: int, high: bool, _time: int):
        if pin in [0,45]:
            var index: int = a.id if pin==45 else b.id
            if parts.state(index)!=int(high):
                check(false,"GPIO delivery")
            combinations[parts.state(a.id)*2+parts.state(b.id)] = true
    main.mcu.connect("pin_changed",observe)
    main._start()
    var until := Time.get_ticks_msec()+5000
    while combinations.size()<4 and Time.get_ticks_msec()<until:
        await process_frame
    main._stop()
    main.mcu.disconnect("pin_changed",observe)
    check(combinations.size()==4 and parts.items==layout,"PWM firmware independent LED states")
    parts.remove([b.id])
    check(lab.circuit.source(b.first)==-1 and lab.circuit.source(a.first)==21,"unlink only deleted")
    if errors==0:
        print("PARTS_PASS instances=20 gpio=PC13+PA0 rewire restart")
    quit(errors)
