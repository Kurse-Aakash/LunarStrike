# Weapons

## LC-20C

The rifle. A coilgun: a long shroud over the coil stack with cooling fins on top, a muzzle brake, a
stick magazine of slugs in a clear case in front of the pistol grip, and a sensor optic on a riser. The
optic has a laser rangefinder and links to the helmet: its back face is a status screen (rounds, range,
zoom, charge), not an eyepiece: aiming, the rifle comes into the shoulder below the eye, nobody looks
through or over the optic, and the helmet draws the reticle.

- `source/LC-20C_rifle.blend`: the model as supplied (Godot skips the folder: `.gdignore`). Its embedded
  scripts are never run.
- `tools/export_lc20c.py`: writes `lc20c.glb` from it:
  ```
  blender -b -P weapons/tools/export_lc20c.py -- weapons/source/LC-20C_rifle.blend weapons/lc20c.glb
  ```
  It bakes the bevels, leaves out the parts sealed inside the shroud (coils, capacitors, sabot jacket,
  electronics; about half the triangles, nothing sees them), makes the magazine case see-through, and
  moves the rifle into the frame `anim/weapon_rig.gd` uses: +Z along the bore, +Y up, +X the rifle's
  left, the origin at the top of the pistol grip. Two meshes: `LC20C` (about 29k triangles, 9 materials)
  and `LC20C_Mag` (its origin at the top of the magazine, so a reload lifts it out and a fresh one goes
  in).
- `lc20c.glb`: what the game loads (`WeaponRig.RIFLE_SCENE`), for the body's rifle and the view-model.

Its geometry in the weapon frame (metres), as `weapon_rig.gd` uses it:

| | |
|---|---|
| bore | y 0.0595, the muzzle at z 0.548 (`RIFLE_MUZZLE`) |
| shroud | 6.4 cm across, z -0.163 to 0.512; the butt at z -0.291 |
| pistol grip | 5 cm wide, raked 19°, its top at the origin; the right hand in `RIFLE_GRIP_R` (palm along its side, knuckles at the front edge, the trigger finger straight along the side) |
| support hand | on the shroud's lower left side, the fingers across and under it (`RIFLE_FORE_L`); prone, back by the magazine and further under (`RIFLE_PRONE_L`) |
| magazine | top at (0, 0.0645, 0.071) (`RIFLE_MAG`), 16 cm long |
| optic | top at y 0.153 (`RIFLE_OPTIC_TOP`); nobody looks through it |
| butt | (0, 0.03, -0.291) (`RIFLE_BUTT`): aiming and prone, in the right shoulder pocket (`AIM_POCKET`, `PRONE_POCKET`) |

The fingers close on `RIFLE_SOLIDS` in `weapon_rig.gd`, rounded boxes for the shroud, fins, pistol grip,
magazine, magazine well and stock.
