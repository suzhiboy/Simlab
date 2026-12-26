extends PopupPanel

const LIMIT := 4096
const LEFT := 88.0
const W := 660.0
const GREEN := Color("5dc2b0")
const GOLD := Color("e0ab5d")
var ui
var plot := Control.new()
var traces := []
var selectors := []
var trigger_pin := OptionButton.new()
var edge := OptionButton.new()
var timebase := OptionButton.new()
var freeze: Button
var arm: Button
var measure: Button
var note: Label
const PLOT_HELP := "拖动双游标测量时间差    ·    滚轮缩放    ·    Z 高阻    X 冲突    灰色区域表示历史已覆盖"
var status: Label
var readout: Label
var latest := 0
var live_us := 0
var capture_start := 0
var live := PackedInt32Array()
var end_us := 0
var span := 5000
var held := false
var armed := false
var fired := -1
var cursors := [0.25,0.75]
var drag := -1
var dirty := true
var bus := {}
var protocol := ItemList.new()
var selection := -1
var source_button: Button
var terminal_button: Button
var detail: Label
var window_only := CheckBox.new()
var destination := FileDialog.new()
var pending_csv := ""
var filter := OptionButton.new()
var switcher: Button
var pane: VBoxContainer
var waveform: VBoxContainer
var shown := -1
const LABELS := ["","UART RX","UART TX","I²C ACK","I²C NACK","I²C 写","I²C 读","SPI 命令","SPI 数据","SPI 未选"]
const SPANS := [500,1000,2000,5000,10000,50000,100000,500000,1000000,2000000]

class Trace:
    var times := PackedInt64Array()
    var levels := PackedInt32Array()
    var count := 0
    func _init() -> void:
        times.resize(LIMIT)
        levels.resize(LIMIT)
    func last() -> int:
        return levels[(count-1)%LIMIT] if count else -1
    func add(at: int, level: int) -> void:
        times[count%LIMIT] = at
        levels[count%LIMIT] = level
        count += 1

    # A real edge needs both samples. The first retained level is only a baseline.
    func last_cycle(start: int, finish: int, from_level: int) -> Dictionary:
        var last := -1
        var middle := -1
        for n in range(count-1,maxi(0,count-LIMIT),-1):
            var at := times[n%LIMIT]
            if at>finish:
                continue
            var before := levels[(n-1)%LIMIT]
            var after := levels[n%LIMIT]
            if at<start or before<0 or after<0:
                break
            if before==after:
                continue
            if before!=from_level:
                middle = at
            elif last<0:
                last = at
            elif at<middle and middle<last:
                return {"a":at,"b":last,"high":middle-at if from_level==0 else last-middle}
            else:
                break
        return {}

