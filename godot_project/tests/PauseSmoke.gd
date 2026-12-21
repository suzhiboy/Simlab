extends SceneTree

func _initialize() -> void:
    run.call_deferred()

func run() -> void:
    var main = load("res://Main.tscn").instantiate()
    root.add_child(main)
    await process_frame
    var files = main.projects
    var panel = main.ui.code_editor
    var model: String = "simlab.board.cross" if "--cross" in OS.get_cmdline_user_args() else main.desk.parts.Profile.ID
    files.create_from_wizard(0,"Multi",model)
    assert(main.desk.parts.board_id==model)
    panel.open()
    var bar = panel.debug_bar
    var code: CodeEdit = panel.editor
    var debug = main.debugger
    panel._choose_file(2)
    panel.editor.text = panel.editor.text.replace("250u","100u")
    assert(panel.save())
    panel._choose_file(0)
    bar.toggle_point(5)
    panel._choose_file(1)
    bar.toggle_point(11)
    panel.compile_and_run(false)
    while files.compiler.job.is_started():
        await process_frame
    files.compiler.report.hide()
    assert(debug._breakpoints.size()==2)
    var key := InputEventKey.new()
    key.pressed = true
    key.keycode = KEY_F5
    for hit in 3:
        root.push_input(key)
        while not main.debug_paused or debug._waiting:
            await process_frame
        await process_frame
        assert(panel.visible and bar.controls.visible)
        code = panel.editor
        if hit==1:
            assert(bar.relative_file()=="main.c" and code.is_line_executing(5))
        if hit==2:
            assert(bar.relative_file()=="drivers/led.c" and code.is_line_executing(11))
    while not "interval_ms = 100" in bar.watch.text:
        await process_frame
    if "--screens" in OS.get_cmdline_user_args():
        await RenderingServer.frame_post_draw
        root.get_texture().get_image().save_png(files.compiler.root.path_join(".build-local/Pause.png"))
    key.keycode = KEY_F9
    root.push_input(key)
    assert(debug._breakpoints.size()==1)
    root.push_input(key)
    assert(debug._breakpoints.size()==2)
    key.keycode = KEY_F12
    root.push_input(key)
    assert(main.ui.analyzer.visible)
    main.ui.analyzer.hide()
    var pc = debug._pc
    key.keycode = KEY_F11
    root.push_input(key)
    while debug._waiting:
        await process_frame
    assert(main.debug_paused and debug._pc!=pc)
    key.keycode = KEY_F5
    key.shift_pressed = true
    root.push_input(key)
    assert(not main.active and not bar.controls.visible and code.get_executing_lines().is_empty())
    code.text += "\n// keep changes"
    var dirty := code.text
    key.shift_pressed = false
    for hit in 2:
        root.push_input(key)
        while not main.debug_paused or debug._waiting:
            await process_frame
    assert(bar.snapshot.visible and bar.snapshot.is_line_executing(5))
    assert(code.text==dirty and panel.is_dirty())
    key.keycode = KEY_F8
    root.push_input(key)
    assert(debug.visible)
    debug.hide()
    main._stop()
    assert(code.text==dirty and code.editable and panel.is_dirty())
    debug._replace_breakpoints(PackedInt64Array())
    main._start()
    while main.ui.analyzer.traces[45].count<5:
        await process_frame
    var trace = main.ui.analyzer.traces[45]
    var last: int = trace.count-1
    assert(abs(trace.times[last]-trace.times[last-1]-100000)<=1)
    main._stop()
    var bin: String = files.folder.path_join("no-map.bin")
    assert(main.mcu.write_atomic(bin,FileAccess.get_file_as_bytes(main.fw_path.get_basename()+".bin")))
    main._picked(bin)
    main._open_debugger()
    debug.hide()
    main._start()
    while not main.debug_paused or debug._waiting:
        await process_frame
    panel.open()
    assert("PC 0x" in panel.status.text and "无对应源码行" in panel.status.text)
    assert(code.get_executing_lines().is_empty() and code.text==dirty)
    main._stop()
    print("PAUSE_PASS SysTick driver F11 F12 F8 dirty PC13=100000 unmapped BIN")
    quit()
