extends Node

const Board := preload("res://Board.gd")
const Catalog := preload("res://ExperimentCatalog.gd")
const LESSONS := Catalog.LESSONS
const LESSON_NAMES := Catalog.LESSON_NAMES
const GUIDE := Catalog.GUIDE
var host
var parts
var lab
var view
var circuit
var pads := Board.pad_map()
var interactive := false
var held := {}
var closures := {}
var sent := {}
var analog_sent := {}
var logic := PackedInt64Array()
var history := preload("res://EditHistory.gd").new()
var restoring := false
var dirty := false
var leads := {}
var groups := {}
const PALETTE := ["56d5b4","e5b357","8eacff","ee8dd1","64d4ff","f78b58"]

func rebuild() -> void:
    var edges: PackedInt32Array = circuit.edges()
    var updated := {}
    groups.clear()
    for i in range(0,edges.size(),3):
        var id := edges[i]
        var a := edges[i+1]
        var b := edges[i+2]
        var net: int = circuit.net_id(a)
        if not groups.has(net):
            groups[net] = {"pins":circuit.members(a),"ids":[]}
        groups[net].ids.append(id)
        var pins: PackedInt32Array = groups[net].pins
        var color: String = "ff7264" if pins.has(37) else ("609cda" if pins.has(38) else PALETTE[net%PALETTE.size()])
        var lead: Dictionary = leads.get(id,{"id":id,"title":"W%d"%id,"route":3 if parts.same_board(a,b) else 0,"color":color,
            "radius":0.32,"bend":Vector2.ZERO,"hidden":false})
        if lead.route==3 and not parts.same_board(a,b):
            lead.route = 2
        lead.merge({"a":a,"b":b,"net":net},true)
        updated[id] = lead
    leads = updated

func net_ids() -> PackedInt64Array:
    var ids := PackedInt64Array()
    ids.resize(48)
    ids.fill(-1)
    for i in pads.size():
        if pads[i]>=0:
            ids[pads[i]] = circuit.net_id(i)
    return ids

func configure_nets() -> bool:
    rebuild()
    return host.mcu.set_gpio_nets(net_ids()) and configure_devices()

func connected(p: Dictionary, pads_required: Array) -> bool:
    var seen := {}
    for i in pads_required.size():
        var net: int = circuit.net_id(p.first+i)
        if seen.has(net) or net!=circuit.net_id(pads_required[i]):
            return false
        seen[net]=true
    return true

var displays := {}
func configure_devices() -> bool:
    var count := 0
    var climate := 6625
    displays.clear()
    for p in parts.items.values():
        if p.kind=="sht" and connected(p,[37,38,13,14]):
            count+=1
            climate = p.bits
        elif p.kind=="oled" and connected(p,[27,28,29,31,37,38]):
            displays[p.id] = true
    return host.mcu.configure_devices(count==1,not displays.is_empty(),climate/101-40,climate%101)

func climate(id: int, degrees: int, humidity: int) -> void:
    if host.debug_paused:
        return
    var p: Dictionary = parts.items[id]
    p.bits = (clampi(degrees,-40,125)+40)*101+clampi(humidity,0,100)
    if host.active:
        if not configure_devices():
            push_error("Sensor update rejected")
        for row in history.state.get("parts",[]):
            if row[0]==id:
                row[11] = p.bits
    else:
        edited()
    if view:
        view._redraw()

func _key_contacts() -> void:
    var ids := net_ids()
    var joins := {}
    for p in parts.items.values():
        if p.kind!="keypad":
            continue
        p.bits = 0
        for token in closures:
            if held.get(token)!=p.id:
                continue
            var key: int = closures[token]
            p.bits |= 1<<key
            var a: int = circuit.net_id(p.first+(key>>2))
            var b: int = circuit.net_id(p.first+4+key%4)
            a = joins.get(a,a)
            b = joins.get(b,b)
            if a==b:
                continue
            for old in joins:
                if joins[old]==b:
                    joins[old] = a
            joins[b] = a
    for pin in ids.size():
        ids[pin] = joins.get(ids[pin],ids[pin])
    if host.active and not host.mcu.set_switch_networks(ids):
        push_error("Matrix contact update rejected")

