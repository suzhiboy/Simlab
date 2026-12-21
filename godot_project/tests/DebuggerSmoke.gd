# Real SimBridge + Unicorn. Run from the project root; see docs/VERIFICATION.md.
extends SceneTree

const ELF := "res://firmware/blink_uart.elf"
const SYMBOLS := "res://firmware/blink_uart.debug.json"
const SOURCE := "res://firmware/source/blink_uart.c"
const FLASH := 0x08000000
const MMIO := 0x4001080c
const PC13 := 45
const TIMEOUT_MS := 90000

var mcu: Node
var phase := "setup"
var deadline := 0
var error := ""
var started := false
var stopped_at: Dictionary = {}
var replies: Dictionary = {}
var serial := ""
var low := false
var high := false

var break_pc := 0
var next_row_pc := 0
var watch_address := 0
var others := PackedInt64Array()
var reset_pc := 0
var step_pc := 0
var last_us := -1


func _initialize() -> void:
    deadline = Time.get_ticks_msec() + TIMEOUT_MS
    _begin.call_deferred()


func _begin() -> void:
    if not _symbols():
        _fail("Missing or mismatched ELF, source or debug index; rebuild blink_uart")
        return
    if not ClassDB.class_exists(&"McuSimulatorNode"):
        var result := GDExtensionManager.load_extension("res://simbridge.gdextension")
        if result != GDExtensionManager.LOAD_STATUS_OK:
            _fail("Cannot load SimBridge; check its native dependencies")
            return
    if not ClassDB.class_exists(&"McuSimulatorNode"):
        _fail("SimBridge did not register McuSimulatorNode")
        return
    mcu = ClassDB.instantiate(&"McuSimulatorNode") as Node
    if mcu == null:
        _fail("Cannot instantiate McuSimulatorNode")
        return
    root.add_child(mcu)
    var listeners := {
        &"firmware_started": _started, &"simulation_error": _fail,
        &"debug_state": _on_state, &"debug_memory": _on_memory,
        &"pin_changed": _on_pin, &"uart_received": _on_uart,
    }
    for sig in listeners:
        if not mcu.has_signal(sig) or mcu.connect(sig, listeners[sig]) != OK:
            _fail("Missing native signal: " + str(sig))
            return
    phase = "initial pause"
    _command(&"debug_enable", [true])
    _command(&"start_firmware", [ELF])


# Derive addresses from this build, not an earlier compiler's disassembly.
func _symbols() -> bool:
    for path in [ELF, SOURCE, SYMBOLS]:
        if not FileAccess.file_exists(path):
            return false
    var data: Variant = JSON.parse_string(FileAccess.get_file_as_string(SYMBOLS))
    if not data is Dictionary or data.get("schema") != 2:
        return false
    if data.get("elf_sha256") != FileAccess.get_sha256(ELF):
        return false
    if data.get("source_sha256", {}).get(SOURCE.get_file()) != FileAccess.get_sha256(SOURCE):
        return false
    var code := FileAccess.get_file_as_string(SOURCE).split("\n")
    for row in data.get("lines", []):
        var index := int(row.line) - 1
        if row.file != SOURCE.get_file() or index < 0 or index >= code.size():
            return false
        var pc := int(row.address)
        var statement := code[index].strip_edges()
        if statement == "blink_count++;":
            if break_pc == 0 or pc < break_pc:
                break_pc = pc
        else:
            others.append(pc)
            if statement == "GPIOC_ODR &= ~LED_MASK;" and (next_row_pc == 0 or pc < next_row_pc):
                next_row_pc = pc
    for symbol in data.get("variables", []):
        if symbol.name == "blink_count" and int(symbol.size) == 4:
            watch_address = int(symbol.address)
    return break_pc >= FLASH and next_row_pc > break_pc and watch_address >= 0x20000000


func _command(method: StringName, args: Array = []) -> void:
    if error.is_empty() and (not mcu.has_method(method) or not mcu.callv(method, args)):
        _fail("Command unavailable or rejected: " + str(method))


func _started() -> void:
    started = true


func _on_pin(pin: int, level: bool, _time_us: int) -> void:
    if pin == PC13:
        high = high or level
        low = low or not level


func _on_uart(bytes: PackedByteArray) -> void:
    serial = (serial + bytes.get_string_from_ascii()).right(2048)


func _on_state(state: Dictionary) -> void:
    if not state.has_all(["r", "xpsr", "time_us", "paused", "reason"]):
        _fail("Incomplete CPU snapshot")
        return
    if not state.paused:
        return
    if not state.r is PackedInt64Array or state.r.size() != 16:
        _fail("Expected R0-R15")
        return
    if int(state.time_us) < last_us or (int(state.xpsr) & (1 << 24)) == 0:
        _fail("Virtual time went backwards or xPSR lacks Thumb state")
        return
    last_us = int(state.time_us)
    stopped_at = state
    print("DEBUG_STOP reason=%s pc=0x%08x t_us=%d" % [state.reason, state.r[15], last_us])


