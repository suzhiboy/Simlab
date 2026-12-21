extends PanelContainer
## Small in-app C editor for the currently selected source target.

const Design := preload("res://UiTheme.gd")
const MAX_SOURCE := 1024 * 1024

var debug_bar := preload("res://SourceDebug.gd").new()
var host
var editor := CodeEdit.new()
var semantic = preload("res://ClangCompletion.cs").new()
var semantic_button := CheckButton.new()
var live := Button.new()
var hover := Label.new()
var inspecting := false
var navigation := ""
var references := ItemList.new()
var hover_at := Vector2i(-1,-1)
var wait_until := 0
var queued := false
var revision := 0
var pending_revision := -1
var pending_text := ""
var pending_position := Vector2i.ZERO
var completion = preload("res://CCompletion.cs").new()
var delay := Timer.new()
var file_picker := OptionButton.new()
var path := ""
var buffers := {}
var manifest_hash := ""
var close_prompt := ConfirmationDialog.new()
var save_all_button: Button
var documents := HBoxContainer.new()
var saved_text: String:
    get:
        return buffers[path].saved if buffers.has(path) else ""
var status := Label.new()
var save_button := Button.new()
var build_button := Button.new()
var loaded_target := ""
var saved_hash: String:
    get:
        return buffers[path].hash if buffers.has(path) else ""
var loaded_index := -1
var history := []
var hints := Timer.new()
var showing_hint := false

func setup(main) -> void:
    host = main
    theme = host.ui.root.theme
    size_flags_vertical = Control.SIZE_EXPAND_FILL
    add_theme_stylebox_override("panel",host.ui._style(host.ui.BASE,0,12,10))
    _build()

