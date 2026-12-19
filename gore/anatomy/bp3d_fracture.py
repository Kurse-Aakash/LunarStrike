"""Bakes fracture variants for the main bones of anatomy.glb (run with Blender's Python / bpy).

For each breakable bone, makes a few variants, each centred on a different impact point on the bone's
surface. A variant is a Voronoi cell fracture: several small seeds clustered around the impact point
(splinters) plus a couple of seeds far away (the big intact remainder). Each cell is cut from the
bone with plane bisections and capped, the caps getting material 1 ("inner": cancellous bone).

Writes fracture.glb (objects F_<piece>__v<k>__c<j>, same coordinate space as anatomy.glb) and
fracture.json ({piece: [{"c": impact point, "n": chunk count}, ...]}, Godot coordinates).

    python bp3d_fracture.py anatomy.glb anatomy.json out_dir
"""
import json
import math
import os
import random
import sys

import bpy  # noqa: E402  (bpy must be imported before bmesh)
import bmesh
from mathutils import Vector

GLB, JSON_IN, OUT = sys.argv[-3:]
random.seed(7)

# name keyword -> (variants, splinter seeds, far seeds, splinter radius as a fraction of the size)
RULES = [
    (("femur", "tibia", "humerus"), (3, 8, 2, 0.16)),
    (("fibula", "radius", "ulna", "clavicle"), (2, 6, 2, 0.2)),
    (("frontal bone", "parietal bone", "occipital bone", "temporal bone"), (3, 9, 2, 0.32)),
    (("zygomatic", "maxilla", "mandible"), (2, 6, 1, 0.35)),
    (("scapula", "hip bone", "sacrum"), (2, 8, 2, 0.25)),
    (("rib",), (2, 4, 2, 0.18)),
    (("body of sternum", "manubrium", "patella"), (2, 5, 1, 0.4)),
    (("vertebra",), (2, 4, 1, 0.45)),
]
MAX_TRIS = 1800


def rule_for(name):
    if "phalanx" in name or "metacarpal" in name or "metatarsal" in name:
        return None
    for keys, r in RULES:
        if any(k in name for k in keys):
            return r
    return None


data = json.load(open(JSON_IN))
organ_pieces = {o["piece"] for o in data["organs"]}

bpy.ops.wm.read_factory_settings(use_empty=True)
bpy.ops.import_scene.gltf(filepath=GLB)
src = {o.name: o for o in bpy.context.scene.objects if o.type == "MESH"}

mat_bone = bpy.data.materials.new("bone")
mat_inner = bpy.data.materials.new("inner")
out_coll = bpy.data.collections.new("fracture")
bpy.context.scene.collection.children.link(out_coll)


def to_godot(v):
    # glTF import turned Y-up into Blender's Z-up: (x, y, z)_godot = (x, z, -y)_blender
    return [round(v.x, 5), round(v.z, 5), round(-v.y, 5)]


def source_bmesh(obj):
    bm = bmesh.new()
    bm.from_mesh(obj.data)
    bm.transform(obj.matrix_world)
    bmesh.ops.triangulate(bm, faces=bm.faces[:])
    if len(bm.faces) > MAX_TRIS:
        # Collapse-decimate a copy through a temporary object.
        me = bpy.data.meshes.new("tmp")
        bm.to_mesh(me)
        tmp = bpy.data.objects.new("tmp", me)
        bpy.context.scene.collection.objects.link(tmp)
        mod = tmp.modifiers.new("d", "DECIMATE")
        mod.ratio = MAX_TRIS / len(bm.faces)
        dg = bpy.context.evaluated_depsgraph_get()
        bm.free()
        bm = bmesh.new()
        bm.from_object(tmp, dg)
        bpy.data.objects.remove(tmp)
        bpy.data.meshes.remove(me)
    for f in bm.faces:
        f.material_index = 0
    return bm


