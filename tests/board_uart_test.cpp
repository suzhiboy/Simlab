#include "BoardPilot.hpp"
#include <deque>
#include <iostream>
#include <tuple>

using namespace pilot;

struct Cable {
    Board boards[2];
    struct Frame {
        std::uint64_t due;
        std::uint8_t byte;
    };
    std::deque<Frame> tx[2];
    std::uint64_t now{};
    bool connected = true;
    std::string received[2];
    std::vector<std::tuple<std::uint64_t, unsigned, sim::OutputEvent>> outputs;
    std::vector<std::tuple<std::uint64_t, unsigned, std::uint8_t>> arrivals;

    Cable(const char* digit, const char* led) : boards{Board(digit), Board(led)} {}

    void clear() {
        for (auto& queue : tx) queue.clear();
    }

    void reset(unsigned id) {
        clear();
        boards[id].reset();
    }

    void disconnect() {
        clear();
        connected = false;
    }

    void advance(unsigned us) {
        while (us--) {
            ++now;
            for (unsigned i : {0, 1}) {
                for (const auto& event : boards[i].tick()) {
                    outputs.emplace_back(now, i, event);
                    auto uart = std::get_if<sim::UartEvent>(&event);
                    if (!connected || !uart) continue;
                    // 8N1 at 8 MHz / 69, round each frame up to a whole us.
                    const auto start = tx[i].empty() ? now : tx[i].back().due;
                    tx[i].push_back({start + 87, uart->byte});
                }
            }
            for (unsigned i : {0, 1}) {
                if (tx[i].empty() || tx[i].front().due != now) continue;
                const auto byte = tx[i].front().byte;
                tx[i].pop_front();
                auto& target = boards[1-i];
                if (target.paused) continue;
                target.cpu->push_uart_rx(byte);
                received[1-i] += char(byte);
                arrivals.emplace_back(now, 1-i, byte);
            }
        }
    }
};

static auto replay(const char* led, const char* digit, unsigned slice) {
    Cable link(digit, led);
    link.boards[0].cpu->push_uart_rx('1');
    for (unsigned left = 810; left;) {
        auto n = std::min(left, slice);
        link.advance(n);
        left -= n;
    }
    // The digit firmware echoes each non-numeric reply byte as '?'.
    check(link.received[1] == "1\r\n?\r\n?\r\n" && link.received[0] == "LED ON\r\n", "duplex mismatch");
    check(link.boards[1].cpu->peripheral_state().logic[45] == 0, "LED not on");
    check(link.boards[1].cpu->peripheral_state().read_rx == 9 &&
          link.boards[0].cpu->peripheral_state().read_rx == 9, "guest RX mismatch");
    const auto first = std::get<0>(link.arrivals.front());
    check(first == std::get<0>(link.outputs.front()) + 87 &&
          std::get<0>(link.arrivals[1]) == first + 87, "wire timing");
    bool edge = false;
    for (const auto& [time, id, event] : link.outputs)
        if (auto pin = std::get_if<sim::PinEvent>(&event); id == 1 && pin && pin->pin == 45 && !pin->high)
            edge = time > first && time <= first + 5 && pin->time_us >= first + 100;
    check(edge, "missing PC13 falling edge");
    return std::pair{link.outputs, link.arrivals};
}

static void isolation(const char* led, const char* digit) {
    Cable link(digit, led);
    auto& a = link.boards[0];
    auto& b = link.boards[1];
    a.cpu->push_uart_rx('1');
    link.advance(20);
    check(!link.tx[0].empty(), "no in-flight command");
    link.disconnect();
    link.advance(300);
    check(b.cpu->peripheral_state().read_rx == 0, "stale disconnected frame");
    link.connected = true;
    b.pause(true);
    const auto frozen = b.cpu->debugger()->debug_snapshot();
    a.cpu->push_uart_rx('1');
    link.advance(300);
    check(b.cpu->debugger()->debug_snapshot().r == frozen.r && a.cpu->time_us() == 720,
          "pause leaked across boards");
    b.pause(false);
    a.cpu->push_uart_rx('1');
    link.advance(20);
    link.reset(1);
    link.advance(300);
    check(b.cpu->peripheral_state().read_rx == 0 && a.cpu->peripheral_state().read_rx == 3 &&
          a.cpu->time_us() == 1040, "reset leaked or stale RX");
    a.cpu->push_uart_rx('1');
    link.advance(120);
    check(b.cpu->peripheral_state().logic[45] == 0, "reconnect failed");
}

int main(int argc, char** argv) {
    if (argc != 5) return 1;
    const auto expected = replay(argv[1], argv[3], 810);
    for (int i : {1, 2}) {
        isolation(argv[i], argv[i+2]);
        for (auto slice : {1u, 137u, 810u})
            check(replay(argv[i], argv[i+2], slice) == expected, "non-deterministic UART");
    }
    std::cout << "BOARD_UART_PASS ELF BIN duplex PC13 pause reset disconnect\n";
}
