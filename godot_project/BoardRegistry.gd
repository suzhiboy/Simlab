extends RefCounted

const Profile := preload("res://BoardProfile.gd")
const DEFAULT := Profile.ID
var entries := {}
var reader := preload("res://BoardPackage.cs").new()

func _init() -> void:
    var builtin := ProjectSettings.globalize_path("res://boards/bluepill")
    if not load_package(builtin,DEFAULT):
        push_error("内置 Blue Pill 参考包损坏")
        entries[DEFAULT] = {"title":"Blue Pill","slots":PackedInt32Array(range(40)),"version":"1.0.0","sha256":"","pins":{}}
    var root := OS.get_environment("SIMLAB_BOARD_ROOT")
    if not root:
        root = OS.get_environment("APPDATA").path_join("SimLab/boards")
    if DirAccess.dir_exists_absolute(root):
        for id in DirAccess.get_directories_at(root):
            if FileAccess.file_exists(root.path_join(id).path_join("disabled")):
                continue
            if id!=DEFAULT and not load_package(root.path_join(id),id):
                push_warning("已跳过无效开发板包 "+id)

# Logical endpoints remain stable across projects, including repeated power pins.
func load_package(folder: String, id: String) -> bool:
    if entries.has(id):
        return false
    var raw: String = reader.load_board(folder,id)
    if raw.is_empty():
        return false
    var item: Dictionary = JSON.parse_string(raw)
    if not item.pins is Dictionary or item.pins.size()!=40:
        return false
    var codes := (Profile.PIN_NAMES[0]+" "+Profile.PIN_NAMES[1]).split(" ")
    var baseline := Profile.pads()
    var slots := PackedInt32Array()
    slots.resize(40)
    for i in 40:
        var value = item.pins.get(Profile.terminal(i))
        if not value is String or value.is_empty():
            return false
        var endpoint := codes.find(value)
        if endpoint<0 or (baseline[i]<-1 and baseline[endpoint]!=baseline[i]):
            return false
        codes[endpoint] = ""
        slots[endpoint] = i
    item.slots = slots
    entries[id] = item
    return true

func lock_for(id: String) -> Dictionary:
    var info: Dictionary = entries[id]
    return {"id":id,"version":info.version,"sha256":info.sha256,
        "mcu":Profile.MCU.ID,"mcu_version":Profile.MCU.VERSION,"terminals":info.pins.duplicate()}