func build(workbench) -> void:
    reset()
    ui = workbench
    theme = ui.root.theme
    add_theme_stylebox_override("panel",preload("res://UiTheme.gd").popup_box())
    for i in 48:
        traces.append(Trace.new())
    var body = ui._col(self,10)
    var head = ui._section(body,"wave","逻辑分析仪")
    status = ui._label(head,"",13,ui.MINT)
    switcher = ui._button(head,"协议记录","terminal","UART、I²C 和 SPI 事务",_switch)
    ui._button(head,"关闭","tick","返回工作台",hide,"flat")
    pane = ui._col(body,8)
    pane.hide()
    var controls = ui._row(pane)
    for name in ["全部","UART","I²C","SPI"]:
        filter.add_item(name)
    filter.item_selected.connect(func(_index): shown = -1; selection = -1)
    controls.add_child(filter)
    window_only.text = "仅 A–B 游标区间"
    window_only.toggled.connect(func(_on): shown = -1)
    controls.add_child(window_only)
    ui._space(controls)
    source_button = ui._button(controls,"定位源码","chip","打开首字节指令对应的 F8 源码",_source)
    terminal_button = ui._button(controls,"定位端子","tag","在 F7 查看当前接线",_terminal)
    ui._button(controls,"导出 CSV","open","保存当前筛选结果",_export)
    ui._label(pane,"起始时间 µs    ·    最近 96 条事务    ·    每行最多 64 字节    ·    PC 对应首字节",12,ui.DIM)
    protocol.custom_minimum_size = Vector2(770,320)
    protocol.add_theme_font_override("font",ui.mono)
    protocol.add_theme_font_size_override("font_size",13)
    protocol.add_theme_constant_override("v_separation",5)
    protocol.item_selected.connect(_select)
    pane.add_child(protocol)
    detail = ui._label(pane,"",13,ui.MINT)
    detail.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
    ui.add_child(destination)
    destination.access = FileDialog.ACCESS_FILESYSTEM
    destination.file_mode = FileDialog.FILE_MODE_SAVE_FILE
    destination.filters = PackedStringArray(["*.csv ; CSV"])
    destination.use_native_dialog = true
    destination.title = "保存协议记录"
    destination.file_selected.connect(_save_csv)
    waveform = ui._col(body,10)
    var col = waveform
    var channels = ui._row(col)
    for pin in [0,45,1,6]:
        var picker := OptionButton.new()
        channels.add_child(picker)
        for i in 48:
            picker.add_item(pin_name(i))
        picker.select(pin)
        picker.item_selected.connect(_manual.bind(selectors.size()))
        selectors.append(picker)
        trigger_pin.add_item("CH%d"%selectors.size())
    ui._space(channels)
    ui._button(channels,"波形 CSV","open","导出 A–B 区间的四路数字波形",_export_wave)
    ui._label(channels,"时间窗",13,ui.DIM)
    channels.add_child(timebase)
    for us in SPANS:
        timebase.add_item("%d µs"%us if us<1000 else "%d ms"%(us/1000))
    timebase.select(SPANS.find(span))
    timebase.item_selected.connect(_zoom)
    ui._label(col,"",12,ui.MINT,null,link_note)
    link_note.clip_text = true
    link_note.mouse_filter = Control.MOUSE_FILTER_STOP
    link_note.hide()
    plot.custom_minimum_size = Vector2(770,288)
    col.add_child(plot)
    plot.draw.connect(_draw)
    plot.gui_input.connect(_input_plot)
    plot.mouse_default_cursor_shape = Control.CURSOR_CROSS
    readout = ui._label(col,"",14,ui.INK,ui.mono)
    var row = ui._row(col)
    ui._label(row,"触发",13,ui.DIM)
    row.add_child(trigger_pin)
    row.add_child(edge)
    edge.add_item("上升沿")
    edge.add_item("下降沿")
    edge.item_selected.connect(_changed)
    trigger_pin.item_selected.connect(_changed)
    arm = ui._button(row,"等待触发","wave","捕获选定边沿，保留触发前 25% 的时间窗",_arm)
    measure = ui._button(row,"测周期","wave","按所选通道和边沿定位最近完整周期，只冻结采集",_measure)
    ui._space(row)
    ui._button(row,"向前","clock","查看较早半屏",_pan.bind(-1))
    ui._button(row,"向后","clock","查看较晚半屏",_pan.bind(1))
    freeze = ui._button(row,"冻结","stop","仅冻结采集，不暂停 MCU",_freeze)
    note = ui._label(col,PLOT_HELP,12,ui.DIM)

var linked := {}
var link_note := Label.new()

func valid_endpoint(t: int) -> bool:
    var desk = ui.host.desk
    return t>=0 and (t<desk.pads.size() or desk.parts.sockets.has(t))

func endpoint_pins(t: int) -> PackedInt32Array:
    var pins := PackedInt32Array()
    if valid_endpoint(t):
        var desk = ui.host.desk
        for member in desk.circuit.members(t):
            if member<desk.pads.size() and desk.pads[member]>=0 and not pins.has(desk.pads[member]):
                pins.append(desk.pads[member])
    pins.sort()
    return pins

