extends Window
## All bridge calls and signals run on the main thread. Reads belong to a
## single stopped snapshot; a resume, reload or newer read invalidates them.

signal points_changed
signal start_requested
signal stop_requested

const Design := preload("res://UiTheme.gd")
const TEAL := Design.ACCENT
const DIM := Design.DIM
const WHITE := Design.INK
const SUN := Design.WARN
const RED := Design.ERROR
const MAX_BREAKPOINTS := 128
const MAX_TARGETS := 43008
const MAX_WATCHES := 16
const REG_NAMES := ["R0", "R1", "R2", "R3", "R4", "R5", "R6", "R7", "R8", "R9", "R10", "R11", "R12", "SP", "LR", "PC", "xPSR"]
const REASONS := {
    "breakpoint": "断点命中", "source_step": "源码单步", "source_step_limit": "源码步数达到上限",
    "pause": "手动暂停", "paused": "已暂停", "instruction_step": "指令单步",
    "step": "指令单步", "sleeping": "等待中断", "entry": "固件入口", "running": "运行中"
}

var _session: RefCounted
var _features: Dictionary
var _line_break: Button
var _attached: bool:
    get: return _session != null and _session.debug_attached()
var _paused: bool:
    get: return _session != null and _session.is_paused()
var _has_state := false
var _waiting: bool:
    get: return _session != null and _session.command_pending()
var _pc := -1
var _pending_trace := 0
var _replay_pc := -1
var source_hashes := {}
var source_manifest := {}
var _firmware_hash := ""
var index_path := ""
var _sources := {}
var _rows := {}
var _addresses := PackedInt64Array()
var _line_starts := {}
var _variables: Array[Dictionary] = []
var _raw_points := {}
var _breakpoints := PackedInt64Array()
var _shown_file := ""
var _marking := false
var _next_id := 0
var _memory_id := -1
var _pending := {}
var _watch_items := {}
var _last_registers := PackedInt64Array()
var _mono := SystemFont.new()

var _status := Label.new()
var _detail := Label.new()
var _hint := Label.new()
var _banner := Label.new()
var _files := OptionButton.new()
var _source := CodeEdit.new()
var _bp_address := LineEdit.new()
var _bp_picker := OptionButton.new()
var _reg_values: Array[Label] = []
var _memory_address := LineEdit.new()
var _memory := TextEdit.new()
var _count := OptionButton.new()
var _watch_tree := Tree.new()
var _watch_picker := OptionButton.new()
var _run: Button
var _pause: Button
var _step: Button
var _line_step: Button
var _refresh: Button
var _add_watch_button: Button


func _init() -> void:
    visible = false
    title = "SimLab  /  Cortex-M3 调试器"
    force_native = DisplayServer.get_name() != "headless"
    initial_position = Window.WINDOW_INITIAL_POSITION_CENTER_MAIN_WINDOW_SCREEN
    min_size = Vector2i(800, 600)
    size = Vector2i(1120, 720)
    close_requested.connect(hide)
    theme = preload("res://UiTheme.gd").build_theme()
    window_input.connect(_shortcut)
    _mono.font_names = PackedStringArray(["Cascadia Mono", "Consolas", "DejaVu Sans Mono"])
    _build()


func setup(mcu: Node, session: RefCounted) -> void:
    _session = session
    _features = session.debug_capabilities()
    if _features.control:
        mcu.connect(&"debug_state", _on_state)
    if _features.memory:
        mcu.connect(&"debug_memory", _on_memory)
    _step.visible = _features.instruction
    _line_step.visible = _features.source
    _source.set_draw_breakpoints_gutter(_features.breakpoints)
    _line_break.visible = _features.breakpoints
    _bp_address.get_parent().visible = _features.breakpoints
    _bp_picker.get_parent().visible = _features.breakpoints
    _watch_tree.get_parent().get_parent().visible = _features.memory
    mark_stopped()


func show_debugger() -> void:
    if not _features.control:
        return
    if not visible:
        if force_native:
            var room := DisplayServer.screen_get_usable_rect(get_parent().get_window().current_screen)
            size = size.min(room.size - Vector2i(36, 72)).max(min_size)
        show()
    if force_native:
        grab_focus()
    if not _attached:
        if not _session.debug_enable(true):
            _note("无法启用调试，请重新启动固件。", RED)
            return
        _sync_breakpoints()
        _buttons()
        _note("F5 启动或继续，Shift+F5 停止。关闭窗口保留调试。")


