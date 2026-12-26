extends PopupPanel

const Catalog := preload("res://ExperimentCatalog.gd")
const CARDS := Catalog.CARDS
var cards := {}
var sources := {}
var search := LineEdit.new()
var category := OptionButton.new()
var scroll := ScrollContainer.new()
var empty: Label
var count_label: Label
var ui
var host
var sampling := preload("res://SamplingPlot.gd").new()
var capture := preload("res://CaptureGuide.gd").new()
var panel: PanelContainer
var heading: Button
var hint: Label
var repair: Button
var tutorial: Button
var feedback: Button
var buttons := {}
var experiment := ""
var step := 0
var first_reading := ""
var pixels := PackedByteArray()

func build(workbench) -> void:
    ui = workbench
    host = ui.host
    theme = ui.root.theme
    add_theme_stylebox_override("panel",preload("res://UiTheme.gd").popup_box())
    var stack = ui._col(self,14)
    var bar = ui._row(stack,8)
    ui._glyph(bar,"book",ui.DIM,18)
    ui._label(bar,"实验库",18,ui.INK,ui.strong)
    ui._space(bar)
    repair = ui._button(bar,"LED 排障","wave","修复一处接线和一处 GPIO 配置",func():
        hide()
        host.projects.request("repair")
    )
    tutorial = ui._button(bar,"首次闪灯引导","play","新建面包板闪灯实验副本",func():
        hide()
        host.projects.request("tutorial")
    ,"primary")
    var filters = ui._row(stack,10)
    filters.add_child(search)
    search.placeholder_text = "搜索实验、引脚或外设"
    search.clear_button_enabled = true
    search.size_flags_horizontal = Control.SIZE_EXPAND_FILL
    filters.add_child(category)
    category.add_item("全部分类")
    for group in Catalog.GROUPS:
        category.add_item(group)
    count_label = ui._label(filters,"",12,ui.DIM,ui.mono)
    search.text_changed.connect(func(_value): apply_filter())
    category.item_selected.connect(func(_index): apply_filter())
    stack.add_child(scroll)
    scroll.custom_minimum_size = Vector2(790,350)
    scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
    var grid := GridContainer.new()
    grid.columns = 2
    grid.add_theme_constant_override("h_separation",10)
    grid.add_theme_constant_override("v_separation",10)
    scroll.add_child(grid)
    empty = ui._label(scroll,"没有匹配的实验，请更换关键词或选择全部分类。",14,ui.DIM)
    var keys := ["key_dual","Digit"]
    for key in CARDS.keys()+Catalog.LESSONS:
        if key not in keys:
            keys.append(key)
    for key in keys:
        var spec := Catalog.details(key)
        var card = ui._panel(grid,ui._style(Color("1a1d22"),5,14,11,Color("252930")))
        cards[key] = card
        card.custom_minimum_size = Vector2(380,108)
        var body = ui._col(card,7)
        var row = ui._row(body,7)
        ui._glyph(row,spec[3],ui.DIM,15)
        ui._label(row,spec[0],14,ui.INK,ui.strong)
        ui._space(row)
        ui._label(row,spec[2],11,ui.DIM,ui.mono)
        ui._label(body,spec[1],12,ui.DIM)
        var actions = ui._row(body,6)
        buttons[key] = ui._button(actions,"直接运行","play","打开预编译副本，按 F5 启动",choose.bind(key))
        if Catalog.SOURCES.has(key):
            sources[key] = ui._button(actions,"创建源码副本","open","在工作台修改和编译 C 代码",_source.bind(key),"flat")
        ui._space(actions)
        ui._label(actions,Catalog.group_for(key),11,ui.MUTE)
    var info = ui._row(stack,8)
    ui._label(info,"打开后按 F5 运行。编译源码需要 Python、pyelftools 和 ARM 工具链。",12,ui.MUTE)
    ui._space(info)
    ui._button(info,"环境检查","chip","检查当前工具链",func():
        hide()
        host.projects.request("environment")
    ,"flat")
    feedback = ui._button(info,"实验反馈","book","查看本机首次闪灯记录，复制反馈",func():
        hide()
        ui.first_lab.report.open()
    ,"flat")
    panel = ui._panel(ui.lab.get_parent(),ui._style(ui.PANEL,6,10,6,ui.BORDER))
    panel.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT)
    panel.grow_horizontal = Control.GROW_DIRECTION_BEGIN
    panel.offset_left = -12
    panel.offset_right = -12
    panel.offset_top = 12
    var box = ui._col(panel,4)
    heading = ui._button(box,"","book","收起或展开实验步骤",func(): hint.visible = not hint.visible,"flat")
    box.add_child(capture)
    hint = ui._label(box,"",13,ui.MINT)
    capture.setup(ui,hint)
    capture.hide()
    box.add_child(sampling)
    sampling.hide()
    hint.visibility_changed.connect(_update_instruments)
    panel.hide()

