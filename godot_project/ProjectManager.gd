extends Node

const Catalog := preload("res://ExperimentCatalog.gd")
const Store := preload("res://ProjectStore.gd")
const NewProjectWizard := preload("res://NewProjectWizard.gd")
const DEFAULT_TITLE := "未命名工程"
const MENU := [
    ["环境检查…","environment"],["",""],
    ["编译固件   Ctrl+B","build"],["选择 C 文件或源码工程…","target"],["查看源码目录","folder"],["编译 HAL 闪灯示例","hal"],["",""],
    ["新建工程     Ctrl+N","new"],["打开工程…   Ctrl+O","open"],["保存           Ctrl+S","save"],
    ["另存为…      Ctrl+Shift+S","as"],["关闭工程","close"],["",""],
    ["选择固件…   Ctrl+Alt+O","firmware"],["导入工程包…","import"],["导出运行包（含调试快照）…","export"],["导出可重建源码包…","rebuild"],
    ["实验说明与分享…","notes"],["自动保存与恢复…","settings"],["撤销           Ctrl+Z","undo"],["重做           Ctrl+Y","redo"]
]
var instructions := {}
var notes := preload("res://ExperimentNotes.gd").new()
var host
var desk
var store := Store.new()
var current := ""
var title := DEFAULT_TITLE
var opened := true
var clean := ""
var modified := false
var recent := []
var interval := 60
var keep := 5
var folder := "user://projects"
var pending := ""
var action := ""
var resume_after_save := ""
var next_save := 0
var next_check := 0
var last_auto := ""
var project_id := ""
var deferred_debug := {}
var isolated := false
var language := "zh"
var intro_seen := false
var menu: PopupMenu
var dialog := FileDialog.new()
var prompt := ConfirmationDialog.new()
var prefs := ConfirmationDialog.new()
var auto_seconds := SpinBox.new()
var retention := SpinBox.new()
var points := OptionButton.new()
var recover := ConfirmationDialog.new()
var startup_point := ""
var original_title := ""
var generation := 0
var target := ""
var preview := ConfirmationDialog.new()
var file_list := TextEdit.new()
var preview_index := ""
var environment := preload("res://EnvironmentCheck.gd").new()
var compiler := preload("res://FirmwareBuild.gd").new()
var wizard := NewProjectWizard.new()

func setup(main, launching: bool) -> void:
    host = main
    notes.build(self)
    add_child(notes)
    add_child(compiler)
    compiler.setup(main)
    add_child(environment)
    environment.setup(main)
    add_child(wizard)
    wizard.setup(self)
    add_child(preview)
    preview.title = "导出上次成功编译的源码快照"
    preview.ok_button_text = "选择保存位置"
    file_list.editable = false
    file_list.custom_minimum_size = Vector2(560,240)
    preview.add_child(file_list)
    preview.confirmed.connect(func(): _perform("export_source"))
    desk = main.desk
    store.host = main
    original_title = get_window().title
    isolated = get_tree().get_script()!=null or host.smoke or DisplayServer.get_name()=="headless"
    if isolated:
        folder = "user://tests-%d-%d"%[OS.get_process_id(),Time.get_ticks_usec()]
    else:
        get_tree().auto_accept_quit = false
        get_window().close_requested.connect(func(): request("quit"))
    DirAccess.make_dir_recursive_absolute(store.absolute(folder))
    var config := ConfigFile.new()
    if config.load(folder.path_join("preferences.cfg"))==OK:
        interval = clampi(config.get_value("files","interval",60),0,3600)
        keep = clampi(config.get_value("files","keep",5),1,30)
        language = "en" if config.get_value("files","language","zh")=="en" else "zh"
        intro_seen = config.get_value("files","intro_seen",false)==true
        recent = config.get_value("files","recent",[])
    preload("res://InterfaceLanguage.gd").apply(language)
    menu = host.ui.project_menu.get_popup()
    menu.about_to_popup.connect(_menu)
    menu.id_pressed.connect(_selected)
    add_child(dialog)
    dialog.access = FileDialog.ACCESS_FILESYSTEM
    dialog.use_native_dialog = true
    dialog.theme = host.ui.root.theme
    dialog.file_selected.connect(_chosen)
    dialog.canceled.connect(func(): resume_after_save="")
    add_child(prompt)
    prompt.theme = host.ui.root.theme
    prompt.title = "修改尚未保存"
    prompt.ok_button_text = "保存并继续"
    prompt.cancel_button_text = "取消"
    prompt.add_button("放弃修改",true,"discard")
    prompt.custom_action.connect(func(_id):
        prompt.hide()
        var follow := pending
        pending = ""
        _perform(follow)
    )
    prompt.canceled.connect(func(): pending = "")
    prompt.confirmed.connect(func():
        resume_after_save = pending
        pending = ""
        _perform("save")
    )
    _setup_preferences()
    add_child(recover)
    recover.theme = host.ui.root.theme
    recover.title = "检测到未正常关闭的工程"
    recover.ok_button_text = "恢复副本"
    recover.cancel_button_text = "稍后处理"
    recover.confirmed.connect(func(): restore_point(startup_point))
    project_id = _id()
    mark_clean()
    if not isolated and not launching:
        startup_point = find_pending()
        if startup_point:
            recover.dialog_text = "上次编辑未保存。是否恢复最近的自动保存副本？\n原工程不会被覆盖。"
            recover.popup_centered.call_deferred()
        else:
            host.ui.first_lab.offer.call_deferred()

