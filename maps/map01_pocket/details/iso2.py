import bpy, math, sys, bmesh, importlib
sys.path.insert(0, '/home/claude/blk/dorm')
name = [a for a in sys.argv if a.endswith('_layout')][0]
M = importlib.import_module(name); from common import *
bpy.ops.wm.read_factory_settings(use_empty=True)
sc = bpy.context.scene
def col_of(hexs):
    h = hexs.lstrip('#'); return (*[(int(h[i:i + 2], 16) / 255) ** 2.2 for i in (0, 2, 4)], 1)
def prism(nm, pts, z0, z1, col, alpha=1.0):
    me = bpy.data.meshes.new(nm); bm = bmesh.new()
    lo = [bm.verts.new((x, y, z0)) for x, y in pts]; hi = [bm.verts.new((x, y, z1)) for x, y in pts]
    bm.faces.new(lo[::-1]); bm.faces.new(hi)
    for i in range(len(pts)): j = (i + 1) % len(pts); bm.faces.new((lo[i], lo[j], hi[j], hi[i]))
    bm.to_mesh(me); bm.free(); ob = bpy.data.objects.new(nm, me); sc.collection.objects.link(ob); c_ = list(col_of(col)); c_[3] = alpha; ob.color = c_
def wall(a, b, th, z0, z1, gaps=(), col='#e4ded2', alpha=1.0):
    L = math.dist(a, b); dx, dy = (b[0] - a[0]) / L, (b[1] - a[1]) / L; nx, ny = -dy * th / 2, dx * th / 2
    cuts = sorted((p * L - w / 2, p * L + w / 2, zb, zt) for p, w, zb, zt in gaps); t = 0.0
    def seg(s0, s1, za, zb_):
        if s1 - s0 < 0.01 or zb_ - za < 0.01: return
        p0 = (a[0] + dx * s0, a[1] + dy * s0); p1 = (a[0] + dx * s1, a[1] + dy * s1)
        prism('wall', [(p0[0] + nx, p0[1] + ny), (p1[0] + nx, p1[1] + ny), (p1[0] - nx, p1[1] - ny), (p0[0] - nx, p0[1] - ny)], za, zb_, col, alpha)
    for g0, g1, zb, zt in cuts: seg(t, g0, z0, z1); seg(g0, g1, z0, zb); seg(g0, g1, zt, z1); t = g1
    seg(t, L, z0, z1)
H = 2.2
prism('floor', HEX, -0.2, 0.0, '#e9ddc8')
for k, pts, z0, z1 in M.I:
    if k == 'hood': prism(k, pts, 1.95, 2.15, M.COL[k]); continue
    prism(k, pts, z0, max(z1, z0 + 0.01), M.COL[k])
gaps = {t: [] for t in range(6)}
for d_ in M.DOORS: gaps[d_[0]].append((d_[1], d_[2], 0.0, 2.1))
for t, pos, w in getattr(M, 'WINDOWS', []): gaps[t].append((pos, w, 0.9, 2.1))
for t in range(6): wall(*edge(t), WT, 0, H, gaps[t])
for t, pos, w in getattr(M, 'WINDOWS', []):
    a, b = edge(t); wall(a, b, 0.05, 0.9, 2.1, [], '#9fc7d6')  # glass strip (drawn full length, hidden in the wall elsewhere)
for i, (a, b, th, g) in enumerate(M.WALLS):
    glass = i in getattr(M, 'GLASS', [])
    wall(a, b, th, 0, H, [(p_, w_, 0.0, 2.05) for p_, w_ in g], '#9fc7d6' if glass else '#d8d2c4')
rx, ry = M.RISER; prism('riser', [(rx + 0.12 * math.cos(i * math.pi / 3), ry + 0.12 * math.sin(i * math.pi / 3)) for i in range(6)], 0, H + 0.4, '#4f6d7a')
for sx in (-1, 1): prism('street', [(sx * AP, -6.8), (sx * (AP + 3.0), -6.8), (sx * (AP + 3.0), 6.8), (sx * AP, 6.8)], -0.25, -0.05, '#c9c6c0')
cam = bpy.data.objects.new('cam', bpy.data.cameras.new('cam')); sc.collection.objects.link(cam); sc.camera = cam
cam.data.type = 'ORTHO'; cam.data.ortho_scale = 19.0
d = 30; el = math.radians(52); az = math.radians(-62)
cam.location = (d * math.cos(el) * math.cos(az), d * math.cos(el) * math.sin(az), d * math.sin(el) + 0.5)
cam.rotation_euler = (math.radians(90) - el, 0, az + math.radians(90))
sc.render.engine = 'BLENDER_WORKBENCH'; sh = sc.display.shading; sc.view_settings.view_transform = 'Standard'
sh.light = 'STUDIO'; sh.color_type = 'OBJECT'; sh.show_shadows = True; sh.show_cavity = True; sh.cavity_type = 'BOTH'; sh.show_object_outline = True
sc.display.shadow_focus = 0.6; sc.display.shadow_shift = 0.3; sh.shadow_intensity = 0.35
sc.render.resolution_x, sc.render.resolution_y = 1400, 1050
sh.background_type = 'VIEWPORT'; sh.background_color = (1, 1, 1)
sc.render.filepath = f'/home/claude/blk/dorm/iso_{name}.png'; bpy.ops.render.render(write_still=True); print('rendered')
