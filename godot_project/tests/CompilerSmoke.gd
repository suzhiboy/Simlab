extends SceneTree

var main
var debug
var compiler
var failed := false

func _initialize() -> void:
    run.call_deferred()

func check(ok: bool, label: String) -> void:
    if not ok:
        failed = true
        push_error("Build: "+label+" "+compiler.error.left(500))

func wait_for(test: Callable, label: String) -> void:
    var until := Time.get_ticks_msec()+6500
    while not test.call() and Time.get_ticks_msec()<until:
        await process_frame
    check(test.call(),label)

func key(code: Key) -> void:
    var event := InputEventKey.new()
    event.keycode = code
    event.pressed = true
    debug.window_input.emit(event)

func run() -> void:
    main = load("res://Main.tscn").instantiate()
    root.add_child(main)
    current_scene = main
    await process_frame
    var files = main.projects
    compiler = files.compiler
    debug = main.debugger
    var original: String = main.fw_path
    var source: String = files.folder+"/固件测试.c"
    check(main.mcu.write_atomic(source,"int invalid = ;".to_utf8_buffer()),"source")
    if OS.get_name()=="Windows":
        var previous_root: String = compiler.root
        compiler.root = ProjectSettings.globalize_path(files.folder)
        DirAccess.make_dir_recursive_absolute(compiler.root+"/tools")
        var script := """
import pathlib, subprocess, sys, time
child = subprocess.Popen([sys.executable, '-I', '-c', 'import time; time.sleep(15)'])
pathlib.Path(sys.argv[1]+'.pid').write_text(str(child.pid))
time.sleep(15)
"""
        check(main.mcu.write_atomic(compiler.root+"/tools/compile_lab.py",script.to_utf8_buffer()),"timeout fixture")
        compiler.timeout_ms = 1500
        compiler.start(source,false,true)
        var frames := Engine.get_process_frames()
        await wait_for(func(): return not compiler.job.is_started(),"timeout")
        var pid := FileAccess.get_file_as_string(source+".pid").to_int()
        check(compiler.error.contains("超时") and pid>0 and Engine.get_process_frames()>frames+2,"responsive timeout")
        if pid>0:
            await wait_for(func(): return not OS.is_process_running(pid),"job cleanup")
        check(not main.ui.build_run_button.disabled and main.fw_path==original and not main.active,"timeout preserved image")
        compiler.root = previous_root
        compiler.timeout_ms = 90000
    files.action = "build"
    files._chosen(source)
    await wait_for(func(): return not compiler.job.is_started(),"error handling")
    check(compiler.error.contains("error") and main.fw_path==original and not main.active,"invalid C preserved image")
    compiler.report.hide()
    check(main.mcu.write_atomic(source,FileAccess.get_file_as_bytes("res://firmware/source/blink_uart.c")),"valid C")
    files._chosen(source)
    await wait_for(func(): return not compiler.job.is_started(),"build")
    check(compiler.error.is_empty() and main.fw_path.ends_with("固件测试.elf") and debug._sources.has("固件测试.c") and not main.active,"single file")
    if failed:
        quit(1)
        return
    main._start()
    await wait_for(func(): return main.blink and main.uart_ok,"compiled image")
    main._stop()
    var runtime := """
volatile unsigned period_ms = 250;
volatile unsigned samples[4];
void SimLab_BeforeInit(void) {
    period_ms = 42;
    for (unsigned i=0;i<4;i++) samples[i]=42;
}
void SysTick_Handler(void) {
    samples[0]++;
    *(volatile unsigned *)0x4001100c ^= 8192;
}
int main(void) {
    if (period_ms!=250 || samples[0] || samples[1] || samples[2] || samples[3]) for (;;) {}
    period_ms=1;
    *(volatile unsigned *)0x40021018=16;
    *(volatile unsigned *)0x40011004=2<<20;
    *(volatile unsigned *)0xe000e014=79999;
    *(volatile unsigned *)0xe000e010=7;
    for (;;) __asm__("wfi");
}
"""
    check(main.mcu.write_atomic(source,runtime.to_utf8_buffer()),"runtime source")
    compiler.start(source)
    await wait_for(func(): return not compiler.job.is_started(),"runtime build")
    check(compiler.error.is_empty(),"runtime image")
    if failed:
        quit(1)
        return
    for suffix in [".elf",".bin",".elf"]:
        main._picked(compiler.image.get_basename()+suffix)
        main._start()
        await wait_for(func(): return main.blink,"initialized and ticking "+suffix)
        main._stop()
    main._open_debugger()
    for i in debug._source.get_line_count():
        if debug._source.get_line(i).strip_edges() in ["period_ms=1;","samples[0]++;"]:
            debug._toggle_line(i)
    check(debug._breakpoints.size()==2,"main and SysTick mappings")
    for step in 3:
        key(KEY_F5)
        await wait_for(func(): return main.debug_paused and not debug._waiting,"runtime breakpoint")
        if step:
            check(debug._breakpoints.has(debug._pc),"runtime stop")
    main._stop()
    debug._detach()
    debug.hide()
    files.request("hal")
    await wait_for(func(): return not compiler.job.is_started(),"HAL build")
    check(compiler.error.is_empty() and main.fw_path.ends_with("hal_blink.elf") and not main.active,"HAL load")
    check(debug._sources.has("driver/stm32f1xx_hal_gpio.c") and debug._shown_file=="hal_blink.c","HAL sources")
    if failed:
        quit(1)
        return
    var saved: String = files.folder+"/hal.simlab"
    check(files.save(saved) and files.open_path(saved),"save new image")
    main._open_debugger()
    for i in debug._source.get_line_count():
        if debug._source.get_line(i).strip_edges()=="blink_count++;":
            debug._source.set_caret_line(i)
            key(KEY_F9)
            break
    check(debug._breakpoints.size()==1,"HAL breakpoint")
    key(KEY_F5)
    await wait_for(func(): return main.debug_paused and not debug._waiting,"entry")
    key(KEY_F5)
    await wait_for(func(): return main.debug_paused and debug._breakpoints.has(debug._pc),"handler")
    check(main.driven and not main.high and main.session.get_peripherals().get("ACTIVE_VECTOR")==15,"HAL toggle")
    await wait_for(func(): return debug._watch_items.has(0) and debug._watch_items[0].get_text(2)=="0","watch 0")
    if main.ui.lab.board and "--screens" in OS.get_cmdline_user_args():
        await RenderingServer.frame_post_draw
        debug.get_texture().get_image().save_png(ProjectSettings.globalize_path("res://../.build-local/hal.png"))
    key(KEY_F11)
    await wait_for(func(): return main.debug_paused and not debug._waiting,"step")
    key(KEY_F5)
    await wait_for(func(): return main.high and main.debug_paused,"second toggle")
    check(debug._breakpoints.has(debug._pc),"repeat breakpoint")
    await wait_for(func(): return debug._watch_items[0].get_text(2)=="1","watch 1")
    main._stop()
    var bundle: String = files.folder+"/compiled.simlabpack"
    check(files.export_package(bundle) and files.import_package(bundle) and not main.active,"compiled package")
    check(debug._sources.has("driver/stm32f1xx_hal_gpio.c") and debug._breakpoints.size()==1,"packaged HAL source and breakpoint")
    if not failed:
        await rebuild(files)
    if not failed:
        print("COMPILER_PASS C failure HAL GPIO SysTick PC13 F9 F11 F5")
    quit(int(failed))