func find_pending() -> String:
    for point in recovery_files():
        var id: String = point.get_file().get_slice("_",2).get_basename()
        if FileAccess.file_exists(folder.path_join(id+".pending")) and not store.decode(store.read_json(point),point).is_empty():
            return point
    return ""

func _id() -> String:
    return Crypto.new().generate_random_bytes(12).hex_encode()

func _menu() -> void:
    menu.clear()
    menu.add_separator(title+("  ·  已修改" if modified else ""))
    for i in MENU.size():
        if MENU[i][0]=="":
            menu.add_separator()
        else:
            menu.add_item(MENU[i][0],i)
    if recent:
        menu.add_separator("最近打开")
    for i in recent.size():
        menu.add_item("%d   %s"%[i+1,recent[i].get_file()],100+i)
        menu.set_item_tooltip(menu.item_count-1,recent[i])

func _selected(id: int) -> void:
    # Saving the current document may reorder or evict the selected entry.
    if id>=100:
        if id-100<recent.size():
            request("recent:"+recent[id-100])
    else:
        request(MENU[id][1])

func _setup_preferences() -> void:
    add_child(prefs)
    prefs.title = "自动保存与恢复"
    prefs.ok_button_text = "应用"
    prefs.cancel_button_text = "取消"
    prefs.theme = host.ui.root.theme
    prefs.get_ok_button().text = "应用"
    var col := VBoxContainer.new()
    col.add_theme_constant_override("separation",9)
    col.custom_minimum_size.x = 440
    prefs.add_child(col)
    for spec in [["间隔（秒，0 关闭）",auto_seconds,0,3600],["每个工程保留的恢复点",retention,1,30]]:
        var label := Label.new()
        label.text = spec[0]
        col.add_child(label)
        spec[1].min_value = spec[2]
        spec[1].max_value = spec[3]
        col.add_child(spec[1])
    points.fit_to_longest_item = false
    points.clip_text = true
    col.add_child(points)
    var button := Button.new()
    button.text = "恢复所选副本…"
    col.add_child(button)
    button.pressed.connect(func():
        if points.selected>=0 and points.get_item_metadata(points.selected)!=null:
            startup_point = points.get_item_metadata(points.selected)
            prefs.hide()
            request("restore")
    )
    prefs.confirmed.connect(func():
        interval = int(auto_seconds.value)
        keep = int(retention.value)
        next_save = Time.get_ticks_msec()+1000*interval
        prune()
        _settings()
    )

func _settings() -> void:
    var config := ConfigFile.new()
    config.set_value("files","language",language)
    config.set_value("files","intro_seen",intro_seen)
    config.set_value("files","interval",interval)
    config.set_value("files","keep",keep)
    config.set_value("files","recent",recent)
    host.mcu.write_atomic(folder.path_join("preferences.cfg"),config.encode_to_text().to_utf8_buffer())

