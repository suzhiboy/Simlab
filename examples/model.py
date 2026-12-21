"""Generate a small static GLB made of solid bodies in metres."""
import json
import struct
from pathlib import Path


def model():
    points = []
    for x, y, z, w, h, d in [(0,-.8,0,53,1.6,22), (0,.8,0,10,1.6,10),
                             (-23,1.6,0,7,3.2,9), (11,1,0,5,2,3)]:
        for face in [(0,1,3,2),(4,6,7,5),(0,4,5,1),(2,3,7,6),(0,2,6,4),(1,5,7,3)]:
            for i in (0,1,2,0,2,3):
                slot = face[i]
                points.append([(v + (.5 if slot & bit else -.5)*size)/1000
                               for v, size, bit in zip((x,y,z),(w,h,d),(1,2,4))])
    data = b"".join(struct.pack("<3f", *p) for p in points)
    doc = dict(asset={"version":"2.0"}, scene=0, scenes=[dict(nodes=[0])], nodes=[dict(mesh=0)],
               meshes=[dict(primitives=[dict(attributes={"POSITION":0})])],
               buffers=[dict(byteLength=len(data))], bufferViews=[dict(buffer=0,byteLength=len(data))],
               accessors=[dict(bufferView=0,componentType=5126,count=len(points),type="VEC3",
                               min=list(map(min,zip(*points))),max=list(map(max,zip(*points))))])
    return encode(doc,data)


def encode(doc,data):
    header = json.dumps(doc).encode()
    header += b" "*(-len(header)%4)
    return (struct.pack("<4sIII4s",b"glTF",2,28+len(header)+len(data),len(header),b"JSON") +
            header + struct.pack("<II",len(data),0x004e4942) + data)


if __name__ == "__main__":
    import shutil
    import sys
    folder = Path(sys.argv[1])
    shutil.copytree(Path(__file__).parent/"cross40",folder)
    manifest = folder/"manifest.json"
    info = json.loads(manifest.read_bytes())
    info.update(id="demo.board.slate",name="Slate 40")
    manifest.write_text(json.dumps(info),encoding="utf8")
    (folder/"README.md").write_text("# Slate 40\nSTM32F103C8 · PC13 J2.5 / PA0 J2.2",encoding="utf8")
    (folder/"board.glb").write_bytes(model())
