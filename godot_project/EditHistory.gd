extends RefCounted

# Each command owns only the rows it changed. The current document is a
# single materialized state, independent of CPU snapshots and UI selection.
const LIMIT := 256
class EditCommand:
    var changes := {}
    var caption := ""

    func _init(before: Dictionary, after: Dictionary) -> void:
        for table in ["parts","wires","mounts","assignments","lesson_pads","lesson_links"]:
            var left := {}
            var right := {}
            for row in before.get(table,[]):
                left[row[0]] = row
            for row in after.get(table,[]):
                right[row[0]] = row
            var ids := left.duplicate()
            ids.merge(right)
            var delta := {}
            for id in ids:
                if left.get(id)!=right.get(id):
                    delta[id] = [left.get(id),right.get(id)]
            if not delta.is_empty():
                changes[table] = delta
                if caption.is_empty():
                    var action := "添加" if right.size()>left.size() else ("删除" if right.size()<left.size() else "修改")
                    caption = action+("元件" if table=="parts" else "接线")
        if before.board_turns!=after.board_turns:
            changes.board_turns = [before.board_turns,after.board_turns]
            caption = "旋转开发板"
        if before.board_mount!=after.board_mount:
            changes.board_mount = [before.board_mount,after.board_mount]
            caption = "插拔开发板"
        if before.board_offset!=after.board_offset:
            changes.board_offset = [before.board_offset,after.board_offset]
            caption = "移动开发板"
        if before.firmware!=after.firmware:
            changes.firmware = [before.firmware,after.firmware]
            caption = "切换实验或固件"

    func apply(state: Dictionary, forward: bool) -> void:
        var side := int(forward)
        for table in changes:
            if table in ["firmware","board_offset","board_mount","board_turns"]:
                state[table] = changes[table][side]
                continue
            var rows := {}
            for row in state.get(table,[]):
                rows[row[0]] = row
            for id in changes[table]:
                var value = changes[table][id][side]
                if value==null:
                    rows.erase(id)
                else:
                    rows[id] = value.duplicate(true)
            var ids := rows.keys()
            ids.sort()
            state[table] = []
            for id in ids:
                state[table].append(rows[id])

var commands: Array[EditCommand] = []
var cursor := 0
var state := {}

func reset(document: Dictionary) -> void:
    commands.clear()
    cursor = 0
    state = document

func record(document: Dictionary) -> void:
    if state.is_empty():
        reset(document)
        return
    if state==document:
        return
    var command := EditCommand.new(state,document)
    state = document.duplicate(true)
    if command.changes.is_empty():
        return
    commands.resize(cursor)
    commands.append(command)
    if commands.size()>LIMIT:
        commands.pop_front()
    cursor = commands.size()

func travel(step: int) -> bool:
    if step==-1 and cursor>0:
        cursor -= 1
        commands[cursor].apply(state,false)
        return true
    if step==1 and cursor<commands.size():
        commands[cursor].apply(state,true)
        cursor += 1
        return true
    return false
