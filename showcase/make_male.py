"""Blender (bpy) + MPFB2: build a male MakeHuman character with the game_engine rig,
eyes and clothing, then export a .glb for Godot.

    python make_male.py OUT.glb [clothes1.mhclo clothes2.mhclo ...]
    (prefix a path with Hair:, Eyebrows: or Eyelashes: for those asset types; SKIN=texture.png for the skin)

Needs: Blender 4.2+ as a Python module (pip install bpy) or run inside Blender, with the
MPFB extension installed. Without clothing files it adds temporary shorts made from the
basemesh's fitted 'tights' helper. Env: KEEP_SHORTS=1 keeps them with clothes;
RENDER=path.png also makes a Cycles preview render; MH_DATA=path to MakeHuman's data folder;
KEEP_SKIN=1 keeps the body's skin under the clothes (drawn SKIN_INSET, default 5 mm, inside them).
"""
import sys, os
import bpy
import bmesh

OUT = sys.argv[1]
CLOTHES = sys.argv[2:]
MH_DATA = os.environ.get("MH_DATA", "makehuman/data")  # MakeHuman repo data folder (for the eyes)

bpy.ops.preferences.addon_enable(module="bl_ext.user_default.mpfb")
from bl_ext.user_default.mpfb.services.humanservice import HumanService
from bl_ext.user_default.mpfb.services.targetservice import TargetService

# Start from an empty scene.
bpy.ops.wm.read_factory_settings(use_empty=True)
bpy.ops.preferences.addon_enable(module="bl_ext.user_default.mpfb")

macros = TargetService.get_default_macro_info_dict()
macros.update({"gender": 1.0, "age": 0.5, "muscle": 0.62, "weight": 0.52, "height": 0.58, "proportions": 0.6})
macros["race"] = {"caucasian": 0.6, "african": 0.2, "asian": 0.2}
basemesh = HumanService.create_human(mask_helpers=True, detailed_helpers=True, extra_vertex_groups=True,
                                     feet_on_ground=True, scale=0.1, macro_detail_dict=macros)
basemesh.name = "Body"
print("shape keys:", [k.name for k in basemesh.data.shape_keys.key_blocks][:12])

rig = HumanService.add_builtin_rig(basemesh, "game_engine", import_weights=True)
rig.name = "Armature"
print("rig bones:", len(rig.data.bones))

eyes = HumanService.add_mhclo_asset(f"{MH_DATA}/eyes/high-poly/high-poly.mhclo", basemesh, asset_type="Eyes",
                                    material_type="MAKESKIN")
eyes.name = "Eyes"



def material_from_mhmat(obj, mhclo_path):
    """Replace MPFB's node material with a plain Principled BSDF built from the asset's .mhmat,
    so the glTF exporter (and Godot) get the diffuse/normal textures and transparency."""
    folder = os.path.dirname(mhclo_path)
    mhmat = None
    for line in open(mhclo_path):
        if line.startswith("material "):
            mhmat = os.path.join(folder, line.split(None, 1)[1].strip())
    if not mhmat or not os.path.exists(mhmat):
        return
    props = {}
    for line in open(mhmat):
        parts = line.strip().split(None, 1)
        if len(parts) == 2:
            props[parts[0]] = parts[1]
    m = bpy.data.materials.new(os.path.splitext(os.path.basename(mhmat))[0])
    nt = m.node_tree
    b = nt.nodes.get("Principled BSDF")
    b.inputs["Roughness"].default_value = 0.8
    if "diffuseTexture" in props:
        tex = nt.nodes.new("ShaderNodeTexImage")
        tex.image = bpy.data.images.load(os.path.join(folder, props["diffuseTexture"]))
        nt.links.new(tex.outputs["Color"], b.inputs["Base Color"])
        if props.get("transparent", "False") == "True":
            nt.links.new(tex.outputs["Alpha"], b.inputs["Alpha"])
            m.surface_render_method = "DITHERED"
    if "normalmapTexture" in props:
        nt2 = nt.nodes.new("ShaderNodeTexImage")
        nt2.image = bpy.data.images.load(os.path.join(folder, props["normalmapTexture"]))
        nt2.image.colorspace_settings.name = "Non-Color"
        nm = nt.nodes.new("ShaderNodeNormalMap")
        nt.links.new(nt2.outputs["Color"], nm.inputs["Color"])
        nt.links.new(nm.outputs["Normal"], b.inputs["Normal"])
    obj.data.materials.clear()
    obj.data.materials.append(m)


clothes = []
for c in CLOTHES:
    asset_type = "Clothes"
    if ":" in c.split("/")[0]:
        asset_type, c = c.split(":", 1)
    obj = HumanService.add_mhclo_asset(c, basemesh, asset_type=asset_type, material_type="MAKESKIN")
    material_from_mhmat(obj, c)
    clothes.append(obj)
    print("asset:", asset_type, obj.name)


