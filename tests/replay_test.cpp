#include <simcore/IMcuBackend.hpp>
#include <iostream>
#include <stdexcept>

static auto replay(sim::IMcuBackend& cpu, const char* image, unsigned slice) {
    cpu.load_firmware(image);
    auto& io = *cpu.devices();
    io.enable_logic_trace();
    io.set_generator(6, 2000, 35);
    io.set_digital_input(4, 2, 8);
    std::vector<sim::OutputEvent> events;
    std::uint64_t previous = 0;
    std::string serial;
    for (unsigned left = 12100; left;) {
        const auto n = std::min(left, slice);
        cpu.step_us(n);
        left -= n;
        for (auto event : cpu.pop_outputs()) {
            std::visit([&](auto value) {
                if (value.sequence != events.size() || value.time_us < previous || value.time_us > cpu.time_us())
                    throw std::runtime_error("unordered event");
                previous = value.time_us;
            }, event);
            if (auto byte = std::get_if<sim::UartEvent>(&event)) serial += char(byte->byte);
            events.push_back(event);
        }
        if (slice != 12100 && left) {
            auto& debug = *cpu.debugger();
            debug.debug_pause();
            const auto before = debug.debug_snapshot();
            cpu.step_us(2000);
            if (cpu.time_us() != before.time_us || debug.debug_snapshot().r != before.r || !cpu.pop_outputs().empty())
                throw std::runtime_error("pause advanced simulation");
            debug.debug_continue();
        }
    }
    if (cpu.time_us() != 12100 || cpu.peripheral_state().timing.timers[1].entries != 6 ||
        serial.find("2000 us") == std::string::npos) throw std::runtime_error("capture mismatch");
    return events;
}

int main(int argc, char** argv) {
    if (argc != 3) return 1;
    auto backend = sim::make_backend();
    const auto expected = replay(*backend, argv[1], 12100);
    for (int i : {1, 2})
        for (unsigned slice : {137, 700, 2000, 12100})
            if (replay(*backend, argv[i], slice) != expected) return 2;
    std::cout << "REPLAY_PASS ordered events=" << expected.size() << '\n';
}
