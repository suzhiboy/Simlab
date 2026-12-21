#include "simcore/UnicornBackend.hpp"
#include "simcore/PinEventRingBuffer.hpp"

#include "Timing.hpp"
#include "SerialBuses.hpp"
#include <libelf.h>
#include <unicorn/unicorn.h>
#include <unicorn/arm.h>

#include <algorithm>
#include <array>
#include <bit>
#include <cmath>
#include <cstdint>
#include <cstring>
#include <fstream>
#include <limits>
#include <map>
#include <stdexcept>
#include <string>
#include <utility>

namespace sim {
std::unique_ptr<IMcuBackend> make_backend(Target target) { return std::make_unique<UnicornBackend>(target); }

namespace {
using u8 = std::uint8_t;
using u16 = std::uint16_t;
using u32 = std::uint32_t;
using u64 = std::uint64_t;
constexpr u32 flash = 0x08000000;
u32 flash_bytes(Target target) {
    switch (target) {
    case Target::F103C8: return 64 * 1024;
    case Target::F103CB: return 128 * 1024;
    }
    throw std::invalid_argument("Unknown STM32 target");
}
constexpr u32 ram = 0x20000000, ram_size = 20 * 1024;
constexpr u32 gpio_a = 0x40010800, gpio_stride = 0x400;
constexpr u32 usart = 0x40013800, rcc = 0x40021000;
constexpr u32 adc1 = 0x40012400, adc_clock = 1u<<9;
constexpr u32 dma1 = 0x40020000;
using timing::VirtualClock;
constexpr u32 pin_mask = 0xffff;
constexpr u32 afio_mapr = 0x40010004, afio_enable = 1, remap_tx = 1u << 2;
constexpr u32 serial_enable = 1u << 14;
constexpr u32 ue = 1u << 13, te = 1u << 3, re = 1u << 2;
constexpr u32 port_enable(u32 index) { return 1u << (2 + index); }

void check(uc_err error, const char* operation) {
    if (error != UC_ERR_OK)
        throw std::runtime_error(std::string(operation) + ": " + uc_strerror(error));
}

bool in_range(u64 addr, u64 length, u64 start, u64 size) {
    return addr >= start && addr - start <= size && length <= size - (addr - start);
}
u32 little32(const u8* data) noexcept {
    return u32(data[0]) | (u32(data[1]) << 8) |
           (u32(data[2]) << 16) | (u32(data[3]) << 24);
}

std::vector<u8> read_image(const std::filesystem::path& path) {
    std::ifstream file(path, std::ios::binary | std::ios::ate);
    if (!file) throw std::runtime_error("Cannot open firmware");
    const auto n = static_cast<std::streamoff>(file.tellg());
    if (n < 8 || n > 64LL * 1024 * 1024)
        throw std::runtime_error("Firmware must be between 8 bytes and 64 MiB");
    std::vector<u8> data(static_cast<std::size_t>(n));
    file.seekg(0);
    if (!file.read(reinterpret_cast<char*>(data.data()), n))
        throw std::runtime_error("Incomplete firmware read");
    return data;
}

struct EngineCloser {
    void operator()(uc_engine* e) const noexcept { uc_close(e); }
};
struct ElfCloser {
    void operator()(Elf* e) const noexcept { elf_end(e); }
};
// Polling model for an installed, functional HSE. Oscillators settle immediately.
// These readiness flags do not change the fixed instruction budget in step().
struct ClockControl {
    static constexpr u32 hsi = 1u, hse = 1u << 16, pll = 1u << 24;
    static constexpr u32 pll_config = 0x003f0000;
    u32 cr = 0x83, cfgr = 0, flash_acr = 0x30;

    void update(u32 new_cr, u32 new_cfgr) noexcept {
        const auto current = (cfgr >> 2) & 3u;
        // Active SYSCLK and its upstream oscillator cannot be switched off.
        if (cr & pll) new_cfgr = (new_cfgr & ~pll_config) | (cfgr & pll_config);
        const u32 source = (new_cfgr & (1u << 16)) ? hse : hsi;
        const u32 keep = current == 2 ? pll | source : (current == 1 ? hse : hsi);
        cr = (new_cr & 0x010d00f9u) | keep;
        cr |= (cr & (hsi | hse)) << 1;
        if ((cr & pll) && (cr & source)) cr |= pll << 1;
        const auto requested = new_cfgr & 3u;
        const u32 target = requested == 2 ? pll : (requested == 1 ? hse : hsi);
        const bool ready = requested != 3 && (cr & (target << 1));
        cfgr = (new_cfgr & 0x077ffff3u) | ((ready ? requested : current) << 2);
    }
};

struct Port {
    u32 crl = 0x44444444, crh = 0x44444444, odr = 0;


    u32 config(unsigned pin) const noexcept {
        return ((pin < 8 ? crl : crh) >> ((pin % 8) * 4)) & 15u;
    }
    bool alternate_output(unsigned pin) const noexcept {
        const u32 mode = config(pin);
        return (mode & 3u) && (mode & 8u);
    }
    // A GPIO drives only general-purpose outputs. A high open drain is released.
    u32 output_mask() const noexcept {
        u32 result = 0;
        for (unsigned pin = 0; pin < 16; ++pin) {
            const auto mode = config(pin);
            const auto bit = 1u << pin;
            if ((mode & 3u) && !(mode & 8u) && !((mode & 4u) && (odr & bit)))
                result |= bit;
        }
        return result;
    }
};

template<typename T, std::size_t N>
std::vector<T> drain(PinEventRingBuffer<T, N>& queue) {
    std::vector<T> result;
    T item{};
    while (queue.try_pop(item)) result.push_back(item);
    return result;
}
} // namespace

struct UnicornBackend::Impl {
    const u32 flash_size;
    bool guest_range(u64 addr, u64 length) const noexcept {
        return in_range(addr, length, flash, flash_size) || in_range(addr, length, ram, ram_size);
    }

    std::unique_ptr<uc_engine, EngineCloser> cpu;
    std::array<uc_hook, 4> hooks{};
    timing::Timing time;
    std::array<u32,3> driven_mask{}, high_mask{};
    struct Contact {
        unsigned previous{}, target{};
        u64 start{}, duration{};
        unsigned sample(u64 now) const noexcept {
            // Four transitions over the requested interval, frozen with the CPU.
            if (!duration || now-start >= duration) return target;
            return ((now-start)*4/duration)%2 ? previous : target;
        }
    };
    std::array<Contact,48> external{};
    // Zero means disconnected. Other entries encode millivolts + 1.
    std::array<unsigned,48> analog{};
    struct Adc {
        u32 sr{}, cr1{}, cr2{}, smpr1{}, smpr2{}, sqr1{}, sqr2{}, sqr3{}, data{}, count{};
        int mv = -1;
    } adc;
    u32 ahbenr = 0x14;
    struct DmaChannel {
        u32 flags{}, ccr{}, remaining{}, peripheral{}, memory{}, initial{}, offset{};
        u32 half_entries{}, full_entries{};
        bool wrapped{};
    } dma;

