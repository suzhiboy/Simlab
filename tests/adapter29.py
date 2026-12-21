"""Optional integration check: DAP -> ARM GDB -> loopback RSP -> SimBridge."""
from contextlib import contextmanager
from pathlib import Path
from concurrent.futures import ThreadPoolExecutor
import json
import os
import queue
import re
import shutil
import socket
import subprocess
import tempfile
import threading
import time

ROOT = Path(__file__).resolve().parents[1]
LOCAL = ROOT / ".build-local"
FW = ROOT / "godot_project/firmware"


@contextmanager
def child(args, cwd, **opts):
    proc = subprocess.Popen(args, cwd=cwd, stdin=subprocess.PIPE, stdout=subprocess.PIPE, **opts)
    watchdog = threading.Timer(30, proc.kill)
    watchdog.start()
    try:
        yield proc
    finally:
        watchdog.cancel()
        proc.stdin.close()
        try:
            proc.wait(timeout=2)
        except subprocess.TimeoutExpired:
            proc.kill()
            proc.wait()


def reply(worker):
    for line in worker.stdout:
        if line.startswith(b"RSP "):
            return line[4:].strip()
    raise RuntimeError("Simulator exited")


def handle(packet, worker):
    if packet.startswith(b"qSupported"):
        return b"PacketSize=100;hwbreak+"
    if packet.startswith(b"H") or packet in (b"D", b"T1"):
        return b"OK"
    if packet == b"?":
        return b"S05"
    if re.fullmatch(rb"[Zz][01],[0-9a-fA-F]{1,8},[24]", packet):
        packet = (b"+" if packet.startswith(b"Z") else b"-") + packet.split(b",")[1]
    elif packet not in (b"g", b"s", b"c") and not re.fullmatch(rb"m[0-9a-fA-F]{1,8},[0-9a-fA-F]{1,3}", packet):
        return b""
    worker.stdin.write(packet + b"\n")
    worker.stdin.flush()
    return reply(worker)


def serve(listener, worker):
    conn, _ = listener.accept()
    with conn:
        conn.settimeout(10)
        conn.setsockopt(socket.IPPROTO_TCP, socket.TCP_NODELAY, 1)
        with conn.makefile("rb") as stream:
            while True:
                ch = stream.read(1)
                if not ch:
                    return
                if ch != b"$":
                    continue
                buf = bytearray()
                while len(buf) <= 4096:
                    ch = stream.read(1)
                    if not ch:
                        return
                    if ch == b"#":
                        break
                    buf.extend(ch)
                if int(stream.read(2), 16) != sum(buf) % 256:
                    conn.sendall(b"-")
                    continue
                conn.sendall(b"+")
                if buf == b"k":
                    return
                if buf.startswith(b"vKill;"):
                    conn.sendall(b"$OK#9a")
                    return
                result = handle(bytes(buf), worker)
                conn.sendall(b"$" + result + b"#%02x" % (sum(result) % 256))


class Dap:
    def __init__(self, proc):
        self.seq = 0
        self.proc = proc
        self.messages = queue.Queue()
        self.pending = []
        threading.Thread(target=self.read, daemon=True).start()

    def read(self):
        for line in self.proc.stdout:
            if not line.startswith(b"Content-Length:"):
                continue
            length = int(line.split(b":")[1])
            self.proc.stdout.readline()
            self.messages.put(json.loads(self.proc.stdout.read(length)))
        self.messages.put(None)

    def send(self, command, **arguments):
        self.seq += 1
        body = json.dumps(dict(type="request", seq=self.seq, command=command, arguments=arguments)).encode()
        self.proc.stdin.write(b"Content-Length: %d\r\n\r\n" % len(body) + body)
        self.proc.stdin.flush()
        return self.seq

    def wait(self, key):
        deadline = time.monotonic() + 12
        while True:
            for msg in self.pending:
                if msg.get("request_seq") == key or msg.get("event") == key:
                    self.pending.remove(msg)
                    if not msg.get("success", True):
                        raise RuntimeError(msg)
                    return msg.get("body", {})
            item = self.messages.get(timeout=max(0, deadline - time.monotonic()))
            if item is None:
                raise RuntimeError("GDB exited")
            self.pending.append(item)

    def call(self, command, **args):
        return self.wait(self.send(command, **args))