func bind_endpoint(channel: int, terminal: int, pin: int, require_single := false) -> void:
    if not endpoint_pins(terminal).has(pin):
        return
    linked[channel] = {"terminal":terminal,"preferred":pin,"valid":true,"require_single":require_single}
    selectors[channel].select(pin)
    trigger_pin.select(channel)
    _changed(0)
    if pane.visible:
        _switch()
    open()

func _manual(pin: int, channel: int) -> void:
    linked.erase(channel)
    refresh_links()
    _changed(pin)

func refresh_links() -> void:
    var labels := PackedStringArray()
    var warning := false
    for channel in linked:
        var link: Dictionary = linked[channel]
        var t: int = link.terminal
        var pins := endpoint_pins(t)
        var pin: int = pins[0] if pins.size()==1 else (link.preferred if pins.has(link.preferred) else -1)
        if link.get("require_single",false) and valid_endpoint(t):
            var circuit = ui.host.desk.circuit
            if pins.size()!=1 or circuit.net_id(t) in [circuit.net_id(37),circuit.net_id(38)]:
                pin = -1
        var label: String = ui.host.desk.endpoint_name(t) if valid_endpoint(t) else "端子已移除"
        var reason := "无 GPIO" if pins.is_empty() else "请重选 GPIO"
        if pin<0:
            warning = true
        if link.valid!=(pin>=0) or (pin>=0 and selectors[channel].selected!=pin):
            link.valid = pin>=0
            if link.valid:
                selectors[channel].select(pin)
            _changed(0)
        labels.append("CH%d  %s · %s"%[channel+1,label,pin_name(pin) if link.valid else reason])
    link_note.visible = not labels.is_empty()
    link_note.text = "     /     ".join(labels)
    link_note.tooltip_text = link_note.text+"\n手动更换通道引脚可解除联动"
    link_note.add_theme_color_override("font_color",ui.WARN if warning else ui.MINT)

func _available(channel: int) -> bool:
    return not linked.has(channel) or linked[channel].valid

func pin_name(pin: int) -> String:
    return "P"+String.chr(65+(pin>>4))+str(pin%16)

func preset_waveform(pins: Array, window_us: int) -> void:
    if pane.visible:
        _switch()
    for channel in pins.size():
        selectors[channel].select(pins[channel])
    trigger_pin.select(0)
    edge.select(0)
    timebase.select(SPANS.find(window_us))
    _zoom(timebase.selected)
    _changed(0)

func open() -> void:
    refresh_links()
    dirty = true
    popup_centered()

func reset() -> void:
    if note:
        _clear_note()
    selection = -1
    bus = {}
    shown = -1
    for trace in traces:
        trace.count = 0
    live.resize(48)
    live.fill(-1)
    live_us = 0
    capture_start = 0
    latest = 0
    end_us = 0
    held = false
    armed = false
    fired = -1
    dirty = true

func _changed(_index: int) -> void:
    _clear_note()
    armed = false
    fired = -1
    dirty = true

func _restart() -> void:
    _clear_note()
    capture_start = live_us
    latest = live_us
    end_us = latest
    held = false
    fired = -1
    armed = false
    for i in 48:
        traces[i].count = 0
        traces[i].add(latest,live[i])
    dirty = true

func _arm() -> void:
    if not _available(trigger_pin.selected):
        return
    _clear_note()
    if held:
        _restart()
    armed = not armed
    fired = -1
    dirty = true

func _freeze() -> void:
    if held:
        _restart()
        return
    held = true
    armed = false
    dirty = true

func _pan(direction: int) -> void:
    _clear_note()
    held = true
    armed = false
    end_us = clampi(end_us+direction*(span>>1),0,latest)
    dirty = true

func _clear_note() -> void:
    note.text = PLOT_HELP
    note.add_theme_color_override("font_color",ui.DIM)

