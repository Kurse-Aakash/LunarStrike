import bpy, math, sys, bmesh
sys.argv = [a for a in sys.argv]
sys.path.insert(0, '/home/claude/blk/dorm')
from dorm_layout import *
STAIR = 'stair' in sys.argv
bpy.ops.wm.read_factory_settings(use_empty=True)
sc = bpy.context.scene
def mat(name, hexs):
    m = bpy.data.materials.get(name) or bpy.data.materials.new(name)
    h = hexs.lstrip('#'); m.diffuse_color = (*[(int(h[i:i + 2], 16) / 255) ** 2.2 for i in (0, 2, 4)], 1); return m
def prism(name, pts, z0, z1, col):
    me = bpy.data.meshes.new(name); bm = bmesh.new()
    lo = [bm.verts.new((x, y, z0)) for x, y in pts]; hi = [bm.verts.new((x, y, z1)) for x, y in pts]
    bm.faces.new(lo[::-1]); bm.faces.new(hi)
    for i in range(len(pts)): j = (i + 1) % len(pts); bm.faces.new((lo[i], lo[j], hi[j], hi[i]))
    bm.to_mesh(me); bm.free(); ob = bpy.data.objects.new(name, me); sc.collection.objects.link(ob); ob.data.materials.append(mat(col, col)); ob.color = mat(col, col).diffuse_color
    return ob
def wall(a, b, th, z0, z1, gaps=(), col='#e4ded2'):
    L = math.dist(a, b); dx, dy = (b[0] - a[0]) / L, (b[1] - a[1]) / L; nx, ny = -dy * th / 2, dx * th / 2
    cuts = sorted((p * L - w / 2, p * L + w / 2, zt) for p, w, zt in gaps); t = 0.0
    def seg(s0, s1, za, zb):
        p0 = (a[0] + dx * s0, a[1] + dy * s0); p1 = (a[0] + dx * s1, a[1] + dy * s1)
        prism('wall', [(p0[0] + nx, p0[1] + ny), (p1[0] + nx, p1[1] + ny), (p1[0] - nx, p1[1] - ny), (p0[0] - nx, p0[1] - ny)], za, zb, col)
    for g0, g1, zt in cuts:
        seg(t, g0, z0, z1); seg(g0, g1, zt, z1); t = g1
    seg(t, L, z0, z1)
H = 2.2           # walls cut at 2.4 m so the rooms can be seen
prism('floor', HEX, -0.2, 0.0, '#e9ddc8')
for side, k, pts, z0, z1, lab in items(STAIR): prism(k, pts, z0, z1, COL[k])
if STAIR:
    for k, pts, z0, z1, lab in core_items(): prism(k, pts, max(0.0, z0 - (0.0 if k == 'vest' else 0.18)) if k.startswith('tread') else z0, z1, COL[k])
doors = {}
for a, b, pos, w, lab in DOORS_W:
    doors.setdefault((a, b), []).append((pos, w, 2.1)); doors.setdefault(((-b[0], b[1]), (-a[0], a[1])), []).append((1 - pos, w, 2.1))
for t in range(6):
    a, b = V(t), V(t + 1); g = doors.get((a, b)) or [(1 - p, w, zt) for p, w, zt in doors.get((b, a), [])]
    wall(a, b, WT, 0, H, g)
if STAIR:
    wall(V(4), (0, CORE[2]), IW, 0, H); wall((0, CORE[3]), V(1), IW, 0, H)
    for a_, b_, th_, g_ in CORE_WALLS: wall(a_, b_, th_, 0, H, [(p_, w_, 2.05) for p_, w_ in g_], '#d8d2c4')
else:
    wall(V(4), V(1), IW, 0, H)
a, b, pos, w = DOOR_WET
wall(a, b, IW, 0, H, [(pos, w, 2.05)], '#d6e8eb'); wall((-a[0], a[1]), (-b[0], b[1]), IW, 0, H, [(pos, w, 2.05)], '#d6e8eb')
prism('riser', [(0.12 * math.cos(i * math.pi / 3), -0.25 + 0.12 * math.sin(i * math.pi / 3)) for i in range(6)], 0, H + 0.4, '#4f6d7a')
ap = R * math.sqrt(3) / 2
for sx in (-1, 1): prism('street', [(sx * ap, -6.8), (sx * (ap + 3.0), -6.8), (sx * (ap + 3.0), 6.8), (sx * ap, 6.8)], -0.25, -0.05, '#c9c6c0')
cam = bpy.data.objects.new('cam', bpy.data.cameras.new('cam')); sc.collection.objects.link(cam); sc.camera = cam
cam.data.type = 'ORTHO'; cam.data.ortho_scale = 19.0
d = 30; el = math.radians(52); az = math.radians(-62)
cam.location = (d * math.cos(el) * math.cos(az), d * math.cos(el) * math.sin(az), d * math.sin(el) + 0.5)
cam.rotation_euler = (math.radians(90) - el, 0, az + math.radians(90))
sc.render.engine = 'BLENDER_WORKBENCH'; sh = sc.display.shading; sc.view_settings.view_transform = 'Standard'
sh.light = 'STUDIO'; sh.color_type = 'OBJECT'; sh.show_shadows = True; sh.show_cavity = True; sh.cavity_type = 'BOTH'; sh.show_object_outline = True
sc.display.shadow_focus = 0.6; sc.display.shadow_shift = 0.3; sh.shadow_intensity = 0.35
sc.render.resolution_x, sc.render.resolution_y = 1400, 1050; sc.render.film_transparent = False
w_ = bpy.data.worlds.new('w'); sc.world = w_; sh.background_type = 'VIEWPORT'; sh.background_color = (1, 1, 1)
sc.render.filepath = '/home/claude/blk/dorm/iso_stair.png' if STAIR else '/home/claude/blk/dorm/iso.png'; bpy.ops.render.render(write_still=True); print('rendered')
