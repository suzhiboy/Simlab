extends Window

var terminals := preload("res://TerminalEditor.gd").new()
var ui
var rows: VBoxContainer
var status: Label
var picker := FileDialog.new()
var output := FileDialog.new()
var export_id := ""
var confirm := ConfirmationDialog.new()
var pending := []
var job := Thread.new()
var action := ""
var installed := []
var address := LineEdit.new()
var digest := LineEdit.new()
var index_bar: HBoxContainer
var header: HBoxContainer
var stack: VBoxContainer

func build(workbench) -> void:
    hide()
    ui = workbench
    title = "扩展管理器"
    theme = ui.root.theme
    min_size = Vector2i(720,360)
    exclusive = true
    transient = true
    close_requested.connect(hide)
    var panel := PanelContainer.new()
    panel.add_theme_stylebox_override("panel",ui.Design.popup_box())
    add_child(panel)
    panel.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
    stack = ui._col(panel,14)
    header = ui._row(stack,10)
    ui._glyph(header,"extensions",ui.DIM,19)
    ui._label(header,"开发板扩展",18,ui.INK,ui.strong)
    ui._space(header)
    terminals.build(ui)
    add_child(terminals)
    ui._button(header,"端子编辑","chip","从已加载的开发板创建引脚映射",terminals.open,"flat")
    ui._button(header,"刷新","reset","重新检查已安装版本",refresh,"flat")
    ui._button(header,"安装本地包","open","选择可信的 .simpack",func(): picker.popup_centered_ratio(0.8),"primary")
    ui._button(header,"在线索引","book","查看缓存或配置可信源",toggle_catalog,"flat")
    index_bar = ui._row(stack,8)
    index_bar.hide()
    for field in [address,digest]:
        field.size_flags_horizontal = Control.SIZE_EXPAND_FILL
        index_bar.add_child(field)
    address.placeholder_text = "HTTPS 索引地址"
    digest.placeholder_text = "可信索引 SHA-256"
    ui._button(index_bar,"同步","reset","联网更新本地缓存",func(): execute(["sync","--url",address.text.strip_edges(),"--sha256",digest.text.strip_edges().to_lower()]))
    ui._button(index_bar,"返回本地","close","已安装",toggle_catalog,"flat")
    ui._line(stack)
    var scroll := ScrollContainer.new()
    scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
    stack.add_child(scroll)
    rows = ui._col(scroll,8)
    rows.size_flags_horizontal = Control.SIZE_EXPAND_FILL
    ui._line(stack)
    status = ui._label(stack,"",12,ui.DIM)
    status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
    status.custom_minimum_size.y = 36
    add_child(picker)
    picker.access = FileDialog.ACCESS_FILESYSTEM
    picker.file_mode = FileDialog.FILE_MODE_OPEN_FILE
    picker.filters = PackedStringArray(["*.simpack ; SimLab 开发板包"])
    picker.file_selected.connect(func(path): ask(["install",path],"安装来自本机的 "+path.get_file()+"？请确认来源可信。"))
    add_child(output)
    output.access = FileDialog.ACCESS_FILESYSTEM
    output.file_mode = FileDialog.FILE_MODE_SAVE_FILE
    output.filters = picker.filters
    output.file_selected.connect(func(path): execute(["export",export_id,"--output",path]))
    add_child(confirm)
    confirm.confirmed.connect(func(): execute(pending))

func open() -> void:
    popup_centered(Vector2i(780,450))
    refresh()

func toggle_catalog() -> void:
    if job.is_started():
        return
    if index_bar.visible:
        refresh()
    else:
        index_bar.show()
        clear_rows()
        execute(["catalog"])

func refresh() -> void:
    if job.is_started():
        return
    index_bar.hide()
    execute(["list"])

func ask(args: Array, message: String) -> void:
    pending = args
    confirm.dialog_text = message+"\n变更将在重启后生效。"
    confirm.popup_centered()

func execute(args: Array) -> void:
    if job.is_started():
        return
    var compiler = ui.host.projects.compiler
    var python: String = compiler.python_path()
    if not python:
        status.text = "管理扩展需要 Python 3.9 或更高版本。已加载的开发板仍可使用。"
        return
    action = args[0]
    status.text = "正在检查扩展…"
    var command := PackedStringArray(["-X","utf8",compiler.root.path_join("tools/simpack.py")]+args)
    if job.start(_run.bind(python,command))!=OK:
        status.text = "无法启动扩展工具。"

