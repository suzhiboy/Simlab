extends SceneTree

func _initialize() -> void:
    run.call_deferred()

func run() -> void:
    var main = load("res://Main.tscn").instantiate()
    root.add_child(main)
    await process_frame
    var desk = main.desk
    main.ui.experiments.choose("MultiExti")
    assert(desk.parts.items.size()==3)
    desk.set_mode(true)
    main._start()
    while not main.driven:
        await process_frame
    for i in 3:
        desk.actuate(i+1,0,KEY_A+i)
        var field := "EXTI%d_IRQ"%(i+2)
        while main.ui.registers.get(field,0)==0 or main.high!=(i==1):
            await process_frame
        assert(main.high==(i==1))
        desk.release(KEY_A+i)
    await create_timer(0.15).timeout
    for i in 3:
        assert(main.ui.registers["EXTI%d_IRQ"%(i+2)]==1)
    if "--screens" in OS.get_cmdline_user_args():
        await RenderingServer.frame_post_draw
        root.get_texture().get_image().save_png(main.projects.compiler.root.path_join(".build-local/MultiExti%d.png"%root.size.x))
    main._stop()
    print("MULTIEXTI_PASS A B C PC13")
    quit()
