#!/usr/bin/env python3
"""Small DEQ2496 probe tool talking through the Chrome MIDI bridge (server.py).

  deq.py read                       -> print edit buffer as hex (378 bytes)
  deq.py set MOD B8 PAR VAL [VAL2]  -> send 0x22 (1 or 2 data bytes), print changed bytes
  deq.py diff FILE                  -> compare current edit buffer with a saved .hex file
"""
import sys, urllib.request

URL = "http://127.0.0.1:8766/send?wait={w}&early={e}"
DEV = 0x00


def xfer(msg, wait=1.5, early=False):
    data = " ".join(f"{b:02X}" for b in msg).encode()
    r = urllib.request.urlopen(urllib.request.Request(URL.format(w=wait, e=int(early)), data=data, method="POST"), timeout=wait + 10)
    lines = [l for l in r.read().decode().split("\n") if l.strip()]
    return [[int(x, 16) for x in l.split()] for l in lines]


def read_buf():
    for _ in range(8):
        for m in xfer([0xF0, 0x00, 0x20, 0x32, DEV, 0x12, 0x60, 0x00, 0xF7], 3.0, early=True):
            if len(m) == 378 and m[6] == 0x20:
                return m
    raise SystemExit("no edit buffer reply")


def setp(mod, b8, par, vals):
    msg = [0xF0, 0x00, 0x20, 0x32, DEV, 0x12, 0x22, mod, b8, par, len(vals), *vals, 0xF7]
    xfer(msg, 0.4)


def diff(a, b):
    return [(i, a[i], b[i]) for i in range(min(len(a), len(b))) if a[i] != b[i]]


if __name__ == "__main__":
    cmd = sys.argv[1]
    if cmd == "read":
        print(" ".join(f"{x:02X}" for x in read_buf()))
    elif cmd == "set":
        a = [int(x, 0) for x in sys.argv[2:]]
        before = read_buf()
        setp(a[0], a[1], a[2], a[3:])
        after = read_buf()
        print("changed:", [(hex(i), hex(o), hex(n)) for i, o, n in diff(before, after)])
    elif cmd == "diff":
        ref = [int(x, 16) for x in open(sys.argv[2]).read().split()]
        print([(hex(i), hex(o), hex(n)) for i, o, n in diff(ref, read_buf())])