func _detach() -> void:
    if _attached and not _session.debug_enable(false):
        _note("未能退出调试，请重试。", RED)
        return
    mark_stopped()
    hide()


func show_access(pc: int) -> void:
    var attaching: bool = not _attached and _session.is_active()
    show_debugger()
    _pending_trace = pc if attaching and _attached else 0
    _select_access(pc)

func _select_access(pc: int) -> void:
    var row := _row_at(pc)
    if not row or row.line > _sources[row.file].count("\n")+1:
        _note("历史访问 0x%08X · 无匹配的源码映射"%pc,SUN)
        return
    _choose_source(_sources.keys().find(row.file))
    _source.set_caret_line(row.line-1)
    _source.center_viewport_to_caret()
    _source.select(row.line-1,0,row.line-1,_source.get_line(row.line-1).length())
    _note("历史访问 0x%08X · %s 第 %d 行 · 当前 PC 见寄存器"%[pc,row.file,row.line],SUN)

func mark_stopped() -> void:
    _pending_trace = 0
    _has_state = false
    _pc = -1
    _replay_pc = -1
    _last_registers.clear()
    _status.text = "待启动"
    _status.add_theme_color_override("font_color", DIM)
    _detail.text = "按 F5 启动固件"
    for value in _reg_values:
        value.text = "········"
    _discard_reads()
    _mark_pc(false)
    _buttons()


func _label(parent: Control, caption: String, tint: Color = DIM, label: Label = null) -> Label:
    if label == null:
        label = Label.new()
    label.text = caption
    label.add_theme_color_override("font_color", tint)
    parent.add_child(label)
    return label


func _button(parent: Control, caption: String, action: Callable) -> Button:
    var button := Button.new()
    button.text = caption
    button.pressed.connect(action)
    parent.add_child(button)
    return button


func _row(parent: Control) -> HBoxContainer:
    var bar := HBoxContainer.new()
    bar.add_theme_constant_override("separation", 7)
    parent.add_child(bar)
    return bar


func _stretch(control: Control) -> void:
    control.size_flags_horizontal = Control.SIZE_EXPAND_FILL
    if control is Label:
        control.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
    if control is OptionButton:
        control.fit_to_longest_item = false
        control.clip_text = true


func _build() -> void:
    var board := PanelContainer.new()
    add_child(board)
    board.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
    var skin := StyleBoxFlat.new()
    skin.bg_color = Design.BG
    skin.set_content_margin_all(14)
    board.add_theme_stylebox_override("panel", skin)
    var layout := VBoxContainer.new()
    layout.add_theme_constant_override("separation", 9)
    board.add_child(layout)
    var header := _row(layout)
    var chip_title := _label(header, "STM32F103", WHITE)
    chip_title.add_theme_font_override("font", Design.ui_font(600))
    _label(header, "  /  DBG  ", DIM)
    _label(header, "待启动", SUN, _status)
    _label(header, "", DIM, _detail)
    _stretch(_detail)
    _button(header, "退出调试", _detach).tooltip_text = "解除调试并继续运行；关闭窗口则保留断点"
    var bar := _row(layout)
    _run = _button(bar, "继续  F5", resume_execution)
    _run.add_theme_stylebox_override("normal", Design.cta_style("normal", 12, 4))
    _run.add_theme_stylebox_override("hover", Design.cta_style("hover", 12, 4))
    _run.add_theme_stylebox_override("pressed", Design.cta_style("pressed", 12, 4))
    for state in ["", "_hover", "_pressed", "_focus"]:
        _run.add_theme_color_override("font" + state + "_color", Design.CTA_TEXT)
    _pause = _button(bar, "暂停  F6", _issue.bind(&"debug_pause"))
    _step = _button(bar, "指令单步  F11", _issue.bind(&"debug_step_instruction"))
    _line_step = _button(bar, "源码单步  F10", _step_source)
    _button(bar, "定位 PC", _mark_pc.bind(true))
    _label(layout, "", DIM, _banner)
    _stretch(_banner)
    var split := HSplitContainer.new()
    split.size_flags_vertical = Control.SIZE_EXPAND_FILL
    layout.add_child(split)
    var left := VBoxContainer.new()
    left.custom_minimum_size.x = 345
    _stretch(left)
    left.size_flags_stretch_ratio = 1.45
    split.add_child(left)
    _build_source(left)
    var right := VBoxContainer.new()
    right.custom_minimum_size.x = 350
    _stretch(right)
    split.add_child(right)
    _build_inspector(right)
    _label(layout, "", DIM, _hint)
    _stretch(_hint)


