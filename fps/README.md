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
   - The exit point is found by casting back from beyond the body.
   - `GoreInternals.plan_shot` traces the path through bones and organs, with an optional ricochet off
     dense bone.
   - If the shot will kill (a lethal organ, or enough damage times the organ multiplier) and
     `killcam_enabled` is on, `GoreKillCam` plays. The player's input is paused and the camera returns
     afterwards.
   - Otherwise the entry wound, the internal damage and the exit wound (with spray and torn tissue) are
     applied at once.
4. Recoil kicks the view up after each shot and recovers.

Signals: `fired(hit)` and `hit_character(gore, report)`. The report holds the organs and bones hit, whether
the shot was lethal, and the damage multiplier.

Settings: `damage`, `fire_interval`, `recoil`, `ads_fov`, `killcam_chance` (the share of lethal shots that
get the kill cam) and `ricochet_chance`.

Self-test: `godot --headless --path . -s res://fps/test_fps.gd` (12 checks).
