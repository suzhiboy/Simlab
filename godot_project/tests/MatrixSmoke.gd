extends SceneTree

var main
var desk
var parts
var failed := false

func _initialize() -> void:
    run.call_deferred()

func check(ok: bool, message: String) -> void:
    if not ok:
        failed = true
        push_error("Matrix: "+message)

func digits() -> String:
    return parts.ScanDisplay.caption(parts.state(2))

func expect(value: String) -> void:
    var limit := Time.get_ticks_msec()+2500
    while digits()!=value and Time.get_ticks_msec()<limit:
        await process_frame
    check(digits()==value,"expected "+value+", got "+digits())

func delay() -> void:
    # Drain events that were already queued while rendering the previous frame.
    await process_frame
    await process_frame
    var until: int = parts.meter.now+30000
    var end := Time.get_ticks_msec()+1500
    while parts.meter.now<until and Time.get_ticks_msec()<end:
        await process_frame
    check(parts.meter.now>=until,"clock stopped")

func press(i: int,down: bool) -> void:
    if desk.view:
        var key: Node3D = desk.view.models[1].controls[i]
        var e := InputEventMouseButton.new()
        e.position = desk.lab._project(key.global_position)
        e.button_index = 1
        e.pressed = down
        desk.view.handle(e)
    elif down:
        desk.actuate(1,i,-1)
    else:
        desk.release(-1)
    check(parts.items[1].bits==(1<<i if down else 0),"wrong contact")
    await delay()

func run() -> void:
    main = load("res://Main.tscn").instantiate()
    root.add_child(main)
    current_scene = main
    await process_frame
    desk = main.desk
    parts = desk.parts
    var files = main.projects
    var path: String = files.folder+"/keys.simlab"
    check(files.open_path("res://examples/Matrix.simlab") and files.save(path) and files.open_path(path) and desk.leads.size()==19,"roundtrip")
    if failed:
        quit(1)
        return
    for i in 4:
        await process_frame
    desk.set_mode(true)
    main._start()
    await expect("1234")
    for i in [5,10,13,0]:
        await press(i,true)
        var entry := digits()
        await delay()
        check(entry==digits(),"held key repeated")
        check(desk.snapshot().parts[0][11]==0,"transient key serialized")
        await press(i,false)
    await expect("5901")
    if desk.view:
        check(desk.view.models[2].segments.size()==28,"segment count")
        if "--screens" in OS.get_cmdline_user_args():
            await RenderingServer.frame_post_draw
            root.get_texture().get_image().save_png(ProjectSettings.globalize_path("res://../.build-local/matrix.png"))
    await press(14,true)
    await expect("–590")
    await press(14,false)
    await press(12,true)
    await press(12,false)
    await expect("––––")
    main._stop()
    desk.set_mode(false)
    desk.circuit.unplug(40)
    desk.circuit.unplug(55)
    desk.edited()
    desk.record()
    main._picked("res://firmware/key_matrix.bin")
    desk.set_mode(true)
    main._start()
    await expect("–234")
    await press(0,true)
    await press(0,false)
    await expect("–234")
    await press(4,true)
    await press(4,false)
    await expect("–344")
    await press(5,true)
    main._stop()
    check(parts.items[1].bits==0 and desk.closures.is_empty(),"stop releases all keys")
    if not failed:
        print("MATRIX_PASS 1234 5901 erase clear open-row open-digit ELF BIN")
    quit(int(failed))
