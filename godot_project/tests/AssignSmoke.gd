extends SceneTree

func _initialize() -> void:
    run.call_deferred()

func run() -> void:
    var main = load("res://Main.tscn").instantiate()
    root.add_child(main)
    await process_frame
    var files = main.projects
    var ui = main.ui
    var desk = main.desk
    files.blank()
    ui.toggle_wiring()
    var a = ui.auto_wire
    var led = desk.parts.add("led",Vector2(35,30))
    var btn = desk.parts.add("button",Vector2(5,35))
    var pot = desk.parts.add("pot",Vector2(-35,35))
    a.open()
    a.choose_pad(led,25)
    a.choose_pad(btn,25)
    assert("冲突" in a.preview.text and a.get_ok_button().disabled)
    a.choose_pad(btn,26)
    a.choose_pad(pot,28)
    assert(a.links.size()==7)
    if "--screens" in OS.get_cmdline_user_args():
        await process_frame
        await RenderingServer.frame_post_draw
        root.get_texture().get_image().save_png(files.compiler.root.path_join(".build-local/Assign.png"))
    a.hide()
    a.confirmed.emit()
    assert(desk.circuit.source(desk.parts.items[led].first+1)==25)
    desk.travel(-1)
    assert(not desk.parts.items[led].has("signal_pad") and desk.leads.is_empty())
    desk.travel(1)
    var file = files.folder+"/assign.simlab"
    assert(files.save(file) and files.open_path(file))
    assert(desk.parts.items[pot].signal_pad==28 and desk.parts.items[btn].signal_pad==26)
    var invalid = desk.snapshot()
    invalid.assignments[0][1] = 38
    assert(not desk.validate(invalid))
    a.open()
    a.choose_pad(led,21)
    assert("已有其他接线" in a.preview.text)
    a.hide()
    assert(desk.circuit.source(desk.parts.items[led].first+1)==25)
    for index in desk.LESSONS.size():
        files.blank()
        files.request("lesson:"+desk.LESSONS[index])
        desk.set_mode(false)
        var buttons = desk.parts.items.values().filter(func(p): return p.kind=="button")
        assert(a.pins_for(buttons[0])==[38,24] and a.pins_for(buttons[1])==[38,25])
    var b = desk.parts.items.values()[1]
    b.title = "右键"
    b.key = KEY_D
    var id = b.id
    var t = b.first+1
    desk.view.select([id])
    ui.pin_trace.refresh()
    assert("符合" in ui.pin_trace.result.text and "PA1" in ui.pin_trace.route.text)
    if "--screens" in OS.get_cmdline_user_args():
        await process_frame
        await RenderingServer.frame_post_draw
        root.get_texture().get_image().save_png(files.compiler.root.path_join(".build-local/ButtonPins.png"))
    desk.circuit.unplug(t)
    desk.view.refresh()
    a.open()
    assert(a.links.size()==1 and 25 in a.links[0])
    a.hide()
    a.confirmed.emit()
    assert(desk.circuit.source(t)==25)
    desk.travel(-1)
    assert(desk.circuit.source(t)!=25)
    desk.travel(1)
    desk.view.select([id])
    a.open()
    a.choose_pad(id,26)
    assert(a.links.is_empty() and "已有其他接线" in a.preview.text)
    a.hide()
    a.confirmed.emit()
    assert(a.pins_for(desk.parts.items[id])==[38,26] and desk.circuit.source(t)==25)
    assert(files.save(file) and files.open_path(file))
    desk.view.select([id])
    a.open()
    a.choose_pad(id,-1)
    a.hide()
    a.confirmed.emit()
    assert(a.pins_for(desk.parts.items[id])==[38,25])
    var pack = files.folder+"/button.simlabpack"
    assert(files.export_package(pack) and files.import_package(pack))
    assert(a.pins_for(desk.parts.items[id])==[38,25])
    var legacy = files.state()
    legacy.erase("lesson_pads")
    legacy.version = 2
    desk.restore(legacy)
    assert(a.pins_for(desk.parts.items[id]).is_empty())
    assert(a.pins_for(desk.parts.items[id],25)==[38,25])
    var bad = desk.snapshot()
    bad.lesson_pads[0][1] = 38
    assert(not desk.validate(bad))
    print("BUTTON_PINS_PASS")
    print("ASSIGN_PASS")
    quit()
