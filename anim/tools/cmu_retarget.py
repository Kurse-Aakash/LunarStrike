"""Retargets CMU motion-capture clips (BVH, cgspeed conversion) onto the MakeHuman game rig.

For each mapped bone the target's world rotation follows the source's, with the rest poses lined up by
bone direction (so the CMU T-pose and the MakeHuman A-pose both work):

    q_target(t) = q_source(t) * S * q_target_rest,   S = shortest arc from the target bone's rest
                                                      direction to the source bone's rest direction

The pelvis follows the hips, scaled by leg length. Looping clips get a seamlessly matching cycle cut out
and are made to run in place (the forward travel is stored as the clip's speed); one-shots keep their
movement from where they start. Everything is resampled to 30 fps and turned to face +Z.

    python cmu_retarget.py RIG.json CLIPS.json BVH_DIR OUT.json

RIG.json comes from dump_rig.gd. CLIPS.json lists {name, file, loop, start, end (seconds, optional)};
a file starting res:// is in this project instead of BVH_DIR (Kimodo clips, from kimodo_to_bvh.py).
Data: CMU Graphics Lab Motion Capture Database (mocap.cs.cmu.edu), BVH by B. Hahne (cgspeed).
"""
import json
import os
import sys

import numpy as np
from scipy.spatial.transform import Rotation as R, Slerp

RIG, CLIPS, BVH_DIR, OUT = sys.argv[1:5]
ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))   # the project
FPS = 30.0

# target bone -> (source joint, source joint its direction points to)
MAP = {
    "pelvis": ("Hips", "LowerBack"),
    "spine_01": ("LowerBack", "Spine"),
    "spine_02": ("Spine", "Spine1"),
    "spine_03": ("Spine1", "Neck"),
    "neck_01": ("Neck", "Head"),
    "head": ("Head", None),
    "clavicle_l": ("LeftShoulder", "LeftArm"),
    "upperarm_l": ("LeftArm", "LeftForeArm"),
    "lowerarm_l": ("LeftForeArm", "LeftHand"),
    "hand_l": ("LeftHand", "LeftFingerBase"),
    "clavicle_r": ("RightShoulder", "RightArm"),
    "upperarm_r": ("RightArm", "RightForeArm"),
    "lowerarm_r": ("RightForeArm", "RightHand"),
    "hand_r": ("RightHand", "RightFingerBase"),
    "thigh_l": ("LeftUpLeg", "LeftLeg"),
    "calf_l": ("LeftLeg", "LeftFoot"),
    "foot_l": ("LeftFoot", "LeftToeBase"),
    "ball_l": ("LeftToeBase", None),
    "thigh_r": ("RightUpLeg", "RightLeg"),
    "calf_r": ("RightLeg", "RightFoot"),
    "foot_r": ("RightFoot", "RightToeBase"),
    "ball_r": ("RightToeBase", None),
}
# The target bone whose head the direction points at (for the target's rest direction).
TCHILD = {"pelvis": "spine_01", "spine_01": "spine_02", "spine_02": "spine_03", "spine_03": "neck_01",
          "neck_01": "head", "clavicle_l": "upperarm_l", "upperarm_l": "lowerarm_l", "lowerarm_l": "hand_l",
          "clavicle_r": "upperarm_r", "upperarm_r": "lowerarm_r", "lowerarm_r": "hand_r",
          "thigh_l": "calf_l", "calf_l": "foot_l", "foot_l": "ball_l",
          "thigh_r": "calf_r", "calf_r": "foot_r", "foot_r": "ball_r"}


# ----------------------------------------------------------------------------------- BVH

def read_bvh(path):
    toks = open(path).read().split()
    i = 0
    joints = []          # {name, parent, offset, channels, end}
    stack = []
    while toks[i] != "MOTION":
        t = toks[i]
        if t in ("ROOT", "JOINT"):
            joints.append({"name": toks[i + 1], "parent": stack[-1] if stack else -1, "channels": [], "end": None})
            i += 2
        elif t == "End":
            joints.append({"name": joints[stack[-1]]["name"] + "_end", "parent": stack[-1], "channels": [], "end": True})
            i += 2
        elif t == "{":
            stack.append(len(joints) - 1)
            i += 1
        elif t == "}":
            stack.pop()
            i += 1
        elif t == "OFFSET":
            joints[stack[-1]]["offset"] = np.array([float(x) for x in toks[i + 1:i + 4]])
            i += 4
        elif t == "CHANNELS":
            n = int(toks[i + 1])
            joints[stack[-1]]["channels"] = toks[i + 2:i + 2 + n]
            i += 2 + n
        else:
            i += 1
    nframes = int(toks[i + 2])
    ft = float(toks[i + 5])
    data = np.array(toks[i + 6:], dtype=float).reshape(nframes, -1)
    return joints, data, ft


