"""Build a local Windows x64 trial archive from the verified desktop payload."""
import hashlib
import os
from pathlib import Path
import subprocess
import urllib.request
import zipfile

ROOT = Path(__file__).resolve().parents[1]
LOCAL = ROOT / ".build-local"
ENGINE = "Godot_v4.3-stable_mono_win64"
NOTICES = {
    "LICENSE.txt": ("godotengine/godot/4.3-stable/LICENSE.txt", "b0435e3b3e4e55238f05f4b306f30524a1b2e20147810d436eaa554fa6855c80"),
    "COPYRIGHT.txt": ("godotengine/godot/4.3-stable/COPYRIGHT.txt", "7d27f1b25c53ccf2304e3dd05ed8e6fc957d3e9be079512fac784b1b6441aecd"),
    "COPYING": ("unicorn-engine/unicorn/2.1.4/COPYING", "6f04ae8364d0079a192b14635f4b1da294ce18724c034c39a6a41d1b09df6100"),
    "COPYING.LIB": ("gcc-mirror/gcc/releases/gcc-14.2.0/COPYING.LIB", "a9bdde5616ecdd1e980b44f360600ee8783b1f99b8cc83a2beb163a0a390e861"),
}


def notice(name):
    source, digest = NOTICES[name]
    path = LOCAL / name
    if path.exists():
        data = path.read_bytes()
    else:
        with urllib.request.urlopen("https://raw.githubusercontent.com/" + source, timeout=30) as response:
            data = response.read()
    if hashlib.sha256(data).hexdigest() != digest:
        raise ValueError("Unexpected license digest: " + name)
    return data


def payload():
    files = subprocess.check_output(["git", "ls-files", "-z", "--", "godot_project", "examples/pc13",
                                     "examples/hal_gpio"], cwd=ROOT).decode().split("\0")
    for name in files:
        if name and not name.startswith("godot_project/tests/"):
            yield ROOT / name
    # Source-only checkouts generate these locally outside the Git index.
    generated = ROOT / "godot_project/firmware"
    for pattern in ("*.elf", "*.bin", "*.debug.json", "source/*.c"):
        for file in sorted(generated.glob(pattern)):
            if file.relative_to(ROOT).as_posix() not in files:
                yield file
    for dll in ("simbridge.dll", "libunicorn.dll"):
        file = ROOT / "godot_project/bin" / dll
        if file.relative_to(ROOT).as_posix() not in files:
            yield file
    for name in ("godot_project/tests/PortableSmoke.gd", "Run-Managed.cmd", "firmware/runtime.ld",
                 "firmware/startup.c", "firmware/stm32f103.ld", "tools/compile_lab.py", "tools/simpack.py",
                 "tools/make_debug_symbols.py", "tools/requirements-debug.txt", "tools/setup-hal.ps1"):
        yield ROOT / name
    for name in ("SimLab.dll", "SimLab.deps.json", "SimLab.runtimeconfig.json", "GodotSharp.dll", "GodotSharpEditor.dll"):
        yield ROOT / "godot_project/.godot/mono/temp/bin/Debug" / name
    for suffix in (".exe", "_console.exe"):
        yield LOCAL / ENGINE / (ENGINE + suffix)
    for file in (LOCAL / ENGINE / "GodotSharp/Api/Debug").glob("*"):
        if file.suffix in (".dll", ".json"):
            yield file
    runtime = LOCAL / "dotnet"
    for name in ("dotnet.exe", "LICENSE.txt", "ThirdPartyNotices.txt"):
        yield runtime / name
    version = max((p for p in (runtime / "shared/Microsoft.NETCore.App").glob("8.0.*") if p.is_dir()),
                  key=lambda p: int(p.name.split(".")[-1])).name
    yield runtime / "host/fxr" / version / "hostfxr.dll"
    yield from (runtime / "shared/Microsoft.NETCore.App" / version).glob("*")


def build():
    destination = LOCAL / "SimLab-win-x64.zip"
    temp = destination.with_suffix(".partial")
    for required in ("godot_project/Main.tscn", "godot_project/bin/simbridge.dll", "godot_project/bin/libunicorn.dll",
                     "godot_project/firmware/blink_uart.elf", "examples/pc13/blink.simfw"):
        if not (ROOT / required).is_file():
            raise FileNotFoundError(required)
    with zipfile.ZipFile(temp, "w", zipfile.ZIP_DEFLATED, compresslevel=4) as archive:
        for file in payload():
            if not file.is_file() or file.is_symlink() or not file.resolve().is_relative_to(ROOT):
                raise ValueError(file)
            archive.write(file, file.relative_to(ROOT).as_posix())
        for name in NOTICES:
            archive.writestr("notices/" + name, notice(name))
        archive.write(LOCAL / "godot-cpp-fbbf9ec4efd8f1055d00edb8d926eef8ba4c2cce/LICENSE.md", "notices/godot-cpp.md")
        archive.write(ROOT / "tests/portable.ps1", "tests/portable.ps1")
        for name in ("QUICKSTART.md", "English1000.png", "SIMPACK.md"):
            archive.write(ROOT / "docs" / name, "docs/" + name)
        archive.write(ROOT / "examples/cross40.simpack", "examples/cross40.simpack")
        archive.write(ROOT / "docs/PORTABLE.md", "使用说明.txt")
    os.replace(temp, destination)
    digest = hashlib.sha256(destination.read_bytes()).hexdigest()
    script = (ROOT / "tools/install.ps1").read_text(encoding="ascii")
    (LOCAL / "Install-SimLab.ps1").write_text(script.replace("@SHA256@", digest), encoding="ascii")
    with zipfile.ZipFile(destination) as archive:
        print(destination, digest, destination.stat().st_size, "bytes compressed,",
              sum(item.file_size for item in archive.infolist()), "bytes installed")


if __name__ == "__main__":
    build()
