"""Hand-authored clips that CMU has no capture of, added to the retargeted clip file:

    python anim/tools/author_clips.py rig.json clips.json      (after cmu_retarget.py, before build_library.gd)

  slide        a sprint slide: leaning back, lead (left) leg out in front on its heel, the other folded
               under with its knee and shin on the floor; held (the game slides the character along).
  prone        prone, ready to shoot: on the belly, chest up on the elbows, head up, legs spread, toes
               out; breathing (a 3 s loop).
  prone_down   going prone: crouched, down on one knee, onto the hands, onto the belly (1.45 s, eased
               between the keys, on the floor every frame).
  prone_up     getting up: prone_down's frames in reverse.
  prone_crawl  a low crawl on the prone pose: the knees drawn up along the floor in turn, the opposite
               elbow reaching, the hips rolling; loops seamlessly.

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

# ------------------------------------------------------------------------------- posed keyframes
# A pose: torso bones (pelvis, spine, neck, head) as world turns from rest, limbs as world directions;
# the collarbones ride the chest, the hands their forearms, the toes their feet. It is set on the floor
# by its contact points (bone heads, less the flesh around them).
CONTACT = [("calf_l", 0.05), ("calf_r", 0.05), ("foot_l", 0.06), ("foot_r", 0.06), ("ball_l", 0.02),
           ("ball_r", 0.02), ("lowerarm_l", 0.045), ("lowerarm_r", 0.045), ("hand_l", 0.03), ("hand_r", 0.03),
           ("pelvis", 0.11), ("spine_02", 0.12), ("spine_03", 0.13), ("head", 0.09)]
TORSO = ("pelvis", "spine_01", "spine_02", "spine_03", "neck_01", "head")
LIMBS = ("thigh_l", "calf_l", "foot_l", "thigh_r", "calf_r", "foot_r",
         "upperarm_l", "lowerarm_l", "upperarm_r", "lowerarm_r")


def Rx(deg):
    return R.from_euler("x", np.radians(deg))


def Ry(deg):
    return R.from_euler("y", np.radians(deg))


def Rz(deg):
    return R.from_euler("z", np.radians(deg))


def pose(torso, limbs):
    w = {}
    for b in TORSO:
        w[b] = torso[b] * t_grot[bidx[b]]
    for b in LIMBS:
        w[b] = arc(rest_dir(b), limbs[b]) * t_grot[bidx[b]]
    _ride(w)
    return w


def _ride(w):
    chest = w["spine_03"] * t_grot[bidx["spine_03"]].inv()
    for sd in ("l", "r"):
        w["clavicle_" + sd] = chest * t_grot[bidx["clavicle_" + sd]]
        w["hand_" + sd] = (w["lowerarm_" + sd] * t_grot[bidx["lowerarm_" + sd]].inv()) * t_grot[bidx["hand_" + sd]]
        w["ball_" + sd] = (w["foot_" + sd] * t_grot[bidx["foot_" + sd]].inv()) * t_grot[bidx["ball_" + sd]]


def lowest(w, pel):
    gr, gp = world_from_locals(locals_from_world(w, pel))
    return min(gp[bidx[b]][1] - r for b, r in CONTACT)


def on_floor(w, keep_x_z=None):
    pel = np.array(t_gpos[bidx["pelvis"]], dtype=float) if keep_x_z is None else np.array(keep_x_z, dtype=float)
    pel[1] -= lowest(w, pel)
    return pel


def frames_between(keys, fps=FPS):
    """keys: [(time, world dict, pelvis pos)]; eased (smootherstep) interpolation between keys, each frame
    lifted if anything would go into the floor. Returns local-track frames."""
    out_f = []
    T = keys[-1][0]
    n = int(round(T * fps)) + 1
    for k in range(n):
        t = k / fps
        i = max(j for j in range(len(keys)) if keys[j][0] <= t + 1e-9)
        i = min(i, len(keys) - 2)
        t0, w0, p0 = keys[i]
        t1, w1, p1 = keys[i + 1]
        u = np.clip((t - t0) / (t1 - t0), 0, 1)
        u = u * u * u * (u * (u * 6 - 15) + 10)
        w = {}
        for b in MAPPED:
            pair = R.from_quat([w0[b].as_quat(), w1[b].as_quat()])
            w[b] = Slerp([0, 1], pair)([u])[0]
        pel = (1 - u) * np.asarray(p0) + u * np.asarray(p1)
        low = lowest(w, pel)
        if low < 0:
            pel[1] -= low
        out_f.append(locals_from_world(w, pel))
    return out_f


from scipy.spatial.transform import Slerp


def world_of_clip_frame(name, f=0):
    c = next(c for c in out["clips"] if c["name"] == name)
    loc = {b: R.from_quat(c["rot"][b][f]) for b in MAPPED}
    loc["@pelvis"] = np.array(c["pelvis"][f])
    gr, gp = world_from_locals(loc)
    return {b: gr[bidx[b]] for b in MAPPED}, np.array(gp[bidx["pelvis"]])


# ------------------------------------------------------------------------------------------- prone
# Prone, ready to shoot: lying on the belly, the chest raised on the elbows, the head up looking ahead,
# the legs spread with the toes turned out, the forearms forward (a weapon layer puts the hands on it).
def prone_pose(breath=0.0, look=0.0, chest=0.0):
    torso = {"pelvis": Rx(88), "spine_01": Rx(80), "spine_02": Rx(68 + chest * 0.5), "spine_03": Rx(56 + breath + chest),
             "neck_01": Rx(26 + chest), "head": Ry(look) * Rx(14)}
    limbs = {"thigh_l": [0.33, -0.04, -0.94], "calf_l": [0.30, -0.03, -0.95], "foot_l": [0.72, -0.5, -0.48],
             "thigh_r": [-0.33, -0.04, -0.94], "calf_r": [-0.30, -0.03, -0.95], "foot_r": [-0.72, -0.5, -0.48],
             "upperarm_l": [0.32, -0.62, 0.71], "lowerarm_l": [-0.28, -0.06, 0.96],
             "upperarm_r": [-0.36, -0.62, 0.69], "lowerarm_r": [0.22, -0.05, 0.97]}
    return pose(torso, limbs)


n = int(3.0 * FPS) + 1
frames = []
for k in range(n):
    ph = 2 * np.pi * k / (n - 1)
    w = prone_pose(breath=1.5 * np.sin(ph), look=3.0 * np.sin(ph * 2 + 0.7))
    frames.append(locals_from_world(w, on_floor(w)))
prone = clip_from_frames("prone", frames, True)
PRONE_W = prone_pose()
PRONE_P = on_floor(PRONE_W)

# ----------------------------------------------------------------------------- going prone (and up)
# Crouched, down on the right knee with the left hand reaching to the floor, onto both hands and knees,
# then down onto the belly and up on the elbows. Played backwards it is getting up.
crouch_w, crouch_p = world_of_clip_frame("idle_crouch")
crouch_p = on_floor(crouch_w, crouch_p)
kneel = pose({"pelvis": Rx(28), "spine_01": Rx(32), "spine_02": Rx(38), "spine_03": Rx(42), "neck_01": Rx(28), "head": Rx(12)},
             {"thigh_l": [0.12, -0.3, 0.95], "calf_l": [0.04, -0.98, 0.15], "foot_l": [0.0, -0.45, 0.89],
              "thigh_r": [-0.1, -0.93, -0.35], "calf_r": [-0.03, -0.12, -0.99], "foot_r": [0.0, -0.6, -0.8],
              "upperarm_l": [0.25, -0.8, 0.55], "lowerarm_l": [0.1, -0.85, 0.5],
              "upperarm_r": [-0.3, -0.8, 0.5], "lowerarm_r": [0.1, -0.5, 0.86]})
hands = pose({"pelvis": Rx(68), "spine_01": Rx(72), "spine_02": Rx(76), "spine_03": Rx(78), "neck_01": Rx(58), "head": Rx(30)},
             {"thigh_l": [0.15, -0.9, -0.35], "calf_l": [0.05, -0.08, -0.99], "foot_l": [0.0, -0.5, -0.86],
              "thigh_r": [-0.15, -0.9, -0.35], "calf_r": [-0.05, -0.08, -0.99], "foot_r": [0.0, -0.5, -0.86],
              "upperarm_l": [0.22, -0.95, 0.2], "lowerarm_l": [0.0, -0.97, 0.22],
              "upperarm_r": [-0.22, -0.95, 0.2], "lowerarm_r": [0.0, -0.97, 0.22]})
keys = [(0.0, crouch_w, crouch_p),
        (0.45, kneel, on_floor(kneel, crouch_p)),
        (0.9, hands, on_floor(hands, crouch_p + np.array([0, 0, 0.1]))),
        (1.45, PRONE_W, PRONE_P)]
down_frames = frames_between(keys)
prone_down = clip_from_frames("prone_down", down_frames, False)
prone_up = clip_from_frames("prone_up", down_frames[::-1], False)

# ------------------------------------------------------------------------------------- prone crawl
# A low crawl on the prone pose: each knee drawn up along the floor in turn (the thigh swinging out and
# forward, the shin folding back in), the opposite elbow reaching, the hips rolling a little.
CYCLE = 1.6
n = int(round(CYCLE * FPS)) + 1
frames = []
for k in range(n):
    ph = 2 * np.pi * k / (n - 1)
    a_l = max(0.0, np.sin(ph)) ** 1.2
    a_r = max(0.0, -np.sin(ph)) ** 1.2
    w = prone_pose(chest=-4.0 * (a_l + a_r))
    roll = Rz(4.0 * np.sin(ph))
    for b in ("pelvis", "spine_01", "spine_02"):
        w[b] = roll * w[b]
    legs = {"l": ("thigh_l", "calf_l", "foot_l", "ball_l"), "r": ("thigh_r", "calf_r", "foot_r", "ball_r")}
    for sd, amt, sign in (("l", a_l, -1.0), ("r", a_r, 1.0)):
        th, ca, fo, ba = legs[sd]
        for b in (th, ca, fo, ba):
            w[b] = Ry(sign * 50.0 * amt) * w[b]
        for b in (ca, fo, ba):
            w[b] = Ry(-sign * 85.0 * amt) * w[b]
    for sd, amt, sign in (("l", a_r, 1.0), ("r", a_l, -1.0)):
        for b in ("upperarm_" + sd, "lowerarm_" + sd, "hand_" + sd):
            w[b] = Ry(sign * 18.0 * amt) * w[b]
    pel = on_floor(w, PRONE_P) + np.array([0.0, 0.015 * (a_l + a_r), 0.0])
    frames.append(locals_from_world(w, pel))
crawl = clip_from_frames("prone_crawl", frames, True, speed=0.3)

AUTHORED = ("slide", "prone", "prone_down", "prone_up", "prone_crawl")
out["clips"] = [c for c in out["clips"] if c["name"] not in AUTHORED] + [slide, prone, prone_down, prone_up, crawl]
json.dump(out, open(CLIPS, "w"))
print("authored: slide %.2f s, prone %.2f s loop, prone_down %.2f s, prone_crawl %.2f s loop (%.2f m/s)"
      % (slide["length"], prone["length"], prone_down["length"], crawl["length"], crawl["speed"]))
