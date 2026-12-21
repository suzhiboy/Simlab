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
    files.request("tutorial")
    var led = desk.parts.items[4]
    var trace = ui.pin_trace
    desk.view.select([4])
    trace.refresh()
    assert("断开" in trace.result.text and trace.measure.disabled)
    var pair = ui.first_lab.holes.duplicate()
    var graph = desk.circuit
    assert(graph.connect_wire(25,pair[1],0)=="ok")
    desk.view.refresh()
    trace.refresh()
    assert("错接" in trace.result.text and "PA1" in trace.route.text)
    graph.unplug(pair[1])
    assert(graph.connect_wire(pair[0],pair[1],0)=="ok")
    desk.view.refresh()
    trace.refresh()
    assert("PC13" in trace.route.text and "B28" in trace.route.tooltip_text)
    assert(trace.mode_for(45,{"GPIOC_CRH":0x44444444})=="浮空输入")
    main._start()
    while not main.blink or ui.analyzer.traces[45].count<5:
        await process_frame
    desk.view.select([4])
    trace.refresh()
    desk.lab.frame_board(3)
    assert(trace.is_visible_in_tree())
    assert("输出" in trace.state.text and "翻转" in trace.result.text)
    if "--screens" in OS.get_cmdline_user_args():
        await process_frame
        await RenderingServer.frame_post_draw
        root.get_texture().get_image().save_png(files.compiler.root.path_join(".build-local/PinTrace.png"))
    trace.measure.pressed.emit()
    assert(ui.analyzer.linked[0].terminal==led.first+1)
    ui.analyzer.hide()
    main._stop()
    trace.refresh()
    assert("未运行" in trace.state.text)
    print("PINTRACE_PASS")
    quit()
