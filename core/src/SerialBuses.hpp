#pragma once
#include <array>
#include <cstdint>
#include "simcore/IMcuBackend.hpp"

namespace sim {
// Transaction model. One byte transfer completes at the MMIO access time.
struct SerialBuses {
    using u32 = std::uint32_t;
    using u8 = std::uint8_t;
    static constexpr u32 i2c = 0x40005400, spi = 0x40013000;
    struct Master {
        u32 cr1{},cr2{},sr1{},sr2{},ccr{},trise{};
        unsigned cursor{}, command{};
        bool addressing{}, addressed{}, reading{}, sr1_read{};
    } master;
    struct Spi {
        u32 cr1{},cr2{},sr=2;
    } port;
    BusState state{};
    int temperature = 25, humidity = 50;
    bool sensor{}, oled{}, measured{};
    unsigned page{},column{};
    std::array<u8,6> response{};

    void log(std::uint64_t us,unsigned type,unsigned byte) noexcept {
        // Adjacent bytes of a transfer share one row in the trace.
        if (state.total) {
            auto& last = state.rows[(state.total-1)%state.rows.size()];
            if (last.kind==type && last.length<last.bytes.size() && us-last.end<1000 && type!=3 && type!=4) {
                last.bytes[last.length++]=u8(byte);
                last.end=us;
                ++state.revision;
                return;
            }
        }
        auto& row = state.rows[state.total++%state.rows.size()];
        row = {us,us,type,1,{u8(byte)}};
        ++state.revision;
    }
    void encode(unsigned offset, unsigned value) noexcept {
        response[offset]=u8(value>>8);
        response[offset+1]=u8(value);
        u8 crc = 0xff;
        for (unsigned i=offset;i<offset+2;++i) {
            crc ^= response[i];
            for (int b=0;b<8;++b) crc=u8((crc<<1)^((crc&128)?0x31:0));
        }
        response[offset+2]=crc;
    }
    void write_i2c(u32 off,u32 value,u32 mask,bool connected,std::uint64_t us) noexcept {
        auto& m = master;
        auto merge=[&](u32& r){r=(r&~mask)|value;};
        switch (off) {
        case 0:
            merge(m.cr1);
            if (m.cr1&0x8000) { m=Master{}; return; }
            if (!(m.cr1&1)) { m.sr1=m.sr2=0; m.addressed=m.addressing=false; return; }
            if (m.cr1&256) {
                m.addressing=true;
                m.addressed=false;
                m.sr1=1;
                m.sr2=3;
                m.sr1_read=false;
            }
            if (m.cr1&512) {
                m.sr2=0;
                m.addressed=m.addressing=false;
                m.sr1 &= m.reading ? 0x440u : 0x400u;
            }
            m.cr1 &= ~768u;
            break;
        case 4: merge(m.cr2); break;
        case 16:
            if (!(m.cr1&1)) break;
            if (m.addressing) {
                m.addressing=false;
                m.reading=value&1;
                m.cursor=m.command=0;
                m.addressed=connected && sensor && (value>>1)==0x44 && (!m.reading || measured);
                log(us,m.addressed ? 3 : 4,value);
                m.sr1=m.addressed ? 2 : 0x400;
                if (!m.reading) m.sr2|=4;
            } else if (m.addressed && !m.reading) {
                m.command=(m.command<<8)|(value&255);
                log(us,5,value);
                if (++m.cursor==2) {
                    measured = m.command==0x2400;
                    if (measured) {
                        encode(0,((temperature+45)*65535+87)/175);
                        encode(3,(humidity*65535+50)/100);
                    }
                }
                m.sr1=0x84;
            }
            break;
        case 20: m.sr1 &= value|~mask; break;
        case 28: merge(m.ccr); break;
        case 32: merge(m.trise); break;
        }
    }
    u32 read_i2c(u32 off,bool consume,std::uint64_t us) noexcept {
        auto& m=master;
        switch (off) {
        case 0: return m.cr1;
        case 4: return m.cr2;
        case 16: {
            if (!m.reading || !(m.sr1&64) || m.cursor>=6) return 0;
            auto byte=response[m.cursor];
            if (consume) {
                log(us,6,byte);
                if (++m.cursor==6) m.sr1 &= ~68u;
                else if (m.cursor==5) m.sr1 &= ~4u;
            }
            return byte;
        }
        case 20: if (consume && (m.sr1&2)) m.sr1_read=true; return m.sr1;
        case 24:
            if (consume && m.sr1_read && m.addressed) {
                m.sr1_read=false;
                m.sr1=m.reading ? 0x44 : 0x84;
            }
            return m.sr2;
        case 28: return m.ccr;
        case 32: return m.trise;
        default: return 0;
        }
    }
    void write_spi(u32 off,u32 value,u32 mask,bool selected,int dc,std::uint64_t us) noexcept {
        if (off==0) port.cr1=(port.cr1&~mask)|value;
        if (off==4) port.cr2=(port.cr2&~mask)|value;
        if (off!=12 || (port.cr1&0x844)!=0x44) return;
        port.sr|=1;
        const auto b=u8(value);
        if (!selected || !oled || dc<0) { log(us,9,b); return; }
        log(us,dc ? 8 : 7,b);
        if (dc) {
            state.pixels[page*128+column]=b;
            column=(column+1)%128;
        } else if ((b&0xf8)==0xb0) page=b&7;
        else if (b<16) column=(column&0x70)|b;
        else if (b<24) column=(column&15)|((b&7)<<4);
        else if (b==0xae || b==0xaf) state.display_on=b==0xaf;
    }
    u32 read_spi(u32 off,bool consume) noexcept {
        switch (off) {
        case 0: return port.cr1;
        case 4: return port.cr2;
        case 8: return port.sr;
        case 12: if (consume) port.sr&=~1u; return 0xff;
        default: return 0;
        }
    }
};
} // namespace sim
