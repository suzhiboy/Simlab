extends AcceptDialog

var host
var job := Thread.new()
var results := {}
var details := TextEdit.new()
var labels := {}
var retry: Button
var clangd := ""

func setup(main) -> void:
    host = main
    var ui = main.ui
    theme = ui.root.theme
    title = "开发环境检查"
    ok_button_text = "完成"
    var col = ui._col(self,10)
    ui._label(col,"运行预编译实验只需仿真环境。编写 C 程序时再配置构建工具。",13,ui.INK)
    for name in ["仿真运行","C 源码构建","HAL GPIO","clangd 补全"]:
        var row = ui._row(col,12)
        var caption = ui._label(row,name,13,ui.INK)
        caption.custom_minimum_size.x = 104
        labels[name] = ui._label(row,"",13,ui.MINT)
    ui._line(col)
    var tools = ui._row(col)
    ui._label(tools,"检测路径与修复建议",13,ui.INK,ui.strong)
    ui._space(tools)
    retry = ui._button(tools,"重新检查","reset","刷新本机环境",open,"flat")
    details.custom_minimum_size = Vector2(650,208)
    details.add_theme_font_override("font",ui.mono)
    details.wrap_mode = TextEdit.LINE_WRAPPING_BOUNDARY
    details.editable = false
    col.add_child(details)

func open() -> void:
    if job.is_started():
        return
    var root: String = host.projects.compiler.root
    var service = preload("res://ClangCompletion.cs").new()
    clangd = service.executable_path() if service.configure(root,"") else ""
    retry.disabled = true
    for label in labels.values():
        label.text = "检查中…"
    details.text = ""
    popup_centered()
    if job.start(_inspect.bind(root))!=OK:
        _display({})

static func _inspect(root: String) -> Dictionary:
    var python := preload("res://FirmwareBuild.gd").python_path()
    var lines := []
    if python and OS.execute(python,["-I","-X","utf8",root.path_join("tools/compile_lab.py"),"--inspect"],lines,false,false)==0:
        var parsed := JSON.new()
        if parsed.parse("".join(lines))==OK and parsed.data is Dictionary:
            return parsed.data
    return {}

func _process(_delta: float) -> void:
    if job.is_started() and not job.is_alive():
        _display(job.wait_to_finish())

func _row(name: String, ok: bool, good: String, bad: String) -> void:
    labels[name].text = good if ok else bad
    labels[name].add_theme_color_override("font_color",host.ui.MINT if ok else host.ui.WARN)

func _display(paths: Dictionary) -> void:
    retry.disabled = false
    var root: String = host.projects.compiler.root
    var runtime: bool = host.mcu!=null and host.session!=null and FileAccess.file_exists(host.DEFAULT_FW)
    var missing := PackedStringArray()
    var info := PackedStringArray(["Godot  "+OS.get_executable_path(),"仿真桥  "+ProjectSettings.globalize_path("res://bin/simbridge.dll")])
    if host.session!=null:
        info.append(".NET  "+host.session.runtime_directory())
    for name in ["Python","pyelftools","ARM_GCC","ARM_OBJCOPY"]:
        if not paths and name!="Python":
            info.append(name+"  等待 Python 检查")
            continue
        if not paths.get(name,""):
            missing.append(name)
        info.append(name+"  "+(paths[name] if paths.get(name,"") else "未找到"))
    var sdk := root.path_join(".build-local/hal-sdk")
    var hal := true
    for file in ["hal/Src/stm32f1xx_hal_gpio.c","hal/Inc/stm32f1xx_hal.h","device/Include/stm32f103xb.h","cmsis/CMSIS/Core/Include/core_cm3.h"]:
        if not FileAccess.file_exists(sdk.path_join(file)):
            hal = false
            info.append("缺少  "+file)
    results = {"runtime":runtime,"build":missing.is_empty(),"hal":hal,"clangd":not clangd.is_empty()}
    _row("仿真运行",runtime,"已加载   ·   F5 运行示例","检查仿真桥、运行时和示例固件")
    _row("C 源码构建",results.build,"工具已找到","缺少   "+", ".join(missing))
    _row("HAL GPIO",hal,"SDK 已找到"+("   ·   需先配置构建工具" if missing else ""),"可选   ·   未找到完整 SDK")
    _row("clangd 补全",results.clangd,"已找到   ·   在编辑器中按需开启","可选   ·   使用内置补全")
    info.append("HAL  "+sdk)
    info.append("clangd  "+(clangd if clangd else "将 clangd.exe 所在目录加入 PATH"))
    var fixes := PackedStringArray()
    if "Python" in missing:
        fixes.append("安装 Python 3.9+，加入 PATH 后重启工作台，再检查其余工具。")
    if "pyelftools" in missing:
        fixes.append("在工作台根目录运行 python -m pip install -r tools/requirements-debug.txt")
    if "ARM_GCC" in missing or "ARM_OBJCOPY" in missing:
        fixes.append("安装 Arm GNU Toolchain 并将 bin 目录加入 PATH，或配置 CMake。")
    if not hal:
        fixes.append("如需 HAL，在根目录运行 pwsh -File tools/setup-hal.ps1")
    details.text = "\n".join(fixes+info)

func _exit_tree() -> void:
    if job.is_started():
        job.wait_to_finish()
