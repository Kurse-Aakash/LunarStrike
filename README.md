# LunarStrike

A Godot 4.8 gore and ballistics system for MakeHuman characters, with a basic first-person shooter controller.

- **`maps/map01_pocket/`:** map 1, the pocket city under the ice, to walk in first person. This is the main
  scene: open the project and press F5. See [`maps/map01_pocket/README.md`](maps/map01_pocket/README.md).
- **`fps/`:** first-person controller (`FPSPlayer`) and a shooting range (`fps/fps_demo.tscn`, F6 when open).
  Controls are in [`fps/README.md`](fps/README.md).
- **`gore/`:** the gore system:
  - hit-location wounds and bleeding;
  - realistic blood sprays and pulsing arterial bleeds;
  - torn skin, clothing and tissue at entry and exit wounds;
  - dismemberment, of the living and of corpses;
  - an anatomical skeleton (with costal cartilages joining the ribs to the sternum) and organs;
  - shot resolution per hitbox: a direct path to the box exit and a damage cone to the 2.5x exit wound,
    with bone broken and fragments thrown only when the round strikes bone;
  - organ damage and bone fracture;
  - an ACE3-style medical simulation (blood volume, heart rate, blood pressure, pain, unconsciousness,
    cardiac arrest, fractures) with timed treatment: bandages, tourniquets, splints, medication, IVs,
    CPR, stitching, field surgery;
  - an inventory of medical equipment that treatments use up, supply crates, and looting a downed
    character's kit;
  - a Sniper Elite-style x-ray kill cam;
  - a ragdoll with anatomical joint limits.

  See [`gore/README.md`](gore/README.md).
- **`anim/`:** motion-capture animation from the CMU database, retargeted to the MakeHuman rig: idles, walk,
  run, careful and crouched movement, limps, crawling, stumbles, falls. A controller picks clips from the
  medical state (limping on a hurt leg, crawling when paralysed), adds hit flinches and hands over to the
  ragdoll. See [`anim/README.md`](anim/README.md).
- **`weapons/`:** the LC-20C coilgun, the rifle everyone carries, exported from its Blender source into the
  weapon rig's frame. See [`weapons/README.md`](weapons/README.md).
- **`showcase/`:** scripted demo scenes (kill cam, wounds, shot resolution and medical, treatment, ribcage, x-ray sections) and the scripts that built the
  character in Blender with MPFB. See [`showcase/README.md`](showcase/README.md).

## Requirements

Godot **4.8** or newer. The project uses Jolt Physics, set in `project.godot`.

## Tests

```
godot --headless --path . -s res://gore/tests/test_gore.gd        # wounds, severing (43 checks)
godot --headless --path . -s res://gore/tests/test_internals.gd   # ribcage, volumes, joints, organs, fracture, shots, kill cam (73)
godot --headless --path . -s res://gore/tests/test_medical.gd     # medical, inventory, treatment (50)
godot --headless --path . -s res://gore/tests/test_ragdoll.gd     # joint limits, a corpse coming apart (35)
godot --headless --path . -s res://anim/tests/test_animation.gd    # mocap animation (36)
godot --headless --path . -s res://anim/tests/test_states.gd       # movement and weapon states, hands on the rifle, wrists, prone, clipping (56)
godot --headless --path . -s res://gore/tests/bench_hitboxes.gd  # hitbox and shot timings
godot --headless --path . -s res://fps/test_fps.gd                # FPS controller, treatment, pickups, debug view, shooting corpses apart (34)
godot --headless --path . -s res://fps/test_player_body.gd        # the player's own body, first person, a steady rifle (38)
godot --headless --path . -s res://maps/map01_pocket/test_pocket.gd  # the pocket city: colliders, spawn, gates, freight dock, stairs (13)
```

## Credits

- **Rifle:** the LC-20C model from `weapons/source/LC-20C_rifle.blend`.
- **Character:** made with MakeHuman / MPFB. MakeHuman's system assets are CC0.
- **Anatomy:** bone and organ meshes from BodyParts3D, © The Database Center for Life Science, CC BY 4.0.
  See [`gore/anatomy/CREDITS.md`](gore/anatomy/CREDITS.md).
- **Medical model:** inspired by ACE3's medical system for Arma 3 (https://ace3.acemod.org). It is our own
  implementation of ACE3's documented mechanics and values; no ACE3 code is used.
- **Motion capture:** the data used in this project was obtained from mocap.cs.cmu.edu. The database was
  created with funding from NSF EIA-0196217. BVH conversion by Bruce Hahne (cgspeed). No restrictions on use.
