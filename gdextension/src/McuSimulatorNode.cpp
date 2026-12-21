#include "McuSimulatorNode.hpp"

#include <simcore/IMcuBackend.hpp>
#include <stdexcept>

#include <godot_cpp/classes/project_settings.hpp>
#include <godot_cpp/core/class_db.hpp>
#include <godot_cpp/variant/dictionary.hpp>
#include <godot_cpp/variant/packed_byte_array.hpp>

#include <fstream>
#include <random>
#ifdef _WIN32
#define WIN32_LEAN_AND_MEAN
#ifndef NOMINMAX
#define NOMINMAX
#endif
#include <windows.h>
#endif
#include <algorithm>
#include <atomic>
#include <chrono>
#include <cmath>
#include <condition_variable>
#include <cstdint>
#include <deque>
#include <exception>
#include <filesystem>
#include <limits>
#include <mutex>
#include <optional>
#include <string>
#include <utility>
#include <variant>
#include <vector>

namespace godot {
namespace {
using Addresses = std::vector<std::uint32_t>;
enum class Control { enable, disable, pause, resume, instruction, source, breakpoints, memory };
struct Command {
    Control kind;
    Addresses addresses{};
    std::uint32_t address = 0;
    std::size_t length = 0;
    std::int64_t request_id = 0;
};
struct MemoryReply {
    std::int64_t request_id;
    std::uint32_t address;
    std::vector<std::uint8_t> bytes{};
    std::string error{};
};
using Reply = std::variant<sim::CpuDebugSnapshot, MemoryReply>;

// Validate before truncating. Firmware symbols can carry bit 0 (Thumb).
bool parse_addresses(const PackedInt64Array &array, std::int64_t limit, Addresses &out) {
    if (array.size() > limit) return false;
    out.reserve(static_cast<std::size_t>(array.size()));
    for (std::int64_t i = 0; i < array.size(); ++i) {
        const auto a = array[i];
        if (!((a >= 0x08000000 && a < 0x08010000) ||
              (a >= 0x20000000 && a < 0x20005000))) return false;
        out.push_back(static_cast<std::uint32_t>(a) & ~1u);
    }
    std::sort(out.begin(), out.end());
    out.erase(std::unique(out.begin(), out.end()), out.end());
    return true;
}
} // namespace

struct McuSimulatorNode::Session {
    using Clock = std::chrono::steady_clock;
    static constexpr std::size_t max_inputs = 4096;
    static constexpr std::size_t max_outputs = 65536;
    static constexpr std::size_t max_outputs_per_frame = 4096;
    static constexpr std::uint64_t quantum_us = 250;

    struct Input {
        enum class Kind { pin, uart, digital, contacts, analog, devices } kind;
        std::uint16_t index;
        double voltage;
        unsigned duration{};
        std::shared_ptr<const std::array<std::uint64_t,48>> contacts{};
    };

    std::deque<sim::OutputEvent> outputs;
    std::mutex lock;
    std::condition_variable wake;
    std::vector<Input> inputs;
    std::array<std::uint64_t,48> networks{};
    std::array<unsigned,3> generator{};
    std::array<unsigned,48> initial{};
    std::array<unsigned,48> analog{};
    std::deque<Command> commands;
    std::deque<Reply> replies;
    static constexpr std::size_t max_commands = 64;
    static constexpr std::size_t max_replies = 128;

    // Worker-owned after construction. No engine types cross the thread boundary.
    bool debugging;
    bool paused = false;
    Addresses breakpoints;
    explicit Session(bool enabled, const Addresses &points)
        : debugging(enabled), breakpoints(points) {}

    sim::PeripheralState snapshot{};
    sim::BusState bus{};
    std::array<int,4> devices{};
    std::uint64_t published_us{};
    bool valid = false;
    std::string failure;
    bool pending_boot = false;
    std::atomic_bool shutdown{false};
    std::atomic_bool running{false};

    bool submit(Input command) {
        std::lock_guard guard(lock);
        if (shutdown.load() || !failure.empty() || inputs.size() >= max_inputs) {
            return false;
        }
        inputs.push_back(command);
        return true;
    }

    bool enqueue(Command command) {
        try {
            std::lock_guard guard(lock);
            if (shutdown.load() || !failure.empty() || commands.size() >= max_commands) {
                return false;
            }
            commands.push_back(std::move(command));
            wake.notify_one();
            return true;
        } catch (const std::bad_alloc &) {
            return false;
        }
    }

    // Block only the producer. stop_firmware wakes this wait even if physics stops.
    struct Ports {
        sim::IMcuBackend& backend;
        sim::IDebugBackend& debug;
        sim::IDeviceBackend& devices;
    };

