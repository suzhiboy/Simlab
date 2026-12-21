extends CanvasLayer

const LabView := preload("res://LabView.gd")
const UartPanel := preload("res://UartPanel.gd")
const Scope := preload("res://Scope.gd")
const CodeEditor := preload("res://CodeEditor.gd")
const Design := preload("res://UiTheme.gd")
# Mirrors UiTheme tokens; local consts keep them usable as default arguments.
const INK := Color("eceef1")
const DIM := Color("9aa0a8")
const MUTE := Color("737b85")
const MINT := Color("5cb5a5")
const WARN := Color("d49f54")
const ERROR := Color("cf6969")
const BORDER := Color("23272e")
const PANEL := Color("16181c")
const BASE := Color("0c0d0f")
const ICONS := {
    "extensions":"<path d='M3 4h7v7H3zM3 14h7v7H3zM13 14h7v7h-7zM17 2l5 5-5 5-5-5z'/>",
    "close":"<path d='M6 6l12 12M6 18L18 6'/>",
    "split":"<rect x='3' y='4' width='18' height='16' rx='2'/><path d='M9 4v16'/>",
    "chip":"<rect x='5' y='5' width='14' height='14' rx='2'/><path d='M9 2v3m6-3v3M9 19v3m6-3v3M2 9h3m-3 6h3m14-6h3m-3 6h3M9 9h6v6H9z'/>",
    "open":"<path d='M3 18V5h7l2 3h8v3M3 19h16l3-8H6z'/>",
    "play":"<path fill='CURRENT' stroke='none' d='M7 4.5l12 7.5-12 7.5z'/>",
    "stop":"<rect x='6' y='6' width='12' height='12' rx='1.5' fill='CURRENT' stroke='none'/>",
    "help":"<circle cx='12' cy='12' r='9'/><path d='M9 9a3 3 0 1 1 5 2.3Q12 12 12 14m0 3v.2'/>",
    "reset":"<path d='M3 5v6h6M4 10a8 8 0 1 1 1 7'/>",
    "top":"<path d='M4 8V4h4m8 0h4v4M4 16v4h4m8 0h4v-4M7 9h10v6H7z'/>",
    "tag":"<path d='M3 3h9l10 10-9 9L3 12z'/><circle cx='8' cy='8' r='1.5'/>",
    "book":"<path d='M12 6q-4-3-10-1v14q6-2 10 1 4-3 10-1V5q-6-2-10 1v14'/>",
    "wave":"<path d='M2 13h5l3-10 4 18 3-10h5'/>",
    "terminal":"<rect x='2' y='4' width='20' height='16' rx='3'/><path d='M6 9l3 3-3 3m6 0h5'/>",
    "copy":"<rect x='8' y='8' width='12' height='13' rx='2'/><path d='M15 5V3H4v12h1'/>",
    "trash":"<path d='M3 6h18M9 6V3h6v3M6 6l1 15h10l1-15m-8 4v7m4-7v7'/>",
    "tick":"<path d='M5 12l5 5L20 7'/>",
    "mouse":"<rect x='5' y='2' width='14' height='20' rx='7'/><path d='M12 6v4'/>",
    "clock":"<circle cx='12' cy='12' r='9'/><path d='M12 7v5l4 2'/>",
    "cube":"<path d='M12 2l9 5v10l-9 5-9-5V7zM3 7l9 5 9-5m-9 5v10'/>",
    "up":"<path d='M6 15l6-6 6 6'/>",
    "down":"<path d='M6 9l6 6 6-6'/>"
}
var pin_trace := preload("res://PinTrace.gd").new()
var first_lab := preload("res://FirstLab.gd").new()
var extensions := preload("res://Extensions.gd").new()
var experiments := preload("res://ExperimentLibrary.gd").new()
var host: Node
var lab := LabView.new()
var scope := Scope.new()
var timing := preload("res://TimerPanel.gd").new()
var uart_panel := UartPanel.new()
var terminal := preload("res://SerialTerminal.gd").new()
var analyzer := preload("res://LogicAnalyzer.gd").new()
var uart_lesson := false
var uart_reviewed := false
var pin_detail: VBoxContainer
var uart_detail: VBoxContainer
var tx_first: Label
var tx_latest: Label
var tx_totals: Label
var diagnose: Button
var switch_demo: Button
var monitor_title: Label
var stat_left: Label
var stat_right: Label
var pwm := false
var root := VBoxContainer.new()
var mono := Design.mono_font()
var strong := Design.ui_font(600)
var serial := RichTextLabel.new()
var empty := Label.new()
var board_label := Label.new()
var status := Label.new()
var pin := Label.new()
var edge_count := Label.new()
var interval := Label.new()
var file_label := Label.new()
var badge := Label.new()
var build_run_button: Button
var run_button: Button
var stop_button: Button
var debug_button: Button
var debug_activity: Button
var debug_explorer: Button
var open_button: Button
var example: Button
var help := PopupPanel.new()
var inspector := PopupPanel.new()
var incidents := AcceptDialog.new()
var access_log := TextEdit.new()
var access_button: Button
var registers := {}
var register_labels := {}
var descriptions = preload("res://RegisterDescriptions.cs").new()
var diagnostic_labels := []
var history := Label.new()
var lesson_heading: Label
var library := preload("res://PartLibrary.gd").new()
var code_editor := CodeEditor.new()
var dock := preload("res://OutputDock.gd").new()
var stage := Control.new()
var source_tab: Button
var scene_tab: Button
var side_button: Button
var monitor_button: Button
var monitor_hidden := false
var sidebar: PanelContainer
var activity_bar: PanelContainer
var explorer: PanelContainer
var workspace_title: Label
var explorer_project_caption: Label
var explorer_items: Array[Button] = []
var explorer_empty: VBoxContainer
var explorer_files: VBoxContainer
var explorer_target: Label
var explorer_generation := -1
var explorer_path := ""
var project_menu := MenuButton.new()
var project_caption := Label.new()
var wire_button: Button
var auto_wire := preload("res://AutoWire.gd").new()
var wire_actions: HBoxContainer
var wire_serial: Button
var view_actions: HBoxContainer
var view_hint: Label
const VIEW_HINT := "左键旋转 · 右键平移 · 滚轮缩放 · 悬停引脚"
const WIRE_HINT := "单击端子测量 · 拖动接线 · 右击拆线 · Shift 多选 · Esc 取消"
var tag_button: Button
var steps := []
var intro: VBoxContainer
var guide_title: Label
var collapse: Button
var notice := Label.new()
var log_caption := Label.new()
var uart_count := Label.new()
var dot := ColorRect.new()

