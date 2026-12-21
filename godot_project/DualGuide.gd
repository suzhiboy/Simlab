extends PanelContainer

const Design := preload("res://UiTheme.gd")
var ui
var desk
var heading: Label
var hint: Label
var evidence: Label
var step := "idle"
var stage := 0
var complete := false
var pending := false
var baseline := 0
var previous := -1
var edge_at := -1
var output_at := -1
var elapsed := 0.0
var settle_until := 0

func setup(workbench) -> void:
    ui = workbench
    desk = ui.host.desk
    var column = ui._col(self,5)
    heading = ui._label(column,"",13,ui.INK,ui.strong)
    heading.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
    hint = ui._label(column,"",12,ui.DIM)
    hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
    evidence = ui._label(column,"",11,ui.MINT,ui.mono)
    reset()

func reset() -> void:
    stage = 0
    complete = false
    pending = false
    edge_at = -1
    output_at = -1
    previous = -1
    step = ""
    if ui.host.mcu.is_connected(&"logic_changed",_edge):
        ui.host.mcu.disconnect(&"logic_changed",_edge)
    refresh()

func _process(delta: float) -> void:
    elapsed += delta
    if elapsed>=0.08:
        elapsed = 0
        refresh()

func _show(code: String, title: String, message: String, count: int) -> void:
    var tint: Color = ui.WARN if code in ["contact","irq","output","led"] else ui.MINT
    if code!=step:
        add_theme_stylebox_override("panel",Design.callout(tint,Design.CARD,4,10,8))
    step = code
    heading.text = title
    hint.text = message
    var steps := PackedStringArray()
    for i in 4:
        steps.append(("● " if i<count else "○ ")+["输入","中断","输出","LED"][i])
    evidence.text = "   ".join(steps)

func _button() -> Dictionary:
    var found := {}
    for p in desk.parts.items.values():
        if p.get("lesson_pad",-1)==24+stage:
            if found:
                return {}
            found = p
    return found

func pressed(p: Dictionary) -> void:
    refresh()
    if complete or not ui.host.booted or p.get("lesson_pad",-1)!=24+stage:
        return
    var data: Dictionary = ui.host.session.get_peripherals()
    baseline = data.get("EXTI%d_IRQ"%stage,-1)
    var levels = data.get("gpio_logic",[])
    previous = levels[stage] if levels.size()>stage else -1
    if not ui.host.mcu.is_connected(&"logic_changed",_edge):
        ui.host.mcu.connect(&"logic_changed",_edge)
    pending = baseline>=0
    settle_until = Time.get_ticks_msec()+120
    edge_at = -1
    output_at = -1

func _edge(pin: int, level: int, time_us: int) -> void:
    if not pending or not ui.host.active or desk.lesson!=4:
        return
    if pin==stage:
        if previous==1 and level==0 and edge_at<0:
            edge_at = time_us
        previous = level
    if pin==45 and edge_at>=0 and time_us>=edge_at and level==stage:
        output_at = time_us

func refresh() -> void:
    visible = desk.lesson==4
    if not visible:
        return
    if not ui.host.active or not ui.host.booted:
        _show("idle","双按键排障","未运行 · 按 F5 启动，先点亮再熄灭。",0)
        return
    if complete:
        _show("done","两路验证通过","已记录两次输入下降沿、对应中断和 PC13 翻转，外接 LED 先亮后灭。",4)
        return
    var button := _button()
    var pin := "PA%d"%stage
    var irq := "EXTI%d"%stage
    if not button:
        _show("contact","01 / 请确认按键","找不到唯一的 "+pin+" 实验按键。请核对元件或重新载入双按键实验。",0)
        return
    if not desk.connected(button,[38,24+stage]) or ui.analyzer.endpoint_pins(button.first+1).size()!=1:
        _show("contact","01 / 接触未建立","检查 "+pin+" 对应按键的 COM → GND 和 NO → "+pin+"，排除错接或短接。",0)
        return
    if not pending:
        _show("ready","%d / 2   %s"%[stage+1,button.title],"按下并松开 "+pin+" 对应按键，观察 LED "+("点亮" if stage==0 else "熄灭")+"。",0)
        return
    if ui.host.debug_paused:
        _show("paused","仿真已暂停","按 F5 继续后核对 "+irq+" 和 PC13。",int(edge_at>=0))
        return
    if Time.get_ticks_msec()<settle_until and output_at<0:
        _show("sampling","正在检查 "+irq,"等待输入与中断采样。",int(edge_at>=0))
        return
    if edge_at<0:
        _show("contact","01 / 接触未建立","未检测到 "+pin+" 下降沿。松开后重试，检查输入上拉和触点。",0)
        return
    var regs: Dictionary = ui.registers
    if regs.get(irq+"_IRQ",-1)<=baseline:
        _show("irq","02 / 中断未触发",pin+" 已拉低。检查 "+irq+" 的下降沿、屏蔽位和 NVIC 使能。",1)
        return
    if output_at<0 or not ui.host.driven or int(ui.host.high)!=stage or desk.circuit.level(21)!=stage:
        _show("output","03 / PC13 输出异常",irq+" 计数已增加。检查 PC13 输出模式与中断处理函数。",2)
        return
    if "输出" not in ui.pin_trace.mode_for(45,regs) or ui.analyzer.endpoint_pins(21).size()!=1:
        _show("output","03 / 检查输出模式","检查 PC13 是否配置为输出，并排除多个 GPIO 相连。",2)
        return
    var leds: Array = desk.parts.items.values().filter(func(p): return p.kind=="led")
    if leds.size()>1:
        _show("led","04 / LED 不确定","检测到多只 LED，请保留一只实验 LED 后重试。",3)
        return
    var connected: bool = not leds.is_empty() and desk.connected(leds[0],[37,21])
    if not connected or desk.circuit.level(leds[0].first)!=1 or desk.parts.state(leds[0].id)!=1-stage:
        _show("led","04 / 检查 LED 接线","PC13 已翻转。检查外接 LED 是否断线，A 接 3.3 V，K 接 PC13。",3)
        return
    pending = false
    complete = stage==1
    stage = 1
    refresh()
