extends Node3D

const Workbench := preload("res://Workbench.gd")
const DebuggerWindow := preload("res://DebuggerPanel.gd")
const PC13 := 45
const DEFAULT_FW := "res://firmware/blink_uart.elf"
const BACKUP_FW := "res://firmware/blink_uart.bin"
const PWM_FW := "res://firmware/timer_pwm.elf"
const UART_FW := "res://firmware/uart_lab.elf"
const UART_LIMIT := 16384
const SMOKE_TIMEOUT_MS := 90000

var projects := preload("res://ProjectManager.gd").new()
var desk := preload("res://InputDesk.gd").new()
var ui := Workbench.new()
var picker := FileDialog.new()
var mcu: Node
var active: bool:
    get: return session != null and session.is_active()
var debugger: DebuggerWindow
var debug_paused: bool:
    get: return session != null and session.is_paused()
var replay_pending := false
var fw_path := DEFAULT_FW
var serial_text := ""
var uart_bytes := 0
var led_seen_low := false
var blink := false
var uart_ok := false
var booted: bool:
    get: return session != null and session.has_booted()
var high := false
var driven := false
var sample_at := 0
var pin_dirty := false
var progress_dirty := true
var smoke := false
var smoke_end := 0
var idle_check := 0
var smoke_finished := false
var session: RefCounted
var copy_time := 0
var demo := true
var uart_tail := ""

func _ready() -> void:
    get_window().min_size = Vector2i(1000,640)
    get_window().size_changed.connect(_window_scale)
    _window_scale()
    add_child(ui)
    ui.build(self)
    ui.uart_panel.lesson_requested.connect(_uart_lesson)
    ui.uart_panel.replay_requested.connect(_replay_uart)
    add_child(picker)
    picker.file_mode = FileDialog.FILE_MODE_OPEN_FILE
    picker.access = FileDialog.ACCESS_FILESYSTEM
    picker.filters = PackedStringArray(["*.elf,*.bin ; 已编译程序（ELF 调试版 / BIN 镜像）","*.elf ; ELF · 含调试信息，支持源码断点","*.bin ; BIN · 仅包含程序镜像"])
    picker.title = "加载已编译程序"
    picker.use_native_dialog = true
    picker.file_selected.connect(_picked)
    var launch := false
    var project_path := ""
    for arg in OS.get_cmdline_user_args():
        if arg.begins_with("--project="):
            project_path = arg.trim_prefix("--project=").replace("\\","/")
        elif arg.begins_with("--firmware="):
            fw_path = arg.trim_prefix("--firmware=")
            launch = true
        elif arg == "--smoke":
            smoke = true
            launch = true
    if fw_path == DEFAULT_FW and not FileAccess.file_exists(DEFAULT_FW) and FileAccess.file_exists(BACKUP_FW):
        fw_path = BACKUP_FW
    _picked(fw_path)
    if not ClassDB.class_exists(&"McuSimulatorNode"):
        # A direct --path launch may precede the editor's extension scan.
        GDExtensionManager.load_extension("res://simbridge.gdextension")
    if not ClassDB.class_exists(&"McuSimulatorNode"):
        _fail("仿真扩展加载失败，请检查 bin 目录中的 simbridge.dll 和 libunicorn.dll。")
        return
    mcu = ClassDB.instantiate(&"McuSimulatorNode") as Node
    if mcu == null:
        _fail("无法创建 McuSimulatorNode，请检查扩展版本。")
        return
    add_child(mcu)
    if not mcu.has_method(&"set_generator") or not mcu.has_method(&"get_peripherals") or not mcu.has_signal(&"pin_released"):
        mcu = null
        _fail("仿真扩展版本过旧，请更新 bin 目录中的 simbridge.dll。")
        return
    session = preload("res://SessionFactory.gd").create(mcu)
    if session == null:
        mcu = null
        _fail("C# 会话加载失败，请用 Godot 4.3 .NET 并重新构建 SimLab。")
        return
    ui.lab.setup_circuit()
    add_child(desk)
    desk.setup(self)
    mcu.connect(&"firmware_started",_firmware_started)
    mcu.connect(&"pin_changed",_pin_changed)
    mcu.connect(&"logic_changed",ui.timing.network_edge)
    mcu.connect(&"logic_changed",ui.analyzer.record)
    mcu.connect(&"logic_time",ui.analyzer.advance)
    mcu.connect(&"logic_changed",ui.lab.parts.record)
    mcu.connect(&"logic_time",ui.lab.parts.advance)
    mcu.connect(&"pin_released",_pin_released)
    mcu.connect(&"uart_received",_uart_received)
    mcu.connect(&"simulation_error",_fail.bind(true))
    debugger = DebuggerWindow.new()
    add_child(debugger)
    debugger.setup(mcu,session)
    debugger.points_changed.connect(ui.code_editor.debug_bar.draw_points)
    debugger.start_requested.connect(_start)
    debugger.stop_requested.connect(_stop)
    debugger.set_firmware_path(fw_path)
    var capabilities: Dictionary = session.debug_capabilities()
    ui.debug_button.visible = capabilities.control
    ui.debug_activity.visible = capabilities.control
    ui.debug_explorer.visible = capabilities.control
    ui.code_editor.debug_bar.apply_capabilities(capabilities)
    if capabilities.control:
        mcu.connect(&"debug_state",_debug_state)
    _status("就绪",ui.MINT)
    add_child(projects)
    projects.setup(self,launch or not project_path.is_empty())
    if project_path:
        if not projects.open_path(project_path):
            projects.notice.call_deferred("无法打开工程：" + projects.store.error)
    elif launch:
        _start()

