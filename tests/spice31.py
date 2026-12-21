"""Independent fixed-circuit ngspice experiment. No project files or user netlists."""
import argparse
import math
import os
from pathlib import Path
import re
import subprocess
import sys
import tempfile
import time

DIVIDER_ERROR_V = 1e-6
RC_ERROR_V = 1e-4
STEP_US = 5
STOP_US = 6000
SUPPLY = 3.3
TAU_US = 1000


class ExperimentStopped(RuntimeError):
    pass


def check(ok, reason):
    if not ok:
        raise ExperimentStopped(reason)


def validate(rows):
    peak = [0.0] * 3
    previous = 0
    for t, mid, up, down in rows:
        check(0 < t - previous <= STEP_US + 1e-6, f"invalid time step at {t} us")
        previous = t
        decay = SUPPLY * math.exp(-t / TAU_US)
        expected = (SUPPLY * 2 / 3, SUPPLY - decay, decay)
        for i, (v, target) in enumerate(zip((mid, up, down), expected)):
            error = abs(v - target)
            limit = DIVIDER_ERROR_V if i == 0 else RC_ERROR_V
            check(error <= limit, f"node {i} at {t} us: {v} V, expected {target} +/- {limit}")
            peak[i] = max(peak[i], error)
    check(abs(previous - STOP_US) < 1e-6, "incomplete transient")
    return peak


def solve(conflict=False):
    exe = Path(os.environ.get("SIMLAB_NGSPICE", ""))
    check(exe.is_file(), "set SIMLAB_NGSPICE to the ngspice console executable")
    circuit = f"""SimLab divider, charging and discharging
V1 src 0 3.3
{'V2 src 0 1' if conflict else '* no conflicting source'}
R1 src mid 1000
R2 mid 0 2000
R3 src up 10000
C1 up 0 100n IC=0
R4 down 0 10000
C2 down 0 100n IC=3.3
.options reltol=1e-8 abstol=1e-12
.control
set wr_singlescale
set numdgt=15
tran {STEP_US}u {STOP_US}u 0 {STEP_US}u uic
wrdata trace.txt v(mid) v(up) v(down)
quit
.endc
.end
"""
    with tempfile.TemporaryDirectory() as tmp:
        folder = Path(tmp)
        (folder / "lab.cir").write_text(circuit, encoding="ascii")
        proc = subprocess.run([exe.resolve(), "-n", "-b", "lab.cir"], cwd=folder,
                              stdin=subprocess.DEVNULL, stdout=subprocess.PIPE,
                              stderr=subprocess.STDOUT, timeout=10)
        log = proc.stdout.decode(errors="replace")
        # The control script can exit zero even after an aborted transient.
        if re.search(r"singular matrix|timestep too small|convergence failed|aborted", log, re.I):
            raise ExperimentStopped("ngspice 未收敛，请检查电源冲突和接地")
        check(not proc.returncode and not re.search(r"error:|fatal", log, re.I), log[-600:])
        output = folder / "trace.txt"
        check(output.is_file() and output.stat().st_size <= 2**20, "missing or oversized trace")
        rows = []
        for line in output.read_text(encoding="ascii").splitlines():
            t, mid, up, down = map(float, line.split())
            rows.append((t * 1e6, mid, up, down))
        return rows


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--replay", type=Path, help="path to the native mixed_test executable")
    args = parser.parse_args()
    start = time.perf_counter()
    rows = solve()
    elapsed = time.perf_counter() - start
    errors = validate(rows)
    print(f"SPICE_CURVE_PASS points={len(rows)} peak_V={errors} process_ms={elapsed*1000:.2f}")
    if args.replay:
        firmware = Path(__file__).resolve().parents[1] / "godot_project/firmware"
        trace = "".join(f"{t} {up} {down}\n" for t, _, up, down in rows)
        replay = subprocess.run([args.replay.resolve(), firmware / "sampling.elf",
                                 firmware / "sampling.bin", "--trace"],
                                input=trace, capture_output=True, text=True, timeout=10)
        check(replay.returncode == 0 and "MIXED_PASS ngspice" in replay.stdout,
              "ADC replay failed: " + replay.stderr[-600:])
        print(replay.stdout.strip())
    try:
        solve(conflict=True)
    except ExperimentStopped as exc:
        check("未收敛" in str(exc), str(exc))
        print(f"SPICE_STOP_PASS 预期故障，实验已停止。{exc}")
    else:
        raise ExperimentStopped("conflicting sources accepted")


if __name__ == "__main__":
    try:
        main()
    except (ExperimentStopped, OSError, ValueError, subprocess.TimeoutExpired) as exc:
        sys.exit(f"模拟电路实验已停止。{exc}")
