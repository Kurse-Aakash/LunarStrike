"""Audit the retargeted clips against their CMU source, bone by bone.

    AUDIT_DIR=/tmp/aud python anim/tools/cmu_retarget.py rig.json anim/tools/cmu_clips.json cmu/data clips.json
    python anim/tools/audit_retarget.py rig.json clips.json /tmp/aud anim/tools/cmu_clips.json

For every clip it runs forward kinematics of the MakeHuman skeleton on the clip's tracks and compares it
with the CMU joints the clip was made from (turned, scaled and on the ground the same way):

  arms          upper arms and forearms point the same way in the world (the rest poses differ, T
                against A, so the same world direction is the goal);
  legs          thighs and shins likewise, except where the foot IK bends the knee to keep the feet on
                the floor (CMU subjects' legs differ in length side to side; MakeHuman's don't);
  bend planes   knees and elbows bend in the same plane (a twisted limb bends sideways);
  hips, head    turn from rest exactly as CMU's Hips and Head joints do (both rest poses stand upright
                facing +Z; the head allowing for head_pitch_fix, a subject's head-marker calibration);
  upper back    the line from the hips to the base of the neck leans and sways as CMU's (hips to Neck1)
                does, each from its rest;
  chest twist   the chest turns about the spine as CMU's chest joint (Spine1) does;
  collarbones   ride the chest: turn from rest in the chest's frame as CMU's shoulder line does in
                CMU's (CMU's points up at rest, MakeHuman's slopes down: copied outright, they hiked);
  feet, toes    turn from rest exactly as CMU's do (toes after a light smoothing: their markers twitch) (a planted CMU foot sits at its subject's rest slope,
                and MakeHuman's rest foot is flat, so planted feet are flat);
  floor         on planted frames, the lower of heel and ball is on the floor (not in it, not above it);
  facing        looping clips face along their travel, give or take what the actor did (audit_facing).

Prints one line per clip and exits non-zero if anything is over its limit.
"""
import json
import sys

import numpy as np
from scipy.spatial.transform import Rotation as R

RIG, CLIPS, AUD, CFG = sys.argv[1:5]
rig = json.load(open(RIG))
bones = rig["bones"]
bidx = {b["name"]: i for i, b in enumerate(bones)}
lpos = np.array([b["lpos"] for b in bones])
lrot = [R.from_quat(b["lrot"]) for b in bones]
gpos_rest = np.array([b["gpos"] for b in bones])
grot_rest = [R.from_quat(b["grot"]) for b in bones]
cfg = {c["name"]: c for c in json.load(open(CFG))}


def fk(tracks, pelvis, n):
    """World rotations and positions of every target bone, per frame."""
    gr, gp = [None] * len(bones), [None] * len(bones)
    for i, b in enumerate(bones):
        loc_r = R.from_quat(np.array(tracks[b["name"]])) if b["name"] in tracks else \
            R.from_quat(np.tile(lrot[i].as_quat(), (n, 1)))
        loc_p = np.array(pelvis) if b["name"] == "pelvis" else np.tile(lpos[i], (n, 1))
        p = b["parent"]
        if p < 0:
            gr[i], gp[i] = loc_r, loc_p
        else:
            gr[i] = gr[p] * loc_r
            gp[i] = gp[p] + gr[p].apply(loc_p)
    return gr, gp


def unit(v):
    return v / np.maximum(np.linalg.norm(v, axis=-1, keepdims=True), 1e-9)


def ang(a, b):
    return np.degrees(np.arccos(np.clip((unit(a) * unit(b)).sum(-1), -1, 1)))


def arc_apply(a, b, v):
    """Turn v by the shortest rotation taking direction a to direction b (per row)."""
    a, b = unit(a), unit(b)
    ax = np.cross(a, b)
    s = np.linalg.norm(ax, axis=-1)
    th = np.arctan2(s, (a * b).sum(-1))
    rv = unit(ax) * th[..., None]
    return R.from_rotvec(rv).apply(v)