func _build() -> void:
    var col := VBoxContainer.new()
    col.add_theme_constant_override("separation", 8)
    add_child(col)
    var header := HBoxContainer.new()
    header.add_theme_constant_override("separation", 8)
    col.add_child(header)
    var title_label := Label.new()
    title_label.text = "C 源码"
    title_label.add_theme_color_override("font_color", Design.INK)
    header.add_child(title_label)
    file_picker.fit_to_longest_item = false
    file_picker.clip_text = true
    file_picker.custom_minimum_size.x = 100
    file_picker.size_flags_horizontal = Control.SIZE_EXPAND_FILL
    file_picker.tooltip_text = "当前工程中的 C / 头文件"
    header.add_child(file_picker)
    host.ui._button(header,"定义","tag","转到定义   F12",go_definition,"flat")
    host.ui._button(header,"返回","reset","返回上一处   Alt+左",go_back,"flat")
    hints.one_shot = true
    hints.wait_time = 0.12
    add_child(hints)
    hints.timeout.connect(_hint)
    file_picker.item_selected.connect(_choose_file)
    save_button.text = "保存"
    save_button.tooltip_text = "保存当前源码   Ctrl+S"
    save_button.pressed.connect(save)
    var suggest := Button.new()
    suggest.text = "补全"
    suggest.tooltip_text = "C 关键字和工程标识符   Ctrl+空格"
    suggest.pressed.connect(func():
        editor.grab_focus()
        _complete(true)
    )
    semantic_button.text = "clangd"
    semantic_button.tooltip_text = "启用本地 clangd 补全、悬停说明和实时诊断，仅读取可信工程"
    semantic_button.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
    semantic_button.add_theme_stylebox_override("normal", Design.box(Color.TRANSPARENT, 4, 8, 3))
    semantic_button.add_theme_stylebox_override("hover", Design.box(Design.HOVER, 4, 8, 3))
    semantic_button.add_theme_stylebox_override("pressed", Design.box(Color.TRANSPARENT, 4, 8, 3))
    semantic_button.add_theme_stylebox_override("hover_pressed", Design.box(Design.HOVER, 4, 8, 3))
    semantic_button.toggled.connect(_toggle_semantic)
    header.add_child(semantic_button)
    header.add_child(suggest)
    header.add_child(save_button)
    build_button.text = "编译并运行"
    build_button.tooltip_text = "保存源码，编译工程并启动仿真"
    build_button.pressed.connect(compile_and_run)
    header.add_child(build_button)
    var reload_button := Button.new()
    reload_button.text = "重新载入"
    header.add_child(reload_button)
    for btn in [suggest, save_button, build_button, reload_button]:
        btn.custom_minimum_size.y = 28
        btn.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
    var confirm := ConfirmationDialog.new()
    confirm.theme = theme
    confirm.dialog_text = "放弃此工程全部未保存的源码修改，重新读取磁盘源码？"
    add_child(confirm)
    reload_button.pressed.connect(func(): confirm.popup_centered())
    confirm.confirmed.connect(_load_target)
    add_child(close_prompt)
    close_prompt.theme = theme
    close_prompt.ok_button_text = "保存并关闭"
    close_prompt.add_button("放弃修改",true,"discard")
    close_prompt.confirmed.connect(func():
        if save():
            _close_current()
    )
    close_prompt.custom_action.connect(func(action):
        if action=="discard":
            close_prompt.hide()
            _close_current()
    )
    col.add_child(documents)
    header.visibility_changed.connect(func(): documents.visible = header.visible)
    var scroll := ScrollContainer.new()
    scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
    scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
    scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
    documents.add_child(scroll)
    scroll.add_child(tabs)
    tabs.add_theme_constant_override("separation",2)
    host.ui._button(documents,"引用","tag","查找工程引用   Shift+F12",find_references,"flat")
    references.custom_minimum_size.y = 96
    references.hide()
    references.item_selected.connect(func(index): _jump(references.get_item_metadata(index)))
    col.add_child(references)
    save_all_button = host.ui._button(documents,"保存全部","tick","保存所有已修改的源码   Ctrl+Shift+S",save_all,"flat")
    host.ui._button(documents,"关闭文件","close","关闭当前文件   Ctrl+W",close_file,"flat")
    col.add_child(debug_bar)
    _configure_editor(editor)
    delay.one_shot = true
    delay.wait_time = 0.16
    delay.timeout.connect(_complete.bind(false))
    add_child(delay)
    col.add_child(editor)
    debug_bar.setup(self,header,col)
    status.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
    status.text = "请选择一个工程源码目标。"
    status.add_theme_color_override("font_color", Design.DIM)
    for info in [hover,live]:
        info.hide()
        col.add_child(info)
        info.mouse_filter = Control.MOUSE_FILTER_STOP
    hover.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
    hover.add_theme_color_override("font_color",Design.ACCENT)
    live.flat = true
    live.clip_text = true
    live.alignment = HORIZONTAL_ALIGNMENT_LEFT
    live.add_theme_color_override("font_color",host.ui.WARN)
    live.pressed.connect(func():
        host.ui.dock.jump_to_issue(host.ui.dock.build_rows.size())
    )
    col.add_child(status)

var tabs := HBoxContainer.new()

func _configure_editor(view: CodeEdit) -> void:
    view.caret_changed.connect(func():
        if visible and view.has_focus():
            hints.start()
    )
    view.size_flags_vertical = Control.SIZE_EXPAND_FILL
    view.editable = true
    view.set_draw_line_numbers(true)
    view.wrap_mode = TextEdit.LINE_WRAPPING_NONE
    view.add_theme_font_override("font", host.ui.mono)
    view.add_theme_color_override("font_color", Design.INK)
    view.add_theme_color_override("line_number_color", Design.MUTE)
    view.add_theme_color_override("caret_color", Design.ACCENT)
    var syntax := CodeHighlighter.new()
    Design.apply_c_syntax(syntax)
    view.syntax_highlighter = syntax
    view.code_completion_enabled = true
    view.code_completion_prefixes = PackedStringArray([".",">"])
    view.code_completion_requested.connect(_complete.bind(true))
    view.text_changed.connect(_changed)
    view.text_set.connect(_text_replaced)
    view.gui_input.connect(func(event):
        if event is InputEventMouseMotion and semantic_button.button_pressed:
            _hover_at(view.get_line_column_at_pos(event.position,false))
    )
    view.mouse_exited.connect(func(): _hover_at(Vector2i(-1,-1)))

