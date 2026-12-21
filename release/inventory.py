"""Inventory the actual archive, including transitive runtime files."""
import hashlib
import json
import sys
from pathlib import Path
from zipfile import ZipFile

local = Path.cwd() / ".build-local"
components = []
with ZipFile(local / "SimLab-win-x64.zip") as kit:
    for item in kit.infolist():
        components.append({
            "type": "file", "name": item.filename,
            "hashes": [{"alg": "SHA-256", "content": hashlib.sha256(kit.read(item)).hexdigest()}],
        })
    version = next(n.split("/")[-2] for n in kit.namelist() if n.endswith("/System.Private.CoreLib.dll"))
for name, version, license_id in (
    ("Microsoft.NETCore.App", version, "MIT"),
    ("Godot", "4.3-stable-mono", "MIT"),
    ("godot-cpp", "fbbf9ec4efd8f1055d00edb8d926eef8ba4c2cce", "MIT"),
    ("Unicorn", "2.1.4", "GPL-2.0-only"),
    ("libelf", "unverified", "LGPL"),
):
    components.append({"type": "library", "name": name, "version": version,
                       "licenses": [{"license": {"name": license_id}}]})
path = local / "SimLab.cdx.json"
expected = {
    "bomFormat": "CycloneDX", "specVersion": "1.5", "version": 1, "components": components,
}
if sys.argv[1:] == ["--check"]:
    if json.loads(path.read_text(encoding="utf8")) != expected:
        sys.exit("Inventory does not match archive")
else:
    path.write_text(json.dumps(expected, indent=2), encoding="utf8")
