"""Build an F103 C file, .simfw project or bundled HAL GPIO example."""
import argparse
from hashlib import sha256
import json
import os
from pathlib import Path
import re
import shutil
import subprocess
import sys
import tempfile

ROOT = Path(__file__).resolve().parents[1]
LOCAL = ROOT / ".build-local"
SDK = LOCAL / "hal-sdk"
sys.path[:0] = [str(ROOT / "tools"), str(LOCAL / "py")]


def run(args, directory):
    result = subprocess.run(args, cwd=directory, stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
                            encoding="utf-8", errors="replace", timeout=45)
    if result.returncode:
        raise RuntimeError(result.stdout[:4000] or f"Compiler exited with {result.returncode}")
    return result.stdout[:4000]


def tool(key, fallback):
    private = LOCAL / "llvm/bin" / {"ARM_GCC": "clang-21.exe", "ARM_OBJCOPY": "llvm-objcopy.exe"}[key]
    if private.is_file():
        return str(private)
    cache = LOCAL / "out" / "CMakeCache.txt"
    if cache.is_file():
        for line in cache.read_text(encoding="utf-8").splitlines():
            if line.startswith(key + ":"):
                value = Path(line.partition("=")[2])
                if value.is_file():
                    return str(value)
    found = shutil.which(fallback)
    if found:
        return found
    raise RuntimeError(f"Missing {key}. Configure CMake or install {fallback}.")


def project_inputs(src, destination=None):
    """Validate inputs and optionally snapshot them for a build."""
    base = destination or src.parent
    folders = {Path(".")}
    if src.stat().st_size > 65536:
        raise ValueError("Project manifest too large")
    config = json.loads(src.read_text(encoding="utf-8-sig"))
    fields = {"sources", "headers", "include_dirs", "defines", "startup", "hal_gpio"}
    if not isinstance(config, dict) or set(config) - fields:
        raise ValueError("Unknown project field")
    startup = config.get("startup", "main")
    hal = config.get("hal_gpio", False)
    if startup not in ("main", "custom") or type(hal) is not bool:
        raise ValueError("Invalid startup or hal_gpio")

    def strings(key):
        values = config.get(key, [])
        if not isinstance(values, list) or len(values) > 100 or not all(
                isinstance(v, str) and 0 < len(v) <= 220 for v in values):
            raise ValueError(f"Invalid list: {key}")
        return values

    def validate(name):
        if (name.split("/")[0].casefold() == "_simlab" or
                any(not re.fullmatch(r"[\w .+-]+", p) or p.strip() != p or
                    p.endswith(".") or re.fullmatch(r"CON|AUX|NUL|PRN|(?:COM|LPT)[0-9]", p.split(".")[0], re.I) for p in name.split("/"))):
            raise ValueError(f"Invalid project path: {name}")

    units = strings("sources")
    headers = strings("headers")
    if not units or len(units) + len(headers) > 100:
        raise ValueError("Expected 1–100 inputs including a C file")
    flags = []
    seen = set()
    size = 0
    for names, ext in ((units, ".c"), (headers, ".h")):
        for name in names:
            validate(name)
            if not name.endswith(ext) or name.casefold() in seen:
                raise ValueError(f"Duplicate or wrong extension: {name}")
            seen.add(name.casefold())
            origin = (src.parent / name).resolve(strict=True)
            if not origin.is_relative_to(src.parent) or not origin.is_file():
                raise ValueError(f"Outside project: {name}")
            length = origin.stat().st_size
            if not 0 < length <= 1024 * 1024:
                raise ValueError(f"Source empty or larger than 1 MiB: {name}")
            size += length
            if size > 8 * 1024 * 1024:
                raise ValueError("Project sources exceed 8 MiB")
            folders.update(Path(name).parents)
            if destination:
                target = destination / name
                target.parent.mkdir(parents=True, exist_ok=True)
                shutil.copyfile(origin, target)
    for folder in strings("include_dirs"):
        if folder != ".":
            validate(folder)
        if Path(folder) not in folders:
            raise ValueError(f"Missing include directory: {folder}")
        flags += ["-I", base / folder]
    for macro in strings("defines"):
        if not re.fullmatch(r"[A-Za-z_]\w*(=[+-]?[\w.]+)?", macro, re.ASCII):
            raise ValueError(f"Invalid macro: {macro}")
        flags.append("-D" + macro)
    if destination:
        (destination.parent / "project.simfw").write_text(
            json.dumps(config, ensure_ascii=False), encoding="utf-8")
    return ([base / n for n in units], [base / n for n in headers],
            flags, startup == "main", hal)