func _build_source(left: Control) -> void:
    var bar := _row(left)
    var src_head := _label(bar, "源码", WHITE)
    src_head.add_theme_font_override("font", Design.ui_font(600))
    bar.add_child(_files)
    _stretch(_files)
    _files.item_selected.connect(_choose_source)
    _line_break = _button(bar, "行断点  F9", _line_button)
    _source.editable = false
    _source.caret_draw_when_editable_disabled = true
    _source.set_draw_breakpoints_gutter(true)
    _source.set_draw_executing_lines_gutter(true)
    _source.set_draw_line_numbers(true)
    _source.breakpoint_toggled.connect(_toggle_line)
    _source.size_flags_vertical = Control.SIZE_EXPAND_FILL
    _source.add_theme_font_override("font", _mono)
    _source.add_theme_color_override("font_readonly_color", WHITE)
    _source.add_theme_color_override("line_number_color", Design.MUTE)
    _source.add_theme_color_override("breakpoint_color", RED)
    _source.add_theme_color_override("executing_line_color", TEAL)
    var syntax := CodeHighlighter.new()
    Design.apply_c_syntax(syntax)
    _source.syntax_highlighter = syntax
    left.add_child(_source)
    bar = _row(left)
    _label(bar, "地址断点", DIM)
    _bp_address.placeholder_text = "0x08000000"
    _bp_address.max_length = 10
    _bp_address.text_submitted.connect(func(_text: String): _raw_breakpoint())
    bar.add_child(_bp_address)
    _stretch(_bp_address)
    _button(bar, "添加 / 移除", _raw_breakpoint)
    bar = _row(left)
    bar.add_child(_bp_picker)
    _stretch(_bp_picker)
    _button(bar, "移除选中", _remove_breakpoint)
    _button(bar, "清空", _replace_breakpoints.bind(PackedInt64Array()))


func _build_inspector(right: Control) -> void:
    var reg_bar := _row(right)
    var reg_head := _label(reg_bar, "CPU 寄存器", WHITE)
    reg_head.add_theme_font_override("font", Design.ui_font(600))
    _label(reg_bar, "  青色表示本次变化", Design.MUTE)
    var grid_wrap := PanelContainer.new()
    grid_wrap.add_theme_stylebox_override("panel", Design.box(Design.STAGE, 4, 12, 8, Design.LINE))
    right.add_child(grid_wrap)
    var grid := GridContainer.new()
    grid.columns = 4
    grid.add_theme_constant_override("h_separation", 10)
    grid.add_theme_constant_override("v_separation", 3)
    grid_wrap.add_child(grid)
    for reg in REG_NAMES:
        _label(grid, reg, Design.MUTE)
        var value := _label(grid, "········", WHITE)
        value.add_theme_font_override("font", _mono)
        _stretch(value)
        _reg_values.append(value)
    var tabs := TabContainer.new()
    tabs.size_flags_vertical = Control.SIZE_EXPAND_FILL
    right.add_child(tabs)
    var watch := VBoxContainer.new()
    watch.name = "变量观察"
    tabs.add_child(watch)
    var bar := _row(watch)
    _stretch(_watch_picker)
    bar.add_child(_watch_picker)
    _add_watch_button = _button(bar, "观察", _add_watch)
    _button(bar, "移除", _remove_watch)
    _watch_tree.columns = 3
    _watch_tree.hide_root = true
    _watch_tree.select_mode = Tree.SELECT_ROW
    _watch_tree.column_titles_visible = true
    _watch_tree.set_column_title(0, "变量")
    _watch_tree.set_column_title(1, "类型")
    _watch_tree.set_column_title(2, "十进制")
    _watch_tree.set_column_expand_ratio(0, 4)
    _watch_tree.set_column_expand_ratio(1, 2)
    _watch_tree.set_column_expand_ratio(2, 4)
    _watch_tree.size_flags_vertical = Control.SIZE_EXPAND_FILL
    watch.add_child(_watch_tree)
    _label(watch, "仅全局 / 静态整数，不含栈变量及优化掉的值。")
    var mem := VBoxContainer.new()
    mem.name = "内存监视"
    tabs.add_child(mem)
    bar = _row(mem)
    _memory_address.text = "0x20000000"
    _memory_address.max_length = 10
    _memory_address.text_submitted.connect(func(_text: String): _read_range())
    _stretch(_memory_address)
    bar.add_child(_memory_address)
    for length in [16, 32, 64, 128, 256]:
        _count.add_item("%d B" % length, length)
    _count.select(2)
    bar.add_child(_count)
    _refresh = _button(bar, "读取", _read_range)
    _memory.editable = false
    _memory.size_flags_vertical = Control.SIZE_EXPAND_FILL
    _memory.add_theme_font_override("font", _mono)
    _memory.add_theme_font_size_override("font_size", 14)
    _memory.add_theme_color_override("font_readonly_color", WHITE)
    mem.add_child(_memory)
    _label(mem, "十六进制地址 · 只读 Flash / SRAM")


