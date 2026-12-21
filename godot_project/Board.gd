extends Node3D

# Board dimensions in millimetres. Y = 0 is the solder mask surface.
const LED := Vector3(20.8, 1.4, 4.1)
const TX := Vector3(-11.43, 1.0, -10.16)
const CHIP := Vector3(0, 1.6, 0)
const Profile := preload("res://BoardProfile.gd")
const PIN_NAMES := Profile.PIN_NAMES
var positions := ""
var slots := PackedInt32Array(range(40))
var lamp := StandardMaterial3D.new()
var light := OmniLight3D.new()
var materials := {}
var batches := {}
var shapes := {}
var font := SystemFont.new()

func _ready() -> void:
    font.font_names = ["Consolas", "DejaVu Sans Mono"]
    font.font_weight = 700
    _finish("blue", "0f428e", 0.08, 0.40, 0.28)
    _finish("mask", "1a56ab", 0.12, 0.35, 0.26)
    _finish("edge", "102a52", 0.0, 0.78)
    _finish("silk", "d8e2f0", 0.0, 0.72)
    _finish("gold", "e6b352", 0.86, 0.24)
    _finish("tin", "b8c3ce", 0.82, 0.26)
    _finish("steel", "8e9bad", 0.78, 0.30)
    _finish("case", "1d2128", 0.0, 0.66)
    _finish("black", "0f1217", 0.0, 0.72)
    _finish("ceramic", "aa7b4c", 0.0, 0.52)
    _finish("jumper", "dfa020", 0.0, 0.46)
    _finish("lens", "dcefdc", 0.0, 0.22)
    _finish("red", "c2383e", 0.0, 0.40)
    materials.lamp = lamp
    lamp.emission_enabled = true
    lamp.emission = Color("3eff89")
    light.position = LED + Vector3.UP * 0.85
    light.light_color = Color("46ff91")
    light.omni_range = 5
    add_child(light)
    set_led(false)
    _pcb()
    if positions:
        _model()
        _case("lamp",LED.x,1.17,LED.z,2.01,0.51,1.48,0.23)
    else:
        _processor()
        _usb()
        _switches()
        _passives()
    _flush()

func set_led(on: bool) -> void:
    lamp.albedo_color = Color("aaffb6") if on else Color("27985a")
    lamp.emission_energy_multiplier = 5.0 if on else 0.0
    light.light_energy = 5.0 if on else 0.0

func _finish(key: String, tint: String, metal := 0.0, rough := -1.0, coat := 0.0) -> void:
    var mat := StandardMaterial3D.new()
    mat.albedo_color = Color(tint)
    mat.metallic = metal
    mat.roughness = rough if rough >= 0.0 else (0.28 if metal else 0.62)
    if coat > 0.0:
        mat.clearcoat_enabled = true
        mat.clearcoat = coat
        mat.clearcoat_roughness = 0.34
    materials[key] = mat

# Repeated pads, pins, vias and traces share draw calls.
func _part(shape: Mesh, color: String, pos: Vector3, size: Vector3, angle := 0.0) -> void:
    var key := color + str(shape.get_instance_id())
    if not batches.has(key):
        batches[key] = [shape, materials[color], []]
    var basis := Basis(Vector3.UP, angle) * Basis.from_scale(size)
    batches[key][2].append(Transform3D(basis, pos))

func _flush() -> void:
    for batch in batches.values():
        var mesh := MultiMesh.new()
        mesh.transform_format = MultiMesh.TRANSFORM_3D
        mesh.mesh = batch[0]
        mesh.instance_count = batch[2].size()
        for i in mesh.instance_count:
            mesh.set_instance_transform(i, batch[2][i])
        var group := MultiMeshInstance3D.new()
        group.multimesh = mesh
        group.material_override = batch[1]
        add_child(group)
    batches.clear()

func _box(color: String, x: float, y: float, z: float, w: float, h: float, d: float, angle := 0.0) -> void:
    if not shapes.has("box"):
        shapes.box = BoxMesh.new()
    _part(shapes.box, color, Vector3(x,y,z), Vector3(w,h,d), angle)

