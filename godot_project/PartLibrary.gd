extends PanelContainer

class Card extends Button:
    var kind: String
    func _get_drag_data(_point: Vector2) -> Variant:
        var image := TextureRect.new()
        image.texture = icon
        image.mouse_filter = Control.MOUSE_FILTER_IGNORE
        set_drag_preview(image)
        return kind

var ui
var view
var parts
var column: VBoxContainer
var filter: LineEdit
var category: OptionButton
var adjustment: SpinBox
var range_picker: OptionButton
var temperature: SpinBox
var humidity: SpinBox
var repeat: CheckBox
var cards := {}
var entries: VBoxContainer
var templates: FileDialog
var details: VBoxContainer
var info: Label
var title: LineEdit
var tint: ColorPickerButton
var collapse: Button
var list: ScrollContainer
var desk
var mode: Button
var readout: Label
var live: VBoxContainer
var instructions: Label
var pull: OptionButton
var binding: OptionButton
var bounce: SpinBox
var controls: HBoxContainer
var lesson_picker: OptionButton
var load_lesson: Button
var dual_board
var layout_button: Button
var guide
var editor: VBoxContainer
var network
var network_scroll: ScrollContainer
var network_button: Button

func show_network(on: bool) -> void:
    if not network:
        return
    if on and desk.interactive:
        desk.set_mode(false)
    view.cancel()
    network_scroll.visible = on
    network.visible = on
    editor.visible = not on and not desk.interactive
    live.visible = not on and desk.interactive
    network_button.text = "返回" if on else "网络"
    if on:
        network.refresh()
    else:
        view.focus_wire(-1)