    // DMA1 channel 1 supports ADC1 requests and bounded memory copies.
    void transfer(bool memory_copy) noexcept {
        if (!(ahbenr&1) || !(dma.ccr&1) || !dma.remaining ||
            bool(dma.ccr&0x4000)!=memory_copy) return;
        if (!memory_copy && (dma.peripheral!=adc1+0x4c || (dma.ccr&0x10))) return;
        const auto pw = 1u<<((dma.ccr>>8)&3);
        const auto mw = 1u<<((dma.ccr>>10)&3);
        do {
            const u64 pa = dma.peripheral + u64(dma.offset)*((dma.ccr&64) ? pw : 0);
            const u64 ma = dma.memory + u64(dma.offset)*((dma.ccr&128) ? mw : 0);
            const bool reverse = dma.ccr&16;
            const auto source = reverse ? ma : pa;
            const auto dest = reverse ? pa : ma;
            const auto size = reverse ? mw : pw;
            const auto width = reverse ? pw : mw;
            u32 data=0;
            bool valid = width<=4 && size<=4 && source<=0xffffffff && dest<=0xffffffff &&
                !(source%size) && !(dest%width) && in_range(static_cast<u32>(dest),width,ram,ram_size);
            if (valid && memory_copy) {
                valid = guest_range(static_cast<u32>(source),size) &&
                    uc_mem_read(cpu.get(),source,&data,size)==UC_ERR_OK;
            } else if (valid) {
                data = size==1 ? adc.data&255 : adc.data;
            }
            if (!valid || uc_mem_write(cpu.get(),dest,&data,width)!=UC_ERR_OK) {
                dma.flags |= 9;
                dma.ccr &= ~1u;
                return;
            }
            if (!memory_copy) adc.sr &= ~2u;
            ++dma.offset;
            if (--dma.remaining==dma.initial/2) dma.flags |= 5;
            if (!dma.remaining) {
                dma.flags |= 3;
                if (!memory_copy && (dma.ccr&32)) {
                    dma.wrapped = true;
                    dma.remaining = dma.initial;
                    dma.offset = 0;
                }
                break;
            }
        } while (memory_copy);
    }

    void convert_adc() noexcept {
        const auto ch = adc.sqr3 & 31;
        const auto pin = ch<8 ? ch : (ch<10 ? ch+8 : ch+22);
        adc.mv = -1;
        if (ch<16 && ports[pin/16].config(pin%16)==0) {
            const auto digital = logic(pin);
            const int input = static_cast<int>(analog[pin])-1;
            if (digital==-1) adc.mv = input;
            else if (digital>=0 && (input<0 || input==3300*digital)) adc.mv = 3300*digital;
        }
        const auto code = (std::max(adc.mv,0)*4095+1650)/3300;
        adc.data = (adc.cr2 & (1u<<11)) ? code<<4 : code;
        ++adc.count;
        adc.sr |= 0x12; // STRT and EOC, conversion is instantaneous.
        if (adc.cr2&256) transfer(false);
    }
    std::array<u64,48> groups{};
    struct Generator {
        unsigned pin{};
        u64 period{}, high{};
        u64 next(u64 at) const {
            if (!high || high==period) return timing::never;
            const auto phase = at%period;
            return at-phase+(phase<high ? high : period);
        }
    } generator;
    unsigned drive_mask(unsigned pin, u64 at) const noexcept {
        const auto port = pin/16, bit = 1u<<(pin%16);
        auto mask = external[pin].sample(at);
        if (generator.period && pin==generator.pin)
            mask |= (at%generator.period<generator.high) ? 2 : 1;
        if (driven_mask[port]&bit) mask |= (high_mask[port]&bit) ? 2 : 1;
        if (ports[port].config(pin%16)==8)
            mask |= (ports[port].odr&bit) ? 8 : 4;
        return mask;
    }
    int logic(unsigned pin) const noexcept { return logic_at(pin, clock.slots); }
    int logic_at(unsigned pin, u64 at) const noexcept {
        auto mask=drive_mask(pin,at);
        for (auto others=groups[pin]; others; others &= others-1)
            mask |= drive_mask(std::countr_zero(others),at);
        const auto drive = (mask&3) ? mask&3 : mask>>2;
        return drive==3 ? -2 : static_cast<int>(drive)-1;
    }
    bool tracing = false;
    u32 exti_port = 0;
    std::array<int,48> last_logic{};
    u64 next_contact = std::numeric_limits<u64>::max();

    void observe(u64 at) noexcept {
        for (unsigned line=0; line<5; ++line) {
            const auto port = (exti_port>>(4*line))&15;
            const bool digital = port<3 && ports[port].config(line)!=0;
            time.sample_exti(digital ? logic_at(port*16+line,at) : -1,line);
        }
        const auto cfg = ports[0].config(6);
        const bool routed = time.accessible(1) && !(mapr&(3u<<10)) && (cfg==4 || cfg==8);
        if (time.timers[1].capture(routed ? logic_at(6,at) : -1)) time.pend_lines();
        if (!tracing) return;
        for (unsigned i=0; i<48; ++i) {
            const auto level = logic_at(i,at);
            if (last_logic[i]==level) continue;
            last_logic[i] = level;
            if (!edges.try_push({VirtualClock::micros(at),static_cast<u16>(i),false,false,
                                 static_cast<std::int8_t>(level),sequence++}))
                stop("Logic trace buffer full");
        }
    }
    void schedule_contacts(u64 at) noexcept {
        next_contact = generator.next(at);
        for (const auto& c : external) {
            if (at-c.start >= c.duration) continue;
            const auto interval = c.duration/4;
            next_contact = std::min(next_contact,c.start+((at-c.start)/interval+1)*interval);
        }
    }
    u32 idr(unsigned port) const noexcept {
        u32 value=0;
        for (unsigned i=0; i<16; ++i)
            if (ports[port].config(i)!=0 && logic(port*16+i)==1) value |= 1u<<i;
        return value;
    }
    bool returning=false, sleeping=false;
    u32 dispatch=0;
    enum class RunState { running, paused, breakpoint, step, sleeping };
    RunState state = RunState::running;
    std::vector<u32> breakpoints;
    // An IRQ may execute before the instruction we just stopped on.
    std::optional<u32> bypass;

    bool at_breakpoint(u32 pc) const noexcept {
        return !breakpoints.empty() && std::binary_search(breakpoints.begin(),breakpoints.end(),pc);
    }
    std::array<Port, 3> ports{};
    PinEventRingBuffer<PinEvent, 65536> edges;
    PinEventRingBuffer<UartEvent, 16384> tx;
    PinEventRingBuffer<u8, 4096> rx;
    std::map<std::string, u32, std::less<>> symbols;
    u32 brr = 0, cr1 = 0, cr2 = 0, cr3 = 0, apb2enr = 0;
    ClockControl clocks;
    SerialBuses bus;
    u32 apb2rstr = 0, mapr = 0, blocked_access = 0, dropped_tx = 0;
    AccessLog incidents{};
    UartIncident first_uart{};
    u64 sent_tx = 0;
    u64 read_rx = 0, dropped_rx = 0;
    void discard_rx() noexcept {
        if (rx_ready) ++dropped_rx;
        rx_ready = false;
        while (rx.try_pop(rx_byte)) ++dropped_rx;
    }
    VirtualClock clock;
    u64 sequence{};
    u8 rx_byte = 0;
    bool rx_ready = false;
    const char* fault = nullptr;

