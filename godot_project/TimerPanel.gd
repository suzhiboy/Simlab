extends PopupPanel

const Scope := preload("res://Scope.gd")
const PINS := [0,1,2,3,6,7,16,17,22,23,24,25]
const NAMES := ["PA0","PA1","PA2","PA3","PA6","PA7","PB0","PB1","PB6","PB7","PB8","PB9"]
var output: OptionButton
var enabled: CheckBox
var period: SpinBox
var duty: SpinBox
var rate: Label
var views := {}
var plot := Scope.new()
var ui
var timer := 0
var channel := 0
var timer_buttons := []
var channel_buttons := []
var clock_label: Label
var pin_label: Label
var summary: Label
var detail: Label
var timer_data: Label
var sys_data: Label
var irq_data: Label
var line_state: Label
var measured: Label

func build(workbench, chart: Control) -> void:
    ui = workbench
    theme = ui.root.theme
    for id in PINS:
        var trace := Scope.new()
        trace.font = ui.mono
        trace.hide()
        chart.add_child(trace)
        views[id] = trace
    add_theme_stylebox_override("panel",preload("res://UiTheme.gd").popup_box())
    var col = ui._col(self,11)
    col.custom_minimum_size.x = 550
    var title = ui._section(col,"wave","定时器与中断")
    clock_label = ui._label(title,"",14,ui.DIM,ui.mono)
    var choices = ui._row(col,6)
    for i in 3:
        var b = ui._button(choices,"TIM%d"%(i+2),"clock","选择定时器",select_timer.bind(i))
        b.toggle_mode = true
        timer_buttons.append(b)
    ui._space(choices)
    for i in 4:
        var b = ui._button(choices,"CH%d"%(i+1),"wave","选择输出通道",select_channel.bind(i))
        b.toggle_mode = true
        channel_buttons.append(b)
    var container = ui._col(ui._panel(col,ui._style(ui.BASE,4,12,9,ui.BORDER)),6)
    var metrics = ui._row(container)
    pin_label = ui._label(metrics,"",15,ui.INK,ui.mono)
    ui._space(metrics)
    summary = ui._label(metrics,"",16,ui.MINT,ui.mono)
    plot.font = ui.mono
    plot.custom_minimum_size.y = 105
    container.add_child(plot)
    line_state = ui._label(container,"",13,ui.DIM)
    measured = ui._label(container,"",13,ui.MINT)
    timer_data = ui._label(col,"",15,ui.INK,ui.mono)
    detail = ui._label(col,"",14,ui.DIM,ui.mono)
    ui._line(col)
    var irq_row = ui._section(col,"chip","中断统计")
    irq_data = ui._label(irq_row,"",14,ui.MINT,ui.mono)
    sys_data = ui._label(col,"",14,ui.INK,ui.mono)
    ui._line(col)
    var row = ui._row(col,6)
    enabled = CheckBox.new()
    enabled.text = "信号发生器"
    row.add_child(enabled)
    output = OptionButton.new()
    row.add_child(output)
    for pin in NAMES:
        output.add_item(pin)
    period = SpinBox.new()
    period.max_value = 1000000
    period.min_value = 100
    period.suffix = "μs"
    period.custom_minimum_size.x = 116
    period.tooltip_text = "周期 100–1000000 微秒"
    duty = SpinBox.new()
    duty.suffix = "%"
    duty.tooltip_text = "高电平占空比 0–100%"
    for field in [period,duty]:
        row.add_child(field)
        field.value_changed.connect(func(_v): update_rate())
    rate = ui._label(row,"",13,ui.DIM)
    restore_generator([])
    ui._label(col,"周期与占空比在启动时生效。请在停止后调整，避免与输出引脚冲突。",12,ui.DIM)
    var footer = ui._row(col)
    ui._label(footer,"上方为寄存器计算值，下方按网络最近完整周期实测",13,ui.DIM)
    ui._space(footer)
    ui._button(footer,"关闭","tick","返回工作台",hide,"primary")
    refresh()

func update_rate() -> void:
    if rate:
        rate.text = "%.2f Hz"%(1000000.0/period.value)

func generator() -> Array:
    return [enabled.button_pressed,PINS[output.selected],int(period.value),int(duty.value)]

func restore_generator(config: Array) -> void:
    if not config:
        config = [false,6,1000,50]
    enabled.button_pressed = config[0]
    output.select(PINS.find(int(config[1])))
    period.value = config[2]
    duty.value = config[3]
    update_rate()

func configure() -> bool:
    var settings := generator()
    return ui.host.mcu.set_generator(settings[1],settings[2] if settings[0] else 0,settings[3])

