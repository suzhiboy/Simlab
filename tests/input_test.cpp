#include <simcore/UnicornBackend.hpp>
#include <iostream>
#include <stdexcept>
using sim::UnicornBackend;
int main(int argc, char** argv) {
    if (argc != 3) return 2;
    UnicornBackend cpu;
    for (int i=1;i<=2;++i) {
        cpu.load_firmware(argv[i]);
        cpu.step_us(2100);
        auto expect = [&](unsigned pin,int value) {
            if (cpu.peripheral_state().logic[pin]!=value)
                throw std::runtime_error("GPIO mismatch at "+std::to_string(pin));
        };
        expect(0,1); expect(2,0); expect(3,-1); expect(45,1);
        cpu.set_digital_input(3,8); expect(3,1);
        cpu.set_digital_input(3,4); expect(3,0);
        cpu.set_digital_input(3,3); expect(3,-2);
        cpu.set_digital_input(3,0); expect(3,-1);
        cpu.set_digital_input(45,1); expect(45,-2);
        cpu.set_digital_input(45,0);
        std::array<std::uint64_t,48> nets{};
        nets[3]=1ull<<45;
        nets[45]=1ull<<3;
        cpu.set_gpio_nets(nets);
        cpu.enable_logic_trace();
        (void)cpu.pop_pin_events();
        expect(3,1);
        cpu.set_digital_input(3,1);
        expect(45,-2); expect(3,-2);
        auto conflict=cpu.pop_pin_events();
        if (conflict.size()!=2 || conflict[0].pin!=3 || conflict[1].pin!=45 ||
            conflict[0].resolved!=-2 || conflict[1].resolved!=-2)
            throw std::runtime_error("Missing network conflict");
        cpu.set_digital_input(3,0);
        cpu.set_gpio_nets({});
        expect(3,-1);
        cpu.set_pin_input(0,0); cpu.step_us(1200); expect(45,0);
        (void)cpu.pop_pin_events();
        cpu.set_digital_input(0,0,8);
        cpu.step_us(2500); expect(0,0);
        cpu.debug_pause(); cpu.step_us(20000); expect(0,0);
        cpu.debug_continue(); cpu.step_us(8000); expect(0,1); expect(45,1);
        unsigned n=0;
        for (auto edge : cpu.pop_pin_events()) {
            if (edge.pin!=0 || edge.resolved==2) continue;
            if (edge.time_us!=3300+n*2000 || edge.resolved!=int(1-n%2))
                throw std::runtime_error("Incorrect virtual contact edge");
            ++n;
        }
        if (n!=5) throw std::runtime_error("Missing contact edges");
    }
    std::cout<<"INPUT_CORE_PASS"<<std::endl;
}
