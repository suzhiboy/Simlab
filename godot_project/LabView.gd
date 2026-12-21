extends Control

signal zoom_changed
signal pin_hovered(description: String)

const Board := preload("res://Board.gd")
const HOME := Vector2(-0.46,0.91)
const TAGS := [
    [Board.TX, "PA9   ·   串口 TX", Vector2(-0.12,-0.22), "USART1 发送端。需配置为复用输出并使能发送。"],
    [Board.CHIP+Vector3(0,0,3.8), "STM32F103", Vector2(0.07,0.31), "主控芯片。示例固件在 Cortex-M3 仿真内核中执行。"],
    [Board.LED+Vector3(1.55,0,0), "PC13   ·   板载灯", Vector2(0.10,-0.26), "板载 LED 低电平点亮。运行示例后，对照右侧波形观察。"]
]
var circuit: RefCounted
var parts := preload("res://Parts.gd").new()
var wiring: Node3D
var editing := false
var original_view := {}

func setup_circuit() -> void:
    circuit = preload("res://WiringCircuit.cs").new()
    circuit.configure(Board.pad_map())
    parts.setup(circuit,Board.pad_map().size())
    if not board:
        parts.changed.connect(sync_board)
    if board:
        wiring = preload("res://WiringView.gd").new()
        view.add_child(wiring)
        wiring.build(self,circuit)
        wiring.hide()
        get_window().focus_exited.connect(cancel_drag)

func power(enabled: bool) -> void:
    if circuit:
        circuit.power(enabled)

func drive(pin: int, level: int) -> void:
    if circuit:
        circuit.drive(pin,level)

func cancel_drag() -> void:
    if editing and wiring:
        wiring.cancel()

func set_editing(enabled: bool) -> void:
    if not wiring or enabled == editing:
        return
    if enabled:
        original_view = {"angles":angles,"pan":pan,"zoom":zoom}
        angles = Vector2(0,1.21)
        pan = Vector2.ZERO
        zoom = 1
    else:
        cancel_drag()
        angles = original_view.angles
        pan = original_view.pan
        zoom = original_view.zoom
    editing = enabled
    wiring.visible = enabled
    _hover(-1)
    update_camera()

var view := SubViewport.new()
var camera := Camera3D.new()
var board: Board
var board_offset := Vector2.ZERO
var overlay := Control.new()
var angles := HOME
var zoom := 1.0
var pan := Vector2.ZERO
var annotated := true
var remapped := false
var show_pwm := false
var reserved_bottom := 54.0
var labels: Array[Label] = []
var hover := -1
var pads := PackedVector2Array()

func _ready() -> void:
    if DisplayServer.get_name() == "headless":
        view.free()
        camera.free()
        overlay.free()
        return
    var holder := TextureRect.new()
    holder.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
    holder.mouse_filter = MOUSE_FILTER_IGNORE
    add_child(holder)
    holder.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
    view.own_world_3d = true
    view.render_target_update_mode = SubViewport.UPDATE_ONCE
    view.msaa_3d = Viewport.MSAA_4X
    holder.add_child(view)
    holder.texture = view.get_texture()
    view.add_child(camera)
    camera.projection = Camera3D.PROJECTION_ORTHOGONAL
    camera.far = 350.0
    board = Board.new()
    view.add_child(board)
    board.position = Vector3(board_offset.x,0,board_offset.y)
    _studio()
    add_child(overlay)
    overlay.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
    overlay.mouse_filter = MOUSE_FILTER_IGNORE
    overlay.draw.connect(_draw_tags)
    for tag in TAGS:
        var label := Label.new()
        label.text = tag[1]
        label.tooltip_text = tag[3]
        label.mouse_filter = MOUSE_FILTER_PASS
        label.add_theme_font_size_override("font_size",12)
        var style := StyleBoxFlat.new()
        style.bg_color = Color("111316eb")
        style.border_color = Color("2e333c")
        style.set_border_width_all(1)
        style.set_corner_radius_all(4)
        style.set_content_margin_all(5)
        style.content_margin_left = 10
        style.content_margin_right = 10
        label.add_theme_color_override("font_color",Color("c8cdd3"))
        label.add_theme_stylebox_override("normal",style)
        labels.append(label)
        overlay.add_child(label)
    mouse_exited.connect(_hover.bind(-1))
    mouse_exited.connect(func():
        if editing:
            wiring.target = -1
            overlay.queue_redraw()
    )
    resized.connect(update_camera)
    update_camera.call_deferred()