func _input(event: InputEvent) -> void:
    if debug_bar.controls.visible and is_visible_in_tree() and event is InputEventKey and event.pressed and not event.echo:
        if debug_bar.shortcut(event):
            get_viewport().set_input_as_handled()
        return
    if debug_bar.snapshot.visible or not is_visible_in_tree() or not path or event is not InputEventKey:
        return
    if event.keycode==KEY_ESCAPE and event.pressed:
        references.hide()
        navigation = ""
        if semantic.busy():
            semantic.stop()
    if event.pressed and not event.echo and event.alt_pressed and event.keycode==KEY_F8:
        host.ui.dock.next_issue(event.shift_pressed)
        get_viewport().set_input_as_handled()
        return
    if event.pressed and not event.echo and editor.has_focus():
        if event.keycode==KEY_F9:
            debug_bar.toggle_point(editor.get_caret_line())
            get_viewport().set_input_as_handled()
            return
        if event.keycode==KEY_F12 or (event.alt_pressed and event.keycode==KEY_LEFT):
            if event.keycode==KEY_F12:
                if event.shift_pressed:
                    find_references()
                else:
                    go_definition()
            else:
                go_back()
            get_viewport().set_input_as_handled()
            return
    if event.pressed and not event.echo and event.ctrl_pressed:
        if event.keycode == KEY_SPACE:
            _complete(true)
        elif event.keycode == KEY_S:
            if event.shift_pressed:
                save_all()
            else:
                save()
        elif event.keycode == KEY_W:
            close_file()
        elif event.keycode == KEY_B:
            compile_and_run(event.shift_pressed)
        else:
            return
        get_viewport().set_input_as_handled()

func open(requested := "") -> void:
    if host.active and host.debug_paused:
        debug_bar.follow_state(true)
        return
    if host.active:
        host.projects.notice("请先按 Shift+F5 停止仿真，再编辑源码。")
        return
    if host.projects.compiler.job.is_started():
        host.projects.notice("请等待编译完成。")
        return
    if loaded_target!=host.projects.target and is_dirty():
        host.projects.notice("固件已切换，请保存原工程的源码草稿。")
    elif loaded_target!=host.projects.target or not path or _manifest_changed():
        if not is_dirty():
            _load_target(requested)
        else:
            host.projects.notice("工程清单已变化，请先保留草稿再重新载入。")
    elif requested or _external(path):
        for i in file_picker.item_count:
            if file_picker.get_item_metadata(i)==(requested if requested else path):
                _choose_file(i)
                break
    show()
    debug_bar.return_to_source()

func _load_target(requested := "") -> void:
    clear_source()
    var target: String = host.projects.target
    loaded_target = target
    manifest_hash = FileAccess.get_sha256(target) if target.ends_with(".simfw") else ""
    if target.is_empty():
        status.text = "尚未关联源码。请在 工程 → 选择 C 文件或源码工程 中选择 .c 或 .simfw。"
        editor.text = ""
        _buttons()
        return
    var files := source_files(target)
    for item in files:
        file_picker.add_item(item.trim_prefix(target.get_base_dir().trim_suffix("/")+"/"))
        file_picker.set_item_metadata(file_picker.item_count - 1, item)
    if requested and not files.has(requested):
        status.text = "工程清单已变化，请刷新工程资源。"
        host.ui._refresh_explorer()
    elif not files.is_empty():
        _choose_file(files.find(requested) if requested else 0)
    else:
        status.text = "源码工程未找到可编辑的 C 文件。"
        _buttons()

func source_files(target: String) -> Array[String]:
    var result: Array[String] = []
    if target.get_extension().to_lower() == "c":
        result.append(target)
        return result
    if target.get_extension().to_lower() != "simfw":
        return result
    var file := FileAccess.open(target, FileAccess.READ)
    if file == null or file.get_length() > 1024 * 1024:
        return result
    var json := JSON.new()
    if json.parse(file.get_as_text()) != OK or not json.data is Dictionary:
        return result
    var base := target.get_base_dir()
    var sources = json.data.get("sources")
    var headers = json.data.get("headers", [])
    if not sources is Array or not headers is Array or not sources or sources.size()+headers.size()>128:
        return result
    for name in sources+headers:
        if not name is String or not host.projects.store.safe_name(name):
            return []
        var current := base
        for part in name.split("/"):
            var dir := DirAccess.open(current)
            if not dir or dir.is_link(part):
                return []
            current = current.path_join(part)
        result.append(current)
    return result

