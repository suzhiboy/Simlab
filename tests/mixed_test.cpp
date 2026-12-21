#include <simcore/UnicornBackend.hpp>
#include <algorithm>
#include <cmath>
#include <iostream>
#include <stdexcept>
#include <vector>

namespace {
struct Point {
    double us, up, down;
};

void check(bool ok, const char* message) {
    if (!ok) throw std::runtime_error(message);
}

Point analytic(double us) {
    double down = 3.3 * std::exp(-us / 1000);
    return {us, 3.3 - down, down};
}

std::vector<Point> waveform(bool external) {
    std::vector<Point> points{analytic(0)};
    if (external) {
        Point p{};
        while (std::cin >> std::ws && !std::cin.eof()) {
            check(bool(std::cin >> p.us >> p.up >> p.down), "invalid trace row");
            check(std::isfinite(p.up) && std::isfinite(p.down), "invalid voltage");
            check(p.us > points.back().us && p.us - points.back().us <= 5.000001 &&
                  points.size() < 20000, "invalid ngspice time grid");
            points.push_back(p);
        }
        check(std::cin.eof() && std::abs(points.back().us - 6000) < 1e-6, "incomplete trace");
    } else {
        for (int t = 5; t <= 6000; t += 5) points.push_back(analytic(t));
    }
    return points;
}

Point interpolate(const std::vector<Point>& points, unsigned us) {
    const auto right = std::lower_bound(points.begin(), points.end(), us,
        [](Point p, unsigned t) { return p.us < t; });
    check(right != points.begin() && right != points.end(), "sampling outside trace");
    const auto left = right - 1;
    const double f = (us - left->us) / (right->us - left->us);
    return {double(us), std::lerp(left->up, right->up, f), std::lerp(left->down, right->down, f)};
}

void replay(const char* image, const std::vector<Point>& points, unsigned slice) {
    sim::UnicornBackend cpu;
    cpu.load_firmware(image);
    auto advance = [&](unsigned target) {
        while (cpu.time_us() < target)
            cpu.step_us(std::min<std::uint64_t>(slice, target - cpu.time_us()));
    };
    cpu.enable_logic_trace();
    cpu.set_pin_input(0, 1.65);
    check(cpu.peripheral_state().logic[0] == 1, "threshold equality must be high");
    cpu.set_pin_input(0, points.front().up);
    cpu.set_pin_input(1, points.front().down);
    unsigned crossing = 1;
    while (interpolate(points, crossing).up < 1.65) ++crossing;
    check(crossing == unsigned(std::ceil(1000 * std::log(2.0))), "unexpected threshold time");
    for (unsigned t : {crossing - 1, crossing}) {
        advance(t);
        (void)cpu.pop_pin_events();
        auto p = interpolate(points, t);
        cpu.set_pin_input(0, p.up);
        cpu.set_pin_input(1, p.down);
        auto edges = cpu.pop_pin_events();
        if (t < crossing) {
            check(edges.empty(), "early GPIO edge");
        } else {
            check(edges.size() == 2 && edges[0].time_us == t && edges[1].time_us == t &&
                  edges[0].pin == 0 && edges[1].pin == 1 &&
                  edges[0].resolved == 1 && edges[1].resolved == 0,
                  "GPIO transition order or timestamp");
        }
        auto s = cpu.peripheral_state();
        check(s.logic[0] == int(t == 694) && s.logic[1] == int(t == 693), "RC digital crossing");
    }
    for (unsigned i = 0; i < 5; ++i) {
        const unsigned t = 1004 + 1000 * i;
        advance(t - 1);
        check(cpu.peripheral_state().adc_count == i, "early ADC trigger");
        if (i == 1) {
            cpu.debug_pause();
            cpu.step_us(5000);
            check(cpu.time_us() == t - 1 && cpu.peripheral_state().adc_count == i, "paused ADC");
            cpu.debug_continue();
        }
        // Latch the endpoint voltage before executing the trigger's 1 us slot.
        auto sample = interpolate(points, t);
        const int mv = int(std::lround(sample.up * 1000));
        const int expected = int(std::lround(analytic(t).up * 1000));
        check(mv == expected && std::abs(sample.up - analytic(t).up) <= 1e-4, "sample error");
        cpu.set_analog_input(3, mv);
        cpu.step_us(1);
        auto s = cpu.peripheral_state();
        const unsigned code = (expected * 4095 + 1650) / 3300;
        check(cpu.time_us() == t && s.adc_count == i + 1 && s.adc_data == code &&
              s.dma_valid == i + 1 && s.dma_samples[i] == code, "ADC trigger or DMA mismatch");
    }
}
} // namespace

int main(int argc, char** argv) {
    bool external = argc == 4 && std::string_view(argv[3]) == "--trace";
    if (argc != 3 && !external) return 2;
    try {
        auto points = waveform(external);
        for (auto image : {argv[1], argv[2]})
            for (unsigned slice : {137u, 1000u}) replay(image, points, slice);
        std::cout << "MIXED_PASS " << (external ? "ngspice" : "analytic")
                  << " crossing=694us PA3=1004+1000*n ADC DMA pause ELF BIN\n";
    } catch (const std::exception& error) {
        std::cerr << "Mixed experiment stopped: " << error.what() << '\n';
        return 1;
    }
}