func _style(bg: Color, radius := 0, x := 0, y := 0, border := Color.TRANSPARENT) -> StyleBoxFlat:
    return Design.box(bg, radius, x, y, border)

func _icon(key: String, tint := DIM, pixels := 16) -> ImageTexture:
    var color_hex := tint.to_html(false)
    var body: String = ICONS[key].replace("CURRENT", "#" + color_hex)
    var svg := "<svg xmlns='http://www.w3.org/2000/svg' width='24' height='24' fill='none' stroke='#%s' stroke-width='1.6' stroke-linejoin='round' stroke-linecap='round'>%s</svg>" % [color_hex, body]
    var img := Image.new()
    img.load_svg_from_string(svg, pixels/24.0)
    return ImageTexture.create_from_image(img)

func _glyph(parent: Control, key: String, tint := MUTE, pixels := 16) -> void:
    var pic := TextureRect.new()
    pic.texture = _icon(key,tint,pixels)
    pic.stretch_mode = TextureRect.STRETCH_KEEP_CENTERED
    parent.add_child(pic)

func _panel(parent: Control, style: StyleBox) -> PanelContainer:
    var panel := PanelContainer.new()
    panel.add_theme_stylebox_override("panel",style)
    parent.add_child(panel)
    return panel

func _row(parent: Control, gap := 8) -> HBoxContainer:
    var box := HBoxContainer.new()
    box.add_theme_constant_override("separation",gap)
    parent.add_child(box)
    return box

func _col(parent: Node, gap := 8) -> VBoxContainer:
    var box := VBoxContainer.new()
    box.add_theme_constant_override("separation",gap)
    parent.add_child(box)
    return box

func _space(parent: Control) -> void:
    var spacer := Control.new()
    spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
    parent.add_child(spacer)

func _line(parent: Control, vertical := false) -> void:
    var line := ColorRect.new()
    line.color = BORDER
    line.custom_minimum_size = Vector2(1,18) if vertical else Vector2(0,1)
    if vertical:
        line.size_flags_vertical = Control.SIZE_SHRINK_CENTER
    parent.add_child(line)

func _label(parent: Control, value: String, pixels := 13, tint := DIM, face: Font = null, item := Label.new()) -> Label:
    item.text = value
    item.add_theme_font_size_override("font_size",pixels)
    item.add_theme_color_override("font_color",tint)
    if face:
        item.add_theme_font_override("font",face)
    parent.add_child(item)
    return item

func _button(parent: Control, title: String, key: String, hint: String, callback: Callable, kind := "normal") -> Button:
    var b := Button.new()
    var primary := kind == "primary"
    var flat := kind == "flat"
    var tint := Design.CTA_TEXT if primary else (DIM if flat else INK)
    var hover_tint := Design.CTA_TEXT if primary else INK
    var bg := Design.CTA if primary else (Color.TRANSPARENT if flat else Design.CARD)
    var pad := 7 if flat else (12 if title else 8)
    b.text = title
    b.icon = _icon(key, tint if primary else DIM, 15)
    b.tooltip_text = hint
    b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
    b.custom_minimum_size.y = 26 if flat else 28
    b.size_flags_vertical = Control.SIZE_SHRINK_CENTER
    b.add_theme_constant_override("h_separation", 6)
    b.add_theme_font_size_override("font_size", 13)
    var edge := Color.TRANSPARENT if primary or flat else Color("262a31")
    b.add_theme_stylebox_override("normal", _style(bg, 4, pad, 3, edge))
    b.add_theme_stylebox_override("hover", _style(Design.CTA_HOVER if primary else Design.HOVER, 4, pad, 3, Color.TRANSPARENT if primary or flat else Design.LINE_STRONG))
    b.add_theme_stylebox_override("pressed", _style(Design.CTA_PRESSED if primary else Design.ACTIVE, 4, pad, 3, Color.TRANSPARENT if primary or flat else Design.LINE_STRONG))
    b.add_theme_stylebox_override("disabled", _style(Color.TRANSPARENT if flat else Color("15171b"), 4, pad, 3, Color.TRANSPARENT if flat else Color("1f2329")))
    b.add_theme_stylebox_override("focus", _style(Color.TRANSPARENT, 4, pad, 3, Color(Design.ACCENT, 0.5)))
    b.add_theme_color_override("font_color", tint)
    for state in ["_hover", "_pressed", "_focus", "_hover_pressed"]:
        b.add_theme_color_override("font" + state + "_color", hover_tint)
    b.add_theme_color_override("font_disabled_color", Color("525861"))
    b.add_theme_color_override("icon_disabled_color", Color("434850"))
    b.pressed.connect(callback)
    parent.add_child(b)
    return b

