"""Prepare BodyParts3D bone and organ meshes for the Godot gore system.

Runs in Blender (bpy). For each STL:
  * converts BodyParts3D coordinates (mm; x = left, y = posterior, z = superior)
    to Godot (m; x = left, y = up, z = forward/anterior),
  * decimates to a game budget, shades smooth,
then writes one .glb (a node per piece, named by FMA id) and a JSON with each piece's name,
role and the landmarks GoreAnatomy uses to fit groups of bones onto any humanoid rig.

    python bp3d_prepare.py MESH_DIR PARTS_LIST OUT.glb OUT.json

MESH_DIR holds BodyParts3D meshes named by FMA id (.stl or .obj, e.g. the official
isa_BP3D_4.0_obj_99.zip); PARTS_LIST is the id<TAB>English name table that comes with them.
"""
import sys, os, json, math
import numpy as np
import bpy, bmesh
from mathutils import Matrix

STL_DIR, PARTS, OUT_GLB, OUT_JSON = sys.argv[1:5]

names = {}
for line in open(PARTS, encoding="utf-8", errors="ignore"):
    p = line.rstrip("\n").split("\t")
    if len(p) >= 2:
        names[p[0]] = p[1]

# BodyParts3D -> Godot, metres
CONV = Matrix(((0.001, 0, 0, 0), (0, 0, 0.001, 0), (0, -0.001, 0, 0), (0, 0, 0, 1)))

# Triangle budget per piece (bones get more detail where it shows).
def budget(name):
    n = name.lower()
    if any(k in n for k in ("lacrimal", "nasal bone", "palatine")):
        return 500
    if any(k in n for k in ("phalanx", "sesamoid")):
        return 180
    if any(k in n for k in ("metacarpal", "metatarsal", "cuneiform", "cuboid", "navicular", "hyoid")):
        return 300
    if "costal cartilage" in n or "xiphoid" in n:
        return 400
    if "rib" in n or "vertebra" in n:
        return 600
    if any(k in n for k in ("maxilla", "sphenoid", "temporal")):
        return 5000    # thin, intricate bones fall apart if decimated hard
    if any(k in n for k in ("femur", "humerus", "tibia", "hip bone", "scapula", "mandible", "sacrum")):
        return 2400
    if any(k in n for k in ("frontal", "occipital", "parietal", "zygomatic")):
        return 2500
    if any(k in n for k in ("lung", "liver", "heart", "colon", "white matter")):
        return 2500
    return 1000


bpy.ops.wm.read_factory_settings(use_empty=True)
pieces = {}
verts_full = {}
for f in sorted(os.listdir(STL_DIR)):
    if not (f.endswith(".stl") or f.endswith(".obj")):
        continue
    pid = f[:-4]
    name = names.get(pid, pid)
    if any(m in name for m in ("tibialis", "fibularis", "tract", "levator", "subscapularis", "hyoid ", "stylohyoid")):
        continue   # muscles that matched bone keywords
    if f.endswith(".stl"):
        bpy.ops.wm.stl_import(filepath=os.path.join(STL_DIR, f))
    else:
        bpy.ops.wm.obj_import(filepath=os.path.join(STL_DIR, f), forward_axis="Y", up_axis="Z")
    ob = bpy.context.selected_objects[0]
    ob.name = pid
    ob.data.transform(CONV)
    me = ob.data
    v = np.array([vv.co[:] for vv in me.vertices])
    verts_full[pid] = v
    # weld duplicate STL vertices, then decimate
    bm = bmesh.new(); bm.from_mesh(me)
    bmesh.ops.remove_doubles(bm, verts=bm.verts, dist=1e-6)
    bm.to_mesh(me); bm.free()
    tris = len(me.polygons)
    target = budget(name)
    if tris > target:
        mod = ob.modifiers.new("dec", "DECIMATE")
        mod.ratio = target / tris
        bpy.context.view_layer.objects.active = ob
        bpy.ops.object.modifier_apply(modifier=mod.name)
        if len(ob.data.polygons) > target * 1.5:   # non-manifold meshes can need a second pass
            mod = ob.modifiers.new("dec2", "DECIMATE")
            mod.ratio = target / len(ob.data.polygons)
            bpy.ops.object.modifier_apply(modifier=mod.name)
    for p in ob.data.polygons:
        p.use_smooth = True
    pieces[pid] = {"name": name, "tris": len(ob.data.polygons)}

# Mirror in anything that exists on one side only.
def other_side(n):
    return n.replace("left", "@").replace("right", "left").replace("@", "right")
