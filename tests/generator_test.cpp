#include <simcore/UnicornBackend.hpp>
#include <iostream>
#include <stdexcept>
#include <vector>

static auto run(const char* image,unsigned slice) {
    sim::UnicornBackend cpu;
    cpu.load_firmware(image);
    cpu.enable_logic_trace();
    cpu.set_generator(7,2000,35);
    std::array<std::uint64_t,48> nets{};
    nets[6]=128;
    nets[7]=64;
    cpu.set_gpio_nets(nets);
    for (unsigned left=12100;left;) {
        auto n=std::min(left,slice);
        cpu.step_us(n);
        left-=n;
    }
    std::vector<std::uint64_t> edges;
    for (auto e:cpu.pop_pin_events())
        if (e.pin==6 && e.resolved>=0 && e.resolved<=1) edges.push_back(e.time_us);
    if (edges.size()!=13 || cpu.peripheral_state().timing.timers[1].entries!=6)
        throw std::runtime_error("generator edges");
    for (unsigned i=0;i<edges.size();++i)
        if (edges[i]!=2000*(i/2)+700*(i%2)) throw std::runtime_error("period/duty");
    cpu.set_digital_input(6,1);
    if (cpu.peripheral_state().logic[6]!=-2) throw std::runtime_error("conflict");
    cpu.debug_pause();
    cpu.step_us(8000);
    if (cpu.time_us()!=12100) throw std::runtime_error("pause");
    return edges;
}

int main(int argc,char** argv) {
    if (argc!=3 || run(argv[1],12100)!=run(argv[2],137)) return 1;
    for (unsigned duty : {0u,100u}) {
        sim::UnicornBackend cpu;
        cpu.load_firmware(argv[1]);
        cpu.set_generator(6,100,duty);
        cpu.step_us(1000);
        if (cpu.peripheral_state().logic[6]!=int(duty!=0) ||
            cpu.peripheral_state().timing.timers[1].entries) return 2;
    }
    std::cout<<"GENERATOR_PASS 500Hz 35% pause conflict";
}
