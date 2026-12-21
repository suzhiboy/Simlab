extends AcceptDialog

const STEPS := {"wire":"接线","reset":"恢复实验","edit":"修改代码","build":"准备编译",
    "building":"编译中","error":"编译错误","stop":"切换固件","run":"运行程序",
    "watch":"观察波形","done":"闪灯成功"}
var ui
var started := 0
var finished := 0
var first := ""
var last := ""
var recording := false
var loaded := false
var saved := true
var summary: Label
var blocked := OptionButton.new()
var package: Button
var status: Label
var clear := ConfirmationDialog.new()

func setup(workbench) -> void:
    ui = workbench
    theme = ui.root.theme
    title = "实验反馈"
    ok_button_text = "关闭"
    var col = ui._col(self,12)
    ui._label(col,"首次闪灯   /   本机记录",17,ui.INK,ui.strong)
    summary = ui._label(col,"",15,ui.MINT)
    ui._label(col,"重置会开始一次新尝试。跳过欢迎页和 LED 排障不计入。",13,ui.DIM)
    ui._line(col)
    var row = ui._row(col,12)
    ui._label(row,"遇到困难的步骤",13,ui.INK)
    row.add_child(blocked)
    for choice in ["未指定","接线","修改 C 代码","编译","运行","观察波形","其他","没有困难"]:
        blocked.add_item(choice)
    blocked.item_selected.connect(func(_id): _refresh())
    var tools = ui._row(col,8)
    ui._button(tools,"复制摘要","book","复制统计和所选步骤",_copy,"primary")
    package = ui._button(tools,"导出当前源码包…","open","预览最近成功构建的工程文件",_export)
    ui._space(tools)
    ui._button(tools,"清除记录","reset","删除本机闪灯统计",func(): clear.popup_centered(),"flat")
    status = ui._label(col,"",13,ui.DIM)
    ui._label(col,"摘要不含源码或路径。源码包单独保存，分享前请核对内容。不会自动上传。",13,ui.DIM)
    add_child(clear)
    clear.title = "清除实验记录"
    clear.dialog_text = "清除本机首次闪灯统计？工程和源码将保留。"
    clear.confirmed.connect(clear_history)

func _path() -> String:
    return ui.host.projects.folder.path_join("first-lab.json")

func reload() -> void:
    loaded = true
    started = 0
    finished = 0
    first = ""
    last = ""
    var file := FileAccess.open(_path(),FileAccess.READ)
    if not file or file.get_length()>1024:
        return
    var data = JSON.parse_string(file.get_as_text())
    if (data is Dictionary and data.get("started") is float and data.get("finished") is float
            and data.get("last") is String and data.last in STEPS):
        started = clampi(int(data.started),0,1000000000)
        finished = clampi(int(data.finished),0,started)
        last = data.last
        if data.get("first") is String and data.first in STEPS:
            first = data.first

func begin() -> void:
    if not loaded:
        reload()
    started += 1
    last = ""
    recording = true

func observe(state: String) -> void:
    if not recording or state==last or state not in STEPS:
        return
    last = state
    if started==1:
        first = state
    if state=="done":
        recording = false
        finished += 1
    var file := FileAccess.open(_path(),FileAccess.WRITE)
    saved = file!=null
    if file:
        file.store_string(JSON.stringify({"started":started,"finished":finished,"last":last,"first":first}))
        file.flush()
        saved = file.get_error()==OK
    if visible:
        _refresh()

func clear_history() -> void:
    if FileAccess.file_exists(_path()) and DirAccess.remove_absolute(ProjectSettings.globalize_path(_path()))!=OK:
        status.text = "清除失败，请检查本机目录权限。"
        return
    recording = false
    saved = true
    reload()
    blocked.select(0)
    _refresh()

func describe() -> String:
    return "SimLab · 首次闪灯\n%s\n遇到困难的步骤  %s"%[summary.text,blocked.get_item_text(blocked.selected)]

func _copy() -> void:
    DisplayServer.clipboard_set(describe())
    status.text = "已复制摘要，可粘贴到问题描述中。"

func _can_export() -> bool:
    var files = ui.host.projects
    return (files.target.ends_with(".simfw") and not files.compiler.job.is_started()
        and ui.code_editor.debug_bar.compare_project()=="源码一致")

func _export() -> void:
    if not _can_export():
        _refresh()
        return
    hide()
    ui.host.projects.request("rebuild")

func _refresh() -> void:
    summary.text = "还没有开始首次闪灯实验"
    if started:
        summary.text = "完成 %d / %d 次   ·   %.0f%%    首次  %s    最近  %s"%[
            finished,started,100.0*finished/started,STEPS.get(first,"准备中"),STEPS.get(last,"准备中")]
    package.disabled = not _can_export()
    status.text = "当前工程可导出，下一步将预览文件清单。"
    if package.disabled:
        status.text = "要附上工程，请先保存并成功编译当前 .simfw 工程。"
    if not saved:
        status.text = "统计写入失败，本次记录仅在内存中。"

func open() -> void:
    if not loaded:
        reload()
    blocked.select(0)
    _refresh()
    popup_centered()