by_name = {v["name"]: k for k, v in pieces.items()}
for pid, info in list(pieces.items()):
    n = info["name"]
    if ("left" in n or "right" in n) and other_side(n) not in by_name:
        src = bpy.data.objects[pid]
        dup = src.copy(); dup.data = src.data.copy()
        bpy.context.collection.objects.link(dup)
        dup.data.transform(Matrix.Scale(-1, 4, (1, 0, 0)))
        dup.data.flip_normals()
        nid = pid + "_mirror"
        dup.name = nid
        pieces[nid] = {"name": other_side(n), "tris": len(dup.data.polygons), "mirrored": True}
        verts_full[nid] = verts_full[pid] * np.array([-1, 1, 1])
        by_name[other_side(n)] = nid

# C1/C2 are missing from this release: stand-ins made from C3 (shifted up one level each).
c3 = by_name.get("third cervical vertebra")
if c3:
    for k, (label, dy, sy) in enumerate((("second cervical vertebra", 0.016, 1.15), ("first cervical vertebra", 0.03, 0.7))):
        src = bpy.data.objects[c3]
        dup = src.copy(); dup.data = src.data.copy()
        bpy.context.collection.objects.link(dup)
        c = verts_full[c3].mean(0)
        dup.data.transform(Matrix.Translation((c[0], c[1] + dy, c[2])) @ Matrix.Diagonal((1.05, sy, 1.0, 1.0)) @ Matrix.Translation((-c[0], -c[1], -c[2])))
        nid = c3 + "_C%d" % (2 - k)
        dup.name = nid
        pieces[nid] = {"name": label, "tris": len(dup.data.polygons), "approximate": True}
        verts_full[nid] = (verts_full[c3] - c) * np.array([1.05, sy, 1.0]) + c + np.array([0, dy, 0])
        by_name[label] = nid

# ------------------------------------------------------------------ landmarks
def V(n):
    return verts_full[by_name[n]] if n in by_name else None

def end_centroid(v, axis, frac, top=True):
    """Centroid of the vertices in the top (or bottom) `frac` of v along `axis`."""
    d = v @ axis
    lo, hi = d.min(), d.max()
    cut = hi - (hi - lo) * frac if top else lo + (hi - lo) * frac
    sel = v[d >= cut] if top else v[d <= cut]
    return sel.mean(0)

def head_center(v, side):
    """Femoral/humeral head: the upper 12% of the bone, its medial half."""
    d = v[:, 1]
    top = v[d >= d.max() - (d.max() - d.min()) * 0.12]
    med = top[(top[:, 0] * side) <= np.median(top[:, 0] * side)]
    return med.mean(0)

def unit(x):
    return x / np.linalg.norm(x)

UP = np.array([0, 1.0, 0]); FWD = np.array([0, 0, 1.0])


def add_ellipsoids(pid, label, centers, radii):
    """A piece made of small ellipsoids (for bones missing from this release)."""
    objs = []
    for c, r in zip(centers, radii):
        bpy.ops.mesh.primitive_uv_sphere_add(segments=10, ring_count=6, radius=1.0)
        o = bpy.context.active_object
        o.data.transform(Matrix.Translation(tuple(c)) @ Matrix.Diagonal((r[0], r[1], r[2], 1.0)))
        for poly in o.data.polygons:
            poly.use_smooth = True
        objs.append(o)
    for o in bpy.context.selected_objects:
        o.select_set(False)
    for o in objs:
        o.select_set(True)
    bpy.context.view_layer.objects.active = objs[0]
    bpy.ops.object.join()
    ob = bpy.context.active_object
    ob.name = pid
    pieces[pid] = {"name": label, "tris": len(ob.data.polygons), "approximate": True}
    verts_full[pid] = np.array([v.co[:] for v in ob.data.vertices])
    by_name[label] = pid
    return pid