def make_shorts_from_tights():
    """Temporary shorts: copy the fitted 'helper-tights' faces between the waist and above the knees."""
    me = basemesh.data
    vg = {g.name: g.index for g in basemesh.vertex_groups}
    tights = vg.get("helper-tights")
    keep_bones = {vg[n] for n in ("pelvis", "thigh_l", "thigh_r", "spine_01") if n in vg}
    # Evaluate the shaped mesh (targets applied) to get positions.
    dg = bpy.context.evaluated_depsgraph_get()
    tmp = basemesh.evaluated_get(dg)
    # Masked helpers are gone in the evaluated mesh, so read positions from the shape-key mix instead.
    kb = me.shape_keys.key_blocks if me.shape_keys else None
    co = [v.co.copy() for v in me.vertices]
    if kb:
        basis = kb[0]
        for k in kb[1:]:
            if k.value == 0:
                continue
            for i, d in enumerate(k.data):
                co[i] += (d.co - basis.data[i].co) * k.value
    arm = rig.data.bones
    knee_z = (rig.matrix_world @ arm["calf_l"].head_local).z
    hip_z = (rig.matrix_world @ arm["thigh_l"].head_local).z
    waist_z = (rig.matrix_world @ arm["spine_01"].head_local).z
    lo = knee_z + (hip_z - knee_z) * 0.38
    hi = waist_z + 0.04

    def dominant(v):
        best, bw = None, 0.0
        for g in v.groups:
            if g.group == tights:
                continue
            if g.group in keep_bones or basemesh.vertex_groups[g.group].name in ("pelvis",) or g.weight > 0:
                if g.weight > bw and basemesh.vertex_groups[g.group].name in (
                        "pelvis", "thigh_l", "thigh_r", "spine_01", "spine_02", "calf_l", "calf_r",
                        "upperarm_l", "upperarm_r", "lowerarm_l", "lowerarm_r", "hand_l", "hand_r"):
                    best, bw = g.group, g.weight
        return best

    in_tights = set()
    for v in me.vertices:
        for g in v.groups:
            if g.group == tights and g.weight > 0.5:
                in_tights.add(v.index)
    keep_faces = []
    for p in me.polygons:
        vs = list(p.vertices)
        if not all(i in in_tights for i in vs):
            continue
        if not all(lo <= co[i].z <= hi for i in vs):
            continue
        if not all(dominant(me.vertices[i]) in keep_bones for i in vs):
            continue
        keep_faces.append(p.index)
    print("shorts faces:", len(keep_faces))
    # Build a new object from those faces (vertex groups copied so it stays skinned).
    bm = bmesh.new()
    bm.from_mesh(me)
    bm.verts.ensure_lookup_table(); bm.faces.ensure_lookup_table()
    for i, v in enumerate(bm.verts):
        v.co = co[i]
    keep = set(keep_faces)
    bmesh.ops.delete(bm, geom=[f for f in bm.faces if f.index not in keep], context="FACES")
    bmesh.ops.delete(bm, geom=[v for v in bm.verts if not v.link_faces], context="VERTS")
    # push slightly outward so it sits on the skin
    bm.normal_update()
    for v in bm.verts:
        v.co += v.normal * 0.002
    new_me = bpy.data.meshes.new("Shorts")
    bm.to_mesh(new_me)
    bm.free()
    ob = bpy.data.objects.new("Shorts", new_me)
    bpy.context.collection.objects.link(ob)
    for g in basemesh.vertex_groups:
        ob.vertex_groups.new(name=g.name)
    # vertex groups are carried by bmesh deform layer
    ob.parent = rig
    mod = ob.modifiers.new("Armature", "ARMATURE")
    mod.object = rig
    return ob


# KEEP_SKIN=1: keep the whole body's skin under the clothes (MPFB hides what clothing covers, which
# leaves the body hollow under them: a game that tears holes in clothes shows skin there, then flesh).
# The covered skin is drawn in a little (SKIN_INSET metres) so it never pokes through the cloth; its
# border with the visible skin stays where it was.
keep_skin = bool(os.environ.get("KEEP_SKIN"))
covered = set()
if keep_skin:
    for m in list(basemesh.modifiers):
        if m.type == "MASK" and m.invert_vertex_group:
            g = basemesh.vertex_groups.get(m.vertex_group)
            if g:
                for v in basemesh.data.vertices:
                    for vg in v.groups:
                        if vg.group == g.index and vg.weight > 0.5:
                            covered.add(v.index)
            print("keeping the skin under the clothes: removed mask", m.name, "(%d vertices)" % len(covered))
            basemesh.modifiers.remove(m)

shorts = None
if not CLOTHES or os.environ.get("KEEP_SHORTS"):
    shorts = make_shorts_from_tights()

# Bake the body shape (macro targets) into the mesh so the exporter doesn't need shape keys.
bpy.context.view_layer.objects.active = basemesh
for o in bpy.context.selected_objects:
    o.select_set(False)
basemesh.select_set(True)
if basemesh.data.shape_keys:
    bpy.ops.object.shape_key_remove(all=True, apply_mix=True)