func _remember(path: String) -> void:
    recent.erase(path)
    recent.push_front(path)
    recent.resize(mini(8,recent.size()))
    _settings()

func shortcut(e: InputEventKey) -> bool:
    if dialog.visible or prompt.visible or prefs.visible or recover.visible:
        return true
    if not e.ctrl_pressed:
        return false
    match e.keycode:
        KEY_B: request("run_build" if e.shift_pressed else "build")
        KEY_N: request("new")
        KEY_O: request("firmware" if e.alt_pressed else "open")
        KEY_S: request("as" if e.shift_pressed else "save")
        KEY_Z, KEY_Y:
            if get_viewport().gui_get_focus_owner() is LineEdit:
                return false
            request("redo" if e.keycode==KEY_Y or e.shift_pressed else "undo")
        _: return false
    return true

func request(cmd: String) -> void:
    if cmd=="undo" or cmd=="redo":
        desk.travel(-1 if cmd=="undo" else 1)
        check_changes()
        return
    if cmd=="notes":
        notes.open()
        return
    if cmd=="environment":
        environment.open()
        return
    if cmd=="settings":
        auto_seconds.value = interval
        retention.value = keep
        points.clear()
        for path in recovery_files():
            var doc := store.read_json(path)
            if doc.is_empty():
                continue
            points.add_item(str(doc.get("saved",""))+"   "+str(doc.get("title",DEFAULT_TITLE)))
            points.set_item_metadata(points.item_count-1,path)
        if not points.item_count:
            points.add_item("尚无恢复点")
        prefs.popup_centered()
        return
    if desk.view and (desk.view.bending or desk.view.moving or desk.circuit.origin()>=0):
        desk.view.cancel()
    var lesson_request := cmd.begins_with("lesson:") or cmd.begins_with("source:") or cmd.begins_with("template:")
    var replace := lesson_request or cmd in ["repair","tutorial","open","new","close","import","restore","quit"] or cmd.begins_with("recent")
    if host.active and ((replace and cmd!="quit") or cmd in ["firmware","build","run_build","hal","target"]):
        notice("请先按 Shift+F5 停止固件。")
        return
    if (lesson_request or cmd in ["repair","tutorial","build","run_build","target","hal"]) and compiler.job.is_started():
        notice("请等待当前编译完成。")
        return
    if cmd in ["build","run_build","target","hal"] and not _save_sources():
        return
    desk.release_all()
    check_changes()
    if replace and modified:
        pending = cmd
        prompt.dialog_text = "“"+title+"”有未保存的修改。继续前保存吗？"
        prompt.popup_centered()
        return
    _perform(cmd)

func _save_sources() -> bool:
    var panel = host.ui.code_editor
    if panel.save_all():
        return true
    var reason: String = panel.status.text
    panel.open()
    panel.status.text = reason
    notice(reason)
    return false

