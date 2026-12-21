extends RefCounted

# Sample only after all edges with the same timestamp have arrived.
# Seven active-high segment lines, four active-low digit enables.
const HOLD_US := 16000
const CODES := [63,6,91,79,102,109,125,7,127,111,119,124,57,94]
const CHARS := "0123456789AbCd"
var pins := PackedInt32Array()
var signals := PackedInt32Array()
var last := -1
var masks := [0,0,0,0]
var seen := [-HOLD_US,-HOLD_US,-HOLD_US,-HOLD_US]

func bind(parts, start: int) -> void:
    for i in 11:
        var terminal := start+i
        pins.append(parts.gpio(terminal))
        var members: PackedInt32Array = parts.circuit.members(terminal)
        signals.append(-1 if members.has(37) and members.has(38) else (0 if members.has(38) else (1 if members.has(37) else -1)))

func sample(at: int) -> void:
    if at<=last:
        return
    var segments := 0
    for i in 7:
        if signals[i]==1:
            segments |= 1<<i
    for i in 4:
        if signals[7+i]==0:
            masks[i] = segments
            seen[i] = at
    last = at

func edge(pin: int, level: int, at: int) -> void:
    if not pins.has(pin):
        return
    sample(at)
    for i in 11:
        if pins[i]==pin:
            signals[i] = level

func output(now: int) -> int:
    var value := 0
    for i in 4:
        if now-seen[i]<HOLD_US:
            value |= masks[i]<<(7*i)
    return value

static func caption(value: int) -> String:
    var result := ""
    for i in 4:
        var bits := (value>>(7*i))&127
        var code := CODES.find(bits)
        result += CHARS[code] if code>=0 else ("–" if bits==0 else "?")
    return result