func _zoom(index: int) -> void:
    _clear_note()
    span = SPANS[index]
    dirty = true

func _measure() -> void:
    var channel := trigger_pin.selected
    if not _available(channel):
        return
    var pin: int = selectors[channel].selected
    var start := end_us-span
    var cycle: Dictionary = traces[pin].last_cycle(start,end_us,edge.selected)
    var prefix := "CH%d   %s     "%[channel+1,pin_name(pin)]
    if cycle.is_empty():
        note.text = prefix+tr("未测到完整周期，请放大时间窗或检查信号和接线。")
        note.add_theme_color_override("font_color",ui.WARN)
        return
    held = true
    armed = false
    cursors = [float(cycle.a-start)/span,float(cycle.b-start)/span]
    var period: int = cycle.b-cycle.a
    note.text = prefix+tr("周期 %d µs     高电平 %d µs     占空比 %.1f%%")%[period,cycle.high,100.0*cycle.high/period]
    note.add_theme_color_override("font_color",ui.MINT)
    dirty = true

func record(pin: int, level: int, at: int) -> void:
    live[pin] = level
    live_us = maxi(live_us,at)
    if held:
        return
    var trace: Trace = traces[pin]
    if armed and pin==selectors[trigger_pin.selected].selected and trace.last()==edge.selected and level==1-edge.selected:
        fired = at
        armed = false
    trace.add(at,level)
    advance(at)

func advance(at: int) -> void:
    live_us = maxi(live_us,at)
    if held:
        return
    latest = maxi(latest,at)
    end_us = latest
    if fired>=0 and latest>=fired+span*3/4:
        end_us = fired+span*3/4
        held = true
    dirty = true

func _switch() -> void:
    pane.visible = not pane.visible
    waveform.visible = not pane.visible
    switcher.text = "GPIO 波形" if pane.visible else "协议记录"
    dirty = true
    shown = -1

func _crc(bytes: PackedByteArray, start: int) -> int:
    var crc := 255
    for i in range(start,start+2):
        crc ^= bytes[i]
        for bit in 8:
            crc = ((crc<<1) ^ (0x31 if crc&128 else 0)) & 255
    return crc

func _transactions() -> void:
    var revision: int = bus.get("revision",0)
    if shown==revision and (not window_only.button_pressed or last_bounds==_bounds()):
        return
    last_bounds = _bounds()
    shown = revision
    var scroll := protocol.get_v_scroll_bar().value
    protocol.clear()
    var selected := -1
    var bounds := last_bounds
    window_only.text = "A–B %d–%d µs"%[bounds.x,bounds.y] if window_only.button_pressed else "仅 A–B 游标区间"
    for row in bus.get("rows",[]):
        if row[3]<bounds.x or row[0]>bounds.y:
            continue
        var kind: int = row[1]
        var label: String = LABELS[kind]
        if filter.selected and not label.begins_with(filter.get_item_text(filter.selected)):
            continue
        var bytes: PackedByteArray = row[2]
        var data := PackedStringArray()
        var ascii := ""
        for byte in bytes:
            data.append("%02X"%byte)
            ascii += String.chr(byte) if byte>=32 and byte<127 else "."
        var note := ""
        if kind<=2:
            note = "    "+ascii
        elif kind==3 or kind==4:
            note = "    0x%02X %s"%[bytes[0]>>1,"读" if bytes[0]&1 else "写"]
        elif kind==5 and bytes.hex_encode()=="2400":
            note = "    SHT31 单次测量"
        elif kind==6 and bytes.size()==6:
            if _crc(bytes,0)==bytes[2] and _crc(bytes,3)==bytes[5]:
                var t := (bytes[0]*256+bytes[1])*175.0/65535-45
                var h := (bytes[3]*256+bytes[4])*100.0/65535
                note = "    CRC OK   %.1f °C   %.1f %%RH"%[t,h]
            else:
                note = "    CRC 错误"
        elif kind==7 and bytes[0] in range(176,184):
            note = "    SSD1306 第 %d 页"%(bytes[0]-176)
        var index := protocol.add_item("%9d   %-10s %2d B   %s%s"%[row[0],label,bytes.size()," ".join(data),note])
        protocol.set_item_tooltip(index,protocol.get_item_text(index))
        protocol.set_item_metadata(index,row)
        if row[5]==selection:
            selected = index
    if selected<0 and selection<0 and protocol.item_count:
        selected = 0
    if selected>=0:
        protocol.select(selected)
        _select(selected)
    else:
        source_button.disabled = true
        terminal_button.disabled = true
        detail.text = "请选中一条记录" if protocol.item_count else "暂无匹配事务"
    protocol.get_v_scroll_bar().value = scroll
    status.text = "%d 条 · %s"%[protocol.item_count,"早期记录已截断" if bus.get("total",0)>96 else "未截断"]

