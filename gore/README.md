# Gore system for Godot 4 (MakeHuman / MPFB characters)

For a playable first-person controller and shooting range that use all of this, see `fps/`.

Hit-location wounds, bleeding, blood spurts, floor splats and limb severing for a skinned character.
Requires **Godot 4.3 or newer** (tested on 4.5.1, in both Forward+ and Compatibility).

## What's in the folder

| File | What it does |
|---|---|
| `gore_component.gd` | The `GoreComponent` node. Add it to a character. |
| `gore_overlay.gdshader` | Draws the wounds, blood, drips and bruises on top of your existing materials. |
| `gore_dismember_modifier.gd` | Hides severed limbs after animation runs. Created automatically. |
| `gore_anatomy.gd`, `anatomy/` | Real bone and organ meshes (BodyParts3D, CC BY 4.0, see `anatomy/CREDITS.md`). They're fitted onto your rig when the game starts: limb bones joint to joint, and the torso, skull and organs scaled to the body. |
| `gore_bones.gd` | Generates an anatomical skeleton fitted to the rig and body (skull, spine, ribcage, pelvis, limb bones, hands and feet). Cut limbs and stumps show real bone ends. |
| `gore_organs.gd` | Generates internal organs fitted to the torso and head (brain, lungs, heart, airway, oesophagus, aorta, liver, stomach, spleen, pancreas, kidneys, intestines, bladder). `GoreOrgans.build(gore, visible)`. |
| `gore_ragdoll_builder.gd` | Optional: builds a ragdoll from the hitboxes with one call: one body per major segment, anatomical joint limits (knees and elbows are hinges; hips, shoulders, ankles, wrists, neck and spine have their normal ranges), and body parts that collide with each other so the corpse can't fold through itself. |
| `gore_blood.gd` | `GoreBlood`: wound sprays (entry back-spatter, exit spray with mist and tissue fragments, slash fans), pulsing arterial bleeds, and splats where droplets land. |
| `gore_cavity.gd`, `gore_flesh.gdshader`, `gore_cavity_wall.gdshader`, `gore_cavity.gdshaderinc` | `GoreCavity`: voxel wound cavities, real holes each round tears through the body (see "Wound cavities" below). |
| `tests/test_cavity.gd` | Self-test for the wound cavities (15 checks). |
| `gore_tearout.gd`, `gore_tearout.gdshader` | `GoreTearout`: torn skin or clothing and tissue at bullet wounds (flaps peeled outward around torn muscle and fat at exits, a small puncture at entries). |
| `gore_internals.gd` | `GoreInternals`: traces a shot through the bones and organs, breaks bones with pre-baked fracture variants, opens wound channels in organs, and reports what was hit (per-organ lethality). |
| `gore_killcam.gd` | `GoreKillCam`: the slow-motion x-ray kill cam (chase cam, x-ray switch, bullet path through the body, effects as it passes, then the kill). |
| `gore_fx_animator.gd` | Plays splinters and organ wounds on unscaled time, so they stay watchable in slow motion. Created automatically. |
| `gore_organ_damage.gdshader`, `gore_bone_cut.gdshader`, `gore_killcam_skin.gdshader` | Organ wound channels and swelling; the kill cam's cutaway; the x-ray skin. |
| `anatomy/fracture.glb`, `anatomy/fracture.json`, `anatomy/bp3d_fracture.py` | Fracture variants for 82 bones (1,143 chunks), and the Blender script that bakes them. |
| `anatomy/bp3d_costal.py` | Adds the costal cartilages, manubrium and xiphoid (from BodyParts3D 4.3) to the 3.0 mesh set, aligned so each cartilage meets its rib and the sternum. |
| `gore_test_shooter.gd` | Attach to a `Camera3D` and click on characters to test. |
| `demo/gore_demo.tscn` | Try it right away: open the scene and press F6. |
| `tests/test_gore.gd` | Self-test (43 checks): `godot --headless --path . -s res://gore/tests/test_gore.gd` |
| `tests/test_ragdoll.gd` | Ragdoll joint-limit test: kills the character, optionally hits every limb with random twists (`KICK=6`), and measures each joint's flexion, side-bend and twist. |
| `tests/test_internals.gd` | Self-test for the ribcage, shot resolution, internal damage and the kill cam, on the MakeHuman male. |
| `gore_medical.gd`, `gore_medical_hud.gd` | `GoreMedical`: the ACE3-style medical simulation. `GoreMedicalHUD`: vitals, body diagram, treatment list, inventory, progress. |
| `gore_inventory.gd` | `GoreInventory`: carried items with counts and a weight limit; the medical equipment table. |
| `gore_medic.gd` | `GoreMedic`: timed treatments that need and use equipment from the medic's or the patient's inventory. |
| `gore_debug.gd` | `GoreDebug`: the hitbox debug view (capsules, bone names, the last shot's path, cone and hits). |
| `gore_volumes.gd` | `GoreVolumes`: the simple internal hit volumes (a cylinder per limb segment and along the spine, joint spheres that sever, organ ellipsoids). |
| `gore_pickup.gd` | `GorePickup`: a supply crate you take items from (F). |
| `tests/test_medical.gd` | Self-test for the medical simulation, inventory and treatments. |

## 1. Export the character from MakeHuman / Blender

1. In MakeHuman, or in Blender with the **MPFB** add-on, give the character the **"Game engine"** skeleton.
2. In Blender: **File → Export → glTF 2.0 (.glb)**. Under *Data → Armature*, leave *Export Deformation Bones Only* on. Include any animations you want.
3. Drop the `.glb` into your Godot project and add it to a character scene.

Hitbox placement comes from bone names, so other skeletons work too: MakeHuman's default rig (`upperarm01.L`…) and Mixamo (`mixamorig:LeftForeArm`…) are both recognised.

## 2. Add the component

```
Player (CharacterBody3D)
├── CollisionShape3D
├── MyMakeHumanModel (imported .glb)
│   └── Skeleton3D
│       └── Body (MeshInstance3D) …
└── GoreComponent          ← add this (Add Child Node → GoreComponent)
```

That's all the setup. At startup it finds the skeleton and the skinned meshes, then builds capsule hitboxes sized to fit the mesh.

**Physics layers:** by default the hitboxes go on **layer 6**.
- Weapon raycasts must include layer 6.
- The character's movement capsule and any ragdoll bones should *not* collide with layer 6.

Turn on **Debug Show Hitboxes** in the inspector to see them.

## 3. Call it from your weapons

```gdscript
var hit := get_world_3d().direct_space_state.intersect_ray(query)
if hit:
	var gore := GoreComponent.from_collider(hit.collider)
	if gore:
		gore.apply_hit(hit.position, hit.normal, damage,
				GoreComponent.WoundType.BULLET,   # or SLASH / BLUNT
				hit.collider,                      # tells it exactly which bone was hit
				swing_direction)                   # optional: angle of a slash, in world space
```

For melee using an `Area3D` or `ShapeCast3D`, pass the contact point, normal and collider in the same way.

### Signals and other calls

```gdscript
gore.hit_registered.connect(func(region, bone, dmg, type): ...)   # e.g. "head", "arm_lower_l"
gore.region_severed.connect(func(region): ...)
gore.died.connect(_on_died)

gore.health                          # overall health
gore.get_region_health("leg_upper_l")
gore.sever_region("hand_r")          # scripted dismemberment (finishers, traps…)
gore.clear_wounds()                  # on respawn
```

## How hit location drives the effects

| What it uses | Effect |
|---|---|
| **Bone hit** | Region damage multiplier on overall health (head ×2.5, neck ×1.8, limbs ×0.5–0.9). Each limb also has its own health, which takes raw damage. When it runs out, the limb is severed at that joint. |
| **Exact hit point** | Where the wound is drawn. Hits land on the capsule hitboxes, so the point is first snapped onto the actual skin or clothing surface. It's stored in rest-pose space, so it stays on the body through every animation, and on the limb if that limb is later cut off. |
| **Surface normal** | Direction of the blood spurt. |
| **Which way was down when hit** | Direction the blood runs. Drips grow over time, then darken as they dry. |
| **Damage** | Wound size, how long it bleeds, size of the floor splat. |
| **Wound type** | Bullet: round entry wound with splatter. Slash: a cut along `swing_dir` that severs limbs 1.7× faster. Blunt: a bruise, no bleeding. |

To change damage multipliers, limb health or which regions can be severed, edit `REGION_DEFAULTS` at the top of `gore_component.gd`.

## Dismemberment

When a limb is severed:
- Its triangles are cut out of every mesh (skin and clothing) in their **current pose** and dropped as a `RigidBody3D`. The piece keeps your textures and any wounds already on it.
- The same triangles are removed from the character, so the stump and the piece share one open seam (the vertices skinned half to the limb, half to the body).
- Each opening gets a cap fitted to the actual open edge (the outermost layer, usually clothing) in its current pose. The cap's plane is tilted to match the cut, its outline follows the edge, and it's shrunk to 96% (`CAP_INSET`) so it sits just inside the surface. The limb is torn off, not sawn: every layer's edge wanders in smooth waves (the fat layer is thick in
  places and thin in others, the skin's margin is retracted unevenly) and muscle bellies bulge out of the
  cut by different amounts. Round the edge each cut layer peels outward in a lip whose reach wanders, cloth
  further than skin, coloured from its own texture where it was cut (the jeans' blue, not the outfit's
  average) and bloodied at the root. Every cut is different; the severed piece's end is torn the same way.
  (All of the variation is smooth: random teeth, threads and shreds read as jaggies.)
- The anatomical bones (`GoreBones`) go with the limb. Their cut ends stick out of both the stump and the piece, with marrow showing in the cut face: the humerus from an elbow stump, the radius and ulna from the forearm.
- The cut limb's root bone is held still relative to its parent, so the stump's edge doesn't move.
- The stump bleeds.

Set `show_bones = true` to see the anatomical skeleton, for example in an x-ray view.

**Double-sided clothing:** game clothing is a single surface, normally drawn from the outside only, so a cut sleeve's inside would look see-through. With `double_sided` on (the default), skin and clothing materials are drawn from both sides.
- Cutting the upper arm after the forearm is already gone still works: the new piece gets a cap at the elbow.

On death, if the skeleton has a **PhysicalBoneSimulator3D**, the ragdoll starts automatically. You can create one in the editor (*Skeleton3D → Create Physical Skeleton*), or call `GoreRagdollBuilder.build(gore)` once the component has set up (after a frame). Hitboxes keep following the bones, so you can still hit the corpse. Each start places the ragdoll's bodies
on the character's pose at that moment (after a stopped ragdoll, as when a player comes round, they'd
otherwise start from where they last lay).

