extends Node3D

const Board := preload("res://Board.gd")
const COLORS := [Color("ff8264"),Color("61c6ff"),Color("ffce62")]
const ERRORS := {"occupied":"插孔已占用，请使用同组空孔","locked":"运行或暂停时接线已锁定，请先停止","pair2":"端子类型不匹配","rail":"COM 接 GND 或 3.3 V，信号端接 GPIO","pair":"请连接开发板与模块端子","unsupported":"仅支持 GPIO、3.3 V 和 GND",
    "duplicate":"已有这条接线","same":"LED 两端不能接同一信号","cancel":"已取消","ok":"已连接"}
var desk
var lab
var circuit
var wires := {} # Legacy terminal lookup for the F7 demo.
var cables := {}
var selected_wire := -1
var focused := -1
var guide_holes := []
var hovered := -1
var isolate := false
var bending := false
var old_bend := Vector2.ZERO
var replacing := -1
var branch := false
var geometry_updates := 0
var layout_revision := 0
signal wire_changed
signal selection_changed
const FLOOR := -8.75
const GRID := Vector2(5,5)
var parts
var models := {}
var selected := []
var placing := ""
var moving := false
var moving_board := false
var capture_left := false
var anchor := Vector2.ZERO
var delta := Vector2.ZERO
var board_anchor := Vector2.ZERO
var board_delta := Vector2.ZERO
var ghost := Vector2.INF
var valid := false
var container: Node3D
var knob := -1
var target := -1
var message := ""
var expires := 0
var preview: MeshInstance3D

func _part(mesh: Mesh, pos: Vector3, color: Color, rough := 0.52, metal := 0.0) -> StandardMaterial3D:
    var item := MeshInstance3D.new()
    var mat := StandardMaterial3D.new()
    mat.albedo_color = color
    mat.roughness = rough
    mat.metallic = metal
    item.mesh = mesh
    item.material_override = mat
    item.position = pos
    container.add_child(item)
    return mat

func _box(pos: Vector3, dimensions: Vector3, tint: String, rough := 0.52, metal := 0.0) -> void:
    var mesh := BoxMesh.new()
    mesh.size = dimensions
    _part(mesh,pos,Color(tint),rough,metal)

func _ring(pos: Vector3, radius: float, height: float, tint: String, rough := 0.45, metal := 0.0) -> StandardMaterial3D:
    var mesh := CylinderMesh.new()
    mesh.top_radius = radius
    mesh.bottom_radius = radius
    mesh.height = height
    return _part(mesh,pos,Color(tint),rough,metal)

func build(owner_lab, model) -> void:
    lab = owner_lab
    circuit = model
    parts = lab.parts
    preview = _wire(Color("5cb5a5"))
    parts.changed.connect(sync)
    sync()

func _wire(tint: Color) -> MeshInstance3D:
    var wire := MeshInstance3D.new()
    var mat := StandardMaterial3D.new()
    mat.albedo_color = tint
    mat.roughness = 0.42
    mat.cull_mode = BaseMaterial3D.CULL_DISABLED
    wire.material_override = mat
    wire.hide()
    add_child(wire)
    return wire

func _print_board(value: String, x: float, z: float, tint: String) -> void:
    var label := Label3D.new()
    label.text = value
    label.font_size = 48
    label.pixel_size = 0.043
    label.outline_size = 0
    label.modulate = Color(tint)
    label.position = Vector3(x,1.16,z)
    label.rotation.x = -PI/2
    container.add_child(label)

