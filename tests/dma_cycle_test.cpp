#include <simcore/UnicornBackend.hpp>
#include <algorithm>
#include <iostream>

int main(int argc,char** argv) {
    if (argc!=2) return 2;
    sim::UnicornBackend cpu;
    cpu.load_firmware(argv[1]);
    cpu.step_us(10);
    for (unsigned n=1; n<=160; ++n) {
        cpu.set_analog_input(3,n<=64 ? 0 : 3300);
        cpu.step_us(1000);
        auto s=cpu.peripheral_state();
        if (s.adc_count!=n || s.dma_remaining!=64-n%64) return 3;
        if (s.dma_valid!=std::min(n,64u) || s.dma_half_entries!=std::min((n+32)/64,2u) ||
            s.dma_full_entries!=std::min(n/64,2u) || s.dma_entries!=std::min(n/32,4u)) return 10;
        cpu.debug_pause();
        const auto events=cpu.debug_read_memory(0x20000100,20);
        if (events.size()!=20 || events[0]!=std::min(n/32,4u)) return 4;
        if (n==96) {
            const auto bytes=cpu.debug_read_memory(0x20000000,128);
            if (bytes.size()!=128) return 5;
            for (unsigned i=0; i<128; ++i)
                if (bytes[i]!=(i<64 ? (i%2 ? 15 : 255) : 0)) return 6;
            cpu.step_us(3000);
            if (cpu.peripheral_state().adc_count!=96) return 7;
        }
        if (n<160 && (s.dma_flags || (s.timing.pending & (1<<11)))) return 8;
        if (n==160 && (events[4]!=5 || events[8]!=3 || events[12]!=5 || events[16]!=3 ||
            s.dma_flags!=5 || !(s.timing.pending & (1<<11)) || (s.timing.iser & (1<<11)))) return 9;
        cpu.debug_continue();
    }
    std::cout<<"DMA_CYCLE_PASS HT32 TC64 HT96 TC128 masked160 wrap pause WFI\n";
}
