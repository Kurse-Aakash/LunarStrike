"""Exports the LC-20C rifle from weapons/source/LC-20C_rifle.blend to weapons/lc20c.glb, in the frame
anim/weapon_rig.gd works in.

  blender -b --python-exit-code 1 -P weapons/tools/export_lc20c.py -- weapons/source/LC-20C_rifle.blend weapons/lc20c.glb
  (or with the bpy module:  python weapons/tools/export_lc20c.py -- IN.blend OUT.glb)

The .blend's own scripts are never run (it is opened with use_scripts=False).

Source frame: +X along the bore (muzzle at x 0.711), +Z up, +Y the rifle's left; the bore on y = z = 0.
Weapon frame (Godot, after glTF's Z-up to Y-up): +Z along the bore, +Y up, +X the rifle's left, the
origin at the top of the pistol grip (where the old procedural rifle had it, so the hands' grips and the
carry poses still fit):  weapon = (y, z + BORE_Y, x - GRIP_X).

Two meshes come out: LC20C (everything that stays on the rifle) and LC20C_Mag (the magazine: case,
slugs, base plate), its origin at the top of the magazine so a reload can lift it out. Parts that are
sealed inside the shroud (coil stack, film capacitors, the sabot jacket, the electronics) are left out:
nothing sees them and they are half the triangles.
"""
import sys
import bpy
from mathutils import Matrix

argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else sys.argv[-2:]
SRC, OUT = argv[0], argv[1]
BORE_Y = 0.0595        # the bore, above the top of the grip
GRIP_X = 0.163         # the top of the grip (where it meets the shroud), behind the source origin
HIDDEN = {"lcb_caps.filmcap", "lcb_jacket.mannitol"}
MAG = {"lcb_mag.anodized", "lcb_mag.clear", "lcb_mag.slug", "lcb_mag.steel"}

bpy.ops.wm.open_mainfile(filepath=SRC, load_ui=False, use_scripts=False)
for o in list(bpy.data.objects):
    internal = any(c.name == "LC-20C internals" for c in o.users_collection)
    if o.type != "MESH" or internal or o.name in HIDDEN:
        bpy.data.objects.remove(o, do_unlink=True)

# empty material slots (three parts carry one) would come out as faces with Godot's default material
for o in bpy.data.objects:
    for i in reversed(range(len(o.material_slots))):
        if o.material_slots[i].material is None and all(p.material_index != i for p in o.data.polygons):
            o.active_material_index = i
            bpy.context.view_layer.objects.active = o
            bpy.ops.object.material_slot_remove()

# the clear magazine case: alpha instead of transmission (glTF readers mostly ignore transmission)
clear = bpy.data.materials["lc_clear_polymer"]
bsdf = clear.node_tree.nodes["Principled BSDF"]
bsdf.inputs["Transmission Weight"].default_value = 0.0
bsdf.inputs["Alpha"].default_value = 0.35
if hasattr(clear, "surface_render_method"):
    clear.surface_render_method = "BLENDED"

# bake the modifiers (bevels, weighted normals) into the meshes
view = bpy.context.view_layer
for o in bpy.data.objects:
    view.objects.active = o
    o.select_set(True)
bpy.ops.object.convert(target="MESH")

# re-axis: weapon = (y, z + BORE_Y, x - GRIP_X), written as a Blender transform that glTF's
# (x, y, z) -> (x, z, -y) turns into it
M = Matrix(((0, 1, 0, 0), (-1, 0, 0, GRIP_X), (0, 0, 1, BORE_Y), (0, 0, 0, 1)))
for o in bpy.data.objects:
    o.data.transform(M @ o.matrix_world)
    o.matrix_world = Matrix.Identity(4)


def join(names, name):
    bpy.ops.object.select_all(action="DESELECT")
    objs = [bpy.data.objects[n] for n in names]
    for o in objs:
        o.select_set(True)
    view.objects.active = objs[0]
    bpy.ops.object.join()
    o = view.objects.active
    o.name = o.data.name = name
    return o


body = join(sorted(o.name for o in bpy.data.objects if o.name not in MAG), "LC20C")
mag = join(sorted(MAG), "LC20C_Mag")
# the magazine's origin at its top centre
top = max((v.co for v in mag.data.vertices), key=lambda c: c.z).z
cx = sum(v.co.x for v in mag.data.vertices) / len(mag.data.vertices)
cy = sum(v.co.y for v in mag.data.vertices) / len(mag.data.vertices)
off = Matrix.Translation((-cx, -cy, -top))
mag.data.transform(off)
mag.matrix_world = off.inverted()
print("MAG_ORIGIN_BLENDER", tuple(round(c, 4) for c in (cx, cy, top)))
for o in (body, mag):
    used = {}
    for p in o.data.polygons:
        m = o.data.materials[p.material_index]
        used[m.name if m else None] = used.get(m.name if m else None, 0) + 1
    print("MESH", o.name, len(o.data.vertices), "verts", len(o.data.polygons), "faces", used)

bpy.ops.export_scene.gltf(filepath=OUT, export_format="GLB", use_selection=False, export_apply=True,
                          export_yup=True, export_materials="EXPORT", export_cameras=False,
                          export_lights=False, export_animations=False)
print("EXPORTED", OUT)