func _studio() -> void:
    var env := Environment.new()
    env.background_mode = Environment.BG_COLOR
    env.background_color = Color("0c0d0f")
    env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
    env.ambient_light_color = Color("d8e1f0")
    env.ambient_light_energy = 0.44
    env.ssao_enabled = true
    env.ssao_radius = 2.4
    env.ssao_intensity = 3.2
    env.glow_enabled = true
    env.glow_bloom = 0.018
    camera.environment = env
    for spec in [[-52,-38,1.12,"fff4e8"],[-28,133,0.58,"a9c9f0"],[-25,45,0.28,"dce6f5"]]:
        var sun := DirectionalLight3D.new()
        sun.rotation_degrees = Vector3(spec[0],spec[1],0)
        sun.light_energy = spec[2]
        sun.light_color = Color(spec[3])
        if spec[0] == -52:
            sun.shadow_enabled = true
            sun.light_angular_distance = 6
            sun.directional_shadow_max_distance = 210
            sun.directional_shadow_mode = DirectionalLight3D.SHADOW_ORTHOGONAL
        view.add_child(sun)
    var floor_mesh := MeshInstance3D.new()
    var plane := PlaneMesh.new()
    plane.size = Vector2(2000,2000)
    floor_mesh.mesh = plane
    floor_mesh.position.y = -8.75
    var grid := ShaderMaterial.new()
    grid.shader = Shader.new()
    grid.shader.code = """
shader_type spatial;
render_mode specular_disabled;
varying vec2 pos;
void vertex() { pos = VERTEX.xz; }
void fragment() {
    vec2 p = pos/5.0;
    vec2 aa = max(fwidth(p),vec2(0.0001));
    vec2 d = abs(fract(p-0.5)-0.5)/aa;
    float line = 1.0-smoothstep(0.0,1.0,min(d.x,d.y));
    float dotmark = 1.0-smoothstep(0.4,1.5,length(d));
    float fade = 1.0-smoothstep(28.0,105.0,length(pos));
    float ao = smoothstep(0.32,1.32,length(pos/vec2(33.0,14.0)));
    ALBEDO = (vec3(0.0052,0.0055,0.0061)+fade*(vec3(0.0022,0.0024,0.0028)+vec3(0.0036,0.0039,0.0044)*(line*0.65+dotmark))) * (0.40+0.60*ao);
}"""
    floor_mesh.material_override = grid
    view.add_child(floor_mesh)

func frame_board(id: int) -> void:
    var carrier: Dictionary = parts.items[id]
    var rect: Rect2 = parts.bounds(carrier.kind,carrier.pos,carrier.turns).merge(parts.board_rect()).grow(6)
    angles = Vector2(0,1.5707)
    zoom = 1.0
    pan = Vector2.ZERO
    update_camera()
    zoom = clampf(camera.size/maxf(rect.size.y,rect.size.x*size.y/size.x),0.35,1.0)
    var center := rect.get_center()
    update_camera()
    pan = size/2-_project(Vector3(center.x,0,center.y))
    update_camera()

func reset(top := false) -> void:
    cancel_drag()
    if editing and parts.board_mount:
        frame_board(parts.board_mount[0])
        return
    angles = Vector2(0,1.5707) if top else (Vector2(0,1.21) if editing else HOME)
    zoom = 1.0
    pan = Vector2.ZERO
    update_camera()

func update_camera() -> void:
    if board == null or size.x <= 1 or size.y <= 1:
        return
    view.size = Vector2i((size * get_window().content_scale_factor).round())
    var yaw := angles.x
    var pitch := angles.y
    var direction := Vector3(sin(yaw)*cos(pitch),sin(pitch),cos(yaw)*cos(pitch))
    var center := _board_point(Vector3(1.8,-1,0))
    camera.size = maxf(75.0 if parts.board_turns%2 else 55.5,73.0*view.size.y/view.size.x)/zoom
    if editing:
        center = Vector3(0,0,7)
        camera.size = maxf(89,104.0*view.size.y/view.size.x)/zoom
        wiring.target = -1
    camera.position = center + direction*125
    camera.look_at(center,Vector3.UP)
    camera.position += (camera.basis.y*pan.y-camera.basis.x*pan.x)*camera.size/size.y
    view.render_target_update_mode = SubViewport.UPDATE_ONCE
    _hover(-1)
    pads.clear()
    for i in 40:
        pads.append(_project(_board_point(Board.pin_position(parts.slot(i)))))
    zoom_changed.emit()
    overlay.queue_redraw()

func set_board_offset(value: Vector2) -> void:
    parts.move_board(value,true)

func change_model(id: String) -> void:
    if parts.board_id==id:
        return
    parts.board_id = id
    if board:
        board.queue_free()
        board = Board.new()
        board.slots = parts.boards.entries[id].slots
        board.positions = parts.boards.entries[id].get("positions","")
        view.add_child(board)
        sync_board()

func sync_board() -> void:
    board_offset = parts.board_offset
    display_board(board_offset,parts.board_turns)

func display_board(pos: Vector2, turns: int) -> void:
    if board:
        board.position = Vector3(pos.x,0,pos.y)
        board.rotation.y = turns*PI/2
        update_camera()

func _board_point(local: Vector3) -> Vector3:
    return board.transform*local

func set_pwm(enabled: bool) -> void:
    show_pwm = enabled
    if board:
        labels[1].text = "PA0   ·   PWM" if enabled else TAGS[1][1]
        labels[1].tooltip_text = "TIM2 通道 1 的默认输出，按 F3 观察波形。" if enabled else TAGS[1][3]
        overlay.queue_redraw()

