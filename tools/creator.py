"""Offline starter and preflight checks for a Slate-compatible PC13 workshop."""
import argparse
import hashlib
import json
from pathlib import Path
import re
import shutil
import subprocess
import sys
import tempfile
import zipfile

import simpack as sp


def read(path, limit):
    sp.check(path.stat().st_size <= limit and not path.is_symlink(), str(path))
    return json.loads(path.read_bytes(), object_pairs_hook=sp.unique)


def hardware(archive):
    info, pins = sp.validate(archive)
    return dict(id=info["id"], version=info["version"], terminals=pins,
                sha256=hashlib.sha256(archive.read_bytes()).hexdigest(),
                mcu=sp.MCU, mcu_version="1.0.0")


def component(path):
    part = read(path,4096)
    pins = {"led":["A +","K −"], "button":["COM","NO"], "switch":["COM","OUT"], "probe":["IN"]}
    sp.check(isinstance(part,dict) and len(part)==6 and part.get("apiVersion")=="1" and
             re.fullmatch(r"[a-z][a-z0-9]{0,15}\.component\.[a-z][a-z0-9-]{0,31}",part["id"]) and
             1<=len(part["name"])<=16 and part["name"].isprintable() and part["name"].strip()==part["name"] and
             re.fullmatch("[a-fA-F0-9]{6}",part["tint"]) and part["behavior"] in pins and
             part["pins"]==pins[part["behavior"]], "component fields or pin order")
    return part


def init(folder):
    folder.mkdir(parents=True)
    subprocess.run([sys.executable, str(sp.ROOT/"examples/model.py"), str(folder/"board")],check=True)
    shutil.copyfile(sp.ROOT/"examples/amber.simpart",folder/"amber.simpart")
    archive = folder/"board.simpack"
    sp.build(folder/"board",archive)
    doc = read(sp.ROOT/"godot_project/examples/PC13.simlab",8192)
    part = component(folder/"amber.simpart")
    doc["parts"][0][2:4] = [part["name"],part["tint"]+"ff"]
    # Debug paths and toolchains can change the ELF digest on a fresh build.
    image = sp.ROOT / "godot_project/firmware/blink_uart.elf"
    doc["debug"].update(points=[], watches=[], sha256=hashlib.sha256(image.read_bytes()).hexdigest())
    doc["hardware"] = hardware(archive)
    doc["board_id"] = doc["hardware"]["id"]
    doc["instructions"] = dict(title="琥珀灯闪烁",steps="检查 PC13 与 LED 阴极的连线，按 F5 启动。",
                               expected="PC13 低电平时亮灯，串口输出 LED ON。")
    (folder/"lesson.simlab").write_text(json.dumps(doc,ensure_ascii=False,indent=2),encoding="utf8")


def validate(folder):
    part = component(folder/"amber.simpart")
    archive = folder/"board.simpack"
    with tempfile.TemporaryDirectory() as tmp:
        rebuilt = Path(tmp)/"board.simpack"
        sp.build(folder/"board",rebuilt)
        sp.check(hardware(archive)==hardware(rebuilt),"rebuild board.simpack from current sources")
    doc = read(folder/"lesson.simlab",8*1024*1024)
    sp.check(doc["version"]==3 and doc["hardware"]==hardware(archive) and
             doc["board_id"]==doc["hardware"]["id"],"experiment dependency")
    notes = doc["instructions"]
    sp.check(set(notes)=={"title","steps","expected"} and
             all(isinstance(v,str) and v.strip() and len(v)<=(64 if k=="title" else 4096)
                 for k,v in notes.items()),"experiment instructions")
    sp.check(any(row[1:3]==[part["behavior"],part["name"]] and row[3][:6].lower()==part["tint"].lower()
                 for row in doc["parts"]),"place the matching component")
    sp.check(doc["firmware"]=="res://firmware/blink_uart.elf" and
             doc["debug"]["sha256"]==hashlib.sha256((sp.ROOT/"godot_project/firmware/blink_uart.elf").read_bytes()).hexdigest(),
             "starter firmware")


if __name__=="__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("action",choices=["init","check","part"])
    parser.add_argument("path",type=Path)
    args = parser.parse_args()
    try:
        if args.action=="part":
            component(args.path)
        else:
            if args.action=="init":
                init(args.path)
            validate(args.path)
        print("CREATOR_OK",args.path)
    except (OSError,KeyError,TypeError,ValueError,AttributeError,IndexError,zipfile.BadZipFile,
            RuntimeError,subprocess.CalledProcessError) as exc:
        parser.error(str(exc))
