extends SceneTree

class MinimalMcu extends Node:
    @warning_ignore("unused_signal")
    signal debug_state(state)
    func debug_enable(_enabled): return true
    func debug_pause(): return true
    func debug_continue(): return true

func _initialize() -> void:
    _run.call_deferred()

func _run() -> void:
    var main = load("res://Main.tscn").instantiate()
    root.add_child(main)
    if main.session.get_script().resource_path!="res://SimulationSession.cs":
        push_error("Expected C# session")
        quit(2)
        return
    var features: Dictionary = main.session.debug_capabilities()
    assert(features.control and features.breakpoints and features.instruction and features.source and features.memory)
    var reduced = preload("res://SimulationSession.cs").new()
    var bare := Node.new()
    reduced.bind_mcu(bare)
    assert(not reduced.debug_capabilities().control and not reduced.debug_enable(true))
    bare.free()
    var limited := MinimalMcu.new()
    reduced.bind_mcu(limited)
    assert(reduced.debug_enable(true) and not reduced.set_breakpoints(PackedInt64Array([0x08000040])))
    var panel = preload("res://DebuggerPanel.gd").new()
    root.add_child(panel)
    panel.setup(limited,reduced)
    panel.set_firmware_path("res://firmware/blink_uart.elf")
    assert(panel._pause.visible and not panel._step.visible and not panel._line_step.visible)
    assert(not panel._line_break.visible and not panel._bp_address.get_parent().visible)
    assert(not panel._watch_tree.get_parent().get_parent().visible and panel._watch_items.is_empty())
    panel.free()
    limited.free()
    print("DEBUG_CAPABILITIES_PASS")
    var bytes := PackedByteArray()
    for value in 256:
        bytes.append(value)
    # All 256 bytes in order. CR is discarded, TAB/LF and printable ASCII
    # pass through, everything else becomes a hexadecimal escape.
    var decoded: String = main.session.decode_uart(bytes)
    if decoded.sha256_text()!="8ead62e7f1bbd50858fc66bee5773f4ca50536f83b091c5f9f0173c13ca0b327" or \
            main.session.decode_uart(PackedByteArray())!="" or \
            main.session.decode_uart("LED ON\r\nLED OFF".to_ascii_buffer())!="LED ON\nLED OFF":
        push_error("UART decode mismatch")
        quit(2)
        return
    main._start()
    for frame in 180:
        await physics_frame
        if main.booted and main.uart_bytes > 0:
            break
    var snapshot: Dictionary = main.session.get_peripherals()
    main._stop()
    if not main.booted or not main.serial_text.contains("LED ON") or snapshot.get("USART1_CR1") != 0x2008 or main.mcu.is_running():
        push_error("Session lifecycle failed")
        quit(2)
        return
    print("SESSION_PASS managed=true UART=256 snapshot=ok stop=ok")
    quit(0)