func set_tx_route(use_pb6: bool) -> void:
    remapped = use_pb6
    if board:
        labels[0].text = "PB6   ·   串口 TX" if remapped else TAGS[0][1]
        labels[0].tooltip_text = "USART1 发送端。需配置为复用输出并使能发送。"
        overlay.queue_redraw()

func set_led(on: bool) -> void:
    if board:
        board.set_led(on)
        view.render_target_update_mode = SubViewport.UPDATE_ONCE

func _project(pos: Vector3) -> Vector2:
    return camera.unproject_position(pos)*size/Vector2(view.size)

func _hover(index: int) -> void:
    if index == hover:
        return
    hover = index
    pin_hovered.emit(Board.pin_description(index) if index >= 0 else "")
    overlay.queue_redraw()

func _probe(pos: Vector2) -> void:
    var nearest := -1
    var radius := maxf(6.0,1.05*size.y/camera.size)
    for i in pads.size():
        var d := pads[i].distance_to(pos)
        if d < radius:
            radius = d
            nearest = i
    if pos.distance_to(_project(_board_point(Board.LED))) < 1.3*size.y/camera.size:
        nearest = 21
    _hover(nearest)

func _gui_input(event: InputEvent) -> void:
    if editing and get_viewport().gui_is_dragging():
        return
    if editing and wiring.handle(event):
        accept_event()
        return
    if event is InputEventMouseButton and event.pressed:
        if event.double_click and event.button_index == MOUSE_BUTTON_LEFT:
            reset()
        elif event.button_index in [MOUSE_BUTTON_WHEEL_UP,MOUSE_BUTTON_WHEEL_DOWN]:
            var old := zoom
            zoom = clampf(zoom * (1.12 if event.button_index == MOUSE_BUTTON_WHEEL_UP else 1/1.12),0.35 if editing else 0.65,3.2)
            var offset: Vector2 = event.position-size/2
            pan = offset + (pan-offset)*zoom/old
            update_camera()
    elif event is InputEventMouseMotion:
        if not event.button_mask:
            _probe(event.position)
        elif event.button_mask & MOUSE_BUTTON_MASK_LEFT:
            angles.x -= event.relative.x*0.008
            angles.y = clampf(angles.y+event.relative.y*0.007,0.22,1.5707)
            update_camera()
        elif event.button_mask & (MOUSE_BUTTON_MASK_MIDDLE | MOUSE_BUTTON_MASK_RIGHT):
            pan = (pan+event.relative).clamp(-size*zoom*1.8,size*zoom*1.8)
            update_camera()

func _draw_tags() -> void:
    if editing:
        for label in labels:
            label.hide()
        wiring.draw()
        return
    if hover >= 0:
        var points := [pads[hover]]
        if hover == 21:
            points.append(_project(_board_point(Board.LED)))
        for pos in points:
            overlay.draw_circle(pos,1.2*size.y/camera.size,Color("5cb5a5"),false,2.0,true)
    var used := []
    for i in labels.size():
        var label := labels[i]
        var point := _project(_board_point(Board.pin_position(parts.slot(13 if remapped else 5)) if i==0 else TAGS[i][0]))
        if i == 1 and show_pwm:
            point = _project(_board_point(Board.pin_position(parts.slot(24))))
        label.visible = annotated and point.y < size.y - reserved_bottom and Rect2(Vector2(14,16),size-Vector2(28,reserved_bottom+30)).has_point(point)
        if not label.visible:
            continue
        var delta: Vector2 = TAGS[i][2]*size
        if i != 1 and point.y > size.y*0.54:
            delta.y = absf(delta.y)
        var target := (point+delta-label.size/2).clamp(Vector2(14,16),size-label.size-Vector2(14,reserved_bottom))
        var rect := Rect2(target,label.size)
        if rect.grow(26).has_point(point) or used.any(func(other): return rect.grow(5).intersects(other)):
            label.visible = false
            continue
        used.append(rect)
        label.position = target.round()
        var end := rect.get_center()
        var elbow := Vector2(end.x, point.y+signf(end.y-point.y)*minf(absf(end.x-point.x),absf(end.y-point.y)*0.70))
        var color := Color("5cb5a5") if i == 2 else Color("6f7680")
        overlay.draw_polyline(PackedVector2Array([point,elbow,end]),Color(color,0.68),1.2,true)
        overlay.draw_circle(point,5,Color("0c0d0f"),true,-1,true)
        overlay.draw_circle(point,4.2,color,false,1.3,true)
        overlay.draw_circle(point,1.9,color,true,-1,true)

func _can_drop_data(at_position: Vector2, data: Variant) -> bool:
    return editing and not wiring.desk.host.active and not wiring.desk.interactive and data is String and parts.catalog.has(data) and wiring.place_at(data,at_position)

func _drop_data(at_position: Vector2, data: Variant) -> void:
    if _can_drop_data(at_position,data):
        wiring.insert(data,wiring.ghost)
        wiring.cancel()

func _notification(what: int) -> void:
    if what == NOTIFICATION_DRAG_END and editing:
        wiring.cancel()
