extends HBoxContainer
## Compare only verified snapshot entries with the current project's editable inputs.

var panel
var host
var header: Control
var version := Label.new()
var snapshot := CodeEdit.new()
var toggle := Button.new()
var rebuild := Button.new()
var snapshot_file := ""
var elapsed := 0.0

var allow_points := false

func apply_capabilities(features: Dictionary) -> void:
    allow_points = features.breakpoints
    panel.editor.set_draw_breakpoints_gutter(allow_points)
    controls.get_child(1).visible = features.instruction
    watch.visible = features.memory

func configure_editor(view: CodeEdit) -> void:
    view.set_draw_executing_lines_gutter(true)
    view.add_theme_color_override("executing_line_color",host.ui.MINT)
    view.set_draw_breakpoints_gutter(allow_points)
    # Text edits also emit breakpoint_toggled as lines move. Only clicks express user intent.
    view.gutter_clicked.connect(func(line: int,gutter: int):
        if gutter==0:
            toggle_point(line)
            draw_points.call_deferred()
    )

func setup(owner_panel, tools: Control, column: Control) -> void:
    panel = owner_panel
    host = panel.host
    configure_editor(panel.editor)
    header = tools
    version.size_flags_horizontal = Control.SIZE_EXPAND_FILL
    version.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
    version.mouse_filter = Control.MOUSE_FILTER_STOP
    add_child(version)
    toggle.pressed.connect(func():
        if snapshot.visible:
            return_to_source()
        else:
            show_snapshot()
    )
    add_child(toggle)
    rebuild.text = "重新编译"
    rebuild.pressed.connect(panel.compile_and_run.bind(false))
    add_child(rebuild)
    for btn in [toggle, rebuild]:
        btn.custom_minimum_size.y = 26
        btn.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
    snapshot.editable = false
    snapshot.visible = false
    snapshot.set_draw_line_numbers(true)
    snapshot.add_theme_font_override("font",host.ui.mono)
    snapshot.size_flags_vertical = Control.SIZE_EXPAND_FILL
    column.add_child(snapshot)
    controls.hide()
    column.add_child(controls)
    column.move_child(controls,get_index()+1)
    snapshot.set_draw_executing_lines_gutter(true)
    snapshot.add_theme_color_override("executing_line_color",host.ui.MINT)
    for action in ["继续 F5","指令单步 F11","停止"]:
        var button := Button.new()
        button.text = action
        controls.add_child(button)
        match action:
            "继续 F5": button.pressed.connect(host._start)
            "指令单步 F11": button.pressed.connect(step)
            "停止": button.pressed.connect(host._stop)
    watch.size_flags_horizontal = Control.SIZE_EXPAND_FILL
    watch.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
    watch.mouse_filter = Control.MOUSE_FILTER_STOP
    watch.add_theme_color_override("font_color",host.ui.MINT)
    controls.add_child(watch)

func _process(delta: float) -> void:
    if not is_visible_in_tree():
        return
    if controls.visible:
        controls.get_child(0).disabled = not host.debug_paused or host.debugger._waiting
        controls.get_child(1).disabled = not host.debug_paused or host.debugger._waiting
        update_watch()
    elapsed += delta
    if elapsed >= 0.75:
        elapsed = 0
        refresh()

func relative_file() -> String:
    return panel.path.trim_prefix(host.projects.target.get_base_dir().trim_suffix("/")+"/")

func _compare() -> String:
    var target: String = host.projects.target
    if panel.loaded_target!=target:
        return "无法核对"
    return compare_project()

func compare_project() -> String:
    var target: String = host.projects.target
    var debug = host.debugger
    if not target:
        return "无法核对"
    if panel.is_dirty():
        return "未保存"
    if not debug.source_hashes or not debug._rows:
        return "无法核对"
    if target.get_extension().to_lower()=="simfw":
        if not debug.source_manifest:
            return "未构建"
        var manifest := FileAccess.open(target,FileAccess.READ)
        if not manifest or manifest.get_length()>panel.MAX_SOURCE:
            return "无法核对"
        var parsed := JSON.new()
        if parsed.parse(manifest.get_as_text())!=OK or parsed.data!=debug.source_manifest:
            return "已修改"
    elif debug.source_manifest or not debug.source_hashes.has(target.get_file()):
        return "未构建"
    var inputs: Array = panel.source_files(target)
    if inputs.is_empty():
        return "无法核对"
    var budget: int = 8*panel.MAX_SOURCE
    for file in inputs:
        var name: String = file.trim_prefix(target.get_base_dir().trim_suffix("/")+"/")
        var input := FileAccess.open(file,FileAccess.READ)
        if not input or input.get_length()>mini(budget,panel.MAX_SOURCE) or not debug.source_hashes.has(name):
            return "无法核对"
        budget -= input.get_length()
        var digest: String = debug.source_hashes[name]
        if FileAccess.get_sha256(file)!=digest or (panel.loaded_target==target and file==panel.path and panel.saved_hash!=digest):
            return "已修改"
    return "源码一致"

