extends PanelContainer

# IDs belong to the bundled FirstLab.simlab layout.
const BOARD := 3
const LED := 4
var ui
var files
var desk
var report := preload("res://LabReport.gd").new()
var welcome := ConfirmationDialog.new()
var hint: Label
var heading: Label
var action: Button
var reset_button: Button
var exit_button: Button
var holes := []
var step := ""
var target := ""
var repair := false
var fault_wire := -1
var elapsed := 0.0

func setup(workbench) -> void:
    ui = workbench
    files = ui.host.projects
    desk = ui.host.desk
    ui.add_child(report)
    report.setup(ui)
    ui.add_child(welcome)
    var design = preload("res://UiTheme.gd")
    welcome.theme = ui.root.theme
    welcome.add_theme_stylebox_override("panel",ui._style(ui.PANEL,7,20,16,design.LINE_STRONG))
    var ok_btn: Button = welcome.get_ok_button()
    ok_btn.add_theme_stylebox_override("normal",design.cta_style("normal",18,6))
    ok_btn.add_theme_stylebox_override("hover",design.cta_style("hover",18,6))
    ok_btn.add_theme_stylebox_override("pressed",design.cta_style("pressed",18,6))
    for state in ["","_hover","_pressed","_focus"]:
        ok_btn.add_theme_color_override("font"+state+"_color",design.CTA_TEXT)
    welcome.get_cancel_button().add_theme_stylebox_override("normal",ui._style(design.CARD,4,18,6,design.LINE))
    welcome.title = "欢迎使用 SimLab"
    welcome.dialog_text = "第一次点亮 LED\n\n在面包板上接一根跳线，修改 C 代码，再观察 PC13 波形。\n实验会创建独立副本。跳过后可从「实验库」随时开始。"
    welcome.ok_button_text = "开始实验"
    welcome.cancel_button_text = "跳过"
    welcome.add_button("中文 / EN",true,"language")
    welcome.custom_action.connect(func(_action): toggle_language())
    welcome.confirmed.connect(_choose.bind(true))
    welcome.canceled.connect(_choose.bind(false))
    add_theme_stylebox_override("panel",design.callout(ui.MINT,design.CARD,4,11,10))
    var col = ui._col(self,6)
    heading = ui._label(col,"",12,ui.INK,ui.strong)
    hint = ui._label(col,"",12,ui.DIM)
    hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
    action = ui._button(col,"","play","执行当前步骤",_advance,"primary")
    var row = ui._row(col,2)
    reset_button = ui._button(row,"重置","reset","重新创建实验副本",func(): files.request("repair" if repair else "tutorial"),"flat")
    visibility_changed.connect(_update_markers)
    exit_button = ui._button(row,"退出引导","tick","保留当前工程",hide,"flat")
    hide()

func toggle_language() -> void:
    files.language = "en" if files.language=="zh" else "zh"
    preload("res://InterfaceLanguage.gd").apply(files.language)
    files._settings()
    if welcome.visible:
        welcome.popup_centered()

func offer() -> void:
    if not files.intro_seen:
        welcome.popup_centered()

func _choose(begin: bool) -> void:
    files.intro_seen = true
    files._settings()
    if begin:
        files.request("tutorial")

func start(troubleshoot := false) -> void:
    repair = troubleshoot
    exit_button.text = "跳过引导" if repair else "退出引导"
    if repair:
        var led = desk.parts.items[LED]
        var pair: Array = ui.auto_wire.available_pair(25,led.first+1,ui.auto_wire.occupied_holes())
        if pair.size()!=2 or desk.circuit.connect_wire(pair[0],pair[1],0)!="ok":
            files.notice("无法创建错接实验，请重开模板。")
            return
        desk.view.refresh()
        desk.record()
        desk.history.reset(desk.snapshot())
        desk.view.select([LED])
    if not repair:
        report.begin()
    target = files.target
    ui.explorer.show()
    var parent_scroll := get_parent().get_parent()
    if parent_scroll is ScrollContainer:
        parent_scroll.scroll_vertical = 0
    ui.notice.hide()
    show()
    refresh()
    _frame.call_deferred()

