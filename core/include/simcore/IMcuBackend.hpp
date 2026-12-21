#pragma once

#include <cstdint>
#include <array>
#include <filesystem>
#include <algorithm>
#include <iterator>
#include <variant>
#include <vector>
#include <memory>
#include <string>

namespace sim {

// Flat STM32 IDs: A0..15 = 0..15, B0..15 = 16..31, C0..15 = 32..47.
struct PinEvent {
    std::uint64_t time_us{};
    std::uint16_t pin{};
    bool high{};
    bool driven = true; // false releases the GPIO driver, high then has no meaning
    // Optional network observations share ordering with output events.
    // 2 denotes a driver event. Network samples are -2 (conflict), -1 (Z), 0, 1.
    std::int8_t resolved = 2;
    std::uint64_t sequence{};
    bool operator==(const PinEvent&) const = default;
};

struct UartEvent {
    std::uint64_t time_us{}, sequence{};
    std::uint8_t byte{};
    bool operator==(const UartEvent&) const = default;
};

using OutputEvent = std::variant<PinEvent, UartEvent>;

struct TimerState {
    std::uint32_t cr1{}, cnt{}, psc{}, arr{}, dier{}, sr{}, ccer{}, ccmr1{}, ccmr2{};
    std::array<std::uint32_t,4> compare{};
    std::uint32_t entries{};
};

struct TimingState {
    std::uint32_t hclk{}, timer_hz{}, enable{}, reset{}, ctrl{}, load{}, val{};
    std::uint32_t iser{}, pending{}, active{}, vtor{}, systick_entries{};
    std::array<TimerState,3> timers{};
};

// Latched once per firmware run. A later clock change or reset must not
// overwrite the evidence that explains an earlier failed transaction.
struct UartIncident {
    std::uint64_t time_us{};
    std::uint32_t pc{}, address{}, value{}, width{};
    bool write{};
    std::uint32_t enable{}, reset{}, mapr{}, gpioa_crh{}, gpiob_crl{}, cr1{};
};

// Immutable copy for the workbench. Reading it never consumes UART data.
struct BusRow {
    std::uint64_t start{},end{};
    unsigned kind{},length{};
    std::array<std::uint8_t,64> bytes{};
    std::uint32_t first_pc{};
};

struct BusState {
    std::array<BusRow,96> rows{};
    std::uint64_t total{},revision{};
    std::array<std::uint8_t,1024> pixels{};
    bool display_on{};
};

// One first access per peripheral and cause. Count only repeats of that instruction.
struct AccessIncident {
    std::uint64_t time_us{}, count{};
    std::uint32_t pc{}, address{}, value{}, width{};
    bool write{};
};
using AccessLog = std::array<std::array<AccessIncident,3>,3>;

struct PeripheralState {
    std::uint32_t rcc_cr{}, rcc_cfgr{}, flash_acr{};
    std::uint32_t apb2enr{}, apb2rstr{}, mapr{};
    std::uint32_t gpioa_crh{}, gpiob_crl{}, gpioc_crh{}, gpioc_odr{};
    std::uint32_t usart1_cr1{}, usart1_brr{};
    std::uint32_t blocked_access{}, dropped_tx{};
    TimingState timing{};
    std::uint32_t gpioa_crl{}, gpiob_crh{};
    UartIncident first_uart{};
    std::uint64_t sent_tx{};
    std::uint64_t read_rx{}, dropped_rx{};
    // Per-pin resolved logic: Z=-1, conflict=-2. IDR samples both as zero.
    std::array<std::int32_t,48> logic{};
    std::array<std::uint32_t,3> idr{};
    std::array<std::uint32_t,3> extra_exti{};
    std::uint32_t exti_entries{}, exti1_entries{}, exti_pending{};
    std::uint32_t adc_data{}, adc_status{}, adc_count{};
    std::int32_t adc_mv = -1;
    std::array<std::uint16_t,64> dma_samples{};
    std::uint32_t dma_valid{}, dma_half_entries{}, dma_full_entries{};
    AccessLog incidents{};
    std::uint32_t uart_entries{}, dma_remaining{}, dma_flags{}, dma_entries{};
};

// Immutable-by-convention value copy; r[13..15] are SP, LR and PC.
struct CpuDebugSnapshot {
    std::array<std::uint32_t, 16> r{};
    std::uint32_t xpsr{};
    bool paused{};
    std::uint64_t time_us{};
    std::string reason;
};

class IDebugBackend {
public:
    virtual ~IDebugBackend() = default;
    // Simulation-worker calls only, including reads. Mutators require a loaded
    // image. A successful load clears breakpoints and starts in running mode.
    // Breakpoints take effect before execution; odd Thumb addresses are accepted.
    // Replacing the set is atomic with respect to invalid addresses (throws).
    virtual void debug_set_breakpoints(const std::vector<std::uint32_t>& addresses) = 0;
    virtual void debug_pause() = 0;             // paused step_us calls consume no time
    virtual void debug_continue() = 0;          // pass a just-hit breakpoint exactly once
    virtual void debug_step_instruction() = 0;  // execute one instruction and remain paused

