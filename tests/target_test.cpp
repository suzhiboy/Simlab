#include <simcore/IMcuBackend.hpp>
#include <iostream>
#include <stdexcept>

static void require(bool ok, const char* message) {
    if (!ok) throw std::runtime_error(message);
}

static auto run(sim::IMcuBackend& cpu, const char* image, unsigned slice) {
    const unsigned probe = cpu.target() == sim::Target::F103CB ? 0x08010000 : 0x08008000;
    const auto end = 0x08000000 + 2 * (probe - 0x08000000);
    cpu.load_firmware(image);
    auto& debug = *cpu.debugger();
    require(cpu.time_us() == 0 && !debug.debug_snapshot().paused, "reset");
    require(debug.debug_read_memory(end-2, 2).size() == 2 &&
            debug.debug_read_memory(end-2, 3).empty(), "read boundary");
    debug.debug_set_breakpoints({probe | 1});
    try {
        debug.debug_set_breakpoints({end});
        throw std::runtime_error("out-of-range breakpoint accepted");
    } catch (const std::invalid_argument&) {}
    cpu.step_us(5);
    auto stopped = debug.debug_snapshot();
    require(stopped.reason == "breakpoint" && stopped.r[15] == probe, "probe breakpoint");
    cpu.step_us(1500);
    require(debug.debug_snapshot().r == stopped.r && cpu.time_us() == stopped.time_us, "pause");
    debug.debug_continue();
    for (unsigned left = 4100; left;) {
        auto n = std::min(slice, left);
        cpu.step_us(n);
        left -= n;
    }
    require(cpu.peripheral_state().timing.systick_entries == 4, "SysTick");
    auto events = cpu.pop_outputs();
    unsigned transitions = 0;
    std::string bytes;
    for (auto& event : events) {
        if (auto pin = std::get_if<sim::PinEvent>(&event)) {
            require(pin->pin == 45 && pin->driven && pin->high == bool(transitions % 2), "PC13");
            ++transitions;
        } else bytes += char(std::get<sim::UartEvent>(event).byte);
    }
    require(transitions == 5 && bytes == "TTTT", "UART and GPIO");
    return events;
}

int main(int argc, char** argv) {
    if (argc != 5) return 1;
    auto small = sim::make_backend();
    auto large = sim::make_backend(sim::Target::F103CB);
    try {
        (void)sim::make_backend(static_cast<sim::Target>(99));
        return 3;
    } catch (const std::invalid_argument&) {}
    require(small->target() == sim::Target::F103C8, "default target");
    auto expected = run(*small, argv[1], 4100);
    require(run(*large, argv[3], 4100) == expected, "CB startup");
    require(large->debugger()->debug_read_memory(0x08010000, 2).size() == 2, "CB high memory");
    require(run(*small, argv[2], 137) == expected, "C8 replay");
    for (int i : {3, 4}) {
        try {
            small->load_firmware(argv[i]);
            return 2;
        } catch (const std::runtime_error&) {}
        require(small->time_us() == 4100, "failed load changed C8 session");
        require(run(*large, argv[i], 4100) == expected && run(*large, argv[i], 137) == expected, "CB replay");
    }
    std::cout << "TARGET_PASS C8 rejects CB, CB executes 0x08010000, reset and replay\n";
}