func _choose_file(index: int) -> void:
    if index < 0 or index >= file_picker.item_count:
        return
    var next: String = file_picker.get_item_metadata(index)
    var refresh := not buffers.has(next) or (not _dirty(next) and _external(next) and FileAccess.file_exists(next))
    var contents := ""
    if refresh:
        var file := FileAccess.open(next,FileAccess.READ)
        if not file or file.get_length()>MAX_SOURCE:
            file_picker.select(loaded_index)
            status.text = "文件不可读或超过 1 MiB。"
            return
        contents = file.get_as_text()
    semantic.stop()
    _invalidate()
    pending_text = ""
    host.ui.dock.clear_marks()
    delay.stop()
    editor.cancel_code_completion()
    editor.hide()
    if not buffers.has(next):
        if buffers:
            var parent := editor.get_parent()
            editor = CodeEdit.new()
            _configure_editor(editor)
            debug_bar.configure_editor(editor)
            parent.add_child(editor)
            parent.move_child(editor,debug_bar.snapshot.get_index())
        var tab := Button.new()
        tab.tooltip_text = next
        tab.clip_text = true
        tab.custom_minimum_size = Vector2(clampi(file_picker.get_item_text(index).length()*8+36,90,184),26)
        tab.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
        tab.pressed.connect(_activate.bind(index))
        tab.add_theme_stylebox_override("hover",Design.box(Design.HOVER,3,6,3))
        tabs.add_child(tab)
        buffers[next] = {"view":editor,"tab":tab,"index":index}
    var doc: Dictionary = buffers[next]
    editor = doc.view
    if refresh:
        editor.text = contents
        editor.clear_undo_history()
        doc.hash = FileAccess.get_sha256(next)
        doc.saved = editor.text
    editor.show()
    completion.reset_symbols()
    var budget := 8*MAX_SOURCE
    for i in file_picker.item_count:
        if i==index:
            continue
        var other: String = file_picker.get_item_metadata(i)
        if buffers.has(other) and _dirty(other):
            var draft: String = buffers[other].view.text
            if draft.length()<=budget:
                budget -= draft.length()
                completion.add_file(draft)
                completion.index_source(i,draft,false)
            continue
        var sibling := FileAccess.open(other,FileAccess.READ)
        if sibling and sibling.get_length()<=mini(budget,MAX_SOURCE):
            budget -= sibling.get_length()
            var text := sibling.get_as_text()
            completion.add_file(text)
            completion.index_source(i,text,false)
    loaded_index = index
    file_picker.select(index)
    path = next
    if is_visible_in_tree():
        editor.grab_focus()
    _reveal_tab.call_deferred(next)
    _buttons()
    debug_bar.refresh()
    host.ui.dock.mark_lines()

func _before() -> String:
    var line := editor.get_caret_line()
    var rows := editor.text.split("\n").slice(0,line+1)
    rows[line] = rows[line].left(editor.get_caret_column())
    return "\n".join(rows)

func _hint() -> void:
    if debug_bar.controls.visible or not visible or not path or not editor.has_focus():
        return
    completion.index_source(loaded_index,editor.text,true)
    var hint: String = completion.signature(_before())
    if hint:
        status.text = hint
        status.tooltip_text = hint
    elif showing_hint:
        _buttons()
    showing_hint = not hint.is_empty()

func find_references() -> void:
    if semantic_button.button_pressed:
        _lookup("references")
    else:
        status.text = "请先开启 clangd，再按 Shift+F12 查找引用。"

func _lookup(method: String) -> void:
    if not path:
        return
    if semantic.busy():
        semantic.stop()
        queued = true
    references.hide()
    navigation = method
    pending_revision = revision
    pending_text = editor.text
    pending_position = Vector2i(editor.get_caret_column(),editor.get_caret_line())
    semantic.request(ProjectSettings.globalize_path(path),ProjectSettings.globalize_path(loaded_target),
        host.projects.compiler.root,pending_text,pending_position.y,editor.get_line(pending_position.y).left(pending_position.x),false,method)

