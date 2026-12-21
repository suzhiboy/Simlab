using Godot.Collections;
using System;

internal static class PwmMetrics
{
    // Read one coherent snapshot. The UI owns pin routing and text formatting.
    internal static Dictionary Calculate(Dictionary registers, int timer, int channel)
    {
        if (timer is < 0 or > 2 || channel is < 0 or > 3 || !registers.ContainsKey("TIM_HZ"))
            return new Dictionary { ["status"] = "waiting" };

        long Read(string key) => registers[key].AsInt64();
        string prefix = $"TIM{timer + 2}_";
        int bit = 1 << timer;
        if ((Read("RCC_APB1ENR") & bit) == 0 || (Read("RCC_APB1RSTR") & bit) != 0)
            return new Dictionary { ["status"] = "gated" };
        long period = Read(prefix + "ARR") + 1;
        if ((Read(prefix + "CR1") & 1) == 0 || period == 1)
            return new Dictionary { ["status"] = "stopped" };

        long mode = Read(prefix + (channel < 2 ? "CCMR1" : "CCMR2")) >> (8 * (channel & 1));
        long enable = Read(prefix + "CCER") >> (4 * channel);
        if ((enable & 1) == 0 || (mode & 3) != 0 || (mode & 0x60) != 0x60)
            return new Dictionary { ["status"] = "disabled" };

        bool pwm2 = (mode & 16) != 0;
        bool inverted = (enable & 2) != 0;
        double duty = Math.Clamp((double)Read(prefix + $"CCR{channel + 1}") / period, 0, 1);
        return new Dictionary
        {
            ["status"] = "pwm",
            ["mode"] = pwm2 ? 2 : 1,
            ["frequency"] = (double)Read("TIM_HZ") / (period * (Read(prefix + "PSC") + 1)),
            ["duty"] = pwm2 != inverted ? 1 - duty : duty
        };
    }
}
