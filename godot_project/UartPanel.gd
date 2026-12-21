extends PopupPanel
## Compare a latched hardware transaction with the latest peripheral sample.

signal lesson_requested
signal replay_requested(pc: int)

var ui
var headline: Label
var advice: Label
var totals: Label
var transaction: Label
var source: Label
var instruction: Label
var hint: Label
var replay: Button
var lesson: Button
var rows := []
var pc := 0

func build(workbench) -> void:
    ui = workbench
    theme = ui.root.theme
    add_theme_stylebox_override("panel",preload("res://UiTheme.gd").popup_box())
    var col = ui._col(self,12)
    col.custom_minimum_size.x = 628
    var header = ui._section(col,"terminal","串口诊断")
    totals = ui._label(header,"",14,ui.DIM)
    var summary = ui._col(ui._panel(col,ui._style(ui.BASE,4,14,11,ui.BORDER)),6)
    headline = ui._label(summary,"",17,ui.INK,ui.strong)
    advice = ui._label(summary,"",14,ui.INK)
    var grid := GridContainer.new()
    grid.columns = 3
    grid.add_theme_constant_override("h_separation",16)
    grid.add_theme_constant_override("v_separation",9)
    col.add_child(grid)
    for title in ["检查项","首次受阻时","最近一次采样"]:
        var label: Label = ui._label(grid,title,13,ui.DIM)
        label.custom_minimum_size.x = 190
    for title in ["USART1 时钟与复位","串口使能  ·  UE","发送使能  ·  TE","TX 引脚模式"]:
        ui._label(grid,title,14,ui.INK)
        rows.append([ui._label(grid,"",14),ui._label(grid,"",14)])
    ui._line(col)
    var bar = ui._section(col,"chip","首次受阻指令")
    transaction = ui._label(bar,"",13,ui.DIM,ui.mono)
    var trace = ui._col(ui._panel(col,ui._style(ui.BASE,4,13,9)),5)
    source = ui._label(trace,"",14,ui.MINT)
    instruction = ui._label(trace,"",14,ui.INK,ui.mono)
    for label in [source,instruction]:
        label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
        label.clip_text = true
    hint = ui._label(col,"",13,ui.DIM)
    var foot = ui._row(col,8)
    lesson = ui._button(foot,"载入排障实验","book","切换到内置固件，按 F5 启动",_lesson)
    ui._space(foot)
    ui._button(foot,"关闭","tick","按 Esc 返回工作台",hide)
    replay = ui._button(foot,"重启并断在此处","reset","重置本轮记录并在该地址添加断点，已有断点仍然有效",_replay,"primary")

func open() -> void:
    refresh()
    popup_centered()

func _lesson() -> void:
    if not lesson.disabled:
        hide()
        lesson_requested.emit()

func _replay() -> void:
    if not replay.disabled:
        hide()
        replay_requested.emit(pc)

static func conditions(data: Dictionary) -> Array:
    if data.is_empty():
        return []
    var clock := ["时钟已打开",true]
    if data.RCC_APB2RSTR & 0x4000:
        clock = ["复位尚未解除",false]
    elif not (data.RCC_APB2ENR & 0x4000):
        clock = ["时钟关闭",false]
    var ue := bool(data.USART1_CR1 & 0x2000)
    var te := bool(data.USART1_CR1 & 8)
    var mapped := bool(data.AFIO_MAPR & 4)
    var pin := "PB6" if mapped else "PA9"
    var mode: int = ((data.GPIOB_CRL >> 24) if mapped else (data.GPIOA_CRH >> 4)) & 15
    var routed := bool(mode & 3) and bool(mode & 8)
    return [clock,["UE = 1" if ue else "UE = 0",ue],["TE = 1" if te else "TE = 0",te],
        [pin + ("  ·  复用输出" if routed else "  ·  未配置复用输出"),routed]]