var last_bounds := {}

func _bounds() -> Dictionary:
    if not window_only.button_pressed:
        return {"x":0,"y":maxi(live_us,bus.rows[-1][3] if bus.get("rows",[]) else 0)}
    return {"x":mini(cursor_time(0),cursor_time(1)),"y":maxi(cursor_time(0),cursor_time(1))}

func _selected_row() -> Array:
    var indices := protocol.get_selected_items()
    return protocol.get_item_metadata(indices[0]) if indices.size() else []

func _select(index: int) -> void:
    var row: Array = protocol.get_item_metadata(index)
    selection = row[5]
    source_button.disabled = row[4]==0
    terminal_button.disabled = _endpoint(row)<0 or not ui.host.desk.view
    var location: Dictionary = ui.host.debugger.source_at(row[4])
    detail.text = "%d–%d µs   0x%08X   %s"%[row[0],row[3],row[4],location.get("where","无源码映射")]
    if row[1]==4:
        detail.text += "   ·   未应答，请核对地址、供电和接线"
    elif row[1]==9:
        detail.text += "   ·   请检查 OLED 片选和信号线"

func _source() -> void:
    var row := _selected_row()
    if row and row[4]:
        hide()
        ui.host.debugger.show_access(row[4])

func _endpoint(row: Array) -> int:
    var desk = ui.host.desk
    if row[1]<=2:
        var remap: bool = (ui.registers.get("AFIO_MAPR",0)&4)!=0
        return desk.pads.find((23 if remap else 10) if row[1]==1 else (22 if remap else 9))
    var sensor: bool = row[1]<=6
    if row[1] in [3,4] and row[2][0]>>1!=0x44:
        return -1
    var target := -1
    for part in desk.parts.items.values():
        if part.kind!=("sht" if sensor else "oled"):
            continue
        if target>=0:
            return -1
        target = part.first+3
        var expected := [37,38,13,14] if sensor else [27,28,29,31,37,38]
        for i in expected.size():
            if desk.circuit.net_id(part.first+i)!=desk.circuit.net_id(expected[i]):
                target = part.first+i
                break
    return target

func _terminal() -> void:
    var row := _selected_row()
    if not row or not ui.host.desk.view:
        return
    var t := _endpoint(row)
    if t>=0:
        hide()
        if not ui.lab.editing:
            ui.toggle_wiring()
        ui.host.desk.view.locate(t)
        ui.show_notice("当前接线 · "+ui.host.desk.endpoint_name(t),true)

func _csv() -> String:
    var bounds := last_bounds
    var lines := PackedStringArray(["window_start_us,window_end_us,history_truncated,sequence,start_us,end_us,overlaps_boundary,protocol,first_pc,length,data_hex"])
    for i in protocol.item_count:
        var row: Array = protocol.get_item_metadata(i)
        lines.append("%d,%d,%d,%d,%d,%d,%d,%s,0x%08X,%d,%s"%[
            bounds.x,bounds.y,int(bus.total>96),row[5],row[0],row[3],int(row[0]<bounds.x or row[3]>bounds.y),
            LABELS[row[1]],row[4],row[2].size(),row[2].hex_encode()])
    return "\r\n".join(lines)+"\r\n"