func build(controller: Node) -> void:
    host = controller
    root.theme = Design.build_theme()
    add_child(root)
    root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
    root.add_theme_constant_override("separation",0)
    _titlebar()
    _line(root)
    _commandbar()
    _line(root)
    var body := _row(root,0)
    body.size_flags_vertical = Control.SIZE_EXPAND_FILL
    activity_bar = _panel(body, _style(Design.BG, 0, 3, 8))
    activity_bar.custom_minimum_size.x = 46
    _activity_bar(activity_bar)
    _line(body, true)
    body.get_child(-1).size_flags_vertical = Control.SIZE_FILL
    explorer = _panel(body, _style(PANEL, 0))
    explorer.custom_minimum_size.x = 220
    _project_explorer(explorer)
    _line(body, true)
    body.get_child(-1).size_flags_vertical = Control.SIZE_FILL
    body.add_child(library)
    library.hide()
    var center := _col(body, 0)
    center.size_flags_horizontal = Control.SIZE_EXPAND_FILL
    var tabs := _row(_panel(center, _style(PANEL, 0, 6, 3)), 4)
    side_button = _button(tabs,"","split","收起或展开工程资源",func(): explorer.visible = not explorer.visible,"flat")
    scene_tab = _button(tabs,"3D 场景","cube","返回电路工作台",show_scene,"flat")
    source_tab = _button(tabs,"源码","copy","编辑当前源码",code_editor.open,"flat")
    _space(tabs)
    monitor_button = _button(tabs,"","wave","收起或展开监测栏",_toggle_monitor,"flat")
    _line(center)
    _viewer(center)
    center.add_child(code_editor)
    code_editor.setup(host)
    code_editor.hide()
    center.add_child(dock)
    dock.setup(self)
    _line(body,true)
    body.get_child(-1).size_flags_vertical = Control.SIZE_FILL
    sidebar = _panel(body,_style(PANEL))
    sidebar.custom_minimum_size.x = 342
    var stack := _col(sidebar,0)
    _lesson(stack)
    _line(stack)
    _monitor(stack)
    _line(stack)
    _terminal(stack)
    _line(root)
    _footer()
    _guide()
    _build_inspector()
    add_child(uart_panel)
    add_child(terminal)
    terminal.build(self)
    add_child(analyzer)
    analyzer.build(self)
    extensions.hide()
    add_child(extensions)
    extensions.build(self)
    add_child(experiments)
    experiments.build(self)
    add_child(auto_wire)
    auto_wire.setup(self)
    code_editor.visibility_changed.connect(_update_workspace)
    _update_workspace()
    uart_panel.build(self)
    uart_panel.about_to_popup.connect(_review_uart)

func _activity_bar(parent: Control) -> void:
    var col := _col(parent,5)
    col.add_theme_constant_override("separation",4)
    var top := _col(col,4)
    _activity_button(top,"open","工程","explorer")
    _activity_button(top,"cube","元件","components")
    _activity_button(top,"copy","代码","code")
    debug_activity = _activity_button(top,"chip","调试","debug")
    _activity_button(top,"extensions","扩展管理器","extensions")
    _activity_button(top,"terminal","终端","terminal")
    _space(col)
    _activity_button(col,"help","帮助","help")

func _activity_button(parent: Control, key: String, hint: String, action: String) -> Button:
    var b := Button.new()
    b.icon = _icon(key,DIM,17)
    b.tooltip_text = hint
    b.custom_minimum_size = Vector2(38,36)
    b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
    b.add_theme_stylebox_override("normal",_style(Color.TRANSPARENT,4,4,4))
    b.add_theme_stylebox_override("hover",_style(Design.HOVER,4,4,4))
    b.add_theme_stylebox_override("pressed",_style(Design.ACTIVE,4,4,4,MINT))
    b.add_theme_stylebox_override("focus",_style(Color.TRANSPARENT,4,4,4,Color(MINT,0.5)))
    b.pressed.connect(_select_workspace.bind(action))
    parent.add_child(b)
    return b

func _project_explorer(parent: Control) -> void:
    var col := _col(parent,0)
    var head := _row(_panel(col,_style(PANEL,0,14,11)),6)
    workspace_title = _label(head,"工程资源",12,INK,strong)
    _space(head)
    _button(head,"","reset","刷新工程视图",_refresh_explorer,"flat")
    _line(col)
    var scroll := ScrollContainer.new()
    scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
    scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
    scroll.add_theme_stylebox_override("panel", _style(Color.TRANSPARENT, 0, 10, 7))
    col.add_child(scroll)
    var body := _col(scroll, 7)
    body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
    body.add_child(pin_trace)
    pin_trace.setup(self)
    body.add_child(first_lab)
    first_lab.setup(self)
    var project := _col(_panel(body,_style(BASE,5,11,10,Design.LINE)),5)
    project.add_theme_constant_override("separation",4)
    _label(project,"当前工程",10,MUTE)
    explorer_project_caption = _label(project,"未命名工程",12,INK,mono)
    explorer_project_caption.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
    explorer_project_caption.mouse_filter = Control.MOUSE_FILTER_STOP
    _line(project)
    _label(project,"构建目标",10,MUTE)
    explorer_target = _label(project,"",12,MINT,mono)
    explorer_target.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
    explorer_target.mouse_filter = Control.MOUSE_FILTER_STOP
    explorer_empty = _col(project,2)
    _explorer_action(explorer_empty,"新建工程", "选择开发板、编程方式和模板", func(): host.projects.request("new"))
    _explorer_action(explorer_empty,"导入源码并编译", "选择 .c 或 .simfw，编译成功后关联", func(): host.projects.request("target"))
    _explorer_action(explorer_empty,"导入工程包", "打开已导出的工程包", func(): host.projects.request("import"))
    explorer_files = _col(project,1)
    _line(project)
    _label(project,"常用操作",10,MUTE)
    _explorer_action(project,"元器件库", "添加面包板、LED、按键和传感器", func(): _select_workspace("components"))
    _explorer_action(project,"代码编辑器", "编辑当前工程源码并使用 C 补全", func(): _select_workspace("code"))
    _explorer_action(project,"编译并运行", "保存代码、编译并启动模拟", func(): host.projects.request("run_build"))
    debug_explorer = _explorer_action(project,"调试器", "查看寄存器、断点和单步执行", func(): _select_workspace("debug"))
    var tip := _col(_panel(body, Design.callout(MINT, Design.CARD, 4, 11, 9)), 4)
    _label(tip,"开始使用",11,INK,strong)
    _label(tip,"点击源码文件开始编辑。进入元器件库搭建电路。\n接线完成后打开代码编辑器，按 Ctrl+Shift+B 编译并运行。",11,DIM).autowrap_mode = TextServer.AUTOWRAP_WORD_SMART

func _explorer_action(parent: Control, title: String, hint: String, callback: Callable) -> Button:
    var b := Button.new()
    b.clip_text = true
    b.text = title
    b.tooltip_text = hint
    b.alignment = HORIZONTAL_ALIGNMENT_LEFT
    b.custom_minimum_size.y = 28
    b.add_theme_font_size_override("font_size",12)
    b.add_theme_color_override("font_color",INK)
    b.add_theme_color_override("font_hover_color",Color.WHITE)
    b.add_theme_stylebox_override("normal",_style(Color.TRANSPARENT,3,7,3))
    b.add_theme_stylebox_override("hover",_style(Design.HOVER,3,7,3,Design.LINE))
    b.add_theme_stylebox_override("pressed",_style(Design.ACTIVE,3,7,3,MINT))
    b.pressed.connect(callback)
    parent.add_child(b)
    return b