**Bodies come apart after death.** A round into a corpse severs as it would the living (at a joint it
passes through, with `can_sever`), and also wears down the limb it strikes: each takes
`corpse_limb_damage` (1.0) times the round's damage off that limb's health (`REGION_DEFAULTS`), and the
limb comes off at its root when it runs out. With the FPS rifle (55), a forearm or hand goes in one round,
an upper arm or thigh in two. The severed piece, its stump cap and the bone ends are placed on the body
as it lies: everything the component places from the skeleton uses the pose as drawn (`_pose()`, kept
from each skeleton update, after the ragdoll and any IK), not `get_bone_global_pose()`, which outside an
update is the animation's pose from before the modifiers (on a corpse, standing where it fell from).
`showcase/corpse_demo.tscn` films it.

## Hair and transparent clothing

The overlay also draws on hair and eyelashes. Hair cards work best with **alpha scissor** or **alpha blend + depth pre-pass**.

## Renderer notes

- **Forward+ / Mobile:** floor splats are real `Decal`s.
- **Compatibility:** decals aren't supported, so a flat textured quad is used instead.

## Limits to know about

- Clothing meshes get wounds too: blood shows on the clothes, and on the skin underneath where the skin is exposed.
- Up to **16 wounds per mesh**. When a 17th lands, the oldest disappears, and hits close to an existing wound enlarge it instead.
- A drip keeps the direction that was down at the moment of the hit. It doesn't re-flow if the limb later rotates.
- Caps are slightly domed discs fitted to the open edge, not a true boolean slice through the mesh.
- The bones and most organs are real anatomical meshes (BodyParts3D) fitted to the rig. A few parts are simple stand-ins: the carpals, the first two neck vertebrae, the top of the breastbone, the small intestine and the cerebellum. Turn off `anatomical_meshes` to use the fully procedural shapes instead.
- `anatomy.json` and `fracture.json` are read with `FileAccess`. When you export the game, add `*.json` to the export preset's non-resource files filter.
- The rest position is stored in the mesh's `CUSTOM0` channel. If one of your meshes already uses `CUSTOM0`, you'll get a warning.

