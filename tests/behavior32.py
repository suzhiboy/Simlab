"""Isolated component ABI pilot. Never resolve behavior from a board package."""
from enum import IntEnum
from typing import Callable


class Event(IntEnum):
    INIT = 0
    RESET = 1
    PIN = 2
    TIMER = 3


ABI = 0x00010000
MAX_BYTES = 65536
FUEL = 10000
Handler = Callable[[int, int, int], int]


class Disabled(RuntimeError):
    pass


class Sensor:
    def __init__(self, create: Callable[[], Handler]):
        self._create = create
        self.error = ""
        self._start(Event.INIT)

    def _start(self, event):
        self.time_us = 0
        self.mv = None
        self._handler = None
        return self._send(event, 0, 0)

    def reset(self):
        self._check()
        return self._start(Event.RESET)

    def pin(self, time_us: int, level: int):
        return self._send(Event.PIN, time_us, level)

    def timer(self, time_us: int):
        return self._send(Event.TIMER, time_us, 0)

    def _check(self):
        if self.error:
            raise Disabled(self.error)

    def _send(self, event, time_us, value):
        self._check()
        if type(time_us) is not int or not self.time_us <= time_us < 2**63:
            raise ValueError("invalid virtual time")
        if type(value) is not int or value not in (0, 1):
            raise ValueError("invalid pin level")
        try:
            if self._handler is None:
                self._handler = self._create()
            mv = self._handler(int(event), time_us, value)
            if type(mv) is not int or not 0 <= mv <= 3300:
                raise ValueError("output outside 0..3300 mV")
        except Exception as exc:
            self.error = f"Sensor disabled: {exc}"
            self.mv = self._handler = None
            raise Disabled(self.error) from exc
        self.time_us, self.mv = time_us, mv
        return mv
