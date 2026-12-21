extends SceneTree

func _initialize() -> void:
    run.call_deferred()

func run() -> void:
    var main = load("res://Main.tscn").instantiate()
    root.add_child(main)
    await process_frame
    var files = main.projects
    var ui = main.ui
    var desk = main.desk
    var check = files.environment
    files.request("environment")
    while check.job.is_started():
        await process_frame
    assert(check.visible and check.results.runtime and check.results.build)
    assert(check.details.text.contains("clangd"))
    check.hide()
    var path := OS.get_environment("PATH")
    OS.set_environment("PATH",OS.get_environment("SystemRoot")+"/System32")
    check.open()
    while check.job.is_started():
        await process_frame
    assert(not check.results.build and check.results.runtime and "Python" in check.details.text)
    if "--screens" in OS.get_cmdline_user_args():
        await process_frame
        await RenderingServer.frame_post_draw
        root.get_texture().get_image().save_png(files.compiler.root.path_join(".build-local/Environment.png"))
    check.hide()
    assert("等待 Python 检查" in check.details.text)
    main._start()
    while not main.blink:
        await process_frame
    main._stop()
    OS.set_environment("PATH",path)
    print("ENVIRONMENT_PASS")
    quit()
