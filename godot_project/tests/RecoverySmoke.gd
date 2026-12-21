# Run with the same disposable profile in two separate Godot processes.
extends SceneTree

func _initialize() -> void:
    run.call_deferred()

func run() -> void:
    var args := OS.get_cmdline_user_args()
    if args.size()!=2 or args[0].length()!=32 or not args[0].is_valid_hex_number():
        quit(2)
        return
    var main = load("res://Main.tscn").instantiate()
    root.add_child(main)
    var manager = main.projects
    manager.folder = "user://recovery-test-"+args[0]
    DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(manager.folder))
    if args[1]=="write":
        main.desk.parts.add("switch",Vector2(35,25))
        manager.interval = 1
        manager.next_save = Time.get_ticks_msec()+100
        var deadline := Time.get_ticks_msec()+4000
        while manager.find_pending().is_empty() and Time.get_ticks_msec()<deadline:
            await process_frame
        if not manager.find_pending().is_empty():
            print("RECOVERY_WRITTEN")
            # Bypass normal close confirmation and marker cleanup.
            quit(0)
            return
    elif args[1]=="read":
        var file: String = manager.find_pending()
        if not file.is_empty() and manager.restore_point(file) and not main.active and manager.modified and main.desk.parts.items.size()==3:
            print("RECOVERY_PASS process-restart stopped unsaved")
            manager.blank()
            DirAccess.remove_absolute(ProjectSettings.globalize_path(file))
            DirAccess.remove_absolute(ProjectSettings.globalize_path(manager.folder))
            quit(0)
            return
    quit(2)
