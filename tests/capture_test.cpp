#include <simcore/UnicornBackend.hpp>
#include "../core/src/Timing.hpp"
#include <iostream>
#include <stdexcept>

static void verify(bool ok) {
    static unsigned test=0;
    ++test;
    if (!ok) throw std::runtime_error("capture regression "+std::to_string(test));
}
int main(int argc,char** argv) {
    sim::timing::Timer t;
    t.cr=t.ccer=t.ccmr[0]=1;
    t.capture(0);
    t.cnt=65530;
    t.capture(1);
    verify(t.ccr[0]==65530 && t.sr==2);
    t.capture(0);
    t.cnt=5;
    t.capture(1);
    verify(t.ccr[0]==5 && t.sr==514);
    t.write(0x10,2,65535);
    verify(t.sr==2);
    t.write(0x10,0,65535);
    t.ccer=3;
    t.capture(0);
    verify(t.sr==2);
    for (int i=1;i<argc;++i) {
        sim::UnicornBackend cpu;
        cpu.load_firmware(argv[i]);
        cpu.step_us(3100);
        verify(cpu.peripheral_state().timing.timers[1].entries==0);
        std::array<std::uint64_t,48> nets{};
        nets[0]=64;
        nets[6]=1;
        cpu.set_gpio_nets(nets);
        cpu.step_us(70050);
        auto timer=cpu.peripheral_state().timing.timers[1];
        verify(timer.entries==70 && !(timer.sr&514));
        cpu.debug_pause();
        cpu.step_us(5000);
        verify(cpu.peripheral_state().timing.timers[1].cnt==timer.cnt);
        cpu.debug_continue();
        cpu.step_us(1000);
        verify(cpu.peripheral_state().timing.timers[1].entries==71);
        cpu.set_gpio_nets({});
        cpu.step_us(5000);
        verify(cpu.peripheral_state().timing.timers[1].entries==71);
        auto bytes=cpu.pop_uart_tx();
        verify(std::string(bytes.begin(),bytes.end()).find("1000 us")!=std::string::npos);
    }
    std::cout<<"CAPTURE_PASS wrap disconnect pause flags ELF BIN\n";
}
