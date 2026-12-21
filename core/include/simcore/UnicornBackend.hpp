#pragma once

#include "IMcuBackend.hpp"
#include <array>
#include <cstddef>
#include <memory>
#include <optional>
#include <string>
#include <string_view>

namespace sim {

class UnicornBackend final : public IMcuBackend, public IDebugBackend, public IDeviceBackend {
public:
    explicit UnicornBackend(Target target = Target::F103C8);
    Target target() const noexcept override { return target_; }
    ~UnicornBackend() override;
    UnicornBackend(const UnicornBackend&) = delete;
    UnicornBackend& operator=(const UnicornBackend&) = delete;

    void load_firmware(const std::filesystem::path& path) override;
    void step_us(std::uint64_t us) override;
    IDebugBackend* debugger() noexcept override { return this; }
    IDeviceBackend* devices() noexcept override { return this; }
    void set_generator(unsigned pin, unsigned period_us, unsigned duty) override;
    void set_gpio_nets(const std::array<std::uint64_t,48>& groups) override;
    void enable_logic_trace() override;
    void configure_devices(bool sensor, bool oled, int temperature, int humidity) override;
    const BusState& bus_state() const override;
    void set_analog_input(unsigned pin, int millivolts) override;
    void set_digital_input(std::uint16_t pin, unsigned mask, unsigned bounce_ms = 0) override;
    void set_pin_input(std::uint16_t pin, double voltage) override;
    [[nodiscard]] std::vector<PinEvent> pop_pin_events() override;
    [[nodiscard]] std::vector<UartEvent> pop_uart_events() override;
    [[nodiscard]] PeripheralState peripheral_state() const noexcept override;
    void push_uart_rx(std::uint8_t byte) override;

    // An ELF function symbol may retain the Thumb-state bit in its value.
    [[nodiscard]] std::optional<std::uint32_t> find_symbol(std::string_view name) const;
    [[nodiscard]] std::uint64_t time_us() const noexcept override;

    void debug_set_breakpoints(const std::vector<std::uint32_t>& addresses) override;
    void debug_pause() override;             // paused step_us calls consume no time
    void debug_continue() override;          // pass a just-hit breakpoint exactly once
    void debug_step_instruction() override;  // execute one instruction and remain paused

    [[nodiscard]] CpuDebugSnapshot debug_snapshot() const override;
    [[nodiscard]] std::vector<std::uint8_t> debug_read_memory(
        std::uint32_t address, std::size_t size) const override;
private:
    const Target target_;
    struct Impl;
    std::unique_ptr<Impl> impl_;
    Impl& ready();
};

} // namespace sim