func _select_workspace(action: String) -> void:
    match action:
        "explorer":
            explorer.visible = not explorer.visible
            if explorer.visible:
                _refresh_explorer()
        "extensions": extensions.open()
        "components": open_library()
        "code": code_editor.open()
        "debug": host._open_debugger()
        "terminal": dock.select_page(2)
        "help": show_help()

func sync_explorer(caption: String, current: String, target: String, generation: int) -> void:
    explorer_project_caption.text = caption
    explorer_project_caption.tooltip_text = current if current else caption
    if generation!=explorer_generation or target!=explorer_path:
        _refresh_explorer()

func _refresh_explorer() -> void:
    explorer_generation = host.projects.generation
    explorer_path = host.projects.target
    explorer_target.text = explorer_path.get_file() if explorer_path else "尚未关联源码"
    explorer_target.tooltip_text = explorer_path
    for child in explorer_files.get_children():
        explorer_files.remove_child(child)
        child.queue_free()
    explorer_items.clear()
    var files := code_editor.source_files(explorer_path)
    explorer_empty.visible = files.is_empty()
    explorer_files.visible = not files.is_empty()
    if explorer_path and files.is_empty():
        explorer_target.text = "无法读取 · "+explorer_path.get_file()
    var base := explorer_path.get_base_dir().trim_suffix("/")+"/"
    var group := ""
    for path in files:
        var heading := "头文件" if path.get_extension().to_lower()=="h" else "源文件"
        if heading!=group:
            group = heading
            _label(explorer_files,group,10,MUTE)
        var item := _explorer_action(explorer_files,path.trim_prefix(base),path,code_editor.open.bind(path))
        item.add_theme_font_override("font",mono)
        if not FileAccess.file_exists(path):
            item.text = "缺失 · "+item.text
            item.tooltip_text = "找不到文件，恢复后请刷新工程资源。\n"+path
            item.disabled = true
        explorer_items.append(item)

func _review_uart() -> void:
    if uart_lesson and registers.has("first_uart"):
        uart_reviewed = true
        host.progress_dirty = true

func _titlebar() -> void:
    var bar := _row(_panel(root,_style(Design.BG,0,16,0)),10)
    bar.custom_minimum_size.y = 36
    var brand := _row(bar,8)
    _glyph(brand,"chip",MINT,17)
    _label(brand,"SimLab",13,INK,strong)
    _line(bar,true)
    project_menu.text = "工程  ▾"
    project_menu.add_theme_font_override("font",Design.ui_font(400))
    project_menu.add_theme_font_size_override("font_size",13)
    project_menu.add_theme_color_override("font_color",DIM)
    project_menu.add_theme_color_override("font_hover_color",INK)
    project_menu.add_theme_color_override("font_pressed_color",INK)
    project_menu.add_theme_stylebox_override("normal",_style(Color.TRANSPARENT,4,7,3))
    project_menu.add_theme_stylebox_override("hover",_style(Design.HOVER,4,7,3))
    project_menu.add_theme_stylebox_override("pressed",_style(Design.ACTIVE,4,7,3))
    project_menu.size_flags_vertical = Control.SIZE_SHRINK_CENTER
    project_menu.tooltip_text = "工程管理、恢复与编辑历史"
    var popup := project_menu.get_popup()
    var menu_box := _style(PANEL,6,6,6,Design.LINE_STRONG)
    menu_box.shadow_color = Design.SHADOW
    menu_box.shadow_size = 16
    menu_box.shadow_offset = Vector2(0, 6)
    popup.add_theme_stylebox_override("panel",menu_box)
    popup.add_theme_stylebox_override("hover",_style(Design.HOVER,4,6,4))
    popup.add_theme_stylebox_override("separator",_style(BORDER,0,0,1))
    popup.add_theme_color_override("font_color",INK)
    popup.add_theme_color_override("font_separator_color",MUTE)
    popup.add_theme_constant_override("v_separation",7)
    brand.add_child(project_menu)
    _button(bar,"实验库","book","打开内置实验副本",experiments.open,"flat")
    _button(bar,"元器件库","cube","打开元器件库和接线面板",open_library,"flat")
    _button(bar,"代码编辑器","copy","在模拟器内编辑当前工程的 C 源码",code_editor.open,"flat")
    open_button = _button(bar,"加载已编译程序","open","选择已编译的 ELF 或 BIN 文件。ELF 支持源码调试，BIN 只包含程序镜像。",host._choose,"flat")
    _space(bar)
    dot.custom_minimum_size = Vector2(6,6)
    dot.size_flags_vertical = Control.SIZE_SHRINK_CENTER
    dot.draw.connect(func(): dot.draw_circle(Vector2(3,3),3,Color.WHITE,true,-1,true))
    dot.color = Color.TRANSPARENT
    bar.add_child(dot)
    _label(bar,"",12,INK,mono,file_label)
    file_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
    file_label.mouse_filter = Control.MOUSE_FILTER_STOP
    file_label.custom_minimum_size.x = 132
    file_label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
    _label(bar,"示例",10,MUTE,null,badge)
    badge.size_flags_vertical = Control.SIZE_SHRINK_CENTER
    badge.add_theme_stylebox_override("normal",_style(Design.CARD,3,6,2,Design.LINE))
    _label(bar,"就绪",12,MINT,null,status)
    status.size_flags_vertical = Control.SIZE_SHRINK_CENTER
    _space(bar)
    _button(bar,"使用指南","help","打开帮助   F1",show_help,"flat")

