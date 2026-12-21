#include <simcore/IMcuBackend.hpp>
#include <iostream>

int main(int argc, char** argv) {
    if (argc != 3) return 1;
    auto backend = sim::make_backend();
    auto* debug = backend->debugger();
    auto* devices = backend->devices();
    if (!debug || !devices || debug->debug_snapshot().reason != "unloaded") return 2;
    for (int i = 1; i <= 2; ++i) {
        backend->load_firmware(argv[i]);
        if (backend->time_us() || backend->debugger() != debug || backend->devices() != devices) return 3;
        devices->enable_logic_trace();
        devices->set_digital_input(6, 1);
        if (backend->peripheral_state().logic[6] != 0) return 4;
        debug->debug_pause();
        backend->step_us(100);
        if (backend->time_us() || !debug->debug_snapshot().paused) return 5;
        debug->debug_continue();
        backend->step_us(100);
        if (backend->time_us() != 100 || backend->pop_uart_tx().empty()) return 6;
    }
    std::cout << "BACKEND_PASS optional ports, reload, pause, GPIO, UART\n";
}
