# First-person shooter controller

`fps_player.gd` (`FPSPlayer`, a `CharacterBody3D`) is a basic first-person controller with a hitscan rifle
wired to the gore system. `fps_demo.tscn` is a shooting range with three MakeHuman targets at 15, 25 and
40 m. Open it and press F6.

| Input | Action |
|---|---|
| Mouse | Look |
| W A S D / arrows | Move |
| Shift | Sprint (forwards) |
| Ctrl / C | Crouch |
| Space | Jump |
| Left mouse | Fire |
| Right mouse | Aim down sights (zoom, centred rifle, slower look) |
| Esc | Release the mouse (click to recapture) |
| E | Medical panel (treat the character under the crosshair, or yourself) |
| I | Inventory |
| F | Pick up a supply crate / take a downed character's medical kit |
| F3 | Debug view: hitboxes + internal volumes → internal volumes only → off |
| R | Reload the range (demo scene) |

The input actions (`fps_*`) are added at startup if your project doesn't already define them, so you can
rebind them in Project Settings → Input Map.

## What a shot does

1. A ray from the centre of the view goes out to `max_range`, through `world_mask` and `hitbox_mask`.
2. **Scenery** gets a bullet hole and a puff of dust.
3. **A `GoreComponent` character:**
   - The direct path runs from the entry to where the ray leaves the struck hitbox (its exit wound).
   - `GoreInternals.plan_shot` traces the path through bones and organs.
   - If an organ on the path is instantly lethal (brain, heart, aorta) and `killcam_enabled` is on,
     `GoreKillCam` plays. The player's input is paused and the camera returns afterwards.
   - Otherwise `gore.shoot` applies the entry wound, the organs on the path, the cavity cone, any struck
     bone (its fragments go out through the exit) and the exit wound. The character's medical model takes
     the wounds, and it bleeds, passes out or dies over time.
   - **Over-penetration:** `overpenetration` (55%) of the damage carries on into the next hitbox along the
     line, for example through an arm into the chest.
4. Recoil kicks the view up after each shot and recovers.

Signals: `fired(hit)` and `hit_character(gore, report)`. The report holds the organs and bones hit, whether
the shot was lethal, and the damage multiplier.

Settings: `damage`, `fire_interval`, `recoil`, `ads_fov`, `killcam_chance` (the share of lethal shots that
get the kill cam) and `ricochet_chance`.

Self-test: `godot --headless --path . -s res://fps/test_fps.gd` (12 checks).

## The target panel

After you hit a character, the panel at the bottom left shows that target for 12 seconds:
- its state;
- a body diagram (bleeding, fractures, tourniquets);
- heart rate, blood pressure, SpO2, blood volume and loss, pain;
- what your last round did: the body part hit, the organs on its path, the cavity around it, the bones
  broken, any joint it went through, and whether the round stayed in.

Your own vitals show only in the medical panel (E, looking at nothing), and through the red-black
vignette as you bleed or hurt.

`severs_limbs` (off for the rifle) decides whether a weapon can take a limb off at a joint. With it off,
a round through a knee or elbow still breaks the bone and bleeds badly, but the limb stays on.

## The player's body

The player has the same physical body as the targets (`physical_body`, on by default): the MakeHuman
model with its `GoreComponent` (hitboxes, skeleton with fracture pieces, organs) and a `CharacterAnimator`
in follow mode, driven by the controller.

- **Animated from the controller.** The gait is picked and paced to your real speed, and the hips turn
  toward a sideways move (up to 70° off the view). Crouching crouches, leaving the floor falls, and the
  landing plays when you're back on it. The body's rifle is raised along your view when you aim.
- **Not drawn for you.** The body, its weapons and its wounds are on `body_render_layer` (layer 20), which
  your camera leaves out. The first-person rifle is on `view_model_render_layer` (layer 19): leave that
  out of any other camera, which then sees the body's own rifle.
- **Hit like anyone.** `player.shot_by(from, dir, damage)` is how an enemy shoots you. The round is traced
  through your hitboxes, bones and organs exactly as on a target, and carries on through an arm into the
  chest. A round through the heart stops it, one through a lung cuts your breathing, one through a
  femur breaks it. The injuries go into your own medical model (the body's `GoreComponent` uses
  `player.medical`). `take_hit(part, ...)` remains for hits with no direction (a blast, a fall).
- **Down and up.** Unconscious, in cardiac arrest or dead, the body becomes a ragdoll and the camera goes
  to its head. If you come round, the ragdoll stops, you're moved to where you lay, and the body gets up
  from prone.
- Your own rounds and the treatment ray pass through your own hitboxes.

Tests: `fps/test_player_body.gd`. Film: `showcase/player_body_demo.tscn`.

## Medical (ACE3-style)

The player has a `GoreMedical` too (`player.medical`), shared with the body. Call
`player.shot_by(from, dir, damage)` (or `player.take_hit(part, type, size, trauma)`) from your enemies.
Wounds make you bleed. A leg wound or a broken leg makes you limp and stops sprinting.
Pain and broken arms add sway. Pain and blood loss darken the view, and unconscious, it goes black.

**E** opens the medical panel. The patient is the character under the crosshair, within `treat_range`, or
else yourself.
- **Tab** picks the body part.
- **The mouse wheel** or **↑/↓** picks a treatment, and **LMB** or **Enter** starts it. **1–9** start the
  first nine treatments directly.
- Each row shows how many of its items you and the patient carry. A greyed row can't be done right now,
  and the panel says why.
- A treatment takes a few seconds (progress bar). Moving cancels it, and nothing is used.

**I** shows the inventory: the items and their weight against the limit. You start with the `loadout`
export: dressings and bandages, 2 tourniquets, 2 splints, morphine, epinephrine, painkillers, blood and
saline, a surgical kit and a personal aid kit.

**F** picks up a supply crate (`GorePickup`). Pressed on a downed character, it takes their medical kit.
The range has two crates.

The panel shows the body diagram (bleeding, tourniquets, fractures), heart rate, blood pressure, SpO2, blood
volume and loss, haemorrhage class, pain, the arrest timer and the last events.

**F3** cycles the debug view on every character through three states:
- the hitbox capsules (coloured by region and labelled by bone), with the internal volumes (limb
  cylinders, joint spheres, organ ellipsoids) and the last shot's path, cone and hits;
- the internal volumes and last shot only;
- off. See `gore/README.md` → Debug view. To start with it on,
run with `GORE_DEBUG=1`.