func net_name(net: int) -> String:
    if not groups.has(net):
        return "N%d"%net
    var pins: PackedInt32Array = groups[net].pins
    if pins.has(37) and pins.has(38):
        return "3V3 / GND"
    if pins.has(37):
        return "3V3"
    if pins.has(38):
        return "GND"
    return "N%d"%net

func endpoint_name(t: int) -> String:
    if t<pads.size():
        return Board.pin_description(t).get_slice("   ",0)
    var socket: Dictionary = parts.sockets[t]
    var p: Dictionary = parts.items[socket.owner]
    return "%s#%d.%s"%[p.title,p.id,socket.label]

func signal_name(t: int) -> String:
    return {-2:"冲突",-1:"Z",0:"低",1:"高"}[circuit.level(t)] if host.active else "未运行"

func issues() -> Array:
    var result := []
    for t in parts.sockets:
        if not parts.is_board(parts.items[parts.sockets[t].owner].kind) and not groups.has(circuit.net_id(t)):
            result.append(["提示",t,"悬空  "+endpoint_name(t)])
    for net in groups:
        var g: Dictionary = groups[net]
        var drivers := []
        var gpios := []
        var names := []
        var low := false
        var high := false
        var invalid := false
        var rail: bool = g.pins.has(37) or g.pins.has(38)
        for t in g.pins:
            names.append(endpoint_name(t))
            if t<pads.size():
                if pads[t]>=0:
                    gpios.append(t)
                continue
            var p: Dictionary = parts.items[parts.sockets[t].owner]
            if p.kind=="level":
                drivers.append(t)
                high = high or p.bits!=0
                low = low or p.bits==0
            if p.kind in ["dip","switch","button"] and ((p.first==t and not rail) or (p.first!=t and rail)):
                invalid = true
            if p.kind=="led" and g.pins.has(p.first) and g.pins.has(p.first+1):
                invalid = true
        var reason := ""
        var severity := "错误"
        if g.pins.has(37) and g.pins.has(38):
            reason = "电源短接"
        elif (low and high) or circuit.level(net)==-2:
            reason = "输出冲突"
        elif invalid or (rail and not drivers.is_empty()):
            reason = "端子类型不兼容"
        elif gpios.size()+drivers.size()>1 or (rail and gpios.size()>0):
            severity = "风险"
            reason = "多个潜在驱动源"
        elif not rail and drivers.is_empty() and gpios.is_empty() and circuit.level(net)==-1:
            severity = "提示"
            reason = "无有效驱动"
        if reason:
            var wires := []
            for id in g.ids:
                wires.append("W%d"%id)
            var anchor: int = leads[g.ids[0]].a
            if reason=="电源短接":
                var path: PackedInt32Array = circuit.short_path()
                for id in path:
                    var wire = leads[id]
                    reason += "  W%d "%id+endpoint_name(wire.a)+" ↔ "+endpoint_name(wire.b)
                if path.size():
                    var middle = leads[path[path.size()/2]]
                    anchor = middle.a if middle.a>=40 else middle.b
            result.append([severity,anchor,reason+"  "+" / ".join(names)+"  ·  "+", ".join(wires)])
    return result

var status := ""
var lesson := -1

func setup(main) -> void:
    host = main
    lab = main.ui.lab
    view = lab.wiring
    parts = lab.parts
    circuit = lab.circuit
    if view:
        view.desk = self
        get_window().focus_exited.connect(release_all)
    parts.changed.connect(edited)
    record()

func choose_file(save: bool) -> void:
    host.projects.request("save" if save else "open")

func input_part(p: Dictionary) -> bool:
    return parts.catalog[p.kind].category=="输入"

