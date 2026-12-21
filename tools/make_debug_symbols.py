#!/usr/bin/env python3
"""Generate the STM32F103 debugger's offline symbol index (Python 3.9+).

Only fixed-address integer, boolean and pointer objects are watchable. Stack
locals, register-resident or optimized-out values, aggregates and untyped ELF
symbols are intentionally omitted. No target code or external debug links run.
"""
import argparse
from collections import Counter, defaultdict
from hashlib import sha256, md5
from io import BytesIO
import json
import os
from pathlib import Path
import posixpath
import tempfile

try:
    from elftools.elf.elffile import ELFFile
    from elftools.common.exceptions import ELFError, DWARFError
except ImportError as exc:
    raise SystemExit("Install pyelftools: python -m pip install -r tools/requirements-debug.txt") from exc


FLASH = 0x08000000
FLASH_BYTES = {"STM32F103C8T6": 64 * 1024, "STM32F103CBT6": 128 * 1024}
RAM = 0x20000000
RAM_END = RAM + 20 * 1024
SOURCE_SUFFIXES = {".c", ".h", ".cpp", ".cc", ".hpp", ".hh", ".cxx", ".hxx", ".s", ".asm", ".inc", ".inl"}


def text(value):
    return value.decode("utf-8", "replace") if isinstance(value, bytes) else value


def attribute(die, name, default=None):
    attr = die.attributes.get(name)
    return attr.value if attr is not None else default


def path_key(path):
    # Interpret foreign build paths lexically. Never open or stat DWARF paths.
    path = path.replace("\\", "/")
    return posixpath.normpath(path).casefold() if os.name == "nt" else posixpath.normpath(path)


class Sources:
    def __init__(self, root, built):
        self.built = built
        self.root = root.resolve(strict=True)
        if not self.root.is_dir():
            raise ValueError("--source-root must be a directory")
        self.exact = {}
        self.by_name = defaultdict(list)
        self.info = {}
        for directory, children, files in os.walk(self.root, followlinks=False):
            folder = Path(directory)
            children[:] = [d for d in children if self.safe(folder / d)]
            for filename in files:
                path = folder / filename
                if path.suffix.lower() not in SOURCE_SUFFIXES or not self.safe(path) or not path.is_file():
                    continue
                rel = path.relative_to(self.root).as_posix()
                if any(c in rel for c in ":\\\n\r\t"):
                    continue
                self.exact[path_key(path.as_posix())] = rel
                self.exact[path_key(rel)] = rel
                self.by_name[path_key(filename)].append(rel)

    def safe(self, path):
        return not path.is_symlink() and path.resolve().is_relative_to(self.root)

    def lookup(self, program, index, comp_dir):
        # File and directory indexes are zero based only in DWARF v5 line tables.
        base = 0 if program.header.version >= 5 else 1
        entries = program.header.file_entry
        if not 0 <= index - base < len(entries):
            return None
        entry = entries[index - base]
        dirs = program.header.include_directory
        directory = ""
        if entry.dir_index is not None and 0 <= entry.dir_index - base < len(dirs):
            directory = text(dirs[entry.dir_index - base])
        path = ""
        for part in (comp_dir, directory, text(entry.name)):
            part = part.replace("\\", "/")
            if part.startswith("/") or part[1:2] == ":":
                path = part
            else:
                path = posixpath.join(path, part)
        key = path_key(path)
        rel = self.exact.get(key)
        if not rel and (key.startswith("/") or key[1:2] == ":"):
            # A moved build is recoverable only with a unique local basename.
            choices = self.by_name.get(posixpath.basename(key), [])
            if len(choices) == 1:
                rel = choices[0]
        if rel:
            local = self.root / rel
            if not self.safe(local):
                return None
            data = local.read_bytes()
            # A hash computed now cannot establish which revision the compiler saw.
            names = program.header.get("file_names") or []
            digest = names[index-base].get("DW_LNCT_MD5") if names else None
            actual = sha256(data).hexdigest()
            if digest and bytes(digest) != bytes(16):
                if md5(data, usedforsecurity=False).digest() != bytes(digest):
                    raise ValueError(f"{rel}: source differs from DWARF line table")
            elif self.built.get(rel) != actual:
                raise ValueError(f"{rel}: no matching build-time source digest; rebuild with a snapshot")
            self.info[rel] = (actual, len(data.splitlines()))
        return rel


