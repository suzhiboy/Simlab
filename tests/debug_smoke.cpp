#include <simcore/UnicornBackend.hpp>

#include <cstdint>
#include <filesystem>
#include <fstream>
#include <iostream>
#include <limits>
#include <random>
#include <stdexcept>
#include <string>
#include <string_view>
#include <vector>

namespace {
namespace fs = std::filesystem;
using Bytes = std::vector<std::uint8_t>;
using sim::UnicornBackend;
constexpr std::uint32_t flash = 0x08000000;
constexpr std::uint32_t ram = 0x20000000;
constexpr std::uint32_t stack_top = ram + 20 * 1024;
constexpr std::uint32_t uart_dr = 0x40013804;

void check(bool ok, std::string_view why) {
    if (!ok) throw std::runtime_error(std::string(why));
}

// Independent of compiler optimization and of the source-line reader. These
// Thumb instructions were assembled for Cortex-M3, including two 32-bit ops.
void load_probe(UnicornBackend& cpu) {
    static constexpr std::uint8_t image[] = {
        0x00, 0x50, 0x00, 0x20, 0x21, 0x00, 0x00, 0x08, // SP, reset PC | 1
        0x2a, 0x20,             // 08: movs r0, #42
        0x01, 0x30,             // 0a: adds r0, #1
        0x4a, 0xf6, 0xcd, 0x33, // 0c: movw r3, #0xabcd
        0x02, 0x49,             // 10: ldr r1, [pc, #8]
        0x0a, 0x68,             // 12: ldr r2, [r1]      (consume RX)
        0x4d, 0xf8, 0x04, 0x3c, // 14: str.w r3, [sp, #-4]
        0xf7, 0xe7,             // 18: b.n 0a
        0x00, 0xbf,             // 1a: nop
        0x04, 0x38, 0x01, 0x40, // 1c: USART1_DR
        // 20: enable APB2 USART1 clock, then UE | RE, before branching to 08.
        0x04,0x49,0x44,0xf2,0x00,0x02,0x0a,0x60,
        0x03,0x49,0x42,0xf2,0x04,0x02,0x0a,0x60,
        0xea,0xe7,0x00,0xbf,0x18,0x10,0x02,0x40,0x0c,0x38,0x01,0x40
    };
    const auto dir = fs::temp_directory_path() /
        ("simcore-debug-" + std::to_string(std::random_device{}()));
    check(fs::create_directory(dir), "could not reserve temporary probe directory");
    struct Cleanup {
        fs::path path;
        ~Cleanup() {
            std::error_code ignored;
            fs::remove(path, ignored);
            fs::remove(path.parent_path(), ignored);
        }
    } probe{dir / "probe.bin"};
    std::ofstream file(probe.path, std::ios::binary);
    file.write(reinterpret_cast<const char*>(image), sizeof(image));
    file.close();
    check(file.good(), "could not write probe");
    cpu.load_firmware(probe.path);
}

void check_probe(UnicornBackend& cpu) {
    check(cpu.debug_read_memory(flash, 4).empty(), "unloaded read returned data");
    load_probe(cpu);
    const auto initial = cpu.debug_snapshot();
    check(!initial.paused && initial.r[13] == stack_top && initial.r[15] == flash + 0x20,
          "wrong initial SP or Thumb PC");
    check(cpu.debug_read_memory(flash, 8) == Bytes{0, 0x50, 0, 0x20, 0x21, 0, 0, 8},
          "Flash vector bytes are not little-endian");

    // Both forms of the same address designate the pre-execution breakpoint.
    constexpr auto loop = flash + 0x0a;
    cpu.debug_set_breakpoints({loop | 1u, loop});
    cpu.step_us(25);
    const auto hit = cpu.debug_snapshot();
    check(hit.paused && hit.reason == "breakpoint" && hit.r[15] == loop &&
          hit.r[0] == 42 && hit.time_us == 0 && (hit.xpsr & (1u << 24)),
          "expected pre-ADD breakpoint in Thumb state without full timeslice charge");
    cpu.step_us(1'000);
    check(cpu.debug_snapshot().r == hit.r && cpu.time_us() == 0,
          "paused CPU consumed a timeslice");

    cpu.push_uart_rx(0xa5);
    check(cpu.debug_read_memory(flash + 0xffff, 1).size() == 1 &&
          cpu.debug_read_memory(stack_top - 1, 1).size() == 1,
          "last legal Flash or SRAM byte rejected");
    check(cpu.debug_read_memory(flash + 0xffff, 2).empty() &&
          cpu.debug_read_memory(stack_top - 1, 2).empty() &&
          cpu.debug_read_memory(ram - 1, 2).empty() &&
          cpu.debug_read_memory(ram, std::numeric_limits<std::size_t>::max()).empty() &&
          cpu.debug_read_memory(0xfffffffcu, 8).empty() &&
          cpu.debug_read_memory(uart_dr, 4).empty() &&
          cpu.debug_read_memory(0x4001100c, 4).empty(),
          "debugger read crossed a region or exposed MMIO");

    cpu.debug_step_instruction();
    const auto narrow = cpu.debug_snapshot();
    check(narrow.paused && narrow.reason == "step" && narrow.r[0] == 43 &&
          narrow.r[15] == flash + 0x0c, "16-bit step did not execute exactly one ADD");
    cpu.debug_step_instruction();
    const auto wide = cpu.debug_snapshot();
    check(wide.paused && wide.r[3] == 0xabcd && wide.r[15] == flash + 0x10,
          "32-bit step split or skipped MOVW");

    cpu.debug_continue();
    cpu.step_us(1);
    const auto first = cpu.debug_snapshot();
    check(first.paused && first.r[15] == loop && first.r[0] == 43 &&
          first.r[1] == uart_dr && first.r[2] == 0xa5,
          "loop breakpoint missed or debugger consumed USART1 RX");
    check(cpu.debug_read_memory(stack_top - 4, 4) == Bytes{0xcd, 0xab, 0, 0},
          "wrong little-endian SRAM store");
    cpu.debug_continue();
    cpu.step_us(1);
    const auto next = cpu.debug_snapshot();
    check(next.paused && next.reason == "breakpoint" && next.r[15] == loop &&
          next.r[0] == 44 && next.r[2] == 0,
          "continue did not escape the current breakpoint for exactly one iteration");

    cpu.debug_set_breakpoints({});
    cpu.debug_continue();
    cpu.step_us(10);
    cpu.debug_pause();
    const auto paused = cpu.debug_snapshot();
    check(paused.paused && paused.reason == "paused" && paused.time_us == 10 &&
          paused.r[0] == 164, "manual pause, breakpoint removal or timing failed");
}

void check_blink(UnicornBackend& cpu, const fs::path& elf, const fs::path& bin) {
    cpu.load_firmware(elf);
    const auto reset = cpu.find_symbol("Reset_Handler");
    const auto count = cpu.find_symbol("blink_count");
    check(reset && count && *count == ram, "wrong or missing debug symbols");
    const auto entry = *reset & ~1u;
    check(entry == cpu.debug_snapshot().r[15], "ELF entry and reset vector disagree");
    cpu.debug_set_breakpoints({entry});
    cpu.step_us(5);
    check(cpu.debug_snapshot().paused && cpu.debug_snapshot().r[15] == entry &&
          cpu.time_us() == 0 && cpu.pop_uart_tx().empty() && cpu.pop_pin_events().empty(),
          "reset breakpoint permitted guest execution");

    for (const bool binary : {false, true}) {
        if (binary) {
            cpu.load_firmware(bin);
            check(!cpu.find_symbol("blink_count") && !cpu.find_symbol("Reset_Handler"),
                  "ELF symbols retained across BIN reload");
        } else {
            cpu.debug_continue();
        }
        check(!cpu.debug_snapshot().paused && cpu.time_us() == 0,
              "resume or reload did not start cleanly");
        check(cpu.debug_read_memory(*count, 4) == Bytes{0, 0, 0, 0},
              "new image inherited a stale blink_count");
        // Sample in microsecond slices: reduced BLINK_PAIRS builds may emit
        // several pulses by the time the full UART prefix has arrived.
        bool first_pulse = false;
        for (int tick = 0; tick < 10; ++tick) {
            cpu.step_us(1);
            if (cpu.debug_read_memory(*count, 4) == Bytes{1, 0, 0, 0}) first_pulse = true;
        }
        cpu.debug_pause();
        const auto tx = cpu.pop_uart_tx();
        check(cpu.time_us() == 10 && std::string(tx.begin(), tx.end()).starts_with("LED ON\r\n"),
              "old breakpoint survived reload or UART failed");
        check(first_pulse, "ELF/BIN watch failed: no transition to blink_count == 1");
    }
}
} // namespace

int main(int argc, char** argv) {
    if (argc != 3) {
        std::cerr << "usage: debug_smoke <blink_uart.elf> <blink_uart.bin>\n";
        return 2;
    }
    try {
        UnicornBackend cpu;
        check_probe(cpu);
        check_blink(cpu, argv[1], argv[2]);
        std::cout << "PASS: Thumb breakpoint/resume, 16/32-bit step, registers, SRAM, "
                     "MMIO isolation, ELF/BIN reload and blink_count\n";
    } catch (const std::exception& e) {
        std::cerr << "FAIL: " << e.what() << '\n';
        return 1;
    }
    return 0;
}
