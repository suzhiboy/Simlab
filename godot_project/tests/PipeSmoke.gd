extends SceneTree

func _initialize() -> void:
    run.call_deferred()

func run() -> void:
    var main = load("res://Main.tscn").instantiate()
    root.add_child(main)
    await process_frame
    var original: String = main.projects.fingerprint()
    var pilot = preload("res://tests/PipePilot.cs").new()
    var expected := ["ok","crash","timeout","ok"]
    for mode in [1,0,2,3]:
        var thread := Thread.new()
        var frames := Engine.get_process_frames()
        if thread.start(pilot.probe.bind(OS.get_executable_path(),ProjectSettings.globalize_path("res://"),mode))!=OK:
            quit(2)
            return
        while thread.is_alive():
            await process_frame
        var result: String = thread.wait_to_finish()
        if result!=expected[mode] or Engine.get_process_frames()<=frames+1 or main.projects.fingerprint()!=original:
            push_error("Pipe mode %d returned "%mode+result)
            quit(2)
            return
    main.ui.run_button.pressed.emit()
    for frame in 180:
        await physics_frame
        if main.booted and main.uart_ok:
            break
    main._stop()
    if not main.booted or not main.uart_ok or main.active:
        push_error("Local session restart failed")
        quit(2)
        return
    print("PIPE_PASS crash ELF timeout BIN local restart")
    quit()
