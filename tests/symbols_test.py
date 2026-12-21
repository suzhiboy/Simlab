"""Real ELF, BIN, DWARF and source identity regressions for the offline builder."""
from hashlib import sha256
import json
from pathlib import Path
import subprocess
import sys
from tempfile import TemporaryDirectory

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "tools"))
from make_debug_symbols import build


def reject(*args):
    try:
        build(*args)
    except ValueError as exc:
        print("Rejected:", exc)
        return
    raise AssertionError("accepted unverified input")


def check(cc, objcopy, image, tmp):
    source = tmp / "blink_uart.c"
    elf, binary = image / "blink_uart.elf", image / "blink_uart.bin"
    manifest = image / "blink_uart.build.json"
    original = (image / source.name).read_bytes()
    source.write_bytes(original)
    good = build(elf, binary, tmp, manifest)
    assert good["schema"] == 2 and good["lines"]
    assert any(v["name"] == "blink_count" for v in good["variables"])
    source.write_bytes(b"// inserted since compilation\n" + original)
    reject(elf, binary, tmp, manifest)
    reject(elf, binary, tmp)
    source.write_bytes(original)
    wrong = tmp / "wrong.json"
    wrong.write_text('{"elf_sha256":"invalid"}', encoding="utf-8")
    reject(elf, binary, tmp, wrong)
    wrong_bin = tmp / "wrong.bin"
    wrong_bin.write_bytes(bytes(8))
    reject(elf, wrong_bin, tmp, manifest)

    # Two compilation units, same local name. Force DWARF4 to exercise the
    # build-time manifest even on compilers emitting DWARF5 line checksums.
    src = {"main.c": """static volatile unsigned char count;
volatile unsigned char blink_count[2];
void other(void);
void Reset_Handler(void) { ++count; other(); for (;;) {} }
""", "other.c": """static volatile unsigned char count;
void other(void) { ++count; }
"""}
    sources = {}
    for name, code in src.items():
        data = code.encode()
        (tmp / name).write_bytes(data)
        sources[name] = sha256(data).hexdigest()
    target = ["--target=arm-none-eabi", "-fuse-ld=lld"] if "clang" in cc else []
    subprocess.run([cc, *target, "-gdwarf-4", "-mcpu=cortex-m3", "-mthumb", "-nostdlib",
                    "-ffreestanding", "-Wl,--build-id=none", "-T", ROOT / "firmware/stm32f103.ld",
                    *src, "-o", "dup.elf"], cwd=tmp, check=True)
    subprocess.run([objcopy, "-O", "binary", "dup.elf", "dup.bin"], cwd=tmp, check=True)
    elf, binary = tmp / "dup.elf", tmp / "dup.bin"
    proof = tmp / "dup.build.json"
    proof.write_text(json.dumps(dict(elf_sha256=sha256(elf.read_bytes()).hexdigest(),
                                     source_sha256=sources)), encoding="utf-8")
    reject(elf, binary, tmp)
    result = build(elf, binary, tmp, proof)
    counts = [v for v in result["variables"] if v["name"].startswith("count @ ")]
    assert len({v["name"] for v in counts}) == len({v["address"] for v in counts}) == 2
    (tmp / "other.c").write_bytes(b"\n" + src["other.c"].encode())
    reject(elf, binary, tmp, proof)
    print("SYMBOLS_PASS stale source, manifest, BIN and duplicate static names")


if __name__ == "__main__":
    with TemporaryDirectory() as directory:
        check(sys.argv[1], sys.argv[2], Path(sys.argv[3]), Path(directory))
