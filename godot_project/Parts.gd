extends RefCounted

signal changed

# Registry entries describe sockets in local X/Z millimetres and an optional evaluator.
var catalog := {}
var items := {}
var sockets := {}
var circuit
var next_id := 1
var next_pin := 0
var meter := preload("res://PulseMeter.gd").new()
const KEYS := "123A456B789C*0#D"
const ScanDisplay := preload("res://ScanDisplay.gd")
var scans := {}
var volts := {}
const OPEN := -10000
const CONFLICT := -10001
var pads := preload("res://Board.gd").pad_map()
const Profile := preload("res://BoardProfile.gd")
const BOARD := Profile.BOUNDS
var boards := preload("res://BoardRegistry.gd").new()
var board_id := Profile.ID

func slot(endpoint: int) -> int:
    return boards.entries[board_id].slots[endpoint]

var board_offset := Vector2.ZERO

func begin_scan() -> void:
    scans.clear()
    for p in items.values():
        if p.kind=="quad":
            var scan := ScanDisplay.new()
            scan.bind(self,p.first)
            scans[p.id] = scan

func record(pin: int, level: int, at: int) -> void:
    meter.record(pin,level,at)
    for id in scans:
        scans[id].edge(pin,level,at)

func advance(at: int) -> void:
    meter.advance(at)
    for id in scans:
        scans[id].sample(at)

func define(kind: String, title: String, category: String, summary: String, pins: Array, tint: String, behavior := "") -> void:
    catalog[kind] = {"title":title,"category":category,"summary":summary,"pins":pins,
        "tint":Color(tint),"behavior":behavior,"size":Vector2(14 if pins.size()>1 else 10,12)}

func setup(model, start: int) -> void:
    circuit = model
    next_pin = start
    define("led","LED 模块","显示","带 1 kΩ 限流电阻",["A +","K −"],"ff703d","led")
    define("digit","一位数码管","显示","共阴极 · 高电平点亮",["a","b","c","d","e","f","g","K"],"ff3925","digit")
    catalog.digit.size = Vector2(28,12)
    define("rgb","RGB LED","显示","共阴极 · 三路 PWM",["R","G","B","K"],"78bfff","rgb")
    catalog.rgb.size = Vector2(22,12)
    define("probe","数字探针","测量","显示高、低或高阻态",["IN"],"49e2fa","probe")
    define("button","按键","输入","瞬时触点",["COM","NO"],"ffc656","contact")
    define("switch","开关","输入","保持通断状态",["COM","OUT"],"87adff","contact")
    define("dip","双位拨码","输入","共用 COM，独立两路",["COM","D1","D2"],"87adff","contact")
    catalog.dip.size.x = 20
    define("level","数字电平","输入","主动输出 0 或 1",["OUT"],"ffc656","level")
    for size_spec in [["breadboard","迷你",12,60],["breadboard30","半尺寸",30,86],["breadboard63","全尺寸",63,170]]:
        var kind: String = size_spec[0]
        var cols: int = size_spec[2]
        var holes := []
        for i in cols*10:
            holes.append("ABCDEFGHIJ"[i%10]+str(1+i/10))
        for rail in ["+","−"]:
            for i in cols:
                holes.append(rail+str(i+1))
        var split: int = circuit.rail_split(cols)
        define(kind,size_spec[1]+"面包板","布线","五孔相通 · "+("分段电源轨" if split else "独立电源轨"),holes,"d2d8dd","breadboard")
        catalog[kind].size = Vector2(size_spec[3],54)
        catalog[kind].columns = cols
        catalog[kind].split = split
    define("junction","连接点","布线","同一点可接多条分支",["J"],"ffc765","junction")
    catalog.junction.size = Vector2(6,6)
    define("servo","舵机","执行器","50 Hz · 1–2 ms",["S","+","−"],"3789e5","servo")
    catalog.servo.size = Vector2(22,12)
    define("keypad","矩阵键盘","输入","4 × 4 · 行列触点",["R1","R2","R3","R4","C1","C2","C3","C4"],"4981a4","keypad")
    catalog.keypad.size = Vector2(34,34)
    define("quad","四位数码管","显示","共阴极 · 动态扫描",["a","b","c","d","e","f","g","K1","K2","K3","K4"],"ff4c32","quad")
    catalog.quad.size = Vector2(44,18)
    define("pot","电位器","输入","0–100% · 拖动调节",["−","W","+"],"46adcd","pot")
    catalog.pot.size = Vector2(20,18)
    define("dmm","数字万用表","测量","直流电压 · 频率 · 占空比",["V","COM"],"ffc04b","dmm")
    catalog.dmm.size = Vector2(24,18)
    define("sht","温湿度传感器","传感器","SHT31 · I²C 0x44",["+","−","SCL","SDA"],"52bb9a","sht")
    catalog.sht.size = Vector2(24,18)
    define("oled","OLED 显示屏","显示","SSD1306 · SPI 128×64",["DC","CS","CLK","DIN","+","−"],"5cddff","oled")
    catalog.oled.size = Vector2(40,26)
    defaults()

