#pragma once
#include <algorithm>
#include <array>
#include <cstdint>
#include <limits>
#include <stdexcept>

namespace sim::timing {
using u32 = std::uint32_t;
using u64 = std::uint64_t;
constexpr u32 tim2 = 0x40000000, systick = 0xe000e010, nvic = 0xe000e100;
constexpr u32 icsr = 0xe000ed04, vtor = 0xe000ed08, shpr3 = 0xe000ed20;
constexpr u32 timer_irqs = 7u << 28;
constexpr u32 exti0_irq = 1u<<6, exti1_irq = 1u<<7, dma_irq = 1u<<11, supported_irqs = timer_irqs | (31u<<6) | dma_irq;
constexpr u32 exti = 0x40010400;
constexpr u64 never = std::numeric_limits<u64>::max();

struct VirtualClock {
    static constexpr u64 slots_per_us = 72;
    u64 slots{}, stop_at{};
    static constexpr u64 micros(u64 at) noexcept { return at / slots_per_us; }
    u64 now_us() const noexcept { return micros(slots); }
    u64 instruction_us() const noexcept { return micros(slots - 1); }
    u64 budget(u64 us) const {
        if (us > (never - slots) / slots_per_us) throw std::overflow_error("Virtual clock overflow");
        return us * slots_per_us;
    }
};

// Fractional divider. One instruction slot is 1/72 us. Preserve sub-tick
// phase across MMIO accesses, worker slices and exception boundaries.
struct Divider {
    u64 phase{};
    u64 ticks(u64 elapsed, u32 mhz, u64 divisor) {
        phase += elapsed * mhz;
        const auto n = phase / divisor;
        phase %= divisor;
        return n;
    }
    u64 delay(u64 ticks, u32 mhz, u64 divisor) const {
        return (ticks * divisor - phase + mhz - 1) / mhz;
    }
};

struct Timer {
    bool trigger{};
    u32 cr{}, cr2{}, dier{}, sr{}, ccer{}, cnt{}, psc{}, arr = 0xffff;
    u32 active_psc{}, active_arr = 0xffff;
    std::array<u32,2> ccmr{};
    std::array<u32,4> ccr{}, compare{};
    Divider divider;
    u32 mode(unsigned ch) const { return (ccmr[ch/2] >> (8*(ch%2))) & 255; }
    int previous_input = -1;
    bool capture(int level) {
        // Direct TI1, no filter or prescaler. Z/conflict breaks edge history.
        const bool armed = (cr&1) && (ccer&1) && mode(0)==1;
        const int old = previous_input;
        previous_input = armed ? level : -1;
        if (!armed || old<0 || level<0 || old==level || level==int(bool(ccer&2))) return false;
        if (sr&2) sr |= 1u<<9;
        sr |= 2;
        compare[0] = ccr[0] = cnt;
        return true;
    }
    bool pwm(unsigned ch) const {
        return (cr & 1) && active_arr && (ccer & (1u << (4*ch))) &&
               !(mode(ch) & 3) && (mode(ch) & 0x60) == 0x60;
    }
    bool level(unsigned ch) const {
        const bool invert = bool(mode(ch) & 0x10) != bool(ccer & (2u << (4*ch)));
        return (cnt < compare[ch]) != invert;
    }
    void update(bool software) {
        cnt = 0;
        if (software) divider.phase = 0;
        if (cr & 2) return; // UDIS
        trigger = (cr2 & 0x70)==0x20; // MMS=update
        active_psc = psc;
        active_arr = arr;
        compare = ccr;
        if (!software || !(cr & 4)) sr |= 1;
        if (!software && (cr & 8)) cr &= ~1u; // one pulse
    }
    u32 until_event() const {
        u32 delta = cnt <= active_arr ? active_arr+1-cnt : 65536-cnt;
        for (auto c : compare)
            if (c > cnt) delta = std::min(delta,c-cnt);
        return delta;
    }
    void advance(u32 ticks) {
        if (!ticks) return;
        const auto limit = cnt <= active_arr ? active_arr : 0xffffu;
        cnt += ticks;
        if (cnt > limit) update(false);
        for (unsigned i=0; i<4; ++i)
            if (!(mode(i)&3) && (cnt == compare[i] || (!cnt && compare[i] > active_arr)))
                sr |= 2u << i;
    }
    u32 read(u32 off) const {
        switch (off) {
        case 0: return cr;
        case 4: return cr2;
        case 0x0c: return dier;
        case 0x10: return sr;
        case 0x18: case 0x1c: return ccmr[(off-0x18)/4];
        case 0x20: return ccer;
        case 0x24: return cnt;
        case 0x28: return psc;
        case 0x2c: return arr;
        case 0x34: case 0x38: case 0x3c: case 0x40: return ccr[(off-0x34)/4];
        default: return 0;
        }
    }
    void write(u32 off,u32 val,u32 mask) {
        const u32 word = ((read(off) & ~mask) | val) & 0xffff;
        switch (off) {
        case 0: cr = word; if (!(cr & 0x80)) active_arr = arr; break;
        case 4: cr2 = word; break;
        case 0x0c: dier = word; break;
        case 0x10: sr &= word; break; // rc_w0
        case 0x14:
            if (val & 1) update(true);
            sr |= val & 0x1e;
            break;
        case 0x18: case 0x1c:
            ccmr[(off-0x18)/4] = word;
            for (unsigned i=0; i<4; ++i) if (!(mode(i)&8)) compare[i] = ccr[i];
            break;
        case 0x20: ccer = word; break;
        case 0x24: cnt = word; break;
        case 0x28: psc = word; break;
        case 0x2c: arr = word; if (!(cr & 0x80)) active_arr = arr; break;
        case 0x34: case 0x38: case 0x3c: case 0x40: {
            const auto ch = (off-0x34)/4;
            if (mode(ch)&3) break;
            ccr[ch] = word;
            if (!(mode(ch)&8)) compare[ch] = word;
            break;
        }
        }
    }
};

struct Timing {
    std::array<Timer,3> timers{};
    u32 enable{}, reset{}, mhz=8, ahb=1, tdiv=1;
    u32 ctrl{}, load{}, val{}, iser{}, pending{}, priority{}, system_priority{};
    u32 vector_base=0x08000000, active{}, entries{}, systick_entries{};
    static constexpr u32 uart_bit = 1u<<5; // IRQ37 in the second NVIC bank
    u32 iser1{}, pending1{}, uart_priority{}, uart_entries{};
    bool uart_line{}, dma_line{};
    u32 dma_priority{}, dma_entries{};
    std::array<u32,3> timer_entries{};
    u32 exti_imr{}, exti_rising{}, exti_falling{}, exti_pending{}, exti_priority{}, exti_entries{};
    u32 exti1_entries{};
    std::array<u32,3> extra_exti{};
    std::array<int,5> exti_level{-1,-1,-1,-1,-1};

