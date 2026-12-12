import sys, json, time
sys.path.insert(0, 'bridge')
import deq
"""Scan one module: for each param, write test value, read, find changed bytes, restore original bytes
by re-sending the original value (1-byte if one byte changed per channel, 14-bit if pair)."""
mod = int(sys.argv[1]); b8 = int(sys.argv[2]); p0, p1 = int(sys.argv[3]), int(sys.argv[4])
log = open(f'captures/scan_mod{mod}.jsonl', 'a')
base = deq.read_buf()
for par in range(p0, p1 + 1):
    cur = deq.read_buf()
    hit = None
    for tv in (1, 2):
        deq.setp(mod, b8, par, [tv])
        aft = deq.read_buf()
        d = deq.diff(cur, aft)
        if d:
            hit = (tv, d); break
    if not hit:
        # try 2-byte write
        deq.setp(mod, b8, par, [1, 0])
        aft = deq.read_buf(); d = deq.diff(cur, aft)
        if d: hit = ('2B:1,0', d)
    rec = {"mod": mod, "b8": b8, "par": par, "test": hit[0] if hit else None,
           "changed": [[hex(i), o, n] for i, o, n in hit[1]] if hit else []}
    # restore
    if hit:
        offs = sorted(i for i, o, n in hit[1])
        pair = len(offs) >= 2 and offs[1] == offs[0] + 1
        if pair:
            deq.setp(mod, b8, par, [cur[offs[0]], cur[offs[0] + 1]])
        else:
            deq.setp(mod, b8, par, [cur[offs[0]]])
        chk = deq.diff(cur, deq.read_buf())
        if chk and pair:
            deq.setp(mod, b8, par, [cur[offs[1]]]); chk = deq.diff(cur, deq.read_buf())
        if chk:  # side effects: fix via known single-byte params of this module
            known = {}
            for l in open(f'captures/scan_mod{mod}.jsonl'):
                r = json.loads(l)
                if r.get("restored") and len(r["changed"]) in (1, 2) and r["test"] != '2B:1,0':
                    for c in r["changed"]: known.setdefault(int(c[0], 16), r["par"])
            for i, o, n in chk:
                if i in known: deq.setp(mod, b8, known[i], [cur[i]])
            chk = deq.diff(cur, deq.read_buf())
        rec["restored"] = not chk
        if chk:
            rec["left"] = [[hex(i), o, n] for i, o, n in chk]
            print("STOP: could not restore", json.dumps(rec)); log.write(json.dumps(rec) + "\n"); sys.exit(2)
    log.write(json.dumps(rec) + "\n"); log.flush()
    if hit: print(json.dumps(rec)); sys.stdout.flush()
print("REMAINING vs start:", [(hex(i), o, n) for i, o, n in deq.diff(base, deq.read_buf())])
