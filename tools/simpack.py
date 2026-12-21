"""Offline SimLab board package tool. Only data files, never plugins with code."""
import argparse
import hashlib
import json
import os
from pathlib import Path
import re
import stat
import struct
import tempfile
import zipfile
import zlib
import urllib.parse
import urllib.request

ROOT = Path(__file__).resolve().parents[1]
DEFAULT = Path(os.environ.get("SIMLAB_BOARD_ROOT") or Path(os.environ.get("APPDATA", Path.home())) / "SimLab" / "boards")
FILES = {"manifest.json", "board.json", "pins.json", "README.md", "LICENSE"}
LIMIT = 65536
MCU = "simlab.mcu.stm32f103c8"
BUILTIN = "simlab.board.bluepill"
MODEL = {"model": "dual20", "units": "mm", "pitch": 2.54, "spacing": 20.32,
         "size": [53, 22], "origin": "center", "axis": "+X", "led": "PC13-low"}
PINS = "B12 B13 B14 B15 A8 A9 A10 A11 A12 A15 B3 B4 B5 B6 B7 B8 B9 G G 3V VB C13 C14 C15 A0 A1 A2 A3 A4 A5 A6 A7 B0 B1 B10 B11 R 3V G 5V".split()
SLOTS = [f"J{i//20+1}.{i%20+1}" for i in range(40)]


def unique(pairs):
    if len(dict(pairs)) != len(pairs):
        raise ValueError("duplicate key or terminal ID")
    return dict(pairs)


def check(ok, message):
    if not ok:
        raise ValueError(message)


def number(version):
    check(isinstance(version, str) and re.fullmatch(r"1\.(0|[1-9][0-9]{0,4})\.(0|[1-9][0-9]{0,4})", version), "version")
    return tuple(map(int, version.split(".")))


def matches(version, request):
    check(isinstance(request, str), "version requirement")
    if request.startswith("^"):
        return number(version) >= number(request[1:])  # API 1 only admits major 1
    return number(version) == number(request)


def versions(target):
    result = []
    for file in target.glob("*.simpack"):
        try:
            number(file.stem)
            if not file.is_symlink() and file.is_file():
                result.append(file.stem)
        except ValueError:
            continue
    return sorted(result, key=number, reverse=True)


def receipt(target, version):
    number(version)
    file = target/(version+".sha256")
    check(file.stat().st_size == 64, "missing version digest")
    return file.read_text(encoding="ascii")


def rollback(root, mid):
    target = directory(root, mid)
    pointer = target/"active.json"
    check(pointer.stat().st_size <= LIMIT, "pointer size")
    previous = json.loads(pointer.read_bytes())["previous"]
    number(previous)
    path = resolve(root, mid, previous)
    return install(path, root, receipt(target, previous))


def export(root, mid, output):
    target = directory(root, mid)
    m = current(target)
    path = target/(m["version"]+".simpack")
    data = path.read_bytes()
    check(output.suffix == ".simpack" and hashlib.sha256(data).hexdigest() ==
          json.loads((target/"active.json").read_bytes())["sha256"], "export mismatch")
    with output.open("xb") as stream:
        stream.write(data)


def resolve(root, mid, request):
    target = directory(root, mid)
    for version in versions(target):
        if matches(version, request):
            path = target/(version+".simpack")
            manifest, _ = validate(path)
            check(manifest["id"] == mid and manifest["version"] == version, "archive identity")
            check(hashlib.sha256(path.read_bytes()).hexdigest() == receipt(target, version), "archive changed")
            return path
    raise ValueError("no compatible version")


