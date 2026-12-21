#include <simcore/UnicornBackend.hpp>
#include <iostream>
#include <stdexcept>
#include <string>

int main(int argc,char** argv) {
    if (argc!=3) return 2;
    for (int i : {1,2}) {
        sim::UnicornBackend cpu;
        cpu.load_firmware(argv[i]);
        cpu.step_us(200);
        auto received = [&] {
            auto data = cpu.pop_uart_tx();
            return std::string(data.begin(),data.end());
        };
        if (received()!="DMA READY\r\n") return 3;
        std::vector<std::uint8_t> expected;
        for (int mv : {0,825,1650,3300}) {
            cpu.set_analog_input(3,mv);
            cpu.push_uart_rx('s');
            cpu.step_us(100);
            const auto code = (mv*4095+1650)/3300;
            expected.push_back(code&255);
            expected.push_back(code>>8);
            auto state=cpu.peripheral_state();
            if (state.dma_remaining!=4-expected.size()/2 || state.uart_entries!=expected.size()/2 ||
                state.adc_status&2 || received()!=(mv==3300 ? "FULL\r\n" : "SAMPLE\r\n")) return 4;
        }
        cpu.push_uart_rx('c');
        cpu.push_uart_rx('s');
        cpu.step_us(200);
        auto state=cpu.peripheral_state();
        if (received()!="COPIED\r\nSAMPLE\r\n" || state.uart_entries!=6 || state.dma_remaining!=3) return 5;
        cpu.debug_pause();
        if (cpu.debug_read_memory(0x20000010,8)!=expected) return 6;
    }
    std::cout<<"IRQ_DMA_PASS USART1 ADC1 SRAM ELF BIN\n";
}
