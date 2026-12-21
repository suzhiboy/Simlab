extends RefCounted

const BOARD := preload("res://McuProfile.gd").TARGET
const MAX_FILE := 8*1024*1024
const MAX_PACKAGE := 48*1024*1024
var host
var error := ""

func absolute(path: String) -> String:
    return ProjectSettings.globalize_path(path).replace("\\","/").simplify_path()

func relative(file: String, base: String) -> String:
    if file.begins_with("res://firmware/"):
        return file
    var path := absolute(file)
    var src := absolute(base).split("/",false)
    var dst := path.split("/",false)
    if src.is_empty() or dst.is_empty() or src[0]!=dst[0]:
        return path
    var i := 0
    while i<mini(src.size(),dst.size()) and src[i]==dst[i]:
        i+=1
    return "../".repeat(src.size()-i)+"/".join(dst.slice(i))

func resolve(ref: String, base: String) -> String:
    if ref.begins_with("res://") or ref.begins_with("user://"):
        return ref.simplify_path()
    var path := ref if ref.is_absolute_path() else absolute(base).path_join(ref)
    return ProjectSettings.localize_path(path.simplify_path())

func read_json(path: String, limit := MAX_FILE) -> Dictionary:
    var file := FileAccess.open(path,FileAccess.READ)
    if not file or file.get_length()>limit:
        error = "文件不可读或超过大小限制"
        return {}
    var parser := JSON.new()
    if parser.parse(file.get_as_text())!=OK or not parser.data is Dictionary:
        error = "工程文件损坏，已保留当前工作台"
        return {}
    return parser.data

func write_json(path: String, document: Dictionary, limit := MAX_FILE) -> bool:
    var bytes := JSON.stringify(document,"",true,true).to_utf8_buffer()
    if bytes.size()>limit or not host.mcu.write_atomic(path,bytes):
        error = "写入失败，请检查目录权限、文件大小和可用空间"
        return false
    return true

func write_project(path: String, document: Dictionary) -> bool:
    if FileAccess.file_exists(path):
        var previous := FileAccess.open(path,FileAccess.READ)
        var length := previous.get_length() if previous else 0
        var bytes := previous.get_buffer(length) if length>0 and length<=MAX_FILE else PackedByteArray()
        previous = null
        if bytes.is_empty() or bytes.size()!=length or not host.mcu.write_atomic(path+".bak",bytes):
            error = "无法备份原工程，已停止覆盖。请检查目录权限或另存为。"
            return false
    return write_json(path,document)

func encode(state: Dictionary, path: String) -> Dictionary:
    var doc := state.duplicate(true)
    if state.has("target"):
        doc.target = relative(state.target,path.get_base_dir())
    doc.firmware = relative(state.firmware,path.get_base_dir())
    doc.index = relative(state.index,path.get_base_dir())
    return doc

func valid_number(value: Variant, minimum: float, maximum: float) -> bool:
    return typeof(value) in [TYPE_FLOAT,TYPE_INT] and is_finite(value) and value>=minimum and value<=maximum

func valid_debug(d: Dictionary) -> bool:
    if not d.get("sha256") is String or not d.get("points") is Array or not d.get("watches") is Array:
        return false
    if d.points.size()>128 or d.watches.size()>16:
        return false
    for p in d.points:
        if not p is Array or p.size()!=3 or not host.desk.integer(p[0],0,0xffffffff) or not p[1] is String or not host.desk.integer(p[2],0,10000000):
            return false
        p[0]=int(p[0])
        p[2]=int(p[2])
    for w in d.watches:
        if not w is Array or w.size()!=4 or not w[0] is String or not host.desk.integer(w[1],0,0xffffffff) or not host.desk.integer(w[2],1,4) or not w[3] is bool:
            return false
        w[1]=int(w[1])
        w[2]=int(w[2])
    return true

static func valid_instructions(data: Variant) -> bool:
    if not data is Dictionary or data.size()!=3:
        return false
    for field in ["title","steps","expected"]:
        var value = data.get(field)
        var limit := 64 if field=="title" else 4096
        if not value is String or not value.strip_edges() or value.length()>limit:
            return false
    return true

