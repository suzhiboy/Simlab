extends SceneTree

const HEADER := "#define R(a) (*(volatile unsigned *)(a))\n"
const PROGRAM := """
int main(void) {
    R(0x40012400);
    *(volatile unsigned short *)0x40005404 = 0x1234;
    *(volatile unsigned char *)0x40013001 = 0xab;
    R(0x4002100c) = 0x1200;
    R(0x40021010) = 1<<21;
    R(0x40012400); R(0x40005400); R(0x40013000);
    R(0x4002100c) = R(0x40021010) = 0;
    R(0x40021018) = 0x1200;
    R(0x4002101c) = 1<<21;
    R(0x40012414); R(0x40005408); R(0x40013010);
    R(0x40021018) = 0;
    for (;;) R(0x40013000);
}
"""

func _initialize() -> void:
    run.call_deferred()

func run() -> void:
    var main = load("res://Main.tscn").instantiate()
    root.add_child(main)
    await process_frame
    var files = main.projects
    var path: String = files.folder+"/incident.c"
    var programs := [PROGRAM.replace("for (;;) R(0x40013000)", "for (;;) __asm__(\"wfi\")"),
        PROGRAM.replace("*(volatile unsigned char *)0x40013001 = 0xab;",""),
        "int main(void){R(0x40021018)=512; R(0x40012400); for (;;) __asm__(\"wfi\");}"]
    for n in 3:
        var written: bool = main.mcu.write_atomic(path,(HEADER+programs[n]).to_utf8_buffer())
        assert(written)
        files.compiler.start(path)
        while files.compiler.job.is_started():
            await process_frame
        assert(not files.compiler.error)
        main._start()
        while not main.booted:
            await process_frame
        await create_timer(0.12).timeout
        main._sample()
        var rows: Array = main.ui.registers.incidents
        if n==2:
            assert(rows.is_empty() and main.ui.registers.RCC_APB2ENR==512)
        else:
            assert(rows.size()==9)
            for i in 9:
                assert(rows[i].device==["ADC1","I2C1","SPI1"][i/3])
                assert(rows[i].cause==["clock","reset","unsupported"][i%3])
                assert(rows[i].pc>=0x08000000 and rows[i].time_us>=0)
            assert(not rows[0].write and rows[0].width==4 and rows[0].value==0)
            assert(rows[3].write and rows[3].width==2 and rows[3].value==0x1234)
            if n==0:
                assert(rows[6].address==0x40013001 and rows[6].value==0xab and rows[6].count==1)
                assert(main.session.get_peripherals().incidents==rows)
            else:
                assert(rows[6].count>100)
            main.ui.show_incidents()
            assert(main.ui.access_log.text.contains("复位中") and main.ui.access_log.text.contains("0x00001234"))
            if n==0:
                main._stop()
                main.ui.access_log.set_caret_line(2)
                main.ui.incidents.custom_action.emit("source")
                var mapping: Dictionary = main.debugger._row_at(rows[1].pc)
                assert(main.debugger.visible and main.debugger._source.get_caret_line()==mapping.get("line",0)-1)
                main.debugger._detach()
            main.ui.incidents.hide()
        main._stop()
    print("INCIDENT_PASS ADC1 I2C1 SPI1 clock reset unsupported widths repeat WFI restart")
    quit()