func _frame() -> void:
    await get_tree().process_frame
    if visible and desk.parts.items.has(BOARD) and desk.lab.board:
        desk.lab.frame_board(BOARD)

func _process(delta: float) -> void:
    if not visible:
        return
    elapsed += delta
    if elapsed>=0.2:
        elapsed = 0
        refresh()

func _show_step(state: String, title: String, text: String, button: String) -> void:
    if state=="done" and step!="done" and ui.dock.output.is_visible_in_tree():
        ui.dock.select_page(-1)
        _frame.call_deferred()
    if not repair:
        report.observe(state)
    step = state
    _update_markers()
    heading.text = title
    hint.text = text
    action.text = button
    action.disabled = button.is_empty()
    action.visible = not button.is_empty()

func _update_markers() -> void:
    if not desk.view:
        return
    var markers: Array = holes if visible and step=="wire" else []
    if desk.view.guide_holes!=markers:
        if desk.view.focused in desk.view.guide_holes:
            desk.view.focus_wire(-1)
        desk.view.guide_holes = markers.duplicate()
        desk.lab.overlay.queue_redraw()

func refresh() -> void:
    var host = ui.host
    var parts = desk.parts
    var compiler = files.compiler
    reset_button.disabled = host.active or compiler.job.is_started()
    if desk.view and (desk.view.moving or desk.view.bending or desk.view.moving_board or desk.circuit.origin()>=0):
        return
    holes.clear()
    var board: Dictionary = parts.items.get(BOARD,{})
    var led: Dictionary = parts.items.get(LED,{})
    if (files.target!=target or board.get("kind")!="breadboard30" or led.get("kind")!="led"
            or not parts.board_mount or parts.board_mount[0]!=BOARD or not led.mounted
            or parts.sockets[led.mounted[0]].owner!=BOARD):
        _show_step("reset","恢复实验","请撤销变动或重置，恢复开发板、LED 和实验源码。","")
        return
    var graph = desk.circuit
    for issue in desk.issues():
        if issue[0] in ["错误","风险"]:
            holes = [issue[1]]
            _show_step("wire","01 / 检查接线",issue[2],"定位冲突")
            return
    if repair and ui.auto_wire.pins_for(led)!=[37,21]:
        _show_step("reset","恢复 PC13 分配","在自动布线中让 LED 跟随示例，或重置实验。","")
        return
    if repair and graph.net_id(led.first+1)!=graph.net_id(21):
        var actual: PackedInt32Array = ui.analyzer.endpoint_pins(led.first+1)
        if actual.size():
            fault_wire = -1
            for w in desk.leads.values():
                if graph.net_id(w.a)==graph.net_id(led.first+1):
                    fault_wire = w.id
                    break
            if fault_wire<0:
                _show_step("reset","检查 LED 插孔","请恢复 LED 的原始插孔或重置实验。","")
                return
            _show_step("wrong","01 / 修复错线","LED 负极接到了 %s。定位后按 Delete 拔线，再用自动布线补接 PC13。"%ui.analyzer.pin_name(actual[0]),"定位错线")
            return
    var links := [
        [37,board.first+300,"3.3 V 电源轨"], [38,board.first+330,"GND 电源轨"],
        [37,led.first,"3.3 V 与 LED 正极"], [21,led.first+1,"PC13 与 LED 负极"]
    ]
    for pair in links:
        if graph.net_id(pair[0])==graph.net_id(pair[1]):
            continue
        holes = ui.auto_wire.available_pair(pair[0],pair[1],ui.auto_wire.occupied_holes())
        if holes.size()!=2 or not parts.sockets.has(holes[0]) or not parts.sockets.has(holes[1]):
            _show_step("reset","01 / 检查接线","没有空闲孔位。请撤销接线或重置实验。","")
            return
        var a = parts.sockets[holes[0]].label
        var b = parts.sockets[holes[1]].label
        _show_step("wire","01 / 接通 LED","%s 未接通。\n从 %s 拖到 %s，或用「自动布线」补接。"%[pair[2],a,b],"定位 "+a)
        return
    if compiler.job.is_started():
        _show_step("building","03 / 编译中","正在编译实验副本，请稍候。","")
    elif not host.active and compiler.requested==target and compiler.error and ui.dock.problems.item_count and not ui.code_editor.is_dirty():
        if ui.dock.problems.get_item_metadata(0)==null:
            _show_step("error","03 / 检查编译输出","请查看底部编译输出，检查工具链和工程文件。","查看输出")
            return
        _show_step("error","03 / 修复编译错误","点击定位，修正代码后按 Ctrl+Shift+B 再试。","定位问题")
    elif repair and not host.active:
        if ui.code_editor.visible and ui.code_editor.path.ends_with("/drivers/led.c"):
            _show_step("build","03 / 修复输出模式","将 PC13 的配置从 4u << 20 改为 2u << 20，再编译运行。","编译并运行")
        else:
            _show_step("inspect","02 / 检查 GPIO","接线已通。运行实验副本，检查 LED 为什么仍不亮。","编译并运行")
    elif host.active:
        if ProjectSettings.globalize_path(host.fw_path)!=compiler.image or compiler.requested!=target:
            _show_step("stop","03 / 运行实验程序","当前运行的程序来自其他构建。停止后编译实验副本。","停止仿真")
        elif repair and host.booted and ui.registers.has("GPIOC_CRH") and ui.pin_trace.mode_for(45,ui.registers)=="浮空输入":
            _show_step("config","03 / 检查输出模式","PC13 是浮空输入，无法驱动 LED。检查 led_init 中的 GPIOC_CRH 配置。","停止并定位代码")
        elif host.driven and host.blink and ui.scope.count>=4 and ui.scope.last_interval>0:
            _show_step("done","04 / 闪灯成功","PC13 每 %.1f ms 翻转一次。低电平时 LED 点亮。"%[ui.scope.last_interval/1000.0],"查看 PC13 波形")
        else:
            _show_step("watch","04 / 观察 PC13","等待高低电平交替。若一直不闪，请检查 GPIO 和定时设置。","查看 PC13 波形")
    elif ui.code_editor.visible and (ui.code_editor.is_dirty() or ui.code_editor.path.ends_with("/include/led.h")):
        _show_step("build","03 / 编译并运行","将 LED_INTERVAL_MS 的 250u 改为 100u，再按 Ctrl+Shift+B。","编译并运行")
    elif compiler.requested==target and compiler.image and ProjectSettings.globalize_path(host.fw_path)==compiler.image and not ui.code_editor.is_dirty():
        _show_step("run","03 / 运行程序","编译成功。运行后观察 LED 和 PC13 波形。","运行")
    else:
        _show_step("edit","02 / 修改闪灯间隔","接线已通。打开 led.h，将 250u 改为 100u。","打开 led.h")