func _disc(color: String, x: float, y: float, z: float, radius: float, h: float, taper := 1.0) -> void:
    if not shapes.has(taper):
        var cylinder := CylinderMesh.new()
        cylinder.height = 1
        cylinder.top_radius = taper
        cylinder.bottom_radius = 1
        cylinder.radial_segments = 24
        shapes[taper] = cylinder
    _part(shapes[taper], color, Vector3(x,y,z), Vector3(radius,h,radius))

# Extrude rounded outlines with chamfered upper and lower rims.
func _case(color: String, x: float, y: float, z: float, w: float, h: float, d: float, r: float, angle := 0.0) -> void:
    var key := str([w,h,d,r])
    if not shapes.has(key):
        var bevel := minf(0.14, minf(h * 0.32, r * 0.6))
        var rings := []
        for level in 4:
            var ring := PackedVector3Array()
            var inset := bevel if level in [0,3] else 0.0
            var height: float = [-h/2, -h/2+bevel, h/2-bevel, h/2][level]
            for corner in 4:
                var cx := (w/2-r) * (1 if corner in [0,3] else -1)
                var cz := (d/2-r) * (1 if corner < 2 else -1)
                for j in 7:
                    var a := (corner + j/6.0) * PI/2
                    ring.append(Vector3(cx + (r-inset)*cos(a), height, cz + (r-inset)*sin(a)))
            rings.append(ring)
        var st := SurfaceTool.new()
        st.begin(Mesh.PRIMITIVE_TRIANGLES)
        st.set_smooth_group(-1)
        for i in 28:
            var k := (i+1)%28
            for v in [Vector3.UP*h/2,rings[3][i],rings[3][k],Vector3.DOWN*h/2,rings[0][k],rings[0][i]]:
                st.add_vertex(v)
            for j in 3:
                for v in [rings[j][i],rings[j][k],rings[j+1][k],rings[j][i],rings[j+1][k],rings[j+1][i]]:
                    st.add_vertex(v)
        st.generate_normals()
        shapes[key] = st.commit()
    _part(shapes[key], color, Vector3(x,y,z), Vector3.ONE, angle)

func _mark(text: String, x: float, y: float, z: float, height: float, angle := 0.0, tint := "eff5ff") -> void:
    var mark := Label3D.new()
    mark.text = text
    mark.font = font
    mark.font_size = 64
    mark.pixel_size = height / 64
    mark.modulate = Color(tint)
    mark.outline_size = 0
    mark.rotation = Vector3(-PI/2, angle, 0)
    mark.position = Vector3(x,y,z)
    mark.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
    add_child(mark)

func _trace(x: float, z: float, u: float, v: float, width := 0.13, color := "mask") -> void:
    var delta := Vector2(u-x,v-z)
    if delta.length() > 0.01:
        _box(color,(x+u)/2,0.014 if color == "mask" else 0.036,(z+v)/2,delta.length()+0.04,0.012,width,-delta.angle())

static func pin_position(index: int) -> Vector3:
    return Profile.position(index)

static func pad_map() -> PackedInt32Array:
    return Profile.pads()

static func pin_description(index: int) -> String:
    var short: String = PIN_NAMES[0 if index < 20 else 1].get_slice(" ",index%20)
    match short:
        "G": return "GND   ·   地"
        "3V": return "3.3 V   ·   电源"
        "5V": return "5 V   ·   电源"
        "VB": return "VBAT   ·   备用电源"
        "R": return "NRST   ·   复位"
        "C13": return "PC13   ·   板载灯，低电平点亮"
        "A9": return "PA9   ·   USART1 默认发送端 TX"
        "A10": return "PA10   ·   USART1 默认接收端 RX"
    return "P"+short+"   ·   GPIO"+short[0]+" 端口，引脚 "+short.substr(1)

