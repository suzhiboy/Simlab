#include <simcore/UnicornBackend.hpp>
#include <iostream>
#include <stdexcept>

static void require(bool ok, const char* message) {
    if (!ok) throw std::runtime_error(message);
}

int main(int argc, char** argv) {
    if (argc!=3) return 2;
    for (int i : {1,2}) {
        sim::UnicornBackend cpu;
        cpu.load_firmware(argv[i]);
        cpu.step_us(100);
        require(cpu.peripheral_state().logic[45]==1,"initial off");
        (void)cpu.pop_pin_events();
        for (unsigned pin : {0,1}) {
            const auto start = cpu.time_us();
            cpu.set_digital_input(pin,1);
            cpu.step_us(1000);
            auto state = cpu.peripheral_state();
            require(state.exti_entries==1 && state.exti1_entries==pin && !state.exti_pending,"WFI and hold");
            unsigned edges = 0;
            for (const auto& edge : cpu.pop_pin_events()) {
                if (edge.pin!=45 || edge.resolved!=2) continue;
                require(edge.driven && edge.high==bool(pin) && edge.time_us>=start &&
                        edge.time_us<start+50,"PC13 interrupt response");
                ++edges;
            }
            require(edges==1,"one edge per button");
            cpu.set_digital_input(pin,0);
            cpu.step_us(100);
            require(cpu.peripheral_state().exti1_entries==pin,"ignore release");
        }
        cpu.set_digital_input(0,1);
        cpu.set_digital_input(1,1);
        cpu.step_us(100);
        auto state = cpu.peripheral_state();
        require(state.exti_entries==2 && state.exti1_entries==2 && state.logic[45]==1,"both pending");
    }
    std::cout << "DUAL_PASS WFI PC13 ELF BIN\n";
}