func _note(message: String, tint: Color = DIM) -> void:
    _hint.text = message
    _hint.tooltip_text = message
    _hint.add_theme_color_override("font_color", tint)


func _buttons() -> void:
    _pause.disabled = not _has_state or _paused or _waiting
    _run.text = "继续  F5" if _has_state else "启动  F5"
    _run.disabled = _waiting or (not _paused if _has_state else not _attached)
    _step.disabled = not _paused or _waiting
    _refresh.disabled = _step.disabled
    _line_step.disabled = _step.disabled or _rows.size() < 2
    _line_step.tooltip_text = "运行到不同源码行，包含函数调用" if not _rows.is_empty() else "无源码映射，请用 F11 指令单步"


func resume_execution() -> void:
    if not _has_state:
        start_requested.emit()
    else:
        _issue(&"debug_continue")


func pause_execution() -> void:
    _issue(&"debug_pause")


func _shortcut(event: InputEvent) -> void:
    if not event is InputEventKey or not event.pressed or event.echo:
        return
    match event.keycode:
        KEY_F5:
            if event.shift_pressed:
                stop_requested.emit()
            else:
                resume_execution()
        KEY_F6: _issue(&"debug_pause")
        KEY_F9:
            if _features.breakpoints: _line_button()
        KEY_F10:
            if _features.source: _step_source()
        KEY_F11:
            if _features.instruction: _issue(&"debug_step_instruction")
        _: return
    set_input_as_handled()


func _in_memory(address: int, length: int) -> bool:
    return length > 0 and ((address >= 0x08000000 and address <= 0x08010000 - length) or (address >= 0x20000000 and address <= 0x20005000 - length))


func _hex(text: String) -> int:
    var digits := text.strip_edges().to_lower().trim_prefix("0x")
    if digits.is_empty() or digits.length() > 8:
        return -1
    for ch in digits:
        if not "0123456789abcdef".contains(ch):
            return -1
    return digits.hex_to_int()


func _uint(value: Variant) -> int:
    if typeof(value) not in [TYPE_FLOAT, TYPE_INT] or value < 0 or value > 0xffffffff or int(value) != value:
        return -1
    return int(value)


# Reject directory traversal, Windows alternate data streams and symlinks.
func _load_source(base: String, file: String, digest: String) -> String:
    if file.is_empty() or file.is_absolute_path() or file.contains("\\") or file.contains(":"):
        return ""
    var path := base
    for part in ("source/" + file).split("/"):
        var dir := DirAccess.open(path)
        if part in ["", ".", ".."] or part != part.strip_edges() or part.ends_with(".") or dir == null or dir.is_link(part):
            return ""
        path = path.path_join(part)
    var f := FileAccess.open(path, FileAccess.READ)
    if f == null or f.get_length() > 1024 * 1024:
        return ""
    var data := f.get_buffer(f.get_length())
    var hash := HashingContext.new()
    hash.start(HashingContext.HASH_SHA256)
    if data.is_empty() or hash.update(data) != OK or hash.finish().hex_encode() != digest:
        return ""
    return data.get_string_from_utf8()


