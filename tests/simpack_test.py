import json
from pathlib import Path
import sys
import tempfile
import unittest
from unittest.mock import patch
import zipfile

sys.path.insert(0, str(Path(__file__).resolve().parents[1]/"tools"))
import simpack as sp


class BoardTests(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.root = Path(temp.name)
        self.file = self.root/"test.simpack"
        self.folder = sp.ROOT/"examples"/"cross40"
        self.data = {k: (self.folder/k).read_bytes() for k in sp.FILES}

    def pack(self, **changes):
        with zipfile.ZipFile(self.file, "w") as z:
            for key, value in {**self.data, **changes}.items():
                z.writestr(key, value)
        return self.file

    def test_behavior_rejected(self):
        with self.assertRaises(ValueError):
            sp.validate(self.pack(**{"sensor.wasm": b"\0asm\1\0\0\0"}))

    def test_creator(self):
        import creator
        kit = self.root/"kit"
        creator.init(kit)
        creator.validate(kit)
        with self.assertRaises(FileExistsError):
            creator.init(kit)
        for name, key, value in [("amber.simpart","pins",["K −","A +"]),
                                 ("amber.simpart","tint","000000"),
                                 ("lesson.simlab","instructions",{}),
                                 ("lesson.simlab","board_id","wrong")]:
            path = kit/name
            original = path.read_bytes()
            data = json.loads(original)
            data[key] = value
            path.write_text(json.dumps(data),encoding="utf8")
            with self.assertRaises(ValueError):
                creator.validate(kit)
            path.write_bytes(original)
        (kit/"board/README.md").write_bytes(b"changed")
        with self.assertRaises(ValueError):
            creator.validate(kit)

    def test_glb(self):
        sys.path.insert(0, str(sp.ROOT/"examples"))
        from model import model, encode
        raw = model()
        sp.validate(self.pack(**{"board.glb":raw}))
        length = int.from_bytes(raw[12:16],"little")
        doc = json.loads(raw[20:20+length])
        data = raw[28+length:]
        for bad in [raw[:-1], encode(doc,data[:-12]), encode(doc,b"\\xff"*12+data[12:]),
                    encode(dict(doc,images=[{"uri":"../external"}]),data),
                    encode(dict(doc,buffers=[{"uri":"outside","byteLength":len(data)}]),data)]:
            with self.assertRaises(ValueError):
                sp.validate(self.pack(**{"board.glb":bad}))

    def test_input_limits(self):
        from board_limits import samples
        sp.install(self.pack(), self.root)
        active = self.root/"simlab.board.cross"/"active.json"
        original = active.read_bytes()
        manifest = json.loads(self.data["manifest.json"])
        manifest["version"] = "1.1.0"
        for name, raw in samples():
            with self.subTest(name=name):
                self.pack(**{"board.glb":raw, "manifest.json":json.dumps(manifest)})
                with self.assertRaises(ValueError):
                    sp.install(self.file, self.root)
                self.assertEqual(active.read_bytes(), original)
                self.assertFalse((active.parent/"1.1.0.simpack").exists())
        archive = self.pack().read_bytes()
        for raw in [archive[:-12], bytes(256*1024+1)]:
            self.file.write_bytes(raw)
            with self.assertRaises((ValueError, zipfile.BadZipFile)):
                sp.install(self.file, self.root)
            self.assertEqual(active.read_bytes(), original)

    def test_schema(self):
        schema = json.loads((sp.ROOT/"docs/board.schema.json").read_bytes())
        fields = schema["properties"]
        for key, value in json.loads(self.data["manifest.json"]).items():
            rule = fields["manifest.json"]["properties"][key]
            if "pattern" in rule:
                self.assertRegex(value, rule["pattern"])
        self.assertEqual(fields["board.json"]["const"], sp.MODEL)
        self.assertEqual(fields["pins.json"]["required"], sp.SLOTS)

    def test_invalid(self):
        link = zipfile.ZipInfo("LICENSE")
        link.external_attr = 0o120777 << 16
        for key, value in [("../evil", b"x"), ("C:/evil", b"x"), ("x.dll", b"x"),
                           ("LICENSE", b"x"*65537), ("pins.json", b'{"J1.1":"G","J1.1":"G"}'),
                           ("board.json", b'{"model":"../a"}')]:
            with self.assertRaises(ValueError):
                sp.validate(self.pack(**{key: value}))
        pins = json.loads(self.data["pins.json"])
        pins["J2.18"], pins["J2.5"] = pins["J2.5"], pins["J2.18"]
        with self.assertRaises(ValueError):
            sp.validate(self.pack(**{"pins.json": json.dumps(pins)}))
        self.pack()
        with zipfile.ZipFile(self.file, "a") as z, self.assertWarns(UserWarning):
            z.writestr(link, "outside")
        with self.assertRaises(ValueError):
            sp.validate(self.file)
        for key, value in [("apiVersion","2"), ("version","1.01.2"), ("id",sp.BUILTIN),
                           ("dependencies",{}), ("script","run")]:
            m = json.loads(self.data["manifest.json"])
            m[key] = value
            with self.assertRaises(ValueError):
                sp.validate(self.pack(**{"manifest.json":json.dumps(m)}))

    def test_lifecycle(self):
        sp.install(self.pack(), self.root)
        mid = "simlab.board.cross"
        for action in ["disable", "enable", "uninstall"]:
            sp.manage(self.root, mid, action)
            rows = sp.inventory(self.root)
            if action == "uninstall":
                self.assertEqual(rows, [])
            else:
                self.assertEqual(rows[0]["enabled"], action == "enable")
        for bad in [sp.BUILTIN, "../bad"]:
            with self.assertRaises(ValueError):
                sp.manage(self.root, bad, "disable")

    def test_catalog(self):
        data = self.pack().read_bytes()
        url = "https://boards.example/index.json"
        row = dict(id="simlab.board.cross", version="1.0.0", author="Lab", license="local",
                   size=len(data), url="https://boards.example/cross.simpack", dependency="^1.0.0",
                   sha256=sp.hashlib.sha256(data).hexdigest())
        raw = json.dumps([row]).encode()
        digest = sp.hashlib.sha256(raw).hexdigest()
        with patch.object(sp, "download", return_value=raw):
            self.assertEqual(sp.sync_index(self.root, url, digest), [row])
            with self.assertRaises(ValueError):
                sp.sync_index(self.root, url, "0"*64)
        self.assertEqual(sp.cached(self.root), [row])
        for bad in ["http://boards.example/index", "file:///tmp/x", "https://other.example/x"]:
            invalid = json.dumps([dict(row, url=bad)]).encode()
            with self.assertRaises(ValueError):
                sp.catalog(url, invalid, sp.hashlib.sha256(invalid).hexdigest())
        with patch.object(sp, "download", return_value=data):
            self.assertEqual(sp.fetch(self.root, row["sha256"]), row["sha256"])
        with patch.object(sp, "download", return_value=data[:-1]), self.assertRaises(ValueError):
            sp.fetch(self.root, row["sha256"])
        self.assertTrue(sp.inventory(self.root)[0]["enabled"])

    def test_rollback(self):
        mid = "simlab.board.cross"
        first = sp.install(self.pack(), self.root)
        m = json.loads(self.data["manifest.json"])
        m["version"] = "1.1.0"
        second = sp.install(self.pack(**{"manifest.json":json.dumps(m)}), self.root)
        target = self.root/mid
        old = target/"1.0.0.simpack"
        original = old.read_bytes()
        old.write_bytes(original+b"changed")
        with self.assertRaises(ValueError):
            sp.rollback(self.root, mid)
        self.assertEqual(sp.current(target)["version"], "1.1.0")
        old.write_bytes(original)
        (target/"1.1.0.simpack").write_bytes(b"broken")
        self.assertEqual(sp.rollback(self.root, mid), first)
        self.assertEqual(sp.current(target)["version"], "1.0.0")
        copy = self.root/"copy.simpack"
        sp.export(self.root, mid, copy)
        self.assertEqual(copy.read_bytes(), original)
        with self.assertRaises(ValueError):
            sp.install(copy, self.root, second)

    def test_versions(self):
        m = json.loads(self.data["manifest.json"])
        for version in ("1.2.0", "1.10.0", "1.0.1"):
            m.update(version=version, dependencies={sp.MCU:"1.0.0"})
            sp.install(self.pack(**{"manifest.json":json.dumps(m)}), self.root)
        self.assertEqual(sp.resolve(self.root, m["id"], "^1.2.0").name, "1.10.0.simpack")
        self.assertEqual(sp.resolve(self.root, m["id"], "1.2.0").name, "1.2.0.simpack")
        with self.assertRaises(ValueError):
            sp.resolve(self.root, m["id"], "^1.11.0")
        for deps in [{sp.MCU:"^1.0.1"}, {m["id"]:"1.0.0"}, {sp.MCU:"*"}]:
            m.update(dependencies=deps)
            with self.assertRaises(ValueError):
                sp.install(self.pack(**{"manifest.json":json.dumps(m)}), self.root)
        self.assertEqual(sp.inventory(self.root)[0]["version"], "1.0.1")

    def test_install(self):
        sp.build(self.folder, self.file)
        digest = sp.install(self.file, self.root)
        active = self.root/"simlab.board.cross"/"active.json"
        self.assertEqual(json.loads(active.read_text())["sha256"], digest)
        with self.assertRaises(ValueError):
            sp.install(self.pack(LICENSE="other"), self.root)
        old = active.read_bytes()
        m = json.loads(self.data["manifest.json"])
        m["version"] = "1.1.0"
        self.pack(**{"manifest.json":json.dumps(m)})
        replace = Path.replace

        def fail(src, dest):
            if dest == active:
                raise OSError("locked")
            return replace(src, dest)

        with patch.object(Path, "replace", fail), self.assertRaises(OSError):
            sp.install(self.file, self.root)
        self.assertEqual(active.read_bytes(), old)
        sp.install(self.file, self.root)
        self.assertNotEqual(active.read_bytes(), old)
        sp.install(active.parent/"1.0.0.simpack", self.root)
        self.assertEqual(json.loads(active.read_bytes()), dict(json.loads(old), previous="1.1.0"))


if __name__ == "__main__":
    unittest.main()