func _perform(cmd: String, model := "") -> void:
    if cmd=="quit":
        _ack()
        get_tree().quit()
    elif cmd in ["build","run_build"] and target:
        compiler.start(target,false,cmd=="run_build")
    elif cmd=="folder":
        if target:
            var directory := ProjectSettings.globalize_path(target).get_base_dir()
            if DirAccess.dir_exists_absolute(directory):
                OS.shell_open(directory)
            else:
                notice("源码目录已失效，请重新选择。")
        else:
            notice("请先选择并编译源码工程。")
    elif cmd=="rebuild":
        var index := store.read_json(host.debugger.index_path)
        if not index.get("simfw") is Dictionary or not index.get("files") is Array:
            notice("请先成功编译 .simfw 工程。")
            return
        preview_index = FileAccess.get_sha256(host.debugger.index_path)
        var sdk := "需另装 HAL GPIO SDK" if index.simfw.get("hal_gpio") else "使用内置启动或自定义入口"
        file_list.text = "含清单、固件和调试快照。未重新编译的编辑不会导出。\n需要 ARM 工具链、Python 和 pyelftools。"+sdk+"\n"
        file_list.text += "\n".join(index.files)
        preview.popup_centered_clamped()
    elif cmd=="firmware":
        host._choose()
    elif cmd=="hal":
        compiler.start(compiler.root.path_join("examples/hal_gpio/hal_blink.c"),true)
    elif cmd.begins_with("source:"):
        var key := cmd.trim_prefix("source:")
        if Catalog.SOURCES.has(key):
            create_from_wizard(0,key)
    elif cmd.begins_with("lesson:"):
        var index: int = desk.LESSONS.find(cmd.trim_prefix("lesson:"))
        if index<0 or host.active or compiler.job.is_started():
            return
        blank(false,model if model else desk.parts.board_id)
        if desk.lab.board:
            host.ui.toggle_wiring()
            if not host.ui.library.column.visible:
                host.ui.library._toggle()
        desk.lesson_setup(index)
        desk.history.reset(desk.snapshot())
        title = desk.LESSON_NAMES[index]+" · 副本"
        check_changes()
        notice("已载入预编译实验。按 F5 运行。",true)
    elif cmd=="repair":
        create_from_wizard(0,"Repair")
    elif cmd=="tutorial":
        create_from_wizard(0,"FirstLab")
    elif cmd=="new":
        wizard.open()
    elif cmd=="close":
        blank(true)
    elif cmd=="restore":
        restore_point(startup_point)
    elif cmd.begins_with("template:"):
        var key := cmd.trim_prefix("template:")
        if host.ui.experiments.CARDS.has(key) and not open_path("res://examples/"+key+".simlab",false,key):
            notice(store.error)
    elif cmd.begins_with("recent:"):
        if not open_path(cmd.trim_prefix("recent:")):
            notice(store.error)
    elif cmd=="save" and current:
        if host.ui.code_editor.is_dirty() and not _save_sources():
            resume_after_save = ""
            return
        _after_save(save(current))
    else:
        action = cmd
        var package := cmd in ["import","export","export_source"]
        var writing := cmd in ["as","save","export","export_source"]
        dialog.title = ("导出工程包" if writing else "导入工程包") if package else ("保存工程" if writing else "打开工程")
        dialog.filters = PackedStringArray(["*.simlabpack ; SimLab 工程包" if package else "*.simlab ; SimLab 工程"])
        dialog.file_mode = FileDialog.FILE_MODE_SAVE_FILE if writing else FileDialog.FILE_MODE_OPEN_FILE
        dialog.current_file = title+(".simlabpack" if package else ".simlab") if writing else ""
        if cmd in ["build","run_build","target"]:
            dialog.title = "选择可信的 STM32 源码或工程并编译"
            dialog.filters = PackedStringArray(["*.simfw,*.c ; STM32 源码工程或 C 文件","*.simfw ; 源码工程","*.c ; C 源文件"])
        dialog.popup_centered_ratio()

func _chosen(path: String) -> void:
    var ok := false
    match action:
        "build","run_build","target":
            compiler.start(path,false,action=="run_build")
            return
        "open": ok = open_path(path)
        "import": ok = import_package(path)
        "export": ok = export_package(path)
        "export_source":
            if not preview_index or FileAccess.get_sha256(host.debugger.index_path)!=preview_index:
                notice("固件已变化，请重新确认导出内容。")
                return
            ok = export_package(path,true)
        _:
            if host.ui.code_editor.is_dirty() and not _save_sources():
                resume_after_save = ""
                return
            _after_save(save(path))
            return
    if not ok:
        notice(store.error)

func _after_save(ok: bool) -> void:
    var follow := resume_after_save
    resume_after_save = ""
    if not ok:
        notice(store.error)
    elif follow:
        _perform(follow)

func notice(text: String, info := false) -> void:
    host.ui.show_notice(text,info)

func firmware_selected() -> void:
    generation += 1
    target = ""
    if not deferred_debug.is_empty() and host.debugger._firmware_hash==deferred_debug.get("sha256"):
        host.debugger.apply_project(deferred_debug)
    deferred_debug = {}
    desk.lesson = desk.LESSONS.find(host.fw_path.get_file().get_basename())