func apply_filter() -> void:
    var term := search.text.strip_edges()
    var group := category.get_item_text(category.selected)
    var total := 0
    for key in cards:
        var fields: String = Catalog.search_text(key)
        var match_group := category.selected==0 or group==Catalog.group_for(key)
        cards[key].visible = match_group and (not term or fields.containsn(term))
        if cards[key].visible:
            total += 1
    count_label.text = "%d / %d"%[total,cards.size()]
    empty.visible = total==0
    scroll.scroll_vertical = 0

func _source(key: String) -> void:
    hide()
    host.projects.request("source:"+key)

func open() -> void:
    if host.active:
        host.projects.notice("请先按 Shift+F5 停止仿真，再打开实验库。")
        return
    search.clear()
    category.select(0)
    apply_filter()
    popup_centered()
    search.grab_focus.call_deferred()

func choose(key: String) -> void:
    hide()
    host.projects.request(("lesson:" if key in Catalog.LESSONS else "template:")+key)

func attach(key: String) -> void:
    if key=="Capture":
        ui.analyzer.preset_waveform([0,6,1,45],5000)
    experiment = key
    panel.visible = CARDS.has(key)
    hint.show()
    reset()

func _update_instruments() -> void:
    sampling.visible = experiment=="Sampling" and hint.visible
    capture.visible = experiment=="Capture" and hint.visible

func reset() -> void:
    _update_instruments()
    sampling.update_samples({})
    step = 0
    first_reading = ""
    pixels.clear()
    if panel and panel.visible:
        hint.add_theme_color_override("font_color",ui.MINT)
        if experiment=="Capture":
            heading.text = "输入捕获   ·   F12 对比波形"
            capture.reset()
            return
        heading.text = CARDS[experiment][0]+"   ·   "+CARDS[experiment][2]
        hint.text = "F5 运行   /   "+CARDS[experiment][1]

func stopped() -> void:
    if experiment=="Capture":
        heading.text = "输入捕获   ·   上次测量"
        hint.text = "已停止，按 F5 重新测量"
        hint.add_theme_color_override("font_color",ui.DIM)

func sampling_hint(state: Dictionary) -> String:
    if state.get("ADC1_MV",-1)<0:
        return "请检查电位器与 PA3 的连接"
    var count: int = state.get("ADC1_COUNT",0)
    if count==0:
        return "等待采样，若持续为零请检查 TIM3 触发和 ADC1"
    if state.get("DMA1_RING",[]).is_empty():
        return "ADC 已采样，检查 DMA1 通道 1 和缓冲区"
    if count>32 and not state.get("DMA1_HT_IRQ",0):
        return "未收到半满中断，检查 DMA HTIE 和 NVIC"
    if count>64 and not state.get("DMA1_TC_IRQ",0):
        return "未收到完成中断，检查 DMA TCIE 和 NVIC"
    return "F8 查看 SRAM   ·   0x20000000   ·   128 B"

func update_steps() -> void:
    if not panel.visible or not host.active or step==3:
        return
    if experiment=="MultiExti":
        hint.text = "A 亮 %d   ·   B 灭 %d   ·   C 翻转 %d"%[ui.registers.get("EXTI2_IRQ",0),ui.registers.get("EXTI3_IRQ",0),ui.registers.get("EXTI4_IRQ",0)]
    elif experiment=="Capture":
        capture.refresh()
    elif experiment=="Sampling":
        sampling.update_samples(ui.registers)
        hint.text = sampling_hint(ui.registers)
    elif experiment=="Digit":
        var digit: Dictionary = host.desk.parts.items.get(1,{})
        if digit.get("kind")!="digit":
            hint.text = "请接回数码管"
            return
        var mask: int = host.desk.parts.state(1)
        var level: int = ui.analyzer.live[4]
        if step==0 and host.serial_text.contains("DIGIT 0"):
            step = 1
        if step==1 and host.serial_text.ends_with("\n9\n") and level==0 and mask==111:
            step = 2
        if step==2 and host.serial_text.ends_with("\n8\n") and level==1 and mask==127:
            step = 3
        hint.text = ["等待数码管初始化","1/3   串口发送 9，让 e 段熄灭","2/3   串口发送 8，观察 PA4 上升沿","3/3   PA4 已升高，e 段点亮"][step]
        if host.serial_text.ends_with("\n8\n") and level==1 and not (mask&16):
            hint.text = "PA4 已输出高电平，请检查 e 段和共阴接线"
    elif experiment=="Weather":
        var bus: Dictionary = ui.analyzer.bus
        var output: String = host.serial_text.strip_edges()
        var reading := output.get_slice("\n",output.count("\n")).strip_edges()
        if reading.ends_with("I2C ERROR"):
            hint.text = "读取失败，请检查传感器电源、SCL、SDA"
            return
        if not reading.begins_with("T=") or not reading.ends_with("%"):
            return
        if not bus.get("enabled",false) or host.desk.displays.is_empty():
            hint.text = "已收到读数，请检查 OLED 接线"
            return
        if step==0:
            first_reading = reading
            pixels = bus.pixels.duplicate()
            step = 1
        if step==1 and reading!=first_reading and bus.pixels!=pixels:
            step = 3
        hint.text = "完成   "+reading+"   OLED 已更新" if step==3 else "已显示 "+first_reading+"  ·  进入交互调温后发 r"