# Empty when detached, otherwise [carrier id, zero-based first column].
var board_mount := []
var board_turns := 0
var board_preview := {}

func board_box(pos: Vector2, turns: int) -> Rect2:
    var size := BOARD.size if turns%2==0 else Vector2(BOARD.size.y,BOARD.size.x)
    return Rect2(pos-size/2,size)

func board_rect() -> Rect2:
    return board_box(board_offset,board_turns)

func board_seat(kind: String, pos: Vector2, turns: int, first: int, start: int, model := board_id) -> Dictionary:
    var cols: int = catalog[kind].columns
    var center := Vector2((start+9.5-(cols-1)*0.5)*2.54,0)
    var holes := PackedInt32Array()
    for i in 40:
        holes.append(first+start*10+Profile.hole(boards.entries[model].slots[i]))
    return {"pos":pos+center.rotated(-turns*PI/2),"turns":turns,"holes":holes}

func seat_on(p: Dictionary, start: int) -> Dictionary:
    return board_seat(p.kind,p.pos,p.turns,p.first,start)

func move_board(pos: Vector2, commit: bool) -> bool:
    placement_error = ""
    var mount := []
    board_preview = {"pos":pos.snapped(Vector2(5,5)),"turns":0,"holes":PackedInt32Array()}
    for p in items.values():
        if not is_board(p.kind) or not bounds(p.kind,p.pos,p.turns).has_point(pos):
            continue
        var cols: int = catalog[p.kind].columns
        if cols<20:
            placement_error = "开发板需要 20 列，请换用半尺寸或全尺寸面包板"
            return false
        var local := (pos-Vector2(p.pos)).rotated(p.turns*PI/2)
        var start := clampi(roundi(local.x/2.54+(cols-20)*0.5),0,cols-20)
        board_preview = seat_on(p,start)
        if absf(local.y)>14:
            placement_error = "请将开发板拖到中央沟槽"
            return false
        mount = [p.id,start]
        break
    var box := board_box(board_preview.pos,board_preview.turns)
    if not Rect2(-160,-160,320,320).encloses(box):
        placement_error = "超出工作台范围"
        return false
    for p in items.values():
        if mount and mount[0]==p.id:
            continue
        if box.intersects(bounds(p.kind,p.pos,p.turns)):
            placement_error = "开发板与其他元件重叠"
            return false
    var batch := PackedInt32Array([0,board_preview.holes.size()])
    batch.append_array(board_preview.holes)
    if not circuit.plan_mounts(batch,commit):
        placement_error = "排针孔被占用或仿真已锁定"
        return false
    if commit:
        board_offset = board_preview.pos
        board_turns = board_preview.turns
        board_mount = mount
        changed.emit()
    return true

func compatible(a: Rect2, board_a: bool, b: Rect2, board_b: bool) -> bool:
    if not a.intersects(b):
        return true
    if board_a == board_b:
        return false
    return a.encloses(b) if board_a else b.encloses(a)