func layout() -> Dictionary:
    var lab = desk.lab
    var ui = host.ui
    var prior: Dictionary = lab.original_view if lab.editing else {}
    var home := []
    if prior:
        home = [prior.angles.x,prior.angles.y,prior.zoom,prior.pan.x,prior.pan.y]
    return {"generator":ui.timing.generator(),"home":home,"wiring":lab.editing,"camera":[lab.angles.x,lab.angles.y,lab.zoom,lab.pan.x,lab.pan.y],
        "tags":lab.annotated,"steps":ui.intro.visible,"library":not lab.editing or ui.library.column.visible,
        "network":lab.editing and ui.library.network.visible}

func state() -> Dictionary:
    var doc: Dictionary = desk.snapshot()
    doc.version = 3
    doc.board = Store.BOARD
    doc.hardware = desk.parts.boards.lock_for(doc.board_id)
    doc.lesson = desk.lesson
    doc.layout = layout()
    if instructions:
        doc.instructions = instructions.duplicate()
    if host.ui.experiments.experiment:
        doc.layout.experiment = host.ui.experiments.experiment
    doc.debug = host.debugger.project_settings() if deferred_debug.is_empty() else deferred_debug
    doc.index = host.debugger.index_path
    if target:
        doc.target = target
    return doc

func fingerprint() -> String:
    return JSON.stringify(state(),"",true,true).sha256_text()

func check_changes() -> void:
    modified = fingerprint()!=clean or host.ui.code_editor.is_dirty()
    if not modified and not last_auto.is_empty():
        _ack()
        last_auto = ""
    if modified and not opened:
        opened = true
        title = DEFAULT_TITLE
    var caption := ("* " if modified else "")+title
    var window_title := caption+"  —  "+original_title
    if get_window().title!=window_title:
        get_window().title = window_title
    host.ui.project_caption.text = caption
    host.ui.sync_explorer(caption,current,target,generation)
    host.ui.project_caption.tooltip_text = current if current else title
    host.ui.project_menu.tooltip_text = caption+("\n"+current if current else "")+("\nCtrl+B  "+target if target else "")

func mark_clean() -> void:
    clean = fingerprint()
    last_auto = ""
    next_save = Time.get_ticks_msec()+interval*1000
    check_changes()

func _ack() -> void:
    var marker := folder.path_join(project_id+".pending")
    if FileAccess.file_exists(marker):
        DirAccess.remove_absolute(store.absolute(marker))

func create_from_wizard(programming_mode: int, template: String, model := "") -> void:
    if host.active or compiler.job.is_started():
        notice("请先停止仿真并等待编译完成。")
        return
    if not model:
        model = desk.parts.board_id
    if programming_mode == 1:
        blank(false,model)
        host._choose()
        return
    var base := store.absolute(folder.path_join("sources/"+_id()))
    var files := {}
    var entry := "main.c"
    var key := "PC13" if template in ["Multi","GPIO"] else template
    if template=="Repair":
        key = "FirstLab"
    if template in ["Multi","FirstLab","Repair"]:
        entry = "blink.simfw"
        for name in [entry,"main.c","drivers/led.c","include/led.h"]:
            files[name] = FileAccess.get_file_as_bytes(compiler.root.path_join("examples/pc13/"+name))
        if template=="Repair":
            var driver: String = files["drivers/led.c"].get_string_from_utf8()
            if not driver.contains("2u << 20"):
                notice("实验驱动版本不匹配。")
                return
            files["drivers/led.c"] = driver.replace("2u << 20","4u << 20").to_utf8_buffer()
    elif template=="":
        files[entry] = "int main(void) {\n    // 在这里初始化外设\n    for (;;) {\n    }\n}\n".to_utf8_buffer()
    else:
        var source: String = Catalog.SOURCES.get(template,"")
        if not source:
            notice("没有对应的 C 源码模板。")
            return
        files[entry] = FileAccess.get_file_as_bytes("res://firmware/source/"+source+".c")
        entry = source+".simfw"
        files[entry] = JSON.stringify({"sources":["main.c"],"startup":"custom"},"    ").to_utf8_buffer()
    for name in files:
        var dest := base.path_join(name)
        if files[name].is_empty() or DirAccess.make_dir_recursive_absolute(dest.get_base_dir())!=OK or not host.mcu.write_atomic(dest,files[name]):
            notice("创建源码副本失败，请检查模板和目录权限。")
            return
    if key in Catalog.LESSONS:
        _perform("lesson:"+key,model)
    elif key=="":
        blank(false,model)
    elif not open_path("res://examples/"+key+".simlab",false,key,model):
        notice(store.error)
        return
    target = base.path_join(entry)
    if key=="FirstLab":
        title = "LED 排障 · 副本" if template=="Repair" else "首次闪灯 · 副本"
        host.ui.first_lab.start(template=="Repair")
        check_changes()
        return
    check_changes()
    notice("已创建源码副本。点击「代码编辑器」修改 main.c，再点「编译并运行」。",true)