groups = {}
landmarks = {}
for sd, side in (("left", 1.0), ("right", -1.0)):
    S = "_l" if side > 0 else "_r"
    hum, rad, uln = V(sd + " humerus"), V(sd + " radius"), V(sd + " ulna")
    fem, tib, fib = V(sd + " femur"), V(sd + " tibia"), V(sd + " fibula")
    shoulder = head_center(hum, side)
    elbow = end_centroid(hum, UP, 0.05, top=False)
    fa = np.vstack([rad, uln])
    wrist = end_centroid(fa, UP, 0.05, top=False)
    hip = head_center(fem, side)
    knee = end_centroid(fem, UP, 0.04, top=False)
    ankle = end_centroid(np.vstack([tib, fib]), UP, 0.05, top=False)
    landmarks["shoulder" + S] = shoulder.tolist(); landmarks["hip" + S] = hip.tolist()
    mc = {i: V("%s %s metacarpal bone" % (sd, o)) for i, o in enumerate(("first", "second", "third", "fourth", "fifth"), 1)}
    knuckles = np.mean([end_centroid(mc[i], UP, 0.1, top=False) for i in (2, 3, 4, 5)], 0)
    thumb_side = unit((mc[1].mean(0) - mc[3].mean(0)) - UP * np.dot(mc[1].mean(0) - mc[3].mean(0), UP))
    palm = unit(side * np.cross(unit(knuckles - wrist), thumb_side))
    # Carpals aren't in this release: two rows of four small bones between the wrist and the
    # metacarpal bases.
    bases = [end_centroid(mc[i], UP, 0.12, top=True) for i in (5, 4, 3, 2)]
    cen, crad = [], []
    for t, sz in ((0.38, (0.0085, 0.0075, 0.0075)), (0.78, (0.008, 0.0085, 0.0075))):
        for b in bases:
            cen.append(wrist + (b - wrist) * t + (b - bases[1]) * 0.15)
            crad.append(sz)
    add_ellipsoids("carpals" + S, sd + " carpal bones", cen, crad)
    mt_heads = np.mean([end_centroid(V("%s %s metatarsal bone" % (sd, o)), FWD, 0.12) for o in ("first", "second", "third", "fourth", "fifth")], 0)
    clav = V(sd + " clavicle")
    clav_med = end_centroid(clav, np.array([side, 0, 0]), 0.1, top=False)
    clav_lat = end_centroid(clav, np.array([side, 0, 0]), 0.1, top=True)

    def G(name, ids, prox, dist, roll, roll_kind, rig):
        groups[name + S] = {"pieces": [by_name[i] for i in ids if i in by_name], "prox": list(map(float, prox)),
                            "dist": list(map(float, dist)), "roll": list(map(float, roll)), "roll_kind": roll_kind,
                            "rig": rig, "side": sd}

    G("clavicle", [sd + " clavicle"], clav_med, clav_lat, FWD, "anterior", "clavicle")
    G("upperarm", [sd + " humerus"], shoulder, elbow, FWD, "anterior", "arm_upper")
    rs = unit((rad.mean(0) - uln.mean(0)) - unit(wrist - elbow) * np.dot(rad.mean(0) - uln.mean(0), unit(wrist - elbow)))
    G("lowerarm", [sd + " radius", sd + " ulna"], elbow, wrist, rs, "thumb", "arm_lower")
    G("hand", ["%s %s metacarpal bone" % (sd, o) for o in ("second", "third", "fourth", "fifth")], wrist, knuckles, palm, "palm", "hand")
    G("carpals", [sd + " carpal bones"], wrist, knuckles, palm, "palm", "hand")
    fingers = {"thumb": ["%s first metacarpal bone" % sd, "proximal phalanx of %s thumb" % sd, "distal phalanx of %s thumb" % sd]}
    for f, fn in (("index", "index finger"), ("middle", "middle finger"), ("ring", "ring finger"), ("pinky", "little finger")):
        fingers[f] = ["%s phalanx of %s %s" % (k, sd, fn) for k in ("proximal", "middle", "distal")]
    for f, chain in fingers.items():
        for k, pname in enumerate(chain):
            v = V(pname)
            if v is None:
                continue
            ax = unit(v[np.argmin(v[:, 1])] - v[np.argmax(v[:, 1])])   # fingers hang down in BodyParts3D
            groups["%s_%d%s" % (f, k + 1, S)] = {"pieces": [by_name[pname]], "prox": end_centroid(v, ax, 0.12, top=False).tolist(),
                "dist": end_centroid(v, ax, 0.12, top=True).tolist(), "roll": palm.tolist(), "roll_kind": "palm",
                "rig": "finger", "finger": f, "index": k + 1, "side": sd}
    G("upperleg", [sd + " femur"], hip, knee, FWD, "anterior", "leg_upper")
    G("lowerleg", [sd + " tibia", sd + " fibula", sd + " patella"], end_centroid(tib, UP, 0.03), ankle, FWD, "anterior", "leg_lower")
    foot_ids = [sd + " talus", sd + " calcaneus", "navicular bone of %s foot" % sd, sd + " cuboid bone", "sesamoid bone of %s foot" % sd] + \
        ["%s %s cuneiform bone" % (sd, k) for k in ("medial", "intermediate", "lateral")] + \
        ["%s %s metatarsal bone" % (sd, o) for o in ("first", "second", "third", "fourth", "fifth")]
    G("foot", foot_ids, ankle, mt_heads, UP, "up", "foot")
    toes = [n for n in by_name if ("toe" in n) and (sd in n)]
    groups["toes" + S] = {"pieces": [by_name[n] for n in toes], "follow": "foot" + S, "rig": "ball", "side": sd}