func _advance() -> void:
    refresh()
    match step:
        "wrong":
            if ui.host.active:
                ui.host._stop()
            ui.show_scene()
            if not desk.lab.editing:
                ui.toggle_wiring()
            if desk.interactive:
                desk.set_mode(false)
            desk.view.focus_wire(fault_wire)
            _frame.call_deferred()
        "inspect":
            desk.view.select([LED])
            files.request("run_build")
        "config":
            ui.host._stop()
            var path := target.get_base_dir().path_join("drivers/led.c")
            ui.code_editor.open(path)
            if ui.code_editor.path==path:
                var code: CodeEdit = ui.code_editor.editor
                for i in code.get_line_count():
                    if "4u << 20" in code.get_line(i):
                        code.set_caret_line(i)
                        code.center_viewport_to_caret()
                        break
        "wire":
            if ui.host.active:
                ui.host._stop()
            ui.show_scene()
            if not desk.lab.editing:
                ui.toggle_wiring()
            if desk.interactive:
                desk.set_mode(false)
            desk.view.locate(holes[0])
            if holes.size()==2:
                _frame.call_deferred()
        "edit": ui.code_editor.open(target.get_base_dir().path_join("include/led.h"))
        "build": files.request("run_build")
        "stop": ui.host._stop()
        "run": ui.host._start()
        "error":
            ui.dock.select_page(1,false)
            ui.dock.jump_to_issue(0)
        "watch","done":
            ui.analyzer.timebase.select(8)
            ui.analyzer.timebase.item_selected.emit(8)
            ui.analyzer.bind_endpoint(0,21,45)
