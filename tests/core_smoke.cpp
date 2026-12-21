#include <simcore/IMcuBackend.hpp>
#include <simcore/PinEventRingBuffer.hpp>
#include <simcore/UnicornBackend.hpp>

#include <cstdint>
#include <filesystem>
#include <iostream>
#include <stdexcept>
#include <string>
#include <string_view>
#include <vector>

namespace {

void check(bool condition, std::string_view message) {
    if (!condition) {
        throw std::runtime_error(std::string(message));
    }
}

void test_fifo() {
    sim::PinEventRingBuffer<sim::PinEvent, 3> queue;
    sim::PinEvent event{};
    check(!queue.try_pop(event), "new FIFO must be empty");
    for (std::uint64_t n = 0; n < 3; ++n) {
        check(queue.try_push({n, 45, (n & 1u) != 0u}), "premature FIFO full");
    }
    check(!queue.try_push({42, 1, false}), "full FIFO overwrote an unread event");
    check(queue.try_pop(event) && event.time_us == 0, "first FIFO record missing");
    check(queue.try_push({3, 45, true}), "wrapped enqueue failed");
    for (std::uint64_t n = 1; n <= 3; ++n) {
        check(queue.try_pop(event) && event.time_us == n && event.pin == 45 &&
              event.high == ((n & 1u) != 0u), "FIFO order or payload mismatch");
    }
    check(!queue.try_pop(event), "drained FIFO not empty");
}

struct Trace {
    std::vector<sim::PinEvent> edges;
    std::string uart;
};

Trace run_image(sim::UnicornBackend& backend, const std::filesystem::path& path,
                bool expect_elf) {
    constexpr std::uint16_t pc13 = 2u * 16u + 13u;
    constexpr std::string_view serial_prefix = "LED ON\r\nLED OFF\r\n";
    sim::IMcuBackend& mcu = backend;
    mcu.load_firmware(path);
    check(backend.time_us() == 0, "load did not reset virtual time");
    const auto reset = backend.find_symbol("Reset_Handler");
    check(reset.has_value() == expect_elf, "ELF symbol lookup or BIN symbol reset failed");
    if (reset) {
        check(*reset >= 0x08000000u && *reset < 0x08010000u, "reset symbol out of flash");
    }
    mcu.step_us(0);
    check(mcu.pop_uart_tx().empty() && mcu.pop_pin_events().empty(),
          "zero-step produced output or a stale queue survived reload");
    Trace trace;
    std::uint64_t elapsed = 0;
    std::uint64_t low_time = 0;
    bool saw_low = false;
    bool saw_high_after_low = false;
    // The default fixture has an approximately 250 ms half-period.
    // Short BLINK_PAIRS test builds work too, with no wall-clock sleeps.
    while (elapsed < 300000 && (!saw_high_after_low || trace.uart.size() < serial_prefix.size())) {
        constexpr std::uint64_t quantum = 500;
        mcu.step_us(quantum);
        elapsed += quantum;
        check(backend.time_us() == elapsed, "wrong virtual time after step");
        for (const auto& event : mcu.pop_pin_events()) {
            check(event.time_us <= elapsed, "GPIO event from the future");
            if (event.pin != pc13) continue;
            if (!trace.edges.empty()) {
                check(event.time_us >= trace.edges.back().time_us, "non-monotonic PC13 event");
                check(event.high != trace.edges.back().high, "duplicate PC13 edge");
            }
            trace.edges.push_back(event);
            if (!event.high && !saw_low) {
                saw_low = true;
                low_time = event.time_us;
            }
            if (saw_low && event.high && event.time_us > low_time) {
                saw_high_after_low = true;
            }
        }
        const auto tx = mcu.pop_uart_tx();
        trace.uart.append(tx.begin(), tx.end());
    }
    check(saw_low && saw_high_after_low, "no active-low PC13 blink");
    check(trace.uart.starts_with(serial_prefix), "USART1 missing ordered LED ON/OFF text");
    check(mcu.pop_uart_tx().empty() && mcu.pop_pin_events().empty(), "pop did not drain queues");
    std::cout << (expect_elf ? "ELF" : "BIN") << ": " << elapsed << " us; PC13";
    for (const auto& e : trace.edges) {
        std::cout << ' ' << (e.high ? 'H' : 'L') << '@' << e.time_us;
    }
    std::cout << "; UART: LED ON / LED OFF\n";
    return trace;
}

} // namespace

int main(int argc, char** argv) {
    if (argc != 3) {
        std::cerr << "usage: core_smoke <blink_uart.elf> <blink_uart.bin>\n";
        return 2;
    }
    try {
        test_fifo();
        sim::UnicornBackend backend;
        const auto elf = run_image(backend, argv[1], true);
        const auto bin = run_image(backend, argv[2], false);
        check(elf.uart == bin.uart && elf.edges.size() == bin.edges.size(),
              "ELF/BIN output size or UART mismatch");
        for (std::size_t i = 0; i < elf.edges.size(); ++i) {
            check(elf.edges[i].time_us == bin.edges[i].time_us &&
                  elf.edges[i].high == bin.edges[i].high, "ELF/BIN waveform mismatch");
        }
        std::cout << "PASS: FIFO, overflow, wrap, ELF symbols, reload, GPIO, UART and replay\n";
        return 0;
    } catch (const std::exception& error) {
        std::cerr << "FAIL: " << error.what() << '\n';
        return 1;
    }
}