func _locations(method: String, words: PackedStringArray) -> void:
    if not editor.is_visible_in_tree() or pending_revision!=revision or pending_text!=editor.text:
        return
    if pending_position!=Vector2i(editor.get_caret_column(),editor.get_caret_line()):
        return
    references.clear()
    for word in words:
        var hit: Dictionary = JSON.parse_string(word)
        for i in file_picker.item_count:
            var file: String = file_picker.get_item_metadata(i)
            if ProjectSettings.globalize_path(file).replace("\\","/").nocasecmp_to(hit.file.replace("\\","/"))!=0:
                continue
            if file!=path and buffers.has(file) and _dirty(file):
                status.text = "请先保存全部源码，再定位其他文件中的引用或定义。"
                return
            var location := [i,int(hit.row),int(hit.column)]
            if method=="definition":
                _jump(location)
                return
            var entry := references.add_item("%s    ·    %d 行  %d 列"%[file_picker.get_item_text(i),location[1]+1,location[2]+1])
            references.set_item_metadata(entry,location)
            break
    if references.item_count:
        references.show()
        status.text = "工程引用（含声明）  %d    ·    单击定位，Esc 收起"%references.item_count
    elif method=="definition":
        _local_definition()
    else:
        status.text = "未找到工程内的引用。"

func go_definition() -> void:
    if semantic_button.button_pressed:
        _lookup("definition")
    else:
        _local_definition()

func _local_definition() -> void:
    if not path:
        return
    completion.index_source(loaded_index,editor.text,true)
    var line := editor.get_caret_line()
    var col := editor.get_caret_column()
    var destination: PackedInt32Array = completion.definition(_before(),editor.get_line(line).substr(col))
    if destination.is_empty():
        status.text = "未找到工程内的定义。"
        return
    _jump(destination)

func _jump(destination) -> void:
    references.hide()
    var origin := [loaded_index,editor.get_caret_line(),editor.get_caret_column()]
    if _navigate(destination):
        history.push_back(origin)
        if history.size()>64:
            history.pop_front()

func go_back() -> void:
    if history and _navigate(history.back()):
        history.pop_back()

func _navigate(location) -> bool:
    if location[0]!=loaded_index:
        _choose_file(location[0])
        if loaded_index!=location[0]:
            return false
    if not path:
        return false
    editor.deselect()
    editor.set_caret_line(location[1])
    editor.set_caret_column(location[2])
    editor.center_viewport_to_caret()
    editor.grab_focus()
    return true

func _complete(force: bool) -> void:
    delay.stop()
    if not visible or not editor.has_focus() or not editor.editable or editor.has_selection():
        return
    var line := editor.get_caret_line()
    var before := editor.get_line(line).left(editor.get_caret_column())
    var member := before.ends_with(".") or before.ends_with("->")
    if not force and not member and (before.length()<2 or not ("_"+before.right(2)).is_valid_identifier()):
        return
    if semantic_button.button_pressed and not semantic.busy():
        inspecting = false
        pending_text = editor.text
        pending_position = Vector2i(editor.get_caret_column(),line)
        semantic.request(ProjectSettings.globalize_path(path),ProjectSettings.globalize_path(loaded_target),host.projects.compiler.root,pending_text,line,before,false,"")
    if line:
        before = "\n".join(editor.text.split("\n").slice(0,line))+"\n"+before
    var options: Dictionary = completion.suggest(editor.text,before,force)
    _present(options)

func _present(options: Dictionary) -> void:
    if options.is_empty():
        editor.cancel_code_completion()
        return
    var kinds := [CodeEdit.KIND_VARIABLE,CodeEdit.KIND_FUNCTION,CodeEdit.KIND_PLAIN_TEXT]
    for word in options:
        var kind: int = options[word]
        editor.add_code_completion_option(kinds[kind],word,word,[Design.INK,Design.ACCENT,Design.SYNTAX_KEYWORD][kind])
    editor.update_code_completion_options(true)

func _hover_at(pos: Vector2i) -> void:
    if hover_at==pos:
        return
    hover_at = pos
    hover.hide()
    if pos.x>=0 and pos.y>=0:
        queued = true
        wait_until = Time.get_ticks_msec()+350

func _invalidate() -> void:
    if navigation:
        semantic.stop()
    navigation = ""
    references.hide()
    revision += 1
    host.ui.dock.clear_live()
    queued = true
    hover_at = Vector2i(-1,-1)
    hover.hide()
    live.hide()
    wait_until = Time.get_ticks_msec()+450

