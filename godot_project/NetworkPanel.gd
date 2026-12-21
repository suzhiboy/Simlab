extends VBoxContainer

var probe := preload("res://ProbePanel.gd").new()
var ui
var view
var desk
var nets := OptionButton.new()
var wires := OptionButton.new()
var route := OptionButton.new()
var tint := ColorPickerButton.new()
var width := SpinBox.new()
var title := LineEdit.new()
var isolate := CheckBox.new()
var hide_box := CheckBox.new()
var findings := OptionButton.new()
var summary: Label
var detail: Label
var meta: VBoxContainer
var locate: Button
var problem_list := []
var last_tick := 0
var updating := false

func setup(workbench) -> void:
    ui = workbench
    view = ui.lab.wiring
    desk = ui.host.desk
    add_theme_constant_override("separation",6)
    for picker in [nets,wires,findings]:
        picker.fit_to_longest_item = false
        picker.clip_text = true
        picker.size_flags_horizontal = SIZE_EXPAND_FILL
    add_child(probe)
    probe.setup(ui)
    ui._line(self)
    add_child(nets)
    nets.item_selected.connect(_net)
    summary = ui._label(self,"",13,ui.MINT)
    summary.clip_text = true
    var filters = ui._row(self,3)
    isolate.text = "仅此网络"
    filters.add_child(isolate)
    isolate.toggled.connect(func(on):
        view.isolate = on
        view.refresh()
    )
    ui._button(filters,"全部显示","wave","取消隔离并显示隐藏导线",_show_all,"flat")
    add_child(wires)
    wires.item_selected.connect(_wire)
    meta = ui._col(self,5)
    title.max_length = 40
    title.placeholder_text = "导线名称"
    meta.add_child(title)
    title.text_submitted.connect(func(_s): title.release_focus())
    title.focus_exited.connect(_rename)
    var row = ui._row(meta,4)
    for kind in ["曲线","直线","折线","贴板"]:
        route.add_item(kind)
    row.add_child(route)
    route.item_selected.connect(_style_changed)
    tint.edit_alpha = false
    tint.custom_minimum_size.x = 36
    tint.tooltip_text = "绝缘外皮颜色"
    row.add_child(tint)
    tint.color_changed.connect(_style_changed)
    width.custom_minimum_size.x = 96
    width.min_value = 0.3
    width.max_value = 1.8
    width.step = 0.02
    width.suffix = "mm"
    width.tooltip_text = "导线直径"
    row.add_child(width)
    width.value_changed.connect(_style_changed)
    var actions = ui._row(meta,2)
    hide_box.text = "隐藏"
    actions.add_child(hide_box)
    hide_box.toggled.connect(_style_changed)
    for i in 2:
        var b := Button.new()
        b.text = "改接"+"AB"[i]
        b.pressed.connect(_reconnect.bind(i))
        actions.add_child(b)
    ui._button(actions,"","trash","删除导线",view.cut_selected,"flat")
    ui._line(self)
    var controls = ui._row(self,4)
    controls.add_child(findings)
    findings.item_selected.connect(_describe_issue)
    locate = ui._button(controls,"定位","tag","居中并高亮问题端子",_locate,"flat")
    detail = ui._label(self,"",13,ui.DIM)
    detail.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
    detail.max_lines_visible = 2
    detail.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
    ui._label(self,"Shift 拖线分支 · 拖白点调路径",12,ui.DIM)
    view.wire_changed.connect(refresh)

func _process(_delta: float) -> void:
    if is_visible_in_tree() and Time.get_ticks_msec()>=last_tick:
        last_tick = Time.get_ticks_msec()+300
        _diagnose()

func _net(index: int) -> void:
    var net := nets.get_item_id(index)-1
    view.focus_wire(-1,net)

func _wire(index: int) -> void:
    if index>0:
        view.focus_wire(wires.get_item_id(index))
    else:
        view.focus_wire(-1,view.focused)

func _rename() -> void:
    if desk.leads.has(view.selected_wire) and title.text.strip_edges():
        desk.leads[view.selected_wire].title = title.text.strip_edges()
        view.refresh()