## Internal hit volumes

`internal_model` on the `GoreComponent` sets what a round is tested against once it's inside a hitbox.

**Simple** (the default) uses these volumes, all inside the outer hitboxes, which stay as they are:
capsules, plus a box around each palm (`hand_box_hitboxes`; the fingers are left out):
- **Limb segments:** one cylinder each, around the segment's long bones: humerus; radius and ulna; femur;
  tibia and fibula. Each is fitted to the real bone meshes along the shaft and rides the limb. A round
  inside a cylinder strikes bone: the nearest real bone breaks and fragments are thrown. A round through
  the limb but outside the cylinder is muscle only.
- **Spinal column:** a cylinder over the vertebrae on each spine bone of the rig (lumbar, thoracic, upper
  thoracic, cervical), so it bends with the back. A round in it strikes the nearest vertebra: it breaks
  and the medical model takes a spinal injury. A cervical hit is fatal, and a thoracic or lumbar hit
  paralyses the legs.
- **Joints:** a sphere at each shoulder, elbow, wrist, hip, knee and ankle, 0.8 times the radius of the
  thinner hitbox meeting there. A round through a joint with at least `joint_sever_damage` (30)
  severs the limb at that joint, if the weapon can sever (`shoot(..., can_sever)`; the FPS rifle can't). The medical model logs an amputation (heavy bleeding until a tourniquet
  goes on, and a fracture). In this model bullets sever only at joints; cuts and blunt hits still wear
  a limb down through its region hp.