    Impl(const std::filesystem::path& path, Target target) : flash_size(flash_bytes(target)) {
        auto raw = read_image(path);
        uc_engine* opened = nullptr;
        check(uc_open(UC_ARCH_ARM, static_cast<uc_mode>(UC_MODE_THUMB | UC_MODE_MCLASS),
                      &opened), "uc_open");
        cpu.reset(opened);
        check(uc_ctl_set_cpu_model(cpu.get(), UC_CPU_ARM_CORTEX_M3), "Cortex-M3");
        check(uc_mem_map(cpu.get(), flash, flash_size, UC_PROT_READ | UC_PROT_EXEC), "flash map");
        check(uc_mem_map(cpu.get(), ram, ram_size, UC_PROT_ALL), "SRAM map");
        for (u32 page : {0x40000000u, 0x40005000u, 0xe000e000u, 0x40010000u, 0x40011000u, 0x40012000u, 0x40013000u, 0x40020000u, 0x40021000u, 0x40022000u})
            check(uc_mem_map(cpu.get(), page, 4096, UC_PROT_READ | UC_PROT_WRITE), "MMIO map");

        // Track the loaded bytes, rather than merely checking whether Reset_Handler
        // happens to land somewhere in a mapped but uninitialized flash page.
        std::vector<u8> present(flash_size);
        auto load_segment = [&](u32 addr, const u8* bytes, std::size_t len) {
            if (len == 0) return;
            if (!guest_range(addr, len)) throw std::runtime_error("Segment exceeds target memory");
            check(uc_mem_write(cpu.get(), addr, bytes, len), "load segment");
            if (addr >= flash && addr < flash + flash_size)
                std::fill_n(present.begin() + (addr - flash), len, true);
        };
        if (std::memcmp(raw.data(), "\x7f" "ELF", 4) == 0) {
            if (elf_version(EV_CURRENT) == EV_NONE) throw std::runtime_error("libelf init failed");
            std::unique_ptr<Elf, ElfCloser> elf(
                elf_memory(reinterpret_cast<char*>(raw.data()), raw.size()));
            if (!elf) throw std::runtime_error("Cannot parse ELF");
            auto* eh = elf32_getehdr(elf.get());
            if (!eh || eh->e_ident[EI_CLASS] != ELFCLASS32 || eh->e_ident[EI_DATA] != ELFDATA2LSB ||
                eh->e_type != ET_EXEC || eh->e_machine != EM_ARM || !eh->e_phnum ||
                eh->e_phentsize != sizeof(Elf32_Phdr) ||
                !in_range(eh->e_phoff, u64(eh->e_phnum) * sizeof(Elf32_Phdr), 0, raw.size()))
                throw std::runtime_error("Expected a valid little-endian ARM ELF32 executable");
            auto* ph = elf32_getphdr(elf.get());
            if (!ph) throw std::runtime_error("Missing ELF program headers");
            for (unsigned i = 0; i < eh->e_phnum; ++i) {
                const auto& p = ph[i];
                if (p.p_type != PT_LOAD || p.p_memsz == 0) continue;
                if (p.p_filesz > p.p_memsz ||
                    !in_range(p.p_offset, p.p_filesz, 0, raw.size()) ||
                    !guest_range(p.p_vaddr, p.p_memsz))
                    throw std::runtime_error("Invalid ELF PT_LOAD bounds");
                // The flash load image contains initializers for .data; the
                // firmware's reset handler copies these to SRAM when required.
                const u32 lma = p.p_paddr ? p.p_paddr : p.p_vaddr;
                load_segment(lma, raw.data() + p.p_offset, p.p_filesz);
            }
            read_symbols(elf.get());
        } else {
            if (path.extension() == ".elf" || path.extension() == ".ELF")
                throw std::runtime_error("Missing ELF magic");
            if (raw.size() > flash_size) throw std::runtime_error("BIN exceeds target flash");
            load_segment(flash, raw.data(), raw.size());
        }

        if (!std::all_of(present.begin(), present.begin() + 8, [](bool p) { return p; }))
            throw std::runtime_error("Missing initial vector table at 0x08000000");
        std::array<u8, 8> vector{};
        check(uc_mem_read(cpu.get(), flash, vector.data(), vector.size()), "read reset vectors");
        const u32 sp = little32(vector.data()), reset = little32(vector.data() + 4);
        const u32 pc = reset & ~1u;
        if (sp <= ram || sp > ram + ram_size || (sp & 3u))
            throw std::runtime_error("Initial stack pointer is outside SRAM or unaligned");
        if (!(reset & 1u) || !in_range(pc, 2, flash, flash_size) ||
            !present[pc - flash] || !present[pc - flash + 1])
            throw std::runtime_error("Invalid Thumb Reset_Handler vector");
        check(uc_reg_write(cpu.get(), UC_ARM_REG_MSP, &sp), "write MSP");
        check(uc_reg_write(cpu.get(), UC_ARM_REG_SP, &sp), "write SP");
        check(uc_reg_write(cpu.get(), UC_ARM_REG_PC, &reset), "write Reset_Handler");
        check(uc_hook_add(cpu.get(), &hooks[0], UC_HOOK_CODE,
                          reinterpret_cast<void*>(&on_code), this, 1, 0), "instruction hook");
        check(uc_hook_add(cpu.get(), &hooks[1], UC_HOOK_MEM_READ | UC_HOOK_MEM_WRITE,
                          reinterpret_cast<void*>(&on_mem), this, 0x40000000, 0x40022fff),
              "MMIO hook");
        check(uc_hook_add(cpu.get(), &hooks[2], UC_HOOK_MEM_READ | UC_HOOK_MEM_WRITE,
                          reinterpret_cast<void*>(&on_mem), this, 0xe000e000, 0xe000efff), "system hook");
        check(uc_hook_add(cpu.get(), &hooks[3], UC_HOOK_INTR,
                          reinterpret_cast<void*>(&on_interrupt), this, 1, 0), "return hook");
    }

    void read_symbols(Elf* elf) {
        for (Elf_Scn* scn = nullptr; (scn = elf_nextscn(elf, scn)) != nullptr;) {
            const auto* sh = elf32_getshdr(scn);
            if (!sh || (sh->sh_type != SHT_SYMTAB && sh->sh_type != SHT_DYNSYM)) continue;
            Elf_Data* data = elf_getdata(scn, nullptr);
            if (!data || !data->d_buf || sh->sh_entsize != sizeof(Elf32_Sym)) continue;
            const auto* bytes = static_cast<const u8*>(data->d_buf);
            for (std::size_t k = 0; k + sizeof(Elf32_Sym) <= data->d_size; k += sizeof(Elf32_Sym)) {
                Elf32_Sym sym{};
                std::memcpy(&sym, bytes + k, sizeof(sym));
                if (!sym.st_name || sym.st_shndx == SHN_UNDEF) continue;
                const char* name = elf_strptr(elf, sh->sh_link, sym.st_name);
                if (name && *name) symbols.emplace(name, sym.st_value);
            }
        }
    }

