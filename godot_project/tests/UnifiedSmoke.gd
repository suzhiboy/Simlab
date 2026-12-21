# Exercise the deployed Main scene, not just a standalone panel.
extends SceneTree

var main
var panel
var state := {}
var sandbox := "user://debug-smoke-%d-%d" % [OS.get_process_id(), Time.get_ticks_usec()]
var bare := sandbox + "/bare.bin"
var local_elf := sandbox + "/blink_uart.elf"
var index := sandbox + "/blink_uart.debug.json"
var source := sandbox + "/source/blink_uart.c"

func _copy(from: String, to: String) -> void:
    var out := FileAccess.open(to, FileAccess.WRITE)
    out.store_buffer(FileAccess.get_file_as_bytes(from))
    out.close()

func _initialize() -> void:
    _run.call_deferred()

func _check(ok: bool, label: String) -> bool:
    if not ok:
        printerr("UNIFIED_SMOKE_FAIL ", label, " ", state, " ", main.ui.status.text)
        main._stop()
        quit(2)
    return ok

func _wait(condition: Callable, label: String) -> bool:
    var deadline := Time.get_ticks_msec() + 8000
    while not condition.call() and Time.get_ticks_msec() < deadline:
        await process_frame
    return _check(condition.call(), label)

func _key(code: Key, shift := false) -> void:
    var key := InputEventKey.new()
    key.pressed = true
    key.keycode = code
    key.shift_pressed = shift
    panel.window_input.emit(key)

func _line(statement: String) -> int:
    for i in panel._source.get_line_count():
        if panel._source.get_line(i).strip_edges() == statement:
            return i
    return -1

func _stopped() -> bool:
    return main.debug_paused and panel._paused and not panel._waiting

