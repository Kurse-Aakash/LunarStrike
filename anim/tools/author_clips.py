"""Hand-authored clips that CMU has no capture of, added to the retargeted clip file:

    python anim/tools/author_clips.py rig.json clips.json      (after cmu_retarget.py, before build_library.gd)

  slide        a sprint slide: leaning back, lead (left) leg out in front on its heel, the other folded
               under with its knee and shin on the floor; held (the game slides the character along).
  prone_crawl  a belly crawl, built on the captured prone pose: the knees drawn up and out in turn (frog
               legs), the opposite arm reaching, the hips rolling a little; loops seamlessly.

Poses are set as world directions of bones (skeleton space: Y up, the character facing +Z, its left at
+X); each bone turns from its rest by the least rotation that gives that direction, its children
following, and the clip is written as the same local tracks as the retarget's.
"""
import json
import sys

import numpy as np
from scipy.spatial.transform import Rotation as R

RIG, CLIPS = sys.argv[1:3]
FPS = 30.0
rig = json.load(open(RIG))
bones = rig["bones"]
bidx = {b["name"]: i for i, b in enumerate(bones)}
t_grot = [R.from_quat(b["grot"]) for b in bones]
t_gpos = np.array([b["gpos"] for b in bones])
t_lrot = [R.from_quat(b["lrot"]) for b in bones]
lpos = np.array([b["lpos"] for b in bones])
out = json.load(open(CLIPS))
MAPPED = out["bones"]          # the bones the clips have tracks for


def unit(v):
    v = np.asarray(v, dtype=float)
    return v / np.linalg.norm(v)


def arc(a, b):
    a, b = unit(a), unit(b)
    c = np.cross(a, b)
    s = np.linalg.norm(c)
    if s < 1e-9:
        return R.identity() if np.dot(a, b) > 0 else R.from_rotvec(unit(np.cross(a, [1, 0, 0]) if abs(a[0]) < 0.9 else np.cross(a, [0, 1, 0])) * np.pi)
    return R.from_rotvec(c / s * np.arctan2(s, np.dot(a, b)))


CHILD = {"pelvis": "spine_01", "spine_01": "spine_02", "spine_02": "spine_03", "spine_03": "neck_01",
         "neck_01": "head", "clavicle_l": "upperarm_l", "upperarm_l": "lowerarm_l", "lowerarm_l": "hand_l",
         "clavicle_r": "upperarm_r", "upperarm_r": "lowerarm_r", "lowerarm_r": "hand_r",
         "thigh_l": "calf_l", "calf_l": "foot_l", "foot_l": "ball_l",
         "thigh_r": "calf_r", "calf_r": "foot_r", "foot_r": "ball_r"}


def rest_dir(b):
    return unit(t_gpos[bidx[CHILD[b]]] - t_gpos[bidx[b]])


def world_from_locals(loc):
    """Global rotations and positions of every bone, from local rotations {bone: R} (rest elsewhere) and
    the pelvis's local position (loc['@pelvis'])."""
    gr, gp = [None] * len(bones), [None] * len(bones)
    for i, b in enumerate(bones):
        lr = loc.get(b["name"], t_lrot[i])
        lp_ = loc["@pelvis"] if b["name"] == "pelvis" else lpos[i]
        p = b["parent"]
        if p < 0:
            gr[i], gp[i] = lr, np.asarray(lp_, dtype=float)
        else:
            gr[i] = gr[p] * lr
            gp[i] = gp[p] + gr[p].apply(lp_)
    return gr, gp


def locals_from_world(world, pelvis_world_pos):
    """Local rotations for the mapped bones from their world rotations (others at rest)."""
    gr = [None] * len(bones)
    loc = {}
    for i, b in enumerate(bones):
        p = b["parent"]
        if b["name"] in world:
            gr[i] = world[b["name"]]
            loc[b["name"]] = gr[i] if p < 0 else gr[p].inv() * gr[i]
        else:
            gr[i] = t_lrot[i] if p < 0 else gr[p] * t_lrot[i]
    root = bones[bidx["pelvis"]]["parent"]
    loc["@pelvis"] = gr[root].inv().apply(np.asarray(pelvis_world_pos) - t_gpos[root])
    return loc


def clip_from_frames(name, frames_loc, loop, speed=0.0):
    rot = {}
    for b in MAPPED:
        q = np.array([fl[b].as_quat() for fl in frames_loc])
        for f in range(1, len(q)):
            if np.dot(q[f], q[f - 1]) < 0:
                q[f] = -q[f]
        rot[b] = np.round(q, 5).tolist()
    return {"name": name, "loop": loop, "length": (len(frames_loc) - 1) / FPS, "source": "authored",
            "phase0": 0.0, "speed": speed, "authored": True,
            "pelvis": np.round(np.array([fl["@pelvis"] for fl in frames_loc]), 5).tolist(), "rot": rot}