- **Organs:** an ellipsoid each for the left lung, right lung, heart, lower abdomen and brain, fitted to the
  organ meshes. The brain stays so head shots can still kill. The lower abdomen covers the small
  intestine, lower colon and bladder, and reports as `abdomen`, a serious internal bleed. A hit still
  opens a wound channel in the real organ underneath.
- **Knees:** the femur and tibia cylinders run on through the knee sphere, so a round through the knee
  strikes bone as well as severing the leg.
- **Other torso and skull bones** (ribs, cartilage, sternum, pelvis, skull) are still traced exactly,
  since they have no simple shape. Hand and foot bones aren't hit.

The shot report lists `joints` hit and the regions `severed`.

Simple tracing is cheaper (0.3 ms a shot) and easier to read and tune.

**Anatomical** traces every bone piece's and organ's triangles, as before.

The volumes show in the debug view: limb cylinders in white, joint spheres in cyan, organs in colour.

## Debug view: hitboxes and shots

Set `debug_show_hitboxes` on a `GoreComponent` (in the inspector or at runtime) to see its hitboxes. Every
hitbox capsule is drawn over the character, see-through and outlined. The colour shows the region:
- head: red;
- neck: orange;
- torso: yellow;
- upper arm: green;
- forearm: cyan;
- hand: blue;
- thigh: purple;
- calf: magenta;
- foot: pink.

Each capsule is labelled with its bone. Severed limbs drop out of the view.

The last shot is drawn too:
- the direct path to the box exit (yellow);
- the damage cone (cyan rings);
- a cross at each bone (white), cartilage (blue) and organ (red) the path passed through.

Other ways to turn it on:
- **All characters at once:** `GoreDebug.set_all(get_tree(), true)`.
- **In the FPS controller:** F3 cycles through three states: hitboxes and internal volumes, internal
  volumes only, off.
- **From the start:** run the game with the environment variable `GORE_DEBUG=1`.

`showcase/debug_demo.tscn` shows it on the range.

## The ribcage

The ribs join the sternum through the **costal cartilages**, as in a real chest. Ribs 1 to 7 reach
the sternum through their own cartilage. The cartilages of ribs 8 to 10 join the one above, and ribs 11
and 12 float free. The breastbone is in three parts: the manubrium, the body and the xiphoid process.

BodyParts3D 3.0, which the rest of the skeleton comes from, has no costal cartilages, manubrium or
xiphoid. `anatomy/bp3d_costal.py` takes them from BodyParts3D 4.3. That body is posed slightly
differently, so the script:
- aligns each 4.3 rib and the 4.3 sternum onto the 3.0 ones (ICP, 0.5 to 1.8 mm rms);
- moves each cartilage by a blend of its neighbouring bones' alignments, so it meets its rib and the
  sternum within a fraction of a millimetre.

Cartilage is drawn bluish white. Bullets punch through it: the trace and shot report list it under
`cartilage`, and it never shatters or throws fragments. The manubrium has fracture variants like the
body of the sternum.

## X-ray and cross-section views

`showcase/xray_section.gdshader` is an additive x-ray shader with an optional cut: a half-space
(cutaway) or a thin slab (CT-style slice). The showcase scene uses it when run with the `SECTION`
environment variable set to `full`, `coronal`, `sagittal` or `axial:<height in metres>`
(see `_apply_section()` in `showcase.gd`).

## Internal damage and the x-ray kill cam

```gdscript
# Gameplay only (no cinematic): what did the round hit inside?
var shot := GoreInternals.plan_shot(gore, entry_point, shot_dir, 0.6, 0.3)   # 30% chance to glance off dense bone
for h in shot.hits:
	GoreInternals.apply(gore, h, shot_dir)         # break the bone / open the organ (invisible until shown)
var r := GoreInternals.report(shot.hits)            # {lethal, damage_mult, bleed_mult, organs, bones}

# Or the full kill cam:
var kc := GoreKillCam.new()
add_child(kc)
kc.play(gore, muzzle_position, aim_point, 60.0)     # options: ricochet_chance, seed, deflect_hint, side
var report = await kc.finished
```

How it stays cheap:

- **Fractures are baked offline.** `anatomy/bp3d_fracture.py` (Blender) Voronoi-fractures 81 bones into 2–3
  variants each. Every variant has small splinter cells clustered round an impact point and a few big cells
  for the rest of the bone. Every character shares the same chunks, placed with the same per-bone fit as
  the intact bone.
- **A hit is a swap.** The variant whose impact point is nearest the hit replaces the intact piece. Splinters
  near the impact fly off kinematically, while the big pieces open slightly along the cracks. Nothing is
  simulated. This measured 0.4 ms per bone here.
