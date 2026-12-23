"""Render one view of map01_pocket.blend per process (Workbench here crashes after several renders in one session).
Views: cutaway, long, cross, or a level number -6..6 (a plan cut 1.6 m above that floor)."""
import bpy, bmesh, os, sys, math
from mathutils import Vector
OUT = os.environ.get('OUT', '/home/claude/blk/pocket/out')
VIEW = sys.argv[sys.argv.index('--') + 1]
bpy.ops.wm.open_mainfile(filepath=os.path.join(OUT, 'map01_pocket.blend'))
scene = bpy.context.scene
ALL = [o for o in scene.objects if 'kind' in o]
SH, ZC = 3.5, 1.75
scene.render.engine = 'BLENDER_WORKBENCH'
sh = scene.display.shading
sh.light = 'STUDIO'; sh.color_type = 'MATERIAL'
sh.show_cavity = True; sh.cavity_type = 'BOTH'; sh.show_shadows = False
sh.show_object_outline = True; sh.object_outline_color = (0.1, 0.1, 0.1); sh.show_backface_culling = True
try: scene.view_settings.view_transform = 'Standard'
except Exception: pass
scene.world = bpy.data.worlds.new('W')
cam = bpy.data.objects.new('Cam', bpy.data.cameras.new('Cam')); scene.collection.objects.link(cam); scene.camera = cam
cam.data.type = 'ORTHO'; cam.data.clip_end = 2000

def look(target, direction, dist, cut=None, scale=120):
    d = Vector(direction).normalized(); t = Vector(target)
    cam.location = t + d * dist
    cam.rotation_euler = (-d).to_track_quat('-Z', 'Y').to_euler()
    cam.data.clip_start = dist - cut if cut is not None else 0.1
    cam.data.ortho_scale = scale
def render(name, w, h):
    scene.render.resolution_x, scene.render.resolution_y = w, h
    for o in ALL:
        if o.get('kind') == 'ramp': o.hide_render = True          # invisible walking surfaces for the game
    scene.render.filepath = os.path.join(OUT, name); bpy.ops.render.render(write_still=True)
def H(h): return tuple((int(h[i:i + 2], 16) / 255) ** 2.2 for i in (1, 3, 5))
def flat(name, x, y, z, r, rgb, segs=24, rot=0.0):
    m = bpy.data.materials.new(name); m.diffuse_color = (*rgb, 1)
    bm = bmesh.new(); bmesh.ops.create_circle(bm, cap_ends=True, radius=r, segments=segs)
    for f in bm.faces:
        f.normal_update()
        if f.normal.z < 0: f.normal_flip()
    me = bpy.data.meshes.new(name); bm.to_mesh(me); bm.free(); me.materials.append(m)
    o = bpy.data.objects.new(name, me); o.location = (x, y, z); o.rotation_euler = (0, 0, rot); scene.collection.objects.link(o)

def level_num(tag):
    if tag == 'Metro': return 0
    if tag.startswith('L') and tag[1:].lstrip('+-').isdigit(): return int(tag[1:])
    return None

if VIEW == 'cutaway':
    for o in ALL: o.hide_render = o.get('kind') == 'label'
    look((0, 0, ZC), (1.0, -1.15, 0.75), 400, cut=0.0, scale=150)
    render('p_cutaway.png', 1800, 1300)
elif VIEW == 'outside':
    for o in ALL: o.hide_render = o.get('kind') in ('label',)
    look((0, 0, ZC), (1.0, -1.15, 0.75), 400, scale=150)
    render('p_outside.png', 1600, 1150)
elif VIEW == 'long':
    for o in ALL: o.hide_render = o.get('kind') == 'label' and o.get('level') != 'Metro'
    sh.show_backface_culling = False
    look((0, 3.0, ZC), (0, -1, 0), 400, cut=0.0, scale=122)
    render('p_long.png', 1800, 950)
elif VIEW == 'cross':
    x_exit = float(os.environ.get('XCUT', '11.26'))
    for o in ALL: o.hide_render = o.get('kind') == 'label'
    sh.show_backface_culling = False
    look((x_exit, 0, ZC), (1, 0, 0), 400, cut=0.0, scale=100)
    render('p_cross.png', 1400, 1000)
else:
    k = int(VIEW)
    zf = k * SH
    def vis(o):
        kd = o.get('kind'); n = level_num(o.get('level', ''))
        if kd == 'ramp': return False
        if kd == 'label': return n == k
        if o.users_collection and o.users_collection[0].name == 'Gameplay': return n == k
        if o.get('level') == 'Liner': return True
        if n is None: return True
        if o.get('level') == 'Metro':
            return k >= 0 and not (k == 0 and kd == 'tuberoof')
        if n < k: return True
        if n == k: return kd not in ('roof', 'parapet')
        return False
    shown = []
    for o in ALL:
        o.hide_render = not vis(o)
        if not o.hide_render and o.users_collection and o.users_collection[0].name == 'Gameplay': shown.append(o)
    zz = zf + 3.45
    for o in shown:
        kd = o.get('kind'); x, y, _ = o.location
        if o.type != 'MESH' or o.name.endswith(('_head', '_ring', '_antenna')): continue
        if kd == 'guard': flat(o.name + '_s0', x, y, zz, 1.0, H('#111111')); flat(o.name + '_s1', x, y, zz + 0.01, 0.8, H('#d14b3c'))
        elif kd == 'staff':
            flat(o.name + '_s0', x, y, zz, 0.72, H('#111111'), 4, 0.785); flat(o.name + '_s1', x, y, zz + 0.01, 0.5, H('#f2b632' if o.get('shift') == 'always' else '#ffffff'), 4, 0.785)
        elif kd == 'civilian': flat(o.name + '_s0', x, y, zz, 0.75, H('#111111')); flat(o.name + '_s1', x, y, zz + 0.01, 0.55, H('#ffffff'))
        elif kd == 'contact_spot':
            flat(o.name + '_s0', x, y, zz, 1.3, H('#111111')); flat(o.name + '_s1', x, y, zz + 0.01, 0.95, H('#ffffff')); flat(o.name + '_s2', x, y, zz + 0.02, 0.55, H('#111111'))
        elif kd == 'hq': flat(o.name + '_s0', x, y, zz, 1.2, H('#7b4fc9'), 4, 0.785)
        elif kd == 'objective': flat(o.name + '_s0', x, y, zz, 1.4, H('#2f6fd1'), 4, 0.0)
        elif kd == 'player_start': flat(o.name + '_s0', x, y, zz, 1.4, H('#2e9e5b'), 3, 0.0)
    sh.light = 'FLAT'; sh.show_cavity = False; sh.show_backface_culling = True
    for mn, hx in (('Wall', '#3a3732'), ('Makeshift', '#6e4f36'), ('Roof', '#9c978d'), ('Liner', '#4c4a46'), ('Tube', '#5d6166'), ('Railing', '#2d2b28')):
        if mn in bpy.data.materials: bpy.data.materials[mn].diffuse_color = (*H(hx), 1)
    for o in ALL:
        if o.get('kind') == 'label': o.hide_render = True          # labels are drawn in 2D on the atlas pages
    look((0, 0, 0), (0, 0, 1), 400, scale=118)
    cam.rotation_euler = (0, 0, 0)
    render(f'a_level_{k:+d}.png', 2400, 1850)
print('rendered', VIEW)