func _commandbar() -> void:
    var bar := _row(_panel(root,_style(PANEL,0,16,0)),6)
    bar.custom_minimum_size.y = 44
    build_run_button = _button(bar,"编译并运行","play","保存源码，编译成功后运行   Ctrl+Shift+B",host.projects.request.bind("run_build"))
    run_button = _button(bar,"运行","play","运行所选固件并重置上一轮记录   F5",host._start,"primary")
    run_button.custom_minimum_size.x = 82
    stop_button = _button(bar,"停止","stop","停止仿真并保留记录   Shift+F5",host._stop)
    stop_button.custom_minimum_size.x = 72
    debug_button = _button(bar,"调试","chip","打开调试器，运行中的固件会暂停   F8",host._open_debugger)
    _line(bar,true)
    wire_button = _button(bar,"接线 F7","wave","进入外接 LED 和探针实验",toggle_wiring,"flat")
    view_actions = _row(bar,2)
    tag_button = _button(view_actions,"标注","tag","显示或隐藏元件说明",_toggle_tags,"flat")
    tag_button.toggle_mode = true
    tag_button.button_pressed = true
    _button(view_actions,"俯视","top","从正上方查看引脚",lab.reset.bind(true),"flat")
    _button(view_actions,"复位","reset","恢复初始视角   R",lab.reset,"flat")
    wire_actions = _row(bar,2)
    wire_actions.hide()
    _button(wire_actions,"自动布线","wave","分配信号脚、预览补接或整理已有导线",auto_wire.open,"flat")
    _button(wire_actions,"示范","wave","替换当前接线。A 接 3.3 V，K 和探针接 PC13",func(): lab.wiring.example(),"flat")
    _button(wire_actions,"清空","trash","移除所有接线",func(): lab.wiring.clear(),"flat")
    wire_serial = _button(bar,"串口收发","terminal","向 USART1 发送数据",terminal.open,"flat")
    wire_serial.hide()
    _space(bar)
    _button(bar,"定时器 F3","wave","查看 TIM2 至 TIM4 波形、SysTick 和中断计数",timing.open,"flat")
    _button(bar,"寄存器 F2","chip","查看时钟、GPIO 和 USART1 配置",show_inspector,"flat")

func _viewer(parent: Control) -> void:
    stage.size_flags_vertical = Control.SIZE_EXPAND_FILL
    stage.clip_contents = true
    stage.size_flags_horizontal = Control.SIZE_EXPAND_FILL
    parent.add_child(stage)
    stage.add_child(lab)
    lab.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
    var bottom := _row(stage,8)
    bottom.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE)
    bottom.offset_left = 22
    bottom.offset_top = -42
    bottom.offset_right = -20
    bottom.offset_bottom = -14
    _glyph(bottom,"mouse",MUTE,14)
    view_hint = _label(bottom,VIEW_HINT,12,MUTE)
    view_hint.size_flags_horizontal = Control.SIZE_EXPAND_FILL
    view_hint.clip_text = true
    view_hint.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
    lab.pin_hovered.connect(func(description):
        view_hint.text = WIRE_HINT if lab.editing else (description if description else VIEW_HINT)
        view_hint.add_theme_color_override("font_color",MINT if description else MUTE)
    )
    _label(bottom,"100%",11,MUTE,mono,log_caption)
    lab.zoom_changed.connect(func(): log_caption.text = "%d%%" % roundi(lab.zoom*100))
    stage.add_child(notice)
    notice.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE)
    notice.grow_vertical = Control.GROW_DIRECTION_BEGIN
    notice.offset_left = 20
    notice.offset_right = -20
    notice.offset_bottom = -50
    notice.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
    notice.hide()
    notice.visibility_changed.connect(_reserve_notice)
    notice.resized.connect(_reserve_notice)

func _toggle_monitor() -> void:
    monitor_hidden = not monitor_hidden
    sidebar.visible = not monitor_hidden

func show_scene() -> void:
    code_editor.hide()

func _update_workspace() -> void:
    var editing := code_editor.visible
    stage.visible = not editing
    monitor_button.visible = not editing and not lab.editing
    sidebar.visible = monitor_button.visible and not monitor_hidden
    library.visible = not editing and lab.editing
    wire_actions.visible = not editing and lab.editing and not host.desk.interactive
    view_actions.visible = not editing and not lab.editing
    wire_serial.visible = not editing and lab.editing
    for tab in [scene_tab,source_tab]:
        var selected: bool = (tab==source_tab)==editing
        var style := _style(BASE if selected else Color.TRANSPARENT,0,11,5,MINT)
        style.set_border_width_all(0)
        style.border_width_bottom = 2 if selected else 0
        tab.add_theme_stylebox_override("normal",style)
        tab.add_theme_color_override("font_color",INK if selected else DIM)
        tab.icon = _icon("copy" if tab==source_tab else "cube", MINT if selected else MUTE, 15)
    wire_button.text = "接线 F7" if editing or not lab.editing else "返回 F7"
    if editing:
        lab.cancel_drag()
        host.desk.release_all()
    else:
        code_editor.editor.cancel_code_completion()
        code_editor.editor.release_focus()

func open_library() -> void:
    show_scene()
    library.setup(self)
    if not lab.editing and lab.wiring:
        toggle_wiring()
    library.visible = true
    if library.column:
        library.column.visible = true

func toggle_wiring() -> void:
    if code_editor.visible:
        show_scene()
        if lab.editing:
            return
    if lab.editing:
        host.desk.set_mode(false)
    lab.set_editing(not lab.editing)
    _update_workspace()
    if lab.editing:
        library.setup(self)
        library.mode_changed()
    view_hint.text = WIRE_HINT if lab.editing else VIEW_HINT

func show_notice(text: String, info := false) -> void:
    if code_editor.visible:
        code_editor.status.text = text
    notice.add_theme_color_override("font_color", INK if info else Color("e5a3a3"))
    notice.add_theme_stylebox_override("normal", Design.callout(MINT if info else ERROR, Color("171a1f"), 4, 14, 9))
    notice.text = text
    notice.show()

func _reserve_notice() -> void:
    lab.reserved_bottom = 60+notice.size.y if notice.visible else 48.0
    if lab.board:
        lab.overlay.queue_redraw()

func _toggle_tags() -> void:
    lab.annotated = tag_button.button_pressed
    if lab.board:
        lab.overlay.queue_redraw()

func _section(parent: Control, key: String, title: String) -> HBoxContainer:
    var row := _row(parent,7)
    _glyph(row,key,MUTE,15)
    _label(row,title,13,INK,strong)
    _space(row)
    return row

