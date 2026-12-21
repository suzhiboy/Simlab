#pragma once

#include <godot_cpp/classes/node.hpp>
#include <godot_cpp/variant/dictionary.hpp>
#include <godot_cpp/variant/packed_int64_array.hpp>
#include <godot_cpp/variant/string.hpp>

#include <array>
#include <cstdint>
#include <memory>
#include <thread>
#include <vector>

namespace godot {

// The bound API is for the Godot main thread only. The worker never owns a Node.
class McuSimulatorNode : public Node {
    GDCLASS(McuSimulatorNode, Node)

    struct Session;
    std::shared_ptr<Session> session_;
    std::thread worker_;
    // Main-thread preferences survive stop/reload. The worker receives a copy.
    std::array<std::uint64_t,48> networks_{};
    std::array<unsigned,48> initial_inputs_{};
    std::array<unsigned,48> initial_analog_{};
    std::array<unsigned,3> generator_{};
    std::array<int,4> devices_{};
    bool debug_enabled_ = false;
    std::vector<std::uint32_t> breakpoints_;

protected:
    static void _bind_methods();

public:
    McuSimulatorNode() = default;
    ~McuSimulatorNode() override;

    // true = worker launched. The firmware_started signal confirms successful boot.
    bool write_atomic(const String &path, const PackedByteArray &bytes);
    bool start_firmware(const String &path);
    void stop_firmware();
    [[nodiscard]] bool is_running() const;
    [[nodiscard]] Dictionary get_peripherals() const;
    bool set_generator(std::int64_t pin, std::int64_t period, std::int64_t duty);
    bool set_gpio_nets(const PackedInt64Array &ids);
    bool set_switch_networks(const PackedInt64Array &ids);
    bool configure_devices(bool sensor, bool oled, int temperature, int humidity);
    Dictionary read_bus(std::int64_t revision) const;
    bool set_analog_input(std::int64_t pin, std::int64_t mv);
    bool set_digital_input(std::int64_t pin, std::int64_t mask, std::int64_t bounce_ms);
    bool set_pin_input(std::int64_t pin, double voltage);
    bool push_uart_rx(std::int64_t byte);
    bool send_uart(const PackedByteArray &bytes);

    // Return value = accepted; actual state/memory arrives via physics signals.
    bool debug_enable(bool enabled);
    bool debug_pause();
    bool debug_continue();
    bool debug_step_instruction();
    bool debug_step_source(const PackedInt64Array &addresses);
    bool debug_set_breakpoints(const PackedInt64Array &addresses);
    bool debug_read_memory(std::int64_t address, std::int64_t length, std::int64_t request_id);

    void _ready() override;
    void _physics_process(double delta) override;
    void _exit_tree() override;
};

} // namespace godot
