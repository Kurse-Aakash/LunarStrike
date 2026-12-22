# Motion-capture animation (CMU)

The characters are animated with motion capture from the **CMU Graphics Lab Motion Capture Database**. It is
retargeted onto the MakeHuman game rig and stored as a Godot `AnimationLibrary`
(`anim/cmu_library.res`, 28 clips: 26 captured, 2 hand-authored).

| Clip | CMU take | Loop |
|---|---|---|
| `idle`, `idle_wait`, `idle_head_down` | 82_08 stand still, 0-8.5 s (the walk's actor); 137_28 normal wait, 24.5-31 s; 113_21 standing still | yes |
| `idle_crouch`, `alert_look` | 140_06 idle (crouched); 139_01 looking around | yes |
| `walk`, `run` | 82_11 normal walk; 35_17 run | yes |
| `walk_careful`, `creep`, `crouch_walk` | 77_28 careful walk; 77_29 creeping walk; 136_09 walk crouched | yes |
| `limp_l`, `limp_r` | 91_24 "HurtLegWalk", 7-16.5 s (hurt right leg), and mirrored for the left | yes |
| `limp_drag_l`, `limp_drag_r` | 91_25 drag bad leg (right), 15.5-24 s, and mirrored | yes |
| `walk_hurt_stomach` | 91_26 hurt stomach walk | yes |
| `crawl` | 111_03 crawling | yes |
| `jump_takeoff`, `jump_air`, `land_soft` | 13_39 jump: push-off, airborne (soles held at the floor: physics lifts the character), landing | no |
| `land_hard` | 82_02 jump off a ledge: the landing | no |
| `prone`, `prone_crawl` | hand-authored (`anim/tools/author_clips.py`): lying on the belly propped on the forearms, head up, legs a little apart (about 15° between the thighs), heels in, breathing; a belly crawl (knees drawn up in turn, elbows reaching, the hips rolling) | yes |
| `prone_down`, `prone_up` | hand-authored: crouch, kneel, hands down, lie flat (keys eased with a smootherstep, nothing through the floor); getting up is the same keys in reverse | no |
| `pick_up` | Kimodo (generated: "A person walks forward and picks something up from the ground"), see below | no |
| `stumble`, `stumble_walk`, `fall_forward`, `draw_gun` | 104_13 forward lurch, 0.5-1.9 s; 104_13 stumble walk, to 3.3 s; 90_16 fall on face; 139_05 pulling a gun | no |

Each clip keeps the travel speed it was captured at (`get_meta("speed")`, metres per second). Looping clips
run in place, and the character is moved at that speed so the feet don't slide.

## Generated clips: Kimodo

Motions that CMU has no capture of can be generated from text with NVIDIA's Kimodo, using
[kimodo-qwen-adapter](https://github.com/ubaada/kimodo-qwen-adapter)'s 0.6B Qwen3 text encoder in place
of the 8B Llama one (about 2.4 GB of GPU memory, under 1 GB with `--quant q4`; it also runs on the CPU,
slowly). Each clip is written as a BVH with CMU's joint names and then goes through the same retarget,
audit and library build as the mocap:

```
pip install -r anim/tools/kimodo_requirements.txt      # and Kimodo itself, see the file
python anim/tools/kimodo_generate.py --adapter-repo PATH/kimodo-qwen-adapter \
    --name vault --prompt "A person runs forward and vaults over a low wall." --seconds 4 --add
# then the pipeline below (cmu_retarget.py ... build_library.gd)
```

`--add` lists the clip in `cmu_clips.json` with `"file": "res://anim/kimodo/NAME.bvh"`; edit the entry for
a loop, a cut (`start`, `end`) or the other options. `anim/tools/kimodo_to_bvh.py` converts any Kimodo
output (`posed_joints`, `global_rot_mats`; SOMA 30 or 77 joints) by itself. The first run downloads the
adapter, Qwen3-Embedding-0.6B and `nvidia/Kimodo-SOMA-RP-v1.2` from Hugging Face (NVIDIA Open Model
License).

`pick_up` (walking up and picking something off the floor) is one of the sample motions in Kimodo's
repository (Apache-2.0), converted this way.

## On a character: `CharacterAnimator`

```gdscript
var anim := CharacterAnimator.new()
anim.patrol = [Vector3(-3, 0, -20), Vector3(3, 0, -20)]   # optional: walk between points
anim.stance = "idle"          # or "alert_look", "idle_crouch"
anim.gait = "walk"            # or "walk_careful", "run", "creep", "crouch_walk"
character_root.add_child(anim)                            # the node holding the model and GoreComponent
```

It picks the clip from what is happening to the character:
- **Standing:** calm idles, swapped now and then (or the stance you set).
- **Moving:** the gait you set, unless the medical model says otherwise:
  - a hurt leg makes it limp on that leg;
  - a broken or badly hurt leg makes it drag that leg;
  - a bleeding torso or heavy pain gives a hunched walk;
  - paralysed legs make it crawl.
- **Hit:** every round makes the struck body part flinch (`HitFlinch`, a spring-damped bend pushed away from the
  shot, run as a skeleton modifier on top of the clip). A heavy round to the legs or body staggers a
  character who is moving.
- **Unconscious, in cardiac arrest or dead:** the animation stops on its current pose and the ragdoll takes
  over from there.

### The shooter state map

The states of a typical shooter character, all built (`showcase/states_demo.tscn` plays through them with a
live overlay of the map):

| Layer | States | How |
|---|---|---|
| Locomotion, grounded | idle, walk, sprint; crouch idle, crouch walk; prone, crawl | mocap clips, blended by speed; everything prone hand-authored |
| Locomotion, airborne | jump, falling, land (soft; hard from over 1.1 m) | takeoff and landing clips; a ballistic arc in between; a floor raycast finds ledges |
| Upper body (`WeaponRig`) | hip ready, aiming, firing, reload, swap weapon, melee / grenade | procedural: the weapon placed for the state, the arms on it by two-bone IK |
| Overrides | hit flinch, stagger, downed, death | `HitFlinch`; a spinal hit makes it crawl; the ragdoll |

Driving it as a player or AI controller would:

```gdscript
var anim := CharacterAnimator.new()
anim.drive = true             # instead of a patrol
anim.armed = true             # a rifle, and a pistol in a thigh holster
character_root.add_child(anim)
# each frame / on input:
anim.move_input = Vector3(0, 0, 1)    # world direction, length 0..1 of the gait's speed
anim.sprint = true
anim.set_stance("crouch")             # "stand", "crouch", "prone" (going prone and getting up play their transitions)
anim.jump()
anim.weapon.aim(true)
anim.weapon.fire()
anim.weapon.reload()                  # the old magazine drops; a fresh one comes from the left hip pouch
anim.weapon.swap()                    # rifle <-> pistol (the rifle slings on the back)
anim.weapon.melee()                   # a rifle jab
anim.weapon.throw_grenade()           # emits grenade_thrown(body)
# read: anim.loco_state, anim.override_state, anim.weapon.state
```

A body moved by something else (a player's `CharacterBody3D`) uses follow mode instead:
`anim.start_following()`, then each frame set `anim.follow_velocity` and `anim.follow_on_floor`. The
animator doesn't move the holder; it paces the gait to the speed, turns the hips toward the move,
and falls and lands with the controller. `anim.revive()` gets a ragdolled body up again (from prone),
and `drop_weapon = false` keeps the rifle slung when it goes down (see `FPSPlayer`).

For a first-person body, the weapon rig has: `eye_sk` (the eye the sights line up with, skeleton space:
put the camera at `skeleton.global_transform * eye_sk`), `shouldered` (the rifle carried in the shoulder
under the sight line instead of low at the hip), `look_pitch` (radians, down positive: the upper back,
neck and head bend with the view), `sway` (a little bob with the steps, breathing and a trail behind
turns; 0 for none) and `muzzle_global()`.

The weapon layer is a skeleton modifier after the hit flinch: the weapon's placement comes first (carried
on the chest at hip ready and when sprinting, but turned mostly with the body's heading, so a crouch or a
lean doesn't point the muzzle at the floor; aiming, the butt in the right shoulder pocket and the rifle along your view, the chest turned a little
to the right so the left hand reaches the shroud (the rifle's optic feeds the helmet, so the eye isn't
lined up with it); prone, the chest lowered and its shoulders turned on the floor like a shooter lying at
an angle to the line of fire, the butt in the right shoulder, the support hand by the magazine and both
elbows down on the floor), then the right hand goes to the grip and the left to the shroud by
two-bone IK (elbows out and down, the collarbone rolling forward near the end of reach, the fingers curled
round; the left palm against the shroud's lower left side, the fingers across it and round under it to the
right side, the thumb forward along it, the elbow tucked down). On the rifle each finger joint closes only
until the finger meets the rifle's surface (`RIFLE_SOLIDS`: the shroud, the fins, the pistol grip, the
magazine, the stock), so the fingers wrap the grips and don't go through them (the trigger finger lies straight along the side). The
support fingers wrap like a hand round a bar, each bone closing until the next meets the shroud; a finger
that would close all the way without meeting it curls loosely instead of making a fist.
The wrists are kept easy: each hand's elbow swivels round its circle to where the wrist bends least, and
each frame the hands take a step of local search on their grips (the right hand turning a little about its
palm on the pistol grip, the left turning about its palm and sliding along the shroud) for
the least bent wrist, scored on its up/down bend, its sideways bend (which has the smaller range) and its
twist (`_relax_grip`, `_wrist_cost`). The hands take turns (a step every other frame each) and only move
for a clear gain; the hand then glides to the new place over ~0.4 s (two easing stages), so it never steps
on the rifle (the test holds the frame-to-frame shake of the rifle in view and of the hands on it under
2.5 mm, at the hip and aimed). With the rifle up, the chest turns to a set angle from the aim
whatever the idle clip's own stance, so the arms meet the rifle the same way whichever idle plays. The tests
hold both wrists within -48..+25 degrees up and down and -15..+38 sideways at the hip, aimed and prone. The grips, the pocket and the carry poses were
placed by searching on the skinned mesh (every vertex, the clothes too, against the rifle's solids), and
each frame the skin of the chest, collar and neck is sampled under the rifle, which slides forward along
its bore just enough to keep the stock out of it (`_off_body`: the slide is worked out from the pose alone,
then eased, out quickly and back slowly; corrected from where it already was, it overshot and the rifle
shook in the shoulder); the tests check the whole mesh. A shouldered rifle goes with the head: its
shoulder anchor is the eye plus the shoulder's offset from it eased over ~0.3 s, since the walk clip's
shoulders roll a few centimetres against the head each stride. The two arm bones are built from the elbow's hinge, and the
hand's twist about the forearm is shared half and half between the forearm and the wrist: the rig has
no twist bones, so a wrist taking it all wrings its skin. The support grip keeps that twist near what the
captured motion shows (about -45 degrees; palm straight up needed ~130), and the weapon is drawn where the right hand holds it. Recoil is additive on the placement; firing
also makes a muzzle flash and a tracer (and an ejected case from the pistol). The rifle is the LC-20C
([`weapons/`](../weapons/README.md)); its grips, sight line, muzzle and magazine are `RIFLE_*` in `weapon_rig.gd`.

Tests: `anim/tests/test_states.gd` (every state, the hands on the grips, the aim along the sight line).

### Transitions

`CharacterAnimator` drives an `AnimationTree` that is built once, with every clip in it. A change only
sets parameters on it, so nothing playing is restarted:
- **Standing ↔ moving:** a blend space by speed. The character speeds up and slows down
  (`acceleration`, `deceleration`) and brakes ahead of each patrol point, so the walk fades in and out of
  the idle.
- **Turning:** limited to `turn_rate` (150°/s), slowing down while facing away from the way ahead.
- **A new gait or idle** (a limp coming on, a different idle): an eased crossfade (`crossfade`, 0.6 s).
  The new gait starts in step with the old one (left foot where the left foot was), using each clip's
  `phase0` meta.
- **Stumble:** the pace drops while it lasts and comes back over half a second.
- **One-shot moves** (jump, landings, going prone, getting up) play over the locomotion with a
  crossfade timed for each way in and out (`XFADE_IN`, `XFADE_OUT`). Underneath, the locomotion keeps the
  old stance until the move has fully faded in, so a stance change never shows through the crossfade.
- **Takeoff → airborne** is a cut (both come from one take, next to each other), with the body lifted by
  the difference in pelvis height and given the push-off's speed, so the pelvis carries straight on up.
- **Touchdown** is called a frame early (the tree shows a new clip from the next frame), and the landing
  starts where its pelvis is as low as the falling body's will be, so it carries on down into the knees.
- **Hands and weapon:** each new weapon placement (a reload step, a swap, the throw, aiming) is reached
  through three smoothing stages: the speed rises and falls smoothly instead of jumping at the start.
  The stages work in the chest's frame for poses carried on the chest, and in the eye's and aim's frame
  for a weapon up at the eye (shouldered or aiming), so it goes with the view without lag. A hand on the
  weapon is held exactly on its grip (smoothing it again let it slide about on the weapon); the
  smoothing only carries a hand to and from elsewhere (the pouch, a throw, the holster). The IK weights
  ease in and out. Recoil goes on after the smoothing, so it stays sharp.

`anim/tests/bench_transitions.gd` measures it over a 20 s patrol with a limp coming on: jerk of the head and
hands, and planted-foot slide. With hard clip switches: head p99 132, max 344; hands max 451; foot slide
0.63 m/s. With the crossfades: head p99 47; hands p99 ~40-60. With the retarget fixes too (seamless loops, the
calmer limp): head p99 10, max ~30; hands p99 15-20, max ~30; foot slide ~0.35 m/s.
`showcase/transitions_demo.tscn` films it.

`BENCH=1` on `showcase/states_demo.tscn` measures the whole state-map run the same way (jerk of the head,
right hand and pelvis, the worst moments with what was happening; `BENCH=2` also writes every frame to
`user://bench_rows.csv`). Before the changes above: p90 761, p99 5786, max 55213 m/s³ (getting up popped
standing for a frame; the grenade, swap and melee hands started at full speed). After: p90 387, p99 1599,
max 4982, the worst being the hard landing.

The hitboxes, bone cylinders, joint spheres and wounds all ride the animated bones, so shots land where the
body is.

In the FPS range (`fps/fps_demo.tscn`), target 1 patrols, target 2 stands alert and target 0 idles. Turn the
animation off with `animate_targets`. `showcase/range_anim_demo.tscn` films a leg shot (limp) and a heart
shot (collapse). `showcase/anim_preview.tscn` plays every clip in a grid.

## Rebuilding the library or adding clips

1. Get the BVH files (the cgspeed conversion, mirrored on GitHub), for example only the takes in the list:
   ```
   git clone --depth 1 --filter=blob:none --no-checkout https://github.com/sfd158/cmu-mocap cmu
   cd cmu && git checkout HEAD -- data/082/82_11.bvh ...      # or everything: git checkout HEAD -- data
   ```
   `cmu-mocap-index-text.txt` in that repository describes every take.
2. Add the clip to `anim/tools/cmu_clips.json`:
   - `loop` (and the cycle length range `min_cycle`/`max_cycle`, in seconds);
   - `mirror` for the other side;
   - `start`/`end` to trim it;
   - `keep_heading_by_hips` for clips that stand still (face the way the hips face, not the drift);
   - `foot_ik: false` where the body is on the ground (crawl, fall);
   - `audit_facing`: how far (degrees) the actor's hips face off the line of travel, for the audit;
   - `air`: an airborne clip (the lower sole held at the floor; the game lifts the character);
   - `head_pitch_fix`: degrees to turn the head up, for a subject whose head markers sit tipped (subject
     77 and the 139 takes made with it: 30; their face never comes within 17-34° of level in any take,
     standing included, where every other subject's reaches level).
3. Run:
   ```
   godot --headless --path . -s res://anim/tools/dump_rig.gd -- rig.json
   AUDIT_DIR=/tmp/aud python anim/tools/cmu_retarget.py rig.json anim/tools/cmu_clips.json cmu/data clips.json
   python anim/tools/audit_retarget.py rig.json clips.json /tmp/aud anim/tools/cmu_clips.json   # must pass
   python anim/tools/author_clips.py rig.json clips.json      # adds the hand-authored prone clips
   godot --headless --path . -s res://anim/tools/build_library.gd -- clips.json
   ```
   (numpy and scipy.) The audit checks every clip, bone by bone, against its CMU source; see below.

How the retargeting works (`audit_retarget.py` checks each point on every clip):
- **Arms and legs** point the same way in the world as CMU's. The rest poses differ (CMU's T-pose,
  MakeHuman's A-pose), so the same world direction is the goal; knees and elbows bend in the same plane.
- **Hips, head, feet and toes** turn from their rest exactly as the matching CMU joint turns from its own
  (the head allowing for `head_pitch_fix`; the toes lightly smoothed, as their markers twitch). Both rest
  poses stand upright facing +Z with flat feet, but the two skeletons' rest postures differ, so copying
  directions outright gave wrong poses: a flat CMU foot slopes 11-21° where MakeHuman's slopes 27° (toes
  up, heels in the floor).
- **The back:** spine_01, spine_02 and the chest (spine_03) take their directions from the same stretch of
  CMU's back, hip joints to the base of the neck (Neck1), by length along it, each from its rest and keeping
  its CMU joint's twist; then the three turn together so the line from the hip joints to the base of the
  neck leans exactly as CMU's does. (CMU actors pitch their chest joint forward and straighten again at the
  neck joint just above it; MakeHuman's chest bone spans both, so copying the chest joint alone leaned the
  character 3-5° forward.) The neck runs from there to the skull.
- **Collarbones** ride MakeHuman's chest: CMU's shoulder line points 11-23° up at rest where MakeHuman's
  slopes ~9° down, so copying it outright hiked the shoulders; CMU never turns its shoulder joints against
  its chest, so neither do they.
- **Hands** follow CMU's forearm twist; the wrist stays at rest, as CMU's wrist bend (on a joint that sits on
  the wrist itself) is marker noise, averaging ~49° while walking.
- **Feet on the floor:** the clip is raised or lowered so planted feet sit on the floor, then a two-bone IK
  bends the knee on planted frames so each foot meets it exactly (CMU subjects' legs differ in length side to
  side by up to 3%; MakeHuman's don't, which left one foot up to 3 cm in the floor). The correction is a
  smooth curve through each step.
- **Root:** the pelvis follows the CMU hip joints, scaled by leg length.
- **Loops:** each looping clip's cycle is the closest-matching pair of poses in the take (every mapped joint's
  whole rotation, heading included, and the limb ends), and the small difference left is spread over the
  cycle so the clip meets itself exactly at the wrap.
- **Data:** frame 0 of every take is a T-pose calibration frame and is never used; mirrored clips use the
  other side's rest pose (subjects aren't symmetric). A few takes flip a foot in their last seconds
  (104_13), so those clips end before it.
- **Output:** 30 fps, facing the line of travel (or the hips' facing, for standing clips).

Tests: `anim/tests/test_animation.gd`; benchmark: `anim/tests/bench_transitions.gd`.

## Credits

The data used in this project was obtained from mocap.cs.cmu.edu. The database was created with funding from
NSF EIA-0196217. CMU places no restrictions on its use. The BVH conversion is by Bruce Hahne (cgspeed.com),
who adds none either.
