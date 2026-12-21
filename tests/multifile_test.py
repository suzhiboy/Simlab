"""Exercise project builds with the same compiler as the desktop."""
import json
from pathlib import Path
import shutil
import sys
import tempfile

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "tools"))
from compile_lab import compile_source, compilation_database


def run(root):
    shutil.copytree(ROOT / "examples/pc13", root)
    target = root / "blink.simfw"
    config = json.loads(target.read_text())
    db = compilation_database(target)
    assert {Path(entry["file"]) for entry in db} == {root / name for name in config["sources"] + config["headers"]}
    for entry in db:
        args = entry["arguments"]
        assert {"-Og", "-mcpu=cortex-m3", "-ffreestanding", "--target=arm-none-eabi",
                str(root / "include"), *("-D" + d for d in config["defines"])} <= set(args)
        assert args[-1] == entry["file"] and entry["directory"] == str(root)
    assert len(compilation_database(root / "main.c")) == 1
    assert "-DUSE_HAL_DRIVER" in compilation_database(ROOT / "examples/hal_gpio/hal.simfw")[0]["arguments"]
    first = compile_source(target, False)
    header = root / "include/led.h"
    header.write_text(header.read_text().replace("250", "100"))
    second = compile_source(target, False)
    assert first.read_bytes() != second.read_bytes()
    assert "250" in (first.parent / "source/include/led.h").read_text()
    assert "100" in (second.parent / "source/include/led.h").read_text()

    if (ROOT / ".build-local/hal-sdk/hal/Src/stm32f1xx_hal_gpio.c").exists():
        shutil.copyfile(ROOT / "examples/hal_gpio/hal_blink.c", root / "hal.c")
        target.write_text(json.dumps({"sources": ["hal.c"], "startup": "custom", "hal_gpio": True}))
        assert compile_source(target, False).is_file()

    other = root / "alt/led.c"
    other.parent.mkdir()
    other.write_text("void other(void){ *(volatile unsigned*)0x20000008 = 42; }")
    main = root / "main.c"
    main.write_text("void other(void);\n" + main.read_text().replace("led_init();", "other(); led_init();"))
    config["sources"].append("alt/led.c")
    target.write_text(json.dumps(config))
    third = compile_source(target, False)
    rows = json.loads(third.with_suffix(".debug.json").read_text(encoding="utf8"))["lines"]
    assert {r["file"] for r in rows} >= {"alt/led.c", "drivers/led.c", "main.c"}
    for change in [{"sources": ["../other.c"]}, {"sources": ["main.c", "main.c"]},
                   {"headers": ["missing.h"]}, {"defines": ["-o"]}, {"command": "invalid"},
                   {"startup": "invalid"}, {"include_dirs": [".."]}]:
        target.write_text(json.dumps({**config, **change}))
        for action in (compile_source, compilation_database):
            try:
                action(target, False)
            except (ValueError, FileNotFoundError):
                continue
            raise AssertionError(change)
    target.write_text(json.dumps(config))
    other.write_text("invalid C;\n")
    try:
        compile_source(target, False)
    except RuntimeError as exc:
        assert str(other) in str(exc) and ":1:" in str(exc), exc
    else:
        raise AssertionError("Expected C error")


if __name__ == "__main__":
    with tempfile.TemporaryDirectory() as directory:
        run(Path(directory) / "中文 工程")
    print("MULTIFILE_PASS")
