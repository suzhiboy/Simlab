extends ConfirmationDialog

# Board pad indices shared with the built-in experiments. Never infer firmware intent.
const PADS := {
    "led":[37,21], "probe":[21], "button":[38,24], "switch":[38,24],
    "dip":[38,24,25], "level":[24], "digit":[24,25,26,27,28,29,30,38],
    "rgb":[24,25,26,38], "servo":[30,37,38], "pot":[38,27,37],
    "dmm":[27,38], "sht":[37,38,13,14], "oled":[27,28,29,31,37,38],
    "keypad":[24,25,26,27,28,29,30,31], "quad":[10,11,12,13,14,15,16,0,1,2,3]
}
var ui
var desk
var mode_picker := OptionButton.new()
var preview := TextEdit.new()
var links := []
var fingerprint := ""
var ids := []
var choices := {}
var component := OptionButton.new()
var signal_pin := OptionButton.new()
var mapping: HBoxContainer

func pins_for(part: Dictionary, custom := -1) -> Array:
    var pins: Array = PADS.get(part.kind,[]).duplicate()
    var pad: int = part.get("signal_pad",-1) if custom==-1 else custom
    if pad>=0 and desk.supports_pad(part.kind,pad):
        pins[1] = pad
    elif part.kind=="button" and part.has("lesson_pad"):
        if part.lesson_pad<0:
            return []
        pins[1] = part.lesson_pad
    elif part.kind=="led" and ui.host.fw_path.get_file().get_basename()=="adc_dimmer":
        pins = [24,38]
    return pins

func _select_component(index: int) -> void:
    var id := component.get_item_id(index)
    var p: Dictionary = desk.parts.items[id]
    signal_pin.clear()
    var fallback := pins_for(p,-2)
    var label := "跟随示例"
    if p.has("lesson_pad"):
        label = "跟随示例 · "+desk.endpoint_name(fallback[1]) if fallback else "请选择信号脚"
    signal_pin.add_item(label,0)
    for pad in desk.pads.size():
        if desk.supports_pad(p.kind,pad):
            var pin: int = desk.pads[pad]
            var role: String = {"led":"低电平点亮","button":"数字输入","pot":"ADC1 IN%d"%(pin if pin<8 else pin-8)}[p.kind]
            signal_pin.add_item(desk.endpoint_name(pad)+"   ·   "+role,pad+1)
    if choices[id]>=0:
        signal_pin.select(signal_pin.get_item_index(choices[id]+1))

func choose_pad(id: int, pad: int) -> void:
    if not choices.has(id) or (pad>=0 and not desk.supports_pad(desk.parts.items[id].kind,pad)):
        return
    choices[id] = pad
    component.select(component.get_item_index(id))
    _select_component(component.selected)
    _plan(0)


func setup(workbench) -> void:
    ui = workbench
    desk = ui.host.desk
    title = "自动布线"
    theme = ui.root.theme
    ok_button_text = "应用方案"
    var design = preload("res://UiTheme.gd")
    var action: Button = get_ok_button()
    for state in ["normal","hover","pressed"]:
        action.add_theme_stylebox_override(state,design.cta_style(state,16,6))
    for state in ["","_hover","_pressed","_focus"]:
        action.add_theme_color_override("font"+state+"_color",design.CTA_TEXT)
    cancel_button_text = "取消"
    var col = ui._col(self,10)
    for label in ["按引脚分配补接空闲端子","仅整理已有导线 · 保持连接不变"]:
        mode_picker.add_item(label)
    col.add_child(mode_picker)
    mode_picker.item_selected.connect(_plan)
    mapping = ui._row(col)
    ui._label(mapping,"元件")
    component.size_flags_horizontal = Control.SIZE_EXPAND_FILL
    component.fit_to_longest_item = false
    component.clip_text = true
    mapping.add_child(component)
    component.item_selected.connect(_select_component)
    ui._label(mapping,"信号脚",13,ui.MINT)
    signal_pin.custom_minimum_size.x = 216
    mapping.add_child(signal_pin)
    signal_pin.item_selected.connect(func(i): choose_pad(component.get_selected_id(),signal_pin.get_item_id(i)-1))
    preview.add_theme_font_override("font",ui.mono)
    preview.editable = false
    preview.custom_minimum_size = Vector2(560,270)
    col.add_child(preview)
    ui._label(col,"保留已有接线和 C 代码。改接前请先拔掉旧线，应用后可按 Ctrl+Z 撤销。",13,ui.DIM)
    confirmed.connect(_apply)

