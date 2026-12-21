extends SceneTree

var main
var failed := false

func _initialize() -> void:
    run.call_deferred()

func check(ok: bool, label: String) -> void:
    if not ok:
        failed = true
        push_error("Terminal: "+label)

func wait_until(test: Callable, label: String) -> void:
    var end := Time.get_ticks_msec()+4000
    while not test.call() and Time.get_ticks_msec()<end:
        await process_frame
    check(test.call(),label)

func run() -> void:
    main = load("res://Main.tscn").instantiate()
    root.add_child(main)
    current_scene = main
    await process_frame
    var panel = main.ui.terminal
    panel.open()
    panel.lesson.pressed.emit()
    check(main.fw_path.ends_with("uart_led.elf") and not main.active,"lesson")
    main._start()
    await wait_until(func(): return main.serial_text=="READY\n","boot")
    panel.open()
    panel.draft.text = "1"
    panel.ending.select(3)
    panel.draft.text_submitted.emit("1")
    await wait_until(func(): return main.serial_text.ends_with("LED ON\n") and not main.high and main.ui.registers.get("read_rx",0)==3,"text CRLF")
    panel.encoding.select(1)
    panel.encoding.item_selected.emit(1)
    panel.ending.select(0)
    for bad in ["1","3G","-1","AA".repeat(4097)]:
        panel.draft.text = bad
        panel.submit()
        check(panel.queued==3 and panel.draft.text==bad,"invalid HEX")
    panel.draft.text = "3F 30"
    panel.send.pressed.emit()
    await wait_until(func(): return main.serial_text=="READY\nLED ON\nLED ON\nLED OFF\n" and main.high and main.ui.registers.get("read_rx",0)==5,"hex and query")
    if main.ui.lab.board:
        check(main.ui.root.size.x<=root.size.x and panel.size.x<=root.size.x and panel.size.y<=root.size.y,"viewport")
        if "--screens" in OS.get_cmdline_user_args():
            await RenderingServer.frame_post_draw
            root.get_texture().get_image().save_png(ProjectSettings.globalize_path("res://../.build-local/terminal.png"))
    panel.hide()
    main._open_debugger()
    await wait_until(func(): return main.session.is_paused(),"pause")
    panel.open()
    panel.draft.text = "31"
    panel.submit()
    check(panel.draft.text=="31" and panel.queued==5 and not main.session.send_uart("1".to_utf8_buffer()),"pause draft")
    panel.hide()
    var debug = main.debugger
    for i in debug._source.get_line_count():
        if debug._source.get_line(i).contains("command = (uint8_t)USART1_DR"):
            debug._source.set_caret_line(i)
            key(KEY_F9)
            break
    check(debug._breakpoints.size()==1,"RX line breakpoint")
    key(KEY_F5)
    await wait_until(func(): return not main.debug_paused and not main.session.command_pending(),"resume")
    panel.open()
    panel.submit()
    panel.hide()
    await wait_until(func(): return main.debug_paused and debug._breakpoints.has(debug._pc),"stop before DR")
    check(main.session.get_peripherals().get("read_rx")==5,"pending byte")
    key(KEY_F11)
    await wait_until(func(): return main.debug_paused and not debug._waiting,"step")
    key(KEY_F5)
    await wait_until(func(): return main.serial_text.ends_with("LED ON\n") and main.session.get_peripherals().get("read_rx")==6,"resume read")
    panel.draft.text = "31"
    main.debugger._detach()
    main._stop()
    main._picked("res://firmware/uart_led.bin")
    check(panel.queued==0 and not main.session.send_uart("1".to_utf8_buffer()),"stop")
    main._start()
    await wait_until(func(): return main.serial_text=="READY\n","restart")
    panel.open()
    panel.submit()
    await wait_until(func(): return main.serial_text=="READY\nLED ON\n","BIN")
    main._stop()
    if not failed:
        print("TERMINAL_PASS ELF BIN CRLF HEX query pause restart")
    quit(int(failed))

func key(code: Key) -> void:
    var event := InputEventKey.new()
    event.pressed = true
    event.keycode = code
    main.debugger.window_input.emit(event)
