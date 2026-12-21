#include <simcore/UnicornBackend.hpp>
#include <algorithm>
#include <iostream>

int main(int argc, char** argv) {
    if (argc!=2) return 2;
    sim::UnicornBackend cpu;
    for (auto slice : {137u,1000u}) {
        cpu.load_firmware(argv[1]);
        cpu.set_analog_input(3,1650);
        for (unsigned i=1; i<=4; ++i) {
            for (unsigned left=i==1 ? 1000 : 999; left;) {
                auto dt=std::min(left,slice);
                cpu.step_us(dt);
                left-=dt;
            }
            if (cpu.peripheral_state().adc_count!=i-1) return 3;
            cpu.step_us(1);
            const auto s=cpu.peripheral_state();
            if (s.adc_count!=i || s.adc_data!=2048) return 4;
        }
        cpu.step_us(5000);
        if (cpu.peripheral_state().adc_count!=4) return 5;
    }
    std::cout<<"TRIGGER_PASS TIM3 1ms stop\n";
}