func same_board(a: int, b: int) -> bool:
    if not sockets.has(a) or not sockets.has(b):
        return false
    var owner: int = sockets[a].owner
    return sockets[b].owner==owner and is_board(items[owner].kind)

func is_board(kind: String) -> bool:
    return catalog.has(kind) and catalog[kind].has("columns")

func hole_offset(cols: int, index: int) -> Vector2:
    var rail := index >= cols*10
    var col := index%cols if rail else index/10
    var z := (index%10-4.5)*2.54+(-1.27 if index%10<5 else 1.27)
    if rail:
        z = -16.0 if index<cols*11 else 16.0
    return Vector2((col-(cols-1)*0.5)*2.54,z)

func defaults() -> Array:
    var ids := []
    for kind in ["led","probe"]:
        var id := -1
        for part in items.values():
            if part.kind == kind:
                id = part.id
                break
        if id < 0:
            id = add(kind,Vector2(-10 if kind=="led" else 10,25))
        ids.append(id)
    return ids

func bounds(kind: String, pos: Vector2, turns: int) -> Rect2:
    var size: Vector2 = catalog[kind].size
    if turns%2:
        size = Vector2(size.y,size.x)
    return Rect2(pos-size/2,size).grow(0.6)

func fits(box: Rect2, ignore := [], kind := "", mcu := board_rect()) -> bool:
    var board := is_board(kind)
    if (not board and mcu.intersects(box)) or not Rect2(-160,-160,320,320).encloses(box):
        return false
    for p in items.values():
        if p.id not in ignore and not compatible(box,board,bounds(p.kind,p.pos,p.turns),is_board(p.kind)):
            return false
    return true

func free_position(kind: String, near: Vector2, turns := 0) -> Vector2:
    for radius in 66:
        for x in range(-radius,radius+1):
            for y in range(-radius,radius+1):
                if maxi(absi(x),absi(y)) != radius:
                    continue
                var pos := near+Vector2(x,y)*5
                if is_board(kind) and (bounds(kind,pos,turns).intersects(board_rect()) or items.values().any(func(p): return bounds(kind,pos,turns).has_point(p.pos))):
                    continue
                if fits(bounds(kind,pos,turns),[],kind) and not can_place(kind,pos,turns).is_empty():
                    return pos
    return Vector2.INF

func add(kind: String, pos: Vector2, turns := 0, auto_place := true, restoring := false) -> int:
    var plan := {}
    if not restoring:
        if auto_place:
            pos = free_position(kind,pos.snapped(Vector2(5,5)),turns)
            if not pos.is_finite():
                return -1
        plan = can_place(kind,pos,turns)
        if plan.is_empty():
            return -1
        pos = plan.pos
    if not pos.is_finite() or not fits(bounds(kind,pos,turns),[],kind):
        return -1
    var spec: Dictionary = catalog[kind]
    # Materialize a portable built-in instance. Saved circuits need no template file.
    kind = spec.get("base",kind)
    var id := next_id
    next_id += 1
    var part := {"id":id,"kind":kind,"title":spec.title,"tint":spec.tint,"pos":pos,
        "bits":0,"pull":0,"key":0,"bounce":0,"turns":turns,"first":next_pin,"pins":[],"mounted":[]}
    items[id] = part
    if kind=="pot":
        part.bits = 50
    if kind=="sht":
        part.bits = 6625
    if spec.behavior != "":
        circuit.register_part(next_pin,spec.pins.size(),spec.behavior,id)
    for i in spec.pins.size():
        sockets[next_pin] = {"owner":id,"label":spec.pins[i],"index":i,
            "offset":Vector2((i-(spec.pins.size()-1)*0.5)*7,-4),"active":spec.behavior!=""}
        if is_board(kind):
            sockets[next_pin].offset = hole_offset(spec.columns,i)
        elif kind=="junction":
            sockets[next_pin].offset = Vector2.ZERO
        elif kind=="digit":
            sockets[next_pin].offset = Vector2((i-3.5)*3.5,-4.3)
        elif kind=="rgb":
            sockets[next_pin].offset = Vector2((i-1.5)*5,-4)
        elif kind=="keypad":
            sockets[next_pin].offset = Vector2((i-3.5)*4,-15)
        elif kind=="quad":
            sockets[next_pin].offset = Vector2((i-5)*4,7)
        elif kind in ["pot","dmm"]:
            sockets[next_pin].offset.y = -7
        elif kind=="sht":
            sockets[next_pin].offset = Vector2((1.5-i)*6,7)
        elif kind=="oled":
            sockets[next_pin].offset = Vector2((i-2.5)*6,-11)
        part.pins.append(next_pin)
        next_pin += 1
    if not restoring and plan.mounted:
        if not circuit.mount(part.first,PackedInt32Array(plan.mounted)):
            circuit.remove_part(part.first)
            for pin in part.pins:
                sockets.erase(pin)
            items.erase(id)
            return -1
        part.mounted = plan.mounted
    if not restoring and is_board(kind):
        var children := []
        for other in items.values():
            if other.id!=id and bounds(kind,pos,turns).has_point(other.pos):
                children.append(other.id)
        if children:
            if transform_group(children,Vector2.ZERO):
                return id
            circuit.remove_part(part.first)
            for pin in part.pins:
                sockets.erase(pin)
            items.erase(id)
            return -1
    changed.emit()
    return id

