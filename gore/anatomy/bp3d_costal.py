"""Adds the costal cartilages, the manubrium and the xiphoid process to a BodyParts3D 3.0 mesh folder.

BodyParts3D 3.0 has no costal cartilages (so the ribs end short of the sternum) and no manubrium or
xiphoid. They exist in BodyParts3D 4.3, whose body is posed a little differently, so they can't be
copied over as they are. This script:
  * rigidly aligns each 4.3 rib and the 4.3 body of sternum onto their 3.0 counterparts (ICP);
  * moves each cartilage vertex by a blend of the transforms of the bones it lies nearest to (its rib
    at the lateral end, the sternum or the cartilage above at the medial end), so every cartilage
    meets its 3.0 rib and the 3.0 sternum;
  * moves the manubrium and xiphoid with the sternum;
and writes them as OBJ files named by FMA id into the 3.0 folder, plus their names to the parts list.

    python bp3d_costal.py BP43_DIR BP30_STL_DIR PARTS_LIST
"""
import os
import re
import struct
import sys

import numpy as np
from scipy.spatial import cKDTree

BP43, BP30, PARTS = sys.argv[1:4]
ORD = ["first", "second", "third", "fourth", "fifth", "sixth", "seventh", "eighth", "ninth", "tenth", "eleventh", "twelfth"]


def read_obj(p):
    v, f = [], []
    for line in open(p, errors="ignore"):
        if line.startswith("v "):
            v.append([float(x) for x in line.split()[1:4]])
        elif line.startswith("f "):
            idx = [int(t.split("/")[0]) for t in line.split()[1:]]
            for k in range(1, len(idx) - 1):
                f.append([idx[0] - 1, idx[k] - 1, idx[k + 1] - 1])
    return np.array(v), np.array(f, dtype=int)


def read_stl(p):
    d = open(p, "rb").read()
    n = struct.unpack("<I", d[80:84])[0]
    if 84 + n * 50 == len(d):
        a = np.frombuffer(d[84:84 + n * 50], dtype=np.dtype([("n", "<3f4"), ("v", "<9f4"), ("a", "<u2")]))
        return a["v"].reshape(-1, 3).astype(float)
    return np.array([[float(x) for x in l.split()[1:4]] for l in d.decode(errors="ignore").splitlines() if l.strip().startswith("vertex")])


def icp(src, dst, iters=60):
    """Rigid transform (R, t) taking point set src onto dst."""
    tree = cKDTree(dst)
    R = np.eye(3)
    t = dst.mean(0) - src.mean(0)
    for _ in range(iters):
        cur = src @ R.T + t
        _, i = tree.query(cur)
        m = dst[i]
        cs, cm = cur.mean(0), m.mean(0)
        U, _, Vt = np.linalg.svd((cur - cs).T @ (m - cm))
        D = np.diag([1, 1, np.sign(np.linalg.det(Vt.T @ U.T))])
        dR = Vt.T @ D @ U.T
        R = dR @ R
        t = dR @ (t - cs) + cm
    d, _ = tree.query(src @ R.T + t)
    return R, t, float(np.sqrt((d ** 2).mean()))


def files43(pattern):
    return sorted(f for f in os.listdir(BP43) if re.search(pattern, f) and f.startswith("FJ3"))


names30 = {}
for line in open(PARTS, encoding="utf-8", errors="ignore"):
    p = line.rstrip("\n").split("\t")
    if len(p) >= 2:
        names30[p[1].lower()] = p[0]

# Anchor bones: 3.0 and 4.3 versions, and the rigid transform between them.
anchors = {}
for side in ("left", "right"):
    for k, o in enumerate(ORD):
        nm = "%s %s rib" % (side, o)
        f43 = files43(r"_%s %s rib\.obj$" % (side.capitalize(), o))
        fid = names30.get(nm)
        if not f43 or not fid or not os.path.exists(os.path.join(BP30, fid + ".stl")):
            continue
        v43, _ = read_obj(os.path.join(BP43, f43[0]))
        v30 = read_stl(os.path.join(BP30, fid + ".stl"))
        R, t, err = icp(v43, v30)
        anchors[nm] = (v43, R, t)
        print("%-22s ICP rms %.2f mm" % (nm, err))
