"""Opt-in Wasmtime pilot for fixed test fixtures only."""
from pathlib import Path
from time import perf_counter
import unittest

import wasmtime as wasm

from behavior32 import ABI, FUEL, MAX_BYTES, Disabled, Sensor


def compile_sensor(binary):
    if len(binary) > MAX_BYTES or not binary.startswith(b"\0asm\1\0\0\0"):
        raise Disabled("Sensor disabled: invalid or oversized module")
    config = wasm.Config()
    config.consume_fuel = True
    config.wasm_threads = False
    config.wasm_memory64 = False
    config.wasm_multi_memory = False
    engine = wasm.Engine(config)
    try:
        module = wasm.Module(engine, binary)
    except wasm.WasmtimeError as exc:
        raise Disabled("Sensor disabled: invalid module") from exc
    if module.imports:
        raise Disabled("Sensor disabled: imports forbidden")
    signatures = {"abi_version": [], "on_event": ["i32", "i64", "i32"]}
    for export in module.exports:
        func = export.type
        if (not isinstance(func, wasm.FuncType)
                or signatures.pop(export.name, None) != list(map(str, func.params))
                or list(map(str, func.results)) != ["i32"]):
            raise Disabled("Sensor disabled: incompatible signature")
    if signatures:
        raise Disabled("Sensor disabled: missing exports")

    def create():
        store = wasm.Store(engine)
        store.set_limits(memory_size=MAX_BYTES, table_elements=0, instances=1,
                         tables=0, memories=1)
        store.set_fuel(FUEL)
        exports = wasm.Instance(store, module, []).exports(store)
        if exports["abi_version"](store) != ABI:
            raise ValueError("unsupported ABI")
        event = exports["on_event"]

        def handle(kind, time_us, value):
            store.set_fuel(FUEL)
            mv = event(store, kind, time_us, value)
            if mv == -1:
                raise ValueError("sensor memory limit exceeded")
            return mv

        return handle

    return Sensor(create)


SAMPLE = Path(__file__).with_name("sensor32.wat").read_text(encoding="utf8")


def sensor(source=SAMPLE):
    return compile_sensor(bytes(wasm.wat2wasm(source)))


class WasmTests(unittest.TestCase):
    def test_replay(self):
        first, second = sensor(), sensor()
        for _ in range(2):
            self.assertEqual(first.mv, 0)
            self.assertEqual(first.pin(0, 1), 500)
            self.assertEqual(first.timer(999999), 1499)
            self.assertEqual(second.timer(999999), 0)
            self.assertEqual(first.timer(1000000), 500)
            self.assertEqual(first.timer(5000123000), 623)
            self.assertEqual(first.pin(5000123000, 0), 0)
            first.pin(5000123001, 1)
            self.assertEqual(first.reset(), 0)

    def test_abi(self):
        for version in (0, ABI + 1, 2 << 16):
            with self.assertRaisesRegex(Disabled, "unsupported ABI"):
                sensor(SAMPLE.replace("65536", str(version)))
        with self.assertRaisesRegex(Disabled, "signature"):
            sensor(SAMPLE.replace("(param $level i32)", "(param $level i32) (param i32)"))
        with self.assertRaisesRegex(Disabled, "missing exports"):
            sensor("(module)")
        for data in (b"", b"\0asm\1\0\0\0\xff", bytes(wasm.wat2wasm(SAMPLE)) + bytes(MAX_BYTES)):
            with self.assertRaisesRegex(Disabled, "invalid"):
                compile_sensor(data)

    def test_imports(self):
        for name in ("path_open", "sock_connect", "clock_time_get"):
            with self.assertRaisesRegex(Disabled, "imports forbidden"):
                sensor(SAMPLE.replace("(module", f'(module (import "wasi_snapshot_preview1" "{name}" (func))'))

    def test_start_limits(self):
        with self.assertRaisesRegex(Disabled, "fuel"):
            sensor(SAMPLE.replace("(module", "(module (func $spin (loop br 0)) (start $spin)"))
        with self.assertRaisesRegex(Disabled, "memory"):
            sensor(SAMPLE.replace("(module", "(module (memory 2)"))

    def test_fault_isolation(self):
        healthy = sensor()
        healthy.pin(0, 1)
        for expr, reason in [
            ("(loop (result i32) br 0)", "fuel"),
            ("(i32.load (i32.const 65536))", "out of bounds"),
            ("(memory.grow (i32.const 1))", "memory limit"),
        ]:
            broken = sensor(SAMPLE.replace("(module", "(module (memory 1)")
                            .replace("(else (i32.const 0))", f"(else (if (result i32) (local.get $kind) "
                                     f"(then {expr}) (else (i32.const 0))))"))
            with self.assertRaisesRegex(Disabled, reason):
                broken.timer(1)
            self.assertIsNone(broken.mv)
            with self.assertRaisesRegex(Disabled, reason):
                broken.pin(2, 1)
            self.assertEqual(healthy.timer(1000), 501)

    def test_budget_renewal(self):
        start = perf_counter()
        device = sensor()
        device.pin(0, 1)
        ready = perf_counter()
        for i in range(10000):
            self.assertEqual(device.timer(i * 1000), 500 + i % 1000)
        print(f"WASM_SENSOR_RATE setup_ms={(ready-start)*1000:.2f} "
              f"events_per_second={10000/(perf_counter()-ready):.0f}")


if __name__ == "__main__":
    if not unittest.main(exit=False).result.wasSuccessful():
        raise SystemExit(1)
    print("WASM_SENSOR_PASS")
