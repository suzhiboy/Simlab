extends PanelContainer

var ui
var desk
var caption: Label
var result: Label
var route: Label
var state: Label
var measure: Button
var terminal := -1
var gpio := -1
var elapsed := 0.0
var rows := []
var table: VBoxContainer
var channel := OptionButton.new()
var selected_first := -1
var selected_index := 0
const Design := preload("res://UiTheme.gd")

func setup(workbench) -> void:
    ui = workbench

    add_theme_stylebox_override("panel",ui._style(ui.BASE,5,9,7,ui.BORDER))
    var column = ui._col(self,4)
    caption = ui._label(column,"信号检查",12,ui.DIM)
    table = ui._col(column,1)
    var row = ui._row(column,3)
    result = ui._label(row,"",13,ui.MINT,ui.strong)
    result.size_flags_horizontal = SIZE_EXPAND_FILL
    for i in 4:
        channel.add_item("CH%d"%(i+1))
    channel.tooltip_text = "选择逻辑分析仪通道"
    row.add_child(channel)
    measure = ui._button(row,"","wave","查看实际引脚波形   F12",_measure,"flat")
    route = ui._label(column,"",12,ui.INK,ui.mono)
    state = ui._label(column,"",12,ui.DIM)
    for item in [result,route,state]:
        item.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
        item.mouse_filter = MOUSE_FILTER_STOP
    hide()

func _process(delta: float) -> void:
    elapsed += delta
    if elapsed>=0.2 and get_parent().is_visible_in_tree():
        elapsed = 0
        refresh()

func _measure() -> void:
    refresh()
    if visible and not measure.disabled:
        ui.analyzer.bind_endpoint(channel.selected,terminal,gpio,table.visible)

func mode_for(pin: int, registers: Dictionary) -> String:
    var key := "GPIO%s_CR%s"%["ABC"[pin/16],"L" if pin%16<8 else "H"]
    if not registers.has(key):
        return "未知"
    var config: int = (int(registers[key])>>(4*(pin%8)))&15
    if (config&3)==0:
        return ["模拟输入","浮空输入","上下拉输入","未知"][config>>2]
    return ["推挽输出","开漏输出","复用推挽输出","复用开漏输出"][config>>2]

func flipped(pin: int) -> bool:
    var data = ui.analyzer.traces[pin]
    if data.count<3:
        return false
    for i in [1,2]:
        var pos: int = data.count-i
        var a: int = data.levels[pos%data.levels.size()]
        if a not in [0,1] or data.levels[(pos-1)%data.levels.size()]!=1-a:
            return false
    return true

func refresh() -> void:
    desk = ui.host.desk
    if not desk or not desk.view or not ui.lab.editing or ui.code_editor.visible:
        hide()
        return
    var ids: Array = desk.view.selected
    var p: Dictionary = desk.parts.items.get(ids[0],{}) if ids.size()==1 else {}
    visible = p.get("kind") in ["led","button","pot","digit","rgb"]
    table.visible = p.get("kind") in ["digit","rgb"]
    if not table.visible:
        channel.disabled = false
        selected_first = -1
    if not visible:
        return
    caption.text = "信号检查   /   #%d"%p.id
    caption.tooltip_text = caption.text
    var pads: Array = ui.auto_wire.pins_for(p)
    if table.visible:
        _multi(p,pads)
        return
    if not pads:
        result.text = "请确认信号脚"
        result.tooltip_text = result.text
        result.add_theme_color_override("font_color",ui.WARN)
        route.text = "旧实验 · 请在自动布线中指定"
        route.tooltip_text = route.text
        state.text = ""
        state.tooltip_text = ""
        measure.disabled = true
        gpio = -1
        terminal = -1
        return
    var i := 0 if pads[1]==38 else 1
    terminal = p.first+i
    var expected: int = desk.pads[pads[i]]
    var actual: PackedInt32Array = ui.analyzer.endpoint_pins(terminal)
    gpio = actual[0] if actual.size()==1 else -1
    measure.disabled = gpio<0
    var holes := PackedStringArray()
    for t in desk.circuit.members(terminal):
        if t>=40:
            var socket = desk.parts.sockets[t]
            if desk.parts.is_board(desk.parts.items[socket.owner].kind):
                holes.append(socket.label)
    var names := PackedStringArray()
    for pin in actual:
        names.append(ui.analyzer.pin_name(pin))
    var path := " / ".join(names) if names else "—"
    route.text = "预期 %s   实际 %s"%[desk.endpoint_name(pads[i]),path]
    route.tooltip_text = route.text+"\n同网络孔位  "+", ".join(holes)
    if p.mounted:
        route.text += " · "+desk.parts.sockets[p.mounted[i]].label
    var mode := "未知"
    state.text = "未运行 · F5 启动"
    if ui.host.active:
        if gpio>=0 and desk.logic.size()>gpio:
            mode = mode_for(gpio,ui.registers)
            state.text = mode+"   ·   "+desk.signal_name(terminal)
        else:
            state.text = "引脚状态未知"
    var note := "接线符合预期"
    if actual.is_empty():
        note = "信号断开" if desk.circuit.net_id(terminal) not in [desk.circuit.net_id(37),desk.circuit.net_id(38)] else "信号接到电源轨"
    elif actual.size()>1:
        note = "多个 GPIO"
    elif gpio!=expected:
        note = "信号错接"
    elif not desk.connected(p,pads):
        note = "检查供电"
    elif ui.host.active:
        if mode=="未知":
            note = "模式未知"
        elif desk.circuit.level(terminal)==-2:
            note = "电平冲突"
        elif p.kind=="led" and not "输出" in mode:
            note = "未配置输出"
        elif p.kind=="pot" and mode!="模拟输入":
            note = "检查模拟输入"
        elif p.kind=="button" and (not "输入" in mode or mode=="模拟输入"):
            note = "检查输入模式"
        elif flipped(gpio):
            note = "已记录翻转"
    result.text = note
    result.add_theme_color_override("font_color",ui.MINT if note in ["接线符合预期","已记录翻转"] else ui.WARN)
    result.tooltip_text = note
    state.tooltip_text = state.text