func _model(p: Dictionary) -> Dictionary:
    container = Node3D.new()
    add_child(container)
    var spec: Dictionary = parts.catalog[p.kind]
    var w: float = spec.size.x
    if parts.is_board(p.kind):
        _box(Vector3(0,-0.5,0),Vector3(w,2,54),"879099",0.42,0.45)
        for side in [-1,1]:
            _box(Vector3(0,0.8,side*13.8),Vector3(w,0.6,26.4),"c8ccc9",0.80)
            var tint := "c64249" if side<0 else "2560b4"
            var span: float = spec.columns*2.54
            var gap := 1.1 if spec.split else 0.0
            for half in [-1,1]:
                var split: float = spec.split*2.54-span/2 if spec.split else 0.0
                var length: float = span/2-half*split-gap
                _box(Vector3(half*(span-length)/2,1.12,side*18),Vector3(length,0.06,0.5),tint,0.72)
            _box(Vector3(0,1.12,side*14),Vector3(w,0.05,0.2),"8f969c",0.76)
            _print_board("+" if side<0 else "−",-span/2-2,side*16,tint)
            for col in spec.columns:
                if col==0 or (col+1)%5==0 or col==spec.columns-1:
                    _print_board(str(col+1),parts.hole_offset(spec.columns,col*10).x,side*20,"394754")
            for i in 10:
                _print_board("ABCDEFGHIJ"[i],side*(span/2+1.9),parts.hole_offset(spec.columns,i).y,"394754")
        var holes := MultiMesh.new()
        holes.transform_format = MultiMesh.TRANSFORM_3D
        var socket := BoxMesh.new()
        socket.size = Vector3(1.25,0.13,1.25)
        var plastic := StandardMaterial3D.new()
        plastic.albedo_color = Color("232830")
        plastic.roughness = 0.88
        socket.material = plastic
        holes.mesh = socket
        holes.instance_count = p.pins.size()
        for pin in p.pins:
            var hole: Dictionary = parts.sockets[pin]
            holes.set_instance_transform(hole.index,Transform3D(Basis.IDENTITY,Vector3(hole.offset.x,1.1,hole.offset.y)))
        var batch := MultiMeshInstance3D.new()
        batch.multimesh = holes
        container.add_child(batch)
        return {"controls":[],"bits":0,"body":container,"lens":null,"value":-1}
    if p.kind=="junction":
        _ring(Vector3(0,-0.65,0),2.3,1.7,"243648",0.68)
        _ring(Vector3(0,0.65,0),1.7,1.3,"e3b154",0.26,0.82)
        _ring(Vector3(0,1.35,0),0.85,0.12,"161c24",0.80)
        return {"controls":[],"bits":0,"body":container,"lens":null,"value":-1}
    var depth: float = spec.size.y
    _box(Vector3(0,-0.75,0),Vector3(w,1.5,depth),"0c3e3b",0.74)
    _box(Vector3.ZERO,Vector3(w,0.14,depth-0.1),"125c57" if spec.behavior else "3d4658",0.42,0.06)
    for side in [-1,1]:
        _ring(Vector3(side*(w/2-1),0.1,depth/2-1.2),0.62,0.15,"dfb564",0.25,0.84)
        _ring(Vector3(side*(w/2-1),0.2,depth/2-1.2),0.35,0.1,"151b22",0.82)
    for pin in p.pins:
        var offset: Vector2 = parts.sockets[pin].offset
        var port := Vector3(offset.x,1,offset.y)
        _ring(port-Vector3.UP*0.5,1.25,0.85,"1a2029",0.72)
        _ring(port,0.86,0.24,"e6b352",0.24,0.86)
        _ring(port+Vector3.UP*0.14,0.54,0.08,"12161c",0.86)

    var lens: StandardMaterial3D
    var controls := []
    if p.kind=="sht":
        _box(Vector3(-2,0.65,-1),Vector3(9,1.2,8),"21272c")
        _box(Vector3(-2,1.4,-1),Vector3(6.7,0.4,6.7),"b0b4aa")
        _ring(Vector3(-2,1.7,-1),2.4,0.3,"19242b")
        for i in 5:
            _box(Vector3(-2,1.95,-2.6+i*0.8),Vector3(3.4,0.16,0.28),"989f96")
        for i in 3:
            _box(Vector3(6,0.6,-4+i*2.5),Vector3(3.1,0.9,1.4),"bdc0ab")
            _box(Vector3(6,0.7,-4+i*2.5),Vector3(1.9,0.9,1.45),"543724")
        return {"controls":[],"bits":-1,"body":container,"lens":null,"value":-1}
    if p.kind=="oled":
        _box(Vector3(0,0.95,2),Vector3(38,1.9,20),"1e2836")
        var plane := PlaneMesh.new()
        plane.size = Vector2(36,18)
        var panel := _part(plane,Vector3(0,1.93,2),Color.WHITE)
        panel.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
        panel.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
        panel.albedo_color = Color("071425")
        return {"controls":[],"bits":0,"body":container,"lens":null,"panel":panel,"value":-1}
    if p.kind=="pot":
        _box(Vector3(0,1.2,1.6),Vector3(13,2.4,12),"24668e")
        _ring(Vector3(0,2.8,1.6),5.6,1.1,"102638")
        for i in 11:
            var a := deg_to_rad(135-i*27)
            _ring(Vector3(-sin(a)*5.05,3.4,1.6-cos(a)*5.05),0.22,0.13,"aee6ef")
        _ring(Vector3(0,4.2,1.6),4.25,2.5,"273644")
        _box(Vector3(0,5.5,1.6),Vector3(0.75,0.16,3.8),"fff1af")
        return {"controls":[],"bits":-1,"body":container,"lens":null,"pointer":container.get_child(-1),"value":-1}
    if p.kind=="dmm":
        _box(Vector3(0,1.1,1.5),Vector3(22,2.2,13),"e6a637")
        _box(Vector3(0,2.25,-0.6),Vector3(20,0.5,6.5),"142923")
        _ring(Vector3(0,2.6,5.2),2.45,1.25,"22252a")
        _box(Vector3(0,3.28,5.2),Vector3(0.65,0.22,3.8),"e6ddd5")
        var dial := container.get_child(-1)
        var display := Label3D.new()
        display.font = desk.host.ui.mono
        display.font_size = 40
        display.pixel_size = 0.091
        display.modulate = Color("a6ffc1")
        display.outline_size = 0
        display.position = Vector3(0,2.6,-0.6)
        display.rotation.x = -PI/2
        container.add_child(display)
        return {"controls":[],"bits":-1,"body":container,"lens":null,"dial":dial,"display":display,"value":-1}
    if p.kind=="servo":
        _box(Vector3(0,1.25,1.4),Vector3(17,2.5,7),"205392")
        _box(Vector3(0,2.65,1.4),Vector3(16,0.5,6.8),"3479bf")
        for side in [-1,1]:
            _ring(Vector3(side*7,3,1.4),0.55,0.22,"adb8c4")
        _ring(Vector3(0,3.1,1.4),2,0.52,"192536")
        var base := container
        var arm := Node3D.new()
        base.add_child(arm)
        arm.position = Vector3(0,3.55,1.4)
        container = arm
        _ring(Vector3.ZERO,1.65,0.7,"f6fafb")
        _box(Vector3(3,0,0),Vector3(6,0.6,1.65),"f6fafb")
        _ring(Vector3(6,0,0),0.82,0.6,"ffb853")
        for j in 4:
            _ring(Vector3(2.4+j*1.1,0.32,0),0.25,0.1,"263446")
        _ring(Vector3(0,0.4,0),0.62,0.24,"697987")
        container = base
        arm.rotation.y = -PI/2
        return {"controls":[],"bits":0,"body":base,"lens":null,"arm":arm,"value":-3,"us":0,"angle":90.0}
    if p.kind=="rgb":
        _ring(Vector3(0,0.8,1.3),3.5,1.45,"14232a")
        _ring(Vector3(0,1.6,1.3),3.0,0.3,"c6d6dc")
        for i in 3:
            _box(Vector3(-6,0.55,i*1.65),Vector3(2.5,0.9,0.95),"adb2bb")
            _box(Vector3(-6,0.66,i*1.65),Vector3(1.4,0.8,1.0),"263446")
        var bulb := SphereMesh.new()
        bulb.radius = 2.65
        bulb.height = 5.3
        lens = _part(bulb,Vector3(0,1.7,1.3),Color("394354"))
        lens.emission_enabled = true
        return {"controls":[],"bits":0,"body":container,"lens":lens,"value":-1}
    if p.kind=="keypad":
        _box(Vector3(0,0.55,2),Vector3(29,1,29),"15212b")
        for i in 16:
            var pos := Vector3((i%4-1.5)*7,1.8,2+((i>>2)-1.5)*7)
            _box(pos,Vector3(6.35,1.55,6.35),"315477")
            var cap := container.get_child(-1)
            controls.append(cap)
            var mark := Label3D.new()
            mark.text = parts.KEYS[i]
            mark.pixel_size = 0.12
            mark.font_size = 34
            mark.outline_size = 0
            mark.position.y = 0.83
            mark.rotation.x = -PI/2
            cap.add_child(mark)
        return {"controls":controls,"bits":-1,"body":container,"lens":null,"value":-2}
    if p.kind in ["digit","quad"]:
        var count := 4 if p.kind=="quad" else 1
        _box(Vector3(0,1.1,-1.4 if count==4 else 1.4),Vector3(count*8.0,2.2,8.4),"16171c")
        var segments := []
        for place in count:
            var offset := (place-(count-1)*0.5)*8
            for point in [Vector2(0,-3.2),Vector2(2,-1.6),Vector2(2,1.6),Vector2(0,3.2),Vector2(-2,1.6),Vector2(-2,-1.6),Vector2.ZERO]:
                var strip := BoxMesh.new()
                strip.size = Vector3(3.45,0.18,0.55) if point.x==0 else Vector3(0.55,0.18,2.65)
                var mat := _part(strip,Vector3(point.x+offset,2.21,point.y+(-1.4 if count==4 else 1.4)),Color("361c1d"))
                mat.emission_enabled = true
                mat.emission = p.tint
                segments.append(mat)
        return {"controls":[],"bits":0,"body":container,"lens":null,"segments":segments,"value":-1}
    if p.kind == "button":
        _box(Vector3(0,1,1),Vector3(7,2,6),"c0c7d0")
        _ring(Vector3(0,2.6,1),2.2,1.5,"292f3b")
        controls.append(container.get_child(-1))
    elif p.kind in ["switch","level","dip"]:
        var channels := 2 if p.kind=="dip" else 1
        for i in channels:
            var x := (i-0.5)*8 if channels==2 else 0.0
            _box(Vector3(x,1,1),Vector3(6,2,7),"151c26")
            _box(Vector3(x,2.6,2.5),Vector3(4,1.5,3),"e2e5ed")
            controls.append(container.get_child(-1))
    else:
        if p.kind == "led":
            _box(Vector3(-4,0.6,1),Vector3(1.4,0.7,3),"b1b5ad")
            _box(Vector3(-4,0.67,1),Vector3(1.5,0.8,1.9),"202633")
        _ring(Vector3(0,0.4,2),2.2,0.7,"16202a")
        var dome := SphereMesh.new()
        dome.radius = 1.8
        dome.height = 3.6
        lens = _part(dome,Vector3(0,1,2),p.tint)
        lens.emission_enabled = true
    return {"controls":controls,"bits":-1,"body":container,"lens":lens,"value":-2}

