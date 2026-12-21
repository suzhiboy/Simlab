extends VBoxContainer

var ui
var desk
var view
var search := LineEdit.new()
var results := OptionButton.new()
var channel := OptionButton.new()
var gpio := OptionButton.new()
var send: Button
var note: Label
var terminal := -2
var choices := PackedInt32Array()

func setup(workbench) -> void:
    ui = workbench
    desk = ui.host.desk
    view = desk.view
    search.placeholder_text = "查找 PA4、元件或端子名"
    search.clear_button_enabled = true
    add_child(search)
    add_child(results)
    search.text_changed.connect(_find)
    search.text_submitted.connect(func(_s):
        if results.item_count:
            _locate(0)
    )
    results.item_selected.connect(_locate)
    results.hide()
    var row = ui._row(self,4)
    for i in 4:
        channel.add_item("CH%d"%(i+1))
    row.add_child(channel)
    row.add_child(gpio)
    for picker in [results,gpio]:
        picker.fit_to_longest_item = false
        picker.clip_text = true
        picker.size_flags_horizontal = Control.SIZE_EXPAND_FILL
    gpio.item_selected.connect(func(_i): _update_note())
    send = ui._button(row,"F12","wave","送到所选通道并打开逻辑分析仪",_send)
    note = ui._label(self,"单击端子查看信号",12,ui.MINT)
    note.clip_text = true
    note.mouse_filter = Control.MOUSE_FILTER_STOP

func _find(query: String) -> void:
    results.clear()
    results.hide()
    var term := query.strip_edges()
    if not term:
        return
    for t in range(desk.pads.size())+desk.parts.sockets.keys():
        var label: String = desk.endpoint_name(t)
        if label.containsn(term):
            results.add_item(label+"   ·   #"+str(t),t)
    results.show()
    results.disabled = results.item_count==0
    if results.disabled:
        results.text = "没有匹配的端子"
    else:
        results.select(0)
        results.text = results.get_item_text(0)

func _locate(index: int) -> void:
    if index<0 or index>=results.item_count:
        return
    var t := results.get_item_id(index)
    search.release_focus()
    search.clear()
    _find("")
    if ui.analyzer.valid_endpoint(t):
        view.locate(t)

func refresh() -> void:
    if search.text:
        _find(search.text)
    var selected: int = view.focused
    var pins: PackedInt32Array = ui.analyzer.endpoint_pins(selected)
    if terminal!=selected or choices!=pins:
        terminal = selected
        choices = pins
        gpio.clear()
        if pins.size()!=1:
            gpio.add_item("选择引脚" if pins.size() else "无 GPIO",100)
            gpio.set_item_disabled(0,true)
        for pin in pins:
            gpio.add_item(ui.analyzer.pin_name(pin),pin)
        gpio.select(0)
        gpio.disabled = pins.size()<2
    _update_note()

func _update_note() -> void:
    send.disabled = not choices.has(gpio.get_selected_id())
    note.text = "单击端子查看信号"
    if terminal>=0 and ui.analyzer.valid_endpoint(terminal):
        var label: String = desk.endpoint_name(terminal)
        if choices.is_empty():
            note.text = "无可采样 GPIO · "+label
        elif send.disabled:
            note.text = "多个 GPIO，请选择 · "+label
        else:
            note.text = label+"  →  "+gpio.text
    note.tooltip_text = note.text

func _send() -> void:
    if not send.disabled:
        ui.analyzer.bind_endpoint(channel.selected,terminal,gpio.get_selected_id())
