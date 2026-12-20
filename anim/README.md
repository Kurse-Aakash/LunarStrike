# Motion-capture animation (CMU)

The characters are animated with motion capture from the **CMU Graphics Lab Motion Capture Database**. It is
retargeted onto the MakeHuman game rig and stored as a Godot `AnimationLibrary`
(`anim/cmu_library.res`, 20 clips).

| Clip | CMU take | Loop |
|---|---|---|
| `idle`, `idle_wait`, `idle_head_down` | 77_02 standing; 137_28 normal wait; 113_21 standing still | yes |
| `idle_crouch`, `alert_look` | 140_06 idle (crouched); 139_01 looking around | yes |
| `walk`, `run` | 82_11 normal walk; 35_17 run | yes |
| `walk_careful`, `creep`, `crouch_walk` | 77_28 careful walk; 77_29 creeping walk; 136_09 walk crouched | yes |
| `limp_l`, `limp_r` | 91_16 limp (hurt right leg), and mirrored for the left | yes |
| `limp_drag_l`, `limp_drag_r` | 91_25 drag bad leg (right), and mirrored | yes |
| `walk_hurt_stomach` | 91_26 hurt stomach walk | yes |
| `crawl` | 111_03 crawling | yes |
| `stumble`, `stumble_walk`, `fall_forward`, `draw_gun` | 91_59 small stumble; 104_13 stumble walk; 90_16 fall on face; 139_05 pulling a gun | no |

Each clip keeps the travel speed it was captured at (`get_meta("speed")`, metres per second). Looping clips
run in place, and the character is moved at that speed so the feet don't slide.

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

`anim/tests/bench_transitions.gd` measures it over a 20 s patrol with a limp coming on: jerk of the head and
hands, and planted-foot slide. Before this change (hard clip switches): head p99 132, max 344; hands max 451;
foot slide 0.63 m/s. Now: head p99 47, max ~50; hands max ~150; foot slide ~0.4 m/s.
`showcase/transitions_demo.tscn` films it.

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
   - `start`/`end` to trim it.
3. Run:
   ```
   godot --headless --path . -s res://anim/tools/dump_rig.gd -- rig.json
   python anim/tools/cmu_retarget.py rig.json anim/tools/cmu_clips.json cmu/data clips.json   # numpy + scipy
   godot --headless --path . -s res://anim/tools/build_library.gd -- clips.json
   ```

How the retargeting works:
- **Rotations:** each mapped bone's world rotation follows the CMU bone's. The two rest poses (CMU's T-pose,
  MakeHuman's A-pose) are lined up bone by bone through the bone directions.
- **Spine and collarbones:** these take only their change from each skeleton's rest pose, not CMU's
  absolute angles. The two rest postures differ (CMU's shoulder line points 11-23° up at rest, MakeHuman's
  slopes ~9° down), so copying angles outright leaned the torso and hiked the shoulders. CMU never animates
  its collarbones, so they hold MakeHuman's natural slope.
- **Root:** the pelvis follows the CMU hip joints, scaled by leg length.
- **Loops:** each looping clip has the seamless cycle cut out of the take automatically (the closest-matching
  pair of poses about one cycle apart).
- **Output:** 30 fps, facing +Z.

Tests: `anim/tests/test_animation.gd`; benchmark: `anim/tests/bench_transitions.gd`.

## Credits

The data used in this project was obtained from mocap.cs.cmu.edu. The database was created with funding from
NSF EIA-0196217. CMU places no restrictions on its use. The BVH conversion is by Bruce Hahne (cgspeed.com),
who adds none either.
