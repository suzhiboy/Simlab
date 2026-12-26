extends SceneTree

var main
var files
var guide
var desk
var failed := false

func _initialize() -> void:
    run.call_deferred()

func check(ok: bool, label: String) -> void:
    if not ok:
        failed = true
        push_error(label)

func until(test: Callable, label: String) -> void:
    var end := Time.get_ticks_msec()+3500
    while not test.call() and Time.get_ticks_msec()<end:
        await process_frame
    check(test.call(),label)

func capture(name: String, viewport) -> void:
    if desk.view and "--screens" in OS.get_cmdline_user_args():
        for i in 5:
            await process_frame
        await RenderingServer.frame_post_draw
        viewport.get_texture().get_image().save_png(main.projects.compiler.root.path_join(".build-local/"+name+".png"))

func run() -> void:
    main = load("res://Main.tscn").instantiate()
    root.add_child(main)
    current_scene = main
    desk = main.desk
    files = main.projects
    guide = main.ui.experiments
    await process_frame
    guide.open()
    await capture("experiments",guide)
    var expected := ["PC13","Digit","Matrix","PWM","ADC","DMA","Sampling","Weather","Capture","MultiExti",
        "key_led","key_rate","key_debounce","key_exti","key_dual"]
    for id in expected:
        check(guide.buttons.has(id),"missing "+id)
        check(not guide.Catalog.group_for(id).is_empty(),"category "+id)
    for key in expected:
        check(guide.sources.has(key),"missing source "+key)
    guide.search.text = "pa6"
    guide.apply_filter()
    check(guide.cards.Capture.visible and not guide.cards.Weather.visible,"PA6 capture filter")
    guide.search.text = "pa1"
    guide.apply_filter()
    check(guide.cards.key_dual.visible and not guide.cards.Weather.visible,"PA1 filter")
    guide.search.text = "中断"
    guide.apply_filter()
    check(guide.cards.key_dual.visible and guide.cards.key_exti.visible,"IRQ filter")
    guide.category.select(guide.category.item_count-1)
    guide.apply_filter()
    check(guide.empty.visible,"empty state")
    guide.category.select(0)
    guide.search.clear()
    guide.apply_filter()
    check(guide.size.x<=root.size.x and guide.size.y<=root.size.y,"library fits")
    for key in guide.sources:
        files.blank()
        guide.sources[key].pressed.emit()
        check(FileAccess.file_exists(files.target) and files.current=="" and not main.active,"source "+key)
        if files.target.ends_with(".simfw"):
            var manifest := FileAccess.get_sha256(files.target)
            files.request("build")
            while files.compiler.job.is_started():
                await process_frame
            check(not files.compiler.error and FileAccess.get_sha256(files.target)==manifest,"compile "+key)
            check(desk.lesson==desk.LESSONS.find(key) and (key in desk.LESSONS or guide.experiment==key),"identity "+key)
            check(main.fw_path==files.compiler.image,"new image "+key)
            if files.compiler.report.visible:
                check(files.compiler.details.text.contains("断点"),"unexpected build report "+key)
                files.compiler.report.hide()
            main._start()
            await until(func(): return main.booted,"boot source "+key)
            main._stop()
    for key in guide.buttons:
        files.blank()
        if key in desk.LESSONS:
            guide.buttons[key].pressed.emit()
            check(desk.lesson==desk.LESSONS.find(key) and files.target=="" and not main.active,"lesson "+key)
            check(FileAccess.file_exists(main.fw_path) and main.fw_path.ends_with(key+".elf"),"firmware "+key)
            var saved: String = files.folder+"/"+key+".simlab"
            check(files.save(saved) and files.open_path(saved) and desk.lesson==desk.LESSONS.find(key),"lesson roundtrip "+key)
            continue
        var path: String = "res://examples/"+key+".simlab"
        var digest := FileAccess.get_sha256(path)
        guide.buttons[key].pressed.emit()
        check(guide.experiment==key and files.current=="" and files.modified and not main.active,"copy "+key)
        check(not files.recent.has(path),"template in recent")
        check(files.save(files.folder+"/"+key+".simlab") and FileAccess.get_sha256(path)==digest,"save copy")
    for key in expected:
        check(files.open_path(files.folder+"/"+key+".simlab") and not main.active,"reopen "+key)
        main._start()
        await until(func(): return main.booted and main.session.has_booted(),"boot "+key)
        main._stop()
    check(files.open_path(files.folder+"/Digit.simlab") and guide.experiment=="Digit","restore guide")
    files.blank()
    guide.choose("Digit")
    var before: String = files.fingerprint()
    guide.choose("Weather")
    check(files.prompt.visible,"prompt")
    files.prompt.hide()
    files.prompt.canceled.emit()
    check(files.fingerprint()==before and guide.experiment=="Digit","cancel")
    main._start()
    await until(func(): return guide.step==1,"initial")
    main.session.send_uart("9".to_utf8_buffer())
    await until(func(): return guide.step==2,"nine")
    main.session.send_uart("8".to_utf8_buffer())
    await until(func(): return guide.step==3,"eight")
    await capture("steps",root)
    main._stop()
    desk.circuit.unplug(44)
    desk.edited()
    main._start()
    await until(func(): return guide.step==1,"restart")
    main.session.send_uart("9".to_utf8_buffer())
    await until(func(): return guide.step==2,"nine disconnected")
    main.session.send_uart("8".to_utf8_buffer())
    await until(func(): return guide.hint.text.contains("检查") and guide.step!=3,"open e")
    main._stop()
    files.blank()
    guide.choose("Weather")
    main._start()
    await until(func(): return guide.step==1,"weather")
    desk.climate(1,-7,83)
    main.session.send_uart("r".to_utf8_buffer())
    await until(func(): return guide.step==3,"weather update")
    main._stop()
    desk.circuit.unplug(47)
    desk.edited()
    main._start()
    await until(func(): return guide.hint.text.contains("检查 OLED") and guide.step==0,"no OLED")
    main._stop()
    if not failed:
        print("CENTER_PASS")
        print("EXPERIMENT_PASS cancel Digit Weather disconnect")
    quit(int(failed))