func _focus(index: int) -> void:
    var view = ui.host.desk.view
    if not view or view.selected.size()!=1:
        return
    var part: Dictionary = desk.parts.items.get(view.selected[0],{})
    if part.get("first")!=selected_first or index>=part.pins.size():
        return
    selected_index = index
    view.selected_wire = -1
    view.focused = part.first+index
    view.refresh()
    refresh()

func _multi(p: Dictionary, pads: Array) -> void:
    if selected_first!=p.first or rows.size()!=pads.size():
        for button in rows:
            table.remove_child(button)
            button.queue_free()
        rows.clear()
        selected_first = p.first
        selected_index = 0
        for i in pads.size():
            var button := Button.new()
            button.alignment = HORIZONTAL_ALIGNMENT_LEFT
            button.clip_text = true
            button.custom_minimum_size.y = 24
            button.add_theme_stylebox_override("hover",Design.box(Design.HOVER,3,6,2))
            button.mouse_default_cursor_shape = CURSOR_POINTING_HAND
            button.add_theme_font_size_override("font_size",12)
            button.pressed.connect(_focus.bind(i))
            table.add_child(button)
            rows.append(button)
    var common: int = p.pins.back()
    var ground: bool = desk.circuit.net_id(common)==desk.circuit.net_id(38)
    var shorted: bool = desk.circuit.net_id(common)==desk.circuit.net_id(37) or not ui.analyzer.endpoint_pins(common).is_empty()
    var supplied := ground and not shorted
    caption.text = "%s #%d   ·   %s"%[p.title,p.id,"共阴极接地" if supplied else "检查供电"]
    caption.tooltip_text = caption.text
    caption.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
    for i in pads.size():
        var t: int = p.first+i
        var pad: int = pads[i]
        var pins: PackedInt32Array = ui.analyzer.endpoint_pins(t)
        var net: int = desk.circuit.net_id(t)
        var low: bool = net==desk.circuit.net_id(38)
        var high: bool = net==desk.circuit.net_id(37)
        var names := PackedStringArray()
        for pin in pins:
            names.append(ui.analyzer.pin_name(pin))
        if low:
            names.append("GND")
        if high:
            names.append("3V3")
        var actual := "/".join(names) if names else "—"
        var expected: String = desk.endpoint_name(pad)
        var single := pins.size()==1 and not low and not high
        var pin_id := pins[0] if single else -1
        var mode := mode_for(pin_id,ui.registers) if single and ui.host.active and ui.host.booted and desk.logic.size()>pin_id else "未知"
        var level: int = desk.circuit.level(t) if ui.host.active else -1
        var note := "接线正确"
        if pins.size()>1:
            note = "多个 GPIO · 不确定"
        elif level==-2 or (low and high) or ((low or high) and pins):
            note = "电平冲突"
        elif not names:
            note = "断开"
        elif t==common:
            note = "接地" if supplied else "供电错接"
        elif not single or pin_id!=desk.pads[pad]:
            note = "信号错接"
        elif not supplied:
            note = "检查供电"
        elif ui.host.active:
            if mode=="未知":
                note = "不确定"
            elif "输出" not in mode:
                note = "未配置输出"
            elif level not in [0,1]:
                note = "不确定"
            else:
                note = "输出高" if level==1 else "输出低"
        var button: Button = rows[i]
        var name: String = desk.parts.sockets[t].label
        button.text = "%s    %s → %s    %s"%[name,expected,actual,note]
        button.tooltip_text = "%s   预期 %s   实际 %s   ·   %s"%[name,expected,actual,note]
        var ok := note in ["接线正确","接地","输出高","输出低"]
        var tint: Color = ui.INK if ok else (ui.ERROR if "冲突" in note else ui.WARN)
        button.add_theme_color_override("font_color",tint)
        if not button.has_meta("chosen") or button.get_meta("chosen")!=(i==selected_index):
            button.set_meta("chosen",i==selected_index)
            var style := Design.box(Design.ACTIVE if i==selected_index else Color.TRANSPARENT,3,6,2)
            style.border_color = Design.ACCENT
            style.border_width_left = 2 if i==selected_index else 0
            button.add_theme_stylebox_override("normal",style)
        if i!=selected_index:
            continue
        terminal = t
        gpio = pin_id
        measure.disabled = not single or t==common or level==-2
        channel.disabled = measure.disabled
        result.text = note
        result.add_theme_color_override("font_color",ui.MINT if ok else tint)
        result.tooltip_text = note
        route.text = "%s   预期 %s   实际 %s"%[name,expected,actual]
        var holes := PackedStringArray()
        for member in desk.circuit.members(t):
            if member>=40:
                var socket = desk.parts.sockets[member]
                if desk.parts.is_board(desk.parts.items[socket.owner].kind):
                    holes.append("#%d.%s"%[socket.owner,socket.label])
        route.tooltip_text = route.text+"\n同网络孔位  "+(", ".join(holes) if holes else "无")
        state.text = "未运行 · F5 启动" if not ui.host.active else (mode+" · "+desk.signal_name(t) if single else note)
        state.tooltip_text = state.text