func _color(pin: int) -> Color:
    var socket: Dictionary = parts.sockets[pin]
    return COLORS[2 if parts.items[socket.owner].pins.size()==1 else socket.index%2]

func sync() -> void:
    layout_revision += 1
    lab.sync_board()
    for id in models.keys():
        if not parts.items.has(id):
            models[id].body.queue_free()
            models.erase(id)
            selected.erase(id)

    for p in parts.items.values():
        if not models.has(p.id):
            models[p.id] = _model(p)
            var legs := Node3D.new()
            models[p.id].body.add_child(legs)
            models[p.id].legs = legs
            if not parts.is_board(p.kind) and p.kind not in parts.EXTERNAL:
                container = legs
                for i in p.pins.size():
                    var point: Vector2 = parts.header(p.kind,i)
                    _box(Vector3(point.x,-2.2,point.y),Vector3(0.65,1.8,0.65),"d6b463")
        var model: Dictionary = models[p.id]
        model.legs.visible = not p.mounted.is_empty()
        model.body.position = Vector3(p.pos.x,FLOOR+1.5+(4 if p.mounted else 0),p.pos.y)
        model.body.rotation.y = p.turns*PI/2
        model.value = -2
    target = -1
    refresh()
    selection_changed.emit()

func endpoint(id: int) -> Vector3:
    if id < lab.pads.size():
        return lab._board_point(Board.pin_position(parts.slot(id)))
    var socket: Dictionary = parts.sockets[id]
    var v: Vector2 = socket.offset
    return models[socket.owner].body.transform * Vector3(v.x,1.2,v.y)

func screen(id: int) -> Vector2:
    return lab._project(endpoint(id))

func pick(pos: Vector2) -> int:
    if not Rect2(Vector2.ZERO,lab.size).has_point(pos):
        return -1
    var points: PackedVector2Array = lab.pads.duplicate()
    var ids := range(points.size())
    var covered := {}
    if parts.board_mount:
        covered[parts.board_mount[0]] = [parts.board_box(parts.board_offset,parts.board_turns).grow(-0.7)]
    for p in parts.items.values():
        if p.mounted:
            var owner: int = parts.sockets[p.mounted[0]].owner
            if not covered.has(owner):
                covered[owner] = []
            covered[owner].append(parts.bounds(p.kind,p.pos,p.turns))
    for pin in parts.sockets:
        var socket: Dictionary = parts.sockets[pin]
        if covered.has(socket.owner):
            var point := endpoint(pin)
            if covered[socket.owner].any(func(box): return box.has_point(Vector2(point.x,point.z))):
                continue
        if socket.active:
            ids.append(pin)
            points.append(screen(pin))
    var index: int = circuit.pick_terminal(points,pos)
    if index < 0 or points[index].distance_to(pos)>clampf(1.9*lab.size.y/lab.camera.size,6,15):
        return -1
    return ids[index]

# Sweep a round insulated lead along an arch, with vertical ends at the sockets.
func _lead(wire: MeshInstance3D, a: Vector3, b: Vector3, lift: float, path := PackedVector3Array(), radius := 0.34) -> void:
    var side := (b-a).cross(Vector3.UP).normalized()
    if side.length_squared() < 0.5:
        wire.hide()
        return
    if path.is_empty():
        path = circuit.wire_path(a,b,lift)
    var mesh := SurfaceTool.new()
    mesh.begin(Mesh.PRIMITIVE_TRIANGLES)
    var previous := PackedVector3Array()
    for i in path.size():
        var center := path[i]
        var tangent := (path[mini(i+1,path.size()-1)]-path[maxi(0,i-1)]).normalized()
        side = (side-tangent*side.dot(tangent)).normalized()
        if side.length_squared()<0.1:
            side = tangent.cross(Vector3.RIGHT if abs(tangent.x)<0.8 else Vector3.UP).normalized()
        var ring := PackedVector3Array()
        for j in 8:
            ring.append(center+side.rotated(tangent,TAU*j/8)*radius)
        if i:
            for j in 8:
                var k := (j+1)%8
                for v in [previous[j],previous[k],ring[j],ring[j],previous[k],ring[k]]:
                    mesh.add_vertex(v)
        previous = ring
    mesh.generate_normals()
    wire.mesh = mesh.commit()
    wire.show()

func _redraw() -> void:
    lab.view.render_target_update_mode = SubViewport.UPDATE_ONCE
    lab.overlay.queue_redraw()

# Build low jumpers in carrier coordinates so their paths rotate with the board.
func jumper_path(w: Dictionary) -> PackedVector3Array:
    if w.route!=3 or not parts.same_board(w.a,w.b):
        return PackedVector3Array()
    var id: int = parts.sockets[w.a].owner
    var body: Node3D = models[id].body
    var a: Vector2 = parts.sockets[w.a].offset
    var b: Vector2 = parts.sockets[w.b].offset
    var blocks := []
    if parts.board_mount and parts.board_mount[0]==id:
        var center: Vector3 = body.transform.affine_inverse()*lab.board.position
        blocks.append(Rect2(center.x-28.5,center.z-11.4,62.8,22.8))
    for p in parts.items.values():
        if p.mounted and parts.sockets[p.mounted[0]].owner==id:
            var local: Vector3 = body.transform.affine_inverse()*models[p.id].body.position
            blocks.append(parts.bounds(p.kind,Vector2(local.x,local.z),p.turns+parts.items[id].turns))
    var path := _clear_path(a,b,blocks,parts.catalog[parts.items[id].kind].size,w.radius)
    if path.is_empty():
        return PackedVector3Array()
    var points := PackedVector3Array([endpoint(w.a)])
    for p in path:
        points.append(body.transform*Vector3(p.x,1.7+w.radius+0.25*(w.net%3),p.y))
    points.append(endpoint(w.b))
    return points