func edited() -> void:
    if restoring:
        return
    dirty = true
    rebuild()
    if not host.ui.analyzer.linked.is_empty():
        host.ui.analyzer.refresh_links()
    push_inputs()

func push_inputs(bouncing := -1, force := false) -> void:
    if restoring:
        return
    parts.update_volts()
    var analog := {}
    for i in pads.size():
        if pads[i]<0:
            continue
        var mv: int = parts.volts.get(circuit.net_id(i),-1)
        if mv>=0:
            analog[pads[i]] = mv
    for pin in analog_sent:
        if not analog.has(pin):
            analog[pin] = -1
    for pin in analog:
        if force or analog_sent.get(pin,-1)!=analog[pin]:
            if host.mcu.set_analog_input(pin,analog[pin]):
                analog_sent[pin] = analog[pin]
            else:
                push_error("ADC input queue full")
    var masks := {}
    var bounce := {}
    var drives := {}
    var timing := {}
    for p in parts.items.values():
        if not input_part(p) or p.kind in ["keypad","pot"]:
            continue
        var common: int = circuit.net_id(p.first)
        var rail := 0
        if groups.has(common):
            if groups[common].pins.has(37):
                rail |= 2
            if groups[common].pins.has(38):
                rail |= 1
        for index in range(0 if p.kind=="level" else 1,p.pins.size()):
            var t: int = p.pins[index]
            var net: int = circuit.net_id(t)
            var mask: int = [0,4,8][p.pull]
            if p.kind=="level":
                mask |= 2 if p.bits else 1
            elif p.bits & (1<<(index-1)):
                mask |= rail
            circuit.external(t,mask)
            drives[net] = drives.get(net,0) | mask
            if p.id==bouncing:
                timing[net] = p.bounce
    for net in groups:
        var members: PackedInt32Array = groups[net].pins
        var mask: int = drives.get(net,0)
        if members.has(37):
            mask |= 2
        if members.has(38):
            mask |= 1
        for t in members:
            if t<pads.size() and pads[t]>=0:
                masks[pads[t]] = mask
                bounce[pads[t]] = timing.get(net,0)
    for pin in sent:
        if not masks.has(pin):
            masks[pin] = 0
    for pin in masks:
        if force or masks[pin]!=sent.get(pin,-1):
            if not host.mcu.set_digital_input(pin,masks[pin],bounce.get(pin,0)):
                push_error("GPIO input queue full")
                continue
            sent[pin] = masks[pin]

    host.sample_at = 0

func sample(data: Dictionary) -> void:
    logic = data.get("gpio_logic",PackedInt64Array())
    var conflicts := []
    var inputs := []
    var observed := {}
    for i in pads.size():
        var pin := pads[i]
        if pin<0 or pin>=logic.size():
            continue
        var value := logic[pin]
        if value == -2:
            conflicts.append(Board.pin_description(i).get_slice("   ",0))
        lab.drive(pin,value)
        if pin in observed:
            continue
        observed[pin] = true
        var tracked := pin in [2,3,4] if host.ui.experiments.experiment=="MultiExti" else pin<2
        if tracked or (pin in sent and sent[pin]):
            inputs.append("%s  %s"%[Board.pin_description(i).get_slice("   ",0),{-1:"Z",-2:"冲突",0:"0",1:"1"}[value]])
    status = "冲突  " + "  ".join(conflicts) if conflicts else "     ".join(inputs)
    if lesson==3 and not conflicts:
        status += "\nEXTI0 中断  %d 次"%data.get("EXTI0_IRQ",0)
    if lesson==4 and not conflicts:
        status += "\nEXTI0  %d 次     EXTI1  %d 次"%[data.get("EXTI0_IRQ",0),data.get("EXTI1_IRQ",0)]
    if data.get("ADC1_COUNT",0)>0:
        status += "\nADC1  %d / 4095    %s"%[data.ADC1_DR,"%.3f V"%(data.ADC1_MV/1000.0) if data.ADC1_MV>=0 else "无有效输入"]
    if view and lab.editing:
        host.ui.library.readout.text = status
        host.ui.library.readout.modulate = Color.SALMON if conflicts else Color.WHITE

