extends SceneTree

func _initialize() -> void:
    run.call_deferred()

func run() -> void:
    var link = preload("res://tests/PipePilot.cs").new()
    var mode: int = link.receive(OS.get_cmdline_user_args()[0])
    if not ClassDB.class_exists(&"McuSimulatorNode"):
        GDExtensionManager.load_extension("res://simbridge.gdextension")
    if not ClassDB.class_exists(&"McuSimulatorNode"):
        link.report(0)
        quit(1)
        return
    var mcu = ClassDB.instantiate(&"McuSimulatorNode")
    root.add_child(mcu)
    var session = preload("res://SessionFactory.gd").create(mcu)
    var serial := PackedByteArray()
    mcu.uart_received.connect(func(bytes): serial.append_array(bytes))
    var suffix := "bin" if mode==3 else "elf"
    if session.start_firmware(ProjectSettings.globalize_path("res://firmware/blink_uart."+suffix)):
        for frame in 180:
            await physics_frame
            if session.has_booted() and serial.get_string_from_ascii().contains("LED ON") and session.get_peripherals().get("USART1_CR1")==0x2008:
                if link.ready()!=1:
                    quit(2)
                    return
                session.stop_firmware()
                link.report(1 if not mcu.is_running() else 0)
                quit()
                return
    session.stop_firmware()
    link.report(0)
    quit(1)