def verify_image(elf, binary, flash_end):
    if not (elf.elfclass == 32 and elf.little_endian and elf["e_machine"] == "EM_ARM"
            and elf["e_type"] == "ET_EXEC"):
        raise ValueError("expected a linked little-endian ELF32 ARM executable")
    if not 8 <= len(binary) <= flash_end - FLASH:
        raise ValueError("invalid flash image size for target")
    code = []
    last = 0
    for segment in elf.iter_segments():
        if segment["p_type"] != "PT_LOAD" or not segment["p_filesz"]:
            continue
        start = segment["p_paddr"] - FLASH
        end = start + segment["p_filesz"]
        if start < 0 or end > len(binary) or binary[start:end] != segment.data():
            raise ValueError("ELF load segments do not match --bin; rebuild both from the same firmware")
        last = max(last, end)
        if segment["p_flags"] & 1:
            lo = segment["p_vaddr"]
            if FLASH <= lo < lo + segment["p_filesz"] <= flash_end:
                code.append((lo, lo + segment["p_filesz"]))
    if not code or last != len(binary):
        raise ValueError("no matching executable flash image or unexpected trailing BIN data")
    return code


def add_lines(cu, program, sources, code, rows):
    comp_dir = text(attribute(cu.get_top_DIE(), "DW_AT_comp_dir", b""))
    paths = {}
    previous = None
    for entry in program.get_entries():
        state = entry.state
        if state is None:
            continue
        pc = state.address & ~1
        # The last row at one PC covers the nonempty instruction interval.
        if previous is not None:
            start, file, line = previous
            if file and 0 < line <= sources.info[file][1] and start < pc:
                for lo, hi in code:
                    if lo <= start < hi:
                        rows[start] = dict(address=start, end_address=min(pc, hi), file=file, line=line)
                        break
        previous = None
        if not state.end_sequence and state.line:
            if state.file not in paths:
                paths[state.file] = sources.lookup(program, state.file, comp_dir)
            previous = (pc, paths[state.file], state.line)


def scalar_type(die):
    # Follow typedef and qualifier chains, not array elements or struct fields.
    for _ in range(32):
        if "DW_AT_type" not in die.attributes:
            return None
        die = die.get_DIE_from_attribute("DW_AT_type")
        size = attribute(die, "DW_AT_byte_size")
        if die.tag == "DW_TAG_pointer_type":
            return size or 4, False
        if die.tag in ("DW_TAG_base_type", "DW_TAG_enumeration_type"):
            encoding = attribute(die, "DW_AT_encoding")
            # DW_ATE_boolean, signed, signed_char, unsigned, unsigned_char
            if encoding in (2, 5, 6, 7, 8):
                return size, encoding in (5, 6)
            return None
        if die.tag not in {"DW_TAG_typedef", "DW_TAG_const_type", "DW_TAG_volatile_type",
                           "DW_TAG_restrict_type", "DW_TAG_atomic_type"}:
            return None
    return None


def collect_variables(elf, dwarf, flash_end):
    # An object symbol establishes binding, storage and extent, not signedness.
    symbols = elf.get_section_by_name(".symtab")
    if symbols is None:
        return []
    objects = defaultdict(list)
    for sym in symbols.iter_symbols():
        if sym["st_info"]["type"] != "STT_OBJECT" or not isinstance(sym["st_shndx"], int):
            continue
        addr, size = sym["st_value"], sym["st_size"]
        if size not in (1, 2, 4) or not sym.name:
            continue
        if not (RAM <= addr < addr + size <= RAM_END or FLASH <= addr < addr + size <= flash_end):
            continue
        section = elf.get_section(sym["st_shndx"])
        if section["sh_flags"] & 2 and not section["sh_flags"] & 0x400:  # ALLOC, not TLS
            objects[(addr, size)].append(sym)
    values = {}
    for cu in dwarf.iter_CUs():
        for die in cu.iter_DIEs():
            if die.tag != "DW_TAG_variable":
                continue
            name = text(attribute(die, "DW_AT_name", b""))
            loc = attribute(die, "DW_AT_location")
            if not name or not isinstance(loc, (list, bytes)) or not loc:
                continue
            if len(loc) == 5 and loc[0] == 3:  # DW_OP_addr
                addr = int.from_bytes(loc[1:], "little")
            elif loc[0] == 0xa1 and 2 <= len(loc) <= 6 and loc[-1] < 128 and all(x >= 128 for x in loc[1:-1]):
                # One DW_OP_addrx, no location list or expression suffix.
                index = sum((v & 127) << (7*i) for i,v in enumerate(loc[1:]))
                addr = dwarf.get_addr(cu, index)
            else:
                continue
            layout = scalar_type(die)
            if not layout:
                continue
            size, signed = layout
            matches = objects.get((addr, size), [])
            sym = next((s for s in matches if s.name == name), None)
            if sym is None and len(matches) == 1:
                sym = matches[0]  # compiler-renamed function-local static
            if sym is not None:
                kind = "static" if sym["st_info"]["bind"] == "STB_LOCAL" else "global"
                values[(name, addr)] = dict(name=name, address=addr, size=size, signed=signed, kind=kind)
    names = Counter(name for name, _ in values)
    for (name, addr), obj in values.items():
        if names[name] > 1:
            obj["name"] = f"{name} @ {addr:08X}"
    return [values[key] for key in sorted(values)]


