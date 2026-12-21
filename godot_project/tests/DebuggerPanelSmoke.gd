# Real Window controls / simulated key events / real native MCU.
extends SceneTree

const PanelScript := preload("res://DebuggerPanel.gd")
const ELF := "res://firmware/blink_uart.elf"
var panel: PanelScript
var mcu: Node
var session: RefCounted
var phase := "load"
var error := ""
var deadline := 0
var state: Dictionary
var blink_line := -1
var gpio_line := -1
var first_pc := 0
var watch: TreeItem


func _initialize() -> void:
    deadline = Time.get_ticks_msec() + 30000
    _run.call_deferred()


func _run() -> void:
    if not ClassDB.class_exists(&"McuSimulatorNode"):
        GDExtensionManager.load_extension("res://simbridge.gdextension")
    if not ClassDB.class_exists(&"McuSimulatorNode"):
        error = "SimBridge unavailable"
        return
    mcu = ClassDB.instantiate(&"McuSimulatorNode") as Node
    root.add_child(mcu)
    mcu.connect(&"simulation_error", func(msg: String): error = msg)
    mcu.connect(&"debug_state", func(s: Dictionary): state = s)
    panel = PanelScript.new()
    root.add_child(panel)
    session = preload("res://SessionFactory.gd").create(mcu)
    panel.setup(mcu,session)
    panel.set_firmware_path(ELF)
    panel.show_debugger()
    for i in panel._source.get_line_count():
        var statement := panel._source.get_line(i).strip_edges()
        if statement == "blink_count++;":
            blink_line = i
        elif statement == "GPIOC_ODR &= ~LED_MASK;":
            gpio_line = i
    watch = panel._watch_tree.get_root().get_first_child()
    if blink_line < 0 or gpio_line < 0 or panel._source.editable:
        error = "Expected the read-only sample source"
    elif watch == null or watch.get_text(0) != "blink_count":
        error = "Missing blink_count watch"
    elif not session.start_firmware(ELF):
        error = "Firmware rejected"
    else:
        phase = "reset"


func _press(key: Key) -> void:
    var event := InputEventKey.new()
    event.keycode = key
    event.pressed = true
    panel.window_input.emit(event)


func _process(_delta: float) -> bool:
    if not error.is_empty() or Time.get_ticks_msec() >= deadline:
        if session != null:
            session.stop_firmware()
        printerr("DEBUG_PANEL_SMOKE_FAIL ", phase, ": ", error if error else "timeout")
        quit(2)
        return false
    if state.is_empty() or not state.paused:
        return false
    var pc := int(state.r[15]) & ~1
    if panel._reg_values[15].text != "0x%08X" % pc:
        error = "PC register display mismatch"
        return false
    match phase:
        "reset":
            panel._source.set_caret_line(blink_line)
            _press(KEY_F9)
            if not panel._source.is_line_breakpointed(blink_line):
                error = "F9 did not set breakpoint"
                return false
            phase = "breakpoint"
            state = {}
            _press(KEY_F5)
        "breakpoint":
            if state.reason != "breakpoint" or not panel._source.is_line_executing(blink_line):
                error = "Wrong breakpoint highlight"
            elif watch.get_text(2) == "0":
                first_pc = pc
                phase = "instruction"
                state = {}
                _press(KEY_F11)
        "instruction":
            if state.reason != "step" or pc == first_pc:
                error = "F11 did not change PC"
            else:
                phase = "source"
                state = {}
                _press(KEY_F10)
        "source":
            if state.reason != "source_step" or not panel._source.is_line_executing(gpio_line):
                error = "Wrong source step highlight"
            elif watch.get_text(2) == "1" and panel._memory.text.replace(" ", "").begins_with("2000000001000000"):
                session.stop_firmware()
                panel.mark_stopped()
                if not panel._memory.text.is_empty() or watch.get_text(2) == "1":
                    error = "Stale values after stop"
                else:
                    print("DEBUG_PANEL_SMOKE_PASS F9 F5 F11 F10 PC highlight watch=0->1 SRAM clear")
                    quit(0)
    return false