func _window_scale() -> void:
    var window := get_window()
    var ratio := minf(window.size.x/1280.0,window.size.y/760.0)
    var factor := clampf(floorf(ratio*4.0)/4.0,1.0,3.0)
    if not is_equal_approx(window.content_scale_factor,factor):
        window.content_scale_factor = factor

func _unhandled_key_input(event: InputEvent) -> void:
    if ui.terminal.visible or ui.analyzer.visible:
        return
    if not event.pressed or event.echo or picker.visible or ui.help.visible or ui.inspector.visible or ui.incidents.visible or ui.timing.visible or ui.uart_panel.visible:
        return
    if ui.code_editor.visible and event.keycode in [KEY_R,KEY_Q,KEY_DELETE,KEY_D,KEY_Z,KEY_Y]:
        return
    if projects.shortcut(event):
        return
    if not ui.code_editor.visible and ui.lab.editing and ui.library.shortcut(event):
        return
    match event.keycode:
        KEY_F12:
            ui.analyzer.open()
        KEY_F5:
            if event.shift_pressed:
                _stop()
            else:
                _start()
        KEY_F7:
            ui.toggle_wiring()
        KEY_ESCAPE:
            ui.lab.cancel_drag()
        KEY_F8:
            _open_debugger()
        KEY_F6:
            if active:
                debugger.pause_execution()
        KEY_R:
            ui.lab.reset()
        KEY_F4:
            ui.uart_panel.open()
        KEY_F3:
            ui.timing.open()
        KEY_F2:
            ui.show_inspector()
        KEY_F1:
            ui.show_help()

func _uart_lesson() -> void:
    if not active:
        _picked(UART_FW)

func _replay_uart(pc: int) -> void:
    if not is_instance_valid(debugger) or not debugger.can_replay(fw_path,pc):
        ui.show_notice("请确认固件未被替换，且断点数量未达上限。原记录已保留。")
        return
    _stop()
    if not debugger.add_replay_point(pc):
        ui.show_notice("断点设置失败，未重启。请检查调试器状态。")
        return
    replay_pending = true
    _start()
    if active:
        debugger.trace_replay(pc)

func _open_debugger() -> void:
    if is_instance_valid(debugger):
        debugger.show_debugger()

func _debug_state(state: Dictionary) -> void:
    if not active:
        return
    ui.code_editor.debug_bar.follow_state()
    if debug_paused:
        idle_check = 0
        _sample()
        _show_pin()
        _status("断点命中" if state.reason == "breakpoint" else "已暂停",ui.WARN)
        if replay_pending:
            replay_pending = false
            if state.reason == "paused" and state.time_us == 0:
                debugger.resume_execution()
    else:
        idle_check = Time.get_ticks_msec()+5000
        _status("运行中",ui.MINT)