func setup(workbench) -> void:
    if ui:
        update_selection()
        return
    filter = LineEdit.new()
    category = OptionButton.new()
    adjustment = SpinBox.new()
    range_picker = OptionButton.new()
    repeat = CheckBox.new()
    title = LineEdit.new()
    tint = ColorPickerButton.new()
    list = ScrollContainer.new()
    ui = workbench
    view = ui.lab.wiring
    parts = ui.lab.parts
    if not view:
        column = VBoxContainer.new()
        add_child(column)
        return
    if view:
        view.selection_changed.connect(update_selection)
    add_theme_stylebox_override("panel",ui._style(ui.PANEL,0,14,12))
    var stack = ui._col(self,8)
    collapse = ui._button(stack,"元器件库","book","收起或展开元器件库",_toggle,"flat")
    collapse.alignment = HORIZONTAL_ALIGNMENT_LEFT
    collapse.add_theme_color_override("font_color",ui.INK)
    column = ui._col(stack,7)
    column.custom_minimum_size.x = 234
    column.size_flags_vertical = SIZE_EXPAND_FILL
    desk = ui.host.desk
    var tabs = ui._row(column,4)
    mode = ui._button(tabs,"进入交互","play","切换编辑与运行交互模式",func(): desk.set_mode(not desk.interactive))
    mode.size_flags_horizontal = SIZE_EXPAND_FILL
    network_button = ui._button(tabs,"网络","wave","查看网络、线路和接线检查",func(): show_network(not network.visible))
    var lessons = ui._row(column,4)
    lesson_picker = OptionButton.new()
    for text in desk.LESSON_NAMES:
        lesson_picker.add_item(text)
    lessons.add_child(lesson_picker)
    lesson_picker.size_flags_horizontal = SIZE_EXPAND_FILL
    load_lesson = ui._button(lessons,"载入","open","打开独立实验副本，按 F5 运行",func(): desk.host.projects.request("lesson:"+desk.LESSONS[lesson_picker.selected]))
    dual_board = preload("res://DualBoard.gd").new()
    add_child(dual_board)
    dual_board.setup(ui)
    layout_button = ui._button(column,"面包板布局预览","cube","将双按键实验插到全尺寸面包板",dual_board.open)
    layout_button.hide()
    var files = ui._row(column,4)
    for action in ["保存","打开","撤销","重做"]:
        var b := Button.new()
        b.text = action
        files.add_child(b)
        b.size_flags_horizontal = SIZE_EXPAND_FILL
        b.pressed.connect(_file_action.bind(action))
    network = preload("res://NetworkPanel.gd").new()
    network_scroll = ScrollContainer.new()
    column.add_child(network_scroll)
    network_scroll.size_flags_vertical = SIZE_EXPAND_FILL
    network_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
    network_scroll.hide()
    network_scroll.add_child(network)
    network.size_flags_horizontal = SIZE_EXPAND_FILL
    network.hide()
    network.setup(ui)
    live = ui._col(column,12)
    instructions = ui._label(live,"",14,ui.INK)
    instructions.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
    readout = ui._label(live,"",14,ui.MINT)
    readout.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
    guide = preload("res://DualGuide.gd").new()
    live.add_child(guide)
    guide.setup(ui)
    ui._label(live,"鼠标按住按键，松开回弹\n点击开关或拨码切换状态\nF5 启动 / 继续    Shift+F5 停止",13,ui.DIM)
    editor = ui._col(column,5)
    editor.size_flags_vertical = SIZE_EXPAND_FILL
    filter.placeholder_text = "搜索名称、用途或引脚"
    filter.clear_button_enabled = true
    editor.add_child(filter)
    filter.text_changed.connect(func(_text): _filter())
    var row = ui._row(editor)
    row.add_child(category)
    category.add_item("全部")
    row.add_child(repeat)
    repeat.text = "连续放置"
    category.item_selected.connect(func(_index): _filter())
    repeat.toggled.connect(func(_on): view.cancel())
    list.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
    list.size_flags_vertical = SIZE_EXPAND_FILL
    editor.add_child(list)
    templates = FileDialog.new()
    add_child(templates)
    templates.access = FileDialog.ACCESS_FILESYSTEM
    templates.file_mode = FileDialog.FILE_MODE_OPEN_FILE
    templates.filters = PackedStringArray(["*.simpart ; 基础元件模板"])
    templates.file_selected.connect(func(path):
        if not import_template(path):
            ui.show_notice("模板无效或 ID 已存在，请检查名称、行为、引脚和颜色。")
    )
    ui._button(row,"模板","open","导入 .simpart 到本次会话",func(): templates.popup_centered_ratio(0.8),"flat")
    entries = ui._col(list,6)
    entries.size_flags_horizontal = SIZE_EXPAND_FILL
    var categories := []
    for kind in parts.catalog:
        var spec: Dictionary = parts.catalog[kind]
        if not spec.category in categories:
            categories.append(spec.category)
            category.add_item(spec.category)
        add_card(kind,spec)
    ui._line(editor)
    info = ui._label(editor,"",13,ui.MINT)
    details = ui._col(editor,6)
    title.max_length = 20
    title.placeholder_text = "显示名称"
    details.add_child(title)
    title.text_submitted.connect(func(_text): title.release_focus())
    title.focus_exited.connect(_rename)
    tint.edit_alpha = false
    tint.tooltip_text = "设置 LED 发光颜色"
    tint.custom_minimum_size.y = 26
    var color_row = ui._row(details)
    ui._label(color_row,"LED 颜色",13,ui.DIM)
    tint.size_flags_horizontal = SIZE_EXPAND_FILL
    color_row.add_child(tint)
    tint.color_changed.connect(_color)
    controls = ui._row(details,3)
    pull = OptionButton.new()
    for label in ["无外拉","下拉","上拉"]:
        pull.add_item(label)
    pull.tooltip_text = "信号端外接弱下拉或上拉"
    controls.add_child(pull)
    pull.item_selected.connect(_configure)
    binding = OptionButton.new()
    binding.add_item("无键")
    for code in range(65,91):
        binding.add_item(String.chr(code))
    binding.tooltip_text = "绑定键盘字母"
    binding.item_selected.connect(_configure)
    controls.add_child(binding)
    bounce = SpinBox.new()
    bounce.max_value = 100
    bounce.suffix = "ms"
    bounce.tooltip_text = "抖动时间，0 关闭"
    bounce.value_changed.connect(_configure)
    controls.add_child(bounce)
    adjustment.suffix = "%"
    adjustment.max_value = 100
    adjustment.value_changed.connect(_adjust)
    controls.add_child(adjustment)
    for option in ["直流电压","频率","占空比"]:
        range_picker.add_item(option)
    range_picker.item_selected.connect(_adjust)
    controls.add_child(range_picker)
    temperature = SpinBox.new()
    temperature.min_value = -40
    temperature.max_value = 125
    temperature.suffix = "°C"
    humidity = SpinBox.new()
    humidity.suffix = "%RH"
    for spin in [temperature,humidity]:
        controls.add_child(spin)
        spin.value_changed.connect(_climate)
    var actions = ui._row(details,4)
    for pair in [["旋转","rotate"],["复制","copy"],["删除","delete"],["还原","reset"]]:
        var b := Button.new()
        b.text = pair[0]
        b.size_flags_horizontal = SIZE_EXPAND_FILL
        actions.add_child(b)
        b.pressed.connect(_command.bind(pair[1]))
    ui._label(editor,"拖动移动  ·  Q 旋转  ·  Ctrl+D 复制",12,ui.DIM)
    update_selection()

