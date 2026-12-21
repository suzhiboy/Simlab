extends SceneTree

var main
var debug
var failed := false

func _initialize() -> void:
    run.call_deferred()

func check(ok: bool, message: String) -> void:
    if not ok:
        failed = true
        push_error("EXTI0: "+message)

func wait_for(test: Callable, message: String) -> void:
    var end := Time.get_ticks_msec()+5000
    while not test.call() and Time.get_ticks_msec()<end:
        await process_frame
    check(test.call(),message)

func key(code: Key) -> void:
    var event := InputEventKey.new()
    event.pressed = true
    event.keycode = code
    debug.window_input.emit(event)

func run() -> void:
    main = load("res://Main.tscn").instantiate()
    root.add_child(main)
    current_scene = main
    await process_frame
    var desk = main.desk
    if main.ui.lab.board:
        main.ui.toggle_wiring()
        await process_frame
    desk.lesson_setup(3)
    var files = main.projects
    var path: String = files.folder+"/exti.simlab"
    check(files.save(path) and files.open_path(path) and desk.lesson==3,"lesson roundtrip")
    desk.set_mode(true)
    var a: int = desk.parts.items.keys()[0]
    debug = main.debugger
    main._open_debugger()
    for i in debug._source.get_line_count():
        if debug._source.get_line(i).strip_edges()=="GPIOC_ODR ^= LED;":
            debug._source.set_caret_line(i)
            key(KEY_F9)
            break
    check(debug._breakpoints.size()==1,"source breakpoint")
    key(KEY_F5)
    await wait_for(func(): return main.debug_paused and not debug._waiting,"entry")
    key(KEY_F5)
    await wait_for(func(): return not main.debug_paused and main.driven and main.high,"WFI")
    desk.actuate(a,0,KEY_A)
    await wait_for(func(): return main.debug_paused and debug._breakpoints.has(debug._pc),"IRQ breakpoint")
    var snapshot: Dictionary = main.session.get_peripherals()
    check(snapshot.get("ACTIVE_VECTOR")==22 and snapshot.get("EXTI0_IRQ")==1 and snapshot.get("EXTI_PR")==0 and main.high,"vector and clear")
    check(debug._detail.text.contains("EXTI0"),"debugger interrupt name")
    key(KEY_F5)
    await wait_for(func(): return not main.high and not main.debug_paused,"resume")
    await create_timer(0.06).timeout
    check(main.session.get_peripherals().get("EXTI0_IRQ")==1,"no repeats")
    if main.ui.lab.board and "--screens" in OS.get_cmdline_user_args():
        debug.hide()
        await RenderingServer.frame_post_draw
        root.get_texture().get_image().save_png(ProjectSettings.globalize_path("res://../.build-local/exti.png"))
    desk.release(KEY_A)
    debug._detach()
    debug.hide()
    main._stop()
    if main.ui.lab.board:
        files.create_from_wizard(0,"Multi")
        var editor = main.ui.code_editor
        editor.open()
        var old_target = files.target
        var source = editor.path
        var original = files.folder+"/original.simlab"
        assert(files.save(original))
        editor.editor.text += "\n// draft"
        main.ui.show_scene()
        if not main.ui.lab.editing:
            main.ui.toggle_wiring()
        var before = files.fingerprint()
        main.ui.library.lesson_picker.select(4)
        main.ui.library.load_lesson.pressed.emit()
        assert(files.prompt.visible)
        if "--screens" in OS.get_cmdline_user_args():
            await RenderingServer.frame_post_draw
            root.get_texture().get_image().save_png(files.compiler.root.path_join(".build-local/Switch.png"))
        files.prompt.hide()
        files.prompt.canceled.emit()
        assert(files.fingerprint()==before and editor.is_dirty())
        var hash = editor.saved_hash
        editor.buffers[source].hash = "external-change"
        main.ui.library.load_lesson.pressed.emit()
        files.prompt.hide()
        files.prompt.confirmed.emit()
        assert(files.target==old_target and editor.is_dirty() and files.current==original)
        editor.buffers[source].hash = hash
        main.ui.library.load_lesson.pressed.emit()
        files.prompt.hide()
        files.prompt.confirmed.emit()
        assert(files.target=="" and editor.path=="" and files.current=="" and files.modified)
        assert(FileAccess.get_file_as_string(source).ends_with("// draft"))
        assert(files.open_path(original) and files.target==old_target)
        if not main.ui.lab.editing:
            main.ui.toggle_wiring()
        main.ui.library.lesson_picker.select(4)
        main.ui.library.load_lesson.pressed.emit()
        if files.prompt.visible:
            files.prompt.custom_action.emit("discard")
        assert(files.target=="" and desk.lesson==4)
        print("LESSON_SWITCH_PASS")
    else:
        desk.lesson_setup(4)
    check(files.save(path) and files.open_path(path) and desk.lesson==4,"dual roundtrip")
    desk.set_mode(true)
    a = desk.parts.items.keys()[0]
    var b: int = desk.parts.items.keys()[1]
    main._open_debugger()
    for i in debug._source.get_line_count():
        if debug._source.get_line(i).strip_edges()=="GPIOC_BSRR = LED;":
            debug._source.set_caret_line(i)
            key(KEY_F9)
            break
    key(KEY_F5)
    await wait_for(func(): return main.debug_paused and not debug._waiting,"dual entry")
    key(KEY_F5)
    await wait_for(func(): return not main.debug_paused and main.driven and main.high,"dual WFI")
    desk.actuate(a,0,KEY_A)
    await wait_for(func(): return not main.high,"A turns on")
    desk.release(KEY_A)
    desk.actuate(b,0,KEY_B)
    await wait_for(func(): return main.debug_paused and debug._breakpoints.has(debug._pc),"B handler")
    snapshot = main.session.get_peripherals()
    check(snapshot.get("ACTIVE_VECTOR")==23 and snapshot.get("EXTI1_IRQ")==1 and snapshot.get("EXTI_PR")==0,"EXTI1 cleared")
    check(debug._detail.text.contains("EXTI1"),"EXTI1 debugger")
    key(KEY_F5)
    await wait_for(func(): return main.high and not main.debug_paused,"B turns off")
    await create_timer(0.1).timeout
    snapshot = main.session.get_peripherals()
    check(snapshot.get("EXTI0_IRQ")==1 and snapshot.get("EXTI1_IRQ")==1,"independent counters")
    desk.release(KEY_B)
    debug._detach()
    debug.hide()
    if main.ui.lab.board and "--screens" in OS.get_cmdline_user_args():
        await RenderingServer.frame_post_draw
        root.get_texture().get_image().save_png(files.compiler.root.path_join(".build-local/Dual.png"))
    main._stop()
    if not failed:
        print("DUAL_UI_PASS vector=23 WFI PR F9 F5 PC13")
        print("EXTI_UI_PASS vector=22 WFI PR F9 F5 PC13")
    quit(int(failed))
