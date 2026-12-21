#include <simcore/UnicornBackend.hpp>
#include <iostream>
#include <stdexcept>
#include <string>

static void require(bool ok, const char* message) {
    if (!ok) throw std::runtime_error(message);
}

int main(int argc, char** argv) {
    if (argc != 3) return 2;
    try {
        sim::UnicornBackend cpu;
        for (int i = 1; i <= 2; ++i) {
            cpu.load_firmware(argv[i]);
            require(!cpu.peripheral_state().first_uart.width, "incident leaked across images");
            cpu.step_us(100);
            const auto state = cpu.peripheral_state();
            const auto& first = state.first_uart;
            require(first.width == 4 && first.write && first.address == 0x40013804 &&
                    first.value == '?' && first.cr1 == 0x2000, "wrong initial write");
            const auto bytes = cpu.pop_uart_tx();
            require(state.sent_tx == 4 && state.dropped_tx == 1 && state.usart1_cr1 == 0x2008 &&
                    std::string(bytes.begin(), bytes.end()) == "OK\r\n", "recovery failed");
            cpu.load_firmware(argv[i]);
            cpu.debug_set_breakpoints({first.pc});
            cpu.step_us(100);
            const auto stop = cpu.debug_snapshot();
            require(stop.reason == "breakpoint" && stop.time_us == first.time_us &&
                    !cpu.peripheral_state().first_uart.width, "replay did not stop before write");
            cpu.debug_step_instruction();
            const auto after = cpu.peripheral_state();
            require(after.dropped_tx == 1 && after.first_uart.pc == first.pc && !after.sent_tx,
                    "single step did not reproduce failure");
            cpu.debug_continue();
            cpu.step_us(100);
            require(cpu.peripheral_state().sent_tx == 4, "failed to resume");
            std::cout << "PASS UART incident pc=0x" << std::hex << first.pc << std::dec
                      << " lost=1 sent=4 replay=ok\n";
        }
    } catch (const std::exception& error) {
        std::cerr << error.what() << '\n';
        return 1;
    }
}
