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
        push_error("Analog: "+message)

func wait_until(test: Callable, message: String) -> void:
    var limit := Time.get_ticks_msec()+4000
    while not test.call() and Time.get_ticks_msec()<limit:
        await process_frame
    check(test.call(),message)

func turn(percent: int) -> void:
    if not desk.view:
        desk.adjust(2,percent)
        return
    var event := InputEventMouseButton.new()
    event.button_index = 1
    event.pressed = true
    event.position = desk.lab._project(Vector3(0,-5.25,30))
    desk.view.handle(event)
    var move := InputEventMouseMotion.new()
    move.button_mask = 1
    move.position = desk.lab._project(Vector3((percent-50)*0.16,-5.25,30))
    desk.view.handle(move)
    event.pressed = false
    desk.view.handle(event)

func run() -> void:
    main = load("res://Main.tscn").instantiate()
    root.add_child(main)
    current_scene = main
    await process_frame
    desk = main.desk
    parts = desk.parts
    var files = main.projects
    var file: String = files.folder+"/analog.simlab"
    check(files.open_path("res://examples/ADC.simlab"),"open "+files.store.error)
    if failed:
        quit(1)
        return
    for i in 4:
        await process_frame
    desk.adjust(2,25)
    desk.record()
    desk.travel(-1)
    check(parts.items[2].bits==50,"undo pot")
    desk.travel(1)
    check(files.save(file) and files.open_path(file) and parts.items[2].bits==25,"roundtrip")
    desk.set_mode(true)
    main._start()
    await wait_until(func(): return main.ui.registers.get("ADC1_DR")==1024,"25%")
    for pct in [0,100,50]:
        turn(pct)
        var expected: int = {0:0,100:4095,50:2048}[pct]
        await wait_until(func(): return main.ui.registers.get("ADC1_DR")==expected and main.ui.registers.get("ADC1_MV")==pct*33 and absf(parts.brightness(40)*100-pct)<0.1,"ADC and PWM %d"%pct)
        check(parts.reading(parts.items[3])=="%.3f V"%(pct*0.033),"meter")
        if desk.view:
            await process_frame
            check(absf(desk.view.models[1].lens.emission_energy_multiplier-0.03*pct)<0.01,"LED intensity")
    if desk.view and "--screens" in OS.get_cmdline_user_args():
        await RenderingServer.frame_post_draw
        root.get_texture().get_image().save_png(ProjectSettings.globalize_path("res://../.build-local/adc.png"))
    main._stop()
    desk.set_mode(false)
    desk.circuit.unplug(45)
    desk.circuit.connect_wire(45,24,0)
    desk.edited()
    main._picked("res://firmware/adc_dimmer.bin")
    main._start()
    await wait_until(func(): return parts.meter.now>20000,"run BIN")
    desk.adjust(3,1)
    check(parts.reading(parts.items[3])=="1000.0 Hz","Hz")
    desk.adjust(3,2)
    check(parts.reading(parts.items[3])=="50.0 %","duty")
    main._stop()
    desk.circuit.unplug(43)
    desk.circuit.unplug(45)
    desk.edited()
    desk.adjust(3,0)
    main._start()
    await wait_until(func(): return main.ui.registers.get("ADC1_COUNT",0)>0,"open input")
    check(main.ui.registers.ADC1_MV==-1 and main.ui.registers.ADC1_DR==0 and parts.reading(parts.items[3])=="OL","disconnect")
    main._stop()
    if not failed:
        print("ANALOG_PASS 0 1024 2048 4095 V Hz duty BIN open")
    quit(int(failed))
