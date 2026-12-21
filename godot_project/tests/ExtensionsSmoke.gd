extends SceneTree

func _initialize() -> void:
    run.call_deferred()

func run() -> void:
    var folder := ProjectSettings.globalize_path("user://extensions-%d"%Time.get_ticks_usec())
    OS.set_environment("SIMLAB_BOARD_ROOT",folder)
    var main = load("res://Main.tscn").instantiate()
    root.add_child(main)
    await process_frame
    var ui = main.ui
    assert(not ui.extensions.visible)
    ui._select_workspace("extensions")
    var page = ui.extensions
    while page.job.is_started():
        await process_frame
    assert(page.visible and page.installed.is_empty())
    page.execute(["install",main.projects.compiler.root.path_join("examples/cross40.simpack")])
    while page.job.is_started():
        await process_frame
    assert(page.installed.size()==1)
    var mid := "simlab.board.cross"
    assert(page.installed[0].id==mid)
    for action in ["disable","enable"]:
        page.execute([action,mid])
        while page.job.is_started():
            await process_frame
        assert(page.installed[0].enabled==(action=="enable"))
        var registry = preload("res://BoardRegistry.gd").new()
        assert(registry.entries.has(mid)==(action=="enable"))
    await process_frame
    await RenderingServer.frame_post_draw
    assert(page.size.x<=root.size.x and page.size.y<=root.size.y)
    if "--screens" in OS.get_cmdline_user_args():
        page.get_texture().get_image().save_png(main.projects.compiler.root.path_join(".build-local/Extensions%d.png"%root.size.x))
    var editor = page.terminals
    editor.open()
    assert(editor.keys.size()==40 and editor.keys[17].disabled)
    editor.keys[21].pressed.emit()
    editor.keys[24].pressed.emit()
    assert(editor.mapping["J2.5"]=="C13" and editor.mapping["J2.2"]=="A0")
    var pins := folder.path_join("pins.json")
    editor.save(pins)
    assert(main.projects.store.read_json(pins)==editor.mapping)
    if "--screens" in OS.get_cmdline_user_args():
        await process_frame
        await RenderingServer.frame_post_draw
        assert(editor.keys[39].get_global_rect().end.x<=editor.size.x)
        editor.get_texture().get_image().save_png(main.projects.compiler.root.path_join(".build-local/Pins%d.png"%root.size.x))
    editor.reset_map()
    assert(editor.mapping["J2.2"]=="C13")
    editor.hide()
    page.toggle_catalog()
    while page.job.is_started():
        await process_frame
    assert(page.index_bar.visible and page.status.text.contains("缓存"))
    page.offer({"id":mid,"version":"1.0.0","size":1686,"url":"https://boards.example/cross.simpack",
        "author":"SimLab Demo","license":"Local evaluation","sha256":"0".repeat(64)})
    if "--screens" in OS.get_cmdline_user_args():
        page.status.text = "示例索引   ·   仅在同步或下载时联网。请从可信渠道获取索引摘要。"
        await process_frame
        await RenderingServer.frame_post_draw
        page.get_texture().get_image().save_png(main.projects.compiler.root.path_join(".build-local/Index%d.png"%root.size.x))
    page.toggle_catalog()
    while page.job.is_started():
        await process_frame
    var copy := folder.path_join("export.simpack")
    page.execute(["export",mid,"--output",copy])
    while page.job.is_started():
        await process_frame
    assert(FileAccess.get_sha256(copy)==FileAccess.get_sha256(main.projects.compiler.root.path_join("examples/cross40.simpack")))
    DirAccess.remove_absolute(copy)
    page.execute(["uninstall",mid])
    while page.job.is_started():
        await process_frame
    assert(page.installed.is_empty())
    DirAccess.remove_absolute(folder)
    page.hide()
    print("EXTENSIONS_PASS")
    quit()