func _lesson(stack: Control) -> void:
    var col := _col(_panel(stack,_style(PANEL,0,16,13)),10)
    var title := _section(col,"book","入门实验")
    lesson_heading = title.get_child(1)
    guide_title = _label(title,"",11,MUTE)
    switch_demo = _button(title,"PWM 实验","wave","切换内置实验，切换后按 F5 启动",host._switch_demo,"flat")
    collapse = _button(title,"","up","收起或展开实验步骤",_toggle_lesson,"flat")
    intro = _col(col,8)
    for i in 3:
        var row := _row(intro,9)
        var step := _label(row,str(i+1),11,MINT,strong)
        step.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
        step.custom_minimum_size = Vector2(19,19)
        step.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
        var desc := _label(row,"",13,INK)
        steps.append([step,desc])
    example = _button(intro,"载入闪灯示例","open","切换回内置示例，不会自动运行",host._example)
    example.hide()

func _toggle_lesson() -> void:
    intro.visible = not intro.visible
    collapse.icon = _icon("up" if intro.visible else "down")

func progress(demo: bool, boot: bool, blink: bool, uart: bool) -> void:
    var diagnosing := not demo and not registers.is_empty()
    switch_demo.text = "闪灯实验" if pwm or uart_lesson else "PWM 实验"
    switch_demo.visible = demo
    switch_demo.disabled = host.active or host.mcu == null
    lesson_heading.text = "外设检查" if diagnosing else "入门实验"
    guide_title.text = "" if demo else "自定义固件"
    example.visible = not demo
    var lines := ["点击「运行」启动示例","观察 PC13 板载灯交替亮灭","查看串口中的 LED ON / OFF"]
    if not demo:
        lines = ["已选择本地固件，请核对目标芯片","点击「运行」启动固件","按 F2 查看外设配置与寄存器"]
    elif boot:
        lines[0] = "示例已启动"
        if blink:
            lines[1] = "已检测到 PC13 交替变化"
        if uart:
            lines[2] = "已收到 LED ON 和 LED OFF"
    var done := [boot,blink,uart] if demo else [true,boot,false]
    if pwm:
        lines = ["运行后观察 PA0 的 1 kHz 波形","SysTick 每 0.5 秒切换占空比","按 F3 查看 TIM3 中断计数"]
        done = [boot and timing.views[0].count>2, registers.get("SYST_IRQ",0)>=500,registers.get("TIM3_IRQ",0)>0]
        if done[0]:
            lines[0] = "PA0 正在输出 PWM" if host.active else "已记录 PA0 波形"
        if done[1]:
            lines[1] = "SysTick 已触发占空比切换"
        if done[2]:
            lines[2] = "TIM3 已触发中断，按 F3 查看"
    if uart_lesson:
        lesson_heading.text = "串口排障"
        lines = ["按 F5 运行，预期发送 ?OK","观察串口，首个问号去了哪里？","按 F4 对比受阻时和当前的 TE 位"]
        done = [boot,registers.get("sent_tx",0) >= 4,uart_reviewed]
        if boot:
            lines[0] = "实验已启动，目标输出 ?OK"
        if done[1]:
            lines[1] = "仅收到 OK，首个问号未发出"
        if done[2]:
            lines[2] = "已查看诊断，可重启到断点验证"
    if diagnosing:
        var checks := _checks()
        for i in 3:
            lines[i] = checks[i][0]
            done[i] = checks[i][1]
    for i in 3:
        var step: Label = steps[i][0]
        var desc: Label = steps[i][1]
        var current := i == done.find(false)
        var tint := MINT if current or done[i] else DIM
        var warning: bool = diagnosing and not done[i]
        if warning:
            current = false
            tint = WARN
        step.text = "!" if warning else ("✓" if done[i] else str(i+1))
        step.add_theme_color_override("font_color",Design.ACCENT_TEXT if current else (MUTE if done[i] else tint))
        step.add_theme_stylebox_override("normal",_style(MINT if current else Color.TRANSPARENT,4,0,0,MINT if current else (WARN if warning else Design.LINE_STRONG)))
        desc.text = lines[i]
        desc.add_theme_color_override("font_color",WARN if warning else (INK if current else DIM))

func _monitor(stack: Control) -> void:
    var col := _col(_panel(stack,_style(PANEL,0,16,12)),10)
    var title := _section(col,"wave","引脚监测")
    monitor_title = title.get_child(1)
    _button(title,"寄存器  F2","chip","查看时钟、GPIO 和 USART1 配置",show_inspector,"flat")
    uart_detail = _col(col,8)
    var path := _row(uart_detail)
    _label(path,"USART1",12,INK,mono)
    _space(path)
    _label(path,"PA9   ·   串口 TX",11,MUTE)
    var body := _col(_panel(uart_detail,_style(BASE,4,11,9,Design.LINE)),7)
    for title_text in ["首次受阻","最近采样"]:
        var bar := _row(body)
        _label(bar,title_text,11,DIM)
        _space(bar)
        var value := _label(bar,"—",12,INK,mono)
        if title_text == "首次受阻":
            tx_first = value
            _line(body)
        else:
            tx_latest = value
    tx_totals = _label(uart_detail,"",11,MUTE)
    pin_detail = _col(col,10)
    var row := _row(pin_detail)
    _label(row,"PC13",13,INK,mono)
    _label(row,"低电平点亮",11,MUTE)
    _space(row)
    _label(row,"等待变化",12,DIM,null,pin)
    scope.font = mono
    var chart := _panel(pin_detail,_style(BASE,4,0,0,Design.LINE))
    chart.add_child(scope)
    add_child(timing)
    timing.build(self,chart)
    var stats := _row(pin_detail,6)
    stat_left = _label(stats,"变化次数",11,MUTE)
    _label(stats,"0",12,INK,mono,edge_count)
    _space(stats)
    stat_right = _label(stats,"上次间隔",11,MUTE)
    _label(stats,"—",12,INK,mono,interval)

func choose_monitor(show_pwm: bool) -> void:
    pwm = show_pwm
    scope.visible = not pwm
    timing.views[0].visible = pwm
    pin_detail.visible = not uart_lesson
    uart_detail.visible = uart_lesson
    monitor_title.text = "发送状态" if uart_lesson else ("PA0 波形" if pwm else "引脚监测")
    stat_left.text = "频率" if pwm else "变化次数"
    stat_right.text = "占空比" if pwm else "上次间隔"
    lab.set_pwm(pwm)