# ------------------------------------------------------------------------------------------- slide
def slide_pose(u):
    """World rotations for the slide; u 0..1 settles it in (the torso and lead leg go a little further)."""
    w = {}
    lean = -18.0 - 6.0 * u
    w["pelvis"] = R.from_euler("x", np.radians(lean)) * t_grot[bidx["pelvis"]]
    for b, extra in (("spine_01", -4), ("spine_02", -6), ("spine_03", -8), ("neck_01", 14), ("head", 26)):
        w[b] = R.from_euler("x", np.radians(lean + extra)) * t_grot[bidx[b]]
    chest = w["spine_03"] * t_grot[bidx["spine_03"]].inv()
    for s in ("l", "r"):
        w["clavicle_" + s] = chest * t_grot[bidx["clavicle_" + s]]

    def aim(b, d, parent_turn=None):
        w[b] = arc(rest_dir(b), d) * t_grot[bidx[b]]

    # lead leg out in front, on its heel; the other folded under, knee and shin on the floor
    aim("thigh_l", [0.10, -0.33 - 0.05 * u, 0.94])
    aim("calf_l", [0.04, -0.14, 0.99])
    aim("foot_l", [0.03, 0.55, 0.83])
    aim("thigh_r", [-0.22, -0.62, 0.75])
    aim("calf_r", [-0.06, -0.22, -0.97])
    aim("foot_r", [-0.03, -0.20, -0.98])
    # arms out for balance (a weapon layer takes them over when armed)
    aim("upperarm_l", [0.55, -0.35, 0.76])
    aim("lowerarm_l", [0.35, -0.05, 0.94])
    aim("upperarm_r", [-0.45, -0.80, -0.40])
    aim("lowerarm_r", [-0.20, -0.95, 0.20])
    for s in ("l", "r"):
        w["hand_" + s] = (w["lowerarm_" + s] * t_grot[bidx["lowerarm_" + s]].inv()) * t_grot[bidx["hand_" + s]]
        w["ball_" + s] = (w["foot_" + s] * t_grot[bidx["foot_" + s]].inv()) * t_grot[bidx["ball_" + s]]
    return w


frames = []
n = 31
for k in range(n):
    u = 1.0 - (1.0 - k / (n - 1)) ** 2           # eases in
    w = slide_pose(u)
    loc = locals_from_world(w, t_gpos[bidx["pelvis"]])
    gr, gp = world_from_locals(loc)
    # on the floor: the folded knee and shin, and the lead heel (5 cm under the ankle)
    low = min(gp[bidx["calf_r"]][1] - 0.055, gp[bidx["foot_r"]][1] - 0.05, gp[bidx["foot_l"]][1] - 0.055)
    pel = t_gpos[bidx["pelvis"]] - np.array([0.0, low, 0.0])
    frames.append(locals_from_world(w, pel))
slide = clip_from_frames("slide", frames, False)

# ------------------------------------------------------------------------------------- prone crawl
base_clip = next(c for c in out["clips"] if c["name"] == "prone")
base = {b: R.from_quat(base_clip["rot"][b][0]) for b in MAPPED}
base["@pelvis"] = np.array(base_clip["pelvis"][0])
gr0, gp0 = world_from_locals(base)
base_world = {b: gr0[bidx[b]] for b in MAPPED}
CYCLE = 1.6
n = int(round(CYCLE * FPS)) + 1
frames = []
for k in range(n):
    ph = 2 * np.pi * k / (n - 1)
    a_l = max(0.0, np.sin(ph)) ** 1.5           # the left knee drawn up in the first half,
    a_r = max(0.0, -np.sin(ph)) ** 1.5          # the right in the second
    w = dict(base_world)
    Y = lambda deg: R.from_euler("y", np.radians(deg))
    roll = R.from_euler("z", np.radians(5.0 * np.sin(ph)))     # the hips roll toward the drawn knee
    yaw = Y(4.0 * np.sin(ph))

    def turn(b, rot, carry=()):
        """Turn bone b (and the listed descendants with it) by world rotation rot."""
        for x in (b,) + tuple(carry):
            w[x] = rot * w[x]

    turn("pelvis", yaw * roll, ("thigh_l", "calf_l", "foot_l", "ball_l", "thigh_r", "calf_r", "foot_r", "ball_r"))
    for b, f in (("spine_01", 0.6), ("spine_02", 0.3), ("spine_03", 0.0)):
        w[b] = (Y(4.0 * np.sin(ph) * f) * R.from_euler("z", np.radians(5.0 * np.sin(ph) * f))) * base_world[b]
    # frog legs: the knee drawn up and out (thigh turned about the vertical), the shin folding back in
    turn("thigh_l", Y(-48.0 * a_l), ("calf_l", "foot_l", "ball_l"))
    turn("calf_l", Y(75.0 * a_l), ("foot_l", "ball_l"))
    turn("thigh_r", Y(48.0 * a_r), ("calf_r", "foot_r", "ball_r"))
    turn("calf_r", Y(-75.0 * a_r), ("foot_r", "ball_r"))
    # the opposite arm reaches forward
    turn("upperarm_r", Y(-30.0 * a_l), ("lowerarm_r", "hand_r"))
    turn("upperarm_l", Y(30.0 * a_r), ("lowerarm_l", "hand_l"))
    chest = w["spine_03"] * base_world["spine_03"].inv()
    for s in ("l", "r"):
        for b in ("clavicle_",):
            w[b + s] = chest * base_world[b + s]
    w["neck_01"] = chest * base_world["neck_01"]
    w["head"] = chest * base_world["head"]
    pel = np.array(gp0[bidx["pelvis"]]) + np.array([0.0, 0.02 * (a_l + a_r), 0.0])
    frames.append(locals_from_world(w, pel))
crawl = clip_from_frames("prone_crawl", frames, True, speed=0.32)

out["clips"] = [c for c in out["clips"] if c["name"] not in ("slide", "prone_crawl")] + [slide, crawl]
json.dump(out, open(CLIPS, "w"))
print("authored: slide (%.2f s), prone_crawl (%.2f s loop, %.2f m/s)" % (slide["length"], crawl["length"], crawl["speed"]))