func _clear_path(a: Vector2,b: Vector2,blocks: Array,size: Vector2,radius: float) -> Array:
    var xs := [a.x] if a.x==b.x else [a.x,b.x]
    var ys := [a.y] if a.y==b.y else [a.y,b.y]
    for i in blocks.size():
        var rect: Rect2 = blocks[i].grow(radius)
        blocks[i] = rect
        if rect.has_point(a) or rect.has_point(b):
            return []
        for x in [rect.position.x-0.2,rect.end.x+0.2]:
            if absf(x)<size.x/2 and x not in xs:
                xs.append(x)
        for y in [rect.position.y-0.2,rect.end.y+0.2]:
            if absf(y)<size.y/2 and y not in ys:
                ys.append(y)
    # Rectilinear visibility graph. Each edge is horizontal or vertical.
    var graph := AStar2D.new()
    var last := {}
    var start := -1
    var end := -1
    xs.sort()
    ys.sort()
    for x in xs:
        var previous := -1
        for y in ys:
            var point := Vector2(x,y)
            if blocks.any(func(rect): return rect.has_point(point)):
                continue
            var id := graph.get_point_count()
            graph.add_point(id,point)
            if point==a:
                start = id
            if point==b:
                end = id
            for other in [previous,last.get(y,-1)]:
                if other<0:
                    continue
                var q: Vector2 = graph.get_point_position(other)
                if not blocks.any(func(rect): return rect.intersects(Rect2(point,q-point).abs(),true)):
                    graph.connect_points(id,other)
            previous = id
            last[y] = id
    if start<0 or end<0:
        return []
    var result := []
    for point in graph.get_point_path(start,end):
        if result.size()>1 and is_zero_approx((point-Vector2(result[-1])).cross(result[-1]-result[-2])):
            result.pop_back()
        result.append(point)
    return result

func route(w: Dictionary) -> PackedVector3Array:
    var jumper := jumper_path(w)
    if not jumper.is_empty():
        return jumper
    var a := endpoint(w.a)
    var b := endpoint(w.b)
    # Connector risers clear the component envelopes before any horizontal travel.
    var height := 9.5+float(w.net%5)*0.75
    var u := Vector3(a.x,height,a.z)
    var v := Vector3(b.x,height,b.z)
    var mid := (u+v)/2+Vector3(w.bend.x,0,w.bend.y)
    var path := PackedVector3Array([a,u])
    if w.route==0:
        # Quadratic through the draggable midpoint, with a soft arch.
        var ctrl := mid*2-(u+v)/2+Vector3.UP*6
        for i in range(1,24):
            var t := i/24.0
            path.append(u.lerp(ctrl,t).lerp(ctrl.lerp(v,t),t))
    elif w.route==2:
        path.append(Vector3(mid.x,height,u.z))
        path.append(mid)
        path.append(Vector3(v.x,height,mid.z))
    elif not w.bend.is_zero_approx():
        path.append(mid)
    path.append(v)
    path.append(b)
    var clean := PackedVector3Array()
    for point in path:
        if clean.is_empty() or clean[-1].distance_squared_to(point)>0.0001:
            clean.append(point)
    return clean

func handle_point(w: Dictionary) -> Vector3:
    if w.route==3 and cables.has(w.id) and cables[w.id].has("path"):
        var path: PackedVector3Array = cables[w.id].path
        return (path[path.size()/2]+path[(path.size()-1)/2])/2
    var pos := (endpoint(w.a)+endpoint(w.b))/2
    pos.y = 9.5+float(w.net%5)*0.75+(3 if w.route==0 else 0)
    return pos+Vector3(w.bend.x,0,w.bend.y)

func plug(parent: Node3D) -> Node3D:
    var joint := Node3D.new()
    parent.add_child(joint)
    container = joint
    _ring(Vector3.UP*0.5,0.54,1,"e7bb70")
    _box(Vector3.UP*1.7,Vector3(1.55,2.2,1.55),"1b2231")
    _ring(Vector3.UP*3,0.61,0.6,"455365")
    return joint

func refresh() -> void:
    if not desk or desk.restoring:
        return
    if not moving and not moving_board and not bending:
        desk.edited()
    wires.clear()
    for id in cables.keys():
        if not desk.leads.has(id):
            cables[id].node.queue_free()
            cables.erase(id)
    if not desk.leads.has(selected_wire):
        selected_wire = -1
    if selected_wire>=0:
        focused = desk.leads[selected_wire].a
    if focused>=40 and not parts.sockets.has(focused):
        focused = -1
    if focused<0:
        isolate = false
    var net: int = circuit.net_id(focused) if focused>=0 else -1
    for w in desk.leads.values():
        if not cables.has(w.id):
            var node := _wire(Color(w.color))
            cables[w.id] = {"node":node,"start":plug(node),"end":plug(node),"signature":[]}
        var cable: Dictionary = cables[w.id]
        var node: MeshInstance3D = cable.node
        var a := endpoint(w.a)
        var b := endpoint(w.b)
        var sig := [w.a,w.b,a,b,w.route,w.radius,w.bend,w.net]
        if w.route==3:
            sig.append(layout_revision)
        if cable.signature!=sig:
            cable.signature = sig
            cable.path = route(w)
            var low: bool = w.route==3 and cable.path[1].y<0
            cable.start.visible = not low
            cable.end.visible = not low
            cable.start.position = a
            cable.end.position = b
            _lead(node,a,b,0,cable.path,w.radius)
            geometry_updates += 1
        var mat: StandardMaterial3D = node.material_override
        mat.albedo_color = Color(w.color).darkened(0.62 if net>=0 and net!=w.net else 0)
        mat.emission_enabled = net==w.net
        mat.emission = Color(w.color)
        mat.emission_energy_multiplier = 1.4 if selected_wire==w.id else 0.55
        node.visible = not w.hidden and (not isolate or net==w.net)
        for t in [w.a,w.b]:
            if t>=40:
                wires[t] = node
    _redraw()
    wire_changed.emit()

func pick_wire(pos: Vector2) -> int:
    var best := 36.0
    var hit := -1
    for id in cables:
        if not cables[id].node.visible:
            continue
        var path: PackedVector3Array = cables[id].path
        var a: Vector2 = lab._project(path[0])
        for i in range(1,path.size()):
            var b: Vector2 = lab._project(path[i])
            var distance := pos.distance_squared_to(Geometry2D.get_closest_point_to_segment(pos,a,b))
            if distance<best:
                best = distance
                hit = id
            a = b
    return hit

