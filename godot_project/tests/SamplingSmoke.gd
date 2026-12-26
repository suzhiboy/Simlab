extends SceneTree

var memory := PackedByteArray()

func _initialize() -> void:
    run.call_deferred()

func run() -> void:
    var main = load("res://Main.tscn").instantiate()
    root.add_child(main)
    current_scene = main
    await process_frame
    var guide = main.ui.experiments
    main.mcu.debug_memory.connect(func(id,_addr,bytes,_err):
        if id==850:
            memory = bytes
    )
    guide.choose("Sampling")
    var plot = guide.sampling
    for ext in ["elf","bin"]:
        if ext=="bin":
            main._picked("res://firmware/sampling.bin")
            guide.attach("Sampling")
        main.desk.set_mode(true)
        main._start()
        while plot.total<128:
            await process_frame
        assert(plot.visible and plot.half>=2 and plot.full>=2)
        var state: Dictionary = main.session.get_peripherals().duplicate()
        assert(guide.sampling_hint(state).contains("SRAM"))
        state.DMA1_TC_IRQ = 0
        assert(guide.sampling_hint(state).contains("TC"))
        state.ADC1_COUNT = 0
        assert(guide.sampling_hint(state).contains("TIM3"))
        state.ADC1_MV = -1
        assert(guide.sampling_hint(state).contains("PA3"))
        for i in 3:
            main.desk.adjust(1,[0,50,100][i])
            while plot.samples.size()!=64 or plot.samples.count([0,2048,4095][i])!=64:
                await process_frame
        main.desk.adjust(1,25)
        var before: int = main.session.get_peripherals().ADC1_COUNT
        while main.session.get_peripherals().ADC1_COUNT<before+28:
            await process_frame
        main._sample()
        if main.desk.view and "--screens" in OS.get_cmdline_user_args():
            await RenderingServer.frame_post_draw
            root.get_texture().get_image().save_png(main.projects.compiler.root.path_join(".build-local/sampling.png"))
        main._open_debugger()
        while not main.debug_paused or main.session.command_pending():
            await process_frame
        main._sample()
        var at: int = plot.total
        memory.clear()
        var accepted: bool = main.session.read_memory(0x20000000,128,850)
        assert(accepted)
        while memory.is_empty():
            await process_frame
        assert(memory.size()==128)
        for i in 64:
            assert(memory.decode_u16(2*((at+i)%64))==plot.samples[i])
        await create_timer(0.08).timeout
        assert(main.session.get_peripherals().ADC1_COUNT==at)
        main._start()
        while plot.total<=at:
            await process_frame
        main._stop()
        main.debugger._detach()
        main.desk.set_mode(false)
    print("SAMPLING_PASS ELF BIN PA3 0/2048/4095 HT TC SRAM128 pause resume")
    quit()