func blank(close := false, model := "") -> void:
    host.ui.timing.restore_generator([])
    instructions = {}
    host.ui.analyzer.linked.clear()
    generation += 1
    _ack()
    current = ""
    target = ""
    project_id = _id()
    title = "未打开工程" if close else DEFAULT_TITLE
    opened = not close
    deferred_debug = {}
    var ui = host.ui
    host.debugger._detach()
    ui.show_scene()
    ui.first_lab.hide()
    ui.dock.reset()
    if desk.lab.editing:
        ui.toggle_wiring()
    desk.lab.reset()
    desk.lab.annotated = true
    ui.tag_button.button_pressed = true
    if not ui.intro.visible:
        ui._toggle_lesson()
    desk.restore({"board_id":model if model else desk.parts.Profile.ID,"version":2,"firmware":host.DEFAULT_FW,"parts":[],"wires":[]})
    host.debugger.apply_project({})
    host.ui.code_editor.debug_bar.reset_points()
    host.ui.code_editor.clear_source()
    desk.history.reset(desk.snapshot())
    mark_clean()

func save(path: String) -> bool:
    if not path.to_lower().ends_with(".simlab"):
        path += ".simlab"
    var doc := store.encode(state(),path)
    if store.decode(doc.duplicate(true),path).is_empty():
        return false
    if not store.write_project(path,doc):
        return false
    _ack()
    current = path
    opened = true
    title = path.get_file().get_basename()
    project_id = store.absolute(path).sha256_text().left(24)
    _remember(path)
    mark_clean()
    return true

func open_path(path: String, recovery := false, template := "", model := "") -> bool:
    if host.active:
        store.error = "请先停止固件"
        return false
    var doc := store.decode(store.read_json(path),path)
    if doc.is_empty():
        return false
    if template:
        doc.board_id = model if model else desk.parts.board_id
    if not recovery or project_id!=path.get_file().get_slice("_",2).get_basename():
        _ack()
    var ui = host.ui
    var lab = desk.lab
    host.debugger._detach()
    ui.show_scene()
    ui.first_lab.hide()
    ui.dock.reset()
    if lab.editing:
        ui.toggle_wiring()
    host.ui.analyzer.linked.clear()
    generation += 1
    instructions = doc.get("instructions",{})
    desk.restore(doc)
    target = doc.get("target","")
    var debug = host.debugger
    debug.set_firmware_path(host.fw_path,doc.index)
    debug.apply_project(doc.debug)
    deferred_debug = {}
    if not FileAccess.file_exists(doc.firmware):
        deferred_debug = doc.debug
        notice("找不到固件。布局已恢复，请按 Ctrl+Alt+O 重新选择 ELF 或 BIN。")
    elif doc.debug.sha256 and doc.debug.sha256!=debug._firmware_hash:
        notice("固件已变化，原断点和观察项未应用。")
    elif not FileAccess.file_exists(doc.index):
        notice("未找到源码索引，可使用地址断点。")
    desk.lesson = int(doc.lesson)
    var settings: Dictionary = doc.layout
    ui.timing.restore_generator(settings.get("generator",[]))
    if settings.wiring and lab.board:
        ui.toggle_wiring()
        var home: Array = settings.get("home",[])
        if home.size()==5:
            lab.original_view = {"angles":Vector2(home[0],home[1]),"zoom":home[2],"pan":Vector2(home[3],home[4])}
        if settings.library!=ui.library.column.visible:
            ui.library._toggle()
        ui.library.show_network(settings.network)
    lab.annotated = settings.tags
    ui.tag_button.button_pressed = settings.tags
    if ui.intro.visible!=settings.steps:
        ui._toggle_lesson()
    var camera: Array = settings.camera
    lab.angles = Vector2(camera[0],camera[1])
    lab.zoom = camera[2]
    lab.pan = Vector2(camera[3],camera[4])
    lab.update_camera()
    desk.history.reset(desk.snapshot())
    current = "" if recovery or template else path
    opened = true
    title = str(doc.get("title",DEFAULT_TITLE))+" · 恢复" if recovery else path.get_file().get_basename()
    project_id = _id() if recovery or template else store.absolute(path).sha256_text().left(24)
    if template:
        title = template+" · 副本"
        if template!="FirstLab":
            ui.experiments.attach(template)
    else:
        var guide = settings.get("experiment","")
        if guide is String and ui.experiments.CARDS.has(guide):
            ui.experiments.attach(guide)
        if not recovery:
            _remember(path)
    ui.code_editor.debug_bar.reset_points()
    ui.code_editor.clear_source()
    mark_clean()
    if recovery or template:
        clean = ""
        check_changes()
    return true

