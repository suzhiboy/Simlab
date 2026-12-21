extends SceneTree

var main
var panel
var debug
var bare := "user://uart-%d-%d.bin" % [OS.get_process_id(),Time.get_ticks_usec()]

func _initialize() -> void:
    _run.call_deferred()

func _check(ok: bool, label: String) -> bool:
    if not ok:
        printerr("UART_PANEL_FAIL ",label," ",main.ui.status.text," ",panel.headline.text)
        main._stop()
        quit(2)
    return ok

func _wait(test: Callable, label: String) -> bool:
    var deadline := Time.get_ticks_msec()+4000
    while not test.call() and Time.get_ticks_msec() < deadline:
        await process_frame
    return _check(test.call(),label)

func _ready_data() -> bool:
    return main.ui.registers.get("sent_tx",0) == 4 and main.serial_text == "OK\n"

func _press(key: Key) -> void:
    var event := InputEventKey.new()
    event.pressed = true
    event.keycode = key
    main._unhandled_key_input(event)

func _run() -> void:
    main = load("res://Main.tscn").instantiate()
    root.add_child(main)
    await process_frame
    panel = main.ui.uart_panel
    debug = main.debugger
    _press(KEY_F4)
    await process_frame
    if not _check(panel.visible and panel.replay.disabled and not panel.lesson.disabled,"open F4"): return
    panel.lesson.pressed.emit()
    await process_frame
    if not _check(main.ui.uart_lesson and not main.active and not panel.visible,"lesson selection"): return
    _press(KEY_F5)
    if not await _wait(_ready_data,"UART output"): return
    if not _check(main.ui.uart_detail.visible and main.ui.tx_first.text.contains("TE = 0") and main.ui.tx_latest.text.contains("TE = 1"),"sidebar"): return
    main.ui.diagnose.pressed.emit()
    for i in 6:
        await process_frame
    if not _check(panel.visible and panel.lesson.disabled and not panel.replay.disabled,
        "running panel visible=%s lesson_disabled=%s replay_disabled=%s"%[panel.visible,panel.lesson.disabled,panel.replay.disabled]): return
    if not _check(panel.rows[2][0].text == "TE = 0" and panel.rows[2][1].text == "TE = 1","historical TE"): return
    if not _check(panel.instruction.text.contains("USART1_DR = '?'") and panel.transaction.text.contains("0x3F"),"wrong source or byte"): return
    if DisplayServer.get_name() != "headless":
        if not _check(panel.size.x <= root.size.x and panel.size.y <= root.size.y and main.ui.root.size.x <= root.size.x,"layout overflow"): return
    var target: int = panel.pc
    main._clear()
    if not _check(main.ui.registers.sent_tx == 4 and panel.visible and main.serial_text.is_empty(),"clear erased incident"): return
    debug._bp_address.text = "0x0800FFFE"
    debug._raw_breakpoint()
    panel.replay.pressed.emit()
    if not await _wait(func(): return main.debug_paused and debug._pc == target and not debug._waiting,"replay breakpoint"): return
    if not _check(debug.visible and debug._breakpoints.has(0x0800fffe) and main.ui.status.text == "断点命中" and main.ui.registers.dropped_tx == 0 and not main.ui.registers.has("first_uart"),"stop before write"): return
    if not _check(debug._hint.text.contains("F11") and debug._bp_address.text == "0x%08X" % target,"replay guide"): return
    debug._step.pressed.emit()
    if not await _wait(func(): return main.ui.registers.get("dropped_tx",0) == 1,"single step"): return
    if not _check(main.ui.registers.first_uart.pc == target and main.ui.registers.sent_tx == 0,"reproduction"): return
    debug.resume_execution()
    if not await _wait(_ready_data,"resume"): return
    debug._detach()
    main._stop()
    panel.open()
    if not _check(panel.pc == target and not panel.lesson.disabled,"stopped history"): return
    panel.hide()
    var file := FileAccess.open(bare,FileAccess.WRITE)
    file.store_buffer(FileAccess.get_file_as_bytes("res://firmware/uart_lab.bin"))
    file.close()
    main._picked(bare)
    main._start()
    if not await _wait(_ready_data,"raw BIN"): return
    panel.open()
    if not _check(panel.pc == target and panel.source.text.contains("无匹配") and not panel.replay.disabled,"raw fallback"): return
    file = FileAccess.open(bare,FileAccess.WRITE)
    file.store_buffer(FileAccess.get_file_as_bytes(main.BACKUP_FW))
    file.close()
    panel.replay.pressed.emit()
    if not _check(main.active and main.ui.notice.visible and main.serial_text == "OK\n","changed image replay"): return
    main._stop()
    main._example()
    panel.open()
    if not _check(panel.pc == 0 and panel.replay.disabled and not main.ui.uart_lesson,"stale incident"): return
    panel.hide()
    main._start()
    if not await _wait(func(): return main.ui.registers.get("sent_tx",0)>0,"normal transmit"): return
    panel.open()
    if not _check(panel.replay.disabled and panel.headline.text.contains("已观察到"),"healthy UART"): return
    main._stop()
    print("UART_PANEL_PASS history TE=0->1 exact-PC F11 resume raw-BIN firmware-change normal")
    quit(0)

func _finalize() -> void:
    if FileAccess.file_exists(bare):
        DirAccess.remove_absolute(ProjectSettings.globalize_path(bare))
