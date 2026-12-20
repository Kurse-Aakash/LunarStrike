"""Converts a Kimodo motion (SOMA skeleton, 30 or 77 joints) into a BVH with CMU's joint names, so that it
goes through the same retarget, audit and library build as the CMU mocap (cmu_retarget.py and the rest).

    python anim/tools/kimodo_to_bvh.py MOTION.npz OUT.bvh [--sample N]

MOTION.npz is Kimodo's output: posed_joints [T, J, 3] (metres, Y up, facing +Z) and global_rot_mats
[T, J, 3, 3] (world rotations from the SOMA rest T-pose), optionally with a leading batch axis
(--sample picks one; default 0). kimodo_generate.py writes these; so does Kimodo's own demo.

The SOMA joints map onto CMU's: Hips, LowerBack (Spine1), Spine (Spine2), Spine1 (Chest), Neck (Neck1),
Neck1 (Neck2), Head; the shoulders, arms and hands keep their names, the middle fingertip standing in
for LeftFingerBase and the thumb tip for LThumb; legs: LeftUpLeg (hip), LeftLeg (knee), LeftFoot,
LeftToeBase. The rest offsets are recovered from the motion itself (each joint's offset in its parent's
frame, the same on every frame), so no skeleton file is needed. Frame 0 is the rest T-pose (the CMU
files' convention: the retarget skips it). Units are CMU's (about 5.6 cm), so the files look like theirs.
"""
import argparse

import numpy as np
from scipy.spatial.transform import Rotation as R

UNIT = 0.05644          # metres per CMU BVH unit (cgspeed conversion)

SOMA30 = ["Hips", "Spine1", "Spine2", "Chest", "Neck1", "Neck2", "Head", "Jaw", "LeftEye", "RightEye",
          "LeftShoulder", "LeftArm", "LeftForeArm", "LeftHand", "LeftHandThumbEnd", "LeftHandMiddleEnd",
          "RightShoulder", "RightArm", "RightForeArm", "RightHand", "RightHandThumbEnd", "RightHandMiddleEnd",
          "LeftLeg", "LeftShin", "LeftFoot", "LeftToeBase", "RightLeg", "RightShin", "RightFoot", "RightToeBase"]


def _soma77():
    names = ["Hips", "Spine1", "Spine2", "Chest", "Neck1", "Neck2", "Head", "HeadEnd", "Jaw", "LeftEye",
             "RightEye"]
    for s in ("Left", "Right"):
        names += [s + "Shoulder", s + "Arm", s + "ForeArm", s + "Hand"]
        names += [s + "HandThumb%d" % k for k in (1, 2, 3)] + [s + "HandThumbEnd"]
        for f in ("Index", "Middle", "Ring", "Pinky"):
            names += [s + "Hand%s%d" % (f, k) for k in (1, 2, 3, 4)] + [s + "Hand%sEnd" % f]
    for s in ("Left", "Right"):
        names += [s + "Leg", s + "Shin", s + "Foot", s + "ToeBase", s + "ToeEnd"]
    return names


SOMA77 = _soma77()
assert len(SOMA77) == 77

# CMU name -> (SOMA joint, CMU parent); in hierarchy order. End sites are added after.
CMU = [("Hips", "Hips", None),
       ("LowerBack", "Spine1", "Hips"), ("Spine", "Spine2", "LowerBack"), ("Spine1", "Chest", "Spine"),
       ("Neck", "Neck1", "Spine1"), ("Neck1", "Neck2", "Neck"), ("Head", "Head", "Neck1")]
for s, c in (("Left", "L"), ("Right", "R")):
    CMU += [(s + "Shoulder", s + "Shoulder", "Spine1"), (s + "Arm", s + "Arm", s + "Shoulder"),
            (s + "ForeArm", s + "ForeArm", s + "Arm"), (s + "Hand", s + "Hand", s + "ForeArm"),
            (s + "FingerBase", s + "HandMiddleEnd", s + "Hand"), (c + "Thumb", s + "HandThumbEnd", s + "Hand")]
for s in ("Left", "Right"):
    CMU += [(s + "UpLeg", s + "Leg", "Hips"), (s + "Leg", s + "Shin", s + "UpLeg"),
            (s + "Foot", s + "Foot", s + "Leg"), (s + "ToeBase", s + "ToeBase", s + "Foot")]