    // Publish a stopped CPU only after its edges, bytes and peripheral state.
    void stopped(Ports& cpu, sim::CpuDebugSnapshot value) {
        if (!flush(cpu.backend)) return;
        {
            std::lock_guard guard(lock);
            snapshot = cpu.backend.peripheral_state();
            bus = cpu.devices.bus_state();
            published_us = cpu.backend.time_us();
            valid = true;
        }
        reply(std::move(value));
    }

    void reply(Reply value) {
        std::unique_lock guard(lock);
        wake.wait(guard, [&] { return shutdown.load() || replies.size() < max_replies; });
        if (!shutdown.load()) replies.push_back(std::move(value));
    }

    // A queued edge must not be silently dropped if the viewport is paused.
    // Backpressure stops advancing virtual time, never the Godot main thread.
    bool flush(sim::IMcuBackend &backend) {
        const auto events = backend.pop_outputs();
        if (events.empty()) return true;
        std::unique_lock guard(lock);
        for (std::size_t at = 0; at < events.size();) {
            wake.wait(guard, [&] { return shutdown.load() || outputs.size() < max_outputs; });
            if (shutdown.load()) return false;
            const auto count = std::min(max_outputs - outputs.size(), events.size() - at);
            outputs.insert(outputs.end(), events.begin() + at, events.begin() + at + count);
            at += count;
            // A frame may drain this batch before the next peripheral snapshot.
            published_us = std::visit([](const auto& event) { return event.time_us; }, events[at-1]);
        }
        return true;
    }

    // Run to another mapped row, not blindly to the next numeric address.
    // Limit long loops, check cancellation on every instruction and preserve GPIO/UART.
    void step_source(Ports &cpu, const Addresses &targets) {
        constexpr std::size_t limit = 8192;
        for (std::size_t n = 1; n <= limit && !shutdown.load(); ++n) {
            cpu.debug.debug_step_instruction();
            auto state = cpu.debug.debug_snapshot();
            const auto pc = state.r[15] & ~1u;
            if (state.reason != "step") {
                stopped(cpu, std::move(state));
                return;
            }
            if (std::binary_search(breakpoints.begin(), breakpoints.end(), pc)) {
                state.reason = "breakpoint";
            } else if (std::binary_search(targets.begin(), targets.end(), pc)) {
                state.reason = "source_step";
            } else if (n == limit) {
                state.reason = "source_step_limit";
            } else {
                if (n % 512 == 0 && !flush(cpu.backend)) return;
                continue;
            }
            stopped(cpu, std::move(state));
            return;
        }
    }

    void execute(Ports &cpu, Command cmd) {
        switch (cmd.kind) {
        case Control::breakpoints:
            breakpoints = std::move(cmd.addresses);
            if (debugging) cpu.debug.debug_set_breakpoints(breakpoints);
            return;
        case Control::memory: {
            MemoryReply result{cmd.request_id, cmd.address};
            if (!paused) {
                result.error = "Pause the CPU before reading memory";
            } else {
                result.bytes = cpu.debug.debug_read_memory(cmd.address, cmd.length);
                if (result.bytes.size() != cmd.length) {
                    result.bytes.clear();
                    result.error = "Read must lie entirely in Flash or SRAM";
                }
            }
            reply(std::move(result));
            return;
        }
        case Control::enable:
            debugging = true;
            cpu.debug.debug_set_breakpoints(breakpoints);
            cpu.debug.debug_pause();
            break;
        case Control::disable:
            debugging = false;
            cpu.debug.debug_set_breakpoints({});
            cpu.debug.debug_continue();
            break;
        case Control::pause:
            if (paused) return;
            cpu.debug.debug_pause();
            break;
        case Control::resume:
            if (!paused) return;
            cpu.debug.debug_continue();
            break;
        case Control::instruction:
        case Control::source:
            if (!paused) {
                auto state = cpu.debug.debug_snapshot();
                state.reason = "pause_required";
                stopped(cpu, std::move(state));
                return;
            }
            if (cmd.kind == Control::source) {
                step_source(cpu, cmd.addresses);
                return;
            }
            cpu.debug.debug_step_instruction();
            break;
        }
        auto state = cpu.debug.debug_snapshot();
        paused = state.paused;
        if (paused) stopped(cpu, std::move(state));
        else reply(std::move(state));
    }

