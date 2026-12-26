extends HBoxContainer

var ui
var pa0: Label
var pa6: Label
var irq: Label
var uart: Label
var hint: Label

func setup(workbench, message: Label) -> void:
    ui = workbench
    hint = message
    add_theme_constant_override("separation",12)
    pa0 = _reading("PA0 µs")
    pa6 = _reading("PA6 µs")
    irq = _reading("TIM3 IRQ")
    uart = _reading("UART µs")

func _reading(title: String) -> Label:
    var col = ui._col(self,1)
    col.custom_minimum_size.x = 64
    col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
    var caption = ui._label(col,title,12,ui.DIM,ui.mono)
    caption.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
    var value = ui._label(col,"—",15,ui.INK,ui.mono)
    value.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
    return value

func reset() -> void:
    for label in [pa0,pa6,irq,uart]:
        label.text = "—"
    _show("按 F5 运行，对比 PA0 和 PA6 的周期",ui.DIM)

func _show(message: String, color: Color) -> void:
    hint.text = message
    hint.add_theme_color_override("font_color",color)

# A UART packet may stop in the middle of a line. Only use the last complete report.
static func last_report(text: String) -> int:
    var lines := text.right(32).split("\n")
    if lines.size()<2 or not lines[-2].ends_with(" us"):
        return -1
    var digits := lines[-2].trim_suffix(" us")
    if digits.is_empty() or digits.length()>6 or not digits.is_valid_int() or digits[0] in ["+","-"]:
        return -1
    return digits.to_int()

func refresh() -> void:
    var desk = ui.host.desk
    var meter = desk.parts.meter
    var source = meter.channels[0]
    var input = meter.channels[6]
    var sent: bool = source.valid(meter.now)
    var received: bool = input.valid(meter.now)
    var count: int = ui.registers.get("TIM3_IRQ",0)
    var report := last_report(ui.host.serial_text)
    pa0.text = str(source.period) if sent else "—"
    pa6.text = str(input.period) if received else "—"
    irq.text = str(count)
    uart.text = str(report) if report>=0 else "—"
    if ui.host.debug_paused:
        _show("已暂停，按 F5 继续采样",ui.DIM)
        return
    var nets: PackedInt64Array = desk.net_ids()
    var generator: Array = ui.timing.generator()
    var injected: bool = generator[0] and nets[generator[1]]==nets[6]
    if input.level==-2 or source.level==-2:
        _show("电平冲突，请检查接线和 F3 信号源",ui.WARN)
    elif injected and generator[3] in [0,100]:
        _show("信号源输出恒定电平，请在 F3 调整占空比",ui.WARN)
    elif not received:
        if injected:
            _show("等待 PA6 上的信号源产生完整周期",ui.DIM)
        elif sent and nets[0]!=nets[6]:
            _show("PA0 有脉冲，停机检查 PA0 → PA6 跳线",ui.WARN)
        elif not sent and meter.now>3000:
            _show("PA0 暂无完整周期，按 F3 检查 TIM2",ui.WARN)
        else:
            _show("等待 PA6 上的两个上升沿",ui.DIM)
    elif count==0:
        _show("PA6 有脉冲，按 F3 检查 TIM3 中断",ui.WARN)
    elif report<0 and ui.registers.has("first_uart") and not ui.registers.get("sent_tx",0):
        _show("串口访问受阻，按 F4 查看原因",ui.WARN)
    elif report<0:
        _show("TIM3 已触发，等待串口周期报告",ui.DIM)
    elif input.period>65535 and report==input.period%65536:
        _show("周期超出 16 位，串口显示回绕后的值",ui.WARN)
    elif report!=input.period:
        _show("PA6 与串口周期不同，请检查 TIM3 计数频率",ui.WARN)
    elif injected:
        _show("F3 信号源已接入，PA6 与串口周期一致",ui.MINT)
    elif nets[0]!=nets[6]:
        _show("PA6 有独立信号，未连接 PA0",ui.WARN)
    elif sent and source.period==input.period:
        _show("PA0、PA6 与串口周期一致",ui.MINT)
    else:
        _show("请按 F12 对比两端波形",ui.DIM)
