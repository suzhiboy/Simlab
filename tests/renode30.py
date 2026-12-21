"""Optional, offline Renode pilot. Only run the repository's fixed fixtures."""
import argparse
import hashlib
import os
from pathlib import Path
import re
import shutil
import subprocess
import tempfile
import time

ROOT = Path(__file__).resolve().parents[1]
FIRMWARE = ROOT / "godot_project/firmware"
RENODE = Path(os.environ["SIMLAB_RENODE"]).resolve(strict=True)
MODEL_SHA = "63c4a3f5ec1d349a2dfa9e219c0952f78fcc887d31b6669bff217816bb750c31"


def require(ok, detail):
    if not ok:
        raise RuntimeError(detail)


def prepare(folder, firmware):
    model = RENODE.parent / "platforms/cpus/stm32f103.repl"
    raw = model.read_bytes()
    require(hashlib.sha256(raw).hexdigest() == MODEL_SHA, "Expected Renode 1.17.1 Windows F103 model")
    # Omit the remote SVD and RCC tag. Match reset HSI for timers and SysTick.
    platform = model.read_text(encoding="utf8").split("sysbus:\n    init:")[0]
    platform = platform.replace("frequency: 10000000", "frequency: 8000000")
    platform = platform.replace("systickFrequency: 72000000", "systickFrequency: 8000000")
    require("http" not in platform, "Unexpected online dependency")
    if firmware == "capture":
        platform += "\ngpioPortA:\n    0 -> gpioPortA@6\n"
    (folder / "lab.repl").write_text(platform, encoding="utf8")
    shutil.copyfile(FIRMWARE / (firmware + ".elf"), folder / "app.elf")
    return """mach create
machine LoadPlatformDescription @lab.repl
sysbus.cpu PerformanceInMips 72
sysbus LoadELF @app.elf
"""


def run(commands, firmware="blink_uart"):
    with tempfile.TemporaryDirectory() as tmp:
        folder = Path(tmp)
        script = prepare(folder, firmware) + commands + """
python "import clr; clr.AddReference('System.Diagnostics.Process')"
python "from System.Diagnostics import Process"
python "print('PEAK %d' % Process.GetCurrentProcess().PeakWorkingSet64)"
quit
"""
        start = time.perf_counter()
        result = subprocess.run([RENODE, "--disable-gui", "--console", "--plain"],
                                input=script.encode(), stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
                                cwd=folder, timeout=30, check=True)
        log = result.stdout.decode(errors="replace").replace("\r", "")
        require("Renode is quitting" in log and not re.search(
            r"\[(ERROR|FATAL)\]|There was an error|No such command|Could not execute", log), log[-3000:])
        peak = re.search(r"^PEAK (\d+)$", log, re.M)
        require(peak and 0 < int(peak[1]) < 1024**3, log[-1200:])
        print(f"{firmware} process={time.perf_counter()-start:.3f}s peak={int(peak[1])/2**20:.1f} MiB")
        return log


def words(log):
    return [int(v, 16) for v in re.findall(r"^0x([0-9a-fA-F]+)$", log, re.M)]


def boot():
    log = run('''emulation RunFor "0.260"
sysbus ReadDoubleWord 0x20000000
emulation RunFor "0.250"
sysbus ReadDoubleWord 0x20000000
sysbus.cpu ExecutedInstructions
emulation GetTimeSourceInfo''')
    require(words(log) == [1, 2, 510000 * 72], log)
    require("Elapsed Virtual Time: 00:00:00.510000000" in log, log)
    print("RENODE_BOOT_PASS F103 blink_count=1->2 virtual_us=510000")


