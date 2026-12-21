"""Check the two private link layouts against the debugger's explicit target."""
from hashlib import sha256
import json
from pathlib import Path
import sys

root = Path(__file__).resolve().parent
sys.path.insert(0, str(root.parent / "tools"))
from make_debug_symbols import build

folder = Path(sys.argv[1])
source = root / "target_fixture.c"
for name, target, address in (("c8", "STM32F103C8T6", 0x08008000), ("cb", "STM32F103CBT6", 0x08010000)):
    elf = folder / (name + ".elf")
    binary = elf.with_suffix(".bin")
    manifest = elf.with_suffix(".build.json")
    manifest.write_text(json.dumps({"elf_sha256": sha256(elf.read_bytes()).hexdigest(),
                                    "source_sha256": {source.name: sha256(source.read_bytes()).hexdigest()}}))
    index = build(elf, binary, root, manifest, target=target)
    if not any(row["address"] >= address for row in index["lines"]):
        raise ValueError("missing probe source lines")
    if name == "cb":
        try:
            build(elf, binary, root, manifest)
        except ValueError as error:
            if "flash image size" not in str(error):
                raise
        else:
            raise ValueError("C8 accepted CB symbols")
print("TARGET_SYMBOLS_PASS")
