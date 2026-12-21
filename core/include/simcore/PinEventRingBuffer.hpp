#pragma once

#include <array>
#include <atomic>
#include <cstddef>
#include <type_traits>

namespace sim {

// Single producer / single consumer. The extra slot distinguishes full
// from empty, so exactly Capacity values fit. No overwriting on overflow.
template<typename T, std::size_t Capacity>
class PinEventRingBuffer final {
    static_assert(Capacity > 0 && Capacity + 1 > Capacity);
    static_assert(std::is_nothrow_copy_assignable_v<T>);
    static_assert(std::atomic<std::size_t>::is_always_lock_free);
    static constexpr std::size_t next(std::size_t pos) noexcept {
        return pos == Capacity ? 0 : pos + 1;
    }
    std::array<T, Capacity + 1> slots_{};
    alignas(64) std::atomic<std::size_t> write_{0};
    alignas(64) std::atomic<std::size_t> read_{0};
public:
    static constexpr std::size_t capacity() noexcept { return Capacity; }

    [[nodiscard]] bool try_push(const T& value) noexcept {
        const auto w = write_.load(std::memory_order_relaxed);
        const auto following = next(w);
        if (following == read_.load(std::memory_order_acquire)) return false;
        slots_[w] = value;
        write_.store(following, std::memory_order_release);
        return true;
    }

    [[nodiscard]] bool try_pop(T& out) noexcept {
        const auto r = read_.load(std::memory_order_relaxed);
        if (r == write_.load(std::memory_order_acquire)) return false;
        out = slots_[r];
        read_.store(next(r), std::memory_order_release);
        return true;
    }
};

} // namespace sim
