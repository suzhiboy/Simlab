extends PopupPanel

var ui
var draft := LineEdit.new()
var encoding := OptionButton.new()
var ending := OptionButton.new()
var output := RichTextLabel.new()
var send: Button
var lesson: Button
var status: Label
var instructions: Label
var stats: Label
var queued := 0

func build(workbench) -> void:
    ui = workbench
    theme = ui.root.theme
    add_theme_stylebox_override("panel",preload("res://UiTheme.gd").popup_box())
    var col = ui._col(self,12)
    col.custom_minimum_size.x = 610
    var title = ui._section(col,"terminal","USART1  ·  串口收发")
    lesson = ui._button(title,"载入控灯实验","book","保留接线并选择串口控灯固件",_lesson)
    ui._button(title,"关闭","tick","Esc 返回工作台",hide,"flat")
    instructions = ui._label(col,"",13,ui.DIM)
    var box = ui._panel(col,ui._style(ui.BASE,4,12,10,ui.BORDER))
    output.custom_minimum_size.y = 144
    output.scroll_following = true
    output.selection_enabled = true
    output.add_theme_font_override("normal_font",ui.mono)
    output.add_theme_color_override("default_color",ui.MINT)
    box.add_child(output)
    stats = ui._label(col,"",13,ui.DIM)
    var row = ui._row(col)
    for option in ["文本","HEX"]:
        encoding.add_item(option)
    for option in ["无换行","LF","CR","CRLF"]:
        ending.add_item(option)
    row.add_child(encoding)
    draft.size_flags_horizontal = Control.SIZE_EXPAND_FILL
    draft.placeholder_text = "输入文本，按 Enter 发送"
    encoding.item_selected.connect(func(index):
        draft.placeholder_text = "例如 31 3F 30" if index else "输入文本，按 Enter 发送"
    )
    row.add_child(draft)
    row.add_child(ending)
    send = ui._button(row,"发送","play","发送到模拟 USART1 接收队列",submit,"primary")
    draft.text_submitted.connect(func(_value): submit())
    status = ui._label(col,"",13,ui.INK)

func reset_counts() -> void:
    queued = 0
    if status:
        status.text = ""

func open() -> void:
    status.text = ""
    if ui.host.fw_path.get_file().get_basename()=="weather":
        instructions.text = "温湿度实验    发送 r 重新测量并更新 OLED    F12 查看协议记录"
    elif ui.host.fw_path.get_file().get_basename()=="irq_dma":
        instructions.text = "中断采集    s 采样一次    c 复制四次采样到 SRAM    Esc 返回调节电位器"
    elif ui.host.fw_path.get_file().get_basename()=="pwm_devices":
        instructions.text = "PWM 实验    r 红 0°    g 绿 90°    b 蓝 180°    m 混色 90°    Esc 查看舵机"
    elif ui.host.fw_path.get_file().get_basename()=="uart_digit":
        instructions.text = "数码管实验    输入 0–9 并发送，按 Esc 返回接线视图观察各段"
    else:
        instructions.text = "控灯实验    1 开灯    0 关灯    ? 查询    ·    载入后按 F5 启动，等待 READY"
    refresh()
    popup_centered()
    draft.grab_focus.call_deferred()

func _lesson() -> void:
    if not ui.host.active:
        hide()
        ui.host._picked("res://firmware/uart_led.elf")

func _process(_delta: float) -> void:
    if visible:
        refresh()

func refresh() -> void:
    var main = ui.host
    lesson.disabled = main.active
    send.disabled = not main.booted or not main.active or main.session.is_paused() or main.session.command_pending()
    if send.disabled:
        status.text = "仿真运行时可发送，当前输入已保留"
    var data: Dictionary = ui.registers
    stats.text = "已入队 %d B    固件已读 %d B    接收丢弃 %d B    固件发出 %d B" % [
        queued,data.get("read_rx",0),data.get("dropped_rx",0),data.get("sent_tx",0)]
    if main.fw_path.get_file().get_basename()=="irq_dma" or data.get("USART1_IRQ",0)>0:
        stats.text += "\nUSART1 中断 %d 次    DMA1 通道 1 剩余 %d    ADC1 %d"%[
            data.get("USART1_IRQ",0),data.get("DMA1_CNDTR1",0),data.get("ADC1_DR",0)]
    if output.text != main.serial_text:
        output.text = main.serial_text

func submit() -> void:
    refresh()
    if send.disabled:
        return
    var bytes := PackedByteArray()
    if encoding.selected==1:
        var hex := draft.text.replace(" ","").replace("\t","")
        if hex.length()%2 or hex.is_empty() or hex.length()>8192:
            status.text = "HEX 请输入 1–4096 个完整字节，例如 31 3F 30"
            return
        for i in hex.length():
            if not hex[i] in "0123456789abcdefABCDEF":
                status.text = "HEX 仅允许十六进制数字和空格"
                return
        bytes = hex.hex_decode()
    else:
        bytes = draft.text.to_utf8_buffer()
    bytes.append_array(["","\n","\r","\r\n"][ending.selected].to_utf8_buffer())
    if bytes.is_empty() or bytes.size()>4096:
        status.text = "每次发送 1–4096 字节，含换行"
    elif ui.host.session.send_uart(bytes):
        queued += bytes.size()
        status.text = "已入队 %d 字节，请查看固件已读和接收丢弃计数" % bytes.size()
        draft.clear()
    else:
        status.text = "未入队，请检查运行状态或稍后重试"
    draft.grab_focus()