func open() -> void:
    if not desk.view:
        return
    if ui.host.active or desk.interactive:
        desk.view._result("请先停止仿真并切回编辑模式")
        return
    desk.view.cancel()
    desk.record()
    ids = desk.view.selected.duplicate()
    fingerprint = ui.host.projects.fingerprint()
    choices.clear()
    component.clear()
    for p in desk.parts.items.values():
        if p.kind in ["led","button","pot"] and (not ids or p.id in ids):
            component.add_item("%s  #%d"%[p.title,p.id],p.id)
            choices[p.id] = p.get("signal_pad",-1)
    if choices:
        _select_component(0)
    mode_picker.select(0)
    _plan(0)
    popup_centered()

# Choose accessible, unused holes, preferring short links on one carrier.
func _options(pin: int, used: Dictionary) -> Array:
    var result := []
    var parts = desk.parts
    for t in desk.circuit.members(pin):
        if t<40 or used.has(t):
            continue
        var socket = parts.sockets[t]
        var board = parts.items[socket.owner]
        if not parts.is_board(board.kind):
            continue
        var point: Vector2 = board.pos+socket.offset.rotated(-board.turns*PI/2)
        if parts.board_mount and parts.board_mount[0]==board.id and parts.board_rect().grow(-0.7).has_point(point):
            continue
        if parts.items.values().any(func(p): return p.mounted and parts.bounds(p.kind,p.pos,p.turns).has_point(point)):
            continue
        result.append(t)
    if pin<40 or not parts.is_board(parts.items[parts.sockets[pin].owner].kind):
        result.append(pin)
    return result

func available_pair(pad: int, target: int, used: Dictionary) -> Array:
    var destinations := _options(target,used)
    var best := INF
    var pair := []
    for a in _options(pad,used):
        for b in destinations:
            var distance: float = desk.view.endpoint(a).distance_to(desk.view.endpoint(b))
            if not desk.parts.same_board(a,b):
                distance += 1000
            if a<40:
                distance += 400
            if b==target and not desk.parts.is_board(desk.parts.items[desk.parts.sockets[b].owner].kind):
                distance += 400
            if distance<best:
                best = distance
                pair = [a,b]
    return pair

func occupied_holes() -> Dictionary:
    var used := {}
    for wire in desk.leads.values():
        used[wire.a] = true
        used[wire.b] = true
    for p in desk.parts.items.values():
        for h in p.mounted:
            used[h] = true
    if desk.parts.board_mount:
        var mount = desk.parts.board_mount
        for h in desk.parts.seat_on(desk.parts.items[mount[0]],mount[1]).holes:
            used[h] = true
    return used

func _plan(mode: int) -> void:
    links.clear()
    mapping.visible = mode==0 and not choices.is_empty()
    if mode==1:
        preview.text = "整理 %d 根导线，同板使用贴板跳线，其余使用分层折线。\n端点、名称、颜色和线径保持不变。"%desk.leads.size()
        get_ok_button().disabled = desk.leads.is_empty()
        return
    var lines := PackedStringArray(["范围 · 全部元件" if not ids else "范围 · 已选 %d 个元件"%ids.size()])
    var changed := false
    var targets := {}
    for id in choices:
        var part: Dictionary = desk.parts.items[id]
        changed = changed or choices[id]!=part.get("signal_pad",-1)
        var pins := pins_for(part,choices[id] if choices[id]>=0 else -2)
        if not pins:
            continue
        var pad: int = pins[0] if pins[1]==38 else pins[1]
        if targets.has(pad) and (choices[id]>=0 or choices[targets[pad]]>=0):
            preview.text = "%s 引脚冲突 · #%d 与 #%d 请分配不同信号脚"%[desk.endpoint_name(pad),targets[pad],id]
            get_ok_button().disabled = true
            return
        targets[pad] = id
    var reserved := {}
    var used := occupied_holes()
    for issue in desk.issues():
        if issue[0]=="错误" and issue[2].begins_with("电源短接"):
            preview.text = issue[2]+"\n请先在网络面板定位并断开短接"
            get_ok_button().disabled = true
            return
    for part in desk.parts.items.values():
        if ids and not ids.has(part.id):
            continue
        var pins := pins_for(part,choices[part.id] if choices.get(part.id,-1)>=0 else -2)
        var columns: int = desk.parts.catalog[part.kind].get("columns",0)
        var split: int = desk.parts.catalog[part.kind].get("split",0)
        if columns:
            pins = [37,38,37,38] if split else [37,38]
        if not pins:
            var reason_text := "请确认信号脚" if part.kind=="button" else "需手动指定网络"
            lines.append("跳过   %s · %s"%[part.title,reason_text])
            continue
        var batch := []
        var claimed := used.duplicate()
        var reason := ""
        for i in pins.size():
            var t: int = part.first+((10+i%2)*columns+split*(i/2) if columns else i)
            var pad: int = pins[i]
            var net: int = desk.circuit.net_id(pad)
            var existing: int = desk.circuit.net_id(t)
            if Array(desk.circuit.members(pad)).any(func(m): return m<40 and desk.pads[m]!=desk.pads[pad]):
                reason = desk.endpoint_name(pad)+" 所在网络连接了其他引脚"
                break
            if existing==net:
                continue
            if _connected(t,existing):
                reason = desk.endpoint_name(t)+" 已有其他接线"
                break
            if not _available(net,pad,part.kind,reserved):
                reason = desk.endpoint_name(pad)+" 存在驱动或引脚冲突"
                break
            var endpoints := available_pair(pad,t,claimed)
            if not endpoints:
                reason = desk.endpoint_name(t)+" 没有可用孔位"
                break
            for endpoint in endpoints:
                claimed[endpoint] = true
            batch.append([endpoints,pad])
        if reason:
            lines.append("跳过   %s · %s"%[part.title,reason])
            continue
        used = claimed
        for item in batch:
            var pair: Array = item[0]
            links.append(pair)
            if desk.pads[item[1]]>=0 and part.kind not in ["probe","dmm"]:
                reserved[desk.circuit.net_id(item[1])] = true
            var path: PackedVector3Array = desk.view.jumper_path({"a":pair[0],"b":pair[1],"route":3,"radius":0.32,"net":0})
            var style := "飞线" if path.is_empty() else "贴板"
            lines.append("%s  %s   →   %s  (%s)"%[style,desk.endpoint_name(pair[0]),desk.endpoint_name(pair[1]),desk.endpoint_name(item[1])])
    lines.insert(1,"新增 %d 根导线 · 已接好的端子保持原样"%links.size())
    preview.text = "\n".join(lines)
    get_ok_button().disabled = (links.is_empty() and not changed) or links.size()+desk.leads.size()>4096