func _on_memory(id: int, address: int, bytes: PackedByteArray, message: String) -> void:
    if replies.has(id) or id < 1 or id > 4:
        _fail("Duplicate or unexpected memory response: %d" % id)
    replies[id] = {"address": address, "bytes": bytes, "error": message}


func _read_ok(id: int, address: int, length: int) -> bool:
    var reply: Dictionary = replies[id]
    return reply.address == address and reply.error.is_empty() and reply.bytes.size() == length


# Signals only collect data. Dispatch commands and join the worker outside
# SimBridge's signal emission, and never rely on sleeping for a fixed frame count.
func _process(_delta: float) -> bool:
    if Time.get_ticks_msec() >= deadline:
        _fail("Timed out")
    if not error.is_empty():
        _finish(false)
        return false
    var pc := 0 if stopped_at.is_empty() else int(stopped_at.r[15]) & ~1
    match phase:
        "initial pause":
            if started and not stopped_at.is_empty():
                if pc < FLASH or pc == break_pc or stopped_at.r[13] != 0x20005000:
                    _fail("Expected reset PC and initial stack pointer")
                    return false
                reset_pc = pc
                stopped_at = {}
                phase = "breakpoint"
                _command(&"debug_set_breakpoints", [PackedInt64Array([break_pc])])
                _command(&"debug_continue")
        "breakpoint":
            # Ignore a possible settings acknowledgement while still at reset.
            if not stopped_at.is_empty() and pc != reset_pc:
                if stopped_at.reason != "breakpoint" or pc != break_pc:
                    _fail("Did not stop before blink_count++")
                    return false
                phase = "memory"
                _command(&"debug_read_memory", [FLASH, 8, 1])
                _command(&"debug_read_memory", [watch_address, 4, 2])
                _command(&"debug_read_memory", [MMIO, 4, 3])
        "memory":
            if replies.has_all([1, 2, 3]):
                if not _read_ok(1, FLASH, 8) or not _read_ok(2, watch_address, 4):
                    _fail("Flash or SRAM read failed")
                elif replies[1].bytes.decode_u32(0) != 0x20005000 or replies[1].bytes.decode_u32(4) != (reset_pc | 1):
                    _fail("Flash vectors disagree with reset snapshot")
                elif replies[2].bytes.decode_u32(0) != 0:
                    _fail("blink_count should still be zero before increment")
                elif replies[3].address != MMIO or replies[3].error.is_empty() or not replies[3].bytes.is_empty():
                    _fail("MMIO read must return an error and no data")
                else:
                    stopped_at = {}
                    phase = "instruction"
                    _command(&"debug_step_instruction")
        "instruction":
            if not stopped_at.is_empty():
                if stopped_at.reason != "step" or not pc - break_pc in [2, 4] or pc >= next_row_pc:
                    _fail("Expected one Thumb instruction within blink_count++")
                    return false
                step_pc = pc
                stopped_at = {}
                phase = "source"
                _command(&"debug_step_source", [others])
        "source":
            if not stopped_at.is_empty():
                if stopped_at.reason != "source_step" or pc != next_row_pc:
                    _fail("Did not reach the GPIO statement following blink_count++")
                    return false
                phase = "watch"
                _command(&"debug_read_memory", [watch_address, 4, 4])
        "watch":
            if replies.has(4):
                if not _read_ok(4, watch_address, 4) or replies[4].bytes.decode_u32(0) != 1:
                    _fail("blink_count did not advance from 0 to 1")
                    return false
                stopped_at = {}
                phase = "resume"
                _command(&"debug_set_breakpoints", [PackedInt64Array()])
                _command(&"debug_continue")
        "resume":
            if high and low and serial.contains("LED ON\r\nLED OFF\r\n"):
                phase = "manual pause"
                stopped_at = {}
                _command(&"debug_pause")
        "manual pause":
            if not stopped_at.is_empty():
                if stopped_at.reason != "paused" or last_us <= 0:
                    _fail("Expected an explicit pause after execution")
                else:
                    _finish(true)
    return false


func _fail(message: String) -> void:
    if error.is_empty():
        error = message


func _finish(passed: bool) -> void:
    if is_instance_valid(mcu) and mcu.has_method(&"stop_firmware"):
        mcu.call(&"stop_firmware")
    if passed:
        print("DEBUG_SMOKE_PASS registers=16 breakpoint=0x%08x step=0x%08x source=0x%08x " % [break_pc, step_pc, next_row_pc],
              "flash=ok mmio=blocked blink_count=0->1 pc13=both uart=LED_ON+LED_OFF")
        quit(0)
    else:
        printerr("DEBUG_SMOKE_FAIL phase=%s error=%s" % [phase, error])
        quit(2)
