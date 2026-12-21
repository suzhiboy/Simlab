extends SceneTree

var main
var files
var guide
var desk
var failed := false

func _initialize() -> void:
    run.call_deferred()

func check(ok: bool, label: String) -> void:
    if not ok:
        failed = true
        push_error(label)

func until(test: Callable, label: String) -> void:
    var end := Time.get_ticks_msec()+3500
    while not test.call() and Time.get_ticks_msec()<end:
        await process_frame
    check(test.call(),label)

func capture(name: String, viewport) -> void:
    if desk.view and "--screens" in OS.get_cmdline_user_args():
        for i in 5:
            await process_frame
        await RenderingServer.frame_post_draw
        viewport.get_texture().get_image().save_png(main.projects.compiler.root.path_join(".build-local/"+name+".png"))

func run() -> void:
    main = load("res://Main.tscn").instantiate()
    root.add_child(main)
    current_scene = main
    desk = main.desk
    files = main.projects
    guide = main.ui.experiments
    await process_frame
    guide.choose("Digit")
    var scope = main.ui.analyzer
    var view = desk.view
    var probe
    check(scope.endpoint_pins(44)==PackedInt32Array([4]),"e mapped to PA4")
    check(scope.endpoint_pins(47).is_empty(),"ground")
    if view:
        for i in 4:
            await process_frame
        probe = main.ui.library.network.probe
        var pos: Vector2 = view.screen(44)
        for down in [true,false]:
            var event := InputEventMouseButton.new()
            event.button_index = MOUSE_BUTTON_LEFT
            event.pressed = down
            event.position = pos
            view.handle(event)
        check(probe.is_visible_in_tree() and probe.terminal==44 and not probe.send.disabled,"3D endpoint click")
        check(desk.leads.size()==8,"click kept wires")
        probe.search.text_changed.emit("missing")
        check(probe.results.disabled,"no matches")
        probe.search.text = "PA4"
        probe.search.text_changed.emit("PA4")
        check(probe.results.get_item_id(0)==28,"find pad")
        probe.search.text = "数码管#1.e"
        probe.search.text_changed.emit(probe.search.text)
        check(probe.results.get_item_id(0)==44,"find module")
        probe.results.item_selected.emit(0)
        probe.channel.select(2)
        await capture("probe",root)
        probe.send.pressed.emit()
    else:
        scope.bind_endpoint(2,44,4)
    check(scope.visible and scope.selectors[2].selected==4 and scope.trigger_pin.selected==2,"send CH3")
    scope.hide()
    if failed:
        quit(1)
        return
    main._start()
    await until(func(): return guide.step==1,"initial")
    main.session.send_uart("9".to_utf8_buffer())
    await until(func(): return guide.step==2,"nine")
    scope._arm()
    main.session.send_uart("8".to_utf8_buffer())
    await until(func(): return scope.held and scope.fired>=0 and guide.step==3,"PA4 rising")
    scope.open()
    await capture("probe-scope",scope)
    scope.hide()
    main._stop()
    desk.circuit.unplug(44)
    desk.edited()
    desk.record()
    check(not scope._available(2),"disconnected")
    if view:
        view.focus_wire(-1,44)
        check(probe.send.disabled and probe.note.text.contains("无可采样"),"explain missing GPIO")
    main._start()
    await until(func(): return guide.step==1,"restart")
    main.session.send_uart("8".to_utf8_buffer())
    await until(func(): return guide.hint.text.contains("PA4 已输出") and desk.parts.state(1)==111,"pin high but e dark")
    main._stop()
    desk.travel(-1)
    check(scope._available(2) and scope.selectors[2].selected==4,"undo")
    main._start()
    await until(func(): return guide.step==1,"restored start")
    main.session.send_uart("8".to_utf8_buffer())
    await until(func(): return desk.parts.state(1)==127 and scope.live[4]==1,"restored e")
    main._stop()
    check(desk.circuit.reconnect(5,31,44)=="ok","rewire")
    desk.edited()
    desk.record()
    check(scope.selectors[2].selected==7,"follow PA7")
    desk.travel(-1)
    check(scope.selectors[2].selected==4,"undo PA4")
    check(desk.circuit.connect_wire(31,44,0)=="ok","second GPIO")
    desk.edited()
    if view:
        main.ui.library.show_network(true)
        view.focus_wire(-1,44)
        check(probe.send.disabled and probe.gpio.item_count==3,"must choose")
        probe.gpio.select(2)
        probe.gpio.item_selected.emit(2)
        probe.send.pressed.emit()
        check(scope.selectors[2].selected==7,"explicit PA7")
        scope.hide()
    check(scope.endpoint_pins(44)==PackedInt32Array([4,7]),"candidates")
    scope.selectors[2].select(0)
    scope.selectors[2].item_selected.emit(0)
    check(scope.linked.is_empty(),"manual override")
    scope.bind_endpoint(1,44,4)
    scope.hide()
    files.blank()
    check(scope.linked.is_empty(),"clear links")
    if not failed:
        print("PROBE_PASS PA4 CH3 trigger disconnect undo remap select")
    quit(int(failed))