func refresh() -> String:
    var state := _compare()
    var build = host.projects.compiler
    var failed: bool = build.error!="" and build.project==host.projects.project_id and build.requested==host.projects.target and build.previous==host.fw_path
    version.text = ("编译失败，保留原固件 · " if failed else "")+state+" · "+host.fw_path.get_file()
    version.add_theme_color_override("font_color",host.ui.MINT if state=="源码一致" and not failed else host.ui.WARN)
    version.tooltip_text = version.text+"\n"+host.fw_path
    toggle.text = "返回编辑" if snapshot.visible else "查看快照"
    toggle.disabled = not snapshot.visible and not host.debugger._sources.has(relative_file())
    rebuild.disabled = host.active or not panel.path or build.job.is_started() or snapshot.visible
    draw_points()
    if pending:
        version.text += " · 待构建 %d"%pending.size()
    toggle.visible = not controls.visible
    rebuild.visible = not controls.visible
    return state

func show_snapshot(file := "") -> void:
    snapshot_file = file if file else relative_file()
    if not host.debugger._sources.has(snapshot_file):
        return
    snapshot.text = host.debugger._sources[snapshot_file]
    mark_snapshot()
    panel.editor.hide()
    header.hide()
    snapshot.show()
    panel.status.text = "只读固件快照 · "+snapshot_file
    snapshot.grab_focus()
    refresh()

func close_snapshot() -> void:
    snapshot.hide()
    header.show()
    panel.editor.show()

func return_to_source() -> void:
    close_snapshot()
    panel._buttons()
    panel.editor.grab_focus()
    refresh()

var pending := {}
var point_target := ""
var marking := false
var attached_here := false

func reset_points() -> void:
    point_target = ""
    pending.clear()

func attach_points() -> bool:
    if not point_target or point_target!=host.projects.target or host.debugger._attached or host.debugger._breakpoints.is_empty():
        return true
    attached_here = host.session.debug_enable(true)
    return attached_here

func end_session() -> void:
    if controls.visible:
        clear_execution()
        controls.hide()
        close_snapshot()
        if is_visible_in_tree():
            panel.editor.grab_focus()
        panel._buttons()
        refresh()
    following = false
    if attached_here and not host.debugger.visible:
        host.debugger._detach()
    attached_here = false

func _digest() -> String:
    return panel.editor.text.sha256_text() if panel.editor.text!=panel.saved_text else panel.saved_hash

func toggle_point(line: int) -> void:
    if not allow_points or marking or not panel.path or panel.loaded_target!=host.projects.target or line<0 or line>=panel.editor.get_line_count():
        return
    if point_target!=host.projects.target:
        reset_points()
    point_target = host.projects.target
    var file := relative_file()
    var key := "%s:%d"%[file,line+1]
    var debug = host.debugger
    if pending.has(key):
        pending.erase(key)
        panel.status.text = "已取消待构建断点"
    elif _compare()!="源码一致":
        pending[key] = [file,line,_digest()]
        panel.status.text = "待构建 · "+key
    elif not debug._line_starts.has(key):
        panel.status.text = "无法绑定 · 该行没有可执行指令"
    else:
        debug.toggle_source_line(file,line)
        panel.status.text = "断点 %d · F9 切换"%debug._breakpoints.size()
    refresh()

func bind_pending() -> void:
    if point_target!=host.projects.target:
        reset_points()
        return
    if pending.is_empty():
        return
    var debug = host.debugger
    var points: PackedInt64Array = debug._breakpoints.duplicate()
    var failed := PackedStringArray()
    for key in pending:
        var item: Array = pending[key]
        if debug.source_hashes.get(item[0])!=item[2] or not debug._line_starts.has(key) or points.size()>=debug.MAX_BREAKPOINTS:
            failed.append(key)
        elif not points.has(debug._line_starts[key]):
            points.append(debug._line_starts[key])
    pending.clear()
    debug._replace_breakpoints(points)
    if failed:
        host.ui.dock.output.text += "\n无法绑定断点，请核对源码和可执行行 · "+", ".join(failed)
        panel.status.text = "无法绑定 · "+", ".join(failed)

