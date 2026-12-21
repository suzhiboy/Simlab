extends SceneTree

var main
var memory := {}
var failed := false

func _initialize() -> void:
    run.call_deferred()

func check(ok: bool, label: String) -> void:
    if not ok:
        failed = true
        push_error("DMA: "+label)

func wait_for(test: Callable, label: String) -> void:
    var until := Time.get_ticks_msec()+3000
    while not test.call() and Time.get_ticks_msec()<until:
        await process_frame
    check(test.call(),label)

func run() -> void:
    main = load("res://Main.tscn").instantiate()
    root.add_child(main)
    current_scene = main
    await process_frame
    check(main.projects.open_path("res://examples/DMA.simlab"),"load")
    main.desk.set_mode(true)
    main._start()
    await wait_for(func(): return main.serial_text.contains("DMA READY"),"ready")
    var panel = main.ui.terminal
    if main.ui.lab.board:
        check(main.ui.wire_serial.is_visible_in_tree(),"interactive toolbar")
    for i in 4:
        main.desk.adjust(1,[0,25,50,100][i])
        main.ui.wire_serial.pressed.emit()
        panel.draft.text = "s"
        panel.submit()
        await wait_for(func(): return main.ui.registers.get("DMA1_CNDTR1")==3-i,"sample "+str(i))
        panel.hide()
    panel.open()
    panel.draft.text = "c"
    panel.submit()
    await wait_for(func(): return main.serial_text.ends_with("COPIED\n") and main.ui.registers.get("USART1_IRQ")==5,"IRQ copy")
    if main.ui.lab.board and "--screens" in OS.get_cmdline_user_args():
        await RenderingServer.frame_post_draw
        root.get_texture().get_image().save_png(ProjectSettings.globalize_path("res://../.build-local/dma.png"))
    panel.hide()
    main._open_debugger()
    await wait_for(func(): return main.debug_paused and not main.session.command_pending(),"pause")
    main.mcu.debug_memory.connect(func(id,_address,bytes,_error): memory[id] = bytes.hex_encode())
    for i in 2:
        check(main.session.read_memory(0x20000000+i*16,8,500+i),"request")
        await wait_for(func(): return memory.has(500+i),"reply")
        check(memory.get(500+i)=="000000040008ff0f","SRAM "+str(i))
    main._stop()
    if not failed:
        print("DMA_UI_PASS irq=5 samples=0,1024,2048,4095 copy=exact")
    quit(int(failed))