func _wave_csv() -> String:
    var start := mini(cursor_time(0),cursor_time(1))
    var finish := maxi(cursor_time(0),cursor_time(1))
    var rows := PackedStringArray(["channel,pin,start_us,end_us,time_us,level,event"])
    for channel in selectors.size():
        var pin: int = selectors[channel].selected
        if not _available(channel):
            rows.append("CH%d,,%d,%d,%d,,unlinked"%[channel+1,start,finish,start])
            continue
        var prefix := "CH%d,%s,%d,%d,"%[channel+1,pin_name(pin),start,finish]
        var trace: Trace = traces[pin]
        var index := maxi(0,trace.count-LIMIT)
        var known := trace.times[index%LIMIT] if index>0 else capture_start
        if start<known:
            rows.append(prefix+"%d,,%s"%[start,"overwritten" if index>0 else "before_capture"])
        if finish<known:
            continue
        var at := maxi(start,known)
        var level := -1
        while index<trace.count and trace.times[index%LIMIT]<=at:
            level = trace.levels[index%LIMIT]
            index += 1
        var names := {-2:"X",-1:"Z",0:"0",1:"1"}
        rows.append(prefix+"%d,%s,initial"%[at,names[level]])
        while index<trace.count and trace.times[index%LIMIT]<=finish:
            var next := trace.levels[index%LIMIT]
            if next!=level:
                rows.append(prefix+"%d,%s,change"%[trace.times[index%LIMIT],names[next]])
                level = next
            index += 1
    return "\n".join(rows)+"\n"

func _export_wave() -> void:
    pending_csv = _wave_csv()
    hide()
    destination.title = "保存数字波形"
    destination.current_file = "waveform.csv"
    destination.popup_centered_ratio()

func _export() -> void:
    shown = -1
    _transactions()
    if not protocol.item_count:
        detail.text = "当前区间没有可导出的事务"
        return
    pending_csv = _csv()
    hide()
    destination.title = "保存协议记录"
    destination.current_file = "protocol.csv"
    destination.popup_centered_ratio()

func _save_csv(path: String) -> void:
    if not path.to_lower().ends_with(".csv"):
        path += ".csv"
    var ok: bool = ui.host.mcu.write_atomic(path,pending_csv.to_utf8_buffer())
    ui.show_notice("已保存 "+path if ok else "无法保存 CSV，请检查目录权限。",ok)

func _process(_dt: float) -> void:
    if visible and pane.visible:
        _transactions()
        return
    if not visible or not dirty:
        return
    dirty = false
    status.text = ("已触发  %d µs"%fired if fired>=0 else ("等待边沿" if armed else ("冻结" if held else "跟随")))
    arm.disabled = not _available(trigger_pin.selected)
    measure.disabled = arm.disabled
    arm.text = "取消触发" if armed else "等待触发"
    freeze.text = "重新采集" if held else "冻结"
    var a := cursor_time(0)
    var b := cursor_time(1)
    readout.text = "A  %d µs      B  %d µs      Δt  %d µs"%[a,b,absi(b-a)]
    if a!=b:
        readout.text += "      1/Δt  %.2f Hz"%(1e6/absi(b-a))
    plot.queue_redraw()

func cursor_time(index: int) -> int:
    return end_us-span+roundi(cursors[index]*span)

