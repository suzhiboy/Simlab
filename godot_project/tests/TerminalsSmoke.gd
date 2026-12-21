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
    files.request("source:Digit")
    var trace = ui.pin_trace
    var graph = desk.circuit
    desk.view.select([1])
    trace.refresh()
    assert(trace.rows.size()==8 and trace.rows[4].text.contains("PA4"))
    trace.rows[4].pressed.emit()
    assert(trace.terminal==44 and desk.view.focused==44 and desk.view.selected==[1])
    trace.channel.select(2)
    trace.measure.pressed.emit()
    assert(ui.analyzer.linked[2].terminal==44 and ui.analyzer.selectors[2].selected==4)
    ui.analyzer.hide()
    graph.unplug(44)
    desk.view.refresh()
    trace.refresh()
    assert("断开" in trace.result.text and trace.measure.disabled)
    assert(graph.connect_wire(31,44,0)=="ok")
    trace.refresh()
    assert("错接" in trace.result.text and "PA7" in trace.route.text)
    assert(graph.connect_wire(28,44,0)=="ok")
    trace.refresh()
    ui.analyzer.refresh_links()
    assert(not ui.analyzer.linked[2].valid)
    assert("不确定" in trace.result.text and trace.measure.disabled)
    graph.unplug(44)
    assert(graph.connect_wire(28,44,0)=="ok")
    graph.unplug(47)
    trace.refresh()
    assert("供电" in trace.result.text and "断开" in trace.rows[7].text)
    assert(graph.connect_wire(38,47,0)=="ok")
    desk.view.refresh()
    var panel = ui.code_editor
    panel.open()
    panel.editor.text = panel.editor.text.replace("0x42222222","0x42242222")
    files.request("run_build")
    while files.compiler.job.is_started():
        await process_frame
    assert(not files.compiler.error)
    while not main.serial_text.contains("DIGIT 0") or not ui.registers.has("GPIOA_CRL"):
        await process_frame
    desk.view.select([1])
    trace.refresh()
    trace.rows[4].pressed.emit()
    assert("未配置输出" in trace.result.text)
    var saved = desk.logic
    desk.logic = PackedInt64Array()
    trace.refresh()
    assert("不确定" in trace.result.text)
    desk.logic = saved
    trace.refresh()
    ui.dock.select_page(-1)
    if "--screens" in OS.get_cmdline_user_args():
        for i in 4:
            await process_frame
        await RenderingServer.frame_post_draw
        root.get_texture().get_image().save_png(files.compiler.root.path_join(".build-local/Terminals.png"))
    main._stop()
    files.blank()
    ui.experiments.choose("PWM")
    desk.view.select([1])
    trace.refresh()
    assert(trace.rows.size()==4 and "GND" in trace.rows[3].text)
    trace.rows[1].pressed.emit()
    assert(trace.gpio==1 and trace.terminal==41)
    assert(graph.connect_wire(38,41,0)=="ok")
    trace.refresh()
    assert("冲突" in trace.result.text and trace.measure.disabled)
    graph.unplug(41)
    var board: int = desk.parts.add("breadboard30",Vector2(0,70),0,false)
    var hole: int = desk.parts.items[board].first
    assert(graph.connect_wire(41,hole,0)=="ok" and graph.connect_wire(25,hole+1,0)=="ok")
    desk.view.refresh()
    trace.rows[1].pressed.emit()
    assert("A1" in trace.route.tooltip_text and "E1" in trace.route.tooltip_text and desk.view.focused==41)
    print("TERMINALS_PASS")
    quit()