func _inspect() -> void:
    if not editor.is_visible_in_tree() or not path or not semantic_button.button_pressed:
        return
    if not queued or semantic.busy() or Time.get_ticks_msec()<wait_until:
        return
    queued = false
    inspecting = true
    pending_revision = revision
    pending_text = editor.text
    pending_position = hover_at
    var line := maxi(0,hover_at.y)
    var prefix := editor.get_line(line).left(maxi(0,hover_at.x))
    semantic.request(ProjectSettings.globalize_path(path),ProjectSettings.globalize_path(loaded_target),
        host.projects.compiler.root,pending_text,line,prefix,true,"")

func _display_inspection(words: PackedStringArray) -> void:
    if not editor.is_visible_in_tree():
        queued = true
        return
    if pending_revision!=revision or not semantic_button.button_pressed or pending_text!=editor.text or not words:
        return
    var hint := words[0].strip_edges()
    if pending_position==hover_at and hover_at.x>=0 and hint:
        hover.text = "clangd   ·   "+hint.replace("\n","  ").strip_edges()
        hover.tooltip_text = hint.left(2000)
        hover.show()
    var issues := []
    for encoded in words.slice(1):
        var issue: Dictionary = JSON.parse_string(encoded)
        issues.append(issue)
    host.ui.dock.set_live(path,revision,issues)
    live.visible = not issues.is_empty()
    if live.visible:
        var first: Dictionary = issues[0]
        live.text = "clangd  (%d)    %d 行 · %s"%[issues.size(),first.row,first.messageText.get_slice("\n",0)]
        live.tooltip_text = "在「问题」中查看所有实时诊断"

func _toggle_semantic(enabled: bool) -> void:
    _invalidate()
    if enabled and not semantic.configure(host.projects.compiler.root,host.projects.compiler.python_path()):
        semantic_button.set_pressed_no_signal(false)
        status.text = "未找到 clangd，继续使用本地补全。"
    else:
        semantic.stop()
        _buttons()
    editor.grab_focus()

func _exit_tree() -> void:
    semantic.stop()

func _offline() -> void:
    semantic.stop()
    semantic_button.set_pressed_no_signal(false)
    _invalidate()
    status.text = "clangd 不可用，已切回本地补全。"

func _process(_dt: float) -> void:
    if semantic_button.button_pressed and not semantic.busy() and semantic.disconnected():
        _offline()
        return
    _inspect()
    if not semantic.ready():
        return
    var words: PackedStringArray = semantic.take()
    if words.has("!offline"):
        _offline()
        return
    if navigation:
        var method := navigation
        navigation = ""
        _locations(method,words)
        return
    if inspecting:
        _display_inspection(words)
        return
    if not visible or not editor.has_focus() or editor.has_selection() or not semantic_button.button_pressed:
        return
    if pending_text!=editor.text or pending_position!=Vector2i(editor.get_caret_column(),editor.get_caret_line()):
        if pending_text!=editor.text:
            delay.start()
        return
    if words:
        var options := {}
        for word in words:
            options[word] = 0
        editor.cancel_code_completion()
        _present(options)

func _text_replaced() -> void:
    _invalidate()
    if path and buffers.has(path) and buffers[path].view==editor:
        host.ui.dock.clear_marks()
        _buttons()

func _changed() -> void:
    _invalidate()
    host.ui.dock.clear_marks()
    debug_bar.draw_points()
    _buttons()
    if editor.has_focus() and path and editor.text!=saved_text:
        delay.start()

func _reveal_tab(file: String) -> void:
    if file==path and buffers.has(file):
        tabs.get_parent().ensure_control_visible(buffers[file].tab)

func _activate(index: int) -> void:
    _choose_file(index)
    editor.grab_focus()

func _manifest_changed() -> bool:
    return loaded_target.ends_with(".simfw") and manifest_hash!=FileAccess.get_sha256(loaded_target)

func _external(file: String) -> bool:
    return not FileAccess.file_exists(file) or buffers[file].hash!=FileAccess.get_sha256(file)

func _dirty(file: String) -> bool:
    return buffers[file].view.text!=buffers[file].saved

func is_dirty() -> bool:
    for file in buffers:
        if _dirty(file):
            return true
    return false

func close_file() -> void:
    if not path or host.active:
        return
    if _dirty(path):
        close_prompt.dialog_text = "保存对 "+file_picker.get_item_text(loaded_index)+" 的修改吗？"
        close_prompt.popup_centered()
    else:
        _close_current()

