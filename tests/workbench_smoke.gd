extends SceneTree

# Run with Godot --path godot_project --script (Resolve-Path tests/workbench_smoke.gd).Path
var lab
var errors := 0

func _initialize() -> void:
    _test.call_deferred()

func _check(condition: bool, message: String) -> void:
    if not condition:
        errors += 1
        push_error(message)

func _key(code: Key, shift := false) -> void:
    for pressed in [true,false]:
        var key := InputEventKey.new()
        key.keycode = code
        key.pressed = pressed
        key.shift_pressed = shift
        Input.parse_input_event(key)
        await process_frame

func _test() -> void:
    lab = load("res://Main.tscn").instantiate()
    root.add_child(lab)
    current_scene = lab
    var ui = lab.ui
    for frame in 5:
        await process_frame
    _check(not lab.active and not ui.run_button.disabled and ui.stop_button.disabled,"idle controls")
    _check(ui.activity_bar != null and ui.explorer != null and ui.explorer.visible,"VS Code workspace navigation")
    _check(ui.workspace_title.text == "工程资源" and ui.explorer_project_caption != null,"project explorer")
    _check(ui.root.size.x <= root.get_visible_rect().size.x+1,"horizontal overflow")
    _check(ui.root.size.y <= root.get_visible_rect().size.y+1,"vertical overflow")
    if ui.lab.board:
        ui.lab.reset(true)
        await process_frame
        for i in 40:
            ui.lab._probe(ui.lab.pads[i])
            _check(ui.lab.hover == i,"pin %d not selectable" % i)
        ui.lab._probe(ui.lab._project(ui.lab.Board.LED))
        _check(ui.lab.hover == 21,"LED must select PC13")
        await _key(KEY_R)
        _check(ui.lab.angles == ui.lab.HOME,"R reset failed")
    lab._picked("user://外部固件.elf")
    await process_frame
    await process_frame
    _check(not lab.active and ui.example.visible and not ui.badge.visible,"picking must not run")
    lab._example()
    _check(lab.demo and not lab.active,"return to demo")
    await _key(KEY_F5)
    _check(lab.active and ui.run_button.disabled and ui.open_button.disabled,"F5 must run")
    var deadline := Time.get_ticks_msec()+10000
    while lab.active and not (lab.blink and lab.uart_ok) and Time.get_ticks_msec()<deadline:
        await process_frame
    _check(lab.blink and lab.uart_ok,"demo completion")
    _check(ui.scope.count >= 3 and ui.scope.last_interval > 0,"scope times")
    await _key(KEY_F5,true)
    _check(not lab.active and not lab.serial_text.is_empty(),"stop must retain output")
    _check(ui.registers.get("USART1_CR1",0) == 0x2008,"missing stopped snapshot")
    _check(ui.registers.get("GPIOC_CRH",0) == 0x44244444,"missing output configuration")
    await _key(KEY_F2)
    _check(ui.inspector.visible,"F2 must show the register inspector")
    ui.inspector.hide()
    var prior: int = ui.scope.count
    lab._clear()
    _check(lab.serial_text.is_empty() and ui.scope.count == prior,"clear affected GPIO")
    lab._picked(lab.BACKUP_FW)
    _check(ui.registers.is_empty(),"stale snapshot on firmware selection")
    lab._start()
    _check(lab.active and not lab.blink and not lab.uart_ok and not ui.scope.count,"restart reset")
    lab._stop()
    # Exercise repeated timestamps and split UART chunks separately from the DLL.
    lab._start()
    lab._pin_changed(45,true,0)
    lab._pin_changed(45,false,0)
    _check(not lab.blink,"startup writes counted as a blink")
    lab._uart_received("LED ON\r\nLE".to_ascii_buffer())
    lab._uart_received("D OFF\r\n".to_ascii_buffer())
    _check(lab.uart_ok,"split UART text")
    lab._stop()
    ui.scope.clear()
    for i in 300:
        ui.scope.record(i%2==0,i*25)
    _check(ui.scope.count == 300 and ui.scope.last_interval == 25,"history wrap")
    await process_frame
    _check(ui.switch_demo.visible and not ui.switch_demo.disabled,"experiment switch unavailable")
    ui.switch_demo.pressed.emit()
    await process_frame
    _check(ui.pwm and lab.fw_path==lab.PWM_FW and not lab.active,"switch to PWM without auto-start")
    await _key(KEY_F5)
    deadline = Time.get_ticks_msec()+6000
    while lab.active and ui.registers.get("TIM3_IRQ",0)<2 and Time.get_ticks_msec()<deadline:
        await process_frame
    _check(lab.active and ui.timing.views[0].count>=990,"missing PA0 waveform")
    _check(ui.registers.get("SYST_IRQ",0)>=499 and ui.registers.get("TIM3_IRQ",0)>=2,"timer IRQ counters")
    await _key(KEY_F3)
    _check(ui.timing.visible and ui.timing.plot.count>0,"F3 plot missing")
    _check(ui.timing.summary.text.contains("1000.00 Hz"),"PWM frequency")
    ui.timing.timer_buttons[1].pressed.emit()
    _check(ui.timing.pin_label.text.contains("TIM3_CH1") and ui.timing.detail.text.contains("NVIC ON"),"TIM3 display")
    ui.timing.timer_buttons[2].pressed.emit()
    ui.timing.channel_buttons[3].pressed.emit()
    _check(ui.timing.pin_label.text.contains("PB9"),"channel routing")
    ui.timing.hide()
    await _key(KEY_F5,true)
    _check(not lab.active and ui.timing.views[0].count>0,"stopped PWM history lost")
    ui.switch_demo.pressed.emit()
    await process_frame
    _check(not ui.pwm and not ui.timing.views[0].count and ui.scope.visible,"stale PWM after switching")
    print("TIMER_PANEL_PASS")
    for arg in OS.get_cmdline_user_args():
        if arg.begins_with("--fixtures="):
            await _fixtures(arg.trim_prefix("--fixtures="))
    if errors == 0:
        print("WORKBENCH_SMOKE_PASS")
    quit(errors)