func set_mode(enabled: bool) -> void:
    release_all()
    interactive = enabled
    if enabled and dirty:
        record()
    if view and lab.editing:
        view.cancel()
        view.select([])
        host.ui.library.mode_changed()

func adjust(id: int, value: int) -> void:
    if host.debug_paused or not parts.items.has(id):
        return
    var p: Dictionary = parts.items[id]
    var setting := clampi(value,0,100 if p.kind=="pot" else 2)
    if p.kind not in ["pot","dmm"] or p.bits==setting:
        return
    p.bits = setting
    if host.active:
        for row in history.state.get("parts",[]):
            if row[0]==id:
                row[11] = setting
        push_inputs()
    else:
        edited()
    if view:
        view._redraw()

func actuate(id: int, channel: int, token: int) -> void:
    if not interactive or host.debug_paused or not host.active:
        return
    var p: Dictionary = parts.items[id]
    if p.kind=="keypad":
        if channel in range(16):
            held[token] = id
            closures[token] = channel
            _key_contacts()
        return
    if p.kind=="button":
        if view and lesson==4 and not p.bits:
            host.ui.library.guide.pressed(p)
        held[token] = id
        p.bits = 1
    else:
        p.bits ^= 1<<channel
        # A physical latch survives stop, but its operation is not an edit.
        for row in history.state.get("parts",[]):
            if row[0]==id:
                row[11]=p.bits
                break
    push_inputs(id)
    if view:
        view._redraw()

func release(token: int) -> void:
    if not held.has(token):
        return
    var id: int = held[token]
    held.erase(token)
    if closures.erase(token):
        if parts.items.has(id):
            _key_contacts()
        return
    if not held.values().has(id) and parts.items.has(id):
        parts.items[id].bits = 0
        push_inputs(id)

func release_all() -> void:
    for token in held.keys():
        release(token)

func _input(event: InputEvent) -> void:
    if event is InputEventKey and not event.pressed:
        release(event.keycode)
    if event is InputEventMouseButton and not event.pressed and event.button_index==1:
        release(-1)
    if not interactive or not lab.editing or (view and host.ui.library.dual_board.visible) or host.ui.code_editor.visible or host.projects.dialog.visible or host.ui.help.visible or host.ui.inspector.visible or host.ui.timing.visible or host.ui.uart_panel.visible or host.ui.terminal.visible:
        return
    if event is InputEventKey and event.keycode>=KEY_0 and event.keycode<=KEY_9 and event.pressed and not event.echo and not event.ctrl_pressed and not event.alt_pressed:
        if get_viewport().gui_get_focus_owner() is LineEdit or host.ui.analyzer.visible:
            return
        for p in parts.items.values():
            if p.kind=="keypad":
                actuate(p.id,parts.KEYS.find(String.chr(event.keycode)),event.keycode)
                get_viewport().set_input_as_handled()
                return
    if event is InputEventKey and event.keycode>=KEY_A and event.keycode<=KEY_Z:
        if event.echo or event.ctrl_pressed or event.alt_pressed or get_viewport().gui_get_focus_owner() is LineEdit:
            return
        for p in parts.items.values():
            if p.kind=="button" and p.key==event.keycode:
                if event.pressed:
                    actuate(p.id,0,event.keycode)
                get_viewport().set_input_as_handled()
                return