func refresh_timing() -> void:
    if timing.visible:
        timing.refresh()
    if pwm:
        var m := timing.metrics(0,0)
        edge_count.text = m[0]
        interval.text = m[1]

func _terminal(stack: Control) -> void:
    var panel := _panel(stack,_style(PANEL,0,16,12))
    panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
    var col := _col(panel,8)
    var title := _section(col,"terminal","串口")
    _button(title,"收发","terminal","向 USART1 发送数据或载入串口控灯实验",terminal.open,"flat")
    diagnose = _button(title,"诊断 F4","chip","对比首次受阻和当前的串口配置，载入排障实验",uart_panel.open,"flat")
    _button(title,"","copy","复制当前串口记录",host._copy,"flat")
    _button(title,"","trash","清空显示，不会中断仿真",host._clear,"flat")
    var box := _panel(col,_style(BASE,4,10,8,Design.LINE))
    box.size_flags_vertical = Control.SIZE_EXPAND_FILL
    box.custom_minimum_size.y = 62
    serial.scroll_following = true
    serial.bbcode_enabled = false
    serial.selection_enabled = true
    serial.context_menu_enabled = true
    serial.add_theme_font_override("normal_font",mono)
    serial.add_theme_font_size_override("normal_font_size",13)
    serial.add_theme_constant_override("line_separation",4)
    serial.add_theme_color_override("default_color",Color("c4d0ce"))
    box.add_child(serial)
    _label(box,"等待串口输出",12,MUTE,null,empty)
    empty.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
    empty.mouse_filter = Control.MOUSE_FILTER_IGNORE
    var foot := _row(col)
    _label(foot,"USART1  /  TX",11,MUTE,mono)
    _space(foot)
    _label(foot,"0 B",11,MUTE,mono,uart_count)

func _footer() -> void:
    var foot := _row(_panel(root,_style(Design.BG,0,16,0)),10)
    foot.custom_minimum_size.y = 26
    _glyph(foot,"cube",MUTE,13)
    _label(foot,"STM32F103C8T6  ·  Blue Pill",11,DIM,null,board_label)
    _line(foot,true)
    _label(foot,"",11,MUTE,null,project_caption)
    project_caption.custom_minimum_size.x = 120
    project_caption.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
    project_caption.mouse_filter = Control.MOUSE_FILTER_STOP
    _space(foot)
    _button(foot,"逻辑分析仪 F12","wave","查看四路数字信号",analyzer.open,"flat")
    _label(foot,"Flash 64 KB  /  SRAM 20 KB",11,MUTE)
    _line(foot,true)
    _glyph(foot,"clock",MUTE,13)
    _label(foot,"虚拟时间    72 条指令 / µs",11,MUTE)
    _line(foot,true)
    _label(foot,"简化模型",11,MUTE)

func _checks() -> Array:
    if registers.is_empty():
        return [["运行固件后显示 PC13 配置",false],["等待串口配置",false],["等待 TX 引脚配置",false]]
    var clocks: int = registers.RCC_APB2ENR
    var reset: int = registers.RCC_APB2RSTR
    var mode: int = (registers.GPIOC_CRH >> 20) & 15
    var pc := ["PC13 已配置通用输出",true]
    if reset & 16:
        pc = ["GPIOC 处于复位状态",false]
    elif not (clocks & 16):
        pc = ["GPIOC 时钟关闭，寄存器不可写",false]
    elif not (mode & 3) or mode & 8:
        pc = ["PC13 未配置为通用输出",false]
    var config := UartPanel.conditions(registers)
    var tx := ["USART1 已使能发送",true]
    if not config[0][1]:
        tx = ["USART1 " + str(config[0][0]),false]
    elif not config[1][1]:
        tx = ["USART1 未使能（UE = 0）",false]
    elif not config[2][1]:
        tx = ["USART1 发送关闭（TE = 0）",false]
    return [pc,tx,config[3]]

func _build_inspector() -> void:
    add_child(inspector)
    inspector.theme = root.theme
    inspector.add_theme_stylebox_override("panel",Design.popup_box())
    var col := _col(inspector,10)
    var header := _section(col,"chip","外设寄存器")
    access_button = _button(header,"访问诊断","chip","查看 ADC1、I2C1、SPI1 首次异常访问",show_incidents)
    add_child(incidents)
    incidents.theme = root.theme
    incidents.title = "外设访问诊断 · 每种原因保留首次访问和同一指令的累计次数"
    incidents.ok_button_text = "关闭"
    var jump := incidents.add_button("定位光标所在记录的源码",true,"source")
    jump.tooltip_text = "在记录任一行单击，再打开 F8"
    incidents.custom_action.connect(func(_id):
        var index := access_log.get_caret_line()/2
        var rows: Array = access_log.get_meta("records",[])
        if index<rows.size():
            incidents.hide()
            host.debugger.show_access(rows[index].pc)
    )
    access_log.caret_draw_when_editable_disabled = true
    access_log.custom_minimum_size = Vector2(800,350)
    access_log.editable = false
    access_log.add_theme_font_override("font",mono)
    incidents.add_child(access_log)
    var svd := "res://SimLabF103.svd"
    var described := FileAccess.file_exists(svd) and descriptions.load_snapshot_svd(FileAccess.get_file_as_string(svd))
    var rows := _col(_panel(col,_style(BASE,5,14,10,Design.LINE)),6)
    var fields := {
        "RCC_CR":"时钟源使能与就绪","RCC_CFGR":"系统时钟切换","FLASH_ACR":"闪存访问配置",
        "RCC_APB2ENR":"外设时钟使能","RCC_APB2RSTR":"外设复位",
        "AFIO_MAPR":"引脚重映射","GPIOA_CRH":"PA9 串口默认引脚",
        "GPIOB_CRL":"PB6 串口重映射引脚","GPIOC_CRH":"PC13 模式",
        "GPIOC_ODR":"GPIOC 输出锁存","USART1_CR1":"串口收发使能","USART1_BRR":"波特率配置值"
    }
    for key in fields:
        var row := _row(rows,14)
        _label(row,key,12,INK,mono).custom_minimum_size.x = 122
        _label(row,fields[key],11,MUTE)
        _space(row)
        register_labels[key] = _label(row,"0x--------",12,MINT,mono)
        register_labels[key].mouse_filter = Control.MOUSE_FILTER_STOP
        register_labels[key].tooltip_text = descriptions.describe(key,-1)
    var results := _col(col,3)
    for i in 3:
        diagnostic_labels.append(_label(results,"",12))
    _label(col,"",11,MUTE,null,history)
    _line(col)
    var foot := _row(col)
    var hint := "悬停数值查看位域    ·    " if described else ""
    _label(foot,hint+"只读快照    ·    停止后保留    ·    按 Esc 关闭",11,MUTE)
    _space(foot)
    _button(foot,"关闭","tick","返回工作台",inspector.hide,"primary")