func _explain(first: Dictionary, failed: int) -> void:
    match failed:
        0:
            if first.RCC_APB2RSTR & 0x4000:
                headline.text = "访问时 USART1 仍在复位"
                advice.text = "先将 RCC_APB2RSTR 的 USART1RST 清零，再配置并使用串口。"
            else:
                headline.text = "访问时 USART1 时钟关闭"
                advice.text = "先打开 RCC_APB2ENR 的 USART1EN，再重新写入串口配置。"
        1:
            headline.text = "写入数据时串口尚未使能"
            advice.text = "发送前将 USART1_CR1 中的 UE 设为 1，并检查 TE 位。"
        2:
            headline.text = "写入数据时发送器尚未开启"
            advice.text = "第一次写入 USART1_DR 前，先把 USART1_CR1 中的 TE 设为 1。"
        3:
            var pin := "PB6" if first.AFIO_MAPR & 4 else "PA9"
            headline.text = "写入数据时 TX 引脚没有配置为复用输出"
            advice.text = "核对 AFIO_MAPR 的 USART1 重映射位，打开 GPIO 时钟并将 %s 配置为复用输出。" % pin
        _:
            headline.text = "固件访问串口时受阻"
            advice.text = "按 F2 检查外设时钟、引脚模式和串口配置。"

func refresh() -> void:
    var data: Dictionary = ui.registers
    var first: Dictionary = data.get("first_uart",{})
    var sent: int = data.get("sent_tx",0)
    var drops: int = data.get("dropped_tx",0)
    totals.text = "USART1     已发 %d B    ·    丢失 %d B" % [sent,drops]
    var columns := [conditions(first),conditions(data)]
    var failed := [-1,-1]
    for j in 2:
        for i in rows.size():
            var item: Label = rows[i][j]
            var entry: Array = ["—",false] if columns[j].is_empty() else columns[j][i]
            item.text = entry[0]
            var tint: Color = ui.DIM
            if not columns[j].is_empty():
                tint = ui.MINT if entry[1] else ui.WARN
                if not entry[1] and failed[j] == -1:
                    failed[j] = i
            item.add_theme_color_override("font_color",tint)
    pc = first.get("pc",0)
    lesson.disabled = ui.host.active or ui.host.mcu == null
    replay.disabled = pc == 0 or ui.host.mcu == null
    headline.add_theme_color_override("font_color",ui.WARN if not first.is_empty() else ui.MINT)
    if first.is_empty():
        transaction.text = ""
        source.text = "本轮尚未记录受阻的 USART1 访问"
        instruction.text = "可载入排障实验，观察第一个字节为何没有发出。" if not ui.uart_lesson else "第一次写入问号时，检查 TE 是否已经打开。"
        if data.is_empty():
            headline.text = "等待固件启动"
            advice.text = "按 F5 运行，串口监视器会显示固件通过 USART1 发出的内容。"
        elif sent:
            headline.text = "已观察到串口发送"
            advice.text = "未记录受阻访问。发送计数按整轮统计，清空串口窗口不会改变计数。"
        else:
            headline.text = "尚未观察到发送"
            advice.text = "程序可能仍在初始化、暂停或未使用串口。按 F8 查看当前指令。"
        hint.text = "停止后可切换实验。查看诊断不会暂停 CPU。"
    else:
        _explain(first,failed[0])
        var operation := "写入" if first.write else "读取"
        var value := "  ·  0x%X" % first.value if first.write else ""
        var time := "< 1 µs" if first.time_us == 0 else "%d µs" % first.time_us
        transaction.text = "%s   ·   %s %d 位   0x%08X%s" % [time,operation,8*first.width,first.address,value]
        var location: Dictionary = ui.host.debugger.source_at(pc)
        source.text = "PC  0x%08X     %s" % [pc,location.get("where","无匹配的源码映射")]
        instruction.text = location.get("code","仍可使用地址断点，按 F11 执行单条指令。")
        var status := "最近采样的发送配置已就绪。" if failed[1] == -1 else "最近采样仍有配置项未就绪。"
        hint.text = status + "重启会清空本轮记录，其他断点仍有效。"
    source.tooltip_text = source.text
    instruction.tooltip_text = instruction.text