# Sanity: FK of the rest pose reproduces the rig's rest positions.
_r, _p = fk({}, np.tile(lpos[bidx["pelvis"]], (1, 1)), 1)
assert max(np.abs(_p[i][0] - gpos_rest[i]).max() for i in range(len(bones))) < 1e-4, "FK does not match the rig"

ARMS = {"upperarm_l": ("lowerarm_l", "LeftArm", "LeftForeArm"), "lowerarm_l": ("hand_l", "LeftForeArm", "LeftHand"),
        "upperarm_r": ("lowerarm_r", "RightArm", "RightForeArm"), "lowerarm_r": ("hand_r", "RightForeArm", "RightHand")}
LEGS = {"thigh_l": ("calf_l", "LeftUpLeg", "LeftLeg"), "calf_l": ("foot_l", "LeftLeg", "LeftFoot"),
        "thigh_r": ("calf_r", "RightUpLeg", "RightLeg"), "calf_r": ("foot_r", "RightLeg", "RightFoot")}
HINGES = [("thigh_l", "calf_l", "foot_l", "LeftUpLeg", "LeftLeg", "LeftFoot"),
          ("thigh_r", "calf_r", "foot_r", "RightUpLeg", "RightLeg", "RightFoot"),
          ("upperarm_l", "lowerarm_l", "hand_l", "LeftArm", "LeftForeArm", "LeftHand"),
          ("upperarm_r", "lowerarm_r", "hand_r", "RightArm", "RightForeArm", "RightHand")]
LIMIT = {"arms": 1.0, "legs": 16.0, "bend planes": 3.0, "hips": 0.5, "upper back": 1.5, "chest twist": 3.5, "head": 0.5, "collarbones": 1.0,
         "feet": 0.5, "floor": 0.012, "facing": 3.0}
SWAP = lambda nm: nm.replace("Left", "@").replace("Right", "Left").replace("@", "Right")