func _render_tx(label: Label, data: Dictionary) -> void:
    if data.is_empty():
        label.text = "—"
        return
    var cr1: int = data.USART1_CR1
    label.text = "CR1  0x%04X    TE = %d" % [cr1,(cr1 >> 3) & 1]
    label.add_theme_color_override("font_color",MINT if cr1 & 8 else WARN)

func update_registers(sample: Dictionary) -> void:
    registers = sample
    var count: int = sample.get("incidents",[]).size()
    access_button.text = "访问诊断 · %d"%count if count else "访问诊断"
    if incidents.visible:
        _access_summary()
    if sample.is_empty():
        uart_reviewed = false
    if uart_lesson:
        _render_tx(tx_first,sample.get("first_uart",{}))
        _render_tx(tx_latest,sample)
        tx_totals.text = "本轮已发送  %d B      ·      丢失  %d B" % [sample.get("sent_tx",0),sample.get("dropped_tx",0)]
    var incident := sample.has("first_uart")
    diagnose.text = "曾受阻 F4" if incident else "诊断 F4"
    diagnose.add_theme_color_override("font_color",WARN if incident else INK)
    if uart_panel.visible:
        uart_panel.refresh()
    lab.set_tx_route(bool(sample.get("AFIO_MAPR",0) & 4))
    for key in register_labels:
        var value: String = "0x%08X" % sample[key] if sample.has(key) else "0x--------"
        var label: Label = register_labels[key]
        if label.text!=value:
            label.text = value
            label.tooltip_text = descriptions.describe(key,sample.get(key,-1))
    var checks := _checks()
    for i in 3:
        var item: Label = diagnostic_labels[i]
        item.text = checks[i][0]
        item.add_theme_color_override("font_color",MUTE if sample.is_empty() else (MINT if checks[i][1] else WARN))
    var blocked := PackedStringArray()
    var bits: int = sample.get("blocked_access",0)
    var buses := {1:"AFIO",4:"GPIOA",8:"GPIOB",16:"GPIOC",0x4000:"USART1"}
    for bit in buses:
        if bits & bit:
            blocked.append(buses[bit])
    history.text = "本轮时钟关闭或复位时的访问    " + ("、".join(blocked) if bits else "无")
    history.text += "\n串口写入受阻    %d 字节" % sample.get("dropped_tx",0)

func show_incidents() -> void:
    inspector.hide()
    _access_summary()
    incidents.popup_centered()

func _access_summary() -> void:
    var reasons := {"clock":"时钟关闭","reset":"复位中","unsupported":"访问未建模"}
    var lines := PackedStringArray()
    access_log.set_meta("records",registers.get("incidents",[]))
    var line := access_log.get_caret_line()
    for item in registers.get("incidents",[]):
        lines.append("%s  %s  ·  首次 %d µs   PC 0x%08X   累计 %d 次" % [
            item.device,reasons[item.cause],item.time_us,item.pc,item.count])
        lines.append("    %s %d 位   0x%08X   值 0x%08X" % [
            "写" if item.write else "读",item.width*8,item.address,item.value])
    access_log.text = "\n".join(lines) if lines else "暂无异常访问。正常读零和等待中断不会产生记录。"
    access_log.set_caret_line(mini(line,access_log.get_line_count()-1))

func show_inspector() -> void:
    inspector.popup_centered()

func _guide() -> void:
    add_child(help)
    help.theme = root.theme
    help.add_theme_stylebox_override("panel",Design.popup_box())
    var col := _col(help,12)
    var header := _section(col,"book","使用指南")
    _label(header,"SimLab    /    STM32F103",11,MUTE,mono)
    _space(header)
    _button(header,"中文 / EN","book","Language",first_lab.toggle_language,"flat")
    _line(col)
    var topics := [
        ["第一次实验","点击运行（F5），观察绿色板载灯和串口。示例每隔约 250 ms 虚拟时间\n翻转一次。0 对应 LED ON，1 对应 LED OFF。停止（Shift+F5）保留记录。\n换文件或再次运行会清空记录，需要保留时请先复制。"],
        ["编写 C 程序","Ctrl+N 新建 C 工程，在「代码编辑器」修改并按 Ctrl+S 保存。\nCtrl+B 只编译并加载，Ctrl+Shift+B 编译并运行。F5 运行已加载的程序。"],
        ["加载自己的固件","停止后按 Ctrl+Alt+O 选择可信的 ARM 小端 ELF32 或 BIN，确认后按 F5。\n向量表从 0x08000000 开始，Flash 上限 64 KiB。无输出时可切回示例自检。"],
        ["如何解读数据","点击「PWM 实验」切换示例，F3 查看定时器和中断，F2 查看寄存器。\n波形截至最近一次变化，悬停可看跨度。点击串口「收发」发送数据或载入控灯实验。\n按 F4 查看首次受阻原因、定位源码或载入串口排障实验。\nF8 进入调试，F5 启动或继续，F6 暂停，F9 切换断点，F10 / F11 单步。"],
        ["查看开发板","悬停排针查看名称，移到 PC13 灯上可定位对应排针。引脚排布为教学示意。\n按 F7 进入接线，点「示范」后按 F5，观察 PC13 低电平点亮外接 LED。"]
    ]
    for topic in topics:
        var group := _col(col,3)
        _label(group,topic[0],12,INK,strong)
        var content := _label(group,topic[1],12,DIM)
        content.add_theme_constant_override("line_spacing",4)
    var foot := _row(col)
    _label(foot,"按 Esc 关闭",11,MUTE)
    _space(foot)
    _button(foot,"知道了","tick","关闭指南",help.hide,"primary")

func show_help() -> void:
    help.popup_centered()
