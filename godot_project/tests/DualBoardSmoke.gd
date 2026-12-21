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
    files.blank()
    files.request("source:key_dual")
    var target: String = files.target
    var parts = desk.parts
    var a: int = parts.items.keys()[0]
    var b: int = parts.items.keys()[1]
    var led: int = parts.items.keys()[2]
    var probe: int = parts.items.keys()[3]
    for mounted in [false,true]:
        if mounted:
            desk.set_mode(false)
            assert(desk.circuit.connect_wire(24,parts.items[a].first+1,0)=="duplicate")
            var extra: int = parts.add("probe",Vector2(55,40),0,false)
            assert(desk.circuit.connect_wire(25,parts.items[extra].first,801)=="ok")
            desk.rebuild()
            desk.leads[801].title = "手工"
            desk.record()
            var before: Dictionary = desk.snapshot()
            var layout = ui.library.dual_board
            var blocker: int = parts.add("probe",Vector2(60,0),0,false)
            layout.open()
            assert(layout.get_ok_button().disabled and "占用" in layout.preview.text)
            layout.hide()
            parts.remove([blocker])
            layout.open()
            assert(not layout.get_ok_button().disabled and desk.snapshot()==before)
            if "--screens" in OS.get_cmdline_user_args():
                await process_frame
                await RenderingServer.frame_post_draw
                layout.get_texture().get_image().save_png(files.compiler.root.path_join(".build-local/BoardPreview.png"))
            layout.hide()
            layout.open()
            layout.hide()
            desk.leads[801].title = "已修改"
            layout.confirmed.emit()
            assert(not parts.board_mount)
            desk.leads[801].title = "手工"
            layout.open()
            layout.hide()
            layout.confirmed.emit()
            assert(parts.board_mount and desk.lesson==4 and files.target==target)
            assert(desk.leads[801].title=="手工" and desk.connected(parts.items[probe],[24]))
            var used: Dictionary = ui.auto_wire.occupied_holes()
            var jumps := 0
            for wire in desk.leads.values():
                if wire.route==3:
                    assert(not desk.view.jumper_path(wire).is_empty())
                    jumps += 1
            assert(jumps==6 and used.size()>=58)
            for id in [a,b,led]:
                assert(parts.items[id].mounted.size()==2)
                for hole in parts.items[id].mounted:
                    assert(desk.circuit.connect_wire(21,hole,0)=="occupied")
            desk.travel(-1)
            assert(desk.snapshot()==before)
            desk.travel(1)
            var file: String = files.folder+"/dual.simlab"
            assert(files.save(file) and files.open_path(file) and parts.board_mount and files.target==target)
            desk.lab.reset(true)
            if "--screens" in OS.get_cmdline_user_args():
                for i in 5:
                    await process_frame
                await RenderingServer.frame_post_draw
                root.get_texture().get_image().save_png(files.compiler.root.path_join(".build-local/DualBoard.png"))
        desk.set_mode(true)
        main._start()
        while not main.driven or not main.high:
            await process_frame
        desk.actuate(a,0,KEY_A)
        while parts.state(led)!=1:
            await process_frame
        desk.release(KEY_A)
        desk.actuate(b,0,KEY_B)
        while parts.state(led)!=0:
            await process_frame
        var regs: Dictionary = main.session.get_peripherals()
        assert(regs.EXTI0_IRQ==1 and regs.EXTI1_IRQ==1)
        desk.release(KEY_B)
        main._stop()
    print("DUAL_BOARD_PASS")
    quit()