func _status(message: String, tint: Color) -> void:
    ui.run_button.text = "继续" if debug_paused else "运行"
    ui.run_button.tooltip_text = "继续运行   F5" if debug_paused else "运行所选固件并重置上一轮记录   F5"
    ui.run_button.disabled = (active and not debug_paused) or mcu == null
    ui.build_run_button.disabled = active or mcu == null or projects.compiler.job.is_started()
    ui.debug_button.disabled = mcu == null
    ui.open_button.disabled = active or mcu == null
    ui.example.disabled = ui.open_button.disabled
    ui.switch_demo.disabled = ui.open_button.disabled
    progress_dirty = true
    ui.stop_button.disabled = not active
    ui.status.text = message
    ui.status.add_theme_color_override("font_color",tint)
    ui.dot.modulate = tint
    ui.dot.queue_redraw()
    ui.notice.hide()
    if ui.uart_panel.visible:
        ui.uart_panel.refresh()

func _choose() -> void:
    if not active and mcu != null:
        picker.popup_centered_ratio(0.72)

func _example() -> void:
    _picked(DEFAULT_FW if FileAccess.file_exists(DEFAULT_FW) else BACKUP_FW)

func _switch_demo() -> void:
    if ui.pwm or ui.uart_lesson:
        _example()
    else:
        _picked(PWM_FW)

func _picked(path: String, rebuilding := false) -> void:
    if active:
        return
    if session != null:
        session.reset_selection()
    fw_path = ProjectSettings.localize_path(path)
    if not rebuilding:
        ui.experiments.attach("")
        desk.lesson = desk.LESSONS.find(fw_path.get_file().get_basename()) if fw_path.begins_with("res://firmware/") else -1
    var pwm := fw_path in [PWM_FW,"res://firmware/timer_pwm.bin"]
    ui.uart_lesson = fw_path in [UART_FW,"res://firmware/uart_lab.bin"]
    demo = pwm or ui.uart_lesson or fw_path in [DEFAULT_FW,BACKUP_FW]
    ui.choose_monitor(pwm)
    ui.file_label.text = fw_path.get_file()
    ui.file_label.tooltip_text = ProjectSettings.globalize_path(fw_path)
    ui.badge.visible = demo
    _reset_output()
    if is_instance_valid(debugger):
        debugger.set_firmware_path(fw_path)
        if not desk.restoring:
            if rebuilding:
                # Keep wiring undo independent of the rebuilt binary.
                desk.history.state.firmware = fw_path
            else:
                projects.firmware_selected()
            desk.record()
    _status("就绪",ui.MINT)

func _start() -> void:
    if active and debug_paused:
        debugger.resume_execution()
        return
    if mcu == null or active:
        return
    if not fw_path.get_extension().to_lower() in ["bin","elf"]:
        _fail("请选择 .elf 或 .bin 格式的固件。")
        return
    if not FileAccess.file_exists(fw_path):
        _fail("找不到固件，请重新选择文件。")
        return
    ui.show_scene()
    projects.generation += 1
    _reset_output()
    debugger.set_firmware_path(fw_path,debugger.index_path)
    smoke_end = Time.get_ticks_msec()+SMOKE_TIMEOUT_MS
    if not desk.configure_nets() or not ui.timing.configure():
        _fail("GPIO 网络初始化失败，请检查原生扩展版本。")
        return
    if not ui.code_editor.debug_bar.attach_points():
        _fail("断点调试启动失败。")
        return
    desk.push_inputs(-1,true)
    ui.lab.parts.begin_scan()
    if session.start_firmware(fw_path):
        ui.lab.cancel_drag()
        ui.lab.circuit.lock_graph(true)
        _status("加载中",ui.WARN)
    elif not ui.notice.visible:
        _fail("固件启动失败，请检查文件和扩展。")

func _stop() -> void:
    replay_pending = false
    if not active:
        return
    _sample()
    session.stop_firmware()
    _finish_stop()

func _finish_stop() -> void:
    ui.experiments.stopped()
    ui.lab.parts.scans.clear()
    ui.lab.circuit.lock_graph(false)
    desk.release_all()
    desk.logic.clear()
    if ui.library.guide:
        ui.library.guide.reset()
    ui.lab.power(false)
    debugger.mark_stopped()
    ui.code_editor.debug_bar.end_session()
    idle_check = 0
    ui.empty.text = "暂无串口记录"
    if ui.registers.has("first_uart") and not ui.registers.get("sent_tx",0):
        ui.empty.text = "串口访问曾受阻，按 F4 查看原因"
    _status("已停止",ui.DIM)
    _show_pin()