func _style_changed(_value) -> void:
    if updating or not desk.leads.has(view.selected_wire):
        return
    var w: Dictionary = desk.leads[view.selected_wire]
    w.merge({"color":tint.color.to_html(false),"radius":width.value/2,"route":route.selected,"hidden":hide_box.button_pressed},true)
    view.refresh()

func _show_all() -> void:
    view.isolate = false
    for w in desk.leads.values():
        w.hidden = false
    view.focus_wire(-1)

func _reconnect(side: int) -> void:
    if desk.host.active:
        view._result(view.ERRORS.locked)
        return
    view.replacing = side
    view.message = "单击新端子替换 "+"AB"[side]+" 端  ·  Esc 取消"
    view.expires = 0
    view._redraw()

func _describe_issue(index: int) -> void:
    if index<0 or index>=problem_list.size():
        return
    var issue: Array = problem_list[index]
    detail.text = issue[2]
    detail.tooltip_text = issue[2]
    detail.add_theme_color_override("font_color",{"错误":ui.ERROR,"风险":ui.WARN,"提示":ui.DIM}[issue[0]])

func _locate() -> void:
    if findings.selected>=0 and findings.selected<problem_list.size():
        view.locate(problem_list[findings.selected][1])

func _diagnose() -> void:
    var t: int = view.focused
    summary.text = "%d 个网络   ·   %d 根线"%[desk.groups.size(),desk.leads.size()]
    if t>=0:
        summary.text += "   ·   "+desk.signal_name(t)
    var next: Array = desk.issues()
    var priority := {"错误":0,"风险":1,"提示":2}
    next.sort_custom(func(a,b): return priority[a[0]]<priority[b[0]])
    if next==problem_list and findings.item_count:
        return
    problem_list = next
    var index := findings.selected
    findings.clear()
    locate.disabled = next.is_empty()
    if next.is_empty():
        findings.add_item("检查通过")
        detail.text = "未发现数字接线问题"
        detail.tooltip_text = ""
        detail.add_theme_color_override("font_color",ui.MINT)
    else:
        for item in problem_list:
            findings.add_item(item[0]+" · "+item[2].get_slice("  ",0)+" #"+str(item[1]))
            findings.set_item_tooltip(findings.item_count-1,item[2])
        findings.select(clampi(index,0,next.size()-1))
        _describe_issue(findings.selected)

func refresh() -> void:
    if not visible or view.bending:
        return
    probe.refresh()
    updating = true
    var current: int = desk.circuit.net_id(view.focused) if view.focused>=0 else -1
    nets.clear()
    nets.add_item("全部网络",0)
    for net in desk.groups:
        var g: Dictionary = desk.groups[net]
        nets.add_item("%s   ·   %d 端   %d 线"%[desk.net_name(net),g.pins.size(),g.ids.size()],net+1)
        var labels := []
        for t in g.pins:
            labels.append(desk.endpoint_name(t))
        nets.set_item_tooltip(nets.item_count-1," / ".join(labels))
        if current==net:
            nets.select(nets.item_count-1)
    isolate.disabled = current<0
    isolate.set_pressed_no_signal(view.isolate)
    wires.clear()
    wires.add_item("选择导线",0)
    for w in desk.leads.values():
        if current>=0 and w.net!=current:
            continue
        wires.add_item(("%s  ·  %s ↔ %s"%[w.title,desk.endpoint_name(w.a),desk.endpoint_name(w.b)]),w.id)
        wires.set_item_tooltip(wires.item_count-1,view.describe(w.id))
        if w.id==view.selected_wire:
            wires.select(wires.item_count-1)
    meta.visible = desk.leads.has(view.selected_wire)
    if meta.visible:
        var w: Dictionary = desk.leads[view.selected_wire]
        title.text = w.title
        route.set_item_disabled(3,not desk.parts.same_board(w.a,w.b))
        route.select(w.route)
        tint.color = Color(w.color)
        width.set_value_no_signal(w.radius*2)
        hide_box.set_pressed_no_signal(w.hidden)
    _diagnose()
    updating = false
