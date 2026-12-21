extends Window

const Profile := preload("res://BoardProfile.gd")
var ui
var source := OptionButton.new()
var keys := []
var mapping := {}
var selected := -1
var hint: Label
var output := FileDialog.new()

func build(workbench) -> void:
    hide()
    ui = workbench
    title = "端子编辑器"
    theme = ui.root.theme
    exclusive = true
    transient = true
    close_requested.connect(hide)
    var panel := PanelContainer.new()
    panel.add_theme_stylebox_override("panel",ui.Design.popup_box())
    add_child(panel)
    panel.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
    var stack = ui._col(panel,12)
    var head = ui._row(stack,12)
    ui._label(head,"排针映射",18,ui.INK,ui.strong)
    head.add_child(source)
    source.item_selected.connect(func(_i): reset_map())
    ui._space(head)
    ui._button(head,"重置","reset","还原所选板型",reset_map,"flat")
    ui._button(head,"导出 pins.json","copy","保存到板包源目录",func():
        output.current_file = "pins.json"
        output.popup_centered_ratio(0.85)
    ,"primary")
    for row in 2:
        ui._label(stack,"J%d    /    %s     ·     从左向右  1–10，11–20"%[row+1,"上排" if row==0 else "下排"],12,ui.DIM)
        var grid := GridContainer.new()
        grid.columns = 10
        stack.add_child(grid)
        for i in 20:
            var index := row*20+i
            var b := Button.new()
            b.toggle_mode = true
            b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
            b.custom_minimum_size.y = 50
            b.add_theme_font_size_override("font_size",13)
            b.add_theme_stylebox_override("pressed",ui._style(ui.Design.ACTIVE,4,4,4,ui.MINT))
            b.pressed.connect(swap.bind(index))
            grid.add_child(b)
            keys.append(b)
    ui._line(stack)
    hint = ui._label(stack,"",13,ui.DIM)
    hint.clip_text = true
    add_child(output)
    output.access = FileDialog.ACCESS_FILESYSTEM
    output.file_mode = FileDialog.FILE_MODE_SAVE_FILE
    output.filters = PackedStringArray(["*.json ; 排针映射"])
    output.file_selected.connect(save)

func open() -> void:
    if not source.item_count:
        var boards = ui.lab.parts.boards.entries
        for id in boards:
            if boards[id].pins.size()==40:
                source.add_item(boards[id].title)
                source.set_item_metadata(source.item_count-1,id)
        if not source.item_count:
            return
        reset_map()
    popup_centered(Vector2i(740,420))

func reset_map() -> void:
    mapping = ui.lab.parts.boards.entries[source.get_selected_metadata()].pins.duplicate()
    selected = -1
    redraw("依次点击两个端子交换功能，再次点击取消。灰色电源端子固定。")

func swap(index: int) -> void:
    if selected<0:
        selected = index
        redraw("已选择 "+Profile.terminal(index)+"    ·    请点击目标端子")
        return
    var first := Profile.terminal(selected)
    var second := Profile.terminal(index)
    var old: String = mapping[first]
    mapping[first] = mapping[second]
    mapping[second] = old
    selected = -1
    redraw("已取消选择" if first==second else "已交换   "+first+"   ↔   "+second+"    ·    导出后重新打包生效")

func redraw(message: String) -> void:
    hint.text = message
    for i in 40:
        var code: String = mapping[Profile.terminal(i)]
        keys[i].disabled = code in ["3V","G"]
        keys[i].set_pressed_no_signal(selected==i)
        keys[i].text = "%02d\n%s"%[i%20+1,code]
        keys[i].tooltip_text = Profile.terminal(i)+"   ·   "+code

func save(path: String) -> void:
    var store = ui.host.projects.store
    hint.text = "已导出   "+path.get_file() if store.write_json(path,mapping) else store.error