func focus_wire(id: int, terminal := -1) -> void:
    selected_wire = id
    focused = desk.leads[id].a if desk.leads.has(id) else terminal
    selected.clear()
    replacing = -1
    refresh()
    selection_changed.emit()

func locate(t: int) -> void:
    var net: int = circuit.net_id(t)
    if desk.groups.has(net):
        for id in desk.groups[net].ids:
            desk.leads[id].hidden = false
    lab.reset(true)
    lab.pan += lab.size/2-screen(t)
    lab.update_camera()
    focus_wire(-1,t)

func cut_selected() -> void:
    if desk.host.active:
        _result(ERRORS.locked)
        return
    circuit.cut(selected_wire)
    focus_wire(-1)

func describe(id: int) -> String:
    var w: Dictionary = desk.leads[id]
    return "%s  ·  %s ↔ %s  ·  %s  ·  %s"%[w.title,desk.endpoint_name(w.a),desk.endpoint_name(w.b),desk.net_name(w.net),desk.signal_name(w.a)]

func _oled(model: Dictionary, id: int) -> void:
    var bus: Dictionary = desk.host.ui.analyzer.bus
    var on: bool = desk.host.active and desk.displays.has(id) and bus.get("enabled",false)
    var revision: int = bus.revision if on else 0
    if revision==model.value:
        return
    model.value = revision
    if not on:
        model.panel.albedo_texture = null
        model.panel.albedo_color = Color("071425")
    else:
        var bitmap := Image.create(128,64,false,Image.FORMAT_RGB8)
        bitmap.fill(Color("071425"))
        var bytes: PackedByteArray = bus.pixels
        for i in bytes.size():
            for bit in 8:
                if bytes[i]&(1<<bit):
                    bitmap.set_pixel(i%128,(i>>7)*8+bit,Color("62eeff"))
        model.panel.albedo_color = Color.WHITE
        if model.panel.albedo_texture:
            model.panel.albedo_texture.update(bitmap)
        else:
            model.panel.albedo_texture = ImageTexture.create_from_image(bitmap)
    _redraw()

func _process(_delta: float) -> void:
    if not visible:
        return
    for id in models:
        var model: Dictionary = models[id]
        var p: Dictionary = parts.items[id]
        if model.bits != p.bits:
            model.bits = p.bits
            if p.kind=="pot":
                var a := deg_to_rad(135-p.bits*2.7)
                model.pointer.position = Vector3(-sin(a)*2,5.5,1.6-cos(a)*2)
                model.pointer.rotation.y = a
            if p.kind=="dmm":
                model.dial.rotation.y = deg_to_rad(45-p.bits*45)
            for i in model.controls.size():
                var control: MeshInstance3D = model.controls[i]
                var on := bool(p.bits & (1<<i))
                if p.kind=="keypad":
                    control.position.y = 1.25 if on else 1.8
                    control.material_override.albedo_color = Color("14ba97" if on else ("a45631" if i%4==3 or i in [12,14] else "315477"))
                    continue
                if p.kind=="button":
                    control.position.y = 1.85 if on else 2.6
                else:
                    control.position.z = -0.5 if on else 2.5
                control.material_override.albedo_color = Color("5cb5a5") if on else p.tint
            _redraw()
        if p.kind=="oled":
            _oled(model,id)
            continue
        if p.kind=="dmm":
            var text: String = parts.reading(p) if desk.host.active else "OFF"
            if model.display.text!=text:
                model.display.text = text
                _redraw()
            continue
        var value: int = parts.state(id)
        if p.kind=="led" and desk.host.active and circuit.level(p.first+1)==0:
            var pin: int = parts.gpio(p.first)
            if pin>=0 and parts.meter.channels[pin].valid(parts.meter.now) and parts.meter.channels[pin].period<=20000:
                value = 1000+roundi(parts.brightness(p.first)*1000)
        if p.kind=="servo":
            var now: int = parts.meter.now
            if value>=0 and model.angle!=value and now>model.us:
                var delta_us := maxi(now-model.us,0)
                model.angle = move_toward(model.angle,value,delta_us*0.00036)
                model.arm.rotation.y = deg_to_rad(model.angle-180.0)
                _redraw()
            model.us = now
        if model.value == value:
            continue
        model.value = value
        if p.kind=="servo":
            _redraw()
            continue
        if model.has("segments"):
            for i in model.segments.size():
                var lit := bool(value & (1<<i))
                model.segments[i].albedo_color = p.tint if lit else Color("361c1d")
                model.segments[i].emission_energy_multiplier = 2.2 if lit else 0
            _redraw()
            continue
        if not model.lens:
            continue
        var tint: Color = parts.items[id].tint
        if p.kind=="rgb":
            var mixed := Color.hex((value<<8)|255)
            model.lens.albedo_color = mixed if value else Color("394354")
            model.lens.emission = mixed
            model.lens.emission_energy_multiplier = 0.85
            _redraw()
            continue
        var intensity := (value-1000)/1000.0 if value>=1000 else float(value==1)
        model.lens.albedo_color = Color.RED if value==-2 else tint.darkened(0.64*(1-intensity))
        model.lens.emission = tint
        model.lens.emission_energy_multiplier = 3.0*intensity
        _redraw()
    if hovered>=0 and desk.host.active:
        lab.overlay.queue_redraw()
    if expires and Time.get_ticks_msec() >= expires:
        expires = 0
        message = ""
        lab.overlay.queue_redraw()

func cancel() -> void:
    knob = -1
    replacing = -1
    if bending and desk.leads.has(selected_wire):
        desk.leads[selected_wire].bend = old_bend
        refresh()
    bending = false
    if moving:
        moving = false
        sync()
    if moving_board:
        moving_board = false
        lab.sync_board()
        refresh()
    ghost = Vector2.INF
    placing = ""
    circuit.cancel_drag()
    target = -1
    preview.hide()
    message = ""
    _redraw()

func _result(text: String) -> void:
    cancel()
    message = text
    expires = Time.get_ticks_msec()+2200
    refresh()

func clear() -> void:
    if desk.host.active:
        _result(ERRORS.locked)
        return
    circuit.clear_links()
    _result("已清空接线")

func example() -> void:
    if desk.host.active:
        _result(ERRORS.locked)
        return
    var ids: Array = parts.defaults()
    if ids.has(-1):
        _result("没有足够空间添加示范元件")
        return
    circuit.clear_links()
    var led: Array = parts.items[ids[0]].pins
    for pair in [[37,led[0]],[21,led[1]],[21,parts.items[ids[1]].first]]:
        circuit.begin_drag(pair[0])
        circuit.drop_on(pair[1])
    _result("PC13 低电平点亮  ·  运行闪灯固件观察")

func world(pos: Vector2, height := FLOOR) -> Vector2:
    var pixel: Vector2 = pos*Vector2(lab.view.size)/lab.size
    var point = Plane(Vector3.UP,height).intersects_ray(lab.camera.project_ray_origin(pixel),lab.camera.project_ray_normal(pixel))
    return Vector2(point.x,point.z) if point != null else Vector2.INF

