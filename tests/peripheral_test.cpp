#include <simcore/UnicornBackend.hpp>
#include <filesystem>
#include <iostream>
#include <string>
#include <exception>

int main(int argc, char **argv) {
    if (argc != 2) return 2;
    const std::filesystem::path root(argv[1]);
    struct Case { const char *name, *gpio, *uart; };
    const Case cases[] = {
        {"INPUT_OD", "LZ", "Y"}, {"UART_POLL", "", ""}, {"UART_RESET", "HLH", "AB"},
        {"NORMAL", "HLH", "AB"}, {"STARTUP", "HLH", "AB"}, {"NO_CLOCK", "", ""},
        {"NO_GPIO_CLOCK", "", "AB"}, {"NO_UART_CLOCK", "HLH", ""},
        {"NO_MODE", "", "AB"}, {"NO_ENABLE", "HLH", ""},
        {"NO_UE", "HLH", ""}, {"NO_TE", "HLH", ""}, {"NO_TX_PIN", "HLH", ""},
        {"REMAP", "HLH", "AB"}, {"MODES", "LZLZHLHLZ", ""}, {"RECOVER", "LH", "AB"}
    };
    try {
        sim::UnicornBackend backend;
        int failed = 0;
        for (auto test : cases) {
            backend.load_firmware(root / (std::string(test.name) + ".elf"));
            if (std::string(test.name)=="INPUT_OD") backend.set_digital_input(45,8);
            backend.step_us(100);
            std::string gpio;
            for (const auto &e : backend.pop_pin_events()) {
                if (e.pin != 45 || e.time_us > 100) return 2;
                gpio += !e.driven ? 'Z' : e.high ? 'H' : 'L';
            }
            auto tx = backend.pop_uart_tx();
            const std::string uart(tx.begin(), tx.end());
            const auto sample = backend.peripheral_state();
            const auto& first = sample.first_uart;
            const std::string name = test.name;
            bool ok = gpio == test.gpio && uart == test.uart && sample.sent_tx == uart.size();
            ok &= (first.width != 0) == (sample.dropped_tx != 0 || name == "UART_POLL");
            if (name == "UART_POLL") ok &= !first.write && first.address == 0x40013800 &&
                first.width == 4 && sample.dropped_tx == 0 && !(first.enable & 0x4000);
            if (name == "UART_RESET") ok &= first.write && first.width == 1 && first.value == 'x' &&
                (first.reset & 0x4000) && !sample.apb2rstr && sample.dropped_tx == 1;
            if (name == "NO_TE") ok &= first.cr1 == 0x2000 && first.value == 'A';
            if (name == "NO_UE") ok &= first.cr1 == 8 && first.value == 'A';
            if (name == "REMAP") ok &= first.mapr == 4 && first.gpiob_crl != sample.gpiob_crl;
            if (name == "RECOVER") ok &= !(first.enable & 0x4000) && first.address == 0x4001380c;
            std::cout << (ok ? "PASS " : "FAIL ") << test.name << " PC13=[" << gpio
                      << "] USART1=[" << uart << "]\n";
            failed += !ok;
        }
        return failed != 0;
    } catch (const std::exception &e) {
        std::cerr << e.what() << '\n';
        return 2;
    }
}