func _connected(t: int, net: int) -> bool:
    if desk.groups.has(net):
        return true
    for other in desk.circuit.members(t):
        if other<40 or (other!=t and not desk.parts.is_board(desk.parts.items[desk.parts.sockets[other].owner].kind)):
            return true
    return false

func _available(net: int, pad: int, kind: String, reserved: Dictionary) -> bool:
    var measure := kind in ["probe","dmm"]
    if reserved.has(net) and not measure:
        return false
    for member in desk.circuit.members(pad):
        if member<40:
            if desk.pads[member]!=desk.pads[pad]:
                return false
        else:
            var owner = desk.parts.items[desk.parts.sockets[member].owner]
            if desk.parts.is_board(owner.kind) or owner.kind in ["junction","probe","dmm"]:
                continue
            if desk.pads[pad]>=0 and not measure:
                return false
            if desk.pads[pad]<0 and owner.kind=="level":
                return false
    return true

func _apply() -> void:
    if get_ok_button().disabled:
        return
    if ui.host.active or desk.interactive or fingerprint!=ui.host.projects.fingerprint():
        ui.show_notice("工作台已变化，请重新预览。")
        return
    var previous: Array = desk.leads.keys()
    for pair in links:
        if desk.circuit.connect_wire(pair[0],pair[1],0)!="ok":
            desk.rebuild()
            for id in desk.leads:
                if not previous.has(id):
                    desk.circuit.cut(id)
            desk.view._result("接线未通过校验，已保留原线路")
            return
    desk.rebuild()
    if mode_picker.selected==0:
        for id in choices:
            if choices[id]<0:
                desk.parts.items[id].erase("signal_pad")
            else:
                desk.parts.items[id].signal_pad = choices[id]
    var used := {0:{},1:{}}
    if mode_picker.selected==0:
        for id in previous:
            var old = desk.leads[id]
            if old.route==2:
                var point: Vector3 = desk.view.handle_point(old)
                used[0][roundi(point.x/2)] = true
                used[1][roundi(point.z/2)] = true
    for wire in desk.leads.values():
        if mode_picker.selected==0 and previous.has(wire.id):
            continue
        _route(wire,used)
    desk.view._result("已整理 %d 根导线"%desk.leads.size() if mode_picker.selected else "已补接 %d 根导线"%links.size())
    desk.record()

# Reserve parallel tracks above the modules, nearest to each wire's midpoint first.
func _route(wire: Dictionary, used: Dictionary) -> void:
    if desk.parts.same_board(wire.a,wire.b):
        wire.route = 3
        wire.bend = Vector2.ZERO
        return
    var a: Vector3 = desk.view.endpoint(wire.a)
    var b: Vector3 = desk.view.endpoint(wire.b)
    var mid := (a+b)/2
    var lane := Vector2i(roundi(mid.x/2),roundi(mid.z/2))
    for axis in 2:
        var start: int = lane[axis]
        var occupied: Dictionary = used[axis]
        for i in 321:
            var pos := start+((i+1)/2)*(1 if i%2 else -1)
            if abs(pos)<=80 and not occupied.has(pos):
                lane[axis] = pos
                occupied[pos] = true
                break
    wire.route = 2
    wire.bend = Vector2(lane)*2-Vector2(mid.x,mid.z)
