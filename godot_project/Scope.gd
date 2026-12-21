extends Control

# The GPIO driver can be low, high or released (Z). Equal timestamps are valid.
const RELEASED := 2
const CAPACITY := 256
var times := PackedInt64Array()
var levels := PackedByteArray()
var count := 0
var last_interval := -1
var font: Font

func _init() -> void:
    times.resize(CAPACITY)
    levels.resize(CAPACITY)
    custom_minimum_size = Vector2(0,82)

func clear() -> void:
    count = 0
    last_interval = -1
    queue_redraw()

func record(high: bool, us: int, driven := true) -> void:
    if count:
        last_interval = us-times[(count-1)%CAPACITY]
    times[count%CAPACITY] = us
    levels[count%CAPACITY] = int(high) if driven else RELEASED
    count += 1
    queue_redraw()

func copy_trace(source: Control) -> void:
    times = source.times.duplicate()
    levels = source.levels.duplicate()
    count = source.count
    last_interval = source.last_interval
    queue_redraw()

func _draw() -> void:
    var dim := Color("737b85")
    var line := Color("1d2128")
    var ink := Color("5cb5a5")
    var start := 30.0
    var w := size.x-start-12
    var h := size.y-38
    for i in 9:
        var x := start+i*w/8.0
        draw_line(Vector2(x,9), Vector2(x,size.y-9),line)
    for i in 3:
        var y := 19+h*i/2
        draw_line(Vector2(start,y),Vector2(start+w,y),line)
    draw_string(font,Vector2(10,23),"1",-1,-1,13,dim)
    draw_string(font,Vector2(10,h+23),"0",-1,-1,13,dim)
    if count == 0:
        draw_dashed_line(Vector2(start,size.y/2),Vector2(start+w,size.y/2),dim,1,4)
        tooltip_text = "等待引脚发生变化"
        return
    var first := maxi(0,count-9)
    var t0 := times[first%CAPACITY]
    var span := times[(count-1)%CAPACITY]-t0
    tooltip_text = "最近 %d 次变化，跨度 %d µs。横轴为虚拟时间，右端为最后一次变化。" % [count-first,span]
    var last := Vector2.ZERO
    var released := false
    var amber := Color("d49f54")
    for i in range(first,count):
        var j := i%CAPACITY
        var x := start + (times[j]-t0)*w/maxi(1,span)
        var z := levels[j] == RELEASED
        var point := Vector2(x,19+h*(0.5 if z else 1.0-levels[j]))
        if i != first:
            var corner := Vector2(x,last.y)
            if released:
                draw_dashed_line(last,corner,amber,1.5,4)
            else:
                draw_line(last,corner,ink,2,true)
            draw_line(corner,point,amber if released or z else ink,2,true)
        last = point
        released = z
    draw_circle(last,3.4,amber if released else ink,true,-1,true)
