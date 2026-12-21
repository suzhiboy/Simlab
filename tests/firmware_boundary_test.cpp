#include <simcore/UnicornBackend.hpp>

#include <chrono>
#include <filesystem>
#include <fstream>
#include <iostream>
#include <iterator>
#include <random>
#include <stdexcept>
#include <vector>

namespace fs = std::filesystem;
using Bytes = std::vector<char>;

struct Scratch {
    fs::path dir;
    explicit Scratch(fs::path path) : dir(path) {
        if (!fs::create_directory(dir)) throw std::runtime_error("Scratch directory already exists");
    }
    ~Scratch() {
        std::error_code ignored;
        for (auto name : {"case.elf", "case.bin"}) fs::remove(dir / name, ignored);
        fs::remove(dir, ignored);
    }
};

int main(int argc, char** argv) {
    if (argc != 3) return 2;
    constexpr unsigned seed = 2502;
    std::mt19937 random(seed);
    using Clock = std::chrono::steady_clock;
    Scratch scratch("firmware-check-" + std::to_string(Clock::now().time_since_epoch().count()));
    sim::UnicornBackend backend;
    unsigned count = 0;
    try {
        for (int index : {1, 2}) {
            const fs::path source(argv[index]);
            std::ifstream input(source, std::ios::binary);
            Bytes original(std::istreambuf_iterator<char>{input}, {});
            if (original.size() < 52) throw std::runtime_error("Missing seed image");
            backend.load_firmware(source);
            backend.step_us(100);
            auto before = backend.debug_snapshot();
            auto vectors = backend.debug_read_memory(0x08000000, 8);
            auto file = scratch.dir / (index == 1 ? "case.elf" : "case.bin");
            auto reject = [&](const Bytes& bytes) {
                ++count;
                std::ofstream out(file, std::ios::binary);
                if (!bytes.empty()) out.write(bytes.data(), bytes.size());
                out.close();
                if (!out) throw std::runtime_error("Cannot write fixture");
                try {
                    backend.load_firmware(file);
                } catch (const std::runtime_error&) {
                    auto after = backend.debug_snapshot();
                    if (before.r != after.r || before.time_us != after.time_us ||
                        backend.debug_read_memory(0x08000000, 8) != vectors)
                        throw std::runtime_error("Failed load replaced active firmware");
                    return;
                }
                throw std::runtime_error("Accepted malformed fixture");
            };
            for (unsigned n = 0; n < 8; ++n) reject(Bytes(original.begin(), original.begin() + n));
            if (index == 1) reject(Bytes(original.begin(), original.begin() + 51));
            else reject(Bytes(65537, 0));
            auto deadline = Clock::now() + std::chrono::seconds(2);
            for (unsigned i = 0; i < 512 && Clock::now() < deadline; ++i) {
                Bytes sample = original;
                if (index == 1) {
                    if (i % 2) sample.resize(8 + random() % 44);
                    else sample[4 + random() % 2] = static_cast<char>(2 + random() % 254);
                } else {
                    if (i % 2) sample.resize(65537 + random() % 4096);
                    else sample[7] = static_cast<char>(9 + random() % 247);
                }
                reject(sample);
            }
            backend.step_us(100);
            if (backend.time_us() <= before.time_us) throw std::runtime_error("Cannot resume");
        }
    } catch (const std::exception& error) {
        std::cerr << "seed=" << seed << " case=" << count << " " << error.what() << '\n';
        return 1;
    }
    std::cout << "FIRMWARE_BOUNDARY_PASS seed=" << seed << " rejected=" << count << '\n';
}
