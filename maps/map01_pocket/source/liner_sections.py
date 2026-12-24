import bpy, bmesh, json, math
bpy.ops.wm.open_mainfile(filepath='/home/claude/blk/pocket/out3/map01_pocket.blend')
obs = [o for o in bpy.data.objects if o.type == 'MESH' and ('liner' in o.name.lower() or o.get('kind') == 'liner')]
print('LINER', [(o.name, o.get('kind'), len(o.data.polygons)) for o in obs])
SH = 3.5
tris = []
for o in obs:
    bm = bmesh.new(); bm.from_mesh(o.data); bmesh.ops.triangulate(bm, faces=bm.faces[:])
    M = o.matrix_world
    for f in bm.faces: tris.append([tuple(M @ v.co) for v in f.verts])
    bm.free()
def section(z):
    segs = []
    for t in tris:
        pts = []
        for i in range(3):
            a, b = t[i], t[(i + 1) % 3]
            if (a[2] - z) * (b[2] - z) < 0:
                u = (z - a[2]) / (b[2] - a[2]); pts.append((a[0] + (b[0] - a[0]) * u, a[1] + (b[1] - a[1]) * u))
        if len(pts) == 2: segs.append(pts)
    # chain into loops
    def key(p): return (round(p[0], 3), round(p[1], 3))
    from collections import defaultdict
    adj = defaultdict(list)
    for i, (p, q) in enumerate(segs): adj[key(p)].append((i, q)); adj[key(q)].append((i, p))
    used = set(); loops = []
    for i, (p, q) in enumerate(segs):
        if i in used: continue
        used.add(i); loop = [p, q]; cur = q
        while True:
            nxt = [(j, r) for j, r in adj[key(cur)] if j not in used]
            if not nxt: break
            j, r = nxt[0]; used.add(j); loop.append(r); cur = r
        if len(loop) > 8: loops.append([[round(x, 2), round(y, 2)] for x, y in loop])
    loops.sort(key=len, reverse=True)
    return loops[:1]
out = {}
for k in range(-6, 7):
    z0 = k * SH
    out[str(k)] = dict(floor=section(z0 + 0.05), waist=section(z0 + 1.2), ceiling=section(z0 + SH - 0.35))
json.dump(out, open('/home/claude/blk/pocket/out3/liner_sections.json', 'w'))
print({k: [len(v['floor'][0]) if v['floor'] else 0, len(v['waist'][0]) if v['waist'] else 0] for k, v in out.items()})
import numpy as np
a = np.array([p for t in tris for p in t]); print('BBOX', a.min(0), a.max(0))
