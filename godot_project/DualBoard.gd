extends ConfirmationDialog

const KIND := "breadboard63"
const START := 12
const CENTER := Vector2(0,-10)
var ui
var desk
var preview := TextEdit.new()
var plan := {}
var fingerprint := ""

func setup(workbench) -> void:
    ui = workbench
    desk = ui.host.desk
    theme = ui.root.theme
    var design = preload("res://UiTheme.gd")
    for state in ["normal","hover","pressed"]:
        get_ok_button().add_theme_stylebox_override(state,design.cta_style(state,16,6))
    for state in ["","_hover","_pressed","_focus"]:
        get_ok_button().add_theme_color_override("font"+state+"_color",design.CTA_TEXT)
    title = "双按键中断   /   全尺寸面包板"
    ok_button_text = "应用布局"
    cancel_button_text = "取消"
    preview.custom_minimum_size = Vector2(610,310)
    preview.editable = false
    preview.add_theme_font_override("font",ui.mono)
    add_child(preview)
    confirmed.connect(_apply)

func open() -> void:
    if ui.host.active or desk.lesson!=4 or desk.parts.board_mount or desk.view.moving or desk.view.bending:
        return
    desk.release_all()
    desk.view.cancel()
    desk.record()
    fingerprint = ui.host.projects.fingerprint()
    plan = desk.snapshot().duplicate(true)
    var error := _prepare()
    get_ok_button().disabled = not error.is_empty()
    if error:
        preview.text = error+"\n原布局和接线保持不变。"
    popup_centered()

func _prepare() -> String:
    var parts = desk.parts
    var spec: Dictionary = parts.catalog[KIND]
    var first: int = parts.next_pin
    var carrier: int = parts.next_id
    var roles := {}
    for p in parts.items.values():
        if p.kind=="led" or p.get("lesson_pad",-1) in [24,25]:
            var pad: int = p.get("lesson_pad",21)
            if roles.has(pad) or p.mounted or p.get("signal_pad",pad)!=pad:
                return "元件角色重复、已插接或引脚已更改，请先核对 #"+str(p.id)
            roles[pad] = p
    if roles.size()!=3:
        return "需要两只实验按键和一只 LED，请检查实验元件。"
    var seat: Dictionary = parts.board_seat(KIND,CENTER,0,first,START)
    plan.board_mount = [carrier,START]
    plan.board_offset = [seat.pos.x,seat.pos.y]
    plan.board_turns = 0
    var empty := []
    empty.resize(spec.pins.size())
    empty.fill(-1)
    plan.parts.append([carrier,KIND,spec.title,spec.tint.to_html(),CENTER.x,CENTER.y,0,first,0,0,0,0,empty])
    var lines := PackedStringArray([parts.boards.entries[parts.board_id].title+"    B13–B32  /  I13–I32    40 孔由排针占用",""])
    var converted := 0
    for i in 3:
        var pad: int = [24,25,21][i]
        var p: Dictionary = roles[pad]
        var offset := (40+i*8)*10+4
        var holes := [first+offset,first+offset+20]
        var pos: Vector2 = CENTER+parts.hole_offset(63,offset)-parts.header(p.kind,0)
        for row in plan.parts:
            if row[0]==p.id:
                row[4] = pos.x
                row[5] = pos.y
                row[6] = 0
        plan.mounts.append([p.id,holes])
        lines.append("%s #%d   ·   占用 %s / %s"%[p.title,p.id,spec.pins[offset],spec.pins[offset+20]])
        var pads := [17 if i==0 else (38 if i==1 else 37),pad]
        for j in 2:
            var t: int = p.first+j
            var pin: int = pads[j]
            var origin: int = seat.holes[pin]+(-1 if parts.slot(pin)<20 else 1)
            var dest: int = holes[j]-4
            var link := []
            for pair in plan.lesson_links:
                if t in pair.slice(1) and (38 if pin==17 else pin) in pair.slice(1):
                    link = pair
            var prefix := "保留原接线"
            if link:
                var original: Dictionary = desk.leads[link[0]]
                if original.title!="W%d"%original.id or original.route!=0 or original.hidden or not original.bend.is_zero_approx() or not is_equal_approx(original.radius,0.32):
                    link = []
            if link:
                for wire in plan.wires:
                    if wire[0]==link[0]:
                        wire[1] = origin
                        wire[2] = dest
                        wire[4] = 3
                        wire[7] = 0.0
                        wire[8] = 0.0
                        converted += 1
                plan.lesson_links.erase(link)
                prefix = spec.pins[origin-first]+" → "+spec.pins[dest-first]
            elif desk.circuit.net_id(t)!=desk.circuit.net_id(pin):
                return desk.endpoint_name(t)+" 未接到 "+desk.endpoint_name(pin)+"，请先检查接线。"
            lines.append("    %s   %s   ·   同组空孔 %s"%[desk.endpoint_name(pin),prefix,spec.pins[holes[j]-first-3]])
    for p in parts.items.values():
        if p in roles.values():
            continue
        if parts.bounds(KIND,CENTER,0).intersects(parts.bounds(p.kind,p.pos,p.turns)):
            return "预留区域被 %s #%d 占用，请先移开它。"%[p.title,p.id]
    if not desk.validate(plan):
        return "面包板区域被占用或布局不兼容，请移开中央区域的其他元件。"
    lines.append("\n转换 %d 根示例线为板上跳线，保留探针和手工线。Ctrl+Z 可撤销。"%converted)
    preview.text = "\n".join(lines)
    return ""

func _apply() -> void:
    if get_ok_button().disabled or ui.host.active or ui.host.projects.compiler.job.is_started() or fingerprint!=ui.host.projects.fingerprint():
        ui.show_notice("布局已变化，请重新预览。")
        return
    var before: Dictionary = desk.snapshot()
    desk.restore(plan,true)
    if desk.snapshot()!=plan:
        desk.restore(before,true)
        ui.show_notice("插接校验失败，已恢复原布局。")
        return
    desk.record()
    get_ok_button().disabled = true
    desk.lab.frame_board(plan.board_mount[0])
    ui.host.projects.check_changes()
