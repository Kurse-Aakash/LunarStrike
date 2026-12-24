"""lights.json for the Godot level, from mapdata.json (run from the repo root)."""
import json
d = json.load(open('maps/map01_pocket/mapdata.json')); SH = d['storey']; L = []
def add(x, y, z, kind): L.append([round(x, 2), round(z, 2), round(-y, 2), kind])
for k, roads in d['streets'].items():
    for rid, pts in roads.items():
        for j, (x, y) in enumerate(sorted(pts, key=lambda p: (p[1], p[0]))):
            if j % 3 == 0: add(x, y, int(k) * SH + 3.0, 'street')
for p in d['plazas']: add(p['x'], p['y'], p['k0'] * SH + 3.0, 'plaza')
for s in d['stairs']:
    for k in range(s['k0'], s['k1'] + 1): add(s['x'], s['y'], k * SH + 3.0, 'stair')
for lv, pts in d['alleys'].items():
    for j, (x, y) in enumerate(pts):
        if j % 2 == 0: add(x, y, int(lv) * SH + 2.8, 'alley')
hw = d['tube_hw']
for y in range(-28, 32, 8): add(hw / 2, y, 4.6, 'platform')
for y in (-40, -34, 34, 40): add(0.0, y, 4.6, 'tube')
dk = d['dock']
for a, b in dk['doors']: add(-hw / 2, (a + b) / 2, 4.6, 'platform')
for y in (dk['y0'] + 1.5, dk['y1'] - 1.5): add((dk['x0'] + dk['x1']) / 2, y, 3.0, 'street')
for w in dk['warehouses']:
    for k in (0, -1): add(w['x'], w['y'], k * SH + 3.0, 'stair')
json.dump(dict(lights=L, storey=SH, note='Godot coordinates; generated from mapdata.json'), open('maps/map01_pocket/lights.json', 'w'))
print(len(L), 'lights')