    // No engine calls, Godot containers, or references to the scene tree here.
    void run(const std::filesystem::path &path) {
        try {
            auto owner = sim::make_backend();
            auto& backend = *owner;
            auto* debug = backend.debugger();
            auto* io = backend.devices();
            if (!debug || !io) throw std::runtime_error("Workbench requires debug and device interfaces");
            Ports cpu{backend, *debug, *io};
            backend.load_firmware(path);
            cpu.devices.enable_logic_trace();
            cpu.devices.set_gpio_nets(networks);
            if (generator[1]) cpu.devices.set_generator(generator[0],generator[1],generator[2]);
            cpu.devices.configure_devices(devices[0],devices[1],devices[2],devices[3]);
            for (unsigned i=0;i<analog.size();++i)
                if (analog[i]) cpu.devices.set_analog_input(i,static_cast<int>(analog[i])-1);
            for (unsigned i=0;i<initial.size();++i)
                if (initial[i]) cpu.devices.set_digital_input(i,initial[i]);
            if (debugging) {
                cpu.debug.debug_set_breakpoints(breakpoints);
                cpu.debug.debug_pause();
                paused = true;
            }
            {
                std::lock_guard guard(lock);
                if (shutdown.load()) return;
                pending_boot = true;
                snapshot = backend.peripheral_state();
                valid = true;
                if (debugging) replies.emplace_back(cpu.debug.debug_snapshot());
                running.store(true);
            }
            constexpr auto period = std::chrono::microseconds(quantum_us);
            auto deadline = Clock::now();
            std::vector<Input> batch;
            while (!shutdown.load()) {
                std::optional<Command> cmd;
                {
                    std::unique_lock guard(lock);
                    if (paused) {
                        wake.wait(guard, [&] {
                            return shutdown.load() || !commands.empty() || !inputs.empty();
                        });
                        if (shutdown.load()) break;
                        deadline = Clock::now();
                    }
                    batch.swap(inputs);
                    if (!commands.empty()) {
                        cmd.emplace(std::move(commands.front()));
                        commands.pop_front();
                    }
                }
                for (const auto &input : batch) {
                    if (input.kind == Input::Kind::devices) {
                        cpu.devices.configure_devices(input.index&1,input.index&2,static_cast<int>(input.voltage),input.duration);
                    } else if (input.kind == Input::Kind::analog) {
                        cpu.devices.set_analog_input(input.index,static_cast<int>(input.voltage));
                    } else if (input.kind == Input::Kind::contacts) {
                        cpu.devices.set_gpio_nets(*input.contacts);
                    } else if (input.kind == Input::Kind::digital) {
                        cpu.devices.set_digital_input(input.index,static_cast<unsigned>(input.voltage),input.duration);
                    } else if (input.kind == Input::Kind::pin) {
                        backend.set_pin_input(input.index, input.voltage);
                    } else {
                        backend.push_uart_rx(static_cast<std::uint8_t>(input.index));
                    }
                }
                batch.clear();
                if (cmd) execute(cpu, std::move(*cmd));
                if (shutdown.load()) break;
                if (!paused) {
                    backend.step_us(quantum_us);
                    if (debugging) {
                        auto state = cpu.debug.debug_snapshot();
                        if (state.paused) {
                            paused = true;
                            stopped(cpu, std::move(state));
                        }
                    }
                }
                if (!flush(backend)) break;
                if (paused) continue;
                {
                    std::lock_guard guard(lock);
                    snapshot = backend.peripheral_state();
                    if (bus.revision!=cpu.devices.bus_state().revision) bus=cpu.devices.bus_state();
                    published_us = cpu.backend.time_us();
                }

                deadline += period;
                const auto now = Clock::now();
                // Bound catch-up after suspension: do not skip emulated instructions.
                if (deadline + std::chrono::milliseconds(50) < now) deadline = now;
                if (deadline > now) {
                    std::unique_lock guard(lock);
                    wake.wait_until(guard, deadline, [&] { return shutdown.load(); });
                }
            }
        } catch (const std::exception &e) {
            std::lock_guard guard(lock);
            failure = e.what();
            if (failure.empty()) failure = "MCU simulation failed";
        } catch (...) {
            std::lock_guard guard(lock);
            failure = "Unknown MCU simulation failure";
        }
        running.store(false);
    }
};

void McuSimulatorNode::_bind_methods() {
    ClassDB::bind_method(D_METHOD("write_atomic","path","bytes"), &McuSimulatorNode::write_atomic);
    ClassDB::bind_method(D_METHOD("start_firmware", "path"), &McuSimulatorNode::start_firmware);
    ClassDB::bind_method(D_METHOD("stop_firmware"), &McuSimulatorNode::stop_firmware);
    ClassDB::bind_method(D_METHOD("get_peripherals"), &McuSimulatorNode::get_peripherals);
    ClassDB::bind_method(D_METHOD("is_running"), &McuSimulatorNode::is_running);
    ClassDB::bind_method(D_METHOD("set_generator","pin","period","duty"), &McuSimulatorNode::set_generator);
    ClassDB::bind_method(D_METHOD("set_gpio_nets","ids"), &McuSimulatorNode::set_gpio_nets);
    ClassDB::bind_method(D_METHOD("set_switch_networks","ids"), &McuSimulatorNode::set_switch_networks);
    ClassDB::bind_method(D_METHOD("configure_devices","sensor","oled","temperature","humidity"), &McuSimulatorNode::configure_devices);
    ClassDB::bind_method(D_METHOD("read_bus","revision"), &McuSimulatorNode::read_bus);
    ClassDB::bind_method(D_METHOD("set_analog_input","pin","millivolts"), &McuSimulatorNode::set_analog_input);
    ClassDB::bind_method(D_METHOD("set_digital_input","pin","mask","bounce_ms"), &McuSimulatorNode::set_digital_input);
    ClassDB::bind_method(D_METHOD("set_pin_input", "pin", "voltage"), &McuSimulatorNode::set_pin_input);
    ClassDB::bind_method(D_METHOD("push_uart_rx", "byte"), &McuSimulatorNode::push_uart_rx);
    ClassDB::bind_method(D_METHOD("send_uart", "bytes"), &McuSimulatorNode::send_uart);

    ClassDB::bind_method(D_METHOD("debug_enable", "enabled"), &McuSimulatorNode::debug_enable);
    ClassDB::bind_method(D_METHOD("debug_pause"), &McuSimulatorNode::debug_pause);
    ClassDB::bind_method(D_METHOD("debug_continue"), &McuSimulatorNode::debug_continue);
    ClassDB::bind_method(D_METHOD("debug_step_instruction"), &McuSimulatorNode::debug_step_instruction);
    ClassDB::bind_method(D_METHOD("debug_step_source", "addresses"), &McuSimulatorNode::debug_step_source);
    ClassDB::bind_method(D_METHOD("debug_set_breakpoints", "addresses"), &McuSimulatorNode::debug_set_breakpoints);
    ClassDB::bind_method(D_METHOD("debug_read_memory", "address", "length", "request_id"),
        &McuSimulatorNode::debug_read_memory);

    ADD_SIGNAL(MethodInfo("debug_state", PropertyInfo(Variant::DICTIONARY, "state")));
    ADD_SIGNAL(MethodInfo("debug_memory", PropertyInfo(Variant::INT, "request_id"),
        PropertyInfo(Variant::INT, "address"), PropertyInfo(Variant::PACKED_BYTE_ARRAY, "bytes"),
        PropertyInfo(Variant::STRING, "error")));
    ADD_SIGNAL(MethodInfo("firmware_started"));
    ADD_SIGNAL(MethodInfo("logic_time", PropertyInfo(Variant::INT, "time_us")));
    ADD_SIGNAL(MethodInfo("logic_changed", PropertyInfo(Variant::INT, "pin"),
        PropertyInfo(Variant::INT, "level"), PropertyInfo(Variant::INT, "time_us")));
    ADD_SIGNAL(MethodInfo("pin_changed", PropertyInfo(Variant::INT, "pin"),
        PropertyInfo(Variant::BOOL, "high"), PropertyInfo(Variant::INT, "time_us")));
    ADD_SIGNAL(MethodInfo("pin_released", PropertyInfo(Variant::INT, "pin"),
        PropertyInfo(Variant::INT, "time_us")));
    ADD_SIGNAL(MethodInfo("uart_received", PropertyInfo(Variant::PACKED_BYTE_ARRAY, "bytes")));
    ADD_SIGNAL(MethodInfo("simulation_error", PropertyInfo(Variant::STRING, "message")));
}

McuSimulatorNode::~McuSimulatorNode() { stop_firmware(); }
void McuSimulatorNode::_ready() { set_physics_process(true); }
void McuSimulatorNode::_exit_tree() { stop_firmware(); }

// Create the temporary file beside the destination. Never unlink a previous
// project before the OS has accepted its replacement.
bool McuSimulatorNode::write_atomic(const String &path, const PackedByteArray &bytes) {
    namespace fs = std::filesystem;
    if (bytes.is_empty() || path.is_empty()) return false;
    try {
        const auto text = ProjectSettings::get_singleton()->globalize_path(path).utf8();
        const fs::path dest(std::u8string(text.get_data(),text.get_data()+text.length()));
        auto temp = dest;
        temp += ".tmp-" + std::to_string(std::random_device{}());
#ifdef _WIN32
        auto file = CreateFileW(temp.c_str(), GENERIC_WRITE, 0, nullptr, CREATE_NEW, FILE_ATTRIBUTE_NORMAL, nullptr);
        if (file == INVALID_HANDLE_VALUE) return false;
        DWORD written{};
        bool ok = WriteFile(file, bytes.ptr(), static_cast<DWORD>(bytes.size()), &written, nullptr)
               && written == bytes.size() && FlushFileBuffers(file);
        CloseHandle(file);
        if (ok && MoveFileExW(temp.c_str(),dest.c_str(),MOVEFILE_REPLACE_EXISTING | MOVEFILE_WRITE_THROUGH)) return true;
        DeleteFileW(temp.c_str());
#else
        if (fs::exists(temp)) return false;
        std::ofstream file(temp,std::ios::binary);
        if (!file) return false;
        file.write(reinterpret_cast<const char*>(bytes.ptr()),bytes.size());
        file.close();
        std::error_code ec;
        if (file) {
            fs::rename(temp,dest,ec);
            if (!ec) return true;
        }
        fs::remove(temp,ec);
#endif
    } catch (const std::exception&) {}
    return false;
}

bool McuSimulatorNode::start_firmware(const String &path) {
    stop_firmware();
    if (path.is_empty()) {
        emit_signal("simulation_error", String("Firmware path is empty"));
        return false;
    }
    try {
        const String absolute = ProjectSettings::get_singleton()->globalize_path(path);
        const CharString text = absolute.utf8();
        const std::u8string utf8(text.get_data(), text.get_data() + text.length());
        const std::filesystem::path native_path(utf8);
        auto active = std::make_shared<Session>(debug_enabled_, breakpoints_);
        active->generator = generator_;
        active->networks = networks_;
        active->initial = initial_inputs_;
        active->analog = initial_analog_;
        active->devices = devices_;
        worker_ = std::thread([active, native_path] { active->run(native_path); });
        session_ = std::move(active);
        return true;
    } catch (const std::exception &e) {
        emit_signal("simulation_error", String::utf8(e.what()));
        return false;
    } catch (...) {
        emit_signal("simulation_error", String("Could not start MCU worker"));
        return false;
    }
}

void McuSimulatorNode::stop_firmware() {
    auto old = std::move(session_);
    if (old) {
        {
            std::lock_guard guard(old->lock);
            old->shutdown.store(true);
        }
        old->wake.notify_all();
    }
    if (worker_.joinable()) worker_.join();
}

bool McuSimulatorNode::is_running() const {
    return session_ && session_->running.load();
}

bool McuSimulatorNode::configure_devices(bool sensor,bool oled,int temperature,int humidity) {
    if (temperature < -40 || temperature>125 || humidity<0 || humidity>100) return false;
    if (session_ && !session_->submit({Session::Input::Kind::devices,
        static_cast<std::uint16_t>(sensor | (oled<<1)),static_cast<double>(temperature),
        static_cast<unsigned>(humidity)})) return false;
    devices_ = {sensor,oled,temperature,humidity};
    return true;
}

Dictionary McuSimulatorNode::read_bus(std::int64_t revision) const {
    Dictionary result;
    if (!session_) return result;
    sim::BusState state;
    {
        std::lock_guard guard(session_->lock);
        if (static_cast<std::int64_t>(session_->bus.revision)==revision) return result;
        state=session_->bus;
    }
    result["revision"]=static_cast<std::int64_t>(state.revision);
    result["total"]=static_cast<std::int64_t>(state.total);
    result["enabled"]=state.display_on;
    PackedByteArray pixels;
    pixels.resize(state.pixels.size());
    std::copy(state.pixels.begin(),state.pixels.end(),pixels.ptrw());
    result["pixels"]=pixels;
    Array rows;
    for (auto i=state.total-std::min<std::uint64_t>(state.total,state.rows.size()); i<state.total; ++i) {
        const auto& row=state.rows[i%state.rows.size()];
        PackedByteArray bytes;
        bytes.resize(row.length);
        std::copy_n(row.bytes.begin(),row.length,bytes.ptrw());
        Array entry;
        entry.append(static_cast<std::int64_t>(row.start));
        entry.append(row.kind);
        entry.append(bytes);
        entry.append(static_cast<std::int64_t>(row.end));
        entry.append(row.first_pc);
        entry.append(static_cast<std::int64_t>(i));
        rows.append(entry);
    }
    result["rows"]=rows;
    return result;
}

Dictionary McuSimulatorNode::get_peripherals() const {
    Dictionary result;
    if (!session_) return result;
    sim::PeripheralState state;
    {
        std::lock_guard guard(session_->lock);
        if (!session_->valid) return result;
        state = session_->snapshot;
    }
    const auto& timing=state.timing;
    PackedInt64Array levels;
    levels.resize(48);
    std::copy(state.logic.begin(),state.logic.end(),levels.ptrw());
    result["gpio_logic"] = levels;
    result["GPIOA_IDR"] = state.idr[0];
    result["GPIOB_IDR"] = state.idr[1];
    result["GPIOC_IDR"] = state.idr[2];
    result["HCLK_HZ"] = timing.hclk;
    result["TIM_HZ"] = timing.timer_hz;
    result["RCC_APB1ENR"] = timing.enable;
    result["RCC_APB1RSTR"] = timing.reset;
    result["SYST_CTRL"] = timing.ctrl;
    result["SYST_LOAD"] = timing.load;
    result["SYST_VAL"] = timing.val;
    result["NVIC_ISER0"] = timing.iser;
    result["NVIC_ISPR0"] = timing.pending;
    result["ACTIVE_VECTOR"] = timing.active;
    result["SCB_VTOR"] = timing.vtor;
    result["SYST_IRQ"] = timing.systick_entries;
    result["GPIOA_CRL"] = state.gpioa_crl;
    result["GPIOB_CRH"] = state.gpiob_crh;
    for (unsigned i=0;i<3;++i) {
        const auto& t=timing.timers[i];
        const auto key=String("TIM")+String::num_int64(i+2)+String("_");
        result[key+String("CR1")]=t.cr1;
        result[key+String("CNT")]=t.cnt;
        result[key+String("PSC")]=t.psc;
        result[key+String("ARR")]=t.arr;
        result[key+String("DIER")]=t.dier;
        result[key+String("SR")]=t.sr;
        result[key+String("CCER")]=t.ccer;
        result[key+String("CCMR1")]=t.ccmr1;
        result[key+String("CCMR2")]=t.ccmr2;
        result[key+String("IRQ")]=t.entries;
        for (unsigned ch=0;ch<4;++ch)
            result[key+String("CCR")+String::num_int64(ch+1)]=t.compare[ch];
    }
    result["RCC_CR"] = state.rcc_cr;
    result["RCC_CFGR"] = state.rcc_cfgr;
    result["FLASH_ACR"] = state.flash_acr;
    result["RCC_APB2ENR"] = state.apb2enr;
    result["RCC_APB2RSTR"] = state.apb2rstr;
    result["AFIO_MAPR"] = state.mapr;
    result["GPIOA_CRH"] = state.gpioa_crh;
    result["GPIOB_CRL"] = state.gpiob_crl;
    result["GPIOC_CRH"] = state.gpioc_crh;
    result["GPIOC_ODR"] = state.gpioc_odr;
    result["USART1_CR1"] = state.usart1_cr1;
    result["USART1_BRR"] = state.usart1_brr;
    result["blocked_access"] = state.blocked_access;
    result["dropped_tx"] = state.dropped_tx;
    result["sent_tx"] = static_cast<std::int64_t>(state.sent_tx);
    result["read_rx"] = static_cast<std::int64_t>(state.read_rx);
    result["EXTI0_IRQ"] = static_cast<std::int64_t>(state.exti_entries);
    result["EXTI1_IRQ"] = static_cast<std::int64_t>(state.exti1_entries);
    for (unsigned i=0;i<3;++i)
        result[String("EXTI")+String::num_int64(2+i)+"_IRQ"] = state.extra_exti[i];
    result["EXTI_PR"] = static_cast<std::int64_t>(state.exti_pending);
    result["ADC1_DR"] = state.adc_data;
    result["ADC1_SR"] = state.adc_status;
    result["ADC1_COUNT"] = state.adc_count;
    result["ADC1_MV"] = state.adc_mv;
    result["USART1_IRQ"] = state.uart_entries;
    if (state.dma_valid) {
        PackedInt64Array samples;
        const auto first = (128-state.dma_remaining-state.dma_valid)%64;
        for (unsigned i=0; i<state.dma_valid; ++i)
            samples.append(state.dma_samples[(first+i)%64]);
        result["DMA1_RING"] = samples;
    }
    result["DMA1_HT_IRQ"] = state.dma_half_entries;
    result["DMA1_TC_IRQ"] = state.dma_full_entries;
    result["DMA1_CH1_IRQ"] = state.dma_entries;
    result["DMA1_ISR"] = state.dma_flags;
    result["DMA1_CNDTR1"] = state.dma_remaining;
    result["dropped_rx"] = static_cast<std::int64_t>(state.dropped_rx);
    Array incidents;
    constexpr const char* devices[]{"ADC1","I2C1","SPI1"};
    constexpr const char* causes[]{"clock","reset","unsupported"};
    for (unsigned d=0; d<state.incidents.size(); ++d) {
        for (unsigned c=0; c<state.incidents[d].size(); ++c) {
            const auto& item = state.incidents[d][c];
            if (!item.count) continue;
            Dictionary row;
            row["device"] = devices[d];
            row["cause"] = causes[c];
            row["time_us"] = static_cast<std::int64_t>(item.time_us);
            row["count"] = static_cast<std::int64_t>(item.count);
            row["pc"] = item.pc;
            row["address"] = item.address;
            row["value"] = item.value;
            row["width"] = item.width;
            row["write"] = item.write;
            incidents.append(row);
        }
    }
    result["incidents"] = incidents;
    const auto &first = state.first_uart;
    if (first.width) {
        Dictionary event;
        event["time_us"] = static_cast<std::int64_t>(first.time_us);
        event["pc"] = first.pc;
        event["address"] = first.address;
        event["value"] = first.value;
        event["width"] = first.width;
        event["write"] = first.write;
        event["RCC_APB2ENR"] = first.enable;
        event["RCC_APB2RSTR"] = first.reset;
        event["AFIO_MAPR"] = first.mapr;
        event["GPIOA_CRH"] = first.gpioa_crh;
        event["GPIOB_CRL"] = first.gpiob_crl;
        event["USART1_CR1"] = first.cr1;
        result["first_uart"] = event;
    }
    return result;
}

// Momentary switch closures use the worker queue. The saved wiring graph stays locked.
bool McuSimulatorNode::set_switch_networks(const PackedInt64Array &ids) {
    if (!session_ || ids.size()!=48) return false;
    auto groups = std::make_shared<std::array<std::uint64_t,48>>();
    for (int pin=0;pin<48;++pin)
        for (int peer=0;peer<48;++peer)
            if (pin!=peer && ids[pin]>=0 && ids[pin]==ids[peer])
                (*groups)[pin] |= std::uint64_t{1}<<peer;
    return session_->submit({Session::Input::Kind::contacts,0,0,0,groups});
}

bool McuSimulatorNode::set_generator(std::int64_t pin, std::int64_t period, std::int64_t duty) {
    if (session_ || pin<0 || pin>=48 || (period && (period<100 || period>1000000)) || duty<0 || duty>100) return false;
    generator_={static_cast<unsigned>(pin),static_cast<unsigned>(period),static_cast<unsigned>(duty)};
    return true;
}

bool McuSimulatorNode::set_gpio_nets(const PackedInt64Array &ids) {
    if (session_ || ids.size()!=48) return false;
    networks_.fill(0);
    for (int pin=0;pin<48;++pin)
        for (int peer=0;peer<48;++peer)
            if (pin!=peer && ids[pin]>=0 && ids[pin]==ids[peer])
                networks_[pin] |= std::uint64_t{1}<<peer;
    return true;
}

bool McuSimulatorNode::set_digital_input(std::int64_t pin, std::int64_t mask, std::int64_t bounce_ms) {
    if (pin<0 || pin>=48 || mask<0 || mask>15 || bounce_ms<0 || bounce_ms>100) return false;
    if (session_ && !session_->submit({Session::Input::Kind::digital, static_cast<std::uint16_t>(pin),
            static_cast<double>(mask),static_cast<unsigned>(bounce_ms)})) return false;
    initial_inputs_[pin] = static_cast<unsigned>(mask);
    return true;
}

bool McuSimulatorNode::set_analog_input(std::int64_t pin, std::int64_t mv) {
    if (pin<0 || pin>=48 || mv < -1 || mv>3300) return false;
    if (session_ && !session_->submit({Session::Input::Kind::analog,static_cast<std::uint16_t>(pin),
                                      static_cast<double>(mv)})) return false;
    initial_analog_[pin] = static_cast<unsigned>(mv+1);
    return true;
}

bool McuSimulatorNode::set_pin_input(std::int64_t pin, double voltage) {
    if (!session_ || pin < 0 || pin >= 48 || !std::isfinite(voltage)) return false;
    return session_->submit({Session::Input::Kind::pin, static_cast<std::uint16_t>(pin), voltage});
}

bool McuSimulatorNode::send_uart(const PackedByteArray &bytes) {
    if (!session_ || bytes.is_empty() || bytes.size() > Session::max_inputs) return false;
    auto &s = *session_;
    const auto count = static_cast<std::size_t>(bytes.size());
    const auto *data = bytes.ptr();
    std::lock_guard guard(s.lock);
    if (!s.running.load() || s.shutdown.load() || !s.failure.empty() ||
        count > Session::max_inputs - s.inputs.size()) return false;
    try {
        s.inputs.reserve(s.inputs.size() + count);
    } catch (const std::bad_alloc &) {
        return false;
    }
    for (std::size_t i = 0; i < count; ++i)
        s.inputs.push_back({Session::Input::Kind::uart, data[i], 0.0});
    return true;
}

bool McuSimulatorNode::push_uart_rx(std::int64_t byte) {
    if (!session_ || byte < 0 || byte > 255) return false;
    return session_->submit({Session::Input::Kind::uart, static_cast<std::uint16_t>(byte), 0.0});
}

bool McuSimulatorNode::debug_enable(bool enabled) {
    if (enabled == debug_enabled_) return true;
    if (session_ && !session_->enqueue({enabled ? Control::enable : Control::disable})) return false;
    debug_enabled_ = enabled;
    return true;
}

bool McuSimulatorNode::debug_pause() {
    return debug_enabled_ && session_ && session_->enqueue({Control::pause});
}

bool McuSimulatorNode::debug_continue() {
    return debug_enabled_ && session_ && session_->enqueue({Control::resume});
}

bool McuSimulatorNode::debug_step_instruction() {
    return debug_enabled_ && session_ && session_->enqueue({Control::instruction});
}

bool McuSimulatorNode::debug_step_source(const PackedInt64Array &addresses) {
    if (!debug_enabled_ || !session_ || addresses.is_empty()) return false;
    try {
        Command cmd{Control::source};
        if (!parse_addresses(addresses, 43008, cmd.addresses)) return false;
        return session_->enqueue(std::move(cmd));
    } catch (const std::bad_alloc &) {
        return false;
    }
}

bool McuSimulatorNode::debug_set_breakpoints(const PackedInt64Array &addresses) {
    try {
        Addresses points;
        if (!parse_addresses(addresses, 128, points)) return false;
        if (session_ && !session_->enqueue({Control::breakpoints, points})) return false;
        breakpoints_ = std::move(points);
        return true;
    } catch (const std::bad_alloc &) {
        return false;
    }
}

bool McuSimulatorNode::debug_read_memory(std::int64_t address, std::int64_t length,
                                         std::int64_t request_id) {
    if (!debug_enabled_ || !session_ || address < 0 ||
        address > std::numeric_limits<std::uint32_t>::max() || length < 1 || length > 256) {
        return false;
    }
    return session_->enqueue({Control::memory, {}, static_cast<std::uint32_t>(address),
        static_cast<std::size_t>(length), request_id});
}

void McuSimulatorNode::_physics_process(double) {
    auto active = session_;
    if (!active) return;

    bool booted = false;
    std::uint64_t published_us = 0;
    std::deque<sim::OutputEvent> events;
    bool drained = false;
    std::string error;
    std::deque<Reply> replies;
    {
        std::lock_guard guard(active->lock);
        booted = std::exchange(active->pending_boot, false);
        published_us = active->published_us;
        replies.swap(active->replies);
        if (!replies.empty() || active->outputs.size() <= Session::max_outputs_per_frame) {
            events.swap(active->outputs);
            drained = true;
        } else {
            auto end = active->outputs.begin() + Session::max_outputs_per_frame;
            events.insert(events.end(), active->outputs.begin(), end);
            active->outputs.erase(active->outputs.begin(), end);
        }
        error.swap(active->failure);
    }
    active->wake.notify_one();

    // Emitting a signal may stop or replace this session synchronously.
    if (booted) {
        emit_signal("firmware_started");
        if (session_ != active) return;
    }
    PackedByteArray packet;
    auto send_packet = [&] {
        if (!packet.is_empty()) {
            emit_signal("uart_received", packet);
            packet.clear();
        }
        return session_ == active;
    };
    for (const auto& event : events) {
        if (auto byte = std::get_if<sim::UartEvent>(&event)) {
            packet.push_back(byte->byte);
            continue;
        }
        if (!send_packet()) return;
        const auto& edge = std::get<sim::PinEvent>(event);
        if (edge.resolved!=2)
            emit_signal("logic_changed", static_cast<std::int64_t>(edge.pin),
                static_cast<std::int64_t>(edge.resolved), static_cast<std::int64_t>(edge.time_us));
        else if (edge.driven)
            emit_signal("pin_changed", static_cast<std::int64_t>(edge.pin), edge.high,
                static_cast<std::int64_t>(edge.time_us));
        else
            emit_signal("pin_released", static_cast<std::int64_t>(edge.pin),
                static_cast<std::int64_t>(edge.time_us));
        if (session_ != active) return;
    }
    if (!send_packet()) return;
    if (drained) {
        emit_signal("logic_time",static_cast<std::int64_t>(published_us));
        if (session_ != active) return;
    }
    for (const auto &reply : replies) {
        if (const auto *snapshot = std::get_if<sim::CpuDebugSnapshot>(&reply)) {
            PackedInt64Array registers;
            registers.resize(16);
            std::copy(snapshot->r.begin(), snapshot->r.end(), registers.ptrw());
            Dictionary state;
            state["r"] = registers;
            state["xpsr"] = static_cast<std::int64_t>(snapshot->xpsr);
            state["paused"] = snapshot->paused;
            state["time_us"] = static_cast<std::int64_t>(snapshot->time_us);
            state["reason"] = String::utf8(snapshot->reason.c_str());
            emit_signal("debug_state", state);
        } else {
            const auto &memory = std::get<MemoryReply>(reply);
            PackedByteArray packet;
            if (!memory.bytes.empty()) {
                packet.resize(static_cast<std::int64_t>(memory.bytes.size()));
                std::copy(memory.bytes.begin(), memory.bytes.end(), packet.ptrw());
            }
            emit_signal("debug_memory", memory.request_id, static_cast<std::int64_t>(memory.address),
                packet, String::utf8(memory.error.c_str()));
        }
        if (session_ != active) return;
    }
    if (!error.empty()) {
        stop_firmware();
        emit_signal("simulation_error", String::utf8(error.c_str()));
    }
}

} // namespace godot
