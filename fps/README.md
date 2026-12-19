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

## Medical (ACE3-style)

The player has a `GoreMedical` too (`player.medical`). Call `player.take_hit(part, type, size, trauma)` from
your enemies. Wounds make you bleed. A leg wound or a broken leg makes you limp and stops sprinting.
Pain and broken arms add sway. Pain and blood loss darken the view, and unconscious, it goes black.

**E** opens the medical panel. The patient is the character under the crosshair, within `treat_range`, or
else yourself. **Tab** picks the body part. The treatments are:
- **1** field dressing
- **2** tourniquet on/off
- **3** splint
- **4** morphine
- **5** epinephrine
- **6** 0.5 L blood IV
- **7** CPR

The panel shows the body diagram, heart rate, blood pressure, SpO2, blood volume and loss, haemorrhage class,
pain, the arrest timer and the last events.