func decode(doc: Dictionary, path: String) -> Dictionary:
    if doc.is_empty():
        return {}
    error = "工程格式无效，未改动当前工作台"
    if not host.desk.integer(doc.get("version"),1,3):
        error = "不支持此工程版本，请检查软件版本"
        return {}
    if doc.has("instructions") and not valid_instructions(doc.instructions):
        error = "实验说明无效，请核对标题、步骤与预期信号。"
        return {}
    var version := int(doc.version)
    if not doc.get("firmware") is String:
        return {}
    if version<3:
        doc.board = BOARD
        doc.index = doc.firmware.get_basename()+".debug.json"
        doc.layout = {"camera":[0,1.21,1,0,0],"wiring":true,"tags":true,"library":true,"network":false,"steps":true}
        doc.debug = {"sha256":"","points":[],"watches":[]}
        doc.lesson = host.desk.LESSONS.find(doc.firmware.get_file().get_basename())
    var registry = host.desk.parts.boards
    var id = doc.get("board_id",registry.DEFAULT)
    var lock_data = doc.get("hardware",{})
    if not lock_data is Dictionary:
        return {}
    var wanted := str(lock_data.get("version","")).left(16)
    if not id is String or not registry.entries.has(id):
        error = "缺少开发板 %s %s，请安装对应 .simpack 后重启。"%[str(id).left(64),wanted]
        return {}
    if doc.has("hardware") or id!=registry.DEFAULT:
        var required: Dictionary = registry.lock_for(id)
        if doc.get("hardware")!=required:
            error = "开发板 %s %s 的版本、摘要或接线不匹配，请安装工程所用版本后重启。"%[id,wanted]
            return {}
    if doc.get("board")!=BOARD or not doc.get("index") is String or not doc.index.ends_with(".debug.json"):
        return {}
    if not doc.get("layout") is Dictionary or not doc.get("debug") is Dictionary or not valid_debug(doc.debug):
        return {}
    if not host.desk.integer(doc.get("lesson"),-1,host.desk.LESSONS.size()-1):
        return {}
    for flag in ["wiring","tags","library","network","steps"]:
        if not doc.layout.get(flag) is bool:
            return {}
    if doc.layout.has("generator"):
        var wave = doc.layout.generator
        if not wave is Array or wave.size()!=4 or not wave[0] is bool:
            return {}
        if not host.desk.integer(wave[1],0,47) or int(wave[1]) not in host.ui.timing.PINS:
            return {}
        if not host.desk.integer(wave[2],100,1000000) or not host.desk.integer(wave[3],0,100):
            return {}
    var camera = doc.layout.get("camera")
    if not camera is Array or camera.size()!=5:
        return {}
    var bounds := [[-1000000,1000000],[0.2,1.58],[0.3,3.3],[-100000,100000],[-100000,100000]]
    for i in 5:
        if not valid_number(camera[i],bounds[i][0],bounds[i][1]):
            return {}
    var home = doc.layout.get("home",[])
    if not home is Array or home.size() not in [0,5]:
        return {}
    for i in home.size():
        if not valid_number(home[i],bounds[i][0],bounds[i][1]):
            return {}
    if doc.has("target"):
        if not doc.target is String or doc.target.length()>4096 or doc.target.contains("\n") or doc.target.get_extension().to_lower() not in ["simfw","c"]:
            return {}
        doc.target = resolve(doc.target,path.get_base_dir())
    for field in ["firmware","index"]:
        var ref: String = doc[field].replace("\\","/")
        if ref.begins_with("//") or ref.length()>4096 or ref.contains("\n"):
            return {}
        doc[field]=resolve(ref,path.get_base_dir())
    doc.version = 1 if version==1 else 2
    if not host.desk.validate(doc):
        return {}
    error = ""
    return doc

func digest(bytes: PackedByteArray) -> String:
    var hasher := HashingContext.new()
    hasher.start(HashingContext.HASH_SHA256)
    hasher.update(bytes)
    return hasher.finish().hex_encode()

func safe_name(name: String) -> bool:
    if name.is_empty() or name.length()>220 or name.is_absolute_path() or name.contains("\\") or name.contains(":"):
        return false
    for part in name.split("/"):
        if part in ["",".",".."] or part.strip_edges()!=part or part.ends_with("."):
            return false
        if part.get_slice(".",0).to_upper() in ["CON","NUL","AUX","PRN","COM1","LPT1"]:
            return false
    return name.get_extension().to_lower() in ["c","h","cpp","cc","hpp","hh","cxx","hxx","s","asm","inc","inl"]