func draw_points() -> void:
    if marking or not panel or not host.debugger:
        return
    marking = true
    var code: CodeEdit = panel.editor
    var debug = host.debugger
    code.clear_breakpointed_lines()
    if panel.path and panel.loaded_target==host.projects.target:
        var file := relative_file()
        var digest := _digest()
        var matches: bool = debug.source_hashes.get(file)==digest
        code.add_theme_color_override("breakpoint_color",debug.RED if matches else debug.SUN)
        if matches:
            for pc in debug._breakpoints:
                var row: Dictionary = debug._row_at(pc)
                if row.get("file")==file:
                    code.set_line_as_breakpoint(row.line-1,true)
        if point_target==panel.loaded_target:
            for point in pending.values():
                if point[0]==file and point[2]==digest:
                    code.set_line_as_breakpoint(point[1],true)
    if snapshot.visible:
        mark_snapshot()
    marking = false

var controls := HBoxContainer.new()
var watch := Label.new()
var following := false

func shortcut(event: InputEventKey) -> bool:
    match event.keycode:
        KEY_F11: step()
        KEY_F5:
            if event.shift_pressed:
                host._stop()
            else:
                host._start()
        KEY_F8: host._open_debugger()
        KEY_F9:
            if snapshot.visible:
                host.debugger.toggle_source_line(snapshot_file,snapshot.get_caret_line())
                mark_snapshot()
            else:
                toggle_point(panel.editor.get_caret_line())
        KEY_F12: host.ui.analyzer.open()
        _: return false
    return true

func step() -> void:
    if host.debug_paused and controls.get_child(1).visible:
        host.debugger._issue(&"debug_step_instruction")

func clear_execution() -> void:
    for view in [snapshot,panel.editor]:
        for line in view.get_executing_lines():
            view.set_line_background_color(line,Color.TRANSPARENT)
        view.clear_executing_lines()
    host.ui.dock.mark_lines()

func mark_snapshot() -> void:
    snapshot.clear_breakpointed_lines()
    for pc in host.debugger._breakpoints:
        var row: Dictionary = host.debugger._row_at(pc)
        if row.get("file")==snapshot_file:
            snapshot.set_line_as_breakpoint(row.line-1,true)

func follow_state(force := false) -> void:
    if force or attached_here or (panel.path and point_target and point_target==host.projects.target and host.debugger._attached):
        following = true
    if not following:
        return
    if not host.debugger._attached:
        end_session()
        panel.hide()
        return
    clear_execution()
    if not host.debug_paused:
        if controls.visible:
            panel.status.text = "运行中 · F6 暂停"
            watch.text = ""
            watch.tooltip_text = ""
        return
    var debug = host.debugger
    var row: Dictionary = debug._row_at(debug._pc)
    panel.show()
    controls.show()
    panel.hints.stop()
    panel.semantic.stop()
    panel.editor.cancel_code_completion()
    header.hide()
    var label := "PC 0x%08X"%debug._pc
    var view: CodeEdit = panel.editor
    if row.is_empty():
        snapshot.hide()
        panel.editor.show()
        label += " · 无对应源码行"
    else:
        var files: Array = panel.source_files(host.projects.target)
        var file: String = host.projects.target.get_base_dir().path_join(row.file)
        if _compare()=="源码一致" and file in files:
            if file!=panel.path:
                panel._choose_file(files.find(file))
                view = panel.editor
        if panel.path!=file or file not in files or _compare()!="源码一致":
            show_snapshot(row.file)
            view = snapshot
            label += " · 只读快照"
        else:
            snapshot.hide()
            panel.editor.show()
        var line: int = row.line-1
        label += " · %s:%d"%[row.file,row.line]
        view.set_line_as_executing(line,true)
        view.set_line_background_color(line,Color(0.361,0.710,0.647,0.14))
        view.set_caret_line(line)
        view.center_viewport_to_caret.call_deferred()
    panel.editor.editable = false
    panel.status.text = label
    panel.status.tooltip_text = label
    view.grab_focus()
    refresh()
    update_watch()

func update_watch() -> void:
    if not host.debug_paused:
        return
    var values := PackedStringArray()
    for item in host.debugger._watch_items.values():
        values.append(item.get_text(0)+" = "+item.get_text(2))
    watch.text = "   ·   ".join(values) if values else "F8 添加观察变量"
    watch.tooltip_text = "\n".join(values)
