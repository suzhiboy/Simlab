"""Build isolated invalid board fixtures for both validator implementations."""
import hashlib
import json
from pathlib import Path
import sys
from zipfile import ZipFile

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "examples"))
from model import encode, model


def samples():
    raw = model()
    length = int.from_bytes(raw[12:16], "little")
    data = raw[28 + length:]
    yield "binary_length", raw[:20 + length] + bytes(4) + raw[24 + length:]
    yield "truncated", raw[:-1]
    yield "oversize", bytes(65537)
    for name, field, key, value in [
        ("offset", "bufferViews", "byteOffset", 12),
        ("stride", "bufferViews", "byteStride", 48),
        ("count", "accessors", "count", 65536),
        ("format", "accessors", "componentType", 5123),
        ("node", "nodes", "mesh", 1),
    ]:
        doc = json.loads(raw[20:20 + length])
        doc[field][0][key] = value
        yield name, encode(doc, data)


if __name__ == "__main__":
    source = Path(__file__).resolve().parents[1] / "examples/cross40.simpack"
    with ZipFile(source) as package:
        manifest = json.loads(package.read("manifest.json"))
        for name, raw in [("valid", model()), ("executable", model()), *samples()]:
            folder = Path(sys.argv[1]) / name
            folder.mkdir(parents=True, exist_ok=True)
            path = folder / "1.0.0.simpack"
            with ZipFile(path, "w") as out:
                for key in package.namelist():
                    out.writestr(key, package.read(key))
                out.writestr("board.glb", raw)
                if name == "executable":
                    out.writestr("sensor.wasm", b"\0asm\1\0\0\0")
            pointer = dict(manifest=manifest, sha256=hashlib.sha256(path.read_bytes()).hexdigest())
            (folder / "active.json").write_text(json.dumps(pointer), encoding="utf8")