def cell(bm_src, seeds, i):
    bm = bm_src.copy()
    si = seeds[i]
    for j, sj in enumerate(seeds):
        if j == i:
            continue
        n = (sj - si).normalized()
        co = (si + sj) * 0.5
        geom = bm.verts[:] + bm.edges[:] + bm.faces[:]
        res = bmesh.ops.bisect_plane(bm, geom=geom, dist=1e-6, plane_co=co, plane_no=n, clear_outer=True)
        cut = [e for e in res["geom_cut"] if isinstance(e, bmesh.types.BMEdge) and e.is_valid]
        if not bm.faces:
            break
        if cut:
            try:
                made = bmesh.ops.edgeloop_fill(bm, edges=cut, mat_nr=1)
                new = made["faces"]
            except RuntimeError:
                made = bmesh.ops.holes_fill(bm, edges=[e for e in cut if e.is_boundary], sides=0)
                new = made["faces"]
            for f in new:
                f.material_index = 1
            if new:
                bmesh.ops.triangulate(bm, faces=new, ngon_method="EAR_CLIP")
    return bm


summary = {}
total_tris = 0
for pid, info in data["pieces"].items():
    if pid in organ_pieces or pid not in src:
        continue
    r = rule_for(info["name"])
    if r is None:
        continue
    variants, n_near, n_far, frac = r
    bm_src = source_bmesh(src[pid])
    verts = [v.co.copy() for v in bm_src.verts]
    lo = Vector((min(v.x for v in verts), min(v.y for v in verts), min(v.z for v in verts)))
    hi = Vector((max(v.x for v in verts), max(v.y for v in verts), max(v.z for v in verts)))
    size = (hi - lo).length
    centroid = sum(verts, Vector()) / len(verts)
    # Principal axis (long bones): the direction of largest extent through the centroid.
    axis = max((Vector((1, 0, 0)), Vector((0, 1, 0)), Vector((0, 0, 1))), key=lambda a: abs((hi - lo).dot(a)))
    proj = sorted(verts, key=lambda v: (v - centroid).dot(axis))
    out = []
    for k in range(variants):
        # Impact points spread along the bone: 1/(V+1) .. V/(V+1) of the way.
        t = (k + 1) / (variants + 1)
        target = proj[int(t * (len(proj) - 1))]
        imp = min(verts, key=lambda v: (v - target).length)
        inward = (centroid - imp).normalized()
        rad = frac * size
        seeds = []
        for _ in range(n_near):
            d = Vector((random.gauss(0, 1), random.gauss(0, 1), random.gauss(0, 1))).normalized()
            seeds.append(imp + inward * rad * 0.35 + d * rad * random.uniform(0.15, 0.8))
        ends = [proj[int(len(proj) * 0.04)], proj[int(len(proj) * 0.96)]] if n_far >= 2 else [proj[-1] if t < 0.5 else proj[0]]
        for e in ends[:n_far]:
            seeds.append(e + (centroid - e) * 0.3)
        chunks = 0
        for i in range(len(seeds)):
            bm = cell(bm_src, seeds, i)
            if len(bm.faces) < 4:
                bm.free()
                continue
            me = bpy.data.meshes.new("F_%s__v%d__c%d" % (pid, k, chunks))
            bm.to_mesh(me)
            total_tris += len(bm.faces)
            bm.free()
            me.materials.append(mat_bone)
            me.materials.append(mat_inner)
            ob = bpy.data.objects.new(me.name, me)
            out_coll.objects.link(ob)
            chunks += 1
        out.append({"c": to_godot(imp), "n": chunks})
    bm_src.free()
    summary[pid] = out
    print(pid, info["name"], [v["n"] for v in out], flush=True)

for o in list(bpy.context.scene.objects):
    o.select_set(o.users_collection[0] == out_coll)
bpy.ops.export_scene.gltf(filepath=os.path.join(OUT, "fracture.glb"), export_format="GLB", use_selection=True,
                          export_apply=True, export_yup=True, export_materials="EXPORT")
json.dump(summary, open(os.path.join(OUT, "fracture.json"), "w"))
print("pieces", len(summary), "triangles", total_tris)