func lesson_setup(index: int) -> void:
    if host.active or index<0 or index>=LESSONS.size():
        return
    record()
    restoring = true
    release_all()
    circuit.clear_links()
    leads.clear()
    parts.remove(parts.items.keys())
    host._picked("res://firmware/"+LESSONS[index]+".elf")
    lesson = index
    for i in 2:
        var id: int = parts.add("button",Vector2(-30+i*20,25))
        var p: Dictionary = parts.items[id]
        p.lesson_pad = 24+i
        p.key = KEY_A+i
        p.title = "按键 "+String.chr(p.key)
        p.bounce = 10 if index==2 else 0
        connect_pads(p,[38,24+i])
    var led: int = parts.add("led",Vector2(10,25))
    connect_pads(parts.items[led],[37,21])
    var probe: int = parts.add("probe",Vector2(30,25))
    connect_pads(parts.items[probe],[24])
    if index==4:
        rebuild()
        for w in leads.values():
            w.lesson_pair = [w.a,w.b]
    restoring = false
    parts.changed.emit()
    record()
    if view:
        lab.reset()
    set_mode(true)

func connect_pads(p: Dictionary, links: Array) -> void:
    for i in links.size():
        if links[i]>=0:
            circuit.begin_drag(p.pins[i])
            circuit.drop_on(links[i])

func _process(_dt: float) -> void:
    if dirty and not restoring and not (view and (view.bending or view.moving)) and not Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT):
        record()

func supports_pad(kind: String, pad: int) -> bool:
    if pad<0 or pad>=pads.size() or pads[pad]<0:
        return false
    return kind in ["led","button"] or (kind=="pot" and (pads[pad]<8 or pads[pad] in [16,17]))

func snapshot() -> Dictionary:
    var rows := []
    var assignments := []
    var lesson_pads := []
    var mounts := []
    for p in parts.items.values():
        if p.has("lesson_pad"):
            lesson_pads.append([p.id,p.lesson_pad])
        if p.has("signal_pad"):
            assignments.append([p.id,p.signal_pad])
        if p.mounted:
            mounts.append([p.id,p.mounted.duplicate()])
        var links := []
        for pin in p.pins:
            links.append(-1)
        rows.append([p.id,p.kind,p.title,p.tint.to_html(),p.pos.x,p.pos.y,p.turns,
            p.first,p.key,p.pull,p.bounce,0 if p.kind in ["button","keypad"] else p.bits,links])
    rebuild()
    var routes := []
    var lesson_links := []
    for w in leads.values():
        if w.get("lesson_pair",[])==[w.a,w.b]:
            lesson_links.append([w.id,w.a,w.b])
        routes.append([w.id,w.a,w.b,w.title,w.route,w.color,snappedf(w.radius,0.01),w.bend.x,w.bend.y,w.hidden])
    return {"board_id":parts.board_id,"version":2,"firmware":host.fw_path,"board_offset":[parts.board_offset.x,parts.board_offset.y],"board_mount":parts.board_mount.duplicate(),"board_turns":parts.board_turns,"parts":rows,"wires":routes,"mounts":mounts,"assignments":assignments,"lesson_pads":lesson_pads,"lesson_links":lesson_links}

func record() -> void:
    dirty = false
    history.record(snapshot())

func travel(step: int) -> void:
    if host.active or interactive or (view and (view.bending or view.moving)):
        if view:
            view._result("请停止固件并切回编辑模式")
        return
    if dirty:
        record()
    if history.travel(step):
        restore(history.state,true)

