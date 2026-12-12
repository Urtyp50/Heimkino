import sys, json, glob
sys.path.insert(0, 'bridge')
import deq
base = deq.read_buf()
out = open('captures/ranges2.jsonl', 'a')
targets = []
for f in sorted(glob.glob('captures/scan_mod*.jsonl')):
    seen = {}
    for l in open(f):
        r = json.loads(l)
        if r['changed']: seen[r['par']] = r
    for p, r in sorted(seen.items()):
        ch = sorted(r['changed'], key=lambda c: int(c[0], 16))
        offs = [int(c[0], 16) for c in ch]
        two = len(offs) >= 2 and offs[1] == offs[0] + 1 and ch[0][2] == 0 and isinstance(r['test'], int) and ch[1][2] == r['test']
        targets.append((r['mod'], p, offs[0], two))
def restore_all():
    for _ in range(3):
        d = deq.diff(base, deq.read_buf())
        if not d: return True
        bad = {i for i, _, _ in d}
        for mod, p, o, two in targets:
            if (o in bad) or (two and o + 1 in bad):
                deq.setp(mod, 1, p, [base[o], base[o + 1]] if two else [base[o]])
    return not deq.diff(base, deq.read_buf())
done = set((json.loads(l)['mod'], int(json.loads(l)['off'], 16)) for l in open('captures/ranges2.jsonl'))
for mod, p, o, two in targets:
    if (mod, o) in done: continue
    done.add((mod, o))
    def rd():
        bb = deq.read_buf(); return (bb[o] << 7 | bb[o + 1]) if two else bb[o]
    def wr(v):
        deq.setp(mod, 1, p, [v >> 7, v & 127] if two else [v])
    top = 16383 if two else 127
    wr(0); mn = rd()
    lo, hi = 0, top  # find max accepted value
    while lo < hi:
        mid = (lo + hi + 1) // 2
        wr(mid)
        if rd() == mid: lo = mid
        else: hi = mid - 1
    res = {'0': mn, '127': lo}
    ok = restore_all()
    rec = {"mod": mod, "par": p, "off": hex(o), "two": two, "orig": (base[o] << 7 | base[o + 1]) if two else base[o], "min": res['0'], "max": res['127'], "restored": ok}
    out.write(json.dumps(rec) + "\n"); out.flush(); print(json.dumps(rec)); sys.stdout.flush()
    if not ok:
        print("STOP not restored", [(hex(i), a, b) for i, a, b in deq.diff(base, deq.read_buf())]); break
print("FINAL", [(hex(i), a, b) for i, a, b in deq.diff(base, deq.read_buf())])