def fk(joints, data):
    """World rotations (scipy Rotation per joint, vectorised over frames) and positions."""
    n = data.shape[0]
    rots, pos = [], []
    col = 0
    for j in joints:
        ch = j["channels"]
        p = np.tile(j["offset"], (n, 1))
        r = R.identity(n)
        if ch:
            vals = data[:, col:col + len(ch)]
            col += len(ch)
            rot_order = ""
            rot_vals = []
            for k, c in enumerate(ch):
                if c.endswith("position"):
                    p[:, "XYZ".index(c[0])] = vals[:, k]
                else:
                    rot_order += c[0]
                    rot_vals.append(vals[:, k])
            if rot_order:
                r = R.from_euler(rot_order, np.stack(rot_vals, 1), degrees=True)
        if j["parent"] < 0:
            rots.append(r)
            pos.append(p)
        else:
            pr = rots[j["parent"]]
            rots.append(pr * r)
            pos.append(pos[j["parent"]] + pr.apply(p))
    return rots, pos


# ----------------------------------------------------------------------------------- rig

rig = json.load(open(RIG))
bones = rig["bones"]
bidx = {b["name"]: i for i, b in enumerate(bones)}
t_grot = [R.from_quat(b["grot"]) for b in bones]
t_gpos = [np.array(b["gpos"]) for b in bones]
t_lrot = [R.from_quat(b["lrot"]) for b in bones]


def unit(v):
    n = np.linalg.norm(v)
    return v / n if n > 1e-9 else v


def arc(a, b):
    """Shortest rotation taking unit vector a to unit vector b."""
    a, b = unit(a), unit(b)
    c = np.cross(a, b)
    d = float(np.dot(a, b))
    if d < -0.9999:
        ax = unit(np.cross(a, [1, 0, 0] if abs(a[0]) < 0.9 else [0, 1, 0]))
        return R.from_rotvec(ax * np.pi)
    return R.from_rotvec(unit(c) * np.arctan2(np.linalg.norm(c), d)) if np.linalg.norm(c) > 1e-9 else R.identity()


def unit_rows(v):
    return v / np.maximum(np.linalg.norm(v, axis=1, keepdims=True), 1e-9)


def target_dir(name):
    if name in TCHILD:
        return unit(t_gpos[bidx[TCHILD[name]]] - t_gpos[bidx[name]])
    return unit(t_grot[bidx[name]].apply([0, 1, 0]))


def source_rest_dirs(joints):
    names = {j["name"]: k for k, j in enumerate(joints)}
    # Rest: all rotations zero, so world directions are the child offsets.
    out = {}
    for tb, (sj, sc) in MAP.items():
        k = names[sj]
        if sc is not None:
            d = joints[names[sc]]["offset"]
        else:
            ends = [j for j in joints if j["parent"] == k]
            d = ends[0]["offset"] if ends else np.array([0, 1.0, 0])
        if np.linalg.norm(d) < 1e-6:   # zero-length joints (LHipJoint etc.): use the next one down
            kids = [j for j in joints if j["parent"] == names[sc]] if sc else []
            d = kids[0]["offset"] if kids else np.array([0, 1.0, 0])
        out[tb] = unit(d)
    return out


# ----------------------------------------------------------------------------------- clips

def resample(rots, pos, ft, n_out):
    """Resample world rotations/positions from 1/ft Hz to FPS."""
    n = len(pos[0])
    t_src = np.arange(n) * ft
    t_out = np.arange(n_out) / FPS
    t_out = np.clip(t_out, 0, t_src[-1])
    r2 = [Slerp(t_src, r)(t_out) for r in rots]
    p2 = [np.stack([np.interp(t_out, t_src, p[:, k]) for k in range(3)], 1) for p in pos]
    return r2, p2


def find_loop(feat, lo, hi, search):
    """Best (start, end) with end - start in [lo, hi] frames, start within `search` frames: the pair of
    frames (and the frames after them) that match most closely."""
    best = (0, lo, 1e18)
    n = len(feat)
    for s in range(*search):
        e = np.arange(s + lo, min(s + hi, n - 1))
        if len(e) == 0:
            continue
        d = np.sum((feat[e] - feat[s]) ** 2, 1) + 0.5 * np.sum((feat[e + 1] - feat[s + 1]) ** 2, 1)
        i = int(np.argmin(d))
        if d[i] < best[2]:
            best = (s, int(e[i]), float(d[i]))
    return best


