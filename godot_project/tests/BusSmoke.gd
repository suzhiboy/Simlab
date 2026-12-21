extends SceneTree

var main
var desk
var scope
var failed := false

func _initialize() -> void:
    run.call_deferred()

func check(ok: bool, label: String) -> void:
    if not ok:
        failed = true
        push_error("Protocol: "+label)

func wait_for(test: Callable, label: String) -> void:
    var until := Time.get_ticks_msec()+3500
    while not test.call() and Time.get_ticks_msec()<until:
        await process_frame
    check(test.call(),label)

func capture(name: String) -> void:
    if desk.view and "--screens" in OS.get_cmdline_user_args():
        for i in 4:
            await process_frame
        await RenderingServer.frame_post_draw
        root.get_texture().get_image().save_png(ProjectSettings.globalize_path("res://../.build-local/"+name+".png"))

func log_text() -> String:
    var lines := PackedStringArray()
    for i in scope.protocol.item_count:
        lines.append(scope.protocol.get_item_text(i))
    return "\n".join(lines)

func select_kind(kind: int) -> bool:
    scope.filter.select(0)
    scope.shown = -1
    scope._transactions()
    for i in scope.protocol.item_count:
        if scope.protocol.get_item_metadata(i)[1]==kind:
            scope.protocol.select(i)
            scope.protocol.item_selected.emit(i)
            return true
    return false

func csv_check() -> void:
    scope.bus = {"revision":888,"total":98,"rows":[
        [1,2,PackedByteArray([1]),2,0,95],
        [10,5,PackedByteArray([36,0]),30,0x08000018,96],
        [55,9,PackedByteArray([7]),60,0,97]]}
    scope.span = 100
    scope.end_us = 100
    scope.cursors = [0.5,0.2]
    scope.window_only.button_pressed = true
    scope._transactions()
    scope.pending_csv = scope._csv()
    var csv: String = main.projects.folder+"/记录.csv"
    scope._save_csv(csv)
    var text := FileAccess.get_file_as_string(csv)
    check(text.contains("history_truncated") and text.contains("start_us") and text.contains("20,50,1,96,10,30,1,I²C 写,0x08000018,2,2400") and text.count("\n")==2,"window CSV")
    scope.window_only.button_pressed = false

func run() -> void:
    main = load("res://Main.tscn").instantiate()
    root.add_child(main)
    current_scene = main
    await process_frame
    desk = main.desk
    scope = main.ui.analyzer
    var files = main.projects
    var path: String = files.folder+"/weather.simlab"
    check(files.open_path("res://examples/Weather.simlab") and files.save(path) and files.open_path(path),"roundtrip")
    if failed:
        quit(1)
        return
    desk.set_mode(true)
    main._start()
    await wait_for(func(): return main.serial_text.contains("T=25C H=60%") and scope.bus.get("enabled",false),"first frame")
    if failed:
        quit(1)
        return
    var first: PackedByteArray = scope.bus.pixels
    await capture("weather")
    if desk.view:
        check(desk.view.models[2].panel.albedo_texture!=null,"screen texture")
    desk.climate(1,-7,83)
    check(main.session.send_uart("r".to_utf8_buffer()),"request")
    await wait_for(func(): return main.serial_text.contains("T=-07C H=83%") and scope.bus.pixels!=first,"second frame")
    scope.open()
    scope.switcher.pressed.emit()
    # UART delivery and the sampled bus snapshot advance independently.
    await wait_for(func(): return log_text().contains("T=-07C H=83%"),"second UART transaction")
    var log: String = log_text()
    for token in ["UART RX","UART TX","I²C ACK","0x44","24 00","I²C 读","SPI 命令","SPI 数据","T=-07C H=83%","CRC OK","-7.0 °C","83.0 %RH","SSD1306"]:
        check(log.contains(token),"missing "+token)
    scope.filter.select(2)
    scope.filter.item_selected.emit(2)
    await process_frame
    await process_frame
    check(log_text().contains("I²C") and not log_text().contains("SPI"),"filter")
    await capture("protocol")
    var live_pc: int = scope._selected_row()[4]
    scope.source_button.pressed.emit()
    await wait_for(func(): return main.debug_paused and not main.debugger._waiting,"F8 pause")
    check(main.debugger._source.get_caret_line()==main.debugger._row_at(live_pc).get("line",0)-1,"historical line after pause")
    main._start()
    await wait_for(func(): return main.active and not main.debug_paused,"resume from main")
    main.debugger._detach()
    scope.hide()
    main._stop()
    desk.set_mode(false)
    desk.circuit.unplug(43)
    desk.edited()
    desk.record()
    main._picked("res://firmware/weather.bin")
    main._start()
    await wait_for(func(): return main.serial_text.contains("I2C ERROR") and scope.bus.get("total",0)>0,"NACK")
    check(not scope.bus.get("enabled",true),"SDA disconnect")
    main._stop()
    scope.open()
    check(select_kind(4) and scope._endpoint(scope._selected_row())==43,"SDA target")
    var pc: int = scope._selected_row()[4]
    var mapping: Dictionary = main.debugger._row_at(pc)
    check(mapping.get("file")=="weather.c","first byte mapping")
    scope.source_button.pressed.emit()
    check(main.debugger.visible and main.debugger._source.get_caret_line()==mapping.get("line",0)-1,"F8 location")
    main.debugger.show_access(0x0800fffe)
    check(main.debugger._hint.text.contains("0800FFFE"),"unmapped PC")
    main.debugger._detach()
    if desk.view:
        scope.open()
        scope.terminal_button.pressed.emit()
        check(desk.view.focused==43,"SDA locate")
    desk.travel(-1)
    desk.travel(-1)
    desk.circuit.unplug(47)
    desk.edited()
    main._start()
    await wait_for(func(): return main.serial_text.contains("T=") and scope.bus.get("total",0)>0,"SPI disconnected")
    check(not scope.bus.get("enabled",true),"MOSI disconnect")
    main._stop()
    scope.open()
    check(select_kind(9) and scope._endpoint(scope._selected_row())==47,"MOSI target")
    if desk.view:
        scope.terminal_button.pressed.emit()
        check(desk.view.focused==47,"MOSI locate")
    csv_check()
    if not failed:
        print("TRACE_PASS source address SDA MOSI CSV bounds truncated")
        print("BUS_UI_PASS I2C SPI UART CRC OLED NACK filter ELF BIN")
    quit(int(failed))
