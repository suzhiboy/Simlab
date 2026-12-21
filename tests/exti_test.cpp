#include <simcore/UnicornBackend.hpp>
#include "../core/src/Timing.hpp"
#include <iostream>
#include <stdexcept>

static void require(bool value, const char *label) {
    if (!value) throw std::runtime_error(label);
}

int main(int argc, char** argv) {
    if (argc!=3) return 2;
    using namespace sim::timing;
    Timing irq;
    irq.write(exti+8,1,~0u);
    irq.sample_exti(0);
    irq.sample_exti(1);
    require(!irq.exti_pending,"masked edge");
    irq.write(exti,1,~0u);
    irq.sample_exti(0);
    require(!irq.exti_pending,"wrong edge");
    irq.sample_exti(1);
    require(irq.exti_pending && !irq.candidate(),"disabled NVIC");
    irq.write(nvic,exti0_irq,~0u);
    require(irq.candidate()==22,"unmask");
    irq.enter(22);
    require(irq.read(nvic+0x200)==exti0_irq,"active");
    irq.write(exti+20,1,~0u);
    require(!irq.exti_pending,"W1C");

    Timing pair;
    pair.write(exti+12,3,~0u);
    pair.write(exti,1,~0u);
    pair.sample_exti(1,1);
    pair.sample_exti(0,1);
    require(!pair.exti_pending,"EXTI1 masked");
    pair.write(exti,3,~0u);
    pair.sample_exti(1,1);
    require(!pair.exti_pending,"EXTI1 wrong edge");
    pair.sample_exti(0,1);
    pair.sample_exti(1);
    pair.sample_exti(0);
    require(pair.exti_pending==3 && !pair.candidate(),"independent pending");
    pair.write(nvic,exti0_irq|exti1_irq,~0u);
    require(pair.candidate()==22,"tie by vector");
    pair.write(nvic+0x304,0x00a00000,~0u);
    require(pair.candidate()==23,"EXTI1 priority");
    pair.enter(23);
    pair.write(exti+20,2,~0u);
    require(pair.exti_pending==1 && pair.read(nvic+0x200)==exti1_irq && !pair.candidate(),"W1C preserves EXTI0");
    pair.active = 0;
    require(pair.candidate()==22,"tail service");
    pair.write(exti+8,2,~0u);
    pair.sample_exti(1,1);
    require(pair.exti_pending==3,"EXTI1 rising");

    for (int i : {1,2}) {
        sim::UnicornBackend cpu;
        auto start = [&] {
            cpu.load_firmware(argv[i]);
            cpu.step_us(100);
            require(cpu.peripheral_state().logic[45]==1,"initial off");
        };
        start();
        cpu.set_digital_input(0,1);
        cpu.step_us(50000);
        auto state = cpu.peripheral_state();
        require(state.exti_entries==1 && !state.exti_pending && !state.logic[45],"WFI and hold");
        cpu.set_digital_input(0,0);
        cpu.step_us(1000);
        require(cpu.peripheral_state().exti_entries==1,"release");
        cpu.set_digital_input(0,1,10);
        cpu.step_us(15000);
        require(cpu.peripheral_state().exti_entries==4,"unfiltered bounce");
        start();
        cpu.set_digital_input(1,1);
        cpu.set_digital_input(0,1,10);
        cpu.step_us(25000);
        state = cpu.peripheral_state();
        require(state.exti_entries==1 && state.timing.systick_entries==1,"filtered bounce");
        cpu.set_digital_input(0,0);
        cpu.set_digital_input(0,1);
        cpu.step_us(100);
        require(cpu.peripheral_state().exti_entries==2,"rearm");
    }
    std::cout << "EXTI_PASS rising falling mask WFI debounce ELF BIN\n";
}