func _input_plot(event: InputEvent) -> void:
    if event is InputEventMouseButton:
        if event.button_index==MOUSE_BUTTON_LEFT:
            var u: float = (event.position.x-LEFT)/W
            drag = (0 if absf(u-cursors[0])<absf(u-cursors[1]) else 1) if event.pressed else -1
        elif event.pressed and event.button_index in [MOUSE_BUTTON_WHEEL_UP,MOUSE_BUTTON_WHEEL_DOWN]:
            timebase.select(clampi(timebase.selected+(-1 if event.button_index==MOUSE_BUTTON_WHEEL_UP else 1),0,SPANS.size()-1))
            _zoom(timebase.selected)
    if drag>=0 and (event is InputEventMouseMotion or event is InputEventMouseButton):
        _clear_note()
        cursors[drag] = clampf((event.position.x-LEFT)/W,0,1)
        dirty = true

func _line(x: float,y: float,x2: float,y2: float,color: Color,width := 1.0) -> void:
    plot.draw_line(Vector2(x,y),Vector2(x2,y2),color,width)

func _text(x: float,y: float,value: String,color: Color) -> void:
    plot.draw_string(ui.mono,Vector2(x,y),value,HORIZONTAL_ALIGNMENT_LEFT,-1,12,color)

func _draw() -> void:
    plot.draw_rect(Rect2(Vector2.ZERO,plot.size),ui.BASE)
    var start := end_us-span
    for i in 11:
        var x := LEFT+W*i/10
        _line(x,27,x,277,Color("1e232a"))
        if i%2==0:
            _text(x-17 if i<10 else x-48,18,"%d"%(start+span*i/10),ui.DIM)
    _text(14,18,"µs",ui.DIM)
    for i in 4:
        var pin: int = selectors[i].selected
        var y := 60.0+i*60
        var color: Color = [GREEN,GOLD,Color("6fa8dc"),Color("a992d1")][i]
        _text(14,y-3,"CH%d"%(i+1),ui.DIM)
        _text(14,y+14,pin_name(pin),color)
        _line(LEFT,y+29,LEFT+W,y+29,Color("1b2026"))
        if _available(i):
            _draw_trace(traces[pin],start,y,color)
        else:
            _text(LEFT+12,y,"未接入有效 GPIO",ui.WARN)
    if fired>=start and fired<=end_us and fired>=0:
        var trigger_x := LEFT+(fired-start)*W/span
        _line(trigger_x,24,trigger_x,278,Color("db6f63"),2)
        _text(trigger_x+4,40,"T",Color("db6f63"))
    for i in 2:
        var pos: float = LEFT+W*cursors[i]
        _line(pos,26,pos,279,Color.WHITE)
        _text(pos-10,285,"AB"[i],Color.WHITE)

func _draw_trace(trace: Trace, start: int, y: float, color: Color) -> void:
    var first := maxi(0,trace.count-LIMIT)
    var x := LEFT
    var level := -1
    if first>0 or capture_start>start:
        var from_us := trace.times[first%LIMIT] if first>0 else capture_start
        x = LEFT+clampf(float(from_us-start)/span,0,1)*W
        plot.draw_rect(Rect2(LEFT,y-22,x-LEFT,44),Color("1e2229"))
    for n in range(first,trace.count):
        var at := trace.times[n%LIMIT]
        if at>end_us:
            break
        var next := trace.levels[n%LIMIT]
        if at>=start:
            var right := LEFT+W*(at-start)/span
            _segment(x,right,y,level,color)
            _line(right,y+_dy(level),right,y+_dy(next),color,1.5)
            x = right
        level = next
    _segment(x,LEFT+W,y,level,color)

func _dy(level: int) -> float:
    return 0.0 if level<0 else (16.0 if level==0 else -16.0)

func _segment(x: float, right: float, y: float, level: int, color: Color) -> void:
    if right<=x:
        return
    if level>=0:
        _line(x,y+_dy(level),right,y+_dy(level),color,2)
    else:
        var tint: Color = ui.DIM if level==-1 else Color("db6f63")
        plot.draw_dashed_line(Vector2(x,y),Vector2(right,y),tint,1.5,5)
        if right-x>40:
            _text(x+8,y-6,"Z" if level==-1 else "X",tint)