func _read_symbols(path: String) -> String:
    var file := FileAccess.open(index_path, FileAccess.READ)
    if file == null:
        return "未找到 .debug.json"
    if file.get_length() > 8 * 1024 * 1024:
        return "映射文件过大"
    var json := JSON.new()
    if json.parse(file.get_as_text()) != OK or not json.data is Dictionary:
        return "映射文件无效"
    var data: Dictionary = json.data
    if _uint(data.get("schema")) != 2 or not data.get("files") is Array or not data.get("lines") is Array or not data.get("variables") is Array:
        return "需要重新生成第 2 版调试映射"
    var key := path.get_extension().to_lower() + "_sha256"
    if _firmware_hash.is_empty() or data.get(key) != _firmware_hash:
        return "固件与映射的 SHA-256 不匹配"
    if data.get("simfw") is Dictionary:
        source_manifest = data.simfw
    var digests: Variant = data.get("source_sha256")
    var line_counts := {}
    var bytes_left := 8 * 1024 * 1024
    if digests is Dictionary:
        for file_name in data.files:
            if not file_name is String or not digests.get(file_name) is String:
                continue
            if _sources.size() >= 128 or bytes_left <= 0:
                break
            var code := _load_source(index_path.get_base_dir(), file_name, digests[file_name])
            if not code.is_empty():
                bytes_left -= code.length()
                source_hashes[file_name] = digests[file_name]
                _sources[file_name] = code
                line_counts[file_name] = code.count("\n") + 1
                _files.add_item(file_name)
    for row in data.lines:
        if not row is Dictionary or not row.get("file") is String or not _sources.has(row.file):
            continue
        var address := _uint(row.get("address"))
        var line := _uint(row.get("line"))
        var end := _uint(row.get("end_address", address + 2))
        if line <= 0 or line > line_counts[row.file] or address % 2 or not _in_memory(address, end - address):
            continue
        _rows[address] = {"file": row.file, "line": line, "end": end}
    _addresses = PackedInt64Array(_rows.keys())
    _addresses.sort()
    for address in _addresses:
        var row: Dictionary = _rows[address]
        var line_key := "%s:%d" % [row.file, row.line]
        if not _line_starts.has(line_key):
            _line_starts[line_key] = address
    for symbol in data.variables:
        if not symbol is Dictionary or not symbol.get("name") is String or not symbol.get("signed") is bool:
            continue
        var address := _uint(symbol.get("address"))
        var length := _uint(symbol.get("size"))
        if symbol.get("kind") not in ["static", "global"] or length not in [1, 2, 4] or not _in_memory(address, length):
            continue
        _variables.append({"name": symbol.name, "address": address, "size": length, "signed": symbol.signed, "kind": symbol.kind})
        _watch_picker.add_item("%s  ·  0x%08X" % [symbol.name, address])
    if _rows.is_empty():
        return "源码缺失、校验不符或没有可执行行"
    var result := "%d 个映射地址 · %d 个可观察变量" % [_rows.size(), _variables.size()]
    if _sources.size() != data.files.size():
        result += " · 部分源码未通过校验"
    return result


func set_firmware_path(path: String, reference := "") -> void:
    index_path = reference if reference else path.get_basename()+".debug.json"
    mark_stopped()
    var previous := _firmware_hash
    _firmware_hash = FileAccess.get_sha256(path) if FileAccess.file_exists(path) else ""
    var same_image := not _firmware_hash.is_empty() and _firmware_hash == previous
    var saved_watches: Array[Dictionary] = []
    var restore_watches := same_image and not _variables.is_empty()
    if restore_watches:
        for i in _watch_items:
            saved_watches.append(_variables[i])
    var previous_hashes := source_hashes.duplicate()
    var saved_lines := {}
    if same_image:
        for address in _breakpoints:
            if not _raw_points.has(address):
                saved_lines[address] = _row_at(address)
    else:
        _breakpoints.clear()
        _bp_address.clear()
    _files.clear()
    source_hashes.clear()
    source_manifest = {}
    _sources.clear()
    _line_starts.clear()
    _rows.clear()
    _addresses.clear()
    _variables.clear()
    _watch_picker.clear()
    _watch_items.clear()
    _watch_tree.clear()
    _watch_tree.create_item()
    _shown_file = ""
    _marking = true
    _source.text = ""
    _marking = false
    var result := _read_symbols(path)
    _banner.text = path.get_file() + "   /   只读快照   /   " + result
    _banner.tooltip_text = path + "\n" + result
    if _rows.is_empty():
        _source.placeholder_text = result + "。\n可使用地址断点、F11 指令单步和内存监视。"
    else:
        _choose_source(0)
    for address in saved_lines:
        var file: String = saved_lines[address].get("file","")
        if saved_lines[address] != _row_at(address) or previous_hashes.get(file)!=source_hashes.get(file):
            _breakpoints.remove_at(_breakpoints.find(address))
    _sync_breakpoints()
    _add_watch_button.disabled = _variables.is_empty()
    _watch_picker.disabled = _variables.is_empty()
    if _variables.is_empty():
        _watch_picker.add_item("无可观察变量，可切换到内存监视")
    var indices := []
    if restore_watches:
        for symbol in saved_watches:
            var index := _variables.find(symbol)
            if index >= 0:
                indices.append(index)
    else:
        indices = range(mini(4, _variables.size()))
    for i in indices:
        _watch_picker.select(i)
        _add_watch()
    _buttons()