    void stop(const char* why) noexcept {
        fault = why;
        (void)uc_emu_stop(cpu.get());
    }
    // Process a fixed number of instruction slots. This is a deterministic
    // nominal 72 MHz, one-instruction-per-slot model, not cycle-accurate timing.
    static void on_interrupt(uc_engine* uc, u32, void* opaque) noexcept {
        auto& self = *static_cast<Impl*>(opaque);
        u32 pc=0;
        uc_reg_read(uc,UC_ARM_REG_PC,&pc);
        // Unicorn reports ARMv7-M EXC_RETURN as an internal exception.
        if (self.time.active && pc == 0xfffffff8u) {
            self.returning = true;
            uc_emu_stop(uc);
        } else self.stop("Unhandled Cortex-M exception");
    }
    bool interrupt_allowed(u32 id) const noexcept {
        u32 primask=0, basepri=0, faultmask=0;
        uc_reg_read(cpu.get(),UC_ARM_REG_PRIMASK,&primask);
        uc_reg_read(cpu.get(),UC_ARM_REG_BASEPRI,&basepri);
        uc_reg_read(cpu.get(),UC_ARM_REG_FAULTMASK,&faultmask);
        return !primask && !faultmask && (!basepri || time.rank(id)<basepri);
    }
    static void on_code(uc_engine* uc, u64 address, u32, void* opaque) noexcept {
        auto& self = *static_cast<Impl*>(opaque);
        if (self.clock.slots >= self.clock.stop_at) { uc_emu_stop(uc); return; }
        if (self.clock.slots >= std::min(self.time.next,self.next_contact)) self.advance(self.clock.slots);
        if (self.time.tick_pending || (self.time.pending & self.time.iser) || (self.time.pending1 & self.time.iser1)) {
            const auto id=self.time.candidate();
            if (id && self.interrupt_allowed(id)) {
                self.dispatch=id;
                uc_emu_stop(uc);
                return;
            }
        }
        const auto pc = static_cast<u32>(address) & ~1u;
        if (self.bypass == pc) self.bypass.reset();
        else if (self.at_breakpoint(pc)) {
            self.state = RunState::breakpoint;
            uc_emu_stop(uc);
            return;
        }
        ++self.clock.slots;
    }
    // F103C8 default routes. Suppress unsupported remaps instead of driving the wrong pin.
    static constexpr unsigned routes[3][4]={{0,1,2,3},{6,7,16,17},{22,23,24,25}};
    static constexpr u32 remap_masks[3]={3u<<8,3u<<10,1u<<12};