    void sample_exti(int level, unsigned line=0) {
        auto& previous_level = exti_level[line];
        const auto bit = 1u<<line;
        if (level>=0 && previous_level>=0 && level!=previous_level &&
            ((level ? exti_rising : exti_falling) & exti_imr & bit)) {
            exti_pending |= bit;
            pending |= exti0_irq<<line;
        }
        previous_level = level;
    }
    Divider sys;
    bool tick_pending{};
    u64 previous{}, next=never;

    void clock(u32 cfgr) {
        constexpr u32 div[] = {1,1,1,1,1,1,1,1,2,4,8,16,64,128,256,512};
        const auto pll_in = (cfgr & (1u<<16)) && !(cfgr & (1u<<17)) ? 8u : 4u;
        const auto mult = std::min(16u, ((cfgr >> 18)&15)+2);
        const auto rate = ((cfgr >> 2)&3)==2 ? pll_in*mult : 8u;
        const auto h = div[(cfgr>>4)&15];
        const auto apb = (cfgr>>8)&7;
        const auto td = h * (apb < 4 ? 1 : 1u << (apb-4));
        if (mhz != rate || ahb != h) sys.phase = 0;
        if (mhz != rate || tdiv != td) for (auto& t : timers) t.divider.phase = 0;
        mhz=rate; ahb=h; tdiv=td;
    }
    bool accessible(unsigned i) const { return (enable & ~reset) & (1u << i); }
    void pend_lines() {
        if (active!=27 && dma_line) pending |= dma_irq;
        if (active!=53 && uart_line) pending1 |= uart_bit;
        for (unsigned i=0; i<5; ++i)
            if (active!=22+i && (exti_pending & exti_imr & (1u<<i))) pending |= exti0_irq<<i;
        for (unsigned i=0; i<3; ++i) {
            const auto& t = timers[i];
            if (active != 44+i && accessible(i) && (t.sr & t.dier & 31))
                pending |= 1u << (28+i);
        }
    }
    // Called at the next compare, wrap, register access, or end of a slice.
    void advance(u64 now) {
        const auto dt = now-previous;
        previous=now;
        next=never;
        if ((ctrl&1) && (val || load)) {
            const u64 divisor = VirtualClock::slots_per_us*ahb*((ctrl&4) ? 1 : 8);
            const auto ticks = sys.ticks(dt,mhz,divisor);
            if (ticks) {
                val = (val ? val : load+1) - static_cast<u32>(ticks);
                if (!val) {
                    ctrl |= 1u<<16;
                    if (ctrl&2) tick_pending=true;
                }
            }
            if (val || load) next=now+sys.delay(val ? val : load+1,mhz,divisor);
        }
        for (unsigned i=0; i<3; ++i) {
            auto& t=timers[i];
            if (!accessible(i) || !(t.cr&1) || !t.active_arr) continue;
            const auto scale = VirtualClock::slots_per_us*tdiv;
            t.advance(static_cast<u32>(t.divider.ticks(dt,mhz,scale*(t.active_psc+1))));
            if ((t.cr&1) && t.active_arr)
                next=std::min(next,now+t.divider.delay(t.until_event(),mhz,scale*(t.active_psc+1)));
        }
        pend_lines();
    }
    u32 rank(u32 id) const {
        if (id>=24 && id<=27) return (dma_priority>>(8*(id-24)))&0xf0;
        if (id==53) return uart_priority>>8;
        if (id==22) return (exti_priority>>16)&0xf0;
        if (id==23) return exti_priority>>24;
        return (id==15 ? system_priority >> 24 : priority >> (8*(id-44))) & 0xf0;
    }
    u32 candidate() const {
        if (active) return 0;
        u32 best = tick_pending ? 15 : 0;
        if ((iser & pending & exti0_irq) && (!best || rank(22)<rank(best))) best=22;
        if ((iser & pending & exti1_irq) && (!best || rank(23)<rank(best))) best=23;
        for (unsigned id=24; id<=26; ++id)
            if ((iser & pending & (1u<<(id-16))) && (!best || rank(id)<rank(best))) best=id;
        if ((iser & pending & dma_irq) && (!best || rank(27)<rank(best))) best=27;
        for (u32 i=44; i<=46; ++i)
            if ((iser & pending & (1u << (i-16))) && (!best || rank(i)<rank(best))) best=i;
        if ((iser1 & pending1 & uart_bit) && (!best || rank(53)<rank(best))) best=53;
        return best;
    }
    void enter(u32 id) {
        active = id;
        ++entries;
        if (id==15) { tick_pending=false; ++systick_entries; }
        else if (id==22) { pending &= ~exti0_irq; ++exti_entries; }
        else if (id==23) { pending &= ~exti1_irq; ++exti1_entries; }
        else if (id>=24 && id<=26) { pending &= ~(1u<<(id-16)); ++extra_exti[id-24]; }
        else if (id==27) { pending &= ~dma_irq; ++dma_entries; }
        else if (id==53) { pending1 &= ~uart_bit; ++uart_entries; }
        else { pending &= ~(1u<<(id-16)); ++timer_entries[id-44]; }
    }
    u32 read(u32 addr) {
        if (addr < tim2+0xc00 && addr>=tim2) {
            const auto index = (addr-tim2)/0x400;
            return accessible(index) ? timers[index].read(addr&0x3ff) : 0;
        }
        switch (addr) {
        case 0x4002101c: return enable;
        case 0x40021010: return reset;
        case systick: { const auto result=ctrl; ctrl &= 7; return result; }
        case systick+4: return load;
        case systick+8: return val;
        case nvic: case nvic+0x80: return iser;
        case nvic+0x100: case nvic+0x180: return pending;
        case exti: return exti_imr;
        case exti+8: return exti_rising;
        case exti+12: return exti_falling;
        case exti+20: return exti_pending;
        case nvic+0x200: return active>=16 && active<48 ? 1u<<(active-16) : 0;
        case nvic+0x204: return active==53 ? uart_bit : 0;
        case nvic+4: case nvic+0x84: return iser1;
        case nvic+0x104: case nvic+0x184: return pending1;
        case nvic+0x308: return dma_priority;
        case nvic+0x324: return uart_priority;
        case nvic+0x304: return exti_priority;
        case nvic+0x31c: return priority;
        case icsr: return active | (tick_pending ? 1u<<26 : 0) | (candidate()<<12);
        case vtor: return vector_base;
        case shpr3: return system_priority;
        default: return 0;
        }
    }
    void write(u32 addr,u32 value,u32 mask) {
        const auto merge = [&](u32 old){return (old & ~mask) | value;};
        if (addr>=tim2 && addr<tim2+0xc00) {
            const auto i=(addr-tim2)/0x400;
            if (accessible(i)) timers[i].write(addr&0x3ff,value,mask);
            return;
        }
        switch (addr) {
        case 0x4002101c: enable=merge(enable); break;
        case 0x40021010:
            reset=merge(reset);
            for (unsigned i=0;i<3;++i) if (reset&(1u<<i)) timers[i]=Timer{};
            break;
        case systick:
            if ((ctrl ^ merge(ctrl))&4) sys.phase=0;
            ctrl=(ctrl&0x10000)|(merge(ctrl)&7);
            break;
        case systick+4: load=merge(load)&0xffffff; break;
        case systick+8: val=0; sys.phase=0; ctrl&=7; break;
        case exti: exti_imr=merge(exti_imr)&31; break;
        case exti+8: exti_rising=merge(exti_rising)&31; break;
        case exti+12: exti_falling=merge(exti_falling)&31; break;
        case exti+16: exti_pending|=value&exti_imr; break;
        case exti+20: exti_pending&=~value; break;
        case nvic+0x304: exti_priority=merge(exti_priority)&0xf0f00000; break;
        case nvic: iser|=value&supported_irqs; break;
        case nvic+0x80: iser&=~value; break;
        case nvic+0x100: pending|=value&supported_irqs; break;
        case nvic+0x180: pending&=~value; break;
        case nvic+0x31c: priority=merge(priority)&0xf0f0f0; break;
        case nvic+4: iser1|=value&uart_bit; break;
        case nvic+0x84: iser1&=~value; break;
        case nvic+0x104: pending1|=value&uart_bit; break;
        case nvic+0x184: pending1&=~value; break;
        case nvic+0x308: dma_priority=merge(dma_priority)&0xf0f0f0f0; break;
        case nvic+0x324: uart_priority=merge(uart_priority)&0xf000; break;
        case icsr:
            if (value&(1u<<25)) tick_pending=false;
            if (value&(1u<<26)) tick_pending=true;
            break;
        case vtor: vector_base=merge(vector_base)&0xffffff80; break;
        case shpr3: system_priority=merge(system_priority)&0xf0000000; break;
        }
    }
};
} // namespace sim::timing