func _close_current() -> void:
    if buffers.size()<=1:
        clear_source()
        host.ui.show_scene()
        return
    var next: String = buffers.keys()[1 if buffers.keys()[0]==path else 0]
    var old := path
    var view := editor
    var tab: Button = buffers[old].tab
    var index: int = buffers[next].index
    var previous: Dictionary = buffers[old]
    buffers.erase(old)
    _choose_file(index)
    if path==old:
        buffers[old] = previous
        return
    tab.queue_free()
    _buttons()
    view.queue_free()
    history.clear()

func clear_source() -> void:
    debug_bar.close_snapshot()
    hints.stop()
    history.clear()
    showing_hint = false
    semantic.stop()
    _invalidate()
    pending_text = ""
    host.ui.dock.clear_marks()
    delay.stop()
    editor.cancel_code_completion()
    completion.reset_symbols()
    for doc in buffers.values():
        if doc.view!=editor:
            doc.view.queue_free()
        doc.tab.queue_free()
    buffers.clear()
    loaded_target = ""
    loaded_index = -1
    path = ""
    editor.text = ""
    editor.clear_undo_history()
    file_picker.clear()
    status.text = "请选择一个工程源码目标。"
    _buttons()

func _buttons() -> void:
    host.ui.source_tab.text = "源码 •" if is_dirty() else "源码"
    editor.editable = not path.is_empty() and not debug_bar.controls.visible
    var dirty := not path.is_empty() and editor.text != saved_text
    save_all_button.disabled = not is_dirty() or host.active
    var other_header := false
    for file in buffers:
        var doc: Dictionary = buffers[file]
        var tab: Button = doc.tab
        var changed := _dirty(file)
        if changed and file!=path and file.get_extension().to_lower()=="h":
            other_header = true
        tab.text = file_picker.get_item_text(doc.index)+(" •" if changed else "")
        if doc.get("selected")==(file==path):
            continue
        doc.selected = file==path
        var style := Design.box(Design.CARD if file==path else Color.TRANSPARENT,0,6,3)
        style.border_color = Design.ACCENT
        style.border_width_bottom = 2 if file==path else 0
        tab.add_theme_stylebox_override("normal",style)
        tab.add_theme_color_override("font_color",Design.INK if file==path else Design.DIM)
    save_button.disabled = path.is_empty() or not dirty or host.active
    build_button.disabled = path.is_empty() or host.active or host.projects.compiler.job.is_started()
    status.tooltip_text = ProjectSettings.globalize_path(path) if path else ""
    if path:
        status.text = ("* " if dirty else "") + file_picker.get_item_text(loaded_index) + "    ·    Ctrl+空格 补全    ·    Ctrl+S 保存"
        if other_header and semantic_button.button_pressed:
            status.text = "clangd 使用磁盘上的头文件，保存全部后更新检查。"
        status.mouse_filter = Control.MOUSE_FILTER_STOP

func save() -> bool:
    return not path.is_empty() and _save_files([path])

func save_all() -> bool:
    return _save_files(buffers.keys())

func _save_files(files: Array) -> bool:
    if not files:
        return true
    if _manifest_changed() or (loaded_target!=host.projects.target and host.projects.target):
        status.text = "工程清单已变更，请保留草稿后重新载入。"
        return false
    # Check all open inputs before writing the first draft.
    for file in files:
        if _external(file):
            _choose_file(buffers[file].index)
            status.text = file.get_file()+" 已在外部变更，请核对后重试。"
            return false
    for file in files:
        if not _dirty(file):
            continue
        var doc: Dictionary = buffers[file]
        var text: String = doc.view.text
        if _external(file) or not host.mcu.write_atomic(file,text.to_utf8_buffer()):
            _choose_file(doc.index)
            status.text = "保存失败，已保留草稿。请检查 "+file
            return false
        doc.hash = FileAccess.get_sha256(file)
        doc.saved = text
    _buttons()
    if semantic_button.button_pressed:
        semantic.stop()
        _invalidate()
    return true

func compile_and_run(run_now := true) -> void:
    if host.active or host.projects.compiler.job.is_started() or not path or loaded_target != host.projects.target:
        return
    host.projects.request("run_build" if run_now else "build")