func measure(interval: int) -> void:
    main._start()
    await wait_for(func(): return main.ui.analyzer.traces[45].count>=5,"PC13 edges")
    var trace = main.ui.analyzer.traces[45]
    var end: int = trace.count-1
    if end>=4:
        check(abs(trace.times[end]-trace.times[end-1]-interval)<=1,"toggle interval")
        check(abs(trace.times[end]-trace.times[end-2]-2*interval)<=1,"full period")
    main._stop()

func rebuild(files) -> void:
    var dir: String = files.store.absolute(files.folder+"/中文 工程")
    for name in ["blink.simfw","main.c","include/led.h","drivers/led.c"]:
        var dst: String = dir.path_join(name)
        DirAccess.make_dir_recursive_absolute(dst.get_base_dir())
        check(main.mcu.write_atomic(dst,FileAccess.get_file_as_bytes(compiler.root.path_join("examples/pc13/"+name))),name)
    var target := dir+"/blink.simfw"
    check(files.open_path("res://examples/PC13.simlab"),"PC13")
    files.action = "target"
    files._chosen(target)
    await wait_for(func(): return not compiler.job.is_started(),"initial build")
    check(files.target==target and debug._sources.has("drivers/led.c"),"project association")
    if failed:
        return
    await measure(250000)
    main._open_debugger()
    debug._choose_source(1)
    for i in debug._source.get_line_count():
        if debug._source.get_line(i).contains("GPIOC_ODR ^="):
            debug._toggle_line(i)
    check(debug._breakpoints.size()==1,"driver breakpoint")
    debug._detach()
    debug.hide()
    var saved := dir+"/test.simlab"
    check(files.save(saved) and files.open_path(saved) and files.target==target,"reopen source link")
    var header := dir+"/include/led.h"
    var text := FileAccess.get_file_as_string(header).replace("250u","100u")
    check(main.mcu.write_atomic(header,text.to_utf8_buffer()),"edit")
    files.request("build")
    await wait_for(func(): return not compiler.job.is_started(),"rebuild")
    check(debug._breakpoints.size()==1 and not compiler.error,"rebind")
    main._open_debugger()
    for step in 2:
        key(KEY_F5)
        await wait_for(func(): return main.debug_paused and not debug._waiting,"driver pause")
    check(debug._breakpoints.has(debug._pc) and debug._shown_file=="drivers/led.c","driver hit")
    main._stop()
    debug._detach()
    debug.hide()
    debug._replace_breakpoints(PackedInt64Array())
    var previous: String = main.fw_path
    check(main.mcu.write_atomic(header,"bad C;".to_utf8_buffer()),"break header")
    files.request("build")
    await wait_for(func(): return not compiler.job.is_started(),"invalid header")
    check(compiler.error.contains("led.h") and main.fw_path==previous,"keep working image")
    compiler.report.hide()
    await measure(100000)
    files.request("rebuild")
    check(files.file_list.text.contains("include/led.h"),"preview")
    files.preview.hide()
    var bundle := dir+"/source.simlabpack"
    check(files.export_package(bundle,true) and files.import_package(bundle),"rebuild package "+files.store.error)
    check(files.target.ends_with("workspace/project.simfw") and not main.active,"isolated workspace")
    if failed:
        return
    files.request("build")
    await wait_for(func(): return not compiler.job.is_started(),"import rebuild")
    check(not compiler.error and main.fw_path!=previous and debug._sources["include/led.h"]==text,"detached snapshots")
    main._open_debugger()
    debug._choose_source(1)
    for i in debug._source.get_line_count():
        if debug._source.get_line(i).contains("GPIOC_ODR ^="):
            debug._toggle_line(i)
    debug._detach()
    debug.hide()
    var driver: String = files.target.get_base_dir()+"/drivers/led.c"
    var changed := FileAccess.get_file_as_string(driver).replace(" ^= "," |= ")
    check(main.mcu.write_atomic(driver,changed.to_utf8_buffer()),"modify driver")
    files.request("build")
    await wait_for(func(): return not compiler.job.is_started(),"driver rebuild")
    check(not compiler.error and debug._breakpoints.is_empty() and compiler.details.text.contains("drivers/led.c:"),"stale line pending")
    compiler.report.hide()
    check(files.export_package(bundle) and files.import_package(bundle) and not files.target,"runtime package")
    var original: String = main.fw_path
    compiler.start(compiler.root.path_join("examples/pc13/blink.simfw"))
    files.blank()
    var blank_image: String = main.fw_path
    await wait_for(func(): return not compiler.job.is_started(),"switch while building")
    check(not compiler.error and blank_image!=original and main.fw_path==blank_image and not files.target,"ignore late result")
    compiler.report.hide()
    if not failed:
        print("REBUILD_PASS PC13=250000,100000 driver F9 error import")