func export_package(path: String, rebuild := false) -> bool:
    if not path.to_lower().ends_with(".simlabpack"):
        path += ".simlabpack"
    return store.pack(state(),path,rebuild)

func import_package(path: String) -> bool:
    if host.active:
        store.error = "请先停止固件"
        return false
    var project := store.unpack(path,folder.path_join("imports"))
    if not project:
        return false
    if not open_path(project):
        return false
    title = path.get_file().get_basename()
    if instructions:
        notice("已导入实验，打开「工程 → 实验说明与分享」查看步骤。",true)
    current = ""
    clean = ""
    check_changes()
    return true

func recovery_files() -> Array:
    var result := []
    for file in DirAccess.get_files_at(folder):
        if file.begins_with("auto_") and file.ends_with(".simlab"):
            result.append(folder.path_join(file))
    result.sort()
    result.reverse()
    return result

func prune() -> void:
    var counts := {}
    for path in recovery_files():
        var id: String = path.get_file().get_slice("_",2).get_basename()
        counts[id] = counts.get(id,0)+1
        if counts[id]>keep:
            DirAccess.remove_absolute(store.absolute(path))

func autosave() -> bool:
    check_changes()
    if not modified or fingerprint()==last_auto:
        return false
    var stamp := "%016d"%int(Time.get_unix_time_from_system()*1000000)
    var path := folder.path_join("auto_"+stamp+"_"+project_id+".simlab")
    var doc := store.encode(state(),path)
    doc.title = title
    doc.saved = Time.get_datetime_string_from_system(false,true)
    if not store.write_json(path,doc):
        return false
    if not host.mcu.write_atomic(folder.path_join(project_id+".pending"),stamp.to_utf8_buffer()):
        return false
    last_auto = fingerprint()
    prune()
    return true

func restore_point(path: String) -> bool:
    if not open_path(path,true):
        notice(store.error)
        return false
    # Preserve the previous checkpoint across a second crash until the user
    # saves or explicitly discards the recovered document.
    project_id = path.get_file().get_slice("_",2).get_basename()
    host.mcu.write_atomic(folder.path_join(project_id+".pending"),path.to_utf8_buffer())
    return true

func _process(_dt: float) -> void:
    if not host or desk.restoring or (desk.view and (desk.view.bending or desk.view.moving or desk.circuit.origin()>=0)):
        return
    var now := Time.get_ticks_msec()
    if now>=next_check:
        next_check = now+500
        check_changes()
    if interval and now>=next_save:
        next_save = now+interval*1000
        check_changes()
        if modified and last_auto!=fingerprint() and not autosave():
            notice("自动保存失败。"+store.error)