# The pin header sits on the underside of the module. Its pitch is independent
# of the labelled jumper sockets on top.
const EXTERNAL := ["junction","dmm","servo","keypad"]
var preview_holes := []
var preview_moves := {}
var placement_error := ""

func header(kind: String, index: int) -> Vector2:
    var count: int = catalog[kind].pins.size()
    var pitch := 5.08 if count==2 else 2.54
    return Vector2((index-(count-1)*0.5)*pitch,-4)

func placement(kind: String, pos: Vector2, turns: int, ignore: Array) -> Dictionary:
    preview_holes = []
    placement_error = ""
    var plan := {"pos":pos.snapped(Vector2(5,5)),"turns":turns,"mounted":[]}
    if is_board(kind):
        if bounds(kind,plan.pos,turns).intersects(board_rect()) and not (board_mount and board_mount[0] in ignore):
            placement_error = "请避开开发板"
            return {}
        return plan
    for board in items.values():
        if not is_board(board.kind) or board.id in ignore:
            continue
        if not bounds(board.kind,board.pos,board.turns).has_point(pos):
            continue
        if kind in EXTERNAL:
            placement_error = "外接模块请放在板外，用跳线连接"
            return {}
        var angle: float = board.turns*PI/2
        var local: Vector2 = (pos-board.pos).rotated(angle)
        var first := header(kind,0).rotated(angle-turns*PI/2)
        var cols: int = catalog[board.kind].columns
        var best := INF
        var footprint := []
        # Translate a rigid header to a nearby signal hole. Never snap to a rail.
        for i in cols*10:
            var center := hole_offset(cols,i)-first
            var distance := center.distance_squared_to(local)
            if distance>25 or distance>=best:
                continue
            var contacts := []
            var strips := {}
            for j in catalog[kind].pins.size():
                var goal := center+header(kind,j).rotated(angle-turns*PI/2)
                var col := roundi(goal.x/2.54+(cols-1)*0.5)
                var row := roundi(goal.y/2.54)+(5 if goal.y<0 else 4)
                var slot := col*10+row
                if col<0 or col>=cols or row<0 or row>=10 or strips.has(slot/5) or goal.distance_to(hole_offset(cols,slot))>0.01:
                    break
                strips[slot/5] = true
                contacts.append(board.first+slot)
            if contacts.size()!=catalog[kind].pins.size():
                continue
            var snapped: Vector2 = board.pos+center.rotated(-angle)
            if not bounds(board.kind,board.pos,board.turns).encloses(bounds(kind,snapped,turns)):
                continue
            plan.pos = snapped
            footprint = contacts
            best = distance
        preview_holes = footprint
        if footprint.is_empty():
            placement_error = "无法对齐独立孔组，请旋转元件或靠近信号孔"
            return {}
        plan.mounted = footprint
        break
    return plan

