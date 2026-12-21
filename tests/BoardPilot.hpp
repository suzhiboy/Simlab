#pragma once

#include <simcore/IMcuBackend.hpp>
#include <stdexcept>

namespace pilot {

inline void check(bool ok, const char* message) {
    if (!ok) throw std::runtime_error(message);
}

struct Board {
    std::unique_ptr<sim::IMcuBackend> cpu = sim::make_backend();
    std::filesystem::path image;
    bool paused{};

    explicit Board(const char* path) : image(path) { reset(); }

    void reset() {
        cpu->load_firmware(image);
        cpu->step_us(100);
        (void)cpu->pop_outputs(); // Attach after the boot banner.
        paused = false;
        const auto state = cpu->peripheral_state();
        check(state.usart1_brr == 69 && (state.usart1_cr1 & 0x200c) == 0x200c,
              "expected enabled USART1 TX/RX with BRR=69");
    }

    void pause(bool value) {
        if (value) cpu->debugger()->debug_pause();
        else cpu->debugger()->debug_continue();
        paused = value;
    }

    std::vector<sim::OutputEvent> tick() {
        const auto before = cpu->time_us();
        cpu->step_us(1);
        check(cpu->time_us() == before + !paused, "clock drift");
        return cpu->pop_outputs();
    }
};

} // namespace pilot