func source_at(pc: int) -> Dictionary:
    var row := _row_at(pc)
    if row.is_empty():
        return {}
    var code: String = _sources[row.file]
    return {"where": "%s  ·  第 %d 行" % [row.file,row.line],
            "code": code.get_slice("\n",row.line-1).strip_edges()}


func can_replay(path: String, pc: int) -> bool:
    return _features.breakpoints and _in_memory(pc,2) and not _firmware_hash.is_empty() and FileAccess.file_exists(path) \
        and FileAccess.get_sha256(path) == _firmware_hash \
        and (_breakpoints.has(pc) or _breakpoints.size() < MAX_BREAKPOINTS)


func add_replay_point(pc: int) -> bool:
    show_debugger()
    if not _attached:
        return false
    if not _breakpoints.has(pc):
        var next := _breakpoints.duplicate()
        next.append(pc)
        _replace_breakpoints(next)
        if not _breakpoints.has(pc):
            return false
        _raw_points[pc] = true
    _bp_address.text = "0x%08X" % pc
    return true


func trace_replay(pc: int) -> void:
    _replay_pc = pc


func _row_at(pc: int) -> Dictionary:
    var i := _addresses.bsearch(pc, false) - 1
    if i < 0:
        return {}
    var row: Dictionary = _rows[_addresses[i]]
    return row if pc < row.end else {}


func _choose_source(index: int) -> void:
    _files.select(index)
    _shown_file = _files.get_item_text(index)
    _marking = true
    _source.text = _sources[_shown_file]
    _marking = false
    _mark_breakpoints()
    _mark_pc(false)


func _mark_pc(follow: bool) -> void:
    for line in _source.get_executing_lines():
        _source.set_line_background_color(line, Color.TRANSPARENT)
    _source.clear_executing_lines()
    if not _paused:
        return
    var row := _row_at(_pc)
    if row.is_empty():
        if follow:
            _note("当前 PC 没有匹配的源码行，可用 F11 指令单步。", SUN)
        return
    if row.file != _shown_file:
        if not follow:
            return
        _choose_source(_sources.keys().find(row.file))
    var line: int = row.line - 1
    _source.set_line_as_executing(line, true)
    _source.set_line_background_color(line, Color(0.361, 0.710, 0.647, 0.14))
    if follow:
        _source.set_caret_line(line)
        _source.center_viewport_to_caret()


func _mark_breakpoints() -> void:
    _marking = true
    _source.clear_breakpointed_lines()
    for address in _breakpoints:
        var row := _row_at(address)
        if not row.is_empty() and row.file == _shown_file:
            _source.set_line_as_breakpoint(row.line - 1, true)
    _marking = false


func _sync_breakpoints() -> void:
    _replace_breakpoints(_breakpoints)


func _replace_breakpoints(points: PackedInt64Array) -> void:
    if not _features.breakpoints:
        return
    points.sort()
    if points.size() > MAX_BREAKPOINTS or not _session.set_breakpoints(points):
        _note("断点未更新，请检查地址和数量（最多 128 个）。", RED)
        _mark_breakpoints()
        return
    for address in _raw_points.keys():
        if not points.has(address):
            _raw_points.erase(address)
    _breakpoints = points
    _bp_picker.clear()
    for address in points:
        var row := _row_at(address)
        var text := "0x%08X" % address
        if not row.is_empty():
            text += "  %s:%d" % [row.file, row.line]
        _bp_picker.add_item(text)
    if points.is_empty():
        _bp_picker.add_item("暂无断点")
    _bp_picker.disabled = points.is_empty()
    _mark_breakpoints()
    points_changed.emit()
    _note("%d 个断点 · 可在源码左侧或按 F9 切换行断点。" % points.size())


func _line_button() -> void:
    _toggle_line(_source.get_caret_line())


func _toggle_line(zero_based: int) -> void:
    if _marking:
        return
    toggle_source_line(_shown_file,zero_based)

func toggle_source_line(file: String, zero_based: int) -> void:
    var key := "%s:%d" % [file, zero_based + 1]
    if not _line_starts.has(key):
        _mark_breakpoints()
        _note("这行没有可执行指令，请选择有映射的源码行。", SUN)
        return
    var next := PackedInt64Array()
    for bp in _breakpoints:
        var row := _row_at(bp)
        if row.is_empty() or row.file != file or row.line != zero_based + 1:
            next.append(bp)
    if next.size() == _breakpoints.size():
        next.append(_line_starts[key])
    _replace_breakpoints(next)