def exercise(dap, port):
    data = json.loads((FW / "blink_uart.debug.json").read_text())
    lines = (FW / "source/blink_uart.c").read_text().splitlines()

    def address(statement):
        return min(row["address"] for row in data["lines"] if lines[row["line"]-1].strip() == statement)

    start = address("blink_count++;")
    end = address("GPIOC_ODR &= ~LED_MASK;")
    caps = dap.call("initialize", adapterID="gdb")
    assert caps["supportsInstructionBreakpoints"] and caps["supportsSteppingGranularity"]
    attach = dap.send("attach", program="blink.elf", target=f"127.0.0.1:{port}")
    dap.call("configurationDone")
    dap.wait(attach)
    thread = dap.wait("stopped")["threadId"]
    points = dap.call("setInstructionBreakpoints", breakpoints=[dict(instructionReference=hex(start))])
    assert points["breakpoints"][0]["verified"]

    def step(command, **args):
        dap.call(command, threadId=thread, **args)
        stopped = dap.wait("stopped")
        assert stopped["reason"] == ("breakpoint" if command == "continue" else "step")
        frame = dap.call("stackTrace", threadId=thread, levels=1)["stackFrames"][0]
        value = dap.call("evaluate", frameId=frame["id"], expression="blink_count", context="watch")
        return int(frame["instructionPointerReference"], 16), int(value["result"])

    assert step("continue") == (start, 0)
    pc, value = step("stepIn", granularity="instruction")
    assert pc - start in (2, 4) and value == 0
    assert step("stepIn", granularity="statement") == (end, 1)
    dap.call("disconnect", terminateDebuggee=False)
    return f"breakpoint=0x{start:08x} step=0x{pc:08x} source=0x{end:08x}"


def main():
    if not __debug__:
        raise RuntimeError("Run integration tests without Python optimization")
    started = time.monotonic()
    exe = Path(os.environ["SIMLAB_GDB"]).resolve(strict=True)
    share = exe.parents[1] / "arm-none-eabi/share/gdb"
    engine = next(LOCAL.glob("Godot_v4.3*/*_console.exe"))
    env = dict(os.environ, DOTNET_ROOT=str(LOCAL / "dotnet"), PATH=str(ROOT / "godot_project/bin") + os.pathsep + os.environ["PATH"])
    args = [engine, "--headless", "--path", ROOT / "godot_project", "--script", "res://tests/AdapterWorker.gd"]
    with tempfile.TemporaryDirectory() as tmp, socket.socket() as listener:
        listener.bind(("127.0.0.1", 0))
        listener.listen(1)
        listener.settimeout(12)
        shutil.copyfile(FW / "blink_uart.elf", Path(tmp) / "blink.elf")
        shutil.copytree(share, Path(tmp) / "gdb")
        with ThreadPoolExecutor(1) as pool, child(args, ROOT, env=env) as worker:
            assert reply(worker) == b"ready"
            server = pool.submit(serve, listener, worker)
            with child([exe, "-nx", "-q", "-data-directory", "gdb", "-i=dap"], tmp) as proc:
                result = exercise(Dap(proc), listener.getsockname()[1])
            server.result(timeout=2)
            worker.stdin.write(b"quit\n")
            worker.stdin.flush()
        assert worker.returncode == 0 and proc.returncode == 0
    print(f"GDB_DAP_PASS {result} blink_count=0->1 elapsed={time.monotonic()-started:.2f}s")


if __name__ == "__main__":
    main()