func select(ids: Array) -> void:
    if focused>=0:
        focus_wire(-1)
    selected = ids.duplicate()
    selection_changed.emit()
    _redraw()

func insert(kind: String, pos: Vector2, auto_place := false) -> void:
    if desk.host.active:
        _result(ERRORS.locked)
        return
    var id: int = parts.add(kind,pos,0,auto_place)
    if id >= 0:
        select([id])
        if parts.is_board(kind) and auto_place:
            lab.frame_board(id)
            _result("拖动开发板中央到面包板沟槽，绿色表示可插入" if parts.catalog[kind].columns>=20 else "迷你板适合小模块，开发板需要至少 20 列")
    else:
        _result(parts.placement_error if parts.placement_error else "空间不足，请换一个位置")

func place_at(kind: String, cursor: Vector2) -> bool:
    placing = kind
    ghost = world(cursor,FLOOR+2.7)
    var plan: Dictionary = parts.can_place(kind,ghost,0)
    valid = not plan.is_empty()
    if valid:
        ghost = plan.pos
    _redraw()
    return valid

func command(action: String) -> void:
    cancel()
    if action=="delete" and selected_wire>=0:
        cut_selected()
        return
    if desk.host.active and action!="escape":
        _result(ERRORS.locked)
        return
    if action == "escape":
        select([])
    elif action == "delete":
        parts.remove(selected.duplicate())
    elif action == "rotate":
        if not parts.transform_group(selected,Vector2.ZERO,true):
            _result(parts.placement_error if parts.placement_error else "旋转空间不足")
    elif action == "copy":
        var copies := []
        for id in selected.duplicate():
            var p: Dictionary = parts.items[id]
            var copy: int = parts.add(p.kind,p.pos+Vector2(15,0),p.turns)
            if copy >= 0:
                parts.items[copy].merge({"pull":p.pull,"bounce":p.bounce,"bits":p.bits},true)
                parts.properties(copy,p.title,p.tint)
                copies.append(copy)
        select(copies)

func _turn(p: Dictionary, point: Vector2) -> void:
    var local := (point-Vector2(p.pos)).rotated(p.turns*PI/2)
    desk.adjust(p.id,roundi(50+local.x*6.25))

func _probe(t: int) -> void:
    var library = desk.host.ui.library
    if not library.column.visible:
        library._toggle()
    library.show_network(true)
    focus_wire(-1,t)

