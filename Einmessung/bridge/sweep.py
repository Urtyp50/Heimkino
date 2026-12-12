import sys, json
sys.path.insert(0, 'bridge')
import deq
base = deq.read_buf()
out = []
def probe(mod, b8, par, testvals, label=''):
    """set param, record diff, restore every changed byte by re-sending the original param value"""
    res = []
    for tv in testvals:
        before = deq.read_buf()
        deq.setp(mod, b8, par, tv if isinstance(tv, list) else [tv])
        after = deq.read_buf()
        d = deq.diff(before, after)
        res.append((tv, [(hex(i), o, n) for i, o, n in d]))
    return res
spec = json.loads(sys.argv[1])
for mod, b8, par, tvs in spec:
    r = probe(mod, b8, par, tvs)
    print(json.dumps({"mod": mod, "b8": b8, "par": par, "res": r}))
    sys.stdout.flush()
# restore: write back any differing byte by brute force? report remaining diff
now = deq.read_buf()
print("REMAINING_DIFF", [(hex(i), o, n) for i, o, n in deq.diff(base, now)])