func _model() -> void:
    var values := Marshalls.base64_to_raw(positions).to_float32_array()
    var surface := SurfaceTool.new()
    surface.begin(Mesh.PRIMITIVE_TRIANGLES)
    for i in range(0,values.size(),9):
        for offset in [0,6,3]:
            var j: int = i+offset
            surface.add_vertex(Vector3(values[j],values[j+1],values[j+2])*1000)
    surface.generate_normals()
    var body := MeshInstance3D.new()
    body.name = "ImportedBody"
    body.mesh = surface.commit()
    body.material_override = materials.edge
    add_child(body)

func _pcb() -> void:
    if not positions:
        _case("edge",0,-0.85,0,Profile.PCB.x,1.48,Profile.PCB.y,0.85)
        _case("blue",0,-0.09,0,Profile.PCB.x,0.18,Profile.PCB.y,0.85)
    for row in 2:
        var s := row*2-1
        var names := (PIN_NAMES[0]+" "+PIN_NAMES[1]).split(" ")
        var z := 10.16*s
        _trace(-25.4,s*8.26,25.4,s*8.26,0.1,"silk")
        _trace(-25.4,s*10.64,25.4,s*10.64,0.1,"silk")
        for i in 20:
            var x := pin_position(i+20*row).x
            _disc("gold",x,0.04,z,0.95,0.08)
            _disc("tin",x,0.31,z,0.74,0.51,0.53)
            _box("black",x,-2.58,z,2.52,2.1,2.38)
            _case("case",x,-2.58,z,2.51,2.2,2.52,0.37)
            _box("gold",x,-3.96,z,0.6,9.52,0.6)
            _mark(names[slots.find(i+20*row)],x,0.065,7.48*s,1.13)
            if positions:
                continue
            var u := x * 0.36
            var v := (6.8 - absf(u)*0.48)*s
            _trace(x,z,x,s*6.9)
            var bend := x-signf(x)*minf(absf(x-u), absf(6.9*s-v))
            _trace(x,s*6.9,bend,v)
            _trace(bend,v,u,v)
            _disc("steel",u,0.035,v,0.21,0.03)
            _disc("edge",u,0.055,v,0.12,0.02)
    if positions:
        return
    for i in 4:
        var z := (i-1.5)*2.54
        _case("black",26.8,1.4,z,2.6,2.6,2.54,0.32)
        _box("gold",28.5,1.4,z,10.6,0.63,0.63)
        _box("gold",23.2,0.45,z,0.63,2.5,0.63)
        _disc("tin",23.2,0.19,z,0.78,0.38,0.63)
        _mark(["3V","IO","CK","G"][i],24.63,0.07,z-0.74,0.89)

func _processor() -> void:
    var turn := PI/4
    _case("black",0,0.55,0,7.5,0.85,7.5,0.28,turn)
    _case("case",0,1.12,0,7.44,0.89,7.44,0.26,turn)
    for i in 4:
        var a := turn + i*PI/2
        for j in 12:
            var q := (j-5.5)*0.5
            for spec in [[4.25,0.09,0.94,0.16,"tin"],[3.98,0.44,0.18,0.64,"steel"],[3.77,0.78,0.56,0.16,"tin"]]:
                var p := Vector3(q,spec[1],spec[0]).rotated(Vector3.UP,a)
                _box(spec[4],p.x,p.y,p.z,0.255,spec[3],spec[2],a)
    _disc("black",-4.05,1.575,0,0.35,0.03)
    _disc("silk",-5.54,0.045,0,0.24,0.03)
    for line in [["STM32",-1.35,1.65],["F103C8T6",0.14,1.14],["ARM",1.7,0.94]]:
        var p := Vector3(0,1.60,line[1]).rotated(Vector3.UP,turn)
        _mark(line[0],p.x,p.y,p.z,line[2],turn,"c1c8d0")