func _clear() -> void:
    serial_text = ""
    uart_bytes = 0
    ui.serial.clear()
    ui.dock.serial.clear()
    ui.empty.text = "等待串口输出" if active or not booted else "已清空记录"
    ui.empty.show()
    ui.uart_count.text = "0 B"
    copy_time = 0

func _copy() -> void:
    if not serial_text.is_empty():
        DisplayServer.clipboard_set(serial_text)
    ui.uart_count.text = "已复制" if serial_text else "暂无记录"
    copy_time = Time.get_ticks_msec()+1400

func _reset_output() -> void:
    ui.terminal.reset_counts()
    ui.analyzer.reset()
    if ui.library.guide:
        ui.library.guide.reset()
    ui.experiments.reset()
    ui.lab.parts.meter.reset()
    ui.lab.power(false)
    driven = false
    sample_at = 0
    ui.update_registers({})
    led_seen_low = false
    blink = false
    uart_ok = false
    uart_tail = ""
    progress_dirty = true
    ui.scope.clear()
    ui.timing.clear()
    _clear()
    _show_pin()

func _firmware_started() -> void:
    if active:
        ui.lab.power(true)
        idle_check = Time.get_ticks_msec()+5000
        progress_dirty = true
        _status("运行中",ui.MINT)

func _pin_changed(pin: int, level: bool, time_us: int) -> void:
    if active:
        ui.lab.drive(pin,int(level))
    if pin != PC13 or not active:
        return
    if idle_check == 0 and not ui.scope.count and not uart_bytes:
        ui.empty.text = "等待串口输出"
    ui.scope.record(level,time_us)
    driven = true
    high = level
    pin_dirty = true
    if not blink and high and led_seen_low and ui.scope.last_interval > 0:
        blink = true
        progress_dirty = true
    led_seen_low = led_seen_low or not level

func _pin_released(pin: int, time_us: int) -> void:
    if active:
        ui.lab.drive(pin,-1)
    if pin == PC13 and active:
        driven = false
        led_seen_low = false
        ui.scope.record(false,time_us,false)
        pin_dirty = true

func _sample() -> void:
    var bus: Dictionary = mcu.read_bus(ui.analyzer.bus.get("revision",-1))
    if not bus.is_empty():
        ui.analyzer.bus = bus
    var sample: Dictionary = session.get_peripherals()
    if not sample.is_empty() and sample != ui.registers:
        ui.update_registers(sample)
        desk.sample(sample)
        if sample.has("first_uart") and not sample.get("sent_tx",0):
            ui.empty.text = "串口访问曾受阻，按 F4 查看原因"
        progress_dirty = true
    ui.refresh_timing()
    ui.experiments.update_steps()

# Collapse bursts to a single visual refresh while counting every event.
func _show_pin() -> void:
    pin_dirty = false
    var count := ui.scope.count
    var lit := active and driven and not high
    ui.lab.set_led(lit)
    ui.pin.text = "等待变化"
    if count:
        if not driven:
            ui.pin.text = "已释放 · Z"
        elif active:
            ui.pin.text = "高  ·  熄灭" if high else "低  ·  点亮"
        else:
            ui.pin.text = "末次高电平" if high else "末次低电平"
    ui.pin.add_theme_color_override("font_color",ui.MINT if lit else ui.DIM)
    if ui.pwm:
        ui.refresh_timing()
        return
    ui.edge_count.text = str(count)
    var dt := ui.scope.last_interval
    ui.interval.text = "—" if dt < 0 else ("%d µs" % dt if dt < 1000 else "%.3f ms" % (dt/1000.0))