def compiler_flags(cc, use_hal):
    flags = ["-std=c11", "-mcpu=cortex-m3", "-mthumb", "-Og", "-g3", "-ffreestanding",
             "-fno-builtin", "-fno-common", "-fno-stack-protector", "-fno-unwind-tables",
             "-fno-asynchronous-unwind-tables", "-ffunction-sections", "-fdata-sections",
             "-nostdlib"]
    if "clang" in Path(cc).name:
        flags += ["--target=arm-none-eabi", "-gdwarf-5"]
    else:
        flags += ["-gdwarf-4"]
    if use_hal:
        flags += ["-DSTM32F103xB", "-DUSE_HAL_DRIVER", "-I", ROOT / "examples/hal_gpio",
                  "-I", SDK / "hal/Inc", "-I", SDK / "device/Include", "-I", SDK / "cmsis/CMSIS/Core/Include"]
    return flags


def compilation_database(path, use_hal=False):
    """Describe editable units without creating a build or running a compiler."""
    cc = tool("ARM_GCC", "arm-none-eabi-gcc")
    src = path.resolve(strict=True)
    if src.suffix.lower() == ".simfw":
        units, headers, extra, _, use_hal = project_inputs(src)
    elif src.is_file() and src.suffix.lower() == ".c":
        units, headers, extra = [src], [], []
        use_hal = use_hal or src == ROOT / "examples/hal_gpio/hal_blink.c"
    else:
        raise ValueError("Select a C file or .simfw project.")
    flags = [cc, *compiler_flags(cc, use_hal), *extra]
    if "clang" not in Path(cc).name:
        flags.append("--target=arm-none-eabi")
    base = path.absolute().parent
    commands = []
    for unit in units + headers:
        file = base / unit.relative_to(src.parent)
        args = [*flags, "-x", "c", "-c", file]
        commands.append(dict(directory=str(base), file=str(file), arguments=list(map(str, args))))
    return commands