    // Reasons: unloaded, running, paused, breakpoint, step, fault.
    // An unloaded snapshot is paused with zeroed registers.
    [[nodiscard]] virtual CpuDebugSnapshot debug_snapshot() const = 0;
    // Return no bytes if unloaded, empty, or not wholly in either flash or SRAM.
    // No peripheral register is ever read, even for a range crossing a boundary.
    [[nodiscard]] virtual std::vector<std::uint8_t> debug_read_memory(
        std::uint32_t address, std::size_t size) const = 0;
};

class IDeviceBackend {
public:
    virtual ~IDeviceBackend() = default;
    virtual void set_generator(unsigned pin, unsigned period_us, unsigned duty) = 0;
    virtual void set_gpio_nets(const std::array<std::uint64_t,48>& groups) = 0;
    virtual void enable_logic_trace() = 0;
    virtual void configure_devices(bool sensor, bool oled, int temperature, int humidity) = 0;
    virtual const BusState& bus_state() const = 0;
    virtual void set_analog_input(unsigned pin, int millivolts) = 0;
    virtual void set_digital_input(std::uint16_t pin, unsigned mask, unsigned bounce_ms = 0) = 0;
};

enum class Target { F103C8, F103CB };

// Single-owner interface: route all calls through the simulation worker.
// A successful load resets the guest and its clock. Errors throw exceptions.
class IMcuBackend {
public:
    virtual ~IMcuBackend() = default;
    [[nodiscard]] virtual Target target() const noexcept = 0;
    // Borrowed capabilities remain valid across firmware reloads. Null means unsupported.
    [[nodiscard]] virtual IDebugBackend* debugger() noexcept { return nullptr; }
    [[nodiscard]] virtual IDeviceBackend* devices() noexcept { return nullptr; }
    [[nodiscard]] virtual std::uint64_t time_us() const noexcept = 0;
    virtual void load_firmware(const std::filesystem::path& path) = 0;
    virtual void step_us(std::uint64_t us) = 0;
    virtual void set_pin_input(std::uint16_t pin, double voltage) = 0;
    [[nodiscard]] virtual std::vector<PinEvent> pop_pin_events() = 0;
    [[nodiscard]] virtual std::vector<UartEvent> pop_uart_events() = 0;
    [[nodiscard]] std::vector<std::uint8_t> pop_uart_tx() {
        std::vector<std::uint8_t> bytes;
        for (auto event : pop_uart_events()) bytes.push_back(event.byte);
        return bytes;
    }
    // Both FIFOs use one sequence per load. Equal timestamps retain production order.
    [[nodiscard]] std::vector<OutputEvent> pop_outputs() {
        auto pins = pop_pin_events();
        auto uart = pop_uart_events();
        std::vector<OutputEvent> result;
        result.reserve(pins.size() + uart.size());
        std::merge(pins.begin(), pins.end(), uart.begin(), uart.end(), std::back_inserter(result),
                   [](const auto& a, const auto& b) { return a.sequence < b.sequence; });
        return result;
    }
    [[nodiscard]] virtual PeripheralState peripheral_state() const noexcept = 0;
    virtual void push_uart_rx(std::uint8_t byte) = 0;
};

[[nodiscard]] std::unique_ptr<IMcuBackend> make_backend(Target target = Target::F103C8);

} // namespace sim