- **The trace is cheap.** It checks each piece's bounding box, then runs a BVH segment test per candidate
  (`TriangleMesh`, cached per mesh). This measured 0.9 ms per shot through the chest, in GDScript.
- **Organ damage is a shader.** Up to 6 wound channels per organ (a capsule along the path) cut the surface
  open, back faces show wet tissue, and the tissue bulges briefly (temporary cavity).
- **Internals stay hidden** except during the kill cam, or when you show them.
- **The kill cam** slows `Engine.time_scale` to 0.02 and drives its own camera and effects on unscaled time.
  Health and dismemberment are held until the end. Then a lethal organ (heart, brain, aorta) kills, and the
  corpse ragdolls as time ramps back up. `cutaway` removes tissue between the camera and the bullet path so
  the damage behind ribs or skull can be seen.

Tune lethality in `GoreInternals.ORGAN_EFFECTS` and the ricochet bones in `RICOCHET_BONES`.

Engine notes, from testing on a 2-core machine with software rendering (lavapipe):

- **Use Jolt physics** (Project Settings → Physics → 3D → Physics Engine), which this project sets. With
  Godot Physics, a ragdoll that starts in some poses can blow up when time ramps back to normal speed. The
  ragdoll now also re-checks which parts overlap at the moment of death
  (`GoreRagdollBuilder.refresh_exceptions`), so arms resting on the thighs don't get shoved apart.
- **Shader compilation deadlock.** On that machine, Forward+ (Vulkan) deadlocked while compiling the kill
  cam's shaders. Raising `threading/worker_pool/max_threads` helped only sometimes. The Compatibility renderer
  ran fine, and the demo video was rendered with it. Real GPUs with more cores weren't tested.
- **Godot's triangle tests reject tiny triangles.** `TriangleMesh` and `Geometry3D` miss hits on
  millimetre-sized triangles because they use a fixed epsilon. The trace therefore builds its BVH at 100×
  scale.

## Wound cavities (voxel destruction)

With `cavities` on (the default), every round tears a real hole through the body: you can see into the
wound, through a through-and-through one, and, where the channel reaches them, the bones and organs that
are really inside. A corpse shot again and again is opened up: rounds close together merge into one
torn crater.

- **The voxels.** Each wound gets a small grid (16 x 16 x 24 voxels) laid along its channel, from 3.5 cm
  outside the entry to past the exit. The round removes tissue along a channel that stays narrow for the
  first part of the path and opens to the 2.5x exit (`bullet_wound_radii`), wandering with smooth noise,
  swelling in the middle of a long path through the trunk (the permanent cavity).
