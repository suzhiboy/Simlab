extends SceneTree

const Board := preload("res://Board.gd")

func _initialize() -> void:
    run.call_deferred()

func run() -> void:
    var main = load("res://Main.tscn").instantiate()
    root.add_child(main)
    await process_frame
    var files = main.projects
    files.blank()
    var desk = main.desk
    var args := OS.get_cmdline_user_args()
    if args.size()==2:
        var shared := "user://mount-"+args[0]+".simlab"
        if args[1]=="write":
            var part: int = desk.parts.add("led",Vector2(0,45))
            assert(desk.parts.add("breadboard",Vector2(0,45),0,false)>0)
            assert(desk.parts.items[part].mounted.size()==2)
            assert(desk.circuit.connect_wire(37,desk.parts.items[part].mounted[0]-1,0)=="ok")
            assert(files.save(shared))
            print("MOUNT_WRITTEN")
        else:
            assert(files.open_path(shared))
            var state: Dictionary = desk.snapshot()
            assert(state.mounts.size()==1 and state.wires.size()==1)
            assert(desk.circuit.net_id(desk.parts.items[state.mounts[0][0]].first)==desk.circuit.net_id(37))
            print("MOUNT_REOPEN_PASS")
        quit()
        return
    if desk.view:
        main.ui.toggle_wiring()
    var breadboard: int = desk.parts.add("breadboard",Vector2(0,45),0,false)
    assert(breadboard >= 0 and desk.parts.catalog.breadboard.size == Vector2(60,54))
    var led: int = desk.parts.add("led",Vector2(0,45),0,false)
    var button: int = desk.parts.add("button",Vector2(0,60),0,false)
    assert(led >= 0 and button >= 0)
    assert(desk.parts.items[led].mounted.size()==2)
    assert(desk.circuit.net_id(desk.parts.items[led].first)==desk.circuit.net_id(desk.parts.items[led].mounted[0]))
    assert(desk.parts.bounds("led",desk.parts.items[led].pos,0).intersects(desk.parts.bounds("breadboard",desk.parts.items[breadboard].pos,0)))
    assert(desk.parts.fits(desk.parts.bounds("led",Vector2(80,0),0)))
    desk.record()
    desk.lab.set_board_offset(Vector2(80,0))
    desk.record()
    desk.travel(-1)
    assert(desk.lab.board_offset==Vector2.ZERO)
    desk.travel(1)
    assert(desk.lab.board_offset == Vector2(80,0))
    if desk.view:
        var local := Board.pin_position(0)
        var moved: Vector3 = desk.view.endpoint(0)
        assert(is_equal_approx(moved.x,local.x+80) and is_equal_approx(moved.z,local.z))
    var snapshot: Dictionary = desk.snapshot()
    assert(snapshot.board_offset == [80.0,0.0])
    desk.record()
    var path: String = files.folder+"/mount.simlab"
    assert(files.save(path) and files.open_path(path))
    assert(desk.lab.board_offset == Vector2(80,0))
    var restored_led: Dictionary = desk.parts.items[led]
    var restored_members: Array = Array(desk.circuit.members(restored_led.first))
    var restored_board_hole := restored_members.any(func(terminal): return terminal >= desk.parts.items[breadboard].first and terminal < desk.parts.items[breadboard].first+144)
    assert(restored_board_hole and restored_led.mounted.size()==2 and desk.leads.is_empty())
    var invalid: Dictionary = files.store.read_json(path)
    invalid.mounts[0][1][1] = invalid.mounts[0][1][0]
    assert(files.store.write_json(path,invalid) and not files.open_path(path) and desk.snapshot()==snapshot)
    assert(files.export_package(path+".simlabpack") and files.import_package(path+".simlabpack"))
    assert(desk.snapshot().mounts==snapshot.mounts)
    desk.parts.remove([breadboard])
    desk.record()
    assert(desk.snapshot().mounts.is_empty())
    desk.travel(-1)
    assert(desk.snapshot().mounts==snapshot.mounts)
    desk.travel(1)
    assert(desk.snapshot().mounts.is_empty())
    print("MOUNTING_PASS breadboard=large component-overlap board-move save-restore")
    quit()