def trace(slices, firmware="blink_uart", peripheral="gpioPortC", pin=13):
    setup = f'''emulation SetGlobalQuantum "0.000001"
python "events = []"
python "stamp = lambda: int(monitor.Machine.ElapsedVirtualTime.TimeElapsed.TotalNanoseconds)"
python "g = monitor.Machine['sysbus.{peripheral}'].Connections[{pin}]"
python "g.AddStateChangedHook(lambda b: events.append(('P',stamp(),int(b))))"
python "u = monitor.Machine['sysbus.usart1']"
python "u.CharReceived += lambda b: events.append(('U',stamp(),int(b)))"
python "import clr; clr.AddReference('System.Diagnostics.Process')"
python "from System.Diagnostics import Stopwatch"
python "watch = Stopwatch.StartNew()"
'''
    if firmware == "capture":
        # Explicit TIM2 alternate output selector required by the F103 model.
        setup += """python "monitor.Machine['sysbus.gpioPortA'].AlternateFunctionOutputs[0].ActiveFunction=2"
"""
    steps = "".join(f'emulation RunFor "{us / 1e6:.6f}"\n' for us in slices)
    if firmware == "capture":
        steps += "sysbus ReadDoubleWord 0x20000000\nsysbus ReadDoubleWord 0x20000008\n"
    log = run(setup + steps + '''python "print('METRIC %d' % watch.ElapsedMilliseconds)"
python "print(events)"
emulation GetTimeSourceInfo''', firmware)
    duration = sum(slices)
    require(f"Elapsed Virtual Time: 00:00:00.{duration:06d}000" in log, log)
    metrics = re.search(r"^METRIC (\d+)$", log, re.M)
    require(metrics, log)
    elapsed = int(metrics[1])
    require(elapsed > 0, metrics.group())
    print(f"{duration} us in {elapsed} ms ({duration/elapsed/1000:.3f}x)")
    events = [(kind, int(ns), int(value)) for kind, ns, value in
              re.findall(r"\('([PU])', (\d+), (\d+)\)", log)]
    times = [ns for _, ns, _ in events]
    require(times == sorted(times) and all(ns <= duration * 1000 for ns in times), events)
    return events, log


def blink():
    whole, _ = trace([250500])
    split, _ = trace([137, 249863, 1, 499])
    require(whole == split, (whole, split))
    # core_smoke checks these same PC13 levels and UART messages for both ELF and BIN.
    edges = [(ns, level) for kind, ns, level in whole if kind == "P"]
    reference = [(0, 1), (0, 0), (250001000, 1)]
    require(len(edges) == len(reference) and all(
        value == expected and abs(ns - target) <= 1000
        for (ns, value), (target, expected) in zip(edges, reference)), edges)
    ordered = bytes(value if kind == "U" else 0 for kind, _, value in whole)
    require(ordered == b"\0\0LED ON\r\n\0LED OFF\r\n", whole)
    print(f"RENODE_TRACE_PASS PC13_ns={edges} UART=17 replay=identical")


def capture():
    # Fixed PA0 -> PA6 jumper. Compare the actual pin, USART and IRQ-written SRAM.
    events, log = trace([5100], "capture", "gpioPortA", 0)
    edges = [(ns, level) for kind, ns, level in events if kind == "P"]
    uart = bytes(value for kind, _, value in events if kind == "U")
    require([v for _, v in edges] == [1, 0] * 4 + [1], events)
    rises = [ns for ns, high in edges if high]
    widths = [end - start for (start, _), (end, _) in zip(edges[::2], edges[1::2])]
    require(widths == [250000] * 4, widths)
    period, count = words(log)
    require(count == len(rises) and uart == f"{period:04d} us\r\n".encode(), (count, uart))
    require(all(b - a == period * 1000 for a, b in zip(rises, rises[1:])), rises)
    drift = rises[-1] - rises[0] - 4000000
    print(f"PA0 high_ns={widths} rising_ns={rises} TIM3_us={period} drift_ns={drift}")
    if abs(drift) > 1000 or period != 1000:
        # Only accept the measured 1.17.1 deviation as a known limitation of the pilot.
        require(period == 999 and drift == -4000 and "OC1PE" in log, log)
        print("RENODE_INCOMPATIBLE timer period and preload, keep Unicorn")
        return False
    return True


def debug():
    log = run('''sysbus.cpu AddHook 0x08000084 "self.Pause()"
start
python "import time"
python "cpu = monitor.Machine['sysbus.cpu']"
python "while not cpu.IsPaused: time.sleep(0.01)"
pause
sysbus.cpu PC
sysbus ReadDoubleWord 0x20000000
sysbus.cpu RemoveHooksAt 0x08000084
sysbus.cpu Step 1
sysbus.cpu Step 3
sysbus ReadDoubleWord 0x20000000
pause
sysbus.cpu ExecutionMode Continuous
emulation RunFor "0.510"
sysbus ReadDoubleWord 0x20000000''')
    require(words(log) == [0x08000084, 0, 0x08000088, 0x08000090, 1, 2], log)
    print("RENODE_DEBUG_PASS breakpoint=0x08000084 step=0x08000088 pc=0x08000090 blink_count=0->1->2")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--require-timing", action="store_true", help="fail on known timer deviations")
    args = parser.parse_args()
    boot()
    blink()
    debug()
    compatible = capture()
    if args.require_timing:
        require(compatible, "Renode timer accuracy gate failed")
    print("RENODE_PILOT_PASS timing=" + ("matched" if compatible else "incompatible"))