func can_place(kind: String, pos: Vector2, turns: int) -> Dictionary:
    var plan := placement(kind,pos,turns,[])
    if plan.is_empty() or not fits(bounds(kind,plan.pos,turns),[],kind):
        return {}
    if plan.mounted:
        var edges: PackedInt32Array = circuit.edges()
        for hole in plan.mounted:
            for i in range(0,edges.size(),3):
                if hole==edges[i+1] or hole==edges[i+2]:
                    placement_error = "插孔已有跳线"
                    return {}
            for p in items.values():
                if hole in p.mounted:
                    placement_error = "插孔已占用"
                    return {}
    return plan

func gpio(terminal: int) -> int:
    for t in circuit.members(terminal):
        if t<pads.size() and pads[t]>=0:
            return pads[t]
    return -1

func brightness(terminal: int) -> float:
    var pin := gpio(terminal)
    if pin<0:
        return float(circuit.level(terminal)==1)
    return meter.channels[pin].duty(meter.now)

func rail(pin: int) -> int:
    var terminals: PackedInt32Array = circuit.members(pin)
    if terminals.has(37) and terminals.has(38):
        return CONFLICT
    if terminals.has(37):
        return 3300
    return 0 if terminals.has(38) else OPEN

func update_volts() -> void:
    volts.clear()
    for p in items.values():
        if p.kind!="pot":
            continue
        var a := rail(p.first)
        var b := rail(p.first+2)
        if a<0 or b<0:
            continue
        var net: int = circuit.net_id(p.first+1)
        var mv := roundi(lerpf(a,b,p.bits/100.0))
        volts[net] = mv if volts.get(net,mv)==mv else CONFLICT

func voltage(pin: int) -> int:
    var analog: int = volts.get(circuit.net_id(pin),OPEN)
    var level: int = circuit.level(pin)
    if level==-2 or analog==CONFLICT:
        return CONFLICT
    if level<0:
        return analog
    if analog!=OPEN and analog!=level*3300:
        return CONFLICT
    return roundi(brightness(pin)*3300)

func reading(p: Dictionary) -> String:
    if p.bits==0:
        var plus := voltage(p.first)
        var minus := voltage(p.first+1)
        if plus==CONFLICT or minus==CONFLICT:
            return "ERR"
        if plus==OPEN or minus==OPEN:
            return "OL"
        return "%.3f V"%((plus-minus)/1000.0)
    var pin := gpio(p.first)
    if pin<0 or voltage(p.first+1)!=0 or not meter.channels[pin].valid(meter.now):
        return "— Hz" if p.bits==1 else "— %"
    var ch := meter.channels[pin]
    return "%.1f Hz"%(1e6/ch.period) if p.bits==1 else "%.1f %%"%(100*ch.duty(meter.now))

func state(id: int) -> int:
    var p: Dictionary = items[id]
    if p.kind=="quad":
        return scans[id].output(meter.now) if scans.has(id) else 0
    if p.kind=="rgb":
        if circuit.level(p.first+3)!=0:
            return 0
        var rgb := 0
        for i in 3:
            rgb = (rgb<<8) | roundi(255*brightness(p.first+i))
        return rgb
    if p.kind=="servo":
        if circuit.level(p.first+1)!=1 or circuit.level(p.first+2)!=0:
            return -2
        var pin := gpio(p.first)
        if pin<0:
            return -1
        var channel := meter.channels[pin]
        if not channel.valid(meter.now) or abs(channel.period-20000)>2000 or channel.high<1000 or channel.high>2000:
            return -1
        return roundi((channel.high-1000)*0.18)
    if items[id].kind=="digit":
        var start: int = items[id].first
        if circuit.level(start+7)!=0:
            return 0
        var mask := 0
        for i in 7:
            if circuit.level(start+i)==1:
                mask |= 1<<i
        return mask
    return circuit.output(items[id].first)

