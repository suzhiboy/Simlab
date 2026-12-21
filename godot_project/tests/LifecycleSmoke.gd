extends SceneTree

var main
var session
var phases := PackedStringArray()
var bad_bin := "user://invalid-%d-%d.bin" % [OS.get_process_id(),Time.get_ticks_usec()]

func _initialize() -> void:
    _run.call_deferred()

func _check(ok: bool, detail: String) -> bool:
    if not ok:
        push_error("Lifecycle: "+detail+" phase="+session.phase())
        main._stop()
        quit(2)
    return ok

func _expect(name: String) -> bool:
    phases.append(session.phase())
    return _check(session.phase() == name and main.active == (name in ["loading","running","paused"]) and main.debug_paused == (name == "paused"),name)

func _wait(target, phase: String) -> bool:
    var until := Time.get_ticks_msec() + 5000
    while (target.phase() != phase or target.command_pending()) and Time.get_ticks_msec() < until:
        await process_frame
    return _check(target.phase() == phase and not target.command_pending(),"timeout "+phase)

func _run() -> void:
    main = load("res://Main.tscn").instantiate()
    root.add_child(main)
    session = main.session
    if not _expect("ready"): return
    main._start()
    if not _expect("loading"): return
    if not _check(not session.start_firmware(main.PWM_FW),"duplicate start"): return
    main._stop()
    await physics_frame
    if not _expect("stopped"): return
    if not _check(not main.booted and not main.mcu.is_running(),"late boot"): return
    main._picked(main.PWM_FW)
    if not _expect("ready"): return
    main._start()
    if not await _wait(session,"running"): return
    if not _expect("running"): return
    if not _check(not session.read_memory(0x20000000,4,1),"read while running"): return
    main._open_debugger()
    if not await _wait(session,"paused"): return
    if not _expect("paused"): return
    if not _check(not session.debug_command(&"debug_pause",PackedInt64Array()),"duplicate pause"): return
    if not _check(not session.debug_command(&"stop_firmware",PackedInt64Array()),"unknown command"): return
    main.debugger._issue(&"debug_step_instruction")
    if not _check(session.command_pending() and not session.debug_command(&"debug_continue",PackedInt64Array()),"overlapping step"): return
    if not await _wait(session,"paused"): return
    main._start()
    if not await _wait(session,"running"): return
    if not _expect("running"): return
    main.debugger.pause_execution()
    if not await _wait(session,"paused"): return
    if not _expect("paused"): return
    main._stop()
    if not _expect("stopped"): return
    if not _check(main.booted and not main.ui.registers.is_empty(),"retain last snapshot"): return
    session.confirm_boot()
    session.confirm_debug({"paused":true})
    if not _expect("stopped"): return
    if not _metrics(): return

    # A separate real worker exercises failure paths without the UI logging an
    # intentional error as a test failure.
    var node := ClassDB.instantiate(&"McuSimulatorNode") as Node
    root.add_child(node)
    var probe := preload("res://SessionFactory.gd").create(node)
    if not _check(not probe.start_firmware("") and probe.phase()=="failed" and not probe.last_error().is_empty(),"synchronous failure"): return
    var file := FileAccess.open(bad_bin, FileAccess.WRITE)
    file.store_8(0)
    file.close()
    if not _check(probe.start_firmware(bad_bin),"invalid image enqueue"): return
    if not await _wait(probe,"failed"): return
    if not _check(not probe.last_error().is_empty() and not node.is_running(),"failure cleanup"): return
    if not _check(probe.start_firmware(main.DEFAULT_FW),"retry"): return
    if not await _wait(probe,"running"): return
    if not _check(probe.last_error().is_empty() and probe.has_booted(),"retry cleanup"): return
    probe.stop_firmware()
    probe.stop_firmware()
    print("LIFECYCLE_PASS ",">".join(phases)," sync_error async_error retry PWM=12x4")
    quit(0)

func _metrics() -> bool:
    for t in 3:
        for ch in 4:
            var prefix := "TIM%d_" % (t+2)
            var r := {"TIM_HZ":8000000,"RCC_APB1ENR":1<<t,"RCC_APB1RSTR":0}
            r[prefix+"ARR"] = 999
            r[prefix+"PSC"] = 7
            r[prefix+"CR1"] = 1
            r[prefix+"CCR"+str(ch+1)] = 250
            for mode in [0x60,0x70]:
                for polarity in [1,3]:
                    r[prefix+("CCMR1" if ch<2 else "CCMR2")] = mode << (8*(ch%2))
                    r[prefix+"CCER"] = polarity << (4*ch)
                    var result: Dictionary = session.pwm_metrics(r,t,ch)
                    var duty := 0.75 if (mode==0x70)!=(polarity==3) else 0.25
                    if not _check(result=={"status":"pwm","mode":2 if mode==0x70 else 1,"frequency":1000.0,"duty":duty},"PWM mode or polarity"): return false
            r[prefix+"CCER"] = 0
            if not _check(session.pwm_metrics(r,t,ch).status=="disabled","channel off"): return false
            r[prefix+"CR1"] = 0
            if not _check(session.pwm_metrics(r,t,ch).status=="stopped","counter off"): return false
            r.RCC_APB1ENR = 0
            if not _check(session.pwm_metrics(r,t,ch).status=="gated","clock off"): return false
    return true

func _finalize() -> void:
    if FileAccess.file_exists(bad_bin):
        DirAccess.remove_absolute(ProjectSettings.globalize_path(bad_bin))
