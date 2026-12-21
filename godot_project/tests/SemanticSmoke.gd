extends SceneTree

func _initialize() -> void:
    run.call_deferred()

func query(panel, text: String, word: String) -> void:
    var code: CodeEdit = panel.editor
    code.cancel_code_completion()
    code.text = text
    code.set_caret_line(code.get_line_count()-1)
    code.set_caret_column(code.get_line(code.get_caret_line()).length())
    code.grab_focus()
    if text.ends_with(".") or text.ends_with("->"):
        code.set_caret_column(code.get_caret_column()-1)
        var last := text.right(1)
        code.text = text.left(-1)
        code.set_caret_line(code.get_line_count()-1)
        code.set_caret_column(code.get_line(code.get_caret_line()).length())
        code.insert_text_at_caret(last)
        await create_timer(0.25).timeout
    else:
        panel._complete(true)
    var deadline := Time.get_ticks_msec()+7000
    while panel.semantic.busy() and Time.get_ticks_msec()<deadline:
        await process_frame
    await process_frame
    var names := code.get_code_completion_options().map(func(option): return option.insert_text)
    if not names.has(word) or panel.semantic.busy():
        print("query failed ",word," ",panel.status.text," ",names.slice(0,10))
        quit(2)
        return

func run() -> void:
    var main = load("res://Main.tscn").instantiate()
    root.add_child(main)
    await process_frame
    var files = main.projects
    files.create_from_wizard(0,"Multi")
    var panel = main.ui.code_editor
    panel.open()
    await process_frame
    assert(not panel.semantic_button.button_pressed)
    var root_dir: String = files.compiler.root
    files.compiler.root = "missing-clangd"
    panel.semantic_button.button_pressed = true
    assert(not panel.semantic_button.button_pressed and panel.status.text.contains("未找到"))
    files.compiler.root = root_dir
    assert(panel.completion.suggest("","led_",true).has("led_toggle"))
    panel.compile_and_run(false)
    while files.compiler.job.is_started():
        await process_frame
    assert(not files.compiler.error)
    files.compiler.report.hide()
    await process_frame
    panel.semantic_button.button_pressed = true
    if panel.semantic_button.button_pressed:
        var code: CodeEdit = panel.editor
        code.text = "int sensor = 3;\nint value = ;"
        panel._hover_at(Vector2i(6,0))
        await create_timer(1.2).timeout
        assert(panel.live.visible and "2 行" in panel.live.text and "sensor" in panel.hover.text)
        panel.live.pressed.emit()
        assert(code.get_caret_line()==1)
        if "--screens" in OS.get_cmdline_user_args():
            await RenderingServer.frame_post_draw
            root.get_texture().get_image().save_png(root_dir.path_join(".build-local/Inspect.png"))
        code.text = "int sensor = 3;"
        panel._hover_at(Vector2i(6,0))
        await create_timer(1.0).timeout
        assert(not panel.live.visible and "sensor" in panel.hover.text and panel.hover.visible)
        code.text = "int stale = ;"
        panel._hover_at(Vector2i(6,0))
        panel.wait_until = 0
        panel._inspect()
        assert(panel.semantic.busy())
        code.text = "int fresh = 1;"
        await create_timer(0.9).timeout
        assert(not panel.live.visible and not panel.hover.visible)
        var dock = main.ui.dock
        code.text = "int broken = ;"
        panel.compile_and_run(false)
        while files.compiler.job.is_started():
            await process_frame
        assert(files.compiler.error and dock.problems.item_count>0)
        var count: int = dock.build_rows.size()
        code.text = "/* 中文 */ int x = ;\nint y = ;"
        await create_timer(1.2).timeout
        assert(dock.problems.item_count>=count+2)
        var live: Dictionary = dock.problems.get_item_metadata(count)
        assert(live.version==panel.revision and live.file==panel.path and live.severity==0)
        assert(live.clangd_version>0 and dock.problems.get_item_metadata(0).version==panel.saved_hash)
        assert("最近构建" in dock.problems.get_item_text(0))
        assert("实时" in dock.problems.get_item_text(count))
        dock.jump_to_issue(count)
        assert(code.get_caret_line()==0 and code.get_caret_column()==code.get_line(0).find(";"))
        dock.next_issue(false)
        assert(code.get_caret_line()==1)
        if "--screens" in OS.get_cmdline_user_args():
            await RenderingServer.frame_post_draw
            root.get_texture().get_image().save_png(root_dir.path_join(".build-local/Issues.png"))
        code.text = "int stale = ;"
        panel.wait_until = 0
        panel._inspect()
        var stale: int = panel.revision
        panel._choose_file(1)
        dock.set_live(panel.path,stale,[{}])
        await create_timer(0.8).timeout
        assert(dock.build_rows.size()==count and dock.live_rows.all(func(item): return item.file==panel.path))
        panel._choose_file(0)
        await create_timer(1.0).timeout
        assert(dock.problems.item_count>count)
        panel.semantic_button.button_pressed = false
        assert(dock.problems.item_count==count and dock.output.text.contains("error"))
        panel.semantic_button.button_pressed = true
        dock.select_page(-1)
        print("LIVE_ISSUES_PASS")
        print("INSPECT_PASS")
        var header: String = files.target.get_base_dir().path_join("include/led.h")
        var contents := FileAccess.get_file_as_string(header)
        assert(main.mcu.write_atomic(header,(contents+"\n#define SENSOR_TICK_COUNT 4\n").to_utf8_buffer()))
        await query(panel,"#include \"led.h\"\nint n = SENSOR_TICK_","SENSOR_TICK_COUNT")
        await query(panel,"void demo(void){ int t = TICKS_P","TICKS_PER_MS")
        await query(panel,"#include \"led.h\"\nvoid demo(void){ led_t","led_toggle")
        await query(panel,"typedef struct { int speed; } Motor;\nvoid f(Motor *m){ m->sp","speed")
        await query(panel,"typedef struct { int speed; } Motor;\nvoid f(Motor *m){ m->","speed")
        var base: String = files.compiler.root.path_join("examples/hal_gpio")
        if FileAccess.file_exists(files.compiler.root.path_join(".build-local/hal-sdk/hal/Inc/stm32f1xx_hal_gpio.h")):
            files.blank()
            files.target = base.path_join("hal.simfw")
            files.check_changes()
            panel.open()
            await process_frame
            await query(panel,"#include \"stm32f1xx_hal.h\"\n\nvoid setup(void) {\n    GPIO_InitTypeDef pin;\n    pin.","Mode")
            if "--screens" in OS.get_cmdline_user_args():
                await RenderingServer.frame_post_draw
                root.get_texture().get_image().save_png(files.compiler.root.path_join(".build-local/semantic.png"))
            var choices: Array = panel.editor.get_code_completion_options()
            var selected := choices.map(func(item): return item.insert_text).find("Mode")
            panel.editor.set_code_completion_selected_index(selected)
            panel.editor.confirm_code_completion()
            assert(panel.editor.text.ends_with("pin.Mode"))
            print("HAL_COMPLETION_PASS")
        assert(panel.semantic_button.button_pressed)
        panel._complete(true)
        panel.semantic_button.button_pressed = false
        assert(not panel.semantic.busy())
        print("CLANGD_PASS")
    else:
        print("CLANGD_UNAVAILABLE offline fallback")
    files.blank()
    assert(not panel.semantic.busy())
    print("SEMANTIC_PASS")
    quit()
