"""Check the Git index against the inputs of a successful C# run."""
import hashlib
import json
from pathlib import Path
import subprocess
import sys

INPUTS = ["core", "gdextension", "godot_project", "firmware", "tests", "examples",
          "tools", "CMakeLists.txt", "Run-*.cmd", ".gitattributes"]
STAMP = Path(".build-local/csharp-inputs.sha256")


def git(*args):
    return subprocess.check_output(["git", *args])


def fingerprint(staged):
    entries = {}
    for record in git("ls-files", "-sz", "--", *INPUTS).split(b"\0"):
        if record:
            meta, path = record.split(b"\t", 1)
            entries[path.decode()] = meta.split()[1]
    if not staged:
        for name in git("ls-files", "-oz", "--exclude-standard", "--", *INPUTS).split(b"\0"):
            if name:
                entries[name.decode()] = None
        paths = sorted(p for p in entries if Path(p).is_file())
        entries = {}
        for start in range(0, len(paths), 50):
            group = paths[start:start+50]
            hashes = git("hash-object", "--", *group).splitlines()
            if len(group) != len(hashes):
                sys.exit("Incomplete worktree fingerprint")
            entries.update(zip(group, hashes))
    digest = hashlib.sha256()
    for path in sorted(entries):
        digest.update(path.encode() + b"\0" + entries[path])
    return digest.hexdigest()


def check_index():
    tracked = git("ls-files", "-z").decode().split("\0")
    if [p for p in tracked if p.startswith("Run-") and p.endswith(".cmd")] != ["Run-Managed.cmd"]:
        sys.exit("Keep Run-Managed.cmd as the single desktop launcher")
    for path in tracked:
        if path.startswith((".build-local/", ".lib-transfer/", "tools/godot/", "godot_project/obj/", "godot_project/.godot/")):
            sys.exit(f"Local build artifact staged: {path}")
    for path in ("godot_project/SimLab.csproj", "godot_project/SimulationSession.cs",
                 "godot_project/WiringCircuit.cs", "godot_project/CircuitTopology.cs",
                 "godot_project/PwmMetrics.cs", "godot_project/NuGet.Config",
                 "godot_project/SessionFactory.gd", "tools/managed.ps1",
                 "tests/verify.ps1", "AGENTS.md"):
        if path not in tracked:
            sys.exit(f"Missing shared project file: {path}")
    for name in ("blink_uart", "timer_pwm", "uart_lab", "uart_led", "uart_digit", "key_led", "key_rate", "key_debounce", "key_exti", "key_dual", "pwm_devices", "key_matrix", "adc_dimmer", "irq_dma", "weather", "capture", "exti_multi", "sampling"):
        base = "godot_project/firmware/"
        index = json.loads(git("show", f":{base}{name}.debug.json"))
        expected = {base + name + "." + ext: index[ext + "_sha256"] for ext in ("bin", "elf")}
        for prefix in ("firmware/", base + "source/"):
            expected[prefix + name + ".c"] = index["source_sha256"][name + ".c"]
        for path, sha in expected.items():
            if hashlib.sha256(git("show", ":" + path)).hexdigest() != sha:
                sys.exit(f"Rebuild and stage the matching firmware set: {path}")
    if git("diff", "--cached", "--name-only", "--", *INPUTS):
        if not STAMP.exists() or STAMP.read_text().strip() != fingerprint(True):
            sys.exit("Staged inputs differ from the verified build. Run ./tests/verify.ps1 "
                     "and stage the complete tested change.")


if __name__ == "__main__":
    if sys.argv[1:] == ["staged"]:
        check_index()
    elif sys.argv[1:] == ["worktree"]:
        print(fingerprint(False))
    else:
        sys.exit("Usage: repo_check.py staged|worktree")