sv43, _ = read_obj(os.path.join(BP43, files43(r"_Body of sternum\.obj$")[0]))
sv30 = read_stl(os.path.join(BP30, names30["body of sternum"] + ".stl"))
Rs, ts, err = icp(sv43, sv30)
print("%-22s ICP rms %.2f mm" % ("body of sternum", err))
man43, man_f = read_obj(os.path.join(BP43, files43(r"_Manubrium\.obj$")[0]))
xip43, xip_f = read_obj(os.path.join(BP43, files43(r"_Xiphoid process\.obj$")[0]))
anchors["sternum"] = (np.vstack([sv43, man43, xip43]), Rs, ts)
trees = {k: cKDTree(v) for k, (v, _, _) in anchors.items()}

out_names = []


def write_obj(fid, name, v, f):
    with open(os.path.join(BP30, fid + ".obj"), "w") as fh:
        fh.write("# %s: BodyParts3D 4.3 (DBCLS), aligned onto BodyParts3D 3.0 by bp3d_costal.py\n" % name)
        for p in v:
            fh.write("v %.4f %.4f %.4f\n" % tuple(p))
        for t in f:
            fh.write("f %d %d %d\n" % (t[0] + 1, t[1] + 1, t[2] + 1))
    out_names.append((fid, name))


def apply(R, t, v):
    return v @ R.T + t


write_obj("FMA7486", "manubrium", apply(Rs, ts, man43), man_f)
write_obj("FMA7488", "xiphoid process", apply(Rs, ts, xip43), xip_f)

# Cartilages: each vertex follows the nearest anchors (inverse-distance blend of rigid transforms).
for side in ("left", "right"):
    for k, o in enumerate(ORD[:10]):
        f43 = files43(r"_%s %s costal cartilage\.obj$" % (side.capitalize(), o))
        if not f43:
            print("missing", side, o, "costal cartilage")
            continue
        m = re.search(r"_FMA(\d+)_", f43[0])
        fid = "FMA" + m.group(1)
        v, f = read_obj(os.path.join(BP43, f43[0]))
        # Bones this cartilage can touch: its rib, the one above / below, the sternum.
        cand = ["%s %s rib" % (side, ORD[j]) for j in (k - 1, k, k + 1) if 0 <= j < 12] + ["sternum"]
        cand = [c for c in cand if c in anchors]
        D = np.stack([trees[c].query(v)[0] for c in cand], 1)          # (n, bones)
        W = 1.0 / (D + 1.0) ** 4
        W /= W.sum(1, keepdims=True)
        out = np.zeros_like(v)
        for j, c in enumerate(cand):
            _, R, t = anchors[c]
            out += W[:, j:j + 1] * apply(R, t, v)
        write_obj(fid, "%s %s costal cartilage" % (side, o), out, f)
        # How well it meets its rib and the sternum afterwards.
        rib = "%s %s rib" % (side, o)
        if rib in anchors:
            rv = apply(anchors[rib][1], anchors[rib][2], anchors[rib][0])
            g_rib = cKDTree(rv).query(out)[0].min()
            g_st = cKDTree(np.vstack([sv30, apply(Rs, ts, man43), apply(Rs, ts, xip43)])).query(out)[0].min()
            print("%-30s gap to rib %.1f mm, to sternum %.1f mm" % (name if False else side + " " + o + " cartilage", g_rib, g_st))

with open(PARTS, "a", encoding="utf-8") as fh:
    for fid, name in out_names:
        if name not in names30:
            fh.write("%s\t%s\n" % (fid, name))
print("wrote", len(out_names), "pieces")