func _thumbnail(kind: String, color: Color) -> Texture2D:
    var shape: String = {
        "breadboard":"<rect x='5' y='5' width='38' height='38' rx='3' fill='#dce1e1'/><path d='M9 10h30' stroke='#e44b54'/><path d='M9 38h30' stroke='#307acc'/><path d='M9 15h30M9 20h30M9 28h30M9 33h30' stroke='#414853' stroke-width='2' stroke-dasharray='2 3'/>",
        "sht":"<rect x='12' y='8' width='24' height='28' rx='2' fill='#37a387'/><rect x='17' y='14' width='14' height='15' fill='#19242b'/><circle cx='24' cy='21' r='4' fill='#c9ae77'/>",
        "oled":"<rect x='4' y='10' width='40' height='24' rx='3' fill='#0b1322'/><path d='M11 18h21M11 24h15' stroke='#5cddff' stroke-width='3'/>",
        "pot":"<circle cx='24' cy='23' r='14' fill='#4999b7'/><path d='M24 23l7 -10' stroke='white' stroke-width='3'/>",
        "dmm":"<rect x='11' y='6' width='26' height='34' rx='3' fill='#eeb745'/><rect x='14' y='9' width='20' height='10' fill='#18382b'/><circle cx='24' cy='29' r='6' fill='#222'/>",
        "quad":"<rect x='3' y='11' width='42' height='24' rx='3' fill='#15191d'/><path d='M9 15h5v15H9Z M19 15h5v15h-5Z M29 15h5v15h-5Z M39 15v15' stroke='#ff6848' fill='none' stroke-width='2'/>",
        "keypad":"<path d='M12 10h24v24H12Z M12 18h24M12 26h24M20 10v24M28 10v24' stroke='#7bdccb' fill='none' stroke-width='2'/>",
        "rgb":"<circle cx='24' cy='16' r='8' fill='#ff6060'/><circle cx='17' cy='27' r='8' fill='#4fe29a'/><circle cx='31' cy='27' r='8' fill='#55a8ff'/>",
        "servo":"<rect x='9' y='12' width='30' height='22' rx='3' fill='#3273bc'/><circle cx='19' cy='23' r='6' fill='#ddd'/><path d='M19 23L34 12' stroke='white' stroke-width='4'/>",
        "digit":"<rect x='12' y='9' width='24' height='31' rx='2' fill='#15191d'/><path d='M18 13H30V36H18Z M18 24H30' stroke='#ff492e' stroke-width='3' fill='none'/>",
        "dip":"<rect x='7' y='12' width='34' height='25' fill='#1b2026'/><path d='M16 14v11m16 0v10' stroke='#dee7ef' stroke-width='10'/>",
        "level":"<path d='M8 33h14V15h18' stroke='#ffca64' stroke-width='4' fill='none'/>",
        "button":"<rect x='13' y='14' width='22' height='21' rx='3' fill='#ddd'/><circle cx='24' cy='24' r='8' fill='#243041'/>",
        "switch":"<rect x='7' y='17' width='34' height='15' fill='#151f2d'/><rect x='10' y='19' width='13' height='11' fill='#dee7ef'/>",
        "probe":"<path d='M7 27h11V16h12v11h11' stroke='#59f2ff' stroke-width='3' fill='none'/>"
    }.get(kind,"<circle cx='24' cy='24' r='10' fill='#"+color.to_html(false)+"'/><circle cx='21' cy='21' r='3' fill='white'/>")
    var img := Image.new()
    img.load_svg_from_string("<svg xmlns='http://www.w3.org/2000/svg' width='48' height='44'><rect x='1.5' y='1.5' width='45' height='41' rx='5' fill='#14161a' stroke='#2a2f37' stroke-width='1'/>"+shape+"</svg>")
    return ImageTexture.create_from_image(img)

func _toggle() -> void:
    column.visible = not column.visible
    collapse.text = "元器件库" if column.visible else ""

func _filter() -> void:
    var group := category.get_item_text(category.selected)
    for kind in cards:
        cards[kind].visible = (category.selected==0 or parts.catalog[kind].category==group) and (filter.text.strip_edges().is_empty() or (cards[kind].text+kind).containsn(filter.text.strip_edges()))

func _add(kind: String) -> void:
    view.cancel()
    cards[kind].release_focus()
    if repeat.button_pressed:
        view.placing = kind
        view.message = "单击空位连续添加 · Esc 结束"
        view.expires = 0
        view._redraw()
    else:
        view.insert(kind,view.world(ui.lab.size/2).snapped(Vector2(5,5)),true)