func handle(event: InputEvent) -> bool:
    if desk.interactive and not desk.host.ui.library.network.visible:
        if event is InputEventMouseMotion and knob>=0 and bool(event.button_mask&1) and parts.items.has(knob):
            _turn(parts.items[knob],world(event.position,FLOOR+3.5+(4 if parts.items[knob].mounted else 0)))
            return true
        if event is InputEventMouseButton and event.button_index==1:
            if not event.pressed:
                knob = -1
                capture_left = false
                desk.release(-1)
                return true
            var point := world(event.position,FLOOR+3.5)
            for p in parts.items.values():
                if parts.is_board(p.kind):
                    continue
                point = world(event.position,FLOOR+3.5+(4 if p.mounted else 0))
                if not parts.bounds(p.kind,p.pos,p.turns).has_point(point):
                    continue
                capture_left = true
                if p.kind=="sht":
                    var point_local := (point-Vector2(p.pos)).rotated(p.turns*PI/2)
                    var step := -1 if point_local.x<0 else 1
                    desk.climate(p.id,p.bits/101-40+(step if point_local.y<0 else 0),p.bits%101+(step if point_local.y>=0 else 0))
                elif p.kind=="pot":
                    knob = p.id
                    _turn(p,point)
                elif p.kind=="dmm":
                    desk.adjust(p.id,(p.bits+1)%3)
                elif desk.input_part(p):
                    var local := (point-Vector2(p.pos)).rotated(p.turns*PI/2)
                    if not desk.host.active or desk.host.debug_paused:
                        _result("按 F5 启动或继续后操作元件")
                    elif p.kind=="keypad":
                        var cell := Vector2i(((local+Vector2(14,12))/7.0).floor())
                        if Rect2i(0,0,4,4).has_point(cell):
                            desk.actuate(p.id,cell.y*4+cell.x,-1)
                    else:
                        desk.actuate(p.id,int(p.kind=="dip" and local.x>0),-1)
                return true
        return capture_left and event is InputEventMouseMotion and bool(event.button_mask & 1)
    if event is InputEventMouseButton and event.button_index==1:
        if event.pressed:
            capture_left = false
        elif capture_left:
            capture_left = false
            if not moving and not moving_board and circuit.origin()<0:
                return true
    if event is InputEventMouseMotion and capture_left and not moving and not moving_board and circuit.origin()<0:
        return true
    if moving_board:
        if event is InputEventMouseMotion:
            delta = world(event.position)-board_anchor
            valid = parts.move_board(board_delta+delta,false)
            if valid:
                lab.display_board(parts.board_preview.pos,parts.board_preview.turns)
            refresh()
        elif event is InputEventMouseButton and event.button_index==1 and not event.pressed:
            moving_board = false
            if valid and not delta.is_zero_approx() and Rect2(Vector2.ZERO,lab.size).has_point(event.position) and parts.move_board(board_delta+delta,true):
                desk.record()
            else:
                lab.sync_board()
                _result(parts.placement_error if not valid else "")
        return true
    if bending:
        if event is InputEventMouseMotion:
            var w: Dictionary = desk.leads[selected_wire]
            var mid := (endpoint(w.a)+endpoint(w.b))/2
            w.bend = (world(event.position,handle_point(w).y)-Vector2(mid.x,mid.z)).limit_length(180)
            refresh()
        if event is InputEventMouseButton and not event.pressed:
            bending = false
            desk.record()
            wire_changed.emit()
        return true
    if moving:
        if event is InputEventMouseMotion:
            delta = world(event.position)-anchor
            if selected.any(func(id): return parts.is_board(parts.items[id].kind)):
                delta = delta.snapped(GRID)
            valid = parts.transform_group(selected,delta,false,false)
            if valid:
                if parts.board_mount and parts.board_mount[0] in selected:
                    lab.display_board(parts.board_preview.pos,parts.board_preview.turns)
                for id in parts.preview_moves:
                    var plan: Dictionary = parts.preview_moves[id]
                    models[id].legs.visible = not plan.mounted.is_empty()
                    models[id].body.position = Vector3(plan.pos.x,FLOOR+1.5+(4 if plan.mounted else 0),plan.pos.y)
                refresh()
            _redraw()
        elif event is InputEventMouseButton and event.button_index==1 and not event.pressed:
            moving = false
            if valid and not delta.is_zero_approx() and Rect2(Vector2.ZERO,lab.size).has_point(event.position):
                if not parts.transform_group(selected,delta):
                    sync()
            else:
                sync()
        return true
    if placing and event is InputEventMouseMotion and not event.button_mask:
        place_at(placing,event.position)
        return true
    if placing and event is InputEventMouseButton and event.button_index==1:
        capture_left = event.pressed
        if event.pressed and place_at(placing,event.position):
            insert(placing,ghost)
            ghost = Vector2.INF
            valid = false
        return true
    var origin: int = circuit.origin()
    if event is InputEventMouseButton:
        var id := pick(event.position)
        if event.button_index == MOUSE_BUTTON_RIGHT and event.pressed:
            if origin >= 0:
                cancel()
                return true
            if wires.has(id):
                if desk.host.active:
                    _result(ERRORS.locked)
                    return true
                circuit.unplug(id)
                _result("已断开端子")
                return true
        if event.button_index == MOUSE_BUTTON_LEFT:
            if event.pressed and replacing>=0:
                if id>=0 and desk.leads.has(selected_wire):
                    var w: Dictionary = desk.leads[selected_wire]
                    var result: String = circuit.reconnect(w.id,id if replacing==0 else w.a,id if replacing==1 else w.b)
                    _result(ERRORS[result])
                else:
                    cancel()
                return true
            if event.pressed and selected_wire>=0 and desk.leads[selected_wire].route!=3 and lab._project(handle_point(desk.leads[selected_wire])).distance_to(event.position)<9:
                bending = true
                old_bend = desk.leads[selected_wire].bend
                return true
            if event.pressed and id >= 0:
                if desk.host.active:
                    _probe(id)
                    return true
                branch = event.shift_pressed
                capture_left = true
                circuit.begin_drag(id)
                message = ""
                lab.overlay.queue_redraw()
                return true
            if event.pressed:
                var hit := pick_wire(event.position)
                if hit>=0:
                    focus_wire(hit)
                    desk.host.ui.library.show_network(true)
                    capture_left = true
                    return true
                if parts.board_rect().has_point(world(event.position,0)):
                    if not desk.host.active:
                        select([])
                        capture_left = true
                        board_anchor = world(event.position)
                        board_delta = parts.board_offset
                        moving_board = true
                        valid = true
                        delta = Vector2.ZERO
                    return true
                var point := world(event.position,FLOOR+1.5)
                var ordered: Array = parts.items.values()
                ordered.sort_custom(func(a,b): return not parts.is_board(a.kind) and parts.is_board(b.kind))
                for p in ordered:
                    point = world(event.position,models[p.id].body.position.y)
                    if not parts.bounds(p.kind,p.pos,p.turns).has_point(point):
                        continue
                    capture_left = true
                    if event.shift_pressed or event.ctrl_pressed:
                        var ids := selected.duplicate()
                        if ids.has(p.id):
                            ids.erase(p.id)
                        else:
                            ids.append(p.id)
                        select(ids)
                        return true
                    if not selected.has(p.id):
                        select([p.id])
                    if desk.host.active:
                        return true
                    parts.preview_holes = []
                    anchor = world(event.position)
                    delta = Vector2.ZERO
                    valid = true
                    moving = true
                    return true
                select([])
            if not event.pressed and origin >= 0:
                if id==origin and not branch:
                    _probe(id)
                    return true
                var result: String = circuit.connect_wire(origin,id,0) if branch and id>=0 else circuit.drop_on(id)
                _result(ERRORS[result])
                return true
    if event is InputEventMouseMotion:
        var cursor: Vector2 = event.position
        target = pick(cursor)
        hovered = pick_wire(cursor) if origin<0 and target<0 else -1
        lab.overlay.queue_redraw()
        if origin >= 0:
            var pixel: Vector2 = cursor*Vector2(lab.view.size)/lab.size
            var point = Plane(Vector3.UP,1).intersects_ray(lab.camera.project_ray_origin(pixel),lab.camera.project_ray_normal(pixel))
            if target >= 0:
                point = endpoint(target)
            if point != null:
                _lead(preview,endpoint(origin),point,10)
            var valid: bool = target<0 or branch or circuit.check_target(target)=="ok"
            preview.material_override.albedo_color = Color("57b9a9") if valid else Color("d87171")
            _redraw()
            return true
    return origin >= 0

func _label(text: String, pos: Vector2, color: Color) -> void:
    if not Rect2(Vector2.ZERO,lab.size).has_point(pos):
        return
    var font: Font = lab.get_theme_default_font()
    var width := font.get_string_size(text,HORIZONTAL_ALIGNMENT_LEFT,-1,13).x
    var p := Vector2(clampf(pos.x-width/2,8,lab.size.x-width-8),pos.y)
    lab.overlay.draw_rect(Rect2(p-Vector2(5,15),Vector2(width+10,22)),Color("111316eb"))
    lab.overlay.draw_string(font,p,text,HORIZONTAL_ALIGNMENT_LEFT,-1,13,color)

func _outline(box: Rect2, color: Color) -> void:
    var points := PackedVector2Array()
    for v in [box.position,Vector2(box.end.x,box.position.y),box.end,Vector2(box.position.x,box.end.y),box.position]:
        points.append(lab._project(Vector3(v.x,FLOOR,v.y)))
    lab.overlay.draw_polyline(points,color,2,true)

