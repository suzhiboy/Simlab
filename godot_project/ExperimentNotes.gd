extends Window

var files
var heading := LineEdit.new()
var steps := TextEdit.new()
var expected := TextEdit.new()
var status: Label

func build(manager) -> void:
    hide()
    files = manager
    var ui = files.host.ui
    title = "实验说明与分享"
    theme = ui.root.theme
    exclusive = true
    transient = true
    close_requested.connect(hide)
    var panel := PanelContainer.new()
    panel.add_theme_stylebox_override("panel",ui.Design.popup_box())
    add_child(panel)
    panel.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
    var stack = ui._col(panel,10)
    ui._label(stack,"实验标题",16,ui.INK,ui.strong)
    heading.placeholder_text = "例如  ·  用 PC13 点亮指示灯"
    heading.max_length = 64
    stack.add_child(heading)
    for input in [steps,expected]:
        ui._label(stack,"操作步骤" if input==steps else "预期信号与验收方法",13,ui.DIM)
        input.placeholder_text = "填写接线位置和操作顺序" if input==steps else "填写引脚电平、波形或串口输出"
        input.wrap_mode = TextEdit.LINE_WRAPPING_BOUNDARY
        input.size_flags_vertical = Control.SIZE_EXPAND_FILL
        stack.add_child(input)
    status = ui._label(stack,"",12,ui.DIM)
    status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
    status.custom_minimum_size.y = 36
    var row = ui._row(stack,8)
    ui._button(row,"移除说明","trash","从当前工程中移除说明",func():
        files.instructions = {}
        files.check_changes()
        hide()
    ,"flat")
    ui._space(row)
    ui._button(row,"应用","copy","写入当前工程，保存后持久化",apply)
    ui._button(row,"应用并导出运行包","open","含固件和调试快照",apply.bind("export"),"primary")

func open() -> void:
    heading.text = files.instructions.get("title","")
    steps.text = files.instructions.get("steps","")
    expected.text = files.instructions.get("expected","")
    var board = files.desk.parts.boards.entries[files.desk.parts.board_id]
    status.text = "依赖  ·  "+board.title+"  "+board.version+"    /    外部板包需单独分享。导出使用已编译固件，应用后也可从工程菜单导出可重建源码包。"
    popup_centered(Vector2i(640,450))

func apply(action := "") -> void:
    var data := {"title":heading.text.strip_edges(),"steps":steps.text.strip_edges(),"expected":expected.text.strip_edges()}
    if not files.store.valid_instructions(data):
        status.text = "请填全三项，步骤和预期信号各限 4096 字。"
        return
    files.instructions = data
    files.check_changes()
    hide()
    if action:
        files.request(action)
