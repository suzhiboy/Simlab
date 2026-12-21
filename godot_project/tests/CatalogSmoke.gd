extends SceneTree
func _initialize():
    run.call_deferred()
func run():
    var main = load("res://Main.tscn").instantiate()
    root.add_child(main)
    current_scene=main
    await process_frame
    var files=main.projects
    if not files.isolated or not main.ui.lab.board:
        quit(2)
        return
    files.blank()
    main.ui.toggle_wiring()
    for i in 5:
        await process_frame
    var desk=main.desk
    var library=main.ui.library
    var pins={"digit":24,"rgb":25,"servo":30,"quad":10,"keypad":26,"pot":38,"dmm":27,"sht":37,"oled":28}
    for kind in pins:
        library.cards[kind].pressed.emit()
        await process_frame
        if desk.view.selected.size()!=1:
            push_error("missing selection "+kind)
            quit(3)
            return
        var id=desk.view.selected[0]
        var p=desk.parts.items[id]
        library.title.text="test-"+kind
        library._rename()
        desk.circuit.begin_drag(p.first)
        if desk.circuit.drop_on(pins[kind])!="ok" or p.title!="test-"+kind or p.kind!=kind:
            push_error("part edit failed "+kind)
            quit(4)
            return
        desk.edited()
        desk.record()
    var file=files.folder+"/catalog.simlab"
    var before=desk.snapshot()
    var ok=files.save(file) and files.open_path(file) and desk.leads.size()==9 and desk.snapshot().parts==before.parts and desk.snapshot().wires==before.wires
    if ok:
        print("CATALOG_PASS 9 components create rename wire reopen")
    else:
        push_error("catalog save failed "+files.store.error)
    if not ok:
        quit(5)
        return
    if not files.open_path("res://examples/PC13.simlab"):
        quit(6)
        return
    main.ui.terminal._lesson()
    main._start()
    var end=Time.get_ticks_msec()+2000
    while not main.serial_text.contains("READY") and Time.get_ticks_msec()<end:
        await process_frame
    for value in [1,0]:
        main.ui.terminal.draft.text=str(value)
        main.ui.terminal.submit()
        end=Time.get_ticks_msec()+2000
        while (not main.driven or main.high==bool(value) or desk.parts.state(1)!=value) and Time.get_ticks_msec()<end:
            await process_frame
        if not main.driven or main.high==bool(value) or desk.parts.state(1)!=value:
            push_error("LED mismatch")
            quit(7)
            return
    main._stop()
    print("CATALOG_IO_PASS board and external LEDs")
    quit(0)
