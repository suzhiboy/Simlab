"""Audit SimLab builds and create a verified, deduplicated archive. Never deletes."""
import argparse
from hashlib import sha256
import json
import os
from pathlib import Path
import re
from zipfile import ZipFile, ZIP_DEFLATED

ROOT = Path(__file__).resolve().parents[1] / ".build-local" / "user-builds"
NAME = re.compile(r"f103-[a-z0-9_]{8}")


def references(documents):
    keep = set()
    for doc in documents:
        raw = doc.read_text(encoding="utf-8-sig", errors="replace")
        # Also protect incomplete autosaves and escaped JSON paths.
        keep.update(NAME.findall(raw.lower()))
        if "\\u" in raw:
            try:
                keep.update(NAME.findall(json.dumps(json.loads(raw), ensure_ascii=False).lower()))
            except ValueError:
                raise ValueError(f"Check escaped references manually: {doc}")
    return keep


def inventory(base):
    result = {}
    for folder, dirs, files in os.walk(base, onerror=fail):
        for name in dirs + files:
            path = Path(folder, name)
            if path.is_symlink() or getattr(path, "is_junction", lambda: False)():
                raise ValueError(f"Linked path: {path}")
            key = path.relative_to(base).as_posix()
            result[key] = sha256(path.read_bytes()).hexdigest() if name in files else None
    return result


def fail(error):
    raise error


def archive(root, documents, output):
    keep = references(documents)
    builds = {}
    seen = set()
    with ZipFile(output, "x", ZIP_DEFLATED) as z:
        for item in sorted(root.iterdir()):
            if not NAME.fullmatch(item.name) or item.name in keep:
                continue
            if not item.is_dir() or item.resolve() != item:
                raise ValueError(f"Unexpected build path: {item}")
            entries = inventory(item)
            if "source" not in entries or any(
                digest and not (key.startswith("source/") and key.endswith((".c", ".h"))
                                or "/" not in key and (key in ("project.simfw", "build.json")
                                                       or key.endswith((".elf", ".bin", ".debug.json"))))
                for key, digest in entries.items()
            ):
                continue
            builds[item.name] = entries
            for key, digest in entries.items():
                if digest and digest not in seen:
                    z.write(item / key, digest)
                    seen.add(digest)
        z.writestr("manifest.json", json.dumps(builds, ensure_ascii=False))
    with ZipFile(output) as z:
        if json.loads(z.read("manifest.json")) != builds or any(
                sha256(z.read(key)).hexdigest() != key for key in seen):
            raise ValueError("Backup verification failed")
    print(f"Verified {len(builds)} builds, {len(seen)} unique files, kept {len(list(root.iterdir()))-len(builds)}")


def restore(root, backup, name):
    if not NAME.fullmatch(name) or root.resolve() != root:
        raise ValueError("Invalid restore location")
    with ZipFile(backup) as z:
        entries = json.loads(z.read("manifest.json"))[name]
        dest = root / name
        for key, digest in entries.items():
            if (not key or any(p in ("", ".", "..") or p.endswith((" ", ".")) for p in key.split("/"))
                    or any(c in key for c in "\\:") or not (dest / key).resolve().is_relative_to(dest)):
                raise ValueError("Invalid archive path")
            if digest is not None and sha256(z.read(digest)).hexdigest() != digest:
                raise ValueError("Corrupt archive")
        dest.mkdir(exist_ok=False)
        for key, digest in entries.items():
            path = dest / key
            if digest is None:
                path.mkdir(parents=True, exist_ok=True)
            else:
                path.parent.mkdir(parents=True, exist_ok=True)
                with path.open("xb") as f:
                    f.write(z.read(digest))


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("backup", type=Path)
    group = parser.add_mutually_exclusive_group(required=True)
    group.add_argument("--documents", type=Path, help="UTF-8 list of project, backup and configuration paths")
    group.add_argument("--restore", help="Exact f103-xxxxxxxx directory name to recover")
    args = parser.parse_args()
    if args.restore:
        restore(ROOT, args.backup, args.restore)
    else:
        paths = args.documents.read_text(encoding="utf-8-sig").splitlines()
        if not paths:
            parser.error("No documents supplied")
        archive(ROOT, map(Path, paths), args.backup)
