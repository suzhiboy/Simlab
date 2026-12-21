extends Node

var host
var root := ""
var job := Thread.new()
var runner = preload("res://BuildProcess.cs").new()
var timeout_ms := 90000
var generation := 0
var requested := ""
var auto_run := false
var previous_target := ""
var previous := ""
var project := ""
var error := ""
var image := ""
var report := AcceptDialog.new()
var details := TextEdit.new()

func setup(main) -> void:
    host = main
    root = ProjectSettings.globalize_path("res://").path_join("..").simplify_path()
    report.title = "固件编译"
    report.theme = host.ui.root.theme
    report.ok_button_text = "关闭"
    add_child(report)
    details.editable = false
    details.custom_minimum_size = Vector2(660,200)
    details.wrap_mode = TextEdit.LINE_WRAPPING_BOUNDARY
    details.add_theme_font_override("font",host.ui.mono)
    report.add_child(details)

func start(source: String, hal := false, run_on_success := false) -> void:
    if job.is_started() or host.active:
        host.projects.notice("请等待编译完成或停止当前仿真。")
        return
    host.ui.dock.begin(source)
    auto_run = run_on_success
    previous_target = host.projects.target
    error = ""
    image = ""
    requested = "" if hal else source
    previous = host.fw_path
    project = host.projects.project_id
    generation = host.projects.generation
    var args := PackedStringArray([root.path_join("tools/compile_lab.py")])
    if hal:
        args.append("--hal")
    args.append(ProjectSettings.globalize_path(source))
    host.projects.notice("正在编译 "+source.get_file()+" …",true)
    host.ui.build_run_button.disabled = true
    host.ui.code_editor.build_button.disabled = true
    if job.start(_compile.bind(args,runner,timeout_ms))!=OK:
        _failed("无法启动编译线程。")

static func python_path() -> String:
    if OS.get_name()!="Windows":
        return "python"
    var alias_path := ""
    for folder in OS.get_environment("PATH").split(";",false):
        var path := folder.replace('"',"").path_join("python.exe")
        if path.is_absolute_path() and FileAccess.file_exists(path):
            if "/windowsapps/" in path.replace("\\","/").to_lower():
                alias_path = path
            else:
                return path
    return alias_path

static func _compile(args: PackedStringArray, worker, limit: int) -> Dictionary:
    var python := python_path()
    if not python:
        return {"error":"未找到 Python。请在「工程 → 环境检查」查看安装步骤，或按 F5 运行已有固件。"}
    var result: PackedStringArray = worker.compile(python,args,limit)
    var code := result[0].to_int()
    var output := result[1].strip_edges()
    var parser := JSON.new()
    if parser.parse(output)==OK and parser.data is Dictionary:
        if code==0 and parser.data.has("elf"):
            return parser.data
        if parser.data.has("error"):
            return parser.data
    return {"error":output.left(4000) if output else "找不到 Python 或编译工具。请检查本地工具链。"}

func _failed(message: String) -> void:
    host.ui.build_run_button.disabled = host.active
    host.ui.code_editor._buttons()
    error = message
    host.ui.code_editor.debug_bar.refresh()
    host.projects.notice("编译未完成，已保留当前固件。")
    details.text = message
    if host.ui.dock.target:
        host.ui.dock.diagnostics(message,true)

func _process(_delta: float) -> void:
    if not job.is_started() or job.is_alive():
        return
    var result: Dictionary = job.wait_to_finish()
    host.ui.build_run_button.disabled = host.active
    host.ui.code_editor._buttons()
    if generation!=host.projects.generation or host.projects.project_id!=project or previous_target!=host.projects.target:
        return
    if result.has("error"):
        _failed(result.error)
        return
    image = result.elf
    if host.active or previous_target!=host.projects.target or host.ui.code_editor.is_dirty() or generation!=host.projects.generation or host.projects.project_id!=project or host.fw_path!=previous:
        details.text = "编译成功。当前工程或运行状态已经变化，未切换固件。\n"+image
        report.popup_centered()
        return
    if result.get("diagnostics",""):
        host.ui.dock.diagnostics(result.diagnostics,false)
    host.ui.dock.output.text += "编译成功  "+image
    var debug = host.debugger
    var old: Dictionary = debug.project_settings()
    var sources: Dictionary = debug._sources.duplicate()
    var rebuilding: bool = requested!="" and requested==host.projects.target
    host._picked(image,rebuilding)
    host.projects.target = requested
    if previous_target!=requested:
        host.ui.code_editor.clear_source()
        if host.ui.code_editor.visible:
            host.ui.code_editor._load_target()
    host.projects.check_changes()
    if rebuilding and old.sha256!=debug._firmware_hash:
        var pending: PackedStringArray = debug.rebind_lines(old.points,sources)
        if pending.size():
            details.text = "已载入新固件。以下断点已停用，请核对后重新设置。\n"+"\n".join(pending)
            report.popup_centered()
    host.ui.code_editor.debug_bar.bind_pending()
    host.ui.code_editor.debug_bar.refresh()
    if auto_run:
        host._start()
        return
    host.projects.notice("已编译并载入 "+image.get_file()+"，按 F5 运行，F8 调试。",true)

func _exit_tree() -> void:
    if job.is_started():
        job.wait_to_finish()