func _fixtures(folder: String) -> void:
    # Exercise the bridge, not just the core. The C fixtures idle after the first quantum.
    var ui = lab.ui
    for spec in [["UART_POLL",0,"",0],["UART_RESET",3,"AB",1],["NO_CLOCK",0,"",2],["NO_MODE",0,"AB",0],["NO_TE",3,"",2],
                 ["MODES",9,"",0],["REMAP",3,"AB",1],["STARTUP",3,"AB",0]]:
        var name: String = spec[0]
        lab._picked(folder.path_join(name+".elf"))
        lab._start()
        var deadline := Time.get_ticks_msec()+3000
        while lab.active and ui.registers.is_empty() and Time.get_ticks_msec()<deadline:
            await process_frame
        for i in 4:
            await physics_frame
        _check(lab.active and not ui.registers.is_empty(),name+" boot")
        _check(ui.scope.count == spec[1],name+" GPIO")
        _check(lab.serial_text == spec[2],name+" TX")
        _check(ui.registers.get("dropped_tx",-1) == spec[3],name+" TX drops")
        if name in ["UART_POLL","UART_RESET","REMAP","NO_TE"]:
            ui.uart_panel.refresh()
            var view = ui.uart_panel
            if name == "UART_POLL":
                _check(view.transaction.text.contains("读取") and view.headline.text.contains("时钟关闭"),"missed gated read")
            elif name == "UART_RESET":
                _check(view.transaction.text.contains("写入 8 位") and view.headline.text.contains("复位"),"missed reset")
            elif name == "REMAP":
                _check(view.rows[3][0].text.contains("PB6") and view.rows[3][0].text.contains("未配置") and not view.rows[3][1].text.contains("未配置"),"missed TX recovery")
            else:
                _check(view.rows[2][0].text == "TE = 0","missed disabled sender")
        if name == "MODES":
            _check(not lab.driven and ui.pin.text.contains("Z"),"release display")
        if name == "NO_TE":
            _check(ui.steps[1][1].text.contains("TE = 0"),"missing TE diagnostic")
        if name == "NO_CLOCK":
            _check(ui.registers.get("blocked_access",0) == 0x4014,"missing gated clock history")
        _check(ui.lab.remapped == (name == "REMAP"),"stale TX label")
        lab._stop()