def build(elf_path, bin_path, source_root, manifest=None, *, target="STM32F103C8T6"):
    data = elf_path.read_bytes()
    binary = bin_path.read_bytes()
    elf = ELFFile(BytesIO(data))
    if target not in FLASH_BYTES:
        raise ValueError("unknown build target")
    flash_end = FLASH + FLASH_BYTES[target]
    code = verify_image(elf, binary, flash_end)
    if not elf.has_dwarf_info(strict=True):
        raise ValueError("missing DWARF; use an unstripped ELF built with -g")
    dwarf = elf.get_dwarf_info(follow_links=False)
    built = {}
    if manifest:
        proof = json.loads(manifest.read_text(encoding="utf-8"))
        if not isinstance(proof,dict) or proof.get("elf_sha256") != sha256(data).hexdigest():
            raise ValueError("build manifest does not belong to this ELF")
        built = proof.get("source_sha256")
        if not isinstance(built,dict):
            raise ValueError("missing build-time source digests")
    sources = Sources(source_root, built)
    rows = {}
    for cu in dwarf.iter_CUs():
        program = dwarf.line_program_for_CU(cu)
        if program:
            add_lines(cu, program, sources, code, rows)
    if not rows:
        raise ValueError("no executable DWARF lines resolved under --source-root")
    lines = [rows[key] for key in sorted(rows)]
    files = sorted({row["file"] for row in lines})
    return dict(schema=2, files=files, lines=lines, variables=collect_variables(elf, dwarf, flash_end),
                elf_sha256=sha256(data).hexdigest(), bin_sha256=sha256(binary).hexdigest(),
                source_sha256={file: sources.info[file][0] for file in files})


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--target", choices=FLASH_BYTES, default="STM32F103C8T6")
    parser.add_argument("elf", type=Path)
    parser.add_argument("--source-root", type=Path, required=True)
    parser.add_argument("--bin", type=Path, required=True)
    parser.add_argument("--output", type=Path, required=True)
    parser.add_argument("--manifest", type=Path, help="ELF and source digests captured during compilation")
    args = parser.parse_args()
    try:
        if args.output.suffix.lower() != ".json" or args.output.resolve() in (
                args.elf.resolve(), args.bin.resolve()):
            raise ValueError("--output must be a separate .json file")
        result = build(args.elf, args.bin, args.source_root, args.manifest, target=args.target)
        args.output.parent.mkdir(parents=True, exist_ok=True)
        with tempfile.NamedTemporaryFile("w", encoding="utf-8", newline="\n", delete=False,
                                         dir=args.output.parent) as fp:
            json.dump(result, fp, indent=2, ensure_ascii=False)
            fp.write("\n")
        try:
            os.replace(fp.name, args.output)
        finally:
            Path(fp.name).unlink(missing_ok=True)
    except (OSError, ValueError, ELFError, DWARFError) as exc:
        parser.error(str(exc))
    print(f"{args.output}: {len(result['lines'])} PC intervals, "
          f"{len(result['variables'])} fixed-address watches "
          "(stack/register/optimized-out values not included)")


if __name__ == "__main__":
    main()