func _uart_received(bytes: PackedByteArray) -> void:
    if not active:
        return
    uart_bytes += bytes.size()
    var chunk: String = session.decode_uart(bytes)
    if not uart_ok:
        uart_tail += chunk
        uart_ok = uart_tail.contains("LED ON\nLED OFF")
        uart_tail = uart_tail.right(32)
        progress_dirty = progress_dirty or uart_ok
    serial_text += chunk
    if serial_text.length() > UART_LIMIT:
        serial_text = serial_text.right(UART_LIMIT)
        ui.serial.text = serial_text
    else:
        ui.serial.add_text(chunk)
    if ui.dock.serial.is_visible_in_tree():
        ui.dock.serial.text = serial_text
    ui.empty.visible = serial_text.is_empty()
    if not copy_time:
        ui.uart_count.text = "%d B" % uart_bytes

func _process(_delta: float) -> void:
    if active and booted and Time.get_ticks_msec() >= sample_at:
        _sample()
        sample_at = Time.get_ticks_msec()+(32 if desk.interactive else 120)
    if pin_dirty:
        _show_pin()
    if progress_dirty:
        ui.progress(demo,booted,blink,uart_ok)
        progress_dirty = false
    if copy_time and Time.get_ticks_msec() > copy_time:
        copy_time = 0
        ui.uart_count.text = "%d B" % uart_bytes
    if idle_check and Time.get_ticks_msec() >= idle_check:
        idle_check = 0
        if ui.registers.get("incidents",[]).size():
            ui.empty.text = "检测到外设访问异常，请按 F2 查看「访问诊断」。"
        elif not ui.registers.has("first_uart") and not ui.scope.count and not uart_bytes and not ui.timing.views.values().any(func(t): return t.count>0):
            ui.empty.text = "尚未检测到 PC13 或串口活动\n按 F2 查看寄存器和配置"
    if not smoke or smoke_finished or not active:
        return
    var timed_ok: bool = not ui.pwm or (ui.timing.views[0].count >= 1000 and ui.registers.get("TIM3_IRQ",0)>=2 and ui.registers.get("SYST_IRQ",0)>=500)
    if ui.uart_lesson:
        if ui.registers.get("dropped_tx",0) == 1 and serial_text == "OK\n":
            smoke_finished = true
            print("UART_LAB_PASS dropped=1 sent=OK")
            _stop()
            get_tree().quit(0)
        elif Time.get_ticks_msec() >= smoke_end:
            _fail("串口排障实验未按预期完成。")
        return
    if blink and uart_ok and timed_ok:
        smoke_finished = true
        print("NATIVE_SMOKE_PASS pc13_low=1 pc13_high=1 uart=LED_ON+LED_OFF edges=",ui.scope.count)
        _stop()
        get_tree().quit(0)
    elif Time.get_ticks_msec() >= smoke_end:
        _fail("定时器实验超时，请按 F3 检查 PA0、SysTick 和 TIM3。" if ui.pwm else "未在限定时间内观察到 PC13 翻转和串口 LED ON / LED OFF。")

func _fail(message: String, from_bridge := false) -> void:
    var runtime_error := (active or from_bridge) and booted
    replay_pending = false
    if from_bridge:
        # The worker has already stopped and the session retained its last error.
        _finish_stop()
    elif session != null:
        if active:
            _sample()
        session.fail_session(message)
        _finish_stop()
    _status("运行异常" if runtime_error else "启动异常",ui.ERROR)
    var advice := "请检查固件的目标芯片、起始地址和外设设置，或载入示例重试。"
    if message.contains("Missing Thumb interrupt vector"):
        advice = "中断向量缺失或地址无效，请检查向量表、VTOR 和中断函数。"
    elif message.contains("edge-aligned"):
        advice = "当前仅支持 TIM2 至 TIM4 边沿对齐、向上计数。"
    elif message.contains("ELF"):
        advice = "请使用 ARM 小端 ELF32 可执行文件。"
    elif message.contains("between 8 bytes"):
        advice = "文件不完整或过大。请重新导出固件，BIN 文件不能超过 64 KiB。"
    elif message.contains("64 KiB"):
        advice = "BIN 文件过大，Flash 上限为 64 KiB。"
    ui.show_notice(message if message.contains("。") else advice+"\n"+message)
    push_error(message)
    if smoke and not smoke_finished:
        smoke_finished = true
        print("NATIVE_SMOKE_FAIL ",message)
        get_tree().quit(2)

func _exit_tree() -> void:
    if is_instance_valid(mcu) and active:
        session.stop_firmware()