func network_edge(pin: int, level: int, at: int) -> void:
    if views.has(pin):
        views[pin].record(level==1,at,level>=0)

func open() -> void:
    refresh()
    popup_centered()

func select_timer(i: int) -> void:
    timer = i
    refresh()

func select_channel(i: int) -> void:
    channel = i
    refresh()

func clear() -> void:
    for trace in views.values():
        trace.clear()
    timer = 0
    channel = 0

func metrics(t: int, ch: int) -> Array:
    var r: Dictionary = ui.registers
    if ui.host.session == null:
        return ["—","—","等待固件运行"]
    if t==1 and ch==0 and (r.get("TIM3_CCMR1",0)&255)==1:
        return ["输入捕获","TI1","PA6   ·   读取 CCR1 锁存值"]
    var values: Dictionary = ui.host.session.pwm_metrics(r,t,ch)
    match values.status:
        "waiting": return ["—","—","等待固件运行"]
        "gated": return ["—","—","时钟关闭或处于复位状态"]
        "stopped": return ["—","—","计数器停止"]
        "disabled": return ["—","—","计数中，当前通道未启用 PWM 输出"]
    var pad: int = PINS[t*4+ch]
    var key := ("GPIOA_" if pad<16 else "GPIOB_")+("CRL" if pad%16<8 else "CRH")
    var cfg: int = (r[key] >> (4*(pad%8)))&15
    var desc := "复用输出    ·    PWM %d"% values.mode
    if r.AFIO_MAPR & [0x300,0xc00,0x1000][t]:
        desc = "当前定时器重映射尚未模拟"
    elif not (cfg & 3) or not (cfg&8):
        desc = "默认引脚未配置复用输出"
    elif cfg&4:
        desc = "开漏输出，高电平阶段释放引脚"
    return ["%.2f Hz"%values.frequency,"%.1f%%"%(values.duty*100.0),desc]

func refresh() -> void:
    enabled.disabled = ui.host.active
    output.disabled = ui.host.active
    period.editable = not ui.host.active
    duty.editable = not ui.host.active
    for i in 3:
        timer_buttons[i].button_pressed = i==timer
    for i in 4:
        channel_buttons[i].button_pressed = i==channel
    var r: Dictionary = ui.registers
    var prefix := "TIM%d_"%(timer+2)
    var id: int = timer*4+channel
    var trace: Control = views[PINS[id]]
    plot.copy_trace(trace)
    var m := metrics(timer,channel)
    pin_label.text = "TIM%d_CH%d  /  %s"%[timer+2,channel+1,NAMES[id]]
    line_state.text = "%s    ·    %d 次引脚变化"%[m[2],trace.count]
    summary.text = m[0]+"    "+m[1]
    measured.text = "网络实测    "+ui.lab.parts.meter.reading(PINS[id])
    clock_label.text = "HCLK %.2f MHz  /  TIM %.2f MHz"%[r.get("HCLK_HZ",0)/1e6,r.get("TIM_HZ",0)/1e6]
    var field := func(key): return r.get(prefix+key,0)
    timer_data.text = "PSC %5d    ARR %5d    CCR%d %5d    CNT %5d"%[field.call("PSC"),field.call("ARR"),channel+1,field.call("CCR"+str(channel+1)),field.call("CNT")]
    detail.text = "CR1 %04X   DIER %04X   SR %04X   CCER %04X   NVIC %s"%[field.call("CR1"),field.call("DIER"),field.call("SR"),field.call("CCER"),"ON" if r.get("NVIC_ISER0",0)&(1<<(28+timer)) else "OFF"]
    irq_data.text = "TIM2 %d   TIM3 %d   TIM4 %d   EXTI0 %d   EXTI1 %d"%[
        r.get("TIM2_IRQ",0),r.get("TIM3_IRQ",0),r.get("TIM4_IRQ",0),r.get("EXTI0_IRQ",0),r.get("EXTI1_IRQ",0)]
    if r.get("NVIC_ISER0",0)&0x700:
        irq_data.text = "EXTI2 %d    EXTI3 %d    EXTI4 %d"%[r.get("EXTI2_IRQ",0),r.get("EXTI3_IRQ",0),r.get("EXTI4_IRQ",0)]
    sys_data.text = "SysTick %s    LOAD %d    VAL %d    IRQ %d"%["ON" if r.get("SYST_CTRL",0)&1 else "OFF",r.get("SYST_LOAD",0),r.get("SYST_VAL",0),r.get("SYST_IRQ",0)]
