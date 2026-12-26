extends SceneTree

func _initialize() -> void:
    run.call_deferred()

func run() -> void:
    var main = load("res://Main.tscn").instantiate()
    root.add_child(main)
    await process_frame
    var files = main.projects
    var args := OS.get_cmdline_user_args()
    if "--isolated" in args:
        assert(not DirAccess.dir_exists_absolute(files.compiler.root.path_join(".build-local/dotnet/sdk")))
        var runtime: String = main.session.runtime_directory().replace("\\","/").simplify_path()
        var local: String = files.compiler.root.path_join(".build-local/dotnet/shared/Microsoft.NETCore.App/")
        assert(runtime.to_lower().begins_with(local.to_lower()))
        print("PRIVATE_RUNTIME_PASS ",runtime)
        assert(not files.compiler.python_path())
        files.request("environment")
        while files.environment.job.is_started():
            await process_frame
        assert(not files.environment.results.build and files.environment.results.runtime)
        files.environment.hide()
    var folder: String = files.folder
    if "--isolated" in args:
        folder = "user://portable-roundtrip"
        DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(folder))
    var total := 0
    var keys: Array = main.ui.experiments.buttons.keys()
    for required in ["PC13","Digit","Matrix","PWM","ADC","DMA","Sampling","Weather","Capture","MultiExti",
            "key_led","key_rate","key_debounce","key_exti","key_dual"]:
        assert(required in keys)
    for key in keys:
        var path: String = folder.path_join("我的 实验 "+key+".simlab")
        if "--reopen" not in args:
            files.blank(false,"simlab.board.cross" if "--cross" in args else "")
            main.ui.experiments.choose(key)
            assert(files.save(path))
        assert(files.open_path(path) and not main.active)
        if "--cross" in args:
            assert(main.desk.parts.board_id=="simlab.board.cross")
        main._start()
        while not main.booted:
            await process_frame
        assert(main.active and main.session.has_booted())
        main._stop()
        total += 1
    assert(total==keys.size())
    files.blank()
    var key := InputEventKey.new()
    key.pressed = true
    key.keycode = KEY_F8
    root.push_input(key)
    assert(main.debugger.visible and main.debugger._sources.has("blink_uart.c"))
    main._start()
    while not main.debug_paused:
        await process_frame
    main._start()
    while not main.blink:
        await process_frame
    main._stop()
    main.debugger._detach()
    if "--build" in args:
        files.create_from_wizard(0,"Multi")
        files.request("run_build")
        while files.compiler.job.is_started():
            await process_frame
        assert(not files.compiler.error and main.active)
        while not main.blink:
            await process_frame
        main._stop()
        print("PORTABLE_BUILD_PASS")
    print("PORTABLE_PASS examples=%d save reopen F8 pause resume"%total)
    quit()
