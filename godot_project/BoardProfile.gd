extends RefCounted

const MCU := preload("res://McuProfile.gd")
const ID := "simlab.board.bluepill"
const WIDTH := 20
const PITCH := 2.54
const BOUNDS := Rect2(-31,-12,62,24)
const PCB := Vector2(53,22)
const LED := {"gpio":"PC13","active_low":true}
const PIN_NAMES := [
    "B12 B13 B14 B15 A8 A9 A10 A11 A12 A15 B3 B4 B5 B6 B7 B8 B9 G G 3V",
    "VB C13 C14 C15 A0 A1 A2 A3 A4 A5 A6 A7 B0 B1 B10 B11 R 3V G 5V"
]

static func terminal(i: int) -> String:
    return "J%d.%d"%[1 if i<WIDTH else 2,1+i%WIDTH]

static func position(i: int) -> Vector3:
    return Vector3((i%WIDTH-9.5)*PITCH,0.8,-4*PITCH if i<WIDTH else 4*PITCH)

static func hole(i: int) -> int:
    return i%WIDTH*10+(1 if i<WIDTH else 8)

static func pads() -> PackedInt32Array:
    var result := PackedInt32Array()
    for row in PIN_NAMES:
        for code in row.split(" "):
            result.append(MCU.channel(code))
    return result