func _run() -> void:
    main = load("res://Main.tscn").instantiate()
    root.add_child(main)
    await process_frame
    panel = main.debugger
    main.mcu.connect(&"debug_state", func(s): state = s)
    main.ui.debug_button.pressed.emit()
    var line := _line("blink_count++;")
    if not _check(line >= 0 and panel.visible and panel._watch_items.has(0), "sample symbols"): return
    var target: int = panel._line_starts["blink_uart.c:%d" % (line+1)]
    panel._watch_items[0].select(0)
    panel._remove_watch()
    _key(KEY_F5)
    if not await _wait(_stopped, "start from panel"): return
    if not _check(panel._watch_items.is_empty(), "removed watch restored on launch"): return
    _key(KEY_F5, true)
    if not _check(not main.active, "stop from panel"): return
    panel._watch_picker.select(0)
    panel._add_watch()
    main._start()
    if not await _wait(_stopped, "watch reload"): return
    if not _check(panel._watch_items.has(0), "selected watch lost"): return
    main._stop()
    if not _check(DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(sandbox + "/source")) == OK, "scratch dir"): return
    _copy(main.BACKUP_FW, bare)
    main._picked(bare)
    if not _check(not main.active and panel._rows.is_empty(), "raw selection started or retained symbols"): return
    panel._bp_address.text = "0x%08X" % target
    panel._raw_breakpoint()
    panel.close_requested.emit()
    for attempt in 2:
        main.ui.run_button.pressed.emit()
        if not await _wait(_stopped, "raw entry"): return
        if not _check(not panel.visible and main.ui.status.text == "已暂停" and main.ui.open_button.disabled and not main.ui.run_button.disabled, "hidden pause"): return
        main.ui.run_button.pressed.emit()
        if not await _wait(func(): return _stopped() and panel._pc == target, "raw breakpoint"): return
        if not _check(main.ui.status.text == "断点命中" and panel._breakpoints.size() == 1, "raw restart"): return
        main._stop()
    # Change the source after selecting a valid ELF. Launch must revalidate
    # it and retire the line breakpoint, leaving explicit addresses intact.
    _copy(main.DEFAULT_FW, local_elf)
    _copy("res://firmware/blink_uart.debug.json", index)
    _copy("res://firmware/source/blink_uart.c", source)
    main._picked(local_elf)
    panel._source.set_caret_line(line)
    _key(KEY_F9)
    panel._bp_address.text = "0x%08X" % (target + 4)
    panel._raw_breakpoint()
    if not _check(panel._breakpoints.size() == 2, "raw and mapped points"): return
    var changed := FileAccess.open(source, FileAccess.WRITE)
    changed.store_string("// changed after build")
    changed.close()
    main._start()
    if not await _wait(_stopped, "changed source"): return
    if not _check(panel._source.text.is_empty() and panel._rows.is_empty() and panel._breakpoints == PackedInt64Array([target + 4]), "stale source or breakpoint"): return
    main._stop()
    main._picked(main.PWM_FW)
    main._open_debugger()
    line = _line("REG(TIM3+0x10) = 0;")
    if not _check(panel._breakpoints.is_empty() and line >= 0, "image switch"): return
    panel._source.set_caret_line(line)
    _key(KEY_F9)
    _key(KEY_F5)
    if not await _wait(_stopped, "PWM entry"): return
    _key(KEY_F5)
    if not await _wait(func(): return _stopped() and state.reason == "breakpoint", "TIM3 breakpoint"): return
    var peripheral: Dictionary = main.mcu.get_peripherals()
    if not _check(peripheral.ACTIVE_VECTOR == 45 and (int(state.xpsr) & 511) == 45 and panel._source.is_line_executing(line), "TIM3 context"): return
    var edges: int = main.ui.timing.views[0].count
    var first: int = state.time_us
    var before: String = main.serial_text
    await create_timer(0.15).timeout
    if not _check(edges > 400 and main.ui.timing.views[0].count == edges and main.mcu.get_peripherals() == peripheral and main.ui.registers == peripheral and main.serial_text == before, "peripherals advanced while paused"): return
    _key(KEY_F11)
    if not await _wait(_stopped, "TIM3 instruction step"): return
    if not _check(state.reason == "step" and state.time_us - first <= 1, "virtual time advanced while paused"): return
    _key(KEY_F10)
    if not await _wait(_stopped, "TIM3 source step"): return
    if not _check(state.reason == "source_step" and main.ui.registers.ACTIVE_VECTOR == 45, "lost handler"): return
    _key(KEY_F5)
    if not await _wait(func(): return _stopped() and state.reason == "breakpoint", "second TIM3 hit"): return
    if not _check(abs(state.time_us-first-250000) < 10 and main.ui.timing.views[0].count > edges and main.serial_text.contains("LED ON") and main.driven and not main.high, "resume PWM + LED"): return
    print("TIM3_BREAK_PASS vector=45 time_us=", first, "->", state.time_us, " pa0_edges=", edges, "->", main.ui.timing.views[0].count)
    panel._detach()
    if not await _wait(func(): return main.uart_ok and main.blink and main.ui.status.text == "运行中", "detach"): return
    main._stop()
    main._open_debugger()
    panel._replace_breakpoints(PackedInt64Array())
    main._start()
    if not await _wait(_stopped, "restart with debugger"): return
    _key(KEY_F5)
    if not await _wait(func(): return not main.debug_paused and main.uart_bytes > 0, "resume"): return
    _key(KEY_F6)
    if not await _wait(_stopped, "manual pause"): return
    panel._detach()
    if not await _wait(func(): return not main.debug_paused, "manual detach"): return
    main._open_debugger()
    if not await _wait(_stopped, "attach while running"): return
    main._stop()
    print("UNIFIED_SMOKE_PASS watch raw-restart hidden-pause TIM3 F9 F11 F10 PWM UART PC13")
    quit(0)

func _finalize() -> void:
    for path in [bare, local_elf, index, source, sandbox + "/source", sandbox]:
        var absolute := ProjectSettings.globalize_path(path)
        if FileAccess.file_exists(path) or DirAccess.dir_exists_absolute(absolute):
            DirAccess.remove_absolute(absolute)
