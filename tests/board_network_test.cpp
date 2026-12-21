#include "BoardPilot.hpp"
#include <iostream>
#include <map>
#include <tuple>

using namespace pilot;

// Three isolated serial adapters. Route A to B and C, collect their replies
// separately so diagnostic text cannot feed back into the command stream.
enum class Fault { none, delay, drop, duplicate, flip };
using Key = std::pair<std::uint64_t, std::uint64_t>; // arrival, insertion order
using Record = std::tuple<std::uint64_t, unsigned, std::uint8_t>;
struct Packet {
    unsigned destination;
    std::uint8_t byte;
};

struct Network {
    Board boards[3];
    bool connected[3]{true, true, true};
    std::uint64_t now{}, sequence{};
    std::map<Key, Packet> pending;
    std::vector<Record> delivered;
    std::vector<std::pair<std::uint64_t, sim::OutputEvent>> trace[3];
    std::string replies[3];
    Fault next = Fault::none;
    unsigned queued[3]{};
    unsigned lost{}, overflow{};

    Network(const char* led, const char* digit)
        : boards{Board(digit), Board(led), Board(led)} {}

    void detach(unsigned id) {
        connected[id] = false;
        if (id == 0) next = Fault::none;
        for (unsigned dst : {1, 2})
            if (id == 0 || id == dst) queued[dst] = 0;
        std::erase_if(pending, [id](const auto& entry) {
            return id == 0 || entry.second.destination == id;
        });
    }

    void reset(unsigned id) {
        detach(id);
        boards[id].reset();
        connected[id] = true;
    }

    void send(unsigned dst, std::uint8_t byte, Fault fault) {
        if (!connected[0] || !connected[dst]) return;
        if (fault == Fault::drop) {
            ++lost;
            return;
        }
        if (fault == Fault::flip) byte ^= 1;
        const auto due = now + (fault == Fault::delay ? 80 : 20);
        for (int n = 0; n < (fault == Fault::duplicate ? 2 : 1); ++n) {
            if (queued[dst] == 64) {
                ++overflow;
                return;
            }
            ++queued[dst];
            pending.emplace(Key{due, sequence++}, Packet{dst, byte});
        }
    }

    void advance(unsigned us) {
        while (us--) {
            ++now;
            for (unsigned id : {0, 1, 2}) {
                for (auto event : boards[id].tick()) {
                    trace[id].emplace_back(now, event);
                    auto uart = std::get_if<sim::UartEvent>(&event);
                    if (!uart || !connected[id]) continue;
                    if (id == 0) {
                        send(1, uart->byte, next);
                        send(2, uart->byte, Fault::none);
                        next = Fault::none;
                    } else {
                        replies[id] += char(uart->byte);
                    }
                }
            }
            while (!pending.empty() && pending.begin()->first.first <= now) {
                auto [dst, byte] = pending.begin()->second;
                pending.erase(pending.begin());
                --queued[dst];
                if (boards[dst].paused) {
                    ++lost;
                    continue;
                }
                boards[dst].cpu->push_uart_rx(byte);
                delivered.emplace_back(now, dst, byte);
            }
        }
    }
};

enum class Action { baseline, faults, disconnect, pause, reset };

static auto run(const char* led, const char* digit, Action action) {
    Network net(led, digit);
    auto& b = net.boards[1];
    auto& c = net.boards[2];
    const bool faults = action == Action::faults;
    for (unsigned i = 0; i < 4; ++i) {
        if (faults) {
            constexpr Fault script[] = {Fault::delay, Fault::drop, Fault::duplicate, Fault::flip};
            net.next = script[i];
        }
        net.boards[0].cpu->push_uart_rx(i % 2 ? '0' : '1');
        net.advance(10);
        if (i == 0) {
            check(net.pending.size() == 6, "expected two in-flight datagrams per byte");
            if (action == Action::disconnect) net.detach(1);
            if (action == Action::pause) b.pause(true);
            if (action == Action::reset) net.reset(1);
        }
        net.advance(110);
        check(c.cpu->peripheral_state().logic[45] == int(i % 2), "peer PC13 disturbed");
        if (i == 0 && action != Action::baseline && !faults) {
            check(b.cpu->peripheral_state().read_rx == 0, "stale delivery");
            if (action == Action::pause) {
                check(b.cpu->time_us() == 110 && net.lost == 3, "pause policy");
                b.pause(false);
            }
            net.connected[1] = true;
        }
    }
    check(net.pending.empty() && c.cpu->time_us() == 580 && c.cpu->peripheral_state().read_rx == 12,
          "peer clock or queue changed");
    const std::string cycle = "LED ON\r\nLED OFF\r\n";
    check(net.replies[2] == cycle + cycle, "peer reply mismatch");
    if (faults) {
        std::string bytes;
        for (auto [time, dst, byte] : net.delivered)
            if (dst == 1) bytes += char(byte);
        check(bytes == "\r\n1\r\n11\r\n1\r\n" && net.lost == 1, "fault schedule");
        check(net.replies[1] == "LED ON\r\nLED ON\r\nLED ON\r\nLED ON\r\n" &&
              b.cpu->peripheral_state().logic[45] == 0, "faults did not reach firmware");
    } else {
        check(net.replies[1] == (action == Action::baseline ? cycle : "LED OFF\r\n") + cycle,
              "unexpected recovery response");
    }
    return std::tuple{net.trace[2], net.trace[0], net.trace[1], net.delivered};
}

int main(int argc, char** argv) {
    if (argc != 5) return 1;
    const auto control = run(argv[1], argv[3], Action::baseline);
    for (auto action : {Action::baseline, Action::faults, Action::disconnect, Action::pause, Action::reset}) {
        const auto expected = run(argv[1], argv[3], action);
        check(std::get<0>(expected) == std::get<0>(control) &&
              std::get<1>(expected) == std::get<1>(control), "unrelated trace changed");
        for (int i : {1, 2})
            check(run(argv[i], argv[i+2], action) == expected, "network replay drift");
    }
    Network full(argv[1], argv[3]);
    for (int i = 0; i < 65; ++i) full.send(1, '1', Fault::none);
    check(full.pending.size() == 64 && full.overflow == 1, "queue limit");
    full.send(2, '1', Fault::none);
    full.detach(1);
    full.advance(30);
    check(full.boards[2].cpu->peripheral_state().logic[45] == 0 && full.delivered.size() == 1,
          "saturated destination blocked peer");
    full.delivered.clear();
    full.send(2, '0', Fault::none);
    full.reset(0);
    full.advance(30);
    check(full.pending.empty() && full.delivered.empty(), "stale source packets");
    std::cout << "BOARD_NETWORK_PASS replay delay reorder drop duplicate flip overflow isolation\n";
}
