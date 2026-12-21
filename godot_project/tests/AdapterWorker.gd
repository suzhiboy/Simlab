extends SceneTree

# Standalone test process. Only this headless worker blocks for a command.
var state: Dictionary
var memory := ""

func _initialize() -> void:
    run.call_deferred()

func run() -> void:
    if not ClassDB.class_exists(&"McuSimulatorNode"):
        GDExtensionManager.load_extension("res://simbridge.gdextension")
    var mcu = ClassDB.instantiate(&"McuSimulatorNode")
    root.add_child(mcu)
    var session = preload("res://SessionFactory.gd").create(mcu)
    mcu.debug_state.connect(func(value):
        if value.paused:
            state = value
    )
    mcu.debug_memory.connect(func(_id,_address,bytes,error):
        memory = bytes.hex_encode() if not error else "E01"
    )
    var elf := ProjectSettings.globalize_path("res://firmware/blink_uart.elf")
    if not session.debug_enable(true) or not session.start_firmware(elf):
        quit(2)
        return
    while state.is_empty():
        await process_frame
    var points := PackedInt64Array()
    print("RSP ready")
    while true:
        var command := OS.read_string_from_stdin().strip_edges()
        if command=="" or command=="quit":
            break
        var args := command.substr(1).split(",")
        var address := args[0].hex_to_int() if command.length()>1 else 0
        var result := "OK"
        if command=="g":
            var regs := PackedInt32Array(Array(state.r))
            # Legacy ARM register packet reserves eight 96-bit FPA registers and FPS.
            result = regs.to_byte_array().hex_encode()+"x".repeat(8*24+8)
            var flags := PackedByteArray()
            flags.resize(4)
            flags.encode_u32(0,state.xpsr)
            result += flags.hex_encode()
        elif command.begins_with("m"):
            memory = ""
            if not session.read_memory(address,args[1].hex_to_int(),1):
                result = "E01"
            else:
                while not memory:
                    await process_frame
                result = memory
        elif command[0] in ["+","-"]:
            if command[0]=="+" and not points.has(address):
                points.append(address)
            elif command[0]=="-" and points.has(address):
                points.remove_at(points.find(address))
            if not session.set_breakpoints(points):
                result = "E01"
        elif command in ["c","s"]:
            state = {}
            if not session.debug_command(&"debug_continue" if command=="c" else &"debug_step_instruction",PackedInt64Array()):
                result = "E01"
            else:
                while state.is_empty():
                    await process_frame
                result = "S05"
        else:
            result = "E01"
        print("RSP "+result)
    session.stop_firmware()
    quit()