func update_selection() -> void:
    ui.pin_trace.refresh()
    var ids: Array = view.selected
    controls.hide()
    details.visible = not ids.is_empty()
    title.visible = ids.size()==1
    tint.get_parent().visible = false
    info.text = "共 %d 件   ·   已选 %d 件" % [parts.items.size(),ids.size()]
    if ids.size()==1:
        var p: Dictionary = parts.items[ids[0]]
        info.text = "%s #%d    %d°\nX %d mm     Z %d mm" % [parts.catalog[p.kind].title,p.id,p.turns*90,p.pos.x,p.pos.y]
        if p.mounted:
            var labels := PackedStringArray()
            for hole in p.mounted:
                labels.append(parts.sockets[hole].label)
            info.text += "\n插孔  "+"  ".join(labels)
            info.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
        controls.visible = (desk.input_part(p) and p.kind!="keypad") or p.kind in ["dmm","sht"]
        temperature.visible = p.kind=="sht"
        humidity.visible = p.kind=="sht"
        if p.kind=="sht":
            temperature.set_value_no_signal(p.bits/101-40)
            humidity.set_value_no_signal(p.bits%101)
        adjustment.visible = p.kind=="pot"
        range_picker.visible = p.kind=="dmm"
        pull.visible = p.kind not in ["pot","dmm","sht"]
        if p.kind=="pot":
            adjustment.set_value_no_signal(p.bits)
        if p.kind=="dmm":
            range_picker.select(p.bits)
        pull.select(p.pull)
        binding.visible = p.kind=="button"
        binding.select(p.key-64 if p.key else 0)
        bounce.visible = p.kind=="button"
        bounce.set_value_no_signal(p.bounce)
        title.text = p.title
        tint.get_parent().visible = p.kind=="led"
        tint.color = p.tint

func _climate(_value) -> void:
    if view.selected.size()==1:
        desk.climate(view.selected[0],int(temperature.value),int(humidity.value))

func _adjust(value) -> void:
    if view.selected.size()==1:
        desk.adjust(view.selected[0],int(value))

func _configure(_value) -> void:
    if desk.host.active or view.selected.size()!=1:
        return
    var p: Dictionary = parts.items[view.selected[0]]
    var key := binding.selected+64 if binding.selected>0 else 0
    for other in parts.items.values():
        if key and other.id!=p.id and other.key==key:
            binding.select(p.key-64 if p.key else 0)
            view._result("快捷键已绑定其他按键")
            return
    p.merge({"pull":pull.selected,"key":key,"bounce":int(bounce.value)},true)
    parts.changed.emit()

func _file_action(action: String) -> void:
    match action:
        "保存": desk.choose_file(true)
        "打开": desk.choose_file(false)
        "撤销": desk.travel(-1)
        "重做": desk.travel(1)

func mode_changed() -> void:
    show_network(false)
    mode.text = "返回编辑" if desk.interactive else "进入交互"
    editor.visible = not desk.interactive
    live.visible = desk.interactive
    var keys := PackedStringArray()
    for p in parts.items.values():
        if p.kind=="button" and p.key:
            keys.append(String.chr(p.key))
    instructions.text = desk.GUIDE[desk.lesson] if desk.lesson>=0 else "操作元件后，固件通过 IDR 读取引脚。"
    if ui.host.fw_path.get_file().get_basename()=="adc_dimmer":
        instructions.text = "左右拖动电位器改变输入。单击万用表切换直流电压、频率和占空比。"
    elif ui.host.fw_path.get_file().get_basename()=="weather":
        instructions.text = "点传感器上半部调温、下半部调湿，左减右加。串口发 r 更新显示。"
    elif ui.host.fw_path.get_file().get_basename()=="key_matrix":
        instructions.text = "单击键帽输入，# 退格，* 清空。数字键可操作第一个矩阵键盘。"
    if ui.experiments.experiment=="MultiExti":
        instructions.text = "按下触发下降沿中断，松开后可再次触发。"
    if not keys.is_empty():
        instructions.text += "\n按键快捷键   "+" / ".join(keys)
    readout.text = desk.status
    guide.refresh()
    if desk.lesson>=0:
        lesson_picker.select(desk.lesson)
    ui.wire_actions.visible = not desk.interactive
    ui.view_hint.text = "交互模式   ·   单击开关   ·   按住按键   ·   空白处旋转视角" if desk.interactive else ui.WIRE_HINT

