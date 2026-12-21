extends SceneTree

var main
var files
var desk
var errors := 0
var root_dir: String

func _initialize() -> void:
    run.call_deferred()

func check(ok: bool, label: String) -> void:
    if not ok:
        errors += 1
        push_error("Project test: "+label+" "+files.store.error)

func capture(label: String) -> void:
    if "--screens" in OS.get_cmdline_user_args() and main.ui.lab.board:
        for i in 5:
            await process_frame
        await RenderingServer.frame_post_draw
        root.get_texture().get_image().save_png(ProjectSettings.globalize_path("res://../.build-local/"+label+".png"))

func run() -> void:
    main = load("res://Main.tscn").instantiate()
    root.add_child(main)
    current_scene = main
    files = main.projects
    desk = main.desk
    if not files.isolated:
        push_error("Test needs isolated profile")
        quit(3)
        return
    root_dir = files.folder
    for i in 4:
        await process_frame
    check(not main.mcu.write_atomic(root_dir+"/absent/demo.simlab","test".to_utf8_buffer()),"write failure")
    for legacy in ["v1","v2"]:
        var original_path: String = root_dir+"/"+legacy+".simlab"
        var fixture := FileAccess.get_file_as_bytes("res://examples/"+legacy+".simlab")
        check(main.mcu.write_atomic(original_path,fixture) and files.open_path(original_path),"legacy copy")
        var backup := original_path+".bak"
        # Force the backup rename to fail. A partial neighbouring file must be ignored.
        check(main.mcu.write_atomic(original_path+".tmp-123","{".to_utf8_buffer()),"partial write")
        check(DirAccess.make_dir_absolute(files.store.absolute(backup))==OK,"block backup")
        check(not files.save(original_path) and FileAccess.get_file_as_bytes(original_path)==fixture,"failed backup preserves original")
        check(DirAccess.remove_absolute(files.store.absolute(backup))==OK,"unblock backup")
        if OS.get_name()=="Windows":
            check(FileAccess.set_read_only_attribute(original_path,true)==OK,"lock target")
            check(not files.save(original_path) and FileAccess.get_file_as_bytes(original_path)==fixture,"failed final replace")
            check(FileAccess.set_read_only_attribute(original_path,false)==OK,"unlock target")
        check(files.open_path(original_path) and files.save(original_path),"upgrade")
        check(FileAccess.get_file_as_bytes(backup)==fixture and files.store.read_json(original_path).version==3,"exact backup")
        check(files.open_path(backup) and files.open_path(original_path) and desk.leads.size()==3 and desk.circuit.source(41)==21,"reopen migration")
        var upgraded := FileAccess.get_file_as_bytes(original_path)
        check(files.save(original_path) and FileAccess.get_file_as_bytes(backup)==upgraded,"rotate backup")
    for name in ["v1","v2","PC13"]:
        check(files.open_path("res://examples/"+name+".simlab"),"migrate "+name)
        check(not main.active and desk.leads.size()==3 and desk.circuit.source(41)==21,"configuration "+name)
    check(main.debugger._breakpoints.size()==1 and main.debugger._watch_items.size()==1,"examples debug")
    var settings: Dictionary = main.debugger.project_settings()
    var bench = main.ui.lab
    if bench.board:
        check(bench.editing and main.ui.library.network.visible,"layout")
        main.ui.library.show_network(false)
        bench.zoom=1.06
        bench.angles=Vector2(0.2,1.18)
        bench.pan=Vector2(13,-5)
        bench.update_camera()
    var directory := root_dir+"/original"
    var moved := root_dir+"/moved"
    DirAccess.make_dir_recursive_absolute(files.store.absolute(directory+"/source"))
    for ref in ["blink_uart.elf","blink_uart.debug.json","source/blink_uart.c"]:
        check(main.mcu.write_atomic(directory+"/"+ref,FileAccess.get_file_as_bytes("res://firmware/"+ref)),"fixture")
    main._picked(directory+"/blink_uart.elf")
    main.debugger.apply_project(settings)
    for i in 30:
        desk.parts.add("junction",Vector2(i%10*10-45,-20-10*int(i/10)))
    var pins := []
    for p in desk.parts.items.values():
        if p.kind=="junction":
            pins.append(p.first)
    var count := 0
    for i in 30:
        for j in range(i+1,30):
            if count<100:
                check(desk.circuit.connect_wire(pins[i],pins[j],0)=="ok","edge")
                count+=1
    desk.edited()
    desk.record()
    var layout: Dictionary = files.layout()
    var original: Dictionary = desk.snapshot()
    var file := directory+"/demo.simlab"
    check(files.save(file) and files.save(file),"atomic overwrite")
    var sha := FileAccess.get_sha256(file)
    check(not main.mcu.write_atomic(file,PackedByteArray()) and FileAccess.get_sha256(file)==sha,"preserve file on failure")
    var serialized: Dictionary = files.store.read_json(file)
    check(serialized.version==3 and serialized.firmware=="blink_uart.elf" and serialized.index=="blink_uart.debug.json","relative references")
    check(DirAccess.rename_absolute(files.store.absolute(directory),files.store.absolute(moved))==OK,"move folder")
    file = moved+"/demo.simlab"
    files.blank()
    check(files.open_path(file),"move")
    check(files.layout()==layout and desk.snapshot().parts==original.parts and desk.snapshot().wires==original.wires,"restore complex project")
    check(main.debugger.project_settings()==settings and not main.active,"restore breakpoints and watches")
    var bundle := root_dir+"/demo.simlabpack"
    check(files.export_package(bundle),"pack")
    files.blank()
    check(files.import_package(bundle) and not main.active and main.debugger.project_settings()==settings,"import")
    check(desk.snapshot().wires==original.wires and files.modified and files.current.is_empty(),"unpacked wires")
    var invalid: Dictionary = files.store.read_json(bundle)
    invalid.files["source/../../outside.c"]="QQ=="
    files.store.write_json(bundle,invalid)
    check(not files.import_package(bundle),"unsafe asset")
    var broken := root_dir+"/invalid.simlab"
    var before: String = files.fingerprint()
    main.mcu.write_atomic(broken,"{".to_utf8_buffer())
    check(not files.open_path(broken) and before==files.fingerprint(),"broken")
    serialized.version=999
    files.store.write_json(broken,serialized)
    check(not files.open_path(broken) and before==files.fingerprint(),"future")
    serialized.version=3
    serialized.firmware="missing.bin"
    files.store.write_json(broken,serialized)
    check(files.open_path(broken) and not main.active and main.ui.notice.visible and desk.leads.size()==103,"missing image")
    main._picked(moved+"/blink_uart.elf")
    check(main.debugger.project_settings()==settings,"relink")
    files.blank()
    var id: int = desk.parts.add("led",Vector2(15,25))
    desk.record()
    var start: Dictionary = desk.snapshot()
    for i in 100:
        desk.parts.properties(id,"LED "+str(i),Color.BLUE)
        desk.record()
    var finish: Dictionary = desk.snapshot()
    for i in 100:
        desk.travel(-1)
        if i%10==0:
            await process_frame
    check(desk.snapshot()==start,"undo x100")
    for i in 100:
        desk.travel(1)
        if i%10==0:
            await process_frame
    check(desk.snapshot()==finish,"redo x100")
    desk.travel(-1)
    desk.parts.properties(id,"branch",Color.RED)
    desk.record()
    desk.travel(1)
    check(desk.parts.items[id].title=="branch","redo invalidation")
    if bench.board:
        if not bench.editing:
            main.ui.toggle_wiring()
            for i in 4:
                await process_frame
        var v = bench.wiring
        var pos: Vector2 = desk.parts.items[id].pos
        var origin: Vector2 = bench._project(Vector3(pos.x,-7.25,pos.y))
        var press := InputEventMouseButton.new()
        press.button_index = 1
        press.position = origin
        press.pressed = true
        var cursor: int = desk.history.cursor
        v.handle(press)
        for offset in [10,20,30,40]:
            var motion := InputEventMouseMotion.new()
            motion.position = origin+Vector2(offset,0)
            motion.button_mask = 1
            v.handle(motion)
            await process_frame
        press.pressed = false
        v.handle(press)
        desk.record()
        check(desk.history.cursor==cursor+1 and desk.parts.items[id].pos!=pos,"single command drag")
        desk.travel(-1)
        check(desk.parts.items[id].pos==pos,"revert drag")
    files.keep = 3
    for i in 5:
        desk.parts.properties(id,"recovery "+str(i),Color.RED)
        check(files.autosave(),"autosave")
    check(files.recovery_files().size()==3,"retention")
    var point: String = files.find_pending()
    check(not point.is_empty(),"crash marker")
    main.mcu.write_atomic(point,"bad".to_utf8_buffer())
    var fallback: String = files.find_pending()
    check(fallback!=point and files.restore_point(fallback) and files.modified and files.current.is_empty(),"fallback")
    check(desk.parts.items[id].title=="recovery 3" and not files.find_pending().is_empty(),"restored data")
    check(files.save(root_dir+"/fixed.simlab") and files.find_pending().is_empty(),"ack recovery")
    if bench.board:
        desk.parts.properties(id,"unsaved",Color.BLUE)
        files.request("close")
        check(files.prompt.visible,"unsaved prompt")
        files.prompt.hide()
        files.open_path("res://examples/PC13.simlab")
        files.recent = ["res://examples/PC13.simlab"]
        main.ui.project_menu.show_popup()
        await capture("projects")
        files.menu.hide()
        files.request("settings")
        await capture("recovery")
        files.prefs.hide()
    check_recent()
    if not errors:
        print("PROJECT_PASS v1 v2 v3 components=32 wires=103 move package recovery undo=100 redo=100")
    quit(errors)

