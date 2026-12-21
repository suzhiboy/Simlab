extends VBoxContainer

var ui
var pages := PanelContainer.new()
var output := RichTextLabel.new()
var problems := ItemList.new()
var serial := RichTextLabel.new()
var tabs: Array[Button] = []
var send: Button
var target := ""
var diagnostic := RegEx.new()
var hashes := {}
var marked := []
var current := -1
var build_rows := []
var live_rows := []
const LEVELS := ["错误","警告","提示"]

func setup(workbench) -> void:
    ui = workbench
    add_theme_constant_override("separation",0)
    diagnostic.compile("^(.+?):([0-9]+)(?::([0-9]+))?:\\s*(.+)$")
    ui._line(self)
    var row = ui._row(ui._panel(self, ui._style(ui.PANEL, 0, 6, 2)), 2)
    for i in 3:
        var title: String = ["编译输出","问题","串口"][i]
        tabs.append(ui._button(row,title,["play","tag","terminal"][i],"展开或收起"+title,select_page.bind(i),"flat"))
    ui._space(row)
    send = ui._button(row,"收发","terminal","打开 USART1 收发工具",ui.terminal.open,"flat")
    send.hide()
    add_child(pages)
    pages.add_theme_stylebox_override("panel",ui._style(ui.BASE,0,10,6))
    pages.custom_minimum_size.y = 124
    for box in [output,serial]:
        box.selection_enabled = true
        box.scroll_following = true
        box.add_theme_font_override("normal_font",ui.mono)
        box.add_theme_font_size_override("normal_font_size",13)
        pages.add_child(box)
    output.text = "按 Ctrl+B 编译当前工程。"
    pages.add_child(problems)
    problems.add_theme_stylebox_override("panel",ui._style(ui.BASE))
    for state in ["selected","selected_focus"]:
        problems.add_theme_stylebox_override(state,ui._style(Color(ui.ERROR,0.18),3,0,0))
    problems.add_theme_color_override("font_color",ui.INK)
    problems.add_theme_font_override("font",ui.mono)
    problems.add_theme_font_size_override("font_size",13)
    problems.add_theme_constant_override("v_separation",6)
    problems.tooltip_text = "Alt+F8 下一条问题，Alt+Shift+F8 上一条"
    problems.auto_height = false
    problems.item_clicked.connect(func(index,_pos,button):
        if button==MOUSE_BUTTON_LEFT:
            jump_to_issue(index)
    )
    problems.item_activated.connect(jump_to_issue)
    pages.hide()

func select_page(index: int, toggle := true) -> void:
    var views := [output,problems,serial]
    pages.visible = index>=0 and not (toggle and views[index].is_visible_in_tree())
    for i in views.size():
        views[i].visible = i==index
        var active: bool = pages.visible and i==index
        tabs[i].add_theme_color_override("font_color", ui.INK if active else ui.DIM)
        var tab_style: StyleBoxFlat = ui._style(ui.BASE if active else Color.TRANSPARENT, 0, 7, 3, ui.MINT)
        tab_style.set_border_width_all(0)
        tab_style.border_width_bottom = 2 if active else 0
        tabs[i].add_theme_stylebox_override("normal", tab_style)
    send.visible = pages.visible and index==2
    if send.visible:
        serial.text = ui.host.serial_text

func reset(keep_live := false) -> void:
    build_rows.clear()
    if not keep_live:
        live_rows.clear()
    target = ""
    current = -1
    hashes.clear()
    clear_marks()
    problems.clear()
    problems.deselect_all()
    tabs[1].text = "问题"
    tabs[1].tooltip_text = "展开或收起问题"
    output.text = "按 Ctrl+B 编译当前工程。"
    if not send.visible:
        select_page(-1)

func begin(source: String) -> void:
    reset(true)
    target = source
    _refresh_rows()
    for path in ui.code_editor.source_files(source):
        var file := FileAccess.open(path,FileAccess.READ)
        if file and file.get_length()<=ui.code_editor.MAX_SOURCE:
            hashes[path] = FileAccess.get_sha256(path)
    output.text = "正在编译  "+source+"\n"
    select_page(0,false)

func diagnostics(message: String, failed: bool) -> void:
    output.text += message
    var paths := {}
    for path in hashes:
        paths[ProjectSettings.globalize_path(path).simplify_path()] = path
    var groups := [{},{},{}]
    for line in message.split("\n"):
        var match_line := diagnostic.search(line.strip_edges())
        if not match_line:
            continue
        var name := match_line.get_string(1).replace("\\","/").simplify_path()
        if not paths.has(name):
            continue
        var path: String = paths[name]
        var number := match_line.get_string(2).to_int()
        var column := match_line.get_string(3).to_int()
        var detail := match_line.get_string(4)
        var severity := 0 if "error:" in detail else (1 if "warning:" in detail else 2)
        var item := _issue(path,number,column,severity,detail,"最近构建",hashes[path])
        groups[severity][item.text] = item
    build_rows.clear()
    for group in groups:
        build_rows.append_array(group.values())
    if not build_rows or (failed and not groups[0]):
        build_rows.append({"text":"查看编译输出  ·  "+message.get_slice("\n",0),"detail":message})
    _refresh_rows()
    if failed:
        select_page(1,false)

