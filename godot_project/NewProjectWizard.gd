extends ConfirmationDialog

var host
var ids := []
var board := OptionButton.new()
var programming := OptionButton.new()
var template := OptionButton.new()
var summary := Label.new()
const Catalog := preload("res://ExperimentCatalog.gd")
const template_files := Catalog.TEMPLATES
var template_values := []

func setup(manager) -> void:
    host = manager
    title = "新建工程"
    ok_button_text = "创建工程"
    cancel_button_text = "取消"
    theme = manager.host.ui.root.theme
    size = Vector2(520,360)
    var root := VBoxContainer.new()
    root.add_theme_constant_override("separation",10)
    add_child(root)
    _row(root,"开发板",board)
    var registry = manager.host.desk.parts.boards
    ids = registry.entries.keys()
    for id in ids:
        board.add_item(registry.Profile.MCU.TARGET+"  ·  "+registry.entries[id].title)
    _row(root,"编程方式",programming)
    programming.add_item("C 源码工程  ·  可在工作台编辑和编译")
    programming.add_item("加载已编译程序  ·  选择 ELF 或 BIN")
    _row(root,"初始模板",template)
    for label in template_files:
        template.add_item(label)
        template_values.append(template_files[label])
    for key in Catalog.SOURCES:
        if key not in template_values:
            template.add_item(Catalog.details(key)[0])
            template_values.append(key)
    summary.custom_minimum_size.x = 440
    summary.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
    summary.add_theme_color_override("font_color",manager.host.ui.DIM)
    root.add_child(summary)
    board.item_selected.connect(_changed)
    programming.item_selected.connect(_changed)
    template.item_selected.connect(_changed)
    confirmed.connect(_create)
    canceled.connect(func(): hide())
    template.select(0)
    _changed(0)

func _row(parent: Control, label: String, picker: OptionButton) -> void:
    var row := HBoxContainer.new()
    row.add_theme_constant_override("separation",12)
    var caption := Label.new()
    caption.text = label
    caption.custom_minimum_size.x = 86
    row.add_child(caption)
    picker.size_flags_horizontal = Control.SIZE_EXPAND_FILL
    row.add_child(picker)
    parent.add_child(row)

func _changed(_index: int) -> void:
    template.disabled = programming.selected == 1
    var chosen := template.get_item_text(template.selected)
    var source := "将创建一个未保存的副本，原始示例不会被修改。"
    if programming.selected == 1:
        source = "创建后会打开固件选择器，支持 ELF 和 BIN。"
    elif chosen == "空白工程":
        source = "将创建空白 3D 工作台，之后可添加元件并接线。"
    summary.text = "目标：%s\n%s" % [board.get_item_text(board.selected),source]

func open() -> void:
    board.select(ids.find(host.desk.parts.board_id))
    _changed(0)
    popup_centered(Vector2i(520,360))

func _create() -> void:
    hide()
    host.create_from_wizard(programming.selected,template_values[template.selected],ids[board.selected])
