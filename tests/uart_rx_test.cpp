#include <simcore/UnicornBackend.hpp>
#include <iostream>
#include <string>

int main(int argc, char** argv) {
    if (argc != 3) return 2;
    sim::UnicornBackend cpu;
    auto output = [&] {
        cpu.step_us(100);
        auto bytes = cpu.pop_uart_tx();
        return std::string(bytes.begin(), bytes.end());
    };
    for (int i : {1, 2}) {
        cpu.load_firmware(argv[i]);
        cpu.push_uart_rx('1');
        if (output() != "READY\r\n" || cpu.peripheral_state().dropped_rx != 1) return 3;
        for (auto b : std::string("1\r\n?")) cpu.push_uart_rx(b);
        if (output() != "LED ON\r\nLED ON\r\n" || cpu.peripheral_state().logic[45] != 0) return 4;
        cpu.push_uart_rx(0xff);
        cpu.push_uart_rx('0');
        if (output() != "ERR\r\nLED OFF\r\n" || cpu.peripheral_state().logic[45] != 1 ||
            cpu.peripheral_state().read_rx != 6) return 5;
        for (unsigned n = 0; n < 4097; ++n) cpu.push_uart_rx('\n');
        if (cpu.peripheral_state().dropped_rx != 2) return 6;
        cpu.load_firmware(argv[i]);
        if (output() != "READY\r\n" || cpu.peripheral_state().read_rx ||
            cpu.peripheral_state().dropped_rx) return 7;
    }
    std::cout << "UART_RX_PASS ELF BIN disabled query overflow restart\n";
}