func _issue(path: String, row: int, column: int, severity: int, detail: String, origin: String, version) -> Dictionary:
    var base: String = (target if origin=="最近构建" else ui.code_editor.loaded_target).get_base_dir()
    var label := path.trim_prefix(base+"/")
    var text := "%s  %s  ·  %s:%d:%d   %s"%[LEVELS[severity],origin,label,row,column,detail.get_slice("\n",0)]
    return {"text":text,"detail":detail,"file":path,"row":row,"column":column,
        "severity":severity,"origin":origin,"version":version}

func clear_live() -> void:
    if live_rows:
        live_rows.clear()
        _refresh_rows()

func set_live(path: String, revision: int, issues: Array) -> void:
    if path!=ui.code_editor.path or revision!=ui.code_editor.revision:
        return
    live_rows.clear()
    for issue in issues:
        var item := _issue(path,issue.row,issue.column,issue.severity,issue.messageText,"实时检查",revision)
        item.clangd_version = issue.version
        live_rows.append(item)
    _refresh_rows()

func _refresh_rows() -> void:
    problems.clear()
    var counts := [0,0,0]
    for item in build_rows+live_rows:
        var index := problems.add_item(item.text)
        if item.has("severity"):
            counts[item.severity] += 1
            problems.set_item_custom_fg_color(index,[ui.ERROR,ui.WARN,ui.DIM][item.severity])
            problems.set_item_metadata(index,item)
        problems.set_item_tooltip(index,item.detail)
    if current>=problems.item_count:
        current = -1
    if current>=0:
        problems.select(current)
    tabs[1].text = "问题 %d"%problems.item_count if problems.item_count else "问题"
    tabs[1].tooltip_text = "错误 %d · 警告 %d · 提示 %d    Alt+F8 下一条"%counts
    mark_lines()

func clear_marks() -> void:
    var code: CodeEdit = ui.code_editor.editor
    if marked:
        for line in code.get_line_count():
            if code.get_line_background_color(line).a>0:
                code.set_line_background_color(line,Color.TRANSPARENT)
    marked.clear()

func mark_lines() -> void:
    clear_marks()
    var panel = ui.code_editor
    if not panel.path or panel.debug_bar.controls.visible:
        return
    for item in live_rows+build_rows:
        if item.get("file")!=panel.path:
            continue
        if item.origin=="实时检查":
            if item.version!=panel.revision:
                continue
        elif target!=panel.loaded_target or item.version!=panel.saved_hash or panel.editor.text!=panel.saved_text:
            continue
        var line: int = item.row-1
        if line>=0 and line<panel.editor.get_line_count() and line not in marked:
            panel.editor.set_line_background_color(line,Color([ui.ERROR,ui.WARN,ui.DIM][item.severity],0.12))
            marked.append(line)

func next_issue(reverse: bool) -> void:
    if problems.item_count:
        var start := 0 if current<0 and reverse else current
        jump_to_issue(posmod(start+(-1 if reverse else 1),problems.item_count))

func jump_to_issue(index: int) -> void:
    if index<0 or index>=problems.item_count:
        return
    current = index
    select_page(1,false)
    problems.select(index)
    problems.ensure_current_is_visible()
    var item = problems.get_item_metadata(index)
    var panel = ui.code_editor
    if ui.host.active:
        return
    if not item:
        select_page(0,false)
        return
    if item.origin=="实时检查":
        if panel.path!=item.file or panel.revision!=item.version:
            return
        panel.show()
        panel.debug_bar.return_to_source()
    else:
        var changed: bool = panel.buffers.has(item.file) and panel._dirty(item.file)
        if changed or target!=ui.host.projects.target or not FileAccess.file_exists(item.file) or FileAccess.get_sha256(item.file)!=item.version:
            select_page(0,false)
            ui.show_notice("源码已变化，按 Ctrl+B 重新编译后定位。")
            return
        panel.open(item.file)
    if not panel.visible or panel.path!=item.file:
        return
    var code: CodeEdit = panel.editor
    code.set_caret_line(clampi(item.row-1,0,code.get_line_count()-1))
    code.set_caret_column(maxi(0,item.column-1))
    code.center_viewport_to_caret()
    code.grab_focus()