def convert(npz_path, out_path, sample=0):
    d = np.load(npz_path)
    P = np.asarray(d["posed_joints"], dtype=float)
    G = np.asarray(d["global_rot_mats"], dtype=float)
    if P.ndim == 4:
        P, G = P[sample], G[sample]
    names = {30: SOMA30, 77: SOMA77}.get(P.shape[1])
    if names is None:
        raise SystemExit("expected the 30- or 77-joint SOMA skeleton, got %d joints" % P.shape[1])
    ix = {n: k for k, n in enumerate(names)}
    T = len(P)
    cmu_ix = {c: k for k, (c, _, _) in enumerate(CMU)}
    # rest offsets (metres), in the parent's frame, from the motion: the same on every frame
    offsets, worst = [], 0.0
    for c, s, parent in CMU:
        if parent is None:
            offsets.append(np.zeros(3))
            continue
        sp = CMU[cmu_ix[parent]][1]
        o = np.einsum("tji,tj->ti", G[:, ix[sp]], P[:, ix[s]] - P[:, ix[sp]])
        worst = max(worst, float(o.std(0).max()))
        offsets.append(o.mean(0))
    if worst > 0.005:
        raise SystemExit("the rotations don't fit the joint positions (offsets vary by %.3f m)" % worst)
    # end sites (rest, in the joint's frame): the head's top, the toe tips
    ends = {"Head": np.array([0.0, 0.18, 0.0])}
    for s in ("Left", "Right"):
        if s + "ToeEnd" in ix:
            ends[s + "ToeBase"] = np.einsum("tji,tj->ti", G[:, ix[s + "ToeBase"]],
                                            P[:, ix[s + "ToeEnd"]] - P[:, ix[s + "ToeBase"]]).mean(0)
        else:
            foot_to_toe = offsets[cmu_ix[s + "ToeBase"]]
            ends[s + "ToeBase"] = foot_to_toe / np.linalg.norm(foot_to_toe) * 0.06
    for s in ("Left", "Right"):
        ends[s + "FingerBase"] = offsets[cmu_ix[s + "FingerBase"]] * 0.3
        ends[("L" if s == "Left" else "R") + "Thumb"] = offsets[cmu_ix[("L" if s == "Left" else "R") + "Thumb"]] * 0.3

    # the hierarchy
    kids = {c: [] for c, _, _ in CMU}
    for c, _, parent in CMU:
        if parent:
            kids[parent].append(c)
    lines = ["HIERARCHY"]

    def emit(c, depth):
        tab = "\t" * depth
        o = offsets[cmu_ix[c]] / UNIT
        lines.append(tab + ("ROOT " if depth == 0 else "JOINT ") + c)
        lines.append(tab + "{")
        lines.append(tab + "\tOFFSET %.5f %.5f %.5f" % tuple(o))
        lines.append(tab + ("\tCHANNELS 6 Xposition Yposition Zposition Zrotation Yrotation Xrotation"
                            if depth == 0 else "\tCHANNELS 3 Zrotation Yrotation Xrotation"))
        for k in kids[c]:
            emit(k, depth + 1)
        if not kids[c]:
            e = ends.get(c, np.zeros(3)) / UNIT
            lines.extend([tab + "\tEnd Site", tab + "\t{", tab + "\t\tOFFSET %.5f %.5f %.5f" % tuple(e), tab + "\t}"])
        lines.append(tab + "}")

    emit("Hips", 0)
    # the motion: local rotations (ZYX, degrees); frame 0 the rest pose where the take starts
    eul = {}
    for c, s, parent in CMU:
        g = R.from_matrix(G[:, ix[s]])
        loc = g if parent is None else R.from_matrix(G[:, ix[CMU[cmu_ix[parent]][1]]]).inv() * g
        eul[c] = loc.as_euler("ZYX", degrees=True)
    order = []

    def walk(c):
        order.append(c)
        for k in kids[c]:
            walk(k)

    walk("Hips")
    lines += ["MOTION", "Frames: %d" % (T + 1), "Frame Time: %.6f" % (1.0 / 30.0)]
    root0 = P[0, ix["Hips"]] / UNIT
    lines.append(" ".join("%.5f" % v for v in list(root0) + [0.0] * (3 * len(order))))
    for t in range(T):
        row = list(P[t, ix["Hips"]] / UNIT)
        for c in order:
            row += list(eul[c][t])
        lines.append(" ".join("%.5f" % v for v in row))
    open(out_path, "w").write("\n".join(lines) + "\n")
    return T


if __name__ == "__main__":
    ap = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    ap.add_argument("npz")
    ap.add_argument("out")
    ap.add_argument("--sample", type=int, default=0)
    a = ap.parse_args()
    n = convert(a.npz, a.out, a.sample)
    print("wrote %s: %d frames (%.2f s) + the rest pose" % (a.out, n, n / 30.0))