    void refresh_outputs(u64 at) noexcept {
        for (unsigned port=0;port<3;++port) {
            const auto& p=ports[port];
            auto driven=p.output_mask();
            auto high=driven & p.odr;
            for (unsigned i=0;i<3;++i) {
                const auto& timer=time.timers[i];
                if (!time.accessible(i) || !(timer.cr&1) || (mapr&remap_masks[i])) continue;
                for (unsigned ch=0;ch<4;++ch) {
                    const auto pin=routes[i][ch];
                    if (pin/16!=port || !timer.pwm(ch) || !p.alternate_output(pin%16)) continue;
                    const bool level=timer.level(ch);
                    if (level && (p.config(pin%16)&4)) continue;
                    const auto bit=1u<<(pin%16);
                    driven |= bit;
                    if (level) high |= bit;
                }
            }
            u32 changes=(driven_mask[port]^driven)|(high_mask[port]^high);
            driven_mask[port]=driven;
            high_mask[port]=high;
            while (changes) {
                const auto pin=std::countr_zero(changes);
                const auto bit=1u<<pin;
                changes &= changes-1;
                if (!edges.try_push({VirtualClock::micros(at),static_cast<u16>(port*16+pin),
                                     bool(high&bit),bool(driven&bit),2,sequence++})) {
                    stop("GPIO event ring full; use shorter simulation slices");
                    return;
                }
            }
        }
    }
    void update_dma_irq() noexcept {
        // ISR and CCR use matching TC, HT and TE bit positions.
        time.dma_line = (ahbenr & 1) && (dma.flags & dma.ccr & 14);
        if (time.dma_line && time.active!=27) time.pending |= timing::dma_irq;
    }
    void trigger_adc() noexcept {
        auto& pulse = time.timers[1].trigger;
        if (!pulse) return;
        pulse = false;
        // ADC1 regular group: EXTTRIG, EXTSEL=100 (TIM3 TRGO), ADON.
        if ((apb2enr & ~apb2rstr & adc_clock) && (adc.cr2 & 0x1e0001)==0x180001)
            convert_adc();
        update_dma_irq();
    }
    void advance(u64 now) noexcept {
        const bool due = time.next<=now;
        time.advance(now);
        trigger_adc();
        if (due) refresh_outputs(now);
        if (due || next_contact<=now) observe(now);
        if (next_contact<=now) schedule_contacts(now);
    }
    static bool timed(u32 addr) noexcept {
        return addr>=timing::systick || addr<timing::tim2+0xc00 || addr==rcc+0x10 || addr==rcc+0x1c ||
               (addr>=timing::exti && addr<=timing::exti+20);
    }
    bool accessible(u32 addr) noexcept {
        u32 enable = 0;
        if (addr >= gpio_a && addr < gpio_a + 3 * gpio_stride)
            enable = port_enable((addr - gpio_a) / gpio_stride);
        else if (addr >= usart && addr <= usart + 0x18) enable = serial_enable;
        else if (addr>=adc1 && addr<=adc1+0x4c) enable = adc_clock;
        else if (addr>=SerialBuses::spi && addr<SerialBuses::spi+0x400) enable=1u<<12;
        else if (addr>=SerialBuses::i2c && addr<SerialBuses::i2c+0x400)
            return (time.enable & ~time.reset & (1u<<21))!=0;
        else if (addr>=dma1 && addr<dma1+0x400) return ahbenr&1;
        else if (addr == afio_mapr || addr==afio_mapr+4 || addr==afio_mapr+8) enable = afio_enable;
        if (!enable || (apb2enr & ~apb2rstr & enable)) return true;
        blocked_access |= enable;
        return false;
    }
    void reset_peripherals(u32 asserted) noexcept {
        if (asserted & adc_clock) adc = Adc{};
        if (asserted & (1u<<12)) bus.port = {};
        if (asserted & afio_enable) {
            mapr = exti_port = 0;
            time.exti_level.fill(-1);
        }
        for (u32 i = 0; i < ports.size(); ++i) {
            if (!(asserted & port_enable(i))) continue;
            ports[i] = Port{};
        }
        if (asserted & serial_enable) {
            brr = cr1 = cr2 = cr3 = 0;
            discard_rx();
        }
    }
    bool tx_ready() const noexcept {
        return (cr1 & (ue | te)) == (ue | te) &&
               ((mapr & remap_tx) ? ports[1].alternate_output(6) : ports[0].alternate_output(9));
    }
    void record_uart(u32 address, u32 width, bool write, u32 value) noexcept {
        if (first_uart.width) return;
        u32 pc{};
        if (uc_reg_read(cpu.get(), UC_ARM_REG_PC, &pc) != UC_ERR_OK) pc = 0;
        first_uart = {clock.instruction_us(), pc & ~1u, address, value, width, write,
                      apb2enr, apb2rstr, mapr, ports[0].crh, ports[1].crl, cr1};
    }
    bool rx_enabled() const noexcept {
        return (apb2enr & ~apb2rstr & serial_enable) && (cr1 & (ue | re)) == (ue | re);
    }
    void fill_rx() noexcept {
        if (rx_enabled() && !rx_ready) rx_ready = rx.try_pop(rx_byte);
        time.uart_line = rx_enabled() && rx_ready && (cr1&32);
        if (time.uart_line && time.active!=53) time.pending1 |= timing::Timing::uart_bit;
    }
    u32 read_register(u32 addr, bool consume) noexcept {
        if (timed(addr)) {
            auto& capture = time.timers[1];
            if (consume && addr==timing::tim2+0x434 && time.accessible(1) && (capture.mode(0)&3))
                capture.sr &= ~2u;
            return time.read(addr);
        }
        if (!accessible(addr)) return 0;
        if (addr>=SerialBuses::i2c && addr<=SerialBuses::i2c+32)
            return bus.read_i2c(addr-SerialBuses::i2c,consume,clock.instruction_us());
        if (addr>=SerialBuses::spi && addr<=SerialBuses::spi+12)
            return bus.read_spi(addr-SerialBuses::spi,consume);
        if (addr >= gpio_a && addr < gpio_a + 3 * gpio_stride) {
            const auto& p = ports[(addr - gpio_a) / gpio_stride];
            switch ((addr - gpio_a) % gpio_stride) {
            case 0x00: return p.crl;
            case 0x04: return p.crh;
            case 0x08: {
                const auto i=(addr-gpio_a)/gpio_stride;
                return idr(i);
            }
            case 0x0c: return p.odr;
            default: return 0;
            }
        }
        switch (addr) {
        case usart: fill_rx(); return 0xc0u | (rx_ready ? 0x20u : 0u); // TXE, TC and RXNE
        case adc1: return adc.sr;
        case adc1+4: return adc.cr1;
        case adc1+8: return adc.cr2;
        case adc1+12: return adc.smpr1;
        case adc1+16: return adc.smpr2;
        case adc1+0x2c: return adc.sqr1;
        case adc1+0x30: return adc.sqr2;
        case adc1+0x34: return adc.sqr3;
        case adc1+0x4c:
            if (consume) adc.sr &= ~2u;
            return adc.data;
        case usart + 4: {
            fill_rx();
            if (!rx_ready) return 0;
            const auto result = rx_byte;
            if (consume) {
                rx_ready = false;
                ++read_rx;
                bus.log(clock.instruction_us(),1,result);
                if (cr1&32) fill_rx();
            }
            return result;
        }
        case usart + 8: return brr;
        case usart + 12: return cr1;
        case usart + 16: return cr2;
        case usart + 20: return cr3;
        case rcc: return clocks.cr;
        case rcc + 4: return clocks.cfgr;
        case 0x40022000: return clocks.flash_acr;
        case afio_mapr: return mapr;
        case afio_mapr+4: return exti_port&0xffff;
        case afio_mapr+8: return exti_port>>16;
        case rcc + 0x0c: return apb2rstr;
        case rcc + 0x18: return apb2enr;
        case rcc + 0x14: return ahbenr;
        case dma1: return dma.flags;
        case dma1+8: return dma.ccr;
        case dma1+12: return dma.remaining;
        case dma1+16: return dma.peripheral;
        case dma1+20: return dma.memory;
        default: return 0;
        }
    }
    void write_register(u32 addr, u32 value, u32 mask) noexcept {
        if (timed(addr)) {
            time.write(addr,value,mask);
            trigger_adc();
            if (addr==rcc+0x10 && (time.reset&(1u<<21))) bus.master={};
            if (addr>=timing::tim2 && addr<timing::tim2+0xc00) {
                const auto& t=time.timers[(addr-timing::tim2)/0x400];
                if ((t.cr&1) && (t.cr&0x70)) stop("Only edge-aligned up-counting TIM2/3/4 supported");
            }
            return;
        }
        if (!accessible(addr)) {
            if (addr == usart + 4 && (mask & 0xffu)) ++dropped_tx;
            return;
        }
        auto merge = [=](u32& dest) noexcept { dest = (dest & ~mask) | (value & mask); };
        if (addr>=SerialBuses::i2c && addr<=SerialBuses::i2c+32) {
            const bool pins = !(mapr&2) && ports[1].alternate_output(6) && ports[1].alternate_output(7)
                && (ports[1].config(6)&4) && (ports[1].config(7)&4);
            bus.write_i2c(addr-SerialBuses::i2c,value,mask,pins,clock.instruction_us());
            return;
        }
        if (addr>=SerialBuses::spi && addr<=SerialBuses::spi+12) {
            const bool selected = !(mapr&1) && ports[0].alternate_output(5) &&
                ports[0].alternate_output(7) && logic(4)==0;
            bus.write_spi(addr-SerialBuses::spi,value,mask,selected,logic(3),clock.instruction_us());
            return;
        }
        if (addr >= gpio_a && addr < gpio_a + 3 * gpio_stride) {
            const auto index = (addr - gpio_a) / gpio_stride;
            auto& p = ports[index];
            switch ((addr - gpio_a) % gpio_stride) {
            case 0x00: merge(p.crl); break;
            case 0x04: merge(p.crh); break;
            case 0x0c: merge(p.odr); p.odr &= pin_mask; break;
            case 0x10: p.odr = (p.odr & ~(value >> 16)) | (value & pin_mask); break;
            case 0x14: p.odr &= ~value; break;
            default: return;
            }
            return;
        }
        switch (addr) {
        case rcc: clocks.update((clocks.cr & ~mask) | value, clocks.cfgr); break;
        case adc1: adc.sr &= value | ~mask; break;
        case adc1+4: merge(adc.cr1); break;
        case adc1+8: {
            const auto before = adc.cr2;
            merge(adc.cr2);
            const bool software = (adc.cr2 & 0x5e0000)==0x5e0000;
            const bool second_on = (value & 1) && before==adc.cr2;
            adc.cr2 &= ~0x40000cu; // calibration and SWSTART self-clear
            if ((adc.cr2&1) && (software || second_on)) convert_adc();
            break;
        }
        case adc1+12: merge(adc.smpr1); break;
        case adc1+16: merge(adc.smpr2); break;
        case adc1+0x2c: merge(adc.sqr1); break;
        case adc1+0x30: merge(adc.sqr2); break;
        case adc1+0x34: merge(adc.sqr3); break;
        case rcc + 4: clocks.update(clocks.cr, (clocks.cfgr & ~mask) | value); break;
        case 0x40022000:
            merge(clocks.flash_acr);
            clocks.flash_acr &= 0x1fu;
            clocks.flash_acr |= (clocks.flash_acr & 0x10u) << 1;
            break;
        case afio_mapr: merge(mapr); break;
        case afio_mapr+4: case afio_mapr+8: {
            const unsigned shift = addr==afio_mapr+4 ? 0 : 16;
            const auto bits = (mask & (shift ? 15u : 65535u)) << shift;
            const auto changed = (exti_port^(value<<shift))&bits;
            for (unsigned line=0; line<5; ++line)
                if (changed & (15u<<(4*line))) time.exti_level[line] = -1;
            exti_port ^= changed;
            break;
        }
        case rcc + 0x0c: {
            const auto old = apb2rstr;
            merge(apb2rstr);
            reset_peripherals(apb2rstr & ~old);
            break;
        }
        case usart + 4: {
            if (!(mask & 0xffu)) break;
            if (!tx_ready()) {
                ++dropped_tx;
                break;
            }
            if (!tx.try_push({clock.instruction_us(),sequence++,static_cast<u8>(value)}))
                stop("USART1 TX queue full; use shorter simulation slices");
            else {
                ++sent_tx;
                bus.log(clock.instruction_us(),2,value);
            }
            break;
        }
        case usart + 8: merge(brr); break;
        case usart + 12:
            merge(cr1);
            if (!rx_enabled()) {
                discard_rx();
            }
            break;
        case usart + 16: merge(cr2); break;
        case usart + 20: merge(cr3); break;
        case rcc + 0x18: merge(apb2enr); break;
        case rcc + 0x14: merge(ahbenr); break;
        case dma1+4:
            dma.flags &= ~(value&15);
            if ((value&1) || !(dma.flags&14)) dma.flags = 0;
            break;
        case dma1+8: {
            const bool was_enabled = dma.ccr&1;
            merge(dma.ccr);
            if (!was_enabled && (dma.ccr&1)) {
                dma.wrapped=false;
                dma.offset=0;
                dma.initial=dma.remaining;
                transfer(true);
            }
            break;
        }
        case dma1+12: if (!(dma.ccr&1)) { merge(dma.remaining); dma.remaining&=65535; } break;
        case dma1+16: if (!(dma.ccr&1)) merge(dma.peripheral); break;
        case dma1+20: if (!(dma.ccr&1)) merge(dma.memory); break;
        default: break;
        }
    }
    void diagnose(u32 address, unsigned size, bool write, u32 value) noexcept {
        const u32 base = address & ~3u;
        unsigned device;
        u32 mask, enable = apb2enr, reset = apb2rstr;
        bool modeled;
        if (base-adc1 < 0x400) {
            device = 0;
            mask = adc_clock;
            const auto off = base-adc1;
            modeled = off<=16 || (off>=0x2c && off<=0x34) || (off==0x4c && !write);
        } else if (base-SerialBuses::i2c < 0x400) {
            device = 1;
            mask = 1u<<21;
            enable = time.enable;
            reset = time.reset;
            const auto off = base-SerialBuses::i2c;
            modeled = off<=4 || (off>=16 && off<=32 && !(write && off==24));
        } else if (base-SerialBuses::spi < 0x400) {
            device = 2;
            mask = 1u<<12;
            const auto off = base-SerialBuses::spi;
            modeled = off<=12 && !(write && off==8);
        } else return;
        if ((enable & mask) && !(reset & mask) && modeled) return;
        const unsigned cause = (reset & mask) ? 1 : !(enable & mask) ? 0 : 2;
        auto& event = incidents[device][cause];
        u32 pc{};
        if (uc_reg_read(cpu.get(), UC_ARM_REG_PC, &pc) != UC_ERR_OK) pc = 0;
        pc &= ~1u;
        if (!event.count)
            event = {clock.instruction_us(),1,pc,address,value,size,write};
        else if (event.pc==pc && event.address==address && event.width==size && event.write==write)
            ++event.count;
    }