func _usb() -> void:
    _case("tin",-24.83,1.55,0,6.0,3.0,7.85,0.42)
    _box("black",-27.84,1.55,0,0.04,2.2,6.91)
    _box("case",-27.95,1.7,0,0.25,0.58,5.65)
    for s in [-1,1]:
        _case("black",-25.8,3.057,s*1.95,1.86,0.03,0.98,0.24)
        _box("steel",-25.3,3.09,s*1.95,1.22,0.06,0.65)
        _box("tin",-24.85,0.4,s*4.0,2.1,0.75,0.61)
    for i in 5:
        _box("gold",-28.1,1.41,(i-2)*0.9,0.08,0.15,0.43)
        _box("tin",-21.63,0.26,(i-2)*0.9,1.04,0.31,0.42)
    _case("black",-11.5,0.35,0,4.87,0.58,10.92,2.42)
    _case("tin",-11.5,0.74,0,4.65,0.39,10.7,2.31)
    _case("steel",-11.5,1.85,0,3.76,2.13,9.71,1.86)
    _mark("8.000",-11.5,2.94,0,1.46,PI/2,"333e4e")
    _case("case",-18.38,0.89,-2.36,3.54,1.72,4.15,0.23)
    _box("tin",-18.38,0.23,-4.81,2.4,0.32,1.39)
    for i in 3:
        _box("tin",-18.38+(i-1)*1.22,0.33,0.03,0.59,0.5,1.47)
    _mark("3V3",-18.38,1.78,-2.36,1.12)

func _switches() -> void:
    _case("black",9.8,1.1,1.8,5.57,2.16,5.57,0.46)
    _case("tin",9.8,2.28,1.8,5.36,0.31,5.36,0.46)
    _disc("black",9.8,2.65,1.8,1.81,0.55)
    _disc("case",9.8,3.08,1.8,1.58,0.59,0.92)
    for s in [-1,1]:
        for t in [-1,1]:
            _disc("black",9.8+2.05*s,2.48,1.8+2.05*t,0.31,0.16)
            _box("tin",9.8+2.2*s,0.22,1.8+2.98*t,0.79,0.37,1.35)
    _mark("RESET",9.8,0.07,6.03,1.3)
    for z in [-4.74,-2.2]:
        for i in 3:
            var x := 13.75+i*2.54
            _case("black",x,1.21,z,2.52,2.39,2.52,0.27)
            _box("gold",x,3.43,z,0.64,7.1,0.64)
        _case("jumper",16.29+1.27,4.86,z,5.02,4.98,2.42,0.31)
        _case("jumper",17.56,6.82,z,5.26,0.46,2.55,0.18)
        _box("black",17.56,7.36,z,3.45,0.03,1.11)
        _box("gold",17.56,7.39,z,2.84,0.04,0.53)
    _mark("BOOT",9.5,0.065,-3.43,1.35)
    for i in 2:
        var z := 1.23+i*2.87
        _box("tin",LED.x,0.15,z,3.16,0.28,1.82)
        _case("lens",LED.x,0.59,z,2.51,0.84,1.77,0.19)
        _case("red" if i == 0 else "lamp",LED.x,1.17,z,2.01,0.51,1.48,0.23)
        _mark("PWR" if i == 0 else "C13",17.46,0.07,z,1.08)

func _passives() -> void:
    for pair in [[-19,2],[-19,4.2],[-15.6,2],[-15.6,4.2],[-7.41,-4.6],[-7.41,4.6],[-7.41,-2.53],[-7.41,2.53],[6.3,-5.39],[6.3,-3.34],[14.7,1.23],[14.7,4.1],[21.6,-5.6],[21.6,-3.49]]:
        var x: float = pair[0]
        var z: float = pair[1]
        var dark := x > 0 or x == -19
        _box("case" if dark else "ceramic",x,0.52,z,1.86,0.89,1.22)
        for side in [-1,1]:
            _box("tin",x+side*1.02,0.5,z,0.56,0.97,1.28)
        if dark:
            _mark("102",x,0.99,z,0.73)
    _mark("F103   •   C8",-18.34,0.07,6.15,1.05)
