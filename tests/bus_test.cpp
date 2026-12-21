#include <simcore/UnicornBackend.hpp>
#include <algorithm>
#include <iostream>
#include <string>

int main(int argc,char** argv) {
    if (argc!=3) return 2;
    sim::UnicornBackend cpu;
    auto read = [&] {
        cpu.step_us(25000);
        auto tx = cpu.pop_uart_tx();
        return std::string(tx.begin(),tx.end());
    };
    for (int i : {1,2}) {
        cpu.load_firmware(argv[i]);
        if (read()!="I2C ERROR\r\n" || cpu.bus_state().rows[0].kind!=4) return 3;
        const auto nack = cpu.bus_state().rows[0];
        if (nack.first_pc < 0x08000000 || nack.first_pc >= 0x08010000 || nack.end!=nack.start) return 9;
        cpu.configure_devices(true,true,25,60);
        cpu.push_uart_rx('r');
        if (read()!="T=25C H=60%\r\n") return 4;
        for (const auto& device : cpu.peripheral_state().incidents)
            for (const auto& event : device)
                if (event.count) return 8;
        auto first=cpu.bus_state();
        if (!first.display_on || std::count(first.pixels.begin(),first.pixels.end(),0)==1024) return 5;
        cpu.configure_devices(true,true,-8,100);
        cpu.push_uart_rx('r');
        if (read()!="T=-08C H=100%\r\n" || cpu.bus_state().pixels==first.pixels) return 6;
        cpu.load_firmware(argv[i]);
        cpu.configure_devices(true,false,0,0);
        if (read()!="T=00C H=00%\r\n" || cpu.bus_state().display_on) return 7;
    }
    std::cout<<"BUS_PASS SHT31 OLED CRC NACK IRQ ELF BIN\n";
}
