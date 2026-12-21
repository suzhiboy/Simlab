#include <simcore/UnicornBackend.hpp>
#include "../core/src/Timing.hpp"
#include <stdexcept>
#include <iostream>

static void require(bool ok) {
    if (!ok) throw std::runtime_error("EXTI2-4 regression");
}

int main(int argc,char** argv) {
    sim::timing::Timing irq;
    irq.write(sim::timing::nvic,0x700,~0u);
    irq.write(sim::timing::nvic+0x308,0x102030,~0u);
    irq.exti_imr=irq.exti_rising=28;
    for (unsigned i=2;i<=4;++i) {
        irq.sample_exti(0,i);
        irq.sample_exti(1,i);
    }
    require(irq.candidate()==26 && irq.exti_pending==28);
    irq.write(sim::timing::exti+20,16,~0u);
    require(irq.exti_pending==12);
    for (int i=1;i<argc;++i) {
        sim::UnicornBackend cpu;
        cpu.load_firmware(argv[i]);
        cpu.step_us(100);
        for (unsigned key=0;key<3;++key) {
            cpu.set_digital_input(key+2,1);
            cpu.step_us(500);
            auto state=cpu.peripheral_state();
            require(state.extra_exti[key]==1 && !state.exti_pending && state.logic[45]==(key==1));
            cpu.set_digital_input(key+2,0);
            cpu.step_us(100);
            require(cpu.peripheral_state().extra_exti[key]==1);
        }
    }
    std::cout<<"MULTI_EXTI_PASS priority WFI hold release W1C";
}