func _raw_breakpoint() -> void:
    var address := _hex(_bp_address.text) & ~1
    if not _in_memory(address, 2):
        _note("地址应为 Flash 或 SRAM 中的十六进制指令地址。", RED)
        return
    var next := _breakpoints.duplicate()
    if next.has(address):
        next.remove_at(next.find(address))
    else:
        next.append(address)
    _replace_breakpoints(next)
    if _breakpoints.has(address) and next.has(address):
        _raw_points[address] = true
    _bp_address.text = "0x%08X" % address


func _remove_breakpoint() -> void:
    if _bp_picker.selected >= 0 and _bp_picker.selected < _breakpoints.size():
        var next := _breakpoints.duplicate()
        next.remove_at(_bp_picker.selected)
        _replace_breakpoints(next)


func _step_source() -> void:
    if not _paused or _waiting:
        return
    var current := _row_at(_pc)
    var targets := PackedInt64Array()
    for address in _addresses:
        var row: Dictionary = _rows[address]
        if current.is_empty() or row.file != current.file or row.line != current.line:
            targets.append(address)
    if targets.is_empty() or targets.size() > MAX_TARGETS:
        _note("没有其他可用源码行，请按 F11 执行一条指令。", SUN)
        return
    _issue(&"debug_step_source", targets)


func _issue(method: StringName, targets := PackedInt64Array()) -> void:
    if not _has_state or _waiting or (_paused == (method == &"debug_pause")):
        return
    if not _session.debug_command(method, targets):
        _note("指令未被接受，请确认固件状态后重试。", RED)
        return
    _discard_reads()
    _buttons()


func _on_state(state: Dictionary) -> void:
    if not _attached or not _session.is_active() or state.r.size() != 16:
        return
    _has_state = true
    _pc = int(state.r[15]) & ~1
    var reason: String = state.reason
    _status.text = REASONS.get(reason, reason)
    _status.add_theme_color_override("font_color", SUN if _paused else TEAL)
    if _paused:
        _detail.text = "PC 0x%08X   ·   %d µs" % [_pc, state.time_us]
        var vector := int(state.xpsr) & 511
        if vector:
            _detail.text += "   ·   " + str({15:"SysTick", 22:"EXTI0", 23:"EXTI1", 27:"DMA1 CH1", 44:"TIM2", 45:"TIM3", 46:"TIM4", 53:"USART1"}.get(vector, "向量 %d" % vector))
        var values := PackedInt64Array(state.r)
        values.append(state.xpsr)
        for i in values.size():
            var changed := not _last_registers.is_empty() and values[i] != _last_registers[i]
            _reg_values[i].text = "0x%08X" % (values[i] & 0xffffffff)
            _reg_values[i].add_theme_color_override("font_color", TEAL if changed else WHITE)
        _last_registers = values
        _note("暂停快照 · 关闭窗口保留断点，退出调试则继续运行。")
    else:
        _detail.text = "寄存器显示上次暂停快照"
        _note("按 F6 暂停或等待断点命中。")
    _mark_pc(true)
    if _replay_pc == _pc and reason == "breakpoint":
        _note("已停在上次受阻的串口指令前。按 F11 执行，再到主窗口按 F4 查看结果。", SUN)
        _replay_pc = -1
    elif reason == "sleeping":
        _note("CPU 正等待中断，按 F5 恢复计时并等待唤醒。", SUN)
    _buttons()
    if _paused and _pending_trace:
        _select_access(_pending_trace)
        _pending_trace = 0
    _discard_reads()
    if _paused and _features.memory:
        _read_range()
        for index in _watch_items:
            _read_watch(index)


func _discard_reads() -> void:
    _pending.clear()
    _memory_id = -1
    _memory.text = ""
    _memory.placeholder_text = "暂停后读取"
    for item in _watch_items.values():
        item.set_text(2, "···")
        item.set_tooltip_text(2, "")


func _add_watch() -> void:
    if not _features.memory:
        return
    var i := _watch_picker.selected
    if i < 0 or i >= _variables.size() or _watch_items.has(i):
        return
    if _watch_items.size() >= MAX_WATCHES:
        _note("最多可同时观察 16 个变量。", SUN)
        return
    var symbol: Dictionary = _variables[i]
    var item := _watch_tree.create_item(_watch_tree.get_root())
    item.set_metadata(0, i)
    item.set_text(0, symbol.name)
    item.set_tooltip_text(0, "%s  %s  @ 0x%08X" % [symbol.kind, symbol.name, symbol.address])
    item.set_text(1, ("i" if symbol.signed else "u") + str(symbol.size * 8))
    item.set_text(2, "···")
    _watch_items[i] = item
    if _paused and not _waiting:
        _read_watch(i)


