# MakeHuman showcase

`showcase.tscn` loads `makehuman_male.glb` at runtime, adds `GoreComponent` and `GoreRagdollBuilder`,
and plays a scripted sequence of hits, a dismemberment and a ragdoll death (about 20 seconds).

## How the character was made (Blender + MPFB)

`make_male.py` runs in Blender 4.2+ (or `pip install bpy`) with the MPFB extension installed:

```
python make_male.py makehuman_male.glb \
    clothes/male_casualsuit06/male_casualsuit06.mhclo clothes/shoes02/shoes02.mhclo \
    Hair:hair/short02/short02.mhclo Eyebrows:eyebrows/eyebrow001/eyebrow001.mhclo \
    Eyelashes:eyelashes/eyelashes01/eyelashes01.mhclo
```

It:
- creates the basemesh with male macros;
- adds the `game_engine` rig and MakeHuman's eyes;
- fits each clothing asset to the body with MPFB, carrying the rig weights over;
- rebuilds each asset's material from its `.mhmat` (diffuse, normal, alpha);
- bakes the body shape;
- exports a skinned `.glb`.

He wears `male_casualsuit06` (a white t-shirt and jeans). Set `SKIN=path/to/skin_diffuse.png` to use a skin texture, and `RENDER=preview.png` to also get a Cycles render.
The game's model is built with `KEEP_SKIN=1`: the body keeps its skin under the clothes (drawn
`SKIN_INSET`, 5 mm, inside them, and marked red 0 in a vertex colour), so torn clothing shows skin.

The clothes, hair and skin here came from MakeHuman 1.1's system assets (Ubuntu's `makehuman-data` package).
That package stores meshes in a compiled `.npz` form; `npz2obj.py` rebuilds the `.obj` files that the `.mhclo` files expect.
If you install MPFB's official "MakeHuman system assets" pack instead, you can skip that step and point the script at its `.mhclo` files.

## Kill cam demo

`killcam_demo.tscn`: a scope view, the shot, then the x-ray kill cam. Set `SHOT` to `chest`, `head` or `hip`
(the hip shot is forced to ricochet off the femur into the bladder).

```
SHOT=head godot --path . --rendering-driver opengl3 --rendering-method gl_compatibility \
    --write-movie out/f.png --fixed-fps 30 res://showcase/killcam_demo.tscn
```

## Wounds demo

`wounds_demo.tscn` plays a through-and-through chest shot in slow motion (back-spatter, exit spray, torn
shirt and tissue), then a thigh shot that opens the femoral artery (pulsing spurts), then close-ups of
the exit and entry wounds.

## Corpse demo

`corpse_demo.tscn`: a target is shot dead and falls as a ragdoll, then rounds into the corpse take off a
forearm (one round), a thigh (two) and a hand, each at the body where it lies.

```
godot --path . --rendering-driver opengl3 --rendering-method gl_compatibility \
    --write-movie out/f.png --fixed-fps 30 res://showcase/corpse_demo.tscn
```

## Stump close-ups

`stump_still.tscn`: a forearm and a lower leg cut off a standing target, seen close up, then the severed
piece. `SEED` changes the tear; `CUT_AT` the frame of the cut.

```
SEED=9 godot --path . --rendering-driver opengl3 --rendering-method gl_compatibility \
    --write-movie out/f.png --fixed-fps 30 --quit-after 100 res://showcase/stump_still.tscn
```

## Wound cavities

`cavity_demo.tscn`: rounds tear real holes through a standing target (the chest from the entry side and
the exit side, a thigh through the femur), then a tight burst into the fallen body merges into one torn
crater. `cavity_still.tscn`: close-ups of the entry and exit of a chest, thigh and forearm wound.

```
godot --path . --rendering-driver opengl3 --rendering-method gl_compatibility \
    --write-movie out/f.png --fixed-fps 30 res://showcase/cavity_demo.tscn
```

`blowout_still.tscn`: rounds through the middle of a thigh (breaking the femur) and an upper arm, filmed
from the exit side as the wound bursts open and lays the broken bone bare.