    static void on_mem(uc_engine* uc, uc_mem_type type, u64 address, int size,
                       std::int64_t raw, void* opaque) noexcept {
        auto& self = *static_cast<Impl*>(opaque);
        const auto lane = static_cast<u32>(address & 3u);
        if ((size != 1 && size != 2 && size != 4) || lane + u32(size) > 4u) {
            self.stop("Unsupported MMIO access width or alignment");
            return;
        }
        const auto base = static_cast<u32>(address) & ~3u;
        const auto at = self.clock.slots-1;
        self.advance(at);
        const auto prior_rows = self.bus.state.total;
        if (type == UC_MEM_WRITE) {
            const u32 mask = (size == 4 ? 0xffffffffu : (1u << (size * 8)) - 1) << (8 * lane);
            const auto dropped = self.dropped_tx;
            const u32 value = (static_cast<u32>(raw) << (8 * lane)) & mask;
            self.diagnose(u32(address),size,true,value >> (8*lane));
            self.write_register(base, value, mask);
            self.update_dma_irq();
            if (base==usart+12 || base==rcc+0x18 || base==rcc+0x0c) self.fill_rx();
            if (base >= usart && base <= usart + 0x18 &&
                (dropped != self.dropped_tx || !(self.apb2enr & ~self.apb2rstr & serial_enable)))
                self.record_uart(static_cast<u32>(address), size, true, value >> (8 * lane));
            if (base==rcc || base==rcc+4) {
                self.time.clock(self.clocks.cfgr);
                if (self.time.mhz > 72*self.time.ahb) self.stop("HCLK exceeds 72 MHz");
            }
            self.time.advance(at);
            self.refresh_outputs(at);
            self.observe(at);
        } else if (type == UC_MEM_READ) {
            const auto value = self.read_register(base, lane == 0);
            if (base >= usart && base <= usart + 0x18 && !(self.apb2enr & ~self.apb2rstr & serial_enable))
                self.record_uart(static_cast<u32>(address), size, false, 0);
            self.diagnose(u32(address),size,false,(value >> (8*lane)) & (0xffffffffu >> (32-8*size)));
            const u8 bytes[]{u8(value), u8(value >> 8), u8(value >> 16), u8(value >> 24)};
            if (uc_mem_write(uc, base, bytes, 4) != UC_ERR_OK) self.stop("MMIO read hook failed");
        }
        // Latch the first byte's instruction once, even if the row later grows.
        auto& trace = self.bus.state;
        if (trace.total != prior_rows) {
            u32 pc{};
            if (uc_reg_read(uc, UC_ARM_REG_PC, &pc) == UC_ERR_OK)
                trace.rows[prior_rows % trace.rows.size()].first_pc = pc & ~1u;
        }
    }
    u32 reg(int id) const {
        u32 word=0;
        check(uc_reg_read(cpu.get(),id,&word),"read core register");
        return word;
    }
    void set_reg(int id,u32 value) {
        check(uc_reg_write(cpu.get(),id,&value),"write core register");
    }
    static constexpr int frame_regs[] = {UC_ARM_REG_R0,UC_ARM_REG_R1,UC_ARM_REG_R2,UC_ARM_REG_R3,
        UC_ARM_REG_R12,UC_ARM_REG_LR,UC_ARM_REG_PC,UC_ARM_REG_XPSR};
    void enter_irq(u32 id) {
        if (reg(UC_ARM_REG_CONTROL)&2) throw std::runtime_error("PSP exception frames are unsupported");
        const u32 table=time.vector_base ? time.vector_base : flash;
        u32 handler=0;
        if (!guest_range(table,4*(id+1)) ||
            uc_mem_read(cpu.get(),table+4*id,&handler,4)!=UC_ERR_OK ||
            !(handler&1) || !guest_range(handler&~1u,2))
            throw std::runtime_error("Missing Thumb interrupt vector #"+std::to_string(id));
        const auto sp=reg(UC_ARM_REG_SP);
        const auto stack=(sp-32u)&~7u;
        if (!in_range(stack,32+(sp&4),ram,ram_size) || (sp&3))
            throw std::runtime_error("IRQ stack outside SRAM");
        std::array<u32,8> frame;
        for (unsigned i=0;i<8;++i) frame[i]=reg(frame_regs[i]);
        frame[7]=(frame[7]&~0x200u)|((sp&4)<<7);
        check(uc_mem_write(cpu.get(),stack,frame.data(),32),"push exception frame");
        set_reg(UC_ARM_REG_SP,stack);
        set_reg(UC_ARM_REG_LR,0xfffffff9u);
        set_reg(UC_ARM_REG_XPSR,(frame[7]&0xf8000000)|0x01000000u|id);
        set_reg(UC_ARM_REG_PC,handler);
        if (id==27) {
            if (dma.flags & dma.ccr & 4) ++dma.half_entries;
            if (dma.flags & dma.ccr & 2) ++dma.full_entries;
        }
        time.enter(id);
    }
    void return_irq() {
        std::array<u32,8> frame;
        const auto sp=reg(UC_ARM_REG_SP);
        if (!in_range(sp,32,ram,ram_size)) throw std::runtime_error("Invalid interrupt stack");
        check(uc_mem_read(cpu.get(),sp,frame.data(),32),"pop exception frame");
        for (unsigned i=0;i<6;++i) set_reg(frame_regs[i],frame[i]);
        set_reg(UC_ARM_REG_SP,sp+32+((frame[7]&0x200)>>7));
        set_reg(UC_ARM_REG_XPSR,frame[7]&~0x200u);
        set_reg(UC_ARM_REG_PC,frame[6]|1u);
        time.active=0;
        time.pend_lines();
    }
    void step(u64 us) {
        if (fault) throw std::runtime_error(fault);
        if (!us || state != RunState::running) return;
        execute(clock.budget(us));
    }
    void step_instruction() {
        if (fault) throw std::runtime_error(fault);
        if (clock.slots == std::numeric_limits<u64>::max()) throw std::overflow_error("Virtual clock overflow");
        // A stopped WFI must not spend unbounded time waiting for a disabled IRQ.
        if (sleeping && !time.candidate()) {
            state = RunState::sleeping;
            return;
        }
        state = RunState::step;
        bypass = reg(UC_ARM_REG_PC) & ~1u;
        execute(1);
        bypass.reset();
        if (state==RunState::step && !sleeping && at_breakpoint(reg(UC_ARM_REG_PC)&~1u))
            state=RunState::breakpoint;
    }
    void execute(u64 slots) {
        clock.stop_at = clock.slots + slots;
        while (clock.slots<clock.stop_at) {
            if (sleeping) {
                // WFI consumes virtual time without executing the idle loop.
                if (!time.candidate()) {
                    clock.slots=std::min({clock.stop_at,time.next,next_contact});
                    advance(clock.slots);
                    if (fault) throw std::runtime_error(fault);
                    if (!time.candidate()) continue;
                }
                sleeping=false;
            }
            const auto pc=reg(UC_ARM_REG_PC);
            const auto result=uc_emu_start(cpu.get(),pc|1u,0,0,0);
            if (fault) throw std::runtime_error(fault);
            if (result!=UC_ERR_OK) {
                fault=uc_strerror(result);
                throw std::runtime_error(std::string("Unicorn execution failed: ")+fault);
            }
            if (state==RunState::breakpoint) break;
            if (dispatch) {
                enter_irq(std::exchange(dispatch,0u));
            } else if (returning) {
                returning=false;
                return_irq();
            } else {
                const auto resume=reg(UC_ARM_REG_PC);
                u16 instruction=0;
                if (guest_range(resume-2,2)) uc_mem_read(cpu.get(),resume-2,&instruction,2);
                if (instruction==0xbf30 && !time.active) sleeping=true;
                else if (clock.slots<clock.stop_at && instruction!=0xbf30)
                    throw std::runtime_error("Guest halted before the end of the requested timeslice");
            }
        }
        advance(clock.slots);
        if (fault) throw std::runtime_error(fault);
    }
};

UnicornBackend::UnicornBackend(Target target) : target_(target) {
    (void)flash_bytes(target);
}
UnicornBackend::~UnicornBackend() = default;
UnicornBackend::Impl& UnicornBackend::ready() {
    if (!impl_) throw std::logic_error("Load firmware first");
    return *impl_;
}
void UnicornBackend::load_firmware(const std::filesystem::path& path) {
    // Preserve a running image if parsing or mapping the replacement fails.
    impl_ = std::make_unique<Impl>(path, target_);
}
void UnicornBackend::step_us(u64 us) { ready().step(us); }
void UnicornBackend::configure_devices(bool sensor,bool oled,int temperature,int humidity) {
    auto& bus=ready().bus;
    bus.sensor=sensor;
    bus.oled=oled;
    bus.temperature=std::clamp(temperature,-40,125);
    bus.humidity=std::clamp(humidity,0,100);
}
const BusState& UnicornBackend::bus_state() const {
    if (!impl_) throw std::logic_error("No firmware loaded");
    return impl_->bus.state;
}
void UnicornBackend::set_analog_input(unsigned pin, int millivolts) {
    if (pin>=48 || millivolts < -1 || millivolts>3300)
        throw std::invalid_argument("Invalid analog input");
    ready().analog[pin] = static_cast<unsigned>(millivolts+1);
}
void UnicornBackend::set_pin_input(u16 pin, double voltage) {
    if (pin >= 48 || !std::isfinite(voltage))
        throw std::invalid_argument("Invalid GPIO ID or voltage");
    set_digital_input(pin,voltage >= 1.65 ? 2 : 1);
}
void UnicornBackend::set_generator(unsigned pin, unsigned period_us, unsigned duty) {
    auto& m=ready();
    if (pin>=48 || period_us<100 || period_us>1000000 || duty>100 || m.clock.slots)
        throw std::invalid_argument("Invalid startup generator parameters");
    const u64 high_us=(u64(period_us)*duty+50)/100;
    m.generator={pin,period_us*VirtualClock::slots_per_us,high_us*VirtualClock::slots_per_us};
    m.schedule_contacts(0);
    m.observe(0);
}
void UnicornBackend::set_gpio_nets(const std::array<u64,48>& groups) {
    for (auto mask:groups)
        if (mask>>48) throw std::invalid_argument("Invalid GPIO network");
    auto& m = ready();
    m.groups=groups;
    m.observe(m.clock.slots);
}
void UnicornBackend::enable_logic_trace() {
    auto& m = ready();
    m.tracing = true;
    m.last_logic.fill(-1);
    m.observe(m.clock.slots);
}
void UnicornBackend::set_digital_input(u16 pin, unsigned mask, unsigned bounce_ms) {
    if (pin >= 48 || mask > 15 || bounce_ms > 100)
        throw std::invalid_argument("Invalid digital input");
    auto& m = ready();
    auto& contact = m.external[pin];
    contact = {contact.sample(m.clock.slots),mask,m.clock.slots,bounce_ms*1000*VirtualClock::slots_per_us};
    m.schedule_contacts(m.clock.slots);
    m.observe(m.clock.slots);
}
std::vector<PinEvent> UnicornBackend::pop_pin_events() { return drain(ready().edges); }
std::vector<UartEvent> UnicornBackend::pop_uart_events() { return drain(ready().tx); }
void UnicornBackend::push_uart_rx(u8 byte) {
    auto& m = ready();
    if (!m.rx_enabled() || !m.rx.try_push(byte)) ++m.dropped_rx;
    else if (m.cr1&32) m.fill_rx();
}
PeripheralState UnicornBackend::peripheral_state() const noexcept {
    if (!impl_) return {};
    const auto& m = *impl_;
    const auto& t=m.time;
    TimingState timing{t.mhz*1000000/t.ahb,t.mhz*1000000/t.tdiv,t.enable,t.reset,
        t.ctrl,t.load,t.val,t.iser,t.pending,t.active,t.vector_base,t.systick_entries};
    for (unsigned i=0; i<3; ++i) {
        const auto& counter=t.timers[i];
        timing.timers[i]={counter.cr,counter.cnt,counter.active_psc,counter.active_arr,
            counter.dier,counter.sr,counter.ccer,counter.ccmr[0],counter.ccmr[1],
            counter.compare,t.timer_entries[i]};
    }
    PeripheralState sample{m.clocks.cr, m.clocks.cfgr, m.clocks.flash_acr,
            m.apb2enr, m.apb2rstr, m.mapr, m.ports[0].crh, m.ports[1].crl, m.ports[2].crh,
            m.ports[2].odr, m.cr1, m.brr, m.blocked_access, m.dropped_tx, timing, m.ports[0].crl, m.ports[1].crh,
            m.first_uart, m.sent_tx, m.read_rx, m.dropped_rx};
    for (unsigned pin=0;pin<48;++pin) sample.logic[pin]=m.logic(pin);
    for (unsigned i=0;i<3;++i) sample.idr[i]=m.idr(i);
    sample.exti_entries = t.exti_entries;
    sample.exti1_entries = t.exti1_entries;
    sample.extra_exti = t.extra_exti;
    sample.exti_pending = t.exti_pending;
    sample.incidents = m.incidents;
    sample.adc_data = m.adc.data;
    sample.adc_status = m.adc.sr;
    sample.adc_count = m.adc.count;
    sample.adc_mv = m.adc.mv;
    sample.uart_entries = t.uart_entries;
    sample.dma_entries = t.dma_entries;
    sample.dma_half_entries = m.dma.half_entries;
    sample.dma_full_entries = m.dma.full_entries;
    // Copy only the supported 64-halfword ADC ring, never MMIO.
    const auto& d = m.dma;
    if (d.initial==64 && d.peripheral==adc1+0x4c && (d.ccr & 0x4ff1)==0x5a1 &&
        in_range(d.memory,sizeof(sample.dma_samples),ram,ram_size) &&
        uc_mem_read(m.cpu.get(),d.memory,sample.dma_samples.data(),sizeof(sample.dma_samples))==UC_ERR_OK)
        sample.dma_valid = d.wrapped ? 64 : d.offset;
    sample.dma_flags = m.dma.flags;
    sample.dma_remaining = m.dma.remaining;
    return sample;
}
u64 UnicornBackend::time_us() const noexcept {
    return impl_ ? impl_->clock.now_us() : 0;
}
std::optional<u32> UnicornBackend::find_symbol(std::string_view name) const {
    if (!impl_) return std::nullopt;
    const auto it = impl_->symbols.find(name);
    if (it == impl_->symbols.end()) return std::nullopt;
    return it->second;
}
void UnicornBackend::debug_set_breakpoints(const std::vector<u32>& addresses) {
    auto& target = ready();
    std::vector<u32> next;
    next.reserve(addresses.size());
    for (auto address : addresses) {
        const u32 pc = address & ~1u;
        if (!target.guest_range(pc, 2))
            throw std::invalid_argument("Breakpoint outside STM32 flash or SRAM");
        next.push_back(pc);
    }
    std::sort(next.begin(), next.end());
    next.erase(std::unique(next.begin(), next.end()), next.end());
    target.breakpoints = std::move(next);
}

void UnicornBackend::debug_pause() {
    auto& target = ready();
    if (target.state == Impl::RunState::running)
        target.state = Impl::RunState::paused;
}

void UnicornBackend::debug_continue() {
    auto& target = ready();
    if (target.fault) throw std::runtime_error(target.fault);
    // Only a breakpoint hit earns a bypass. Pausing manually at an address
    // must still allow a new breakpoint there to trigger on the first slot.
    if (target.state == Impl::RunState::breakpoint) target.bypass = target.reg(UC_ARM_REG_PC) & ~1u;
    target.state = Impl::RunState::running;
}

void UnicornBackend::debug_step_instruction() { ready().step_instruction(); }

CpuDebugSnapshot UnicornBackend::debug_snapshot() const {
    CpuDebugSnapshot out;
    if (!impl_) {
        out.paused = true;
        out.reason = "unloaded";
        return out;
    }
    static constexpr std::array<int, 16> regs{
        UC_ARM_REG_R0, UC_ARM_REG_R1, UC_ARM_REG_R2, UC_ARM_REG_R3,
        UC_ARM_REG_R4, UC_ARM_REG_R5, UC_ARM_REG_R6, UC_ARM_REG_R7,
        UC_ARM_REG_R8, UC_ARM_REG_R9, UC_ARM_REG_R10, UC_ARM_REG_R11,
        UC_ARM_REG_R12, UC_ARM_REG_SP, UC_ARM_REG_LR, UC_ARM_REG_PC
    };
    for (std::size_t i = 0; i < regs.size(); ++i)
        check(uc_reg_read(impl_->cpu.get(), regs[i], &out.r[i]), "read CPU register");
    check(uc_reg_read(impl_->cpu.get(), UC_ARM_REG_XPSR, &out.xpsr), "read xPSR");
    out.time_us = time_us();
    out.paused = impl_->fault || impl_->state != Impl::RunState::running;
    switch (impl_->state) {
    case Impl::RunState::sleeping:   out.reason = "sleeping"; break;
    case Impl::RunState::running:    out.reason = "running"; break;
    case Impl::RunState::paused:     out.reason = "paused"; break;
    case Impl::RunState::step:       out.reason = "step"; break;
    case Impl::RunState::breakpoint: out.reason = "breakpoint"; break;
    }
    if (impl_->fault) out.reason = "fault";
    return out;
}

std::vector<u8> UnicornBackend::debug_read_memory(u32 address, std::size_t size) const {
    if (!impl_ || size == 0 || !impl_->guest_range(address, size)) return {};
    std::vector<u8> bytes(size);
    check(uc_mem_read(impl_->cpu.get(), address, bytes.data(), size), "debug memory read");
    return bytes;
}
} // namespace sim