def compile_source(path, use_hal, diagnostics=None):
    import make_debug_symbols

    cc = tool("ARM_GCC", "arm-none-eabi-gcc")
    objcopy = tool("ARM_OBJCOPY", "arm-none-eabi-objcopy")
    src = path.resolve(strict=True)
    project = src.suffix.lower() == ".simfw"
    if not src.is_file() or (not project and src.suffix.lower() != ".c"):
        raise ValueError("Select a C source file.")
    output = Path(os.environ.get("SIMLAB_DATA_DIR") or LOCAL) / "user-builds"
    run_id = os.environ.get("SIMLAB_VERIFY_RUN", "")
    if re.fullmatch(r"[0-9a-f]{32}", run_id):
        output = LOCAL / ("verify-" + run_id) / "builds"
    output.mkdir(parents=True, exist_ok=True)
    # Unique permanent output. Old projects keep their own binary and sources.
    dest = Path(tempfile.mkdtemp(prefix="f103-", dir=output))
    sources = dest / "source"
    sources.mkdir()
    name = src.stem
    headers, extra = [], []
    if project:
        inputs, headers, extra, runtime, use_hal = project_inputs(src, sources)
    else:
        program = sources / src.name
        shutil.copyfile(src, program)
        inputs = [program]
        code = re.sub(rb"//[^\n]*|/\*.*?\*/", b" ", program.read_bytes(), flags=re.S)
        runtime = not use_hal and not re.search(rb"\bReset_Handler\s*\(", code)
    if runtime:
        startup = sources / "_simlab/startup.c"
        startup.parent.mkdir()
        shutil.copyfile(ROOT / "firmware/startup.c", startup)
        inputs.append(startup)
    script = "runtime.ld" if runtime else "stm32f103.ld"
    if use_hal:
        driver = SDK / "hal/Src/stm32f1xx_hal_gpio.c"
        if not driver.is_file():
            raise RuntimeError("HAL SDK missing. Run tools/setup-hal.ps1 first.")
        module = sources / ("_simlab" if project else "driver") / driver.name
        module.parent.mkdir(exist_ok=True)
        shutil.copyfile(driver, module)
        inputs.append(module)
    flags = compiler_flags(cc, use_hal)
    flags += ["-Wl,--gc-sections", "-Wl,--build-id=none", "-T", ROOT / "firmware" / script]
    if "clang" in Path(cc).name:
        flags.append("-fuse-ld=lld")
    elf = dest / (name + ".elf")
    binary = dest / (name + ".bin")
    hashes = {p.relative_to(sources).as_posix(): sha256(p.read_bytes()).hexdigest() for p in inputs + headers}
    def display_paths(message):
        # Preserve the path opened in the IDE across Windows junctions.
        for file in inputs + headers:
            rel = file.relative_to(sources)
            if rel.parts[0] != "_simlab" and not (use_hal and file == module):
                original = path.absolute().parent / rel if project else path.absolute()
                pattern = r"[\\/]".join(re.escape(part) for part in file.as_posix().split("/"))
                message = re.sub(pattern, lambda _: str(original), message)
        return message

    try:
        output_text = run([cc, *flags, *extra, *inputs, "-o", elf], dest)
    except RuntimeError as exc:
        raise RuntimeError(display_paths(str(exc))) from exc
    if diagnostics is not None and output_text:
        diagnostics.append(display_paths(output_text))
    run([objcopy, "-O", "binary", elf, binary], dest)
    manifest = dest / "build.json"
    manifest.write_text(json.dumps({"elf_sha256": sha256(elf.read_bytes()).hexdigest(),
                                    "source_sha256": hashes}), encoding="utf-8")
    symbols = make_debug_symbols.build(elf, binary, sources, manifest)
    if project:
        symbols["simfw"] = json.loads((dest / "project.simfw").read_text(encoding="utf-8"))
        symbols["source_sha256"].update(hashes)
        symbols["files"] = list(hashes)
    else:
        symbols["files"].sort(key=lambda file: file != src.name)
    (dest / (name + ".debug.json")).write_text(json.dumps(symbols, ensure_ascii=False), encoding="utf-8")
    return elf


def inspect_tools():
    result = {"Python": sys.executable if sys.version_info >= (3, 9) else ""}
    for key, fallback in (("ARM_GCC", "arm-none-eabi-gcc"), ("ARM_OBJCOPY", "arm-none-eabi-objcopy")):
        try:
            result[key] = tool(key, fallback)
        except RuntimeError:
            result[key] = ""
    try:
        import make_debug_symbols
        import elftools
        result["pyelftools"] = elftools.__file__
    except (ImportError, SystemExit):
        result["pyelftools"] = ""
    return result


if __name__ == "__main__":
    if sys.argv[1:] == ["--inspect"]:
        print(json.dumps(inspect_tools()))
        sys.exit(0)
    parser = argparse.ArgumentParser()
    parser.add_argument("source", type=Path)
    parser.add_argument("--hal", action="store_true")
    parser.add_argument("--compile-commands", action="store_true")
    args = parser.parse_args()
    try:
        if args.compile_commands:
            print(json.dumps(compilation_database(args.source, args.hal)))
            sys.exit(0)
        diagnostics = []
        image = compile_source(args.source, args.hal, diagnostics)
        print(json.dumps({"elf": image.as_posix(), "diagnostics": "".join(diagnostics)}))
    except Exception as error:
        print(json.dumps({"error": str(error)}))
        sys.exit(1)