func _process(_dt: float) -> void:
    if visible and desk:
        load_lesson.disabled = ui.host.active
        layout_button.visible = desk.lesson==4 and not parts.board_mount
        layout_button.disabled = ui.host.active
        controls.mouse_filter = MOUSE_FILTER_STOP
        pull.disabled = ui.host.active
        bounce.editable = not ui.host.active
        binding.disabled = ui.host.active
        if not ui.host.active:
            readout.text = "等待启动"

func _rename() -> void:
    if view.selected.size()==1:
        var id: int = view.selected[0]
        parts.properties(id,title.text,parts.items[id].tint)

func _color(value: Color) -> void:
    if view.selected.size()==1:
        var id: int = view.selected[0]
        parts.properties(id,parts.items[id].title,value)

func _command(action: String) -> void:
    if desk.host.active:
        view._result(view.ERRORS.locked)
        return
    if action=="reset":
        for id in view.selected:
            parts.reset(id)
    else:
        view.command(action)

func shortcut(event: InputEventKey) -> bool:
    var focus := get_viewport().gui_get_focus_owner()
    if focus is LineEdit:
        if event.keycode==KEY_ESCAPE:
            focus.release_focus()
        else:
            return event.keycode in [KEY_Q,KEY_R,KEY_D,KEY_DELETE]
    if desk.interactive and not network.visible:
        return false
    match event.keycode:
        KEY_ESCAPE: view.command("escape")
        KEY_DELETE: view.command("delete")
        KEY_Q: view.command("rotate")
        KEY_D:
            if event.ctrl_pressed:
                view.command("copy")
        _: return false
    return true

func add_card(kind: String, spec: Dictionary) -> void:
    var card := Card.new()
    cards[kind] = card
    card.kind = kind
    var pins: String = "A–E  /  F–J    %d 列    +  −"%spec.columns if parts.is_board(kind) else {"quad":"a–g   K1–K4","keypad":"R1–R4   C1–C4"}.get(kind,"    ".join(spec.pins))
    card.text = spec.title+("  ·  开发中" if not spec.behavior else "")+"\n"+spec.summary+"\n"+pins
    card.tooltip_text = "点击添加或拖至工作台" if spec.behavior else "仅支持布局，仿真与接线开发中"
    if kind in parts.EXTERNAL:
        card.tooltip_text = "外接模块，放在面包板外并用跳线连接"
    elif not parts.is_board(kind):
        card.tooltip_text = "拖到面包板信号孔附近，绿色表示可以插入"
    card.icon = _thumbnail("breadboard" if parts.is_board(kind) else spec.get("base",kind),spec.tint)
    card.alignment = HORIZONTAL_ALIGNMENT_LEFT
    card.add_theme_constant_override("h_separation",10)
    card.add_theme_font_size_override("font_size",13)
    for style in ["normal","hover","pressed"]:
        var fill := Color("1a1d22") if style=="normal" else (Color("24282e") if style=="hover" else Color("2c3138"))
        var edge := Color("252930") if style=="normal" else Color("323740")
        card.add_theme_stylebox_override(style,ui._style(fill,5,10,7,edge))
    entries.add_child(card)
    card.pressed.connect(_add.bind(kind))

func import_template(path: String) -> bool:
    if not path.ends_with(".simpart"):
        return false
    var doc: Dictionary = ui.host.projects.store.read_json(path,4096)
    if doc.size()!=6 or doc.get("apiVersion")!="1" or doc.get("behavior") not in ["led","button","switch","probe"]:
        return false
    for field in ["id","name","tint"]:
        if not doc.get(field) is String:
            return false
    var pattern := RegEx.create_from_string("^[a-z][a-z0-9]{0,15}[.]component[.][a-z][a-z0-9-]{0,31}\\z")
    if not pattern.search(doc.id) or parts.catalog.has(doc.id):
        return false
    if doc.name.strip_edges()!=doc.name or doc.name.length() not in range(1,17) or doc.name!=doc.name.strip_escapes():
        return false
    var spec: Dictionary = parts.catalog[doc.behavior].duplicate(true)
    if doc.get("pins")!=spec.pins or doc.tint.length()!=6 or not doc.tint.is_valid_html_color():
        return false
    spec.base = doc.behavior
    spec.title = doc.name
    spec.tint = Color(doc.tint)
    spec.summary = "模板  ·  "+parts.catalog[doc.behavior].title
    parts.catalog[doc.id] = spec
    add_card(doc.id,spec)
    entries.move_child(cards[doc.id],0)
    category.select(0)
    filter.clear()
    _filter()
    list.scroll_vertical = 0
    return true