- **Bone blowout.** Where the round went through bone, the bone is laid open: a pocket round the
  strike, a trench along the bone's length (to its broken ends), and from there a wider blowout to the
  exit, plus 3 to 5 lobes torn round the exit. The bones and organs inside a cavity's box are made
  visible (they're hidden in the body otherwise), and with cavities on only the small splinters fly out
  (under 4% of the largest piece); the larger pieces in the path stay in the wound, shoved toward the
  exit and turned, so you see the shattered bone in it.
- **Bursting open.** A new wound starts as the narrow channel and tears open outward from its axis over
  `GoreCavity.OPEN_TIME` (0.2 s of game time, so slowly in the kill cam's slow motion). Each voxel also records whether it is inside
  the body, from the skin and clothing round the wound (between the shell's near and far side along
  the channel; under loose clothes the gap counts as body), so the walls never stand out past the skin.
- **The holes.** Opaque skin and clothing materials are swapped at setup for `gore_flesh.gdshader`, which
  draws them as their StandardMaterial3D did (albedo texture and colour, normal map, roughness,
  specular, both sides) and drops the surface wherever tissue is gone. The skin round each hole is torn,
  bloodied and wet; the inside of the shell next to a hole is raw. The wound overlay drops its paint
  there too. Hair, eyes and other transparent materials are left alone.
- **The walls.** Each cavity has a box riding the bone of the struck region nearest its channel. Its
  shader (`gore_cavity_wall.gdshader`) marches each view ray through the voxels and draws the torn
  surface it meets (wet muscle with fibres and clotted patches, yellow fat just under the skin), writing
  that depth, so the bones and organs inside sort against it. A ray draws only once it has gone through
  removed tissue: a ray meeting intact tissue first is behind unbroken skin. Overlapping cavities are
  taken into account.
- **Staying together.** The skin is cut against each cavity's box where its bone is that frame (the
  boxes go to the materials every frame), so the hole and its walls line up in any pose, a ragdoll's bent
  spine included. A severed piece keeps its look but not the body's cavities; cutting a limb off takes
  its cavities' walls with it.
- **Cost.** The voxels are filled on a worker thread (5 to 11 ms there on the slow test machine): on the
  main thread a hit costs about 0.1 ms, and the hole opens a frame or two later. Up to 16 cavities a
  body (`GoreCavity.MAX`), sharing one 3D texture atlas; the 17th reuses the oldest. The wall shader is
  compiled during loading (`GoreWarmup`).
- **Reading it back.** `GoreCavity.of(gore).removed_at(world_point)` says how much tissue is gone at a
  point (0..1), right after a hit; `flush()` finishes any carving under way.
- **Entry tearout.** With cavities on, an entry wound and a wound in clothing are the hole itself, its
  torn margin and the overlay's raw rim; an exit through skin keeps its torn lip and flaps round the
  hole, open in the middle.
- **Skin under the clothes.** The character is exported with its whole skin (`make_male.py` with
  `KEEP_SKIN=1`): MakeHuman normally deletes the skin that clothing covers, which left the body hollow
  under the shirt and jeans. The covered skin sits 5 mm inside the cloth so it never pokes through, and
  is marked in a vertex colour (red 0) so the hitboxes are still fitted to what you see. A hole through
  the shirt now shows skin round the torn cloth, then the flesh.

## Blood, torn tissue and arterial bleeding

For a bullet, use `shoot` with the hitbox the round struck:

```gdscript
var report := gore.shoot(hit.position, shot_dir, 60.0, hit.collider)
# report: organs (on the path), organs_cone (in the cavity), lethal, damage_mult,
#         bones_broken, part, medical (a one-line vitals summary)
```

How the shot is resolved:
- **The direct path** runs from the entry point to where the ray leaves the struck hitbox capsule
  (`hitbox_exit`), so the exit wound is on the far side of that box. Below `min_exit_damage` the round
  stays in the body (no exit wound, a shorter path).
- **The damage cone** opens from the entry wound (`bullet_entry_radius`, 1.2 cm) to the exit wound
  (`exit_wound_scale` × the entry, 2.5 by default). On a thin limb both wounds shrink together, so the
  ratio holds.
- **Organs** the direct path passes through are hit in full (wound channel, organ damage). Organs only
  inside the cone take a cavity injury (a lesser internal bleed in the medical model).
- **Bones break only when the direct path strikes them.** A bone that only reaches into the cone stays
  whole. A struck bone swaps to its pre-baked fracture, and its splinters, with any of its fragments that
  lie inside the cone, are blown out through the exit as debris that tumbles out and falls on through
  the floor (sideways at 1 to 2.8 m/s, `fragment_horizontal_speed` 0.35 of the full 3 to 8 m/s), freed 3 s later (`bone_fragments_land = true` on the GoreComponent makes them land and lie
  there instead, for `debris_lifetime`). A round between the ribs throws no fragments.
- **The wounds:** the entry, then the exit (an avulsion in the medical model when bone was struck).

`apply_through_shot(entry, exit, dir, damage, collider, has_exit)` does the same with an exit point you
choose. `apply_hit(..., exit_wound = true)` still adds a single wound by itself. The FPS controller and the
kill cam both resolve shots this way; in the kill cam each struck bone breaks as the bullet reaches it.

- **Entry:** a fine back-spatter mist and small droplets thrown back towards the shooter, and a small
  puncture with a raw lip.
- **Exit:** a cone of droplets of mixed sizes and shades, some stretched along their flight, plus mist and
  tissue fragments. The skin, or the clothing on top of it, tears into flaps that peel outward. Skin flaps
  show raw fat underneath; cloth flaps stay fabric but get darker and blood-soaked. In the middle is torn
  muscle and fat, with the dark wound channel at its centre. The flaps burst open over about 0.2 s.
- **Severe wounds in the neck, thigh or upper arm** (`ARTERIAL_REGIONS`), severed stumps, and kill-cam
  shots through the heart or aorta get a **pulsing arterial jet**. It spurts at heart rate and weakens as
  pressure drops, much faster once the character is dead. A dribble continues between beats.
  `gore.bleed_arterial(pos, normal, severity, seconds)` starts one directly.
- **Droplets that reach the ground leave small splats**, timed to when they land. The landing spots are
  worked out ballistically, with no physics.
- **In slow motion,** blood plays at `GoreBlood.slowmo_pace` (8%) of real speed instead of freezing.

Turn the torn tissue off with `show_tearout = false`. Everything uses CPU particles, so it looks the same
in Forward+ and Compatibility.

## Medical simulation (ACE3-style)

With `use_medical` on (the default), each character gets a `GoreMedical` node (`gore.medical`). The model
follows ACE3's medical system for Arma 3 (https://ace3.acemod.org/wiki/feature/medical-system). It is our
own implementation of ACE3's documented mechanics and numbers; no ACE3 code is used. It adds internal
organs on top.

- **Body parts:** head, body, left and right arm, left and right leg. Each holds its wounds, a tourniquet
  (limbs), and a fracture (limbs; can be splinted).
- **Wounds:** abrasion, avulsion, contusion, crush, cut, laceration, velocity, puncture. Each has a
  bleeding rate and pain that scale with its size. Bullets make velocity wounds, slow rounds that stay in
  make punctures, and an exit through struck bone is an avulsion.
- **Vitals, once a second:**
  - Blood volume starts at 6 L. Class II, III and IV haemorrhage begin below 5.1, 4.2 and 3.6 L, and
    death comes below 3 L.
  - Cardiac output is 95 mL × heart rate, and falls once blood volume is low.
  - Blood loss is the bleeding of the wounds (capped per body part) × cardiac output × 100 / peripheral
    resistance. It never exceeds what the heart pumps.
  - Blood pressure is cardiac output × resistance.
  - Heart rate rises with pain, low oxygen and blood loss, and moves with medication.
  - SpO2 follows breathing and circulation.
- **States:**
  - **Unconscious:** caused by heavy bleeding, low blood volume, low oxygen or severe pain. A stable patient
    wakes with a 5% chance every 15 s.
  - **Cardiac arrest:** caused by class IV haemorrhage, a heart rate outside 20–220, collapsed pressure,
    hypoxia, a heart wound or an overdose. Death follows after 300 s unless CPR restores a rhythm (40% per
    round).
  - **Dead:** below 3 L of blood, a brain or cervical-spine hit, or overwhelming trauma.
- **Organs:**
  - Heart → arrest.
  - Brain → dead.
  - Lungs or trachea → oxygen falls.
  - Aorta, liver, spleen, kidneys and others → internal bleeding that bandages can't stop (`surgery()` can).
  - Thoracic or lumbar spine → legs paralysed.
- **Gameplay hooks:** `limping()`, `can_sprint()`, `aim_sway()`, `is_conscious()`, and the signals
  `state_changed`, `wounded`, `fractured` and `died`. Unconscious or in arrest, the character goes limp
  (ragdoll). It dies when the simulation says so, not from `health`.
- **Treatment:**
  - `bandage(part, "field_dressing" | "basic" | "packing" | "elastic" | "quikclot")`; dressed wounds may
    reopen.
  - `apply_tourniquet(part)` and `remove_tourniquet(part)`; it starts to hurt after 2 minutes.
  - `splint(part)`.
  - `give("morphine" | "epinephrine" | "adenosine" | "painkillers")`; overdoses risk arrest.
  - `iv("blood" | "plasma" | "saline", litres)`.
  - `set_cpr(true)`.
  - `surgery()`.

`GoreMedicalHUD` draws a patient's body diagram (bleeding, tourniquets, fractures), vitals and log. Tests:
`gore/tests/test_medical.gd`.

## Inventory and medical equipment

Treatment needs equipment, and the equipment runs out. `GoreInventory` holds item counts under a weight
limit, and its `ITEMS` table is ACE3's medical kit:
- bandages: basic, field dressing, packing, elastic, QuikClot;
- tourniquet;
- splint;
- autoinjectors: morphine, epinephrine, adenosine;
- painkillers;
- IV bags: blood 250/500/1000 mL, plasma, saline;
- surgical kit (30 sutures);
- personal aid kit.

Add your own items with `GoreInventory.register_item`.

`GoreMedic` carries out treatments (`GoreMedic.TREATMENTS`):
- **Time:** each takes time, 3 s for pills up to 20 s for field surgery. `speed` makes a trained medic faster.
- **Checks:** a treatment only starts if it makes sense. You can't splint an unbroken limb, bandage
  where there's no open wound, put a tourniquet on the torso, or use a personal aid kit before the
  bleeding is stopped. `check()` says why not.
- **Equipment:** the item is used up when the treatment finishes. It comes from the medic's
  inventory, then the patient's own kit (`patient_items_first` reverses that). A cancelled treatment
  uses nothing.
- **Reusable items:** a removed tourniquet goes back in the pouch. The surgical kit uses one suture per
  stitched wound.
- **Surgical kit:** *stitch* closes dressed wounds so they can't reopen; *field surgery* stops
  internal bleeding.
- **Personal aid kit:** treats a stable patient fully.

Every `GoreComponent` character carries `medical_loadout` in `gore.inventory` (by default 2 field
dressings, a tourniquet and morphine). `GorePickup` is a supply crate.

```gdscript
var medic := GoreMedic.new()
medic.inventory = my_inventory
add_child(medic)
var why := medic.begin(target.medical, target.inventory, "left_leg", "tourniquet")   # "" = started
```

## Ragdoll joint limits

Each joint is a 6-DOF joint whose X axis is the joint's flexion axis, set from the rig in its rest pose.
Its range is in `GoreRagdollBuilder.JOINTS`, as [extension, flexion, adduction, abduction, twist]. For
example, knees bend 0–140° backwards only, and hips flex 110° but extend only 15°. Measured with
`tests/test_ragdoll.gd`:

- **Flexion and extension are held for every joint.** The knees stayed within 0–125° and the hips and
  shoulders within their ranges. Under load (a straight arm or leg taking the body's weight), joints give up
  to about 10° past the limit. That's about the same as normal elbow and knee hyperextension.
- **Knees and elbows are true hinges.** Side-bend and twist stayed under about 4°.
- **Side-bend and twist on hips, shoulders, wrists, ankles, neck and spine are approximate.** Jolt
  (through Godot's joint interface) limits those two together as one symmetric cone. That cone blends them
  when the joint is strongly flexed, and it can't do asymmetric side-bend, so abduction gets the average of
  its two sides. With random 6 rad/s kicks to every limb, they overshot by up to about 20°. They held in
  ordinary falls.
- **Ankles** are limited to 20° of dorsiflexion, so with the body's weight on the feet they stop at a
  realistic 30–35°.
- **Build the ragdoll with the character in its rest pose.** Limits are measured from the pose it's built
  in.

This project sets Jolt's solver to 24 velocity and 8 position steps. Fewer steps let locked axes slip
noticeably.

## Performance

Set `GORE_PROFILE=1` in the environment to print how long each character's setup and each cut take.
These were measured on a slow 2-core test machine with no GPU:

| | Before | Now |
|---|---|---|
| Severing a forearm / thigh | 660 / 570 ms | 18 / 14 ms (torn caps on both ends) |
| Decapitation | not measured | 35 ms |
| An ordinary hit | 0.3–4 ms | 0.3–4 ms |
| First hit of the session (CPU) | ~180 ms | 3–8 ms (moved to loading) |
| Frame after the first shot (software renderer, normal frame 131 ms) | 1,100 ms | 166 ms |

**Hitboxes** (`gore/tests/bench_hitboxes.gd`, same machine):
- **One character:** 20 outer hitboxes (18 capsules, 2 palm boxes) and 29 inner volumes (12 cylinders,
  12 joint spheres, 5 organ ellipsoids).

| | Time |
|---|---|
| Ray cast against the outer hitboxes | 0.001 ms |
| Exit point of the struck hitbox | 0.002 ms |
| Inside the body, simple volumes | 0.09 ms average, 0.25 ms worst |
| Inside the body, anatomical triangles | 0.17 ms average, 0.41 ms worst |
| A whole shot (wounds, fractures, fragments, blood, torn tissue, medical) | 1.8 ms median, 7.5 ms worst |
| Hitboxes following animated bones | ~0.18 ms per character per frame |
| Building the volumes (first shot, or prewarm) | ~130 ms, once per character |

Most of a shot's cost is the effects, not the hitboxes. The per-frame cost is the hitbox bodies that ride
the bones. With 4 animated characters, the whole gore system added about 3 ms a frame to the plain
characters' 2.3 ms, and the hitboxes were about 0.7 ms of that.

What changed:

- **Severing works on the limb, not the whole mesh.** At load, each mesh gets topology tables:
  - welded vertex IDs, so UV seams don't split edges and edges have integer keys;
  - for each bone, the vertices it moves;
  - for each vertex, the triangles that use it.

  A cut only visits the limb's vertices and the band of triangles around the cut. Cut triangles are
  collapsed to zero area rather than deleted, so the tables stay valid for later cuts. This costs about
  25 ms per character at load.
- **Prewarm** (`prewarm`, on by default). In the frames after a character is set up, it:
  - loads the internals and fracture data;
  - builds the trace structures for every bone and organ;
  - samples the surface colours;
  - builds the torn-tissue meshes;
  - compiles shaders with `GoreWarmup`, which draws every effect material, and each character's materials
    the way a severed piece draws them, in front of the camera for a few frames.

  Without this, the first shot paid for all of it.
- **All blood, including drips, uses CPU particles,** so no particle shaders compile mid-fight.
- **Spawn characters from the imported scene** (`load("res://x.glb").instantiate()`), not by parsing the
  `.glb` at runtime with `GLTFDocument`. Parsing the 23 MB file took about 400 ms per character.

Remaining costs to keep in mind:
- **Setup:** each character takes about 100 ms to set up. Spawn characters during loading or behind a
  fade, not mid-fight.
- **Particles:** a burst of 500 or more blood particles per exit wound is simulated on the CPU. If you have
  many simultaneous shooters, lower the counts in `GoreBlood.spray`.
