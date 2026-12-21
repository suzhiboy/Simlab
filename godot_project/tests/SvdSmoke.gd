extends SceneTree

func _initialize() -> void:
    run.call_deferred()

func run() -> void:
    var main = load("res://Main.tscn").instantiate()
    root.add_child(main)
    await process_frame
    var ui = main.ui
    var xml := FileAccess.get_file_as_string("res://SimLabF103.svd")
    var parser = preload("res://RegisterDescriptions.cs").new()
    assert(parser.load_snapshot_svd(xml))
    assert(parser.describe("UNKNOWN",1)=="")
    assert("MODE13 = 2" in parser.describe("GPIOC_CRH",0x200000))
    assert("UE = —" in parser.describe("USART1_CR1",-1))
    for bad in ["<device>", "<!DOCTYPE device>"+xml, xml.replace("STM32F103C8","STM32F107"),
            xml.replace("<bitWidth>1","<bitWidth>33"),xml.replace("<bitOffset>1<","<bitOffset>0<")]:
        assert(not parser.load_snapshot_svd(bad))
        assert(parser.describe("GPIOC_CRH",0)=="")
    main._start()
    for frame in 180:
        await physics_frame
        if ui.registers.get("USART1_CR1")==0x2008:
            break
    main._stop()
    var label: Label = ui.register_labels.USART1_CR1
    assert(label.text=="0x00002008" and "0x4001380C" in label.tooltip_text)
    assert("UE = 1" in label.tooltip_text and "TE = 1" in label.tooltip_text and "RE = 0" in label.tooltip_text)
    assert(ui.register_labels.size()==12)
    for key in ui.register_labels:
        assert(ui.register_labels[key].tooltip_text.begins_with(key+" "))
    ui.show_inspector()
    await process_frame
    assert(ui.inspector.size.x<=root.size.x and ui.inspector.size.y<=root.size.y)
    print("F2 ",ui.inspector.size," window ",root.size)
    if "--screens" in OS.get_cmdline_user_args():
        var motion := InputEventMouseMotion.new()
        motion.position = label.get_global_rect().get_center()
        motion.global_position = motion.position+Vector2(ui.inspector.position)
        motion.position = motion.global_position
        root.push_input(motion,true)
        await create_timer(0.85).timeout
        await RenderingServer.frame_post_draw
        var folder: String = main.projects.compiler.root.path_join(".build-local")
        root.get_texture().get_image().save_png(folder.path_join("Svd%d.png"%root.size.x))
    ui.inspector.hide()
    ui.update_registers({})
    assert("TE = —" in label.tooltip_text)
    print("SVD_PASS snapshot stop reset fields invalid")
    quit()
