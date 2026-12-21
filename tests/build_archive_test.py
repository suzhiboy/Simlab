"""Keep referenced builds intact and restore snapshots without overwriting."""
import json
from pathlib import Path
import sys
from tempfile import TemporaryDirectory
import unittest
from zipfile import ZipFile

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "tools"))
from build_archive import archive, inventory, restore


class BuildArchiveTests(unittest.TestCase):
    def test_roundtrip(self):
        with TemporaryDirectory() as temp:
            base = Path(temp).resolve()
            builds = base / "user-builds"
            for n in range(5):
                source = builds / f"f103-0000000{n}" / "source"
                source.mkdir(parents=True)
                (source / "主程序.c").write_bytes(b"test")
            (source.parent / "notes.txt").touch()
            doc = base / "old.simlab.bak"
            doc.write_text(r'{"index":"../f103-00000000/main.debug.json",'
                           r'"target":"D:\\f103-0000000\u0031\\source\\main.c"}', encoding="utf8")
            backup = base / "backup.zip"
            before = inventory(builds)
            archive(builds, [doc], backup)
            self.assertEqual(before, inventory(builds))
            with ZipFile(backup) as z:
                self.assertEqual(set(json.loads(z.read("manifest.json"))),
                                 {"f103-00000002", "f103-00000003"})
                self.assertEqual(len(z.namelist()), 2)
            name = "f103-00000002"
            with self.assertRaises(FileExistsError):
                restore(builds, backup, name)
            restore(base, backup, name)
            self.assertEqual(inventory(base / name), inventory(builds / name))

    def test_bad_path(self):
        with TemporaryDirectory() as temp:
            base = Path(temp).resolve()
            backup = base / "bad.zip"
            name = "f103-00000001"
            with ZipFile(backup, "w") as z:
                z.writestr("manifest.json", json.dumps({name: {"../outside": None}}))
            with self.assertRaises(ValueError):
                restore(base, backup, name)
            self.assertFalse((base / "outside").exists())


if __name__ == "__main__":
    unittest.main()
