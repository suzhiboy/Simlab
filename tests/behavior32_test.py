import unittest
from behavior32 import Disabled, Event, Sensor


class Contract(unittest.TestCase):
    def test_sequence(self):
        trace = []

        def create():
            calls = []

            def handle(kind, time, value):
                calls.append((kind, time, value))
                trace.append(calls[-1])
                return len(calls) * 100

            return handle

        sensor = Sensor(create)
        for _ in range(2):
            self.assertEqual(sensor.mv, 100)
            self.assertEqual(sensor.pin(15, 1), 200)
            self.assertEqual(sensor.timer(15), 300)
            for args in [(14, 0), (2**63, 0), (15, 2), (15.0, 1)]:
                with self.assertRaises(ValueError):
                    sensor.pin(*args)
            self.assertEqual(sensor.reset(), 100)
        cycle = [(Event.PIN, 15, 1), (Event.TIMER, 15, 0), (Event.RESET, 0, 0)]
        self.assertEqual(trace, [(Event.INIT, 0, 0)] + cycle * 2)

    def test_disable(self):
        for bad in (-1, 3301, True):
            sensor = Sensor(lambda: lambda kind, t, v: bad if t else 3300)
            with self.assertRaisesRegex(Disabled, "output"):
                sensor.timer(1)
            self.assertIsNone(sensor.mv)
            with self.assertRaises(Disabled):
                sensor.reset()
            self.assertEqual(Sensor(lambda: lambda *args: 0).timer(2), 0)


if __name__ == "__main__":
    unittest.main()