if keep_skin and covered:
    inset = float(os.environ.get("SKIN_INSET", "0.005"))
    me = basemesh.data
    me.update()
    # the covered skin's own border (next to skin that shows) stays put; one ring in, half; deeper, all
    nbr = {i: set() for i in covered}
    for e in me.edges:
        a, b = e.vertices
        if a in nbr:
            nbr[a].add(b)
        if b in nbr:
            nbr[b].add(a)
    border = {i for i in covered if any(j not in covered for j in nbr[i])}
    ring = {i for i in covered - border if any(j in border for j in nbr[i])}
    for i in covered:
        f = 0.0 if i in border else (0.5 if i in ring else 1.0)
        v = me.vertices[i]
        v.co = v.co - v.normal * inset * f
    print("covered skin drawn in by", inset, "m:", len(covered), "vertices,", len(border), "on its border")
    # Mark it in a vertex colour (red 0 = under clothing), so the game can tell it from skin that shows
    # (e.g. hitboxes fitted to what you see).
    col = me.color_attributes.new("Covered", "BYTE_COLOR", "POINT")
    for i, c in enumerate(col.data):
        c.color = (0.0, 0.0, 0.0, 1.0) if i in covered else (1.0, 1.0, 1.0, 1.0)
    me.color_attributes.active_color = col


def principled(name, color, rough, sss=0.0):
    m = bpy.data.materials.new(name)
    m.use_nodes = True
    b = m.node_tree.nodes.get("Principled BSDF")
    b.inputs["Base Color"].default_value = (*color, 1)
    b.inputs["Roughness"].default_value = rough
    if sss and "Subsurface Weight" in b.inputs:
        b.inputs["Subsurface Weight"].default_value = sss
    return m


skin = principled("Skin", (0.62, 0.40, 0.30), 0.5, 0.15)
if os.environ.get("SKIN"):
    _t = skin.node_tree.nodes.new("ShaderNodeTexImage")
    _t.image = bpy.data.images.load(os.environ["SKIN"])
    skin.node_tree.links.new(_t.outputs["Color"], skin.node_tree.nodes["Principled BSDF"].inputs["Base Color"])
basemesh.data.materials.clear()
basemesh.data.materials.append(skin)
if shorts:
    shorts.data.materials.clear()
    shorts.data.materials.append(principled("Cloth", (0.05, 0.06, 0.09), 0.85))

# Export only the deform bones, the body, eyes and clothes.
for o in bpy.context.scene.objects:
    o.select_set(o in [rig, basemesh, eyes] + clothes + ([shorts] if shorts else []))
bpy.ops.export_scene.gltf(filepath=OUT, export_format="GLB", use_selection=True, export_apply=True,
                          export_skins=True, export_morph=False, export_animations=False,
                          export_def_bones=True, export_yup=True,
                          **({"export_vertex_color": "ACTIVE"} if keep_skin else {}))
print("EXPORTED", OUT)

if os.environ.get("RENDER"):
    # Blender preview render (Cycles, CPU) of the character.
    sc = bpy.context.scene
    sc.render.engine = "CYCLES"
    sc.cycles.device = "CPU"
    sc.cycles.samples = int(os.environ.get("SAMPLES", "48"))
    sc.cycles.use_denoising = True
    sc.render.resolution_x, sc.render.resolution_y = 900, 1200
    sc.render.film_transparent = False
    world = bpy.data.worlds.new("W"); sc.world = world
    world.use_nodes = True
    world.node_tree.nodes["Background"].inputs[0].default_value = (0.05, 0.055, 0.065, 1)
    world.node_tree.nodes["Background"].inputs[1].default_value = 0.6
    import mathutils
    cam_data = bpy.data.cameras.new("Cam"); cam_data.lens = 70
    cam = bpy.data.objects.new("Cam", cam_data); sc.collection.objects.link(cam); sc.camera = cam
    cam.location = (1.6, -4.6, 1.15)
    aim = (0, 0, 0.92)
    if os.environ.get("FACE"):
        cam.location = (0.25, -0.9, 1.68); aim = (0, 0, 1.62)
    d = mathutils.Vector(aim) - cam.location
    cam.rotation_euler = d.to_track_quat("-Z", "Y").to_euler()
    for name, loc, energy, size in (("Key", (2.5, -3, 4), 900, 2.5), ("Fill", (-3, -2.5, 2), 250, 3), ("Rim", (0.5, 3.5, 3), 600, 2)):
        ld = bpy.data.lights.new(name, "AREA"); ld.energy = energy; ld.size = size
        lo = bpy.data.objects.new(name, ld); sc.collection.objects.link(lo); lo.location = loc
        lo.rotation_euler = (mathutils.Vector((0, 0, 1.0)) - lo.location).to_track_quat("-Z", "Y").to_euler()
    bpy.ops.mesh.primitive_plane_add(size=20)
    fl = bpy.context.active_object
    fl.data.materials.append(principled("Floor", (0.12, 0.12, 0.13), 0.8))
    sc.render.filepath = os.environ["RENDER"]
    bpy.ops.render.render(write_still=True)
    print("RENDERED", os.environ["RENDER"])