func restore(data: Dictionary, editing := false) -> void:
    restoring = true
    dirty = false
    release_all()
    if view:
        view.cancel()
        view.select([])
    circuit.clear_links()
    leads.clear()
    parts.remove(parts.items.keys())
    lab.change_model(data.get("board_id",parts.Profile.ID))
    host.ui.board_label.text = parts.Profile.MCU.TARGET+"  ·  "+parts.boards.entries[parts.board_id].title
    var offset: Array = data.get("board_offset",[0,0])
    parts.board_offset = Vector2(offset[0],offset[1])
    parts.board_turns = int(data.get("board_turns",0))
    parts.set_block_signals(true)
    var high_id: int = parts.next_id
    var high_pin: int = parts.next_pin
    for r in data.parts:
        parts.next_id = int(r[0])
        parts.next_pin = int(r[7])
        var id: int = parts.add(r[1],Vector2(r[4],r[5]),int(r[6]),false,true)
        var p: Dictionary = parts.items[id]
        p.merge({"title":r[2],"tint":Color(r[3]),"key":int(r[8]),"pull":int(r[9]),"bounce":int(r[10]),"bits":int(r[11])},true)
        if data.version==1:
            connect_pads(p,r[12])
        high_id = maxi(high_id,parts.next_id)
        high_pin = maxi(high_pin,parts.next_pin)
    for entry in data.get("assignments",[]):
        parts.items[int(entry[0])].signal_pad = int(entry[1])
    for entry in data.get("lesson_pads",[]):
        parts.items[int(entry[0])].lesson_pad = int(entry[1])
    if not data.has("lesson_pads") and data.get("lesson",-1)>=0:
        # Older layouts did not store the role. Never infer it from the current wires.
        for p in parts.items.values():
            if p.kind=="button":
                p.lesson_pad = -1
    parts.board_mount = Array(PackedInt32Array(data.get("board_mount",[])))
    if parts.board_mount:
        var seat: Dictionary = parts.seat_on(parts.items[parts.board_mount[0]],parts.board_mount[1])
        circuit.mount(0,seat.holes)
    for entry in data.get("mounts",[]):
        var mounted: Dictionary = parts.items[int(entry[0])]
        mounted.mounted = Array(PackedInt32Array(entry[1]))
        circuit.mount(mounted.first,PackedInt32Array(mounted.mounted))
    if data.version==2:
        for row in data.wires:
            var id := int(row[0])
            circuit.connect_wire(int(row[1]),int(row[2]),id)
            leads[id] = {"id":id,"title":row[3],"route":int(row[4]),"color":row[5],"radius":float(row[6]),
                "bend":Vector2(row[7],row[8]),"hidden":row[9]}
        if data.get("lesson_links",[]):
            rebuild()
        for link in data.get("lesson_links",[]):
            var wire: Dictionary = leads.get(int(link[0]),{})
            if wire and wire.a==link[1] and wire.b==link[2]:
                wire.lesson_pair = [wire.a,wire.b]
    parts.next_id = high_id
    parts.next_pin = high_pin
    parts.set_block_signals(false)
    if not editing or host.fw_path!=data.firmware:
        host._picked(data.firmware)
    restoring = false
    parts.changed.emit()
    dirty = false
    set_mode(false)

func save_project(path: String) -> bool:
    return host.projects.save(path)

func integer(n: Variant, low: int, high: int) -> bool:
    return typeof(n) in [TYPE_FLOAT,TYPE_INT] and n>=low and n<=high and n==int(n)

func load_project(path: String) -> bool:
    return host.projects.open_path(path)