func pack(state: Dictionary, path: String, rebuild := false) -> bool:
    error = "固件或调试资料缺失、过大或与当前版本不匹配"
    var fw := FileAccess.open(state.firmware,FileAccess.READ)
    if not fw or fw.get_length()>MAX_FILE or fw.get_length()<8:
        return false
    var doc := state.duplicate(true)
    doc.erase("target")
    var image := fw.get_buffer(fw.get_length())
    var hash := digest(image)
    if hash!=doc.debug.sha256:
        return false
    doc.firmware = "image."+state.firmware.get_extension().to_lower()
    doc.index = "image.debug.json"
    var files := {doc.firmware:Marshalls.raw_to_base64(image)}
    if rebuild and not FileAccess.file_exists(state.index):
        return false
    if FileAccess.file_exists(state.index):
        var index := read_json(state.index)
        if index.get(doc.firmware.get_extension()+"_sha256")!=hash or not index.get("files") is Array or not index.get("source_sha256") is Dictionary:
            return false
        if rebuild and not index.get("simfw") is Dictionary:
            return false
        if not rebuild:
            index.erase("simfw")
        files[doc.index] = Marshalls.raw_to_base64(JSON.stringify(index,"",true,true).to_utf8_buffer())
        for name in index.files:
            if not name is String or not safe_name(name) or not host.debugger._sources.has(name):
                return false
            var bytes := FileAccess.get_file_as_bytes(state.index.get_base_dir().path_join("source/"+name))
            if digest(bytes)!=index.source_sha256.get(name):
                return false
            files["source/"+name] = Marshalls.raw_to_base64(bytes)
    return write_json(path,{"package":1,"project":doc,"files":files},MAX_PACKAGE)

func unpack(path: String, root: String) -> String:
    var bundle := read_json(path,MAX_PACKAGE)
    error = "工程包损坏、包含非法路径或文件校验失败"
    if bundle.get("package")!=1 or not bundle.get("project") is Dictionary or not bundle.get("files") is Dictionary:
        return ""
    var doc: Dictionary = bundle.project
    if doc.get("version")!=3 or doc.get("firmware") not in ["image.bin","image.elf"] or doc.get("index")!="image.debug.json":
        return ""
    var files: Dictionary = bundle.files
    if doc.has("target"):
        return ""
    if files.size()>130 or not files.has(doc.firmware):
        return ""
    var directory := root.path_join(Crypto.new().generate_random_bytes(16).hex_encode())
    var project := directory.path_join("project.simlab")
    if decode(doc.duplicate(true),project).is_empty():
        return ""
    error = "工程包内容未通过校验"
    var decoded := {}
    for key in files:
        if not files[key] is String or files[key].length()>12*1024*1024:
            return ""
        if key not in [doc.firmware,doc.index] and (not key.begins_with("source/") or not safe_name(key.trim_prefix("source/"))):
            return ""
        var bytes := Marshalls.base64_to_raw(files[key])
        if bytes.is_empty() or bytes.size()>MAX_FILE:
            return ""
        decoded[key]=bytes
    var sha := digest(decoded[doc.firmware])
    if doc.debug.sha256!=sha:
        return ""
    if decoded.has(doc.index):
        var parser := JSON.new()
        if parser.parse(decoded[doc.index].get_string_from_utf8())!=OK or not parser.data is Dictionary:
            return ""
        var index: Dictionary = parser.data
        if index.get(doc.firmware.get_extension()+"_sha256")!=sha or not index.get("source_sha256") is Dictionary or not index.get("files") is Array:
            return ""
        if decoded.size()!=index.files.size()+2:
            return ""
        for name in index.files:
            if not name is String or not decoded.has("source/"+name) or digest(decoded["source/"+name])!=index.source_sha256.get(name):
                return ""
        if index.has("simfw"):
            var config = index.simfw
            if not config is Dictionary or not config.get("sources") is Array or not config.get("headers",[]) is Array:
                return ""
            var names := {}
            for name in config.sources + config.get("headers",[]):
                if not name is String or not safe_name(name) or not decoded.has("source/"+name) or names.has(name.to_lower()):
                    return ""
                names[name.to_lower()] = true
                decoded["workspace/"+name] = decoded["source/"+name]
            doc.target = "workspace/project.simfw"
            decoded[doc.target] = JSON.stringify(config,"",true,true).to_utf8_buffer()
    elif decoded.size()!=1:
        return ""
    for key in decoded:
        var destination := directory.path_join(key)
        if DirAccess.make_dir_recursive_absolute(absolute(destination.get_base_dir()))!=OK or not host.mcu.write_atomic(destination,decoded[key]):
            error = "无法写入工程包导入目录"
            return ""
    return project if write_json(project,doc) else ""
