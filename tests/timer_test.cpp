#include <simcore/UnicornBackend.hpp>
#include <iostream>
#include <algorithm>
#include <filesystem>
#include <stdexcept>
#include <string>
#include <vector>

static void require(bool good,const char* why) {
    if (!good) throw std::runtime_error(why);
}

using Trace=std::vector<sim::PinEvent>;
static Trace run(const std::filesystem::path& file, unsigned slice) {
    sim::UnicornBackend sim;
    sim.load_firmware(file);
    for (unsigned left=1600100;left;) {
        const auto n=std::min(slice,left);
        sim.step_us(n);
        left-=n;
    }
    const auto state=sim.peripheral_state().timing;
    require(state.systick_entries==1600 && state.timers[1].entries==6,"unexpected IRQ count");
    require(state.active==0 && state.timers[0].compare[0]==250,"ISR did not return or duty did not wrap");
    auto events=sim.pop_pin_events();
    Trace pwm, led;
    for (auto e:events) {
        require(e.driven,"unexpected pin release");
        if (e.pin==0) pwm.push_back(e);
        if (e.pin==45) led.push_back(e);
    }
    require(pwm.size()==3201 && led.size()==7,"unexpected edge count");
    unsigned widths[4]{};
    for (unsigned i=0;i<1600;++i) {
        const auto& a=pwm[2*i];
        const auto& b=pwm[2*i+1];
        require(a.high && !b.high && pwm[2*i+2].time_us-a.time_us==1000,"bad PWM period");
        const auto width=b.time_us-a.time_us;
        require(width==250 || width==500 || width==750,"unexpected pulse or mid-period change");
        ++widths[width/250];
    }
    require(widths[1]==600 && widths[2]==500 && widths[3]==500,"incorrect preload sequence");
    for (unsigned i=1;i<led.size();++i) {
        const auto dt=led[i].time_us-led[i-1].time_us;
        // The first sample is a GPIO write before the startup banner and timer enable.
        if (i==1) require(dt>=250000 && dt<250020,"first IRQ phase");
        else require(dt==250000,"bad TIM3 update interval");
        require(led[i].high!=led[i-1].high,"missing LED transition");
    }
    const auto bytes=sim.pop_uart_tx();
    require(std::string(bytes.begin(),bytes.end()).find("LED ON\r\nLED OFF\r\n")!=std::string::npos,"missing IRQ UART");
    std::cout<<"PASS PWM 1000 Hz 25/50/75%, SysTick x1600, TIM3 x6, slice="<<slice<<" us\n";
    return events;
}
int main(int argc,char** argv) {
    try {
        if (argc<3) return 2;
        if (argc==4) {
            sim::UnicornBackend core;
            core.load_firmware(argv[3]);
            for (int i=0;i<1000;++i) core.step_us(1);
            const auto state=core.peripheral_state().timing;
            require(state.hclk==72000000 && state.timer_hz==36000000,"APB1 prescaler");
            require(state.timers[2].entries==1 && state.systick_entries==0,"IRQ mask, pending or acknowledge");
            bool success=false;
            Trace pulses;
            for (auto e:core.pop_pin_events()) {
                if (e.pin==24 && e.high) success=true;
                if (e.pin==22) pulses.push_back(e);
            }
            require(success && pulses.size()==20,"TIM4 firmware checks failed");
            for (unsigned i=1;i<pulses.size();++i)
                require(pulses[i].time_us-pulses[i-1].time_us==(i%2 ? 30 : 70),"TIM4 PWM2 timing");
            require(pulses.front().time_us>=10 && pulses.front().time_us<=13,"SysTick /8 frequency");
            std::cout<<"PASS TIM4 PWM2, HCLK/8, COUNTFLAG, NVIC CC1, PRIMASK, reset and clock gating\n";
        }
        const auto elf=run(argv[1],1600100);
        const auto bin=run(argv[2],137);
        require(elf.size()==bin.size(),"trace size differs");
        for (size_t i=0;i<elf.size();++i)
            require(elf[i].time_us==bin[i].time_us && elf[i].pin==bin[i].pin &&
                    elf[i].high==bin[i].high,"trace depends on step size or image format");
        return 0;
    } catch (const std::exception& e) {
        std::cerr<<e.what()<<'\n';
        return 1;
    }
}
