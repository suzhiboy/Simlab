"""Create the private Windows toolchain in a fresh staging directory."""
import hashlib
from pathlib import Path
import shutil
import subprocess
import sys
import zipfile


def build(root, stage):
    local = root / ".build-local"
    python = local / "python313.zip"
    if hashlib.sha256(python.read_bytes()).hexdigest() != "76f238f606250c87c6beac75dccd35ee99070a13490555936abb6cb64ecce3d0":
        raise ValueError("Expected CPython 3.13.12 embeddable x64")
    if stage.exists():
        raise FileExistsError(stage)
    subprocess.run([sys.executable, "-X", "utf8", "tools/portable.py"], cwd=root, check=True)
    with zipfile.ZipFile(local / "SimLab-win-x64.zip") as archive:
        archive.extractall(stage)
    shutil.copy2(root / "LICENSE", stage / "LICENSE")
    shutil.copytree(root / "installer/notices", stage / "notices", dirs_exist_ok=True)
    # Remap build-root strings in packaged debug metadata without shifting offsets.
    prefix = root.as_posix().encode("utf8") + b"/"
    if len(prefix) >= 10:
        public = b"C:/SimLab".ljust(len(prefix) - 1, b"_") + b"/"
        project = stage / "godot_project"
        assembly = project / ".godot/mono/temp/bin/Debug/SimLab.dll"
        symbols = str(root).encode("utf8") + b"\\"
        managed = assembly.read_bytes().replace(symbols, public.replace(b"/", b"\\"))
        assembly.write_bytes(managed.replace(prefix, public))
        for image in [project / "bin/simbridge.dll", *(project / "firmware").glob("*.elf")]:
            data = image.read_bytes()
            if prefix not in data:
                continue
            clean = data.replace(prefix, public)
            if image.suffix == ".elf":
                index = image.with_suffix(".debug.json")
                old = hashlib.sha256(data).hexdigest().encode()
                meta = index.read_bytes()
                if meta.count(old) != 1:
                    raise ValueError("Mismatched firmware index")
                index.write_bytes(meta.replace(old, hashlib.sha256(clean).hexdigest().encode()))
            image.write_bytes(clean)
    dest = stage / ".build-local"
    with zipfile.ZipFile(python) as archive:
        archive.extractall(dest / "python")
    ignore = shutil.ignore_patterns("__pycache__", "*.pyc", ".git")
    shutil.copytree(local / "py/elftools", dest / "py/elftools", ignore=ignore)
    shutil.copy2(local / "py/pyelftools-0.33.dist-info/licenses/LICENSE", stage / "notices/pyelftools.txt")
    llvm = local / "llvm-mingw-20251104-ucrt-x86_64"
    binary = dest / "llvm/bin"
    binary.mkdir(parents=True)
    for name in ("clang-21.exe", "ld.lld.exe", "llvm-objcopy.exe", "clangd.exe", "libLLVM-21.dll",
                 "libclang-cpp.dll", "libc++.dll", "libunwind.dll", "libwinpthread-1.dll", "libffi-8.dll"):
        shutil.copy2(llvm / "bin" / name, binary)
    shutil.copy2(llvm / "LICENSE.TXT", dest / "llvm")
    shutil.copytree(llvm / "lib/clang/21/include", dest / "llvm/lib/clang/21/include")
    sdk = dest / "hal-sdk"
    for part in ("cmsis/CMSIS/Core/Include", "device/Include", "hal/Inc"):
        shutil.copytree(local / "hal-sdk" / part, sdk / part, ignore=ignore)
    (sdk / "hal/Src").mkdir()
    for part in ("cmsis/LICENSE.txt", "device/License.md", "hal/LICENSE.md", "hal/Src/stm32f1xx_hal_gpio.c"):
        shutil.copy2(local / "hal-sdk" / part, sdk / part)
    subprocess.run(["pwsh", "-NoProfile", "-File", "installer/launcher.ps1", str(stage)], cwd=root, check=True)


if __name__ == "__main__":
    build(Path(__file__).resolve().parents[1], Path(sys.argv[1]).resolve())