func validate(data: Variant) -> bool:
    if not data is Dictionary or data.get("version") not in [1,2,1.0,2.0] or not data.get("firmware") is String:
        return false
    if data.firmware.get_extension().to_lower() not in ["elf","bin"]:
        return false
    if not data.get("parts") is Array or data.parts.size()>512:
        return false
    var ids := {}
    var terminals := {}
    var offset = data.get("board_offset",[0,0])
    if not offset is Array or offset.size()!=2 or not data.get("mounts",[]) is Array:
        return false
    for v in offset:
        if typeof(v) not in [TYPE_INT,TYPE_FLOAT] or not is_finite(v) or abs(v)>160:
            return false
    var model = data.get("board_id",parts.Profile.ID)
    if not model is String or not parts.boards.entries.has(model):
        return false
    var mount = data.get("board_mount",[])
    var turns = data.get("board_turns",0)
    if not integer(turns,0,3) or not mount is Array or mount.size() not in [0,2]:
        return false
    var mcu: Rect2 = parts.board_box(Vector2(offset[0],offset[1]),int(turns))
    var area := Rect2(-160,-160,320,320)
    if not area.encloses(mcu):
        return false
    var boxes := {}
    var keys := {}
    for r in data.parts:
        if not r is Array or r.size()!=13 or not r[1] is String or not parts.catalog.has(r[1]):
            return false
        if not r[2] is String or r[2].length()>20 or not r[3] is String or not Color.html_is_valid(r[3]):
            return false
        for limits in [[0,1,100000000],[6,0,3],[7,40,100000000],[8,0,90],[9,0,2],[10,0,100],[11,0,16765]]:
            if not integer(r[limits[0]],limits[1],limits[2]):
                return false
        for v in [r[4],r[5]]:
            if typeof(v) not in [TYPE_FLOAT,TYPE_INT] or not is_finite(v) or abs(v)>160:
                return false
        if ids.has(int(r[0])):
            return false
        ids[int(r[0])] = r
        if r[8]!=0:
            if r[1]!="button" or r[8]<65 or keys.has(int(r[8])):
                return false
            keys[int(r[8])] = true
        if r[11] > {"sht":16765,"pot":100,"dmm":2,"dip":3,"switch":1,"level":1}.get(r[1],0):
            return false
        var box: Rect2 = parts.bounds(r[1],Vector2(r[4],r[5]),int(r[6]))
        var board: bool = parts.is_board(r[1])
        if not area.encloses(box) or (not board and mcu.intersects(box)):
            return false
        for other in boxes:
            if not parts.compatible(box,board,boxes[other],parts.is_board(ids[other][1])):
                return false
        boxes[int(r[0])] = box
        var spec: Dictionary = parts.catalog[r[1]]
        if not r[12] is Array or r[12].size()!=spec.pins.size():
            return false
        var used := []
        for i in r[12].size():
            var term: int = int(r[7])+i
            var pad = r[12][i]
            if terminals.has(term) or not integer(pad,-1,39):
                return false
            terminals[term] = [int(r[0]),spec.behavior,i]
            if pad<0:
                continue
            var pin := pads[int(pad)]
            if pin==-1 or pin in used or (spec.behavior=="contact" and (i==0)!=(pin<0)) or (spec.behavior=="level" and pin<0):
                return false
            used.append(pin)
    var occupied := {}
    var roles := {}
    if not data.get("lesson_pads",[]) is Array:
        return false
    for entry in data.get("lesson_pads",[]):
        if not entry is Array or entry.size()!=2 or not integer(entry[0],1,100000000) or not integer(entry[1],-1,25):
            return false
        var id := int(entry[0])
        if not ids.has(id) or ids[id][1]!="button" or roles.has(id) or int(entry[1]) not in [-1,24,25]:
            return false
        roles[id] = true
    var assigned := {}
    if not data.get("assignments",[]) is Array:
        return false
    for entry in data.get("assignments",[]):
        if not entry is Array or entry.size()!=2 or not integer(entry[0],1,100000000) or not integer(entry[1],0,39):
            return false
        var id := int(entry[0])
        if not ids.has(id) or assigned.has(id) or not supports_pad(ids[id][1],int(entry[1])):
            return false
        assigned[id] = true
    if mount:
        if not integer(mount[0],1,100000000) or not ids.has(int(mount[0])):
            return false
        var carrier: Array = ids[int(mount[0])]
        if not parts.is_board(carrier[1]) or turns!=carrier[6] or not integer(mount[1],0,parts.catalog[carrier[1]].columns-20):
            return false
        var seat: Dictionary = parts.board_seat(carrier[1],Vector2(carrier[4],carrier[5]),int(turns),int(carrier[7]),int(mount[1]),model)
        if mcu.get_center().distance_to(seat.pos)>0.001:
            return false
        for hole in seat.holes:
            occupied[hole] = true
    var mounted := {}
    for entry in data.get("mounts",[]):
        if not entry is Array or entry.size()!=2 or not integer(entry[0],1,100000000) or not entry[1] is Array:
            return false
        var id := int(entry[0])
        if not ids.has(id) or mounted.has(id) or parts.is_board(ids[id][1]) or entry[1].size()!=ids[id][12].size():
            return false
        mounted[id] = true
        var strips := {}
        var row: Array = ids[id]
        for h in entry[1]:
            if not integer(h,40,100001000) or occupied.has(int(h)) or not terminals.has(int(h)):
                return false
            var t: Array = terminals[int(h)]
            if t[1]!="breadboard" or not boxes[t[0]].encloses(boxes[id]):
                return false
            if row[1] in parts.EXTERNAL:
                return false
            var board_row: Array = ids[t[0]]
            var cols: int = parts.catalog[board_row[1]].columns
            var hole: Vector2 = boxes[t[0]].get_center()+parts.hole_offset(cols,t[2]).rotated(-board_row[6]*PI/2)
            var leg: Vector2 = boxes[id].get_center()+parts.header(row[1],strips.size()).rotated(-row[6]*PI/2)
            # Older files stored the nearest socket to a top connector on a 5 mm grid.
            var legacy: bool = int(row[4])==row[4] and int(row[5])==row[5] and int(row[4])%5==0 and int(row[5])%5==0
            if not legacy and (t[2]>=cols*10 or leg.distance_to(hole)>0.01):
                return false
            var strip: int = circuit.breadboard_strip(t[2],ids[t[0]][12].size())
            if strips.has(strip):
                return false
            strips[strip] = true
            occupied[int(h)] = true
    for id in ids:
        if parts.is_board(ids[id][1]):
            for v in [ids[id][4],ids[id][5]]:
                if int(v)!=v or int(v)%5:
                    return false
    if not data.get("lesson_links",[]) is Array or data.get("lesson_links",[]).size()>7:
        return false
    for link in data.get("lesson_links",[]):
        if not link is Array or link.size()!=3 or not integer(link[0],1,100000000) or not integer(link[1],0,100001000) or not integer(link[2],0,100001000):
            return false
    if data.version==2:
        if not data.get("wires") is Array or data.wires.size()>4096:
            return false
        var seen := {}
        for row in data.wires:
            if not row is Array or row.size()!=10 or not integer(row[0],1,100000000):
                return false
            if not integer(row[1],0,100001000) or not integer(row[2],0,100001000):
                return false
            var a := mini(int(row[1]),int(row[2]))
            var b := maxi(int(row[1]),int(row[2]))
            var key := Vector2i(a,b)
            if occupied.has(a) or occupied.has(b) or a==b or seen.has(key) or seen.has(int(row[0])):
                return false
            seen[key]=true
            seen[int(row[0])]=true
            for t in [a,b]:
                if (t<40 and pads[t]==-1) or (t>=40 and not terminals.has(t)):
                    return false
            if a>=40 and terminals[a][0]==terminals[b][0]:
                if terminals[a][1]!="breadboard" or circuit.breadboard_strip(terminals[a][2],ids[terminals[a][0]][12].size())==circuit.breadboard_strip(terminals[b][2],ids[terminals[b][0]][12].size()):
                    return false
            if a<40 and b>=40:
                var spec: Array = terminals[b]
                if (spec[1]=="contact" and (spec[2]==0)!=(pads[a]<0)) or (spec[1]=="level" and pads[a]<0):
                    return false
            if not row[3] is String or row[3].length()>40 or not integer(row[4],0,3) or not row[5] is String or not Color.html_is_valid(row[5]) or not row[9] is bool:
                return false
            for i in [6,7,8]:
                if typeof(row[i]) not in [TYPE_FLOAT,TYPE_INT] or not is_finite(row[i]) or abs(row[i])>400:
                    return false
            if row[6]<0.15 or row[6]>0.9:
                return false
    return true
