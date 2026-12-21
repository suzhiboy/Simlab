extends RefCounted

# Timestamps belong to resolved nets, independent of the analyzer's capture state.
class Channel:
    var rise := -1
    var fall := -1
    var period := 0
    var high := 0
    var level := -1

    func record(value: int, at: int) -> void:
        if value==level:
            return
        level = value
        if value<0:
            rise = -1
            fall = -1
            period = 0
        elif value==0:
            fall = at
        else:
            if rise>=0 and fall>rise and at>fall:
                period = at-rise
                high = fall-rise
            else:
                period = 0
            rise = at

    func valid(now: int) -> bool:
        return period>0 and now-rise<=period*2

    func duty(now: int) -> float:
        return float(high)/period if valid(now) else float(level==1)

var now := 0
var channels: Array[Channel] = []

func _init() -> void:
    reset()

func reset() -> void:
    now = 0
    channels.clear()
    for i in 48:
        channels.append(Channel.new())

func record(pin: int, level: int, at: int) -> void:
    channels[pin].record(level,at)
    now = maxi(now,at)

func advance(at: int) -> void:
    now = maxi(now,at)

func reading(pin: int) -> String:
    var ch := channels[pin]
    if not ch.valid(now):
        return "暂无完整周期"
    return "%.2f Hz    %.1f%%    高电平 %d µs"%[1e6/ch.period,100*ch.duty(now),ch.high]