static func _run(python: String, command: PackedStringArray) -> Array:
    var lines := []
    var code := OS.execute(python,command,lines,true,false)
    return [code,"".join(lines).strip_edges()]

func _process(_delta: float) -> void:
    if not job.is_started() or job.is_alive():
        return
    var result: Array = job.wait_to_finish()
    if result[0]!=0:
        status.text = "操作失败 · "+str(result[1]).get_slice("\n",str(result[1]).count("\n")).left(78)
        return
    if action=="export":
        status.text = "已校验并导出离线包。"
        return
    if action not in ["list","sync","catalog"]:
        refresh()
        return
    var data = JSON.parse_string(result[1])
    if not data is Array:
        status.text = "无法读取扩展列表。"
        return
    if action!="list":
        clear_rows()
        for item in data:
            offer(item)
        status.text = "索引缓存 %d 项   ·   仅在同步或下载时联网。请从可信渠道获取索引摘要。"%data.size()
        return
    installed = data
    render()
    status.text = "本地扩展 %d 个   ·   变更将在重启后生效。工程保留原始版本和接线。"%installed.size()

func offer(item: Dictionary) -> void:
    var row = ui._row(ui._panel(rows,ui._style(ui.PANEL,6,14,13,ui.BORDER)),10)
    var info = ui._col(row,4)
    info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
    ui._label(info,item.id+"   ·   "+item.version,14,ui.INK,ui.strong).clip_text = true
    var meta = ui._label(info,"%s   /   %s   /   %d B"%[item.author,item.license,item.size],12,ui.DIM)
    meta.clip_text = true
    meta.tooltip_text = item.url+"\n"+item.sha256
    ui._button(row,"下载并安装","open","校验摘要后安装",func():
        ask(["fetch","--sha256",item.sha256],"下载 "+item.id+" "+item.version+"？\n"+item.url.get_slice("/",2))
    )

func clear_rows() -> void:
    for child in rows.get_children():
        rows.remove_child(child)
        child.queue_free()

func render() -> void:
    clear_rows()
    card({"name":"Blue Pill","version":"1.0.0","id":"simlab.board.bluepill","enabled":true},true)
    for item in installed:
        card(item,false)

func card(item: Dictionary, builtin: bool) -> void:
    var row = ui._row(ui._panel(rows,ui._style(ui.PANEL,6,14,13,ui.BORDER)),10)
    ui._glyph(row,"chip",ui.DIM,20)
    var info = ui._col(row,4)
    info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
    var title_label = ui._label(info,item.name+"   ·   "+item.version,14,ui.INK,ui.strong)
    title_label.clip_text = true
    title_label.tooltip_text = item.id
    var bad: bool = item.version=="invalid"
    var state := "内置" if builtin else ("校验失败" if bad else ("已启用" if item.enabled else "已禁用"))
    ui._label(info,state+"   /   STM32F103C8   "+item.get("dependency","1.0.0"),12,ui.DIM)
    if builtin:
        return
    if item.get("previous",""):
        ui._button(row,"回滚","reset","恢复 "+item.previous,func(): ask(["rollback",item.id],"验证并恢复 "+item.previous+"？"))
    if not bad:
        ui._button(row,"导出","copy","导出当前版本到新文件",func():
            export_id = item.id
            output.current_file = item.id+"-"+item.version+".simpack"
            output.popup_centered_ratio(0.8)
        ,"flat")
        if item.versions.size()>1:
            var versions := OptionButton.new()
            row.add_child(versions)
            for version in item.versions:
                versions.add_item(version)
            versions.select(item.versions.find(item.version))
            versions.item_selected.connect(func(i): ask(["select",item.id,"--version",item.versions[i]],"切换到 "+item.versions[i]+"？"))
        var verb := "禁用" if item.enabled else "启用"
        ui._button(row,verb,"stop" if item.enabled else "play",verb,func(): ask(["disable" if item.enabled else "enable",item.id],verb+" "+item.name+"？"))
    ui._button(row,"卸载","trash","卸载所有版本",func(): ask(["uninstall",item.id],"卸载 "+item.name+" 的所有版本？相关工程需重新安装对应版本才能打开。"),"flat")

func _exit_tree() -> void:
    if job.is_started():
        job.wait_to_finish()