func draw() -> void:
    var origin: int = circuit.origin()
    if moving_board and not delta.is_zero_approx():
        var pose: Dictionary = parts.board_preview
        var tint := Color.AQUAMARINE if valid else Color.SALMON
        _outline(parts.board_box(pose.pos,pose.turns),tint)
        for hole in pose.holes:
            lab.overlay.draw_circle(screen(hole),4,tint,false,2,true)
        _label(("插入双排 40 针" if pose.holes else "移至工作台") if valid else parts.placement_error,lab.size/2-Vector2(0,90),tint)
    if placing and ghost.is_finite():
        _outline(parts.bounds(placing,ghost,0),Color.AQUAMARINE if valid else Color.SALMON)
        _label(parts.catalog[placing].title,lab._project(Vector3(ghost.x,FLOOR,ghost.y))+Vector2(0,34),Color.WHITE)
    if (moving and not delta.is_zero_approx()) or (placing and ghost.is_finite()):
        for hole in parts.preview_holes:
            lab.overlay.draw_circle(screen(hole),6,Color.AQUAMARINE if valid else Color.SALMON,false,2,true)
        if not valid and parts.placement_error:
            _label(parts.placement_error,lab.size/2-Vector2(0,55),Color.SALMON)
    var focus := ghost
    for p in parts.items.values():
        var model: Dictionary = models[p.id]
        if selected.has(p.id):
            var pos: Vector2 = p.pos + (delta if moving else Vector2.ZERO)
            if moving and valid and parts.preview_moves.has(p.id):
                pos = parts.preview_moves[p.id].pos
            _outline(parts.bounds(p.kind,pos,p.turns),Color.SALMON if moving and not valid else Color.AQUAMARINE)
            if moving:
                focus = pos
        if parts.is_board(p.kind):
            var hit: int = target if target>=0 else circuit.origin()
            if hit in p.pins:
                var group: int = circuit.breadboard_strip(hit-p.first,p.pins.size())
                for hole in p.pins:
                    if circuit.breadboard_strip(hole-p.first,p.pins.size())==group:
                        lab.overlay.draw_circle(screen(hole),5,Color("0a9e91"),false,2,true)

            continue
        var value: int = parts.state(p.id)
        var status := "ON" if p.bits else "OFF"
        if p.kind=="junction":
            status = desk.net_name(circuit.net_id(p.first))
        if p.kind=="dip":
            status = "%d · %d"%[p.bits&1,(p.bits>>1)&1]
        if p.kind=="button" and p.key and not p.title.ends_with(" "+String.chr(p.key)):
            status += " ["+String.chr(p.key)+"]"
        if p.kind=="led":
            status = "亮" if value==1 else "灭"
            if model.value>=1000:
                status = "%.1f%%"%((model.value-1000)*0.1)
        elif p.kind=="dmm":
            status = model.display.text
        elif p.kind=="pot":
            status = "%d%%"%p.bits
            if desk.host.active and desk.host.fw_path.get_file().get_basename()=="adc_dimmer":
                status += " · ADC %d"%desk.host.ui.registers.get("ADC1_DR",0)
        elif p.kind=="servo":
            status = ("目标 %d°"%value if value>=0 else ("无供电" if value==-2 else "无脉冲"))
        elif p.kind=="rgb":
            status = "#%06X"%value
        elif p.kind=="quad":
            status = parts.ScanDisplay.caption(value)
        elif p.kind=="sht":
            status = "%d°C  %d%%"%[p.bits/101-40,p.bits%101]
        elif p.kind=="oled":
            status = "SPI" if model.value>0 else "待机"
        elif p.kind=="keypad":
            status = ""
            for key in 16:
                if p.bits&(1<<key):
                    status += parts.KEYS[key]
            if not status:
                status = "松开"
        elif p.kind=="digit":
            var number := [63,6,91,79,102,109,125,7,127,111].find(value)
            status = str(number) if number>=0 else ("灭" if not value else "自定义")
        elif p.kind=="probe":
            status = "未接" if circuit.source(p.first)<0 else ("高" if value==1 else ("低" if value==0 else ("冲突" if value==-2 else "Z")))
        var center: Vector2 = lab._project(model.body.position)
        if p.mounted and p.id not in selected and target not in p.pins and not desk.interactive:
            continue
        var dense: bool = parts.items.size()>6 and lab.size.y/lab.camera.size<8
        if not dense:
            var caption: String = p.title.left(8)+" · "+status if desk.interactive else "%s #%d · %s"%[p.title.left(8),p.id,status]
            var depth := 8.5 if p.kind=="servo" else float(parts.bounds(p.kind,p.pos,p.turns).size.y)/2+0.4
            var side := -1 if p.kind in ["quad","sht"] else 1
            _label(caption,center+Vector2(0,side*(lab.size.y/lab.camera.size*depth+12)),Color.WHITE)
        else:
            var badge := "#%d"%p.id
            if p.kind!="led":
                badge += " "+status
            _label(badge,center+Vector2(0,lab.size.y/lab.camera.size*4.6),Color("d3a24b") if value==-2 and p.kind=="probe" else Color.WHITE)
        for pin in p.pins:
            if not parts.sockets[pin].active:
                continue
            var point := screen(pin)
            lab.overlay.draw_circle(point,clampf(lab.size.y/lab.camera.size*1.45,4,10),_color(pin),false,1.6,true)
            if not dense and (parts.items.size()<6 or p.id in selected):
                var pad: int = circuit.source(pin)
                var text: String = parts.sockets[pin].label
                if pad>=0:
                    var label := Board.pin_description(pad).get_slice("   ",0)
                    text = label if desk.interactive or desk.host.ui.library.network.visible else text+" "+label
                if p.kind in ["digit","rgb","servo","keypad","quad","pot","dmm","sht","oled"]:
                    var middle := (screen(p.first)+screen(p.pins[-1]))*0.5
                    var distance := 23 if p.kind not in ["quad","keypad","oled","sht"] or (pin-p.first)%2==0 else 39
                    _label(parts.sockets[pin].label,point+(middle-center).normalized()*distance+Vector2(0,4),Color.WHITE)
                else:
                    _label(text,point+(point-center).normalized()*18+Vector2(0,4),_color(pin))
    if focus.is_finite():
        for p in parts.items.values():
            if moving and p.id in selected:
                continue
            if p.pos.x==focus.x or p.pos.y==focus.y:
                lab.overlay.draw_dashed_line(lab._project(Vector3(focus.x,FLOOR,focus.y)),lab._project(Vector3(p.pos.x,FLOOR,p.pos.y)),Color("5cb5a5"),1,5)
    if target >= 0:
        var p := screen(target)
        var tint := Color("5cb5a5")
        var text: String = desk.endpoint_name(target)
        if origin >= 0 and target != origin:
            var code: String = "ok" if branch else circuit.check_target(target)
            if code != "ok":
                text = ERRORS[code]
                tint = Color("cf6969")
        lab.overlay.draw_circle(p,12,tint,false,2,true)
        _label(text,p+Vector2(0,-33),tint)
    if guide_holes.size()==2:
        for i in 2:
            var t: int = guide_holes[i]
            if not parts.sockets.has(t):
                continue
            var point := screen(t)
            var tint := Color("e0a64b") if i==0 else Color("4cb8a8")
            lab.overlay.draw_circle(point,8,Color("14191f"),false,5,true)
            lab.overlay.draw_circle(point,8,tint,false,3,true)
            _label(("起点 " if i==0 else "终点 ")+parts.sockets[t].label,point+Vector2(0,32 if i==0 else -24),tint)
    elif focused>=0:
        for t in circuit.members(focused):
            lab.overlay.draw_circle(screen(t),11,Color("5cb5a5"),false,2,true)
    if selected_wire>=0 and cables[selected_wire].node.visible and desk.leads[selected_wire].route!=3:
        var handle: Vector2 = lab._project(handle_point(desk.leads[selected_wire]))
        lab.overlay.draw_circle(handle,7,Color("0c0d0f"))
        lab.overlay.draw_circle(handle,7,Color.WHITE,false,2,true)
    if desk.leads.has(hovered) and not message and cables[hovered].node.visible:
        _label(describe(hovered),Vector2(lab.size.x/2,92),Color("c8dad6"))
    if message:
        _label(message,Vector2(lab.size.x/2,92),Color("d49f54"))
