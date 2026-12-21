#include <simcore/UnicornBackend.hpp>
#include <iostream>
#include <stdexcept>

int main(int argc,char** argv) {
    if (argc!=3) return 2;
    sim::UnicornBackend cpu;
    for (int i : {1,2}) {
        cpu.load_firmware(argv[i]);
        for (int mv : {0,825,1650,2475,3300,-1}) {
            cpu.set_analog_input(3,mv);
            cpu.step_us(6000);
            auto s=cpu.peripheral_state();
            unsigned code=mv<0 ? 0 : (mv*4095+1650)/3300;
            if (s.adc_data!=code || s.adc_mv!=mv || !s.adc_count || (s.adc_status&2) ||
                s.timing.timers[0].compare[0]!=(code*1000+2047)/4095)
                throw std::runtime_error("ADC data/EOC or duty mismatch at "+std::to_string(mv));
            auto edges=cpu.pop_pin_events();
            if (mv==1650) {
                unsigned pulses=0;
                std::uint64_t rise=0;
                for (auto edge: edges) {
                    if (edge.pin!=0 || !edge.driven) continue;
                    if (edge.high) rise=edge.time_us;
                    else if (rise && edge.time_us-rise==500) ++pulses;
                }
                if (pulses<3) throw std::runtime_error("Missing half-duty pulses");
            }
        }
    }
    std::cout<<"ADC_PASS ELF BIN EOC 12-bit PWM disconnect\n";
}