clips = json.load(open(CLIPS))
out = {"fps": FPS, "bones": list(MAP.keys()), "clips": []}
for c in clips:
    # "res://..." is a file in this project (a Kimodo clip made with kimodo_to_bvh.py); else a CMU file
    src = c["file"]
    path = os.path.join(ROOT, src[6:]) if src.startswith("res://") else f"{BVH_DIR}/{src}"
    joints, data, ft = read_bvh(path)
    # Frame 0 of every take is the T-pose calibration frame (the cgspeed conversion's convention):
    # never use it (one-shots that started at 0 opened with a jump from it).
    a = max(1, int(c.get("start", 0) / ft))
    b = int(c["end"] / ft) if "end" in c else len(data)
    data = data[a:b]
    names = {j["name"]: k for k, j in enumerate(joints)}
    rots, pos = fk(joints, data)
    n_out = int((len(data) - 1) * ft * FPS) + 1
    rots, pos = resample(rots, pos, ft, n_out)
    sdirs = source_rest_dirs(joints)
    # Scale by leg length.
    leg_s = sum(np.linalg.norm(joints[names[k]]["offset"]) for k in ("LeftLeg", "LeftFoot"))
    leg_t = np.linalg.norm(t_gpos[bidx["calf_l"]] - t_gpos[bidx["thigh_l"]]) + \
        np.linalg.norm(t_gpos[bidx["foot_l"]] - t_gpos[bidx["calf_l"]])
    scale = leg_t / leg_s
    hips = names["Hips"]
    offsets = [np.array(j.get("offset", np.zeros(3)), dtype=float) for j in joints]
    if c.get("mirror", False):
        # Left <-> right: reflect across the X = 0 plane and swap the sides' joints.
        refl = []
        for k, j in enumerate(joints):
            nm = j["name"]
            other = nm.replace("Left", "@").replace("Right", "Left").replace("@", "Right")
            other = other.replace("LHip", "@").replace("RHip", "LHip").replace("@", "RHip")
            other = other.replace("LThumb", "@").replace("RThumb", "LThumb").replace("@", "RThumb")
            refl.append(names.get(other, k))
        q_all = [r.as_quat() for r in rots]
        new_r, new_p = [], []
        for k in range(len(joints)):
            src = refl[k]
            q = q_all[src].copy()
            q[:, 1] *= -1
            q[:, 2] *= -1
            p_ = pos[src].copy()
            p_[:, 0] *= -1
            new_r.append(R.from_quat(q))
            new_p.append(p_)
        rots, pos = new_r, new_p
        offsets = [offsets[refl[k]] * np.array([-1.0, 1.0, 1.0]) for k in range(len(joints))]
        # The limbs' rest directions, likewise: the other side's, reflected.
        sw = lambda tb: tb[:-2] + ("_r" if tb.endswith("_l") else "_l") if tb[-2:] in ("_l", "_r") else tb
        sdirs = {tb: sdirs[sw(tb)] * np.array([-1.0, 1.0, 1.0]) for tb in sdirs}
    # Heading (per frame): square to the line through the hip joints (more reliable than the root's
    # own axes, which differ between subjects).
    across = pos[names["LeftUpLeg"]] - pos[names["RightUpLeg"]]
    fwd = np.cross(across, np.array([0.0, 1.0, 0.0]))
    yaw = np.arctan2(fwd[:, 0], fwd[:, 2])
    # Ground: the low points of the body (feet when standing, hands and knees crawling).
    real = [k for k, j in enumerate(joints) if not j["end"]]
    ys = np.stack([pos[k][:, 1] for k in real], 1)
    ground = np.percentile(ys.min(1), 5)

    loop = bool(c.get("loop", False))
    s0, s1 = 0, n_out - 1
    if loop:
        # Pose features: every mapped joint's whole rotation (heading kept, so a loop can't end turned:
        # idle_wait came back 44 deg round, limp_drag's head 52 deg off), and the limb ends, knees,
        # elbows and head relative to the hips in leg lengths.
        feat = []
        for sj, _ in MAP.values():
            feat.append(rots[names[sj]].as_matrix().reshape(-1, 9))
        for k in ("LeftFoot", "RightFoot", "LeftToeBase_end", "RightToeBase_end", "LeftLeg", "RightLeg",
                  "LeftHand", "RightHand", "LeftForeArm", "RightForeArm", "Head", "Head_end"):
            feat.append((pos[names[k]] - pos[hips]) / leg_s)
        feat = np.concatenate(feat, 1)
        lo = int(c.get("min_cycle", 0.8) * FPS)
        hi = int(c.get("max_cycle", 1.6) * FPS)
        margin = int(0.2 * n_out)
        s0, s1, err = find_loop(feat, lo, hi, (margin, max(margin + 1, n_out - lo - 2)))
    frames = list(range(s0, s1 + 1))
    if loop:
        # Close the source loop exactly before mapping it: each joint's local rotation (and the root's
        # height) has whatever difference is left between the last frame and the first spread evenly
        # over the cycle, so the clip meets itself at the wrap; then rebuild the world rotations and
        # positions. (Travel is taken out later, as before.)
        F = np.array(frames)
        u = np.linspace(0.0, 1.0, len(F))[:, None]
        new_r, new_p = [], []
        mapped = {names[sj] for sj, _ in MAP.values()}
        seam, seam_j = 0.0, ""
        for k, j in enumerate(joints):
            p_ = j["parent"]
            loc = rots[k][F] if p_ < 0 else rots[p_][F].inv() * rots[k][F]
            if k in mapped:
                e = float(np.degrees((loc[0] * loc[-1].inv()).magnitude()))
                if e > seam:
                    seam, seam_j = e, j["name"]
            loc = R.from_rotvec(u * (loc[0] * loc[-1].inv()).as_rotvec()) * loc
            if p_ < 0:
                rp = pos[k][F].copy()
                rp[:, 1] += u[:, 0] * (rp[0, 1] - rp[-1, 1])
                new_r.append(loc)
                new_p.append(rp)
            else:
                new_r.append(new_r[p_] * loc)
                new_p.append(new_p[p_] + new_r[p_].apply(np.tile(offsets[k], (len(F), 1))))
        rots, pos = new_r, new_p
        yaw = yaw[F]
        frames = list(range(len(F)))
    # Face +Z over the frames used: the direction of travel if it moves, else the mean heading.
    hx = pos[hips][frames]
    move = hx[-1] - hx[0]
    # (Standing clips set keep_heading_by_hips: an idle's weight-shift drift is no direction, and turned
    # idle_wait 20 deg.)
    if np.hypot(move[0], move[2]) > 0.25 * scale ** -1 and not c.get("keep_heading_by_hips", False):
        mean_yaw = np.arctan2(move[0], move[2])
    else:
        mean_yaw = np.arctan2(np.mean(np.sin(yaw[frames])), np.mean(np.cos(yaw[frames])))
    if c.get("backwards", False):
        mean_yaw += np.pi
    turn = R.from_euler("Y", -mean_yaw)

    # Gait phase: when the left foot is furthest forward (about heel strike), as a time into the clip,
    # so the game can switch between gaits in step.
    phase0 = 0.0
    if loop:
        lf = turn.apply((pos[names["LeftFoot"]] - pos[hips])[frames])
        phase0 = float(np.argmax(lf[:, 2])) / FPS
    # Root (pelvis) path: put the target's hip joints where the source's are (the CMU root sits well
    # above its hip joints; MakeHuman's pelvis bone is level with them).
    hipc = 0.5 * (pos[names["LeftUpLeg"]] + pos[names["RightUpLeg"]])
    hp = turn.apply(hipc[frames])
    hp[:, 1] -= ground
    hp *= scale
    start_xz = hp[0, [0, 2]].copy()
    travel = hp[-1, [0, 2]] - hp[0, [0, 2]]
    dur = (len(frames) - 1) / FPS
    if loop or c.get("in_place", False):
        # Run in place: take out the steady travel, keep the sway (the game moves the character).
        t = np.linspace(0.0, 1.0, len(frames))
        hp[:, 0] -= hp[0, 0] + travel[0] * t
        hp[:, 2] -= hp[0, 2] + travel[1] * t
    else:
        hp[:, 0] -= start_xz[0]
        hp[:, 2] -= start_xz[1]
    hp[:, 1] += 0.009   # the toe joint's height above the floor (the rig's ball bone)

    # Bone rotations.
    world = {}
    for tb, (sj, sc) in MAP.items():
        S = arc(target_dir(tb), sdirs[tb])
        q_s = turn * rots[names[sj]][frames]
        world[tb] = q_s * S * t_grot[bidx[tb]]
    # The back: CMU and MakeHuman split it differently (CMU's joints sit at other heights and its chest
    # is a point), so spine_01 and spine_02 take their directions from the same stretch of CMU's
    # hips-to-chest back, by length along it; the pelvis and the chest follow CMU's hip and chest
    # joints (below).
    def polyline_dirs(src_pts, tgt_rest_pts, tgt_bones, nf=None):
        # src_pts: list of (frames, 3) arrays along the source chain; tgt_rest_pts: rest points along
        # the target chain. Returns {bone: (frames, 3) desired direction}.
        seg = [np.linalg.norm(tgt_rest_pts[k + 1] - tgt_rest_pts[k]) for k in range(len(tgt_rest_pts) - 1)]
        tcum = np.concatenate([[0.0], np.cumsum(seg)]) / max(sum(seg), 1e-9)
        sseg = [np.linalg.norm(src_pts[k + 1] - src_pts[k], axis=1) for k in range(len(src_pts) - 1)]
        nfr = len(src_pts[0])
        scum = np.concatenate([np.zeros((nfr, 1)), np.cumsum(np.stack(sseg, 1), 1)], 1)
        scum /= np.maximum(scum[:, -1:], 1e-9)
        def at(fr):
            out_p = np.zeros((nfr, 3))
            for i in range(nfr):
                k = int(np.clip(np.searchsorted(scum[i], fr, side="right") - 1, 0, len(src_pts) - 2))
                a, b = scum[i, k], scum[i, k + 1]
                u = 0.0 if b - a < 1e-9 else (fr - a) / (b - a)
                out_p[i] = src_pts[k][i] * (1 - u) + src_pts[k + 1][i] * u
            return out_p
        res = {}
        for k, bn in enumerate(tgt_bones):
            d = at(tcum[k + 1]) - at(tcum[k])
            res[bn] = d / np.maximum(np.linalg.norm(d, axis=1, keepdims=True), 1e-9)
        return res

    def P(jn):
        return turn.apply(pos[names[jn]][frames])
    hipmid_s = 0.5 * (P("LeftUpLeg") + P("RightUpLeg"))
    src_back = [hipmid_s, P("Hips"), P("Spine"), P("Spine1"), P("Neck1")]
    tgt_back = [0.5 * (t_gpos[bidx["thigh_l"]] + t_gpos[bidx["thigh_r"]])] + \
        [t_gpos[bidx[b]] for b in ("spine_01", "spine_02", "spine_03", "neck_01")]
    now = polyline_dirs(src_back, tgt_back, ["pelvis", "spine_01", "spine_02", "spine_03"])
    now["neck_01"] = unit_rows(P("Head") - P("Neck1"))
    # The same stretches of the source back in its rest pose: each target bone turns from its own rest
    # direction by however much its stretch of the source back has turned from rest (so the two
    # skeletons' different rest postures don't carry over).
    r0, p0 = fk(joints, np.zeros((1, data.shape[1])))
    def P0(jn):
        # Rest positions; for a mirrored clip, the other side's, reflected (subjects aren't symmetric).
        if c.get("mirror", False):
            o = jn.replace("Left", "@").replace("Right", "Left").replace("@", "Right")
            o = o.replace("LHip", "@").replace("RHip", "LHip").replace("@", "RHip")
            return p0[names[o]] * np.array([-1.0, 1.0, 1.0])
        return p0[names[jn]]
    rest_back = [0.5 * (P0("LeftUpLeg") + P0("RightUpLeg")), P0("Hips"), P0("Spine"), P0("Spine1"), P0("Neck1")]
    rest = polyline_dirs(rest_back, tgt_back, ["pelvis", "spine_01", "spine_02", "spine_03"])
    rest["neck_01"] = unit_rows(P0("Head") - P0("Neck1"))
    # The pelvis turns from rest exactly as CMU's Hips joint does (its hip joints are rigid in that
    # joint's frame, so the hips face and tilt the same way and the legs hang from the right place).
    world["pelvis"] = (turn * rots[names["Hips"]][frames]) * t_grot[bidx["pelvis"]]
    # The chest, lower back and neck: each starts from the matching CMU joint's whole turn from rest (its
    # twist and roll), then the least rotation that lines its direction up with its stretch of CMU's back,
    # as that stretch has turned from rest (the lean). The chest's stretch runs from CMU's chest joint
    # (Spine1, where the shoulders start) to the upper back (Neck1): CMU actors pitch Spine1 forward and
    # straighten again at the Neck joint above it (walk: +5 and -4 deg), and MakeHuman's chest bone spans
    # both, so copying Spine1 alone leaned the chest forward. The neck runs from Neck1 to the skull.
    for bn, sj in (("spine_01", "LowerBack"), ("spine_02", "Spine"), ("spine_03", "Spine1"), ("neck_01", "Neck1")):
        start = turn * rots[names[sj]][frames]
        want = np.stack([arc(rest[bn][0], now[bn][i]).apply(target_dir(bn)) for i in range(len(frames))])
        cur_dir = start.apply(target_dir(bn))
        fix = R.from_rotvec(np.stack([arc(cur_dir[i], want[i]).as_rotvec() for i in range(len(frames))]))
        world[bn] = fix * start * t_grot[bidx[bn]]
    # The bones above, each right on its own, can still leave the back's outline (hips to the base of the
    # neck) a few degrees off in deep bends (the two backs' proportions differ): turn the three spine
    # bones together about the bottom of the spine until the line from the hip joints to the base of the
    # neck leans as CMU's (hip joints to Neck1) does, each from its rest.
    lp = lambda b: np.tile(np.array(bones[bidx[b]]["lpos"]), (len(frames), 1))
    Rp = world["pelvis"]
    up_s = unit_rows(P("Neck1") - hipmid_s)
    up_s0 = unit(P0("Neck1")[0] - 0.5 * (P0("LeftUpLeg")[0] + P0("RightUpLeg")[0]))
    up_t0 = unit(t_gpos[bidx["neck_01"]] - 0.5 * (t_gpos[bidx["thigh_l"]] + t_gpos[bidx["thigh_r"]]))
    want_up = np.stack([arc(up_s0, up_s[i]).apply(up_t0) for i in range(len(frames))])
    for _ in range(3):
        hipm = 0.5 * (Rp.apply(lp("thigh_l")) + Rp.apply(lp("thigh_r")))           # relative to the pelvis head
        b1 = Rp.apply(lp("spine_01"))
        b2 = b1 + world["spine_01"].apply(lp("spine_02"))
        b3 = b2 + world["spine_02"].apply(lp("spine_03"))
        nk = b3 + world["spine_03"].apply(lp("neck_01"))
        # the turn about spine_01's head that brings the outline onto the wanted line (from the hip joints)
        cur = unit_rows(nk - hipm)
        C = R.from_rotvec(np.stack([arc(cur[i], want_up[i]).as_rotvec() for i in range(len(frames))]))
        for bn in ("spine_01", "spine_02", "spine_03"):
            world[bn] = C * world[bn]
    # The head turns from its rest exactly as CMU's does (both rest heads are upright, facing +Z); the
    # shortest-arc alignment used for the limbs tipped it 4.7 deg, CMU's head-top marker being off
    # MakeHuman's head axis.
    # Some subjects' head markers sit tipped: subject 77 (and the 139 takes made with it) never raise
    # the face above 17-34 deg below level in any take, standing included, where every other subject
    # reaches level. head_pitch_fix (degrees, per clip) turns the head up by that calibration error.
    head_fix = R.from_euler("x", -np.radians(c.get("head_pitch_fix", 0.0)))
    world["head"] = (turn * rots[names["Head"]][frames]) * head_fix * t_grot[bidx["head"]]
    # Collarbones, feet and toes have different rest postures in the two skeletons (CMU's shoulder line
    # points 11-23 deg up at rest where MakeHuman's slopes ~9 deg down; a flat foot's ankle-to-toe line
    # slopes 11-21 deg in CMU and 27 deg in MakeHuman). Copying their directions hiked the shoulders and
    # lifted the toes / sank the heels. Instead each turns from its rest exactly as the CMU joint does
    # (both rest poses stand upright facing +Z, feet flat; a planted CMU foot sits at its rest slope).
    # The collarbones ride MakeHuman's chest bone (which leans with the back's outline, not CMU's raw
    # chest joint), swung from rest as the source's shoulder line swings relative to its chest (CMU's
    # hardly do). Only the swing: a twist about the collarbone (Kimodo's shoulders have some) moves
    # nothing, and copied onto a bone with another rest direction it would tip the shoulder.
    chest_t = world["spine_03"] * t_grot[bidx["spine_03"]].inv()
    chest_s = turn * rots[names["Spine1"]][frames]
    for side, sd in (("l", "Left"), ("r", "Right")):
        sh = turn * rots[names[sd + "Shoulder"]][frames]
        d0 = unit(offsets[names[sd + "Arm"]])                  # the shoulder line at rest
        d = (chest_s.inv() * sh).apply(d0)                      # ... now, in the chest's frame
        cr = np.cross(np.tile(d0, (len(d), 1)), d)
        ang = np.arctan2(np.linalg.norm(cr, axis=1), d @ d0)
        swing = R.from_rotvec(unit_rows(cr) * ang[:, None])
        world["clavicle_" + side] = chest_t * swing * t_grot[bidx["clavicle_" + side]]
        for tb, sj in (("foot_", "Foot"), ("ball_", "ToeBase")):
            world[tb + side] = (turn * rots[names[sd + sj]][frames]) * t_grot[bidx[tb + side]]

    # Local (pose) rotations: relative to the parent's animated world rotation (or rest chain).
    def world_of(i, f_world):
        name = bones[i]["name"]
        if name in f_world:
            return f_world[name]
        p = bones[i]["parent"]
        if p < 0:
            return R.from_quat(np.tile(bones[i]["grot"], (len(frames), 1)))
        return world_of(p, f_world) * t_lrot[i]

    # The pelvis bone's head relative to the hip joints' midpoint, carried by the pelvis rotation.
    hipmid_t = 0.5 * (t_gpos[bidx["thigh_l"]] + t_gpos[bidx["thigh_r"]])
    off_rest = t_gpos[bidx["pelvis"]] - hipmid_t
    hp = hp + (world["pelvis"] * t_grot[bidx["pelvis"]].inv()).apply(off_rest)

    # Feet on the floor. MakeHuman's ankle sits higher above the sole than CMU's, and subjects' legs
    # aren't symmetric, so scaling the hips alone leaves planted feet 1-4 cm in (or over) the floor.
    # 1) Lift or lower the whole clip so planted feet sit on the floor on average; 2) on frames where
    # the CMU foot is planted, bend the knee (two-bone IK, keeping the knee's bend plane) so that foot
    # meets the floor exactly. The feet keep their own (rest-relative) orientation.
    def gpos_of(i, cache):
        if i in cache:
            return cache[i]
        name = bones[i]["name"]
        p = bones[i]["parent"]
        if name == "pelvis":
            v = hp.copy()
        elif p < 0:
            v = np.tile(t_gpos[i], (len(frames), 1))
        else:
            v = gpos_of(p, cache) + world_of(p, world).apply(np.tile(np.array(bones[i]["lpos"]), (len(frames), 1)))
        cache[i] = v
        return v

    def contact(side, cache):
        # Lowest of the heel (on the floor under the ankle at rest, 5 cm back) and the ball of the foot.
        fb = bidx["foot_" + side]
        heel0 = t_gpos[fb] * np.array([1.0, 0.0, 1.0]) + np.array([0.0, 0.0, -0.05])
        heel = gpos_of(fb, cache) + world["foot_" + side].apply(t_grot[fb].inv().apply(heel0 - t_gpos[fb]))
        ball = gpos_of(bidx["ball_" + side], cache)
        return np.minimum(heel[:, 1], ball[:, 1] - t_gpos[bidx["ball_" + side]][1])

    if c.get("air", False):
        # Airborne clips: the lower sole held at the floor each frame (the game lifts the character by
        # physics, so the actor's own jump height must not add to it).
        cache = {}
        hp[:, 1] -= np.minimum(contact("l", cache), contact("r", cache))
    if c.get("foot_ik", True):
        weight = {}
        for side, sd in (("l", "Left"), ("r", "Right")):
            an = (P(sd + "Foot") - [0, ground, 0]) * scale
            toe = (P(sd + "ToeBase") - [0, ground, 0]) * scale
            speed = np.r_[0.0, np.linalg.norm(np.diff(an[:, [0, 2]], axis=0), axis=1) * FPS]
            lift = np.minimum(an[:, 1] - np.percentile(an[:, 1], 5), toe[:, 1] - np.percentile(toe[:, 1], 5))
            w = np.clip(1.0 - (lift - 0.01) / 0.04, 0, 1) * np.clip(1.0 - (speed - 0.25) / 0.5, 0, 1)
            k = np.ones(5) / 5.0
            weight[side] = np.clip(np.convolve(np.pad(w, 2, mode="edge"), k, mode="valid"), 0, 1)
        cache = {}
        ct = {sd: contact(sd, cache) for sd in ("l", "r")}
        wsum = weight["l"].sum() + weight["r"].sum()
        if wsum > 1.0:
            vals = np.concatenate([ct["l"], ct["r"]])
            ws = np.concatenate([weight["l"], weight["r"]])
            order = np.argsort(vals)
            cum = np.cumsum(ws[order])
            hp[:, 1] -= vals[order][np.searchsorted(cum, 0.5 * cum[-1])]   # weighted median
        cache = {}
        for side in ("l", "r"):
            th, ca, fo = bidx["thigh_" + side], bidx["calf_" + side], bidx["foot_" + side]
            H, K, A = gpos_of(th, cache), gpos_of(ca, cache), gpos_of(fo, cache)
            # The correction is a smooth curve: measured on planted frames, carried linearly through each
            # swing (around the wrap, for loops), so it never switches on or off in a frame.
            ct_now = contact(side, cache)
            idx = np.where(weight[side] > 0.5)[0]
            if len(idx) == 0:
                continue
            nfr = len(frames)
            if loop:
                xs = np.concatenate([idx - (nfr - 1), idx, idx + (nfr - 1)])
                ys = np.tile(-ct_now[idx], 3)
            else:
                xs, ys = idx, -ct_now[idx]
            dy = np.interp(np.arange(nfr), xs, ys)
            A2 = A + np.outer(dy, [0.0, 1.0, 0.0])
            l1 = np.linalg.norm(K - H, axis=1)
            l2 = np.linalg.norm(A - K, axis=1)
            d = np.clip(np.linalg.norm(A2 - H, axis=1), np.abs(l1 - l2) + 1e-4, l1 + l2 - 1e-4)
            u = unit_rows(A2 - H)
            # Which way the knee points: its present bend, steadied by the foot's forward direction (a
            # nearly straight leg's bend direction is noise, and flipped the knee 20 deg in a frame).
            fwd = unit_rows(gpos_of(bidx["ball_" + side], cache) - A)
            perp = lambda v: v - (v * u).sum(1, keepdims=True) * u
            bend = perp(K - H)
            straight = np.clip(1.0 - np.linalg.norm(bend, axis=1) / (0.1 * l1), 0, 1)[:, None]   # under ~6 deg
            pole = unit_rows(bend + straight * 0.05 * l1[:, None] * unit_rows(perp(fwd)))
            along = (l1 ** 2 - l2 ** 2 + d ** 2) / (2 * d)
            up_ = np.sqrt(np.maximum(l1 ** 2 - along ** 2, 0))
            K2 = H + u * along[:, None] + pole * up_[:, None]
            A2 = H + u * d[:, None]
            f1 = R.from_rotvec(np.stack([arc(K[i] - H[i], K2[i] - H[i]).as_rotvec() for i in range(nfr)]))
            f2 = R.from_rotvec(np.stack([arc(A[i] - K[i], A2[i] - K2[i]).as_rotvec() for i in range(nfr)]))
            world["thigh_" + side] = f1 * world["thigh_" + side]
            world["calf_" + side] = f2 * world["calf_" + side]
            cache = {}

    cache = {}
    def W(i):
        if i not in cache:
            cache[i] = world_of(i, world)
        return cache[i]
    tracks = {}
    for tb in MAP:
        i = bidx[tb]
        p = bones[i]["parent"]
        local = W(p).inv() * world[tb] if p >= 0 else world[tb]
        q = local.as_quat()
        # Keep consecutive quaternions in the same hemisphere (smooth interpolation).
        for f in range(1, len(q)):
            if np.dot(q[f], q[f - 1]) < 0:
                q[f] = -q[f]
        tracks[tb] = q
    # The toes: CMU's toe markers sit on a tiny segment and twitch frame to frame (up to 10 deg standing
    # still). A light smoothing (gaussian, sigma 1 frame, wrapping round loops) takes out single-frame
    # twitches and keeps the push-off, which spans 5-8 frames.
    from scipy.ndimage import gaussian_filter1d
    for tb in ("ball_l", "ball_r"):
        Lr = R.from_quat(tracks[tb])
        ref = Lr[0]
        rv = (ref.inv() * Lr).as_rotvec()
        if loop:   # the last frame repeats the first: filter the cycle without it, then repeat again
            rv[:-1] = gaussian_filter1d(rv[:-1], 1.0, axis=0, mode="wrap")
            rv[-1] = rv[0]
        else:
            rv = gaussian_filter1d(rv, 1.0, axis=0, mode="nearest")
        q = (ref * R.from_rotvec(rv)).as_quat()
        for f in range(1, len(q)):
            if np.dot(q[f], q[f - 1]) < 0:
                q[f] = -q[f]
        tracks[tb] = q
    tracks = {tb: np.round(q, 5).tolist() for tb, q in tracks.items()}
    # Pelvis position is relative to its parent (Root, rotated -90° about X in this rig).
    root_i = bones[bidx["pelvis"]]["parent"]
    root_g = R.from_quat(bones[root_i]["grot"])
    root_p = np.array(bones[root_i]["gpos"])
    pelvis_local = root_g.inv().apply(hp - root_p)
    if os.environ.get("AUDIT_DIR"):
        # Source joints as used (turned, scaled, on the ground) for anim/tools/audit_retarget.py.
        np.savez(os.path.join(os.environ["AUDIT_DIR"], c["name"] + ".npz"),
                 names=np.array([j["name"] for j in joints]),
                 pos=np.stack([(turn.apply(pos[k][frames]) - [0, ground, 0]) * scale for k in range(len(joints))], 1),
                 rest=np.stack([p0[k][0] for k in range(len(joints))], 0) * scale,
                 rot=np.stack([(turn * rots[k][frames]).as_quat() for k in range(len(joints))], 1))
    out["clips"].append({"name": c["name"], "loop": loop, "length": dur, "source": c["file"], "phase0": phase0,
                         "speed": float(np.linalg.norm(travel) / dur) if dur > 0 else 0.0,
                         "pelvis": np.round(pelvis_local, 5).tolist(), "rot": tracks})
    pf = (world["pelvis"] * t_grot[bidx["pelvis"]].inv()).apply([0, 0, 1])
    facing = np.degrees(np.arctan2(np.mean(pf[:, 0]), np.mean(pf[:, 2])))
    print("%-18s %-14s %5.2f s %-12s speed %.2f m/s, facing %+4.0f deg%s" % (c["name"], c["file"], dur,
          "loop %d-%d" % (s0, s1) if loop else "", np.linalg.norm(travel) / max(dur, 1e-6), facing,
          ", seam closed %.1f deg (%s)" % (seam, seam_j) if loop else ""))

json.dump(out, open(OUT, "w"))