# Torso, skull and organs are fitted as wholes, then each piece rides the nearest rig bone.
sb = V("body of sternum")
if sb is not None and "manubrium" not in by_name:
    top = end_centroid(sb, UP, 0.1)
    add_ellipsoids("manubrium", "manubrium of sternum", [top + np.array([0, 0.024, -0.006])], [(0.026, 0.024, 0.008)])
torso_bones = [n for n in by_name if ("vertebra" in n or " rib" in n or "sternum" in n or "clavicle" in n or "costal cartilage" in n
               or n in ("sacrum", "left hip bone", "right hip bone", "left scapula", "right scapula", "manubrium", "xiphoid process"))]
landmarks["neck_base"] = end_centroid(V("first thoracic vertebra"), UP, 0.15).tolist()
rib_all = np.vstack([V(n) for n in by_name if " rib" in n])
landmarks["ribcage_min"] = rib_all.min(0).tolist(); landmarks["ribcage_max"] = rib_all.max(0).tolist()
groups["torso"] = {"pieces": [by_name[n] for n in torso_bones], "fit": "torso"}
skull = ["frontal bone", "occipital bone", "sphenoid bone", "left temporal bone", "right temporal bone", "left parietal bone",
         "right parietal bone", "left zygomatic bone", "right zygomatic bone", "left lacrimal bone", "right lacrimal bone",
         "left nasal bone", "right nasal bone", "left maxilla", "right maxilla", "left palatine bone", "right palatine bone", "mandible"]
sk = np.vstack([V(n) for n in skull if V(n) is not None])
cran = np.vstack([V(n) for n in ("frontal bone", "occipital bone", "left parietal bone", "right parietal bone")])
landmarks["skull_min"] = sk.min(0).tolist(); landmarks["skull_max"] = sk.max(0).tolist()
landmarks["cranium_min"] = cran.min(0).tolist(); landmarks["cranium_max"] = cran.max(0).tolist()
groups["skull"] = {"pieces": [by_name[n] for n in skull if n in by_name], "fit": "skull", "rig": "head"}
if "hyoid bone" in by_name:
    groups["hyoid"] = {"pieces": [by_name["hyoid bone"]], "fit": "torso", "rig": "neck"}

ORGANS = {
    "upper lobe of right lung": ("lung_r", "chest"), "lower lobe of right lung": ("lung_r", "chest"), "middle lobe of lung": ("lung_r", "chest"),
    "upper lobe of left lung": ("lung_l", "chest"), "lower lobe of left lung": ("lung_l", "chest"),
    "wall of heart": ("heart", "chest"), "ascending aorta": ("aorta", "chest"), "arch of aorta": ("aorta", "chest"),
    "descending aorta": ("aorta", "chest"), "trachea": ("trachea", "chest"), "esophagus": ("oesophagus", "chest"),
    "liver": ("liver", "abdomen"), "gallbladder": ("gallbladder", "abdomen"), "stomach": ("stomach", "abdomen"),
    "spleen": ("spleen", "abdomen"), "pancreas, nsn": ("pancreas", "abdomen"), "right kidney": ("kidney_r", "abdomen"),
    "left kidney": ("kidney_l", "abdomen"), "colon, nsn": ("colon", "abdomen"), "urinary bladder": ("bladder", "pelvis"),
    "white matter structure of cerebral hemisphere": ("brain", "head"),
}
organs = []
for n, (label, anchor) in ORGANS.items():
    if n in by_name:
        organs.append({"piece": by_name[n], "organ": label, "anchor": anchor})

for pid in pieces:
    pieces[pid]["centroid"] = verts_full[pid].mean(0).tolist()

json.dump({"source": "BodyParts3D 3.0 (The Database Center for Life Science), costal cartilages, manubrium and xiphoid from 4.3 (bp3d_costal.py); converted to metres, Y up, +Z anterior",
           "pieces": pieces, "groups": groups, "landmarks": landmarks, "organs": organs}, open(OUT_JSON, "w"), indent=1)

for ob in bpy.context.scene.objects:
    ob.select_set(True)
bpy.ops.export_scene.gltf(filepath=OUT_GLB, export_format="GLB", use_selection=True, export_apply=True,
                          export_yup=False, export_materials="NONE")
print("pieces", len(pieces), "tris", sum(p["tris"] for p in pieces.values()))