func properties(id: int, title: String, tint: Color) -> void:
    var part: Dictionary = items[id]
    part.title = title.strip_edges().left(20) if title.strip_edges() else catalog[part.kind].title
    part.tint = tint
    changed.emit()

func reset(id: int) -> void:
    var spec: Dictionary = catalog[items[id].kind]
    items[id].merge({"pull":0,"key":0,"bounce":0,"bits":0},true)
    if items[id].kind=="pot":
        items[id].bits = 50
    if items[id].kind=="sht":
        items[id].bits = 6625
    properties(id,spec.title,spec.tint)

func remove(ids: Array) -> void:
    for id in ids:
        var part: Dictionary = items[id]
        if board_mount and board_mount[0]==id:
            circuit.mount(0,PackedInt32Array())
            board_mount = []
        if is_board(part.kind):
            for other in items.values():
                if other.mounted and other.mounted[0] in part.pins:
                    other.mounted = []
        circuit.remove_part(part.first)
        for pin in part.pins:
            sockets.erase(pin)
        items.erase(id)
    changed.emit()

func transform_group(ids: Array, delta: Vector2, rotate := false, commit := true) -> bool:
    preview_moves = {}
    preview_holes = []
    placement_error = ""
    var moving := ids.duplicate()
    # A quarter turn would put a multi-pin header on the same conductive strip.
    var step := int(rotate)
    if rotate and ids.size()==1 and items[ids[0]].mounted and items[ids[0]].pins.size()>2:
        step = 2
    for p in items.values():
        if p.mounted and sockets[p.mounted[0]].owner in ids and not moving.has(p.id):
            moving.append(p.id)
    var carry: bool = not board_mount.is_empty() and board_mount[0] in moving
    var mcu := board_rect()
    if carry:
        var carrier: Dictionary = items[board_mount[0]]
        board_preview = board_seat(carrier.kind,carrier.pos+delta,(carrier.turns+step)%4,carrier.first,board_mount[1])
        mcu = board_box(board_preview.pos,board_preview.turns)
        for other in items.values():
            if other.id not in moving and mcu.intersects(bounds(other.kind,other.pos,other.turns)):
                return false
    var boxes := {}
    var batch := PackedInt32Array()
    for id in moving:
        var p: Dictionary = items[id]
        var turns: int = (p.turns+step)%4
        var plan: Dictionary
        if p.mounted and sockets[p.mounted[0]].owner in moving:
            var parent: Dictionary = items[sockets[p.mounted[0]].owner]
            var rel: Vector2 = p.pos-parent.pos
            plan = {"pos":parent.pos+delta+(Vector2(rel.y,-rel.x) if rotate else rel),"turns":turns,"mounted":p.mounted}
        else:
            plan = placement(p.kind,p.pos+delta,turns,moving)
        if plan.is_empty():
            return false
        var box := bounds(p.kind,plan.pos,turns)
        if is_board(p.kind) and items.values().any(func(other): return other.id not in moving and box.has_point(other.pos)):
            placement_error = "请先移开板下的元件"
            return false
        if not fits(box,moving,p.kind,mcu):
            return false
        for other in boxes:
            if not compatible(box,is_board(p.kind),boxes[other],is_board(items[other].kind)):
                return false
        boxes[id] = box
        preview_moves[id] = plan
        if plan.mounted!=p.mounted:
            batch.append(p.first)
            batch.append(plan.mounted.size())
            batch.append_array(PackedInt32Array(plan.mounted))
    if not circuit.plan_mounts(batch,commit):
        placement_error = "插孔已占用或接线已锁定"
        return false
    if commit:
        if carry:
            board_offset = board_preview.pos
            board_turns = board_preview.turns
        for id in moving:
            items[id].merge(preview_moves[id],true)
        changed.emit()
    return true
