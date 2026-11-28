"""Average-linkage clustering of start-crop fingerprints from data/starts.json.
usage: python3 tools/cluster.py [threshold]"""
import json, sys
th = float(sys.argv[1]) if len(sys.argv) > 1 else 0.5
d = json.load(open('data/starts.json'))
names = [s['name'] for s in d['starts']]; D = d['dist']
groups = [[i] for i in range(len(names))]
def link(a, b): return sum(D[i][j] for i in a for j in b) / (len(a) * len(b))
while True:
    best = min(((link(a, b), x, y) for x, a in enumerate(groups) for y, b in enumerate(groups) if y > x), default=None)
    if not best or best[0] > th: break
    _, x, y = best
    groups[x] += groups.pop(y)
groups.sort(key=lambda g: -len(g))
out = [[names[i] for i in sorted(g)] for g in groups]
json.dump(out, open('data/groups.json', 'w'), indent=1)
print(f"threshold {th}: {len(out)} groups, {sum(len(g) > 1 for g in out)} with repeats")
for g in out:
    if len(g) > 1: print(len(g), ' '.join(n[5:] for n in g))