def validate_model(raw):
    check(len(raw)>=28 and struct.unpack_from("<4sII",raw)==(b"glTF",2,len(raw)), "GLB header")
    n, tag = struct.unpack_from("<I4s",raw,12)
    check(tag==b"JSON" and n%4==0 and n+28<=len(raw), "GLB JSON")
    size = len(raw)-28-n
    check(struct.unpack_from("<II",raw,20+n)==(size,0x004e4942), "GLB binary")
    doc = json.loads(raw[20:20+n], object_pairs_hook=unique)
    check(isinstance(doc,dict) and set(doc)<=set("asset scene scenes nodes meshes buffers bufferViews accessors".split())
          and isinstance(doc.get("asset"),dict) and doc["asset"].get("version")=="2.0"
          and doc.get("scene",0)==0 and doc.get("scenes")==[{"nodes":[0]}] and doc.get("nodes")==[{"mesh":0}]
          and doc.get("buffers")==[{"byteLength":size}], "single static GLB only")
    check(doc.get("meshes") in ([{"primitives":[{"attributes":{"POSITION":0}}]}],
                                [{"primitives":[{"attributes":{"POSITION":0},"mode":4}]}]), "triangle mesh")
    check(isinstance(doc.get("accessors"),list) and len(doc["accessors"])==1
          and isinstance(doc.get("bufferViews"),list) and len(doc["bufferViews"])==1, "GLB layout")
    a, v = doc["accessors"][0], doc["bufferViews"][0]
    check(isinstance(a,dict) and isinstance(v,dict) and
          dict({"byteOffset":0,"target":34962},**v)==dict(buffer=0,byteOffset=0,target=34962,byteLength=size)
          and {k:x for k,x in dict({"byteOffset":0},**a).items() if k not in ("min","max")}==
          dict(bufferView=0,byteOffset=0,componentType=5126,count=size//12,type="VEC3")
          and size>0 and size%36==0, "packed float positions")
    for x,y,z in struct.iter_unpack("<3f",raw[n+28:]):
        check(abs(x)<=.031 and -.0021<=y<=.0081 and abs(z)<=.0121, "board bounds")


def validate(path, internal=False):
    check(path.suffix == ".simpack" and path.stat().st_size <= 256*1024, "archive size or extension")
    data = {}
    with zipfile.ZipFile(path) as package:
        for item in package.infolist():
            key = item.orig_filename
            check(key in FILES | {"board.glb"} and key not in data, "unexpected path or duplicate entry")
            check(stat.S_IFMT(item.external_attr >> 16) in (0, stat.S_IFREG), "links forbidden")
            check(item.compress_type in (0, 8) and not item.flag_bits & 1, "unsupported compression or encryption")
            check(0 < item.file_size <= LIMIT, "file size")
            with package.open(item) as stream:
                raw = stream.read(LIMIT+1)
            check(len(raw) == item.file_size, "size mismatch")
            if key=="board.glb":
                validate_model(raw)
                data[key] = raw
            else:
                data[key] = raw.decode("utf8")
    check(data.keys() - {"board.glb"} == FILES and all(x.strip() for x in data.values()), "incomplete package")
    manifest, board, pins = [json.loads(data[k+".json"], object_pairs_hook=unique)
                             for k in ("manifest", "board", "pins")]
    check(isinstance(manifest, dict), "manifest")
    mid, name, version = [manifest.get(k) for k in ("id", "name", "version")]
    check(isinstance(mid, str) and re.fullmatch(r"[a-z][a-z0-9]{0,15}\.board\.[a-z][a-z0-9-]{0,31}", mid), "board id")
    check(internal or mid != BUILTIN, "reserved ID")
    check(isinstance(name, str) and name.isprintable() and 0 < len(name.strip()) <= len(name) <= 24, "name")
    number(version)
    deps = manifest.get("dependencies")
    check(isinstance(deps, dict) and set(deps) == {MCU} and matches("1.0.0", deps[MCU]), "unavailable MCU dependency")
    check(manifest == dict(id=mid, name=name, version=version, type="board", apiVersion="1",
                           entry="board.json", dependencies=deps), "API, fields or dependencies")
    check(board == MODEL, "unsupported model")
    check(isinstance(pins, dict) and set(pins) == set(SLOTS) and
          all(isinstance(pin, str) for pin in pins.values()) and sorted(pins.values()) == sorted(PINS), "pin map")
    # FirstLab has prewired rail jumpers at fixed breadboard columns.
    check(all(pins[s] == p for s, p in zip(SLOTS, PINS) if p in ("G", "3V")), "rail layout")
    return manifest, pins


def directory(root, mid):
    check(mid != BUILTIN and re.fullmatch(r"[a-z][a-z0-9]{0,15}\.board\.[a-z][a-z0-9-]{0,31}", mid), "invalid id")
    target = root / mid
    check(target.resolve() == root.resolve()/mid, "invalid destination")
    return target


def current(target):
    pointer = target/"active.json"
    check(pointer.stat().st_size <= LIMIT, "pointer size")
    data = json.loads(pointer.read_bytes())
    version = data["manifest"]["version"]
    check(isinstance(version, str) and re.fullmatch(r"1\.\d{1,5}\.\d{1,5}", version), "invalid version")
    archive = target/(version+".simpack")
    manifest, _ = validate(archive)
    check(manifest["id"] == target.name and manifest["version"] == version and
          hashlib.sha256(archive.read_bytes()).hexdigest() == data["sha256"], "integrity")
    return manifest


def inventory(root):
    result = []
    for folder in sorted(root.iterdir()) if root.exists() else []:
        try:
            target = directory(root, folder.name)
        except (ValueError, OSError):
            continue
        if not target.is_dir():
            continue
        previous = ""
        try:
            pointer = target/"active.json"
            check(pointer.stat().st_size <= LIMIT, "pointer size")
            meta = json.loads(pointer.read_bytes())
            check(isinstance(meta, dict), "invalid pointer")
            previous = meta.get("previous", "")
            if previous:
                number(previous)
            m = current(target)
            result.append(dict(id=m["id"], name=m["name"], version=m["version"],
                               previous=previous, versions=versions(target), dependency=m["dependencies"][MCU],
                               enabled=not (target/"disabled").exists()))
        except (ValueError, KeyError, TypeError, OSError, RuntimeError, zipfile.BadZipFile, zlib.error, RecursionError):
            result.append(dict(id=target.name, name=target.name, version="invalid", previous=previous if isinstance(previous, str) and len(previous)<=13 else "", enabled=False))
    return result


def manage(root, mid, action):
    target = directory(root, mid)
    check(target.is_dir(), "not installed")
    marker = target/"disabled"
    if action == "disable":
        if not marker.exists():
            marker.open("xb").close()
    elif action == "enable":
        current(target)
        marker.unlink(missing_ok=True)
    elif action == "uninstall":
        # Remove only package-owned files, never arbitrary content.
        for item in target.iterdir():
            if item.name in ("active.json", "disabled") or re.fullmatch(r"1\.\d+\.\d+\.(simpack|sha256)", item.name):
                item.unlink()
        if not any(target.iterdir()):
            target.rmdir()
    else:
        raise ValueError("unknown action")


def install(path, root, expected=None):
    root.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(dir=root) as folder:
        copy = Path(folder) / "board.simpack"
        with path.open("rb") as stream:
            copy.write_bytes(stream.read(256*1024+1))
        manifest, pins = validate(copy)
        mid, version = manifest["id"], manifest["version"]
        digest = hashlib.sha256(copy.read_bytes()).hexdigest()
        check(expected is None or digest == expected, "digest mismatch")
        target = directory(root, mid)
        target.mkdir(exist_ok=True)
        check(target.resolve().parent == root.resolve(), "invalid destination")
        archive = target / (version+".simpack")
        if archive.exists():
            stamp = target/(version+".sha256")
            if stamp.exists():
                check(receipt(target, version) == digest, "archive changed")
            check(archive.is_file() and not archive.is_symlink() and archive.stat().st_size <= 256*1024 and archive.read_bytes() == copy.read_bytes(), "version already exists with different content")
        else:
            copy.replace(archive)
        previous = ""
        active = target/"active.json"
        if active.exists():
            try:
                old = current(target)["version"]
                previous = json.loads(active.read_bytes()).get("previous", "") if old == version else old
                if old != version and not (target/(old+".sha256")).exists():
                    legacy = Path(folder)/"legacy"
                    legacy.write_text(json.loads(active.read_bytes())["sha256"], encoding="ascii")
                    legacy.replace(target/(old+".sha256"))
            except (OSError, ValueError, KeyError, TypeError, RuntimeError, zipfile.BadZipFile, zlib.error, RecursionError):
                previous = ""
        stamp = Path(folder)/"hash"
        stamp.write_text(digest, encoding="ascii")
        stamp.replace(target/(version+".sha256"))
        pointer = Path(folder) / "active.json"
        pointer.write_text(json.dumps(dict(manifest=manifest, pins=pins, sha256=digest, previous=previous)), encoding="utf8")
        pointer.replace(target / "active.json")
        return digest


def origin(url):
    check(isinstance(url, str) and url.isascii() and url.isprintable() and len(url) <= 2048, "invalid URL")
    parsed = urllib.parse.urlsplit(url)
    check(parsed.scheme == "https" and parsed.hostname and not parsed.username and not parsed.password
          and not parsed.fragment and "\\" not in url and " " not in url, "HTTPS required")
    return parsed.hostname, parsed.port or 443


class Direct(urllib.request.HTTPRedirectHandler):
    def redirect_request(self, *args):
        raise ValueError("redirect forbidden")


def download(url, size):
    origin(url)
    with urllib.request.build_opener(Direct).open(url, timeout=8) as response:
        data = response.read(size+1)
        check(len(data) <= size, "download too large")
        return data


def catalog(url, data, digest):
    check(hashlib.sha256(data).hexdigest() == digest, "index digest mismatch")
    rows = json.loads(data, object_pairs_hook=unique)
    check(isinstance(rows, list) and len(rows) <= 100, "index limit")
    seen = set()
    for row in rows:
        check(isinstance(row, dict) and set(row) == {"id", "version", "author", "license", "url",
              "size", "sha256", "dependency"}, "index fields")
        check(all(isinstance(value, str) and value.isprintable() and value.strip() and len(value) <= 512
                  for key, value in row.items() if key != "size"), "metadata")
        check(re.fullmatch(r"[a-z][a-z0-9]{0,15}\.board\.[a-z][a-z0-9-]{0,31}", row["id"])
              and row["id"] != BUILTIN and origin(row["url"]) == origin(url), "id or origin")
        number(row["version"])
        key = row["id"], row["version"]
        check(key not in seen and re.fullmatch("[0-9a-f]{64}", row["sha256"]), "duplicate or hash")
        seen.add(key)
        check(type(row["size"]) is int and 0 < row["size"] <= 262144, "package size")
        check(matches("1.0.0", row["dependency"]), "MCU dependency")
    return rows


def sync_index(root, url, digest):
    origin(url)
    data = download(url, LIMIT)
    rows = catalog(url, data, digest)
    root.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(dir=root) as tmp:
        cache = Path(tmp)/"index.json"
        cache.write_text(json.dumps(dict(url=url, digest=digest, data=data.hex())), encoding="ascii")
        cache.replace(root/"index.json")
    return rows


def cached(root):
    file = root/"index.json"
    if not file.exists():
        return []
    check(file.stat().st_size <= 3*LIMIT, "index limit")
    saved = json.loads(file.read_bytes())
    return catalog(saved["url"], bytes.fromhex(saved["data"]), saved["digest"])


def fetch(root, digest):
    row = next((r for r in cached(root) if r["sha256"] == digest), None)
    check(row, "refresh catalog first")
    data = download(row["url"], row["size"])
    check(len(data) == row["size"] and hashlib.sha256(data).hexdigest() == digest, "package digest mismatch")
    with tempfile.TemporaryDirectory(dir=root) as tmp:
        path = Path(tmp)/"download.simpack"
        path.write_bytes(data)
        manifest, _ = validate(path)
        check(all(manifest[k] == row[k] for k in ("id", "version")) and
              manifest["dependencies"][MCU] == row["dependency"], "manifest mismatch")
        return install(path, root)


def build(folder, dest):
    files = set(p.name for p in folder.iterdir())
    check(files - {"board.glb"} == FILES and not any(p.is_symlink() for p in folder.iterdir()), "unexpected source files")
    with zipfile.ZipFile(dest, "w") as package:
        for key in sorted(files):
            package.writestr(zipfile.ZipInfo(key), (folder/key).read_bytes() if key=="board.glb" else (folder/key).read_text(encoding="utf8").encode("utf8"))
    validate(dest, internal=True)


if __name__ == "__main__":
    cli = argparse.ArgumentParser(description=__doc__)
    cli.add_argument("action", choices=["export", "rollback", "sync", "catalog", "fetch", "build", "check", "install", "list", "select", "enable", "disable", "uninstall"])
    cli.add_argument("path", nargs="?", default=Path("."), type=Path)
    cli.add_argument("--root", type=Path, default=DEFAULT)
    cli.add_argument("--version", default="^1.0.0")
    cli.add_argument("--output", type=Path)
    cli.add_argument("--url")
    cli.add_argument("--sha256")
    args = cli.parse_args()
    try:
        if args.action == "export":
            check(args.output, "--output required")
            export(args.root, str(args.path), args.output)
        elif args.action == "rollback":
            print(rollback(args.root, str(args.path)))
        elif args.action == "sync":
            print(json.dumps(sync_index(args.root, args.url, args.sha256)))
        elif args.action == "catalog":
            print(json.dumps(cached(args.root)))
        elif args.action == "fetch":
            print(fetch(args.root, args.sha256))
        elif args.action == "build":
            build(args.path, args.path.with_suffix(".simpack"))
        elif args.action == "check":
            print(validate(args.path)[0])
        elif args.action == "select":
            print(install(resolve(args.root, str(args.path), args.version), args.root))
        elif args.action == "list":
            print(json.dumps(inventory(args.root)))
        elif args.action in ("enable", "disable", "uninstall"):
            manage(args.root, str(args.path), args.action)
        else:
            print(install(args.path, args.root, args.sha256))
    except (OSError, ValueError, KeyError, TypeError, RuntimeError, zipfile.BadZipFile, zlib.error, RecursionError) as exc:
        cli.error(str(exc))