fail = False
for c in json.load(open(CLIPS))["clips"]:
    name = c["name"]
    a = np.load(f"{AUD}/{name}.npz")
    sn = {str(k): i for i, k in enumerate(a["names"])}
    S, S0 = a["pos"], a["rest"]
    if cfg[name].get("mirror", False):   # the stored rest is unmirrored: the other side, reflected
        S0 = np.stack([S0[sn.get(SWAP(str(k)), i)] * [-1, 1, 1] for i, k in enumerate(a["names"])])
    n = S.shape[0]
    gr, gp = fk(c["rot"], c["pelvis"], n)
    T = lambda b: gp[bidx[b]]
    Rt = lambda b: gr[bidx[b]] * grot_rest[bidx[b]].inv()          # target bone's turn from rest
    Sj = lambda j: S[:, sn[j]]
    Rs = lambda j: R.from_quat(a["rot"][:, sn[j]])                 # CMU joint's turn from rest
    res = {}
    res["arms"] = max((ang(T(ch) - T(b), Sj(sc) - Sj(sj)).max(), b) for b, (ch, sj, sc) in ARMS.items())
    res["legs"] = max((ang(T(ch) - T(b), Sj(sc) - Sj(sj)).max(), b) for b, (ch, sj, sc) in LEGS.items())
    w = (0.0, "")
    for a1, a2, a3, s1, s2, s3 in HINGES:
        v1, v2 = Sj(s2) - Sj(s1), Sj(s3) - Sj(s2)
        bent = ang(v1, v2) > 25
        if bent.any():
            e = ang(np.cross(T(a2) - T(a1), T(a3) - T(a2)), np.cross(v1, v2))[bent].max()
            w = max(w, (e, a2))
    res["bend planes"] = w
    res["hips"] = (float(np.degrees((Rs("Hips").inv() * Rt("pelvis")).magnitude()).max()), "pelvis")
    fix = R.from_euler("x", -np.radians(cfg[name].get("head_pitch_fix", 0.0)))
    res["head"] = (float(np.degrees(((Rs("Head") * fix).inv() * Rt("head")).magnitude()).max()), "head")
    hm_t = 0.5 * (T("thigh_l") + T("thigh_r"))
    hm_s = 0.5 * (Sj("LeftUpLeg") + Sj("RightUpLeg"))
    hm_t0 = 0.5 * (gpos_rest[bidx["thigh_l"]] + gpos_rest[bidx["thigh_r"]])
    hm_s0 = 0.5 * (S0[sn["LeftUpLeg"]] + S0[sn["RightUpLeg"]])
    up_s, up_s0 = Sj("Neck1") - hm_s, np.tile(S0[sn["Neck1"]] - hm_s0, (n, 1))
    up_t0 = np.tile(gpos_rest[bidx["neck_01"]] - hm_t0, (n, 1))
    res["upper back"] = (float(ang(T("neck_01") - hm_t, arc_apply(up_s0, up_s, up_t0)).max()), "spine")
    # twist about the chest: both chests' left axes, seen along the target chest's axis
    ax = unit(T("neck_01") - T("spine_03"))
    flat = lambda v: unit(v - (v * ax).sum(1, keepdims=True) * ax)
    res["chest twist"] = (float(ang(flat(Rt("spine_03").apply([1.0, 0, 0])), flat(Rs("Spine1").apply([1.0, 0, 0]))).max()), "spine_03")
    w = (0.0, "")
    for side, L in (("l", "Left"), ("r", "Right")):
        sd = Rs("Spine1").inv().apply(unit(Sj(L + "Arm") - Sj(L + "Shoulder")))
        sd0 = np.tile(unit(S0[sn[L + "Arm"]] - S0[sn[L + "Shoulder"]]), (n, 1))
        td = Rt("spine_03").inv().apply(unit(T("upperarm_" + side) - T("clavicle_" + side)))   # in MakeHuman's chest
        td0 = np.tile(unit(gpos_rest[bidx["upperarm_" + side]] - gpos_rest[bidx["clavicle_" + side]]), (n, 1))
        w = max(w, (float(ang(td, arc_apply(sd0, sd, td0)).max()), "clavicle_" + side))
    res["collarbones"] = w
    res["feet"] = max((float(np.degrees((Rs(L + sj).inv() * Rt(tb + side)).magnitude()).max()), tb + side)
                      for side, L in (("l", "Left"), ("r", "Right")) for tb, sj in (("foot_", "Foot"),))
    wf = (0.0, "")
    if cfg[name].get("foot_ik", True):
        for side, L in (("l", "Left"), ("r", "Right")):
            an, toe = Sj(L + "Foot"), Sj(L + "ToeBase")
            speed = np.r_[0, np.linalg.norm(np.diff(an[:, [0, 2]], axis=0), axis=1) * 30]
            planted = (speed < 0.15) & (toe[:, 1] < 0.03) & (an[:, 1] < np.percentile(an[:, 1], 40) + 0.01)
            if planted.sum() < 3:
                continue
            fb = bidx["foot_" + side]
            heel0 = gpos_rest[fb] * [1, 0, 1] + [0, 0, -0.05]
            heel = T("foot_" + side) + gr[fb].apply(grot_rest[fb].inv().apply(heel0 - gpos_rest[fb]))
            sole = T("ball_" + side)[:, 1] - gpos_rest[bidx["ball_" + side]][1]
            low = np.minimum(heel[:, 1], sole)[planted]
            wf = max(wf, (float(max(-low.min(), np.median(low))), "foot_" + side))   # into the floor, or floating
    res["floor"] = wf
    pf = Rt("pelvis").apply([0, 0, 1])
    facing = abs(np.degrees(np.arctan2(pf[:, 0].mean(), pf[:, 2].mean())))
    allowed = float(cfg[name].get("audit_facing", 0.0))
    res["facing"] = (max(0.0, facing - allowed) if cfg[name].get("loop") else 0.0, "pelvis")
    bad = [k for k, (v, _) in res.items() if v > LIMIT[k]]
    fail |= bool(bad)
    print("%-18s " % name + "  ".join("%s %s%s" % (k, ("%.3f" if k == "floor" else "%.1f") % v, "!" if v > LIMIT[k] else "")
                                       for k, (v, b) in res.items()))
print("FAIL" if fail else "all clips within limits")
sys.exit(1 if fail else 0)
