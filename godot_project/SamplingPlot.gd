extends Control

var samples := PackedInt64Array()
var half := 0
var full := 0
var total := 0
var font := preload("res://UiTheme.gd").mono_font()

func _init() -> void:
    custom_minimum_size = Vector2(300,132)
    mouse_filter = Control.MOUSE_FILTER_IGNORE

func update_samples(state: Dictionary) -> void:
    samples = state.get("DMA1_RING",PackedInt64Array())
    half = state.get("DMA1_HT_IRQ",0)
    full = state.get("DMA1_TC_IRQ",0)
    total = state.get("ADC1_COUNT",0)
    queue_redraw()

func _draw() -> void:
    var dim := Color("9aa0a8")
    var mint := Color("5cb5a5")
    var width := size.x-48
    draw_rect(Rect2(0,0,size.x,86),Color("0c0d0f"))
    for i in 3:
        var y := 10+32*i
        draw_line(Vector2(40,y),Vector2(size.x-8,y),Color("23272e"))
        draw_string(font,Vector2(5,y+4),["4095","2048","0"][i],-1,-1,11,dim)
    var points := PackedVector2Array()
    for i in samples.size():
        points.append(Vector2(40+width*(64-samples.size()+i)/63.0,74-64.0*samples[i]/4095.0))
    if points.size()>1:
        draw_polyline(points,mint,2,true)
    if points.size():
        draw_circle(points[-1],3,mint)
    var last := str(samples[-1]) if samples.size() else "—"
    draw_string(font,Vector2(4,103),"PA3   %s   ·   1 ms / 点   ·   共 %d 点"%[last,total],-1,-1,12,mint)
    draw_string(font,Vector2(4,124),"DMA1 中断    半满 %d    完成 %d"%[half,full],-1,-1,12,dim)