func _remove_watch() -> void:
    var item := _watch_tree.get_selected()
    if item == null:
        return
    var index: int = item.get_metadata(0)
    _watch_items.erase(index)
    for id in _pending.keys():
        if _pending[id].index == index:
            _pending.erase(id)
    item.free()


func _read_watch(i: int) -> void:
    var symbol: Dictionary = _variables[i]
    _request(symbol.address, symbol.size, i)


func _read_range() -> void:
    if not _paused or _waiting:
        return
    _pending.erase(_memory_id)
    var address := _hex(_memory_address.text)
    var length := _count.get_selected_id()
    if not _in_memory(address, length):
        _memory.text = "超出 Flash / SRAM 范围，或地址无效。"
        return
    _memory.text = ""
    _memory.placeholder_text = "正在读取…"
    _request(address, length, -1)


func _request(address: int, length: int, index: int) -> void:
    _next_id += 1
    if index == -1:
        _memory_id = _next_id
    _pending[_next_id] = {"index": index, "address": address, "length": length}
    if not _session.read_memory(address, length, _next_id):
        _on_memory(_next_id, address, PackedByteArray(), "读取被拒绝，请重新暂停。")


func _on_memory(id: int, address: int, bytes: PackedByteArray, error: String) -> void:
    if not _pending.has(id):
        return
    var request: Dictionary = _pending[id]
    _pending.erase(id)
    if error.is_empty() and (address != request.address or bytes.size() != request.length):
        error = "返回地址或长度不符"
    var index: int = request.index
    if index == -1:
        if not error.is_empty():
            _memory.text = error
            return
        var rows := PackedStringArray()
        for offset in range(0, bytes.size(), 8):
            var row := "%08X  " % (address + offset)
            for pos in range(offset, mini(offset + 8, bytes.size())):
                row += "%02X " % bytes[pos]
            rows.append(row)
        _memory.text = "\n".join(rows)
    elif _watch_items.has(index):
        var item: TreeItem = _watch_items[index]
        if not error.is_empty():
            item.set_text(2, "不可读")
            item.set_tooltip_text(2, error)
            return
        var raw := 0
        for i in bytes.size():
            raw |= int(bytes[i]) << (8 * i)
        var value := raw
        var bits := 8 * bytes.size()
        if _variables[index].signed and (raw & (1 << (bits - 1))):
            value -= 1 << bits
        item.set_text(2, str(value))
        item.set_tooltip_text(2, "0x%X" % raw)


func rebind_lines(points: Array, previous: Dictionary) -> PackedStringArray:
    var pending := PackedStringArray()
    var next := PackedInt64Array()
    for point in points:
        var file: String = point[1]
        var key := "%s:%d"%[file,point[2]]
        if file and _line_starts.has(key) and _sources.get(file)==previous.get(file):
            var address: int = _line_starts[key]
            if not next.has(address):
                next.append(address)
        else:
            pending.append(key if file else "0x%08X"%point[0])
    _replace_breakpoints(next)
    return pending


func project_settings() -> Dictionary:
    var points := []
    for pc in _breakpoints:
        var row := _row_at(pc)
        points.append([pc,"" if _raw_points.has(pc) else row.get("file",""),0 if _raw_points.has(pc) else row.get("line",0)])
    var watches := []
    for i in _watch_items:
        var v: Dictionary = _variables[i]
        watches.append([v.name,v.address,v.size,v.signed])
    return {"sha256":_firmware_hash,"points":points,"watches":watches}

func apply_project(settings: Dictionary) -> void:
    _raw_points.clear()
    var points := PackedInt64Array()
    var matches: bool = not _firmware_hash.is_empty() and settings.get("sha256","")==_firmware_hash
    if matches:
        for point in settings.points:
            var pc := int(point[0])
            if not _in_memory(pc,2) or pc%2 or points.has(pc):
                continue
            if point[1]=="":
                _raw_points[pc] = true
            else:
                var row := _row_at(pc)
                if row.get("file")!=point[1] or row.get("line")!=point[2]:
                    continue
            points.append(pc)
    _replace_breakpoints(points)
    _watch_items.clear()
    _watch_tree.clear()
    _watch_tree.create_item()
    for i in _variables.size():
        var v: Dictionary = _variables[i]
        if (not matches and i<4) or (matches and settings.watches.has([v.name,v.address,v.size,v.signed])):
            _watch_picker.select(i)
            _add_watch()
