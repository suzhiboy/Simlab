extends SceneTree

func _initialize() -> void:
    run.call_deferred()

func run() -> void:
    var main = load("res://Main.tscn").instantiate()
    root.add_child(main)
    await process_frame
    var files = main.projects
    files.blank()
    var desk = main.desk
    var graph = desk.circuit
    if desk.view:
        main.ui.toggle_wiring()
    var id: int = desk.parts.add("breadboard",Vector2(0,35))
    var board = desk.parts.items[id]
    var t: int = board.first
    assert(board.pins.size()==144 and graph.members(t).size()==5)
    assert(graph.net_id(t)!=graph.net_id(t+5) and graph.net_id(t)!=graph.net_id(t+10))
    assert(graph.members(t+120).size()==12 and graph.net_id(t+120)!=graph.net_id(t+132))
    var led: int = desk.parts.add("led",Vector2(35,30))
    var a: int = desk.parts.items[led].first
    for pair in [[37,t+120],[t+131,t],[t+4,a],[21,t+5],[t+9,a+1]]:
        var result: String = graph.connect_wire(pair[0],pair[1],0)
        assert(result=="ok")
    desk.edited()
    if desk.view:
        desk.view.refresh()
        main.ui.lab.pan.y = -95
        main.ui.lab.update_camera()
    desk.record()
    assert(graph.net_id(a)==graph.net_id(37) and graph.source(a+1)==21)
    if desk.view:
        await process_frame
        assert(desk.view.pick(desk.view.screen(t+2))==t+2)
        desk.view.target = t+2
        main.ui.lab.overlay.queue_redraw()
        if "--screens" in OS.get_cmdline_user_args():
            await RenderingServer.frame_post_draw
            root.get_texture().get_image().save_png(files.compiler.root.path_join(".build-local/breadboard.png"))
    var path: String = files.folder+"/bread.simlab"
    var ok: bool = files.save(path) and files.open_path(path)
    assert(ok and graph.net_id(a)==graph.net_id(37))
    main._start()
    while not main.driven or main.high:
        await process_frame
    assert(desk.parts.state(led)==1)
    main._stop()
    desk.parts.remove([id])
    desk.edited()
    desk.record()
    assert(graph.source(a)==-1)
    desk.travel(-1)
    assert(graph.net_id(a)==graph.net_id(37))
    for kind in ["breadboard","breadboard30","breadboard63"]:
        files.blank()
        var cols: int = {"breadboard":12,"breadboard30":30,"breadboard63":63}[kind]
        var bid: int = desk.parts.add(kind,Vector2(0,45),0,false)
        var b = desk.parts.items[bid]
        assert(b.pins.size()==cols*12)
        for i in b.pins.size():
            var terminal: int = b.first+i
            var offset: Vector2 = desk.parts.sockets[terminal].offset
            assert(desk.parts.bounds(kind,Vector2.ZERO,0).has_point(offset))
            if i<cols*10:
                assert(graph.net_id(terminal)==b.first+i-i%5 and graph.members(terminal).size()==5)
            else:
                var start: int = b.first+i-i%cols
                if cols==63 and i%cols>=32:
                    start += 32
                assert(graph.net_id(terminal)==start)
        assert(files.save(path) and files.open_path(path))
        if desk.view:
            var lab = desk.lab
            if not lab.editing:
                main.ui.toggle_wiring()
            lab.reset(true)
            lab.pan += lab.size/2-desk.view.screen(b.first+10)
            lab.update_camera()
            assert(desk.view.pick(desk.view.screen(b.first+10))==b.first+10)
            if kind=="breadboard63" and "--screens" in OS.get_cmdline_user_args():
                lab.zoom = 0.55
                lab.pan = Vector2.ZERO
                lab.update_camera()
                lab.pan += lab.size/2-lab._project(Vector3(0,-6,45))
                lab.update_camera()
                await RenderingServer.frame_post_draw
                root.get_texture().get_image().save_png(files.compiler.root.path_join(".build-local/boards.png"))
            assert(desk.parts.transform_group([bid],Vector2(60,-45),true))
            lab.pan += lab.size/2-desk.view.screen(b.first+10)
            lab.update_camera()
            assert(desk.view.pick(desk.view.screen(b.first+10))==b.first+10)
    print("BOARD_SIZES_PASS 12 30 63 split rails")
    print("BREADBOARD_PASS strips rails jumper LED save undo")
    quit()