func check_recent() -> void:
    var target := "res://examples/PC13.simlab"
    var source := root_dir+"/新建工程.simlab"
    files.dialog.use_native_dialog = false
    for slot in [0,7]:
        files.blank()
        desk.parts.add("led",Vector2(15,25))
        files.recent.clear()
        for i in slot:
            files.recent.append(root_dir+"/other%d.simlab"%i)
        files.recent.append(target)
        files._selected(100+slot)
        check(files.prompt.visible,"prompt for recent")
        files.prompt.hide()
        files.prompt.confirmed.emit()
        files.dialog.hide()
        files.dialog.file_selected.emit(source)
        check(files.current==target and files.title=="PC13" and desk.leads.size()==3 and not main.active,"recent target after save slot %d"%slot)
        check(files.open_path(source) and desk.parts.items.size()==1,"saved source")
    desk.parts.add("probe",Vector2(40,25))
    files._selected(101)
    files.prompt.hide()
    files.prompt.confirmed.emit()
    check(files.current==target and files.open_path(source) and desk.parts.items.size()==2,"save existing then open")
    files.blank()
    desk.parts.add("led",Vector2(15,25))
    var before: String = files.fingerprint()
    for choice in ["cancel","fail","discard"]:
        files._selected(100)
        files.prompt.hide()
        if choice=="discard":
            files.prompt.custom_action.emit("discard")
            check(files.current==source,"discard then open")
            break
        files.prompt.confirmed.emit()
        files.dialog.hide()
        if choice=="cancel":
            files.dialog.canceled.emit()
        else:
            files.dialog.file_selected.emit(root_dir+"/absent/fail.simlab")
        check(files.current.is_empty() and files.modified and files.fingerprint()==before and files.resume_after_save.is_empty(),"preserve after "+choice)
    files.recent.push_front(root_dir+"/missing.simlab")
    files._selected(100)
    check(files.current==source and desk.parts.items.size()==2,"missing recent")
    files.dialog.use_native_dialog = true
