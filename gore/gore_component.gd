## Hit-location gore for a skinned character (built for MakeHuman / MPFB exports, but
## works with most humanoid rigs, including Mixamo-style bone names).
##
## Add this node anywhere inside your character scene. On start it:
##   * bakes each vertex's rest position into the mesh (CUSTOM0) so wounds stick to the body,
##   * puts the gore overlay shader on the skinned meshes (your materials are untouched),
##   * builds capsule hitboxes on the bones, sized from the mesh itself,
##   * adds a skeleton modifier that hides severed limbs.
##
## Then call apply_hit() from your weapons. See README.md.
class_name GoreComponent
extends Node

signal hit_registered(region: StringName, bone_name: StringName, damage: float, wound_type: int)
signal region_severed(region: StringName)
signal died
## A round passed into the body (after its effects): where it entered, its direction, its damage and
## what it did (GoreInternals report, see apply_through_shot). Animation uses it for hit reactions.
signal shot_resolved(entry: Vector3, dir: Vector3, damage: float, report: Dictionary)

enum WoundType { BULLET, SLASH, BLUNT }

const OVERLAY_SHADER := preload("gore_overlay.gdshader")
const MAX_WOUNDS := 16
const MIN_HITBOX_VERTS := 12
const CAP_BINS := 32
## Caps are shrunk to this fraction of the measured outline so they sit inside the surface.
const CAP_INSET := 0.96

## Per body region: damage multiplier, limb health before it is severed (-1 = never), severable.
const REGION_DEFAULTS := {
	"head": {"mult": 2.5, "hp": 60.0, "severable": true},
	"neck": {"mult": 1.8, "hp": -1.0, "severable": false},
	"torso": {"mult": 1.0, "hp": -1.0, "severable": false},
	"arm_upper": {"mult": 0.8, "hp": 70.0, "severable": true},
	"arm_lower": {"mult": 0.7, "hp": 50.0, "severable": true},
	"hand": {"mult": 0.5, "hp": 30.0, "severable": true},
	"leg_upper": {"mult": 0.9, "hp": 90.0, "severable": true},
	"leg_lower": {"mult": 0.8, "hp": 60.0, "severable": true},
	"foot": {"mult": 0.6, "hp": 35.0, "severable": true},
}
## How much limb damage each wound type does (bullet, slash, blunt). Slashes sever fastest.
const TYPE_LIMB_MULT := [1.0, 1.7, 0.5]
## Regions with major arteries: a severe wound here bleeds in pulsing spurts.
const ARTERIAL_REGIONS := ["neck", "leg_upper", "arm_upper"]

## Bones whose names contain any of these never get their own hitbox; their vertices count
## towards the nearest parent bone that does.
const EXCLUDE_KEYWORDS := [
	"finger", "thumb", "index", "middle", "ring", "pinky", "metacarpal", "toe", "ball",
	"eye", "jaw", "tongue", "teeth", "tooth", "twist", "root", "breast", "special",
	"levator", "oris", "orbicularis", "temporalis", "risorius", "nose", "cheek", "brow",
	"lid", "lip", "ik_", "_ik", ".ik", "pole", "target", "prop", "weapon", "socket", "corrective",
]

@export_group("Setup")
## Leave empty to use the first Skeleton3D found under this node's parent.
@export var skeleton: Skeleton3D
## Leave empty to use every skinned MeshInstance3D under the skeleton.
@export var meshes: Array[MeshInstance3D] = []
## Physics layer the hitboxes live on. Your weapon raycasts must include it; your
## character's movement capsule and ragdoll bones should NOT collide with it.
@export_flags_3d_physics var hitbox_layer: int = 1 << 5
## Debug view: draws every hitbox over the character (see-through, coloured by region, with bone
## names) and the last shot's path, cone and hits (GoreDebug). Toggle at runtime; F3 in FPSPlayer
## toggles all characters; GORE_DEBUG=1 starts with it on.
## Hands get a box hitbox around the palm (fingers excluded) instead of a capsule.
@export var hand_box_hitboxes := true
@export var debug_show_hitboxes := false:
	set(v):
		debug_show_hitboxes = v
		if is_inside_tree():
			_update_debug()

## Generate an anatomical skeleton (see GoreBones): cut limbs and stumps show real bone ends.
@export var anatomical_bones := true
## Use the real bone and organ meshes in anatomy/ (BodyParts3D) instead of procedural shapes.
@export var anatomical_meshes := true
@export_file("*.glb") var anatomy_glb := "res://gore/anatomy/anatomy.glb"
@export_file("*.json") var anatomy_json := "res://gore/anatomy/anatomy.json"
## Show the anatomical skeleton (e.g. for an x-ray view). Normally it's hidden inside the body.
@export var show_bones := false:
	set(v):
		show_bones = v
		for info in _bones.values():
			if is_instance_valid(info.node):
				(info.node as Node3D).visible = v
## Clothing and skin are drawn from both sides, so the inside of a cut sleeve shows fabric
## instead of a see-through hole.
@export var double_sided := true

@export_group("Health")
@export var max_health := 100.0
## Starts the PhysicalBoneSimulator3D under the skeleton on death, if there is one.
@export var ragdoll_on_death := true

@export_group("Gore")
@export var enable_dismemberment := true
## Multiplies wound sizes, spurts and splats.
@export var gore_scale := 1.0
## How long a wound keeps dripping at full severity, in seconds.
@export var bleed_seconds := 8.0
@export var blood_color := Color(0.27, 0.008, 0.008)
## What floor splats and severed limbs land on.
@export_flags_3d_physics var ground_mask: int = 1
## Physics layer severed limbs are put on.
@export_flags_3d_physics var debris_layer: int = 1 << 6
@export var max_floor_splats := 40
@export var floor_splat_lifetime := 90.0
@export var debris_lifetime := 120.0
## Bone fragments blown out of the body collide with the ground and lie there (true), or pass through
## it and are freed a few seconds later (false: nothing piles up, and they cost no physics contacts).
@export var bone_fragments_land := false
## Scales the bone fragments' horizontal speed out of the exit (1 = 3 to 8 m/s along the shot).
@export_range(0.0, 1.0) var fragment_horizontal_speed := 0.35
@export var max_active_bleeds := 12
## Torn skin, clothing and tissue at bullet wounds (GoreTearout).
@export var show_tearout := true
## Bullet wounds: radius of the entry wound (metres, before gore_scale). The exit wound is
## exit_wound_scale times larger, and bones inside the cone between the two break and are blown out
## through the exit.
@export var bullet_entry_radius := 0.012
@export var exit_wound_scale := 2.5
## Below this damage a round stays in the body (no exit wound).
@export var min_exit_damage := 20.0
## What a round is tested against inside the body.
##   SIMPLE: a cylinder per major limb bone and an ellipsoid each for the lungs, heart, lower abdomen
##     and brain (GoreVolumes); the torso and skull bones are traced exactly.
##   ANATOMICAL: every bone piece's and organ's triangles.
@export_enum("Simple", "Anatomical") var internal_model := 0
## Simple model: a round through a limb joint (shoulder, elbow, wrist, hip, knee, ankle) with at least
## this much damage severs the limb there. Bullets sever only at joints; cuts and blunt hits still wear
## a limb down (REGION_DEFAULTS hp).
@export var joint_sever_damage := 30.0
## On a corpse, how much of a round's damage wears down the limb it strikes (each limb has its health in
## REGION_DEFAULTS): at 1, a 55-damage round takes a forearm off in one shot and a thigh in two.
@export var corpse_limb_damage := 1.0

@export_group("Medical")
## Simulate the character's health ACE3-style (GoreMedical): wounds bleed, blood volume, heart
## rate, blood pressure, pain, unconsciousness, cardiac arrest, fractures, treatment. When on, the
## character dies when the simulation says so (not from `health`).
@export var use_medical := true
## Scales hit damage into the medical model's trauma units (a rifle round through a limb ~ 1).
@export var medical_damage_scale := 1.0 / 50.0
## The medical kit this character carries (item id -> count): a medic can use it to treat them, or
## take it once they're down (see GoreInventory, FPSPlayer.interact).
@export var medical_loadout := {"field_dressing": 2, "tourniquet": 1, "morphine": 1}
## After setup, do the one-time work the first hit would otherwise pay for (loading the internals
## and fracture data, building collision structures, compiling effect shaders), spread over a few
## frames. Turn off to keep it lazy.
@export var prewarm := true

var health: float
var is_dead := false

var _ready_done := false
var _time := 0.0
var _mesh_data: Array[Dictionary] = []
var _bone_base: Array[String] = []        # region base name per bone ("" = none)
var _bone_region: Dictionary = {}          # hitbox bone -> region StringName
var _hitbox_owner := PackedInt32Array()    # any bone -> hitbox bone that owns it, or -1
var _hitbox_bodies: Dictionary = {}        # hitbox bone -> StaticBody3D
var _hitbox_radius: Dictionary = {}        # hitbox bone -> capsule radius
var _region_root: Dictionary = {}          # region -> top-most bone of that region
var _region_hp: Dictionary = {}
var _severed: Dictionary = {}              # severed root bone -> true
var _attachments: Dictionary = {}          # bone -> BoneAttachment3D
var _bleeds: Array[Dictionary] = []        # {id, bone}
var _splats: Array[int] = []              # instance ids
var _modifier: GoreDismemberModifier
var _drop_mesh: SphereMesh
var _flesh_mat: StandardMaterial3D
var _cap_mat: StandardMaterial3D
var _bones: Dictionary = {}                 # bone -> GoreBones info
var _stump_nodes: Dictionary = {}           # bone -> instance ids of caps/stubs attached to it
var _cut_points := PackedVector3Array()     # world positions of the current cut's open edge
var _last_wound_mesh: MeshInstance3D        # outermost mesh the last wound landed on
var medical: GoreMedical                    # the medical simulation (use_medical)
var inventory: GoreInventory                # what the character carries (use_medical)
var _medical_quiet := false                 # apply_hit inside a through-shot: the shot reports to medical
var _limp := false
var _split: Array = []                      # the current cut's _limb_split()
var _surface_colors := {}                   # material instance id -> average colour

static var _splat_texture: Texture2D


func _ready() -> void:
	health = max_health
	add_to_group(&"gore_components")
	if OS.get_environment("GORE_DEBUG") not in ["", "0"]:
		debug_show_hitboxes = true
	_setup.call_deferred()
	_update_debug()


var _debug: GoreDebug


func _update_debug() -> void:
	if debug_show_hitboxes and _debug == null:
		_debug = GoreDebug.new()
		_debug.gore = self
		add_child(_debug)
	elif not debug_show_hitboxes and _debug != null:
		_debug.queue_free()
		_debug = null


func _process(delta: float) -> void:
	if not _ready_done:
		return
	_time += delta
	for md in _mesh_data:
		(md.material as ShaderMaterial).set_shader_parameter("time_now", _time)


# --------------------------------------------------------------------------------------
# Public API
# --------------------------------------------------------------------------------------

## Returns the GoreComponent that owns a collider from a raycast/shape hit, or null.
static func from_collider(collider: Object) -> GoreComponent:
	if collider and collider.has_meta("gore_component"):
		return collider.get_meta("gore_component") as GoreComponent
	return null


## Register a hit.
## world_pos / world_normal: where the hit landed (e.g. from intersect_ray()).
## hit_collider: the collider you hit, so the exact bone is known. If null, the nearest bone is used.
## swing_dir: for slashes, the world direction the blade was moving (sets the cut's angle).
func apply_hit(world_pos: Vector3, world_normal: Vector3, damage: float,
		wound_type: int = WoundType.BULLET, hit_collider: Object = null,
		swing_dir: Vector3 = Vector3.ZERO, exit_wound := false) -> void:
	if not _ready_done:
		return
	var bone := -1
	if hit_collider and hit_collider.has_meta("gore_bone") and hit_collider.get_meta("gore_component") == self:
		bone = int(hit_collider.get_meta("gore_bone"))
	else:
		bone = _nearest_hitbox_bone(world_pos)
	if bone < 0 or _is_severed(bone):
		return

	var region: StringName = _bone_region[bone]
	var cfg: Dictionary = REGION_DEFAULTS[_region_base(region)]
	var dmg: float = damage * float(cfg.mult)
	var sev := clampf(damage / 50.0, 0.25, 1.0)
	var normal := world_normal.normalized() if world_normal.length() > 0.01 else Vector3.UP

	var wound_r := -1.0
	var aspect := 1.0
	var long_axis := Vector3.ZERO
	if wound_type == WoundType.BULLET:
		var radii := bullet_wound_radii(bone)
		wound_r = radii.y if exit_wound else radii.x
		# No two wounds alike: an oval (a slit-like, lopsided tear at an exit, where the round is
		# yawing) along a random direction across the surface.
		aspect = randf_range(1.3, 2.0) if exit_wound else randf_range(1.05, 1.35)
		long_axis = normal.cross(Vector3(randf_range(-1, 1), randf_range(-1, 1), randf_range(-1, 1))).normalized()
		wound_r /= sqrt(aspect)   # same area as the round wound, stretched
	world_pos = _add_wound(world_pos, normal, bone, sev, wound_type, swing_dir, wound_r, aspect, long_axis,
			exit_wound and wound_type == WoundType.BULLET)
	if wound_type != WoundType.BLUNT:
		var blood := GoreBlood.of(self)
		if wound_type == WoundType.SLASH:
			blood.spray(world_pos, normal, sev, "slash", swing_dir)
		else:
			blood.spray(world_pos, normal, sev, "exit" if exit_wound else "entry")
			if show_tearout:
				var r := wound_r * 0.4   # the torn hole inside the wound's stain
				var cloth := _is_clothing(_last_wound_mesh)
				GoreTearout.spawn(self, bone, world_pos, normal, r, exit_wound, _surface_color(_last_wound_mesh), cloth,
						long_axis, aspect)
		_start_bleed(bone, world_pos, sev, bleed_seconds * sev)
		_spawn_floor_splat(world_pos, sev, 0.35)
		if sev >= 0.6 and ARTERIAL_REGIONS.has(_region_base(_bone_region[bone])):
			blood.arterial(bone, world_pos, normal, sev, bleed_seconds * 0.75)

	hit_registered.emit(region, skeleton.get_bone_name(bone), dmg, wound_type)

	if not is_dead:
		health -= dmg
	if medical and not _medical_quiet:
		var part := body_part(bone)
		var tdmg := damage * float(cfg.mult) * medical_damage_scale
		match wound_type:
			WoundType.BULLET:
				medical.add_wound(part, "velocity" if damage >= min_exit_damage else "puncture",
						clampf(wound_r / 0.05, 0.1, 1.0) if wound_r > 0.0 else sev, tdmg)
			WoundType.SLASH:
				medical.add_wound(part, "laceration" if sev > 0.5 else "cut", sev, tdmg)
			_:
				medical.add_wound(part, "crush" if sev > 0.7 else "contusion", sev, tdmg)

	var bullet_at_joints := wound_type == WoundType.BULLET and internal_model == 0 and _medical_quiet
	if _region_hp.has(region) and not (exit_wound and wound_type == WoundType.BULLET) and not bullet_at_joints:
		# (A bullet's exit is the same round: it counts against the limb once, at the entry.)
		_region_hp[region] = float(_region_hp[region]) - damage * float(TYPE_LIMB_MULT[wound_type])
		if float(_region_hp[region]) <= 0.0 and enable_dismemberment and bool(cfg.severable):
			sever_region(region, -normal * (1.0 + damage * 0.04))

	if health <= 0.0 and not is_dead and medical == null:
		_die()


## Cut off a region ("arm_lower_l", "head", ...) right now.
func sever_region(region: StringName, fling := Vector3.ZERO) -> void:
	if not _ready_done or not _region_root.has(region):
		return
	var root: int = _region_root[region]
	if _is_severed(root):
		return

	# The whole subtree, including parts already cut off: triangles left straddling an earlier
	# cut further down are still skinned to those bones and must go with this limb.
	var bone_set := _collect_subtree(root)
	var root_pose := _pose(root)
	var joint_world := skeleton.global_transform * root_pose.origin
	var bone_dir := (skeleton.global_basis * root_pose.basis.y).normalized()
	var radius: float = _hitbox_radius.get(root, 0.05)
	# The cut is at the joint: use the thinner of the two limbs that meet there.
	var parent_hb := _hitbox_owner[skeleton.get_bone_parent(root)] if skeleton.get_bone_parent(root) >= 0 else -1
	if _hitbox_radius.has(parent_hb):
		radius = minf(radius, _hitbox_radius[parent_hb])

	var _prof := OS.get_environment("GORE_PROFILE") != ""
	var _t := Time.get_ticks_usec()
	_split = _limb_split(bone_set)
	var _t_split := Time.get_ticks_usec() - _t
	_cut_points = _cut_edge_points(bone_set, root)
	var _t_edge := Time.get_ticks_usec() - _t - _t_split
	_build_severed_piece(bone_set, joint_world, bone_dir, radius, fling)
	var _t_piece := Time.get_ticks_usec() - _t - _t_split - _t_edge

	# Hold the cut bone where it is relative to its parent, so the stump's open edge stays put.
	_modifier.freeze(root, skeleton.get_bone_pose(root))
	_remove_triangles(bone_set)
	_split = []
	if _prof:
		printerr("sever %s: split %.1f, edge %.1f, piece %.1f, remove %.1f ms" % [region, _t_split / 1000.0, _t_edge / 1000.0,
				_t_piece / 1000.0, (Time.get_ticks_usec() - _t - _t_split - _t_edge - _t_piece) / 1000.0])
	_severed[root] = true
	for b in bone_set:
		if _bones.has(b):
			var bn: Node = _bones[b].node
			if is_instance_valid(bn):
				bn.queue_free()
			_bones.erase(b)
	# Ragdoll bones of the severed limb would keep colliding invisibly.
	for pb in skeleton.find_children("*", "PhysicalBone3D", true, false):
		if bone_set.has((pb as PhysicalBone3D).get_bone_id()):
			pb.queue_free()
	for b in bone_set:
		if _hitbox_bodies.has(b):
			(_hitbox_bodies[b] as Node).queue_free()
			_hitbox_bodies.erase(b)
	for i in range(_bleeds.size() - 1, -1, -1):
		if bone_set.has(_bleeds[i].bone):
			var n := instance_from_id(_bleeds[i].id) as Node
			if n:
				n.queue_free()
			_bleeds.remove_at(i)

	var parent := skeleton.get_bone_parent(root)
	if parent >= 0:
		var att := _get_attachment(parent)
		var cap := _fitted_cap_for_joint(root, 1.0, radius)
		att.add_child(cap)
		if cap.has_meta("world_frame"):
			cap.global_transform = cap.get_meta("world_frame")
		else:
			cap.global_transform = Transform3D(_basis_from_up(bone_dir), joint_world)
		_track_stump(parent, cap)
		# The parent's bone ends stick out of the stump, past the cap.
		if _bones.has(parent):
			var pw := skeleton.global_transform * _pose(parent)
			for e in _bones[parent].dist:
				var sw := pw * Transform3D(Basis.IDENTITY, e[0])
				var stub := GoreBones.make_stub(float(e[1]), 0.03, _stub_out(sw, cap))
				att.add_child(stub)
				stub.global_transform = sw
				_track_stump(parent, stub)
		_start_bleed(parent, joint_world, 1.0, bleed_seconds * 2.0)
	_cut_points = PackedVector3Array()
	GoreBlood.of(self).spray(joint_world, bone_dir, 1.0, "exit")
	if parent >= 0:
		GoreBlood.of(self).arterial(parent, joint_world, bone_dir, 1.0, bleed_seconds)
	_spawn_floor_splat(joint_world, 1.0, 0.4)

	region_severed.emit(region)
	if _region_base(region) == "head" and not is_dead:
		health = 0.0
		_die()


## Remove all wounds (e.g. when respawning). Severed limbs are not restored.
func clear_wounds() -> void:
	for md in _mesh_data:
		(md.wounds as Array).clear()
		_upload_wounds(md)


func get_region_health(region: StringName) -> float:
	return float(_region_hp.get(region, -1.0))


func get_regions() -> Array:
	return _region_root.keys()


# --------------------------------------------------------------------------------------
# Setup
# --------------------------------------------------------------------------------------

func _setup() -> void:
	var _t0 := Time.get_ticks_usec()
	if skeleton == null:
		skeleton = _find_skeleton(get_parent())
	if skeleton == null:
		push_error("GoreComponent: no Skeleton3D found. Set the 'skeleton' property.")
		return
	if meshes.is_empty():
		for n in skeleton.find_children("*", "MeshInstance3D", true, false):
			var mi := n as MeshInstance3D
			if mi.mesh and mi.mesh.get_surface_count() > 0 \
					and (mi.mesh.surface_get_format(0) & Mesh.ARRAY_FORMAT_BONES):
				meshes.append(mi)
	if meshes.is_empty():
		push_error("GoreComponent: no skinned meshes found under %s." % skeleton.name)
		return

	for mi in meshes:
		_prepare_mesh(mi)
	_build_bone_tables()
	_build_hitboxes()

	if anatomical_bones:
		_bones = GoreBones.build(self, show_bones)

	_modifier = GoreDismemberModifier.new()
	_modifier.name = "GoreDismemberModifier"
	skeleton.add_child(_modifier)
	skeleton.skeleton_updated.connect(_on_skeleton_updated)

	_drop_mesh = SphereMesh.new()
	_drop_mesh.radius = 0.006 * gore_scale
	_drop_mesh.height = 0.012 * gore_scale
	_drop_mesh.radial_segments = 6
	_drop_mesh.rings = 3
	var drop_mat := StandardMaterial3D.new()
	drop_mat.albedo_color = blood_color
	drop_mat.roughness = 0.15
	_drop_mesh.material = drop_mat

	_flesh_mat = StandardMaterial3D.new()
	_flesh_mat.albedo_color = blood_color.darkened(0.25)
	_flesh_mat.roughness = 0.3

	if _splat_texture == null:
		_splat_texture = _make_splat_texture()
	if use_medical and medical == null:
		medical = GoreMedical.new()
		add_child(medical)
		medical.state_changed.connect(_on_medical_state)
		inventory = GoreInventory.new()
		inventory.name = "Inventory"
		inventory.loadout = medical_loadout.duplicate()
		add_child(inventory)
	_ready_done = true
	if OS.get_environment("GORE_PROFILE") != "":
		printerr("GoreComponent setup: %.0f ms" % ((Time.get_ticks_usec() - _t0) / 1000.0))
	if prewarm:
		_prewarm.call_deferred()


## Spreads the first hit's one-time costs over a few frames after the character is set up.
func _prewarm() -> void:
	var tree := get_tree()
	await tree.process_frame
	if not is_instance_valid(self) or not is_inside_tree():
		return
	GoreInternals.ensure(self)
	await tree.process_frame
	var n := 0
	var nodes: Array[MeshInstance3D] = GoreInternals.bone_nodes(self)
	nodes.append_array(GoreInternals.organ_nodes(self))
	for mi in nodes:
		if is_instance_valid(mi) and mi.mesh:
			GoreInternals._tri_mesh(mi.mesh)
			GoreInternals._sample_verts(mi.mesh)
		n += 1
		if n % 30 == 0:
			await tree.process_frame
	for md in _mesh_data:
		_surface_color(md.mi)
		for surf in md.surfaces:
			_albedo_image(surf.get("material"))    # (sampled for the colour of a torn edge)
	GoreTearout._ensure_meshes()
	await tree.process_frame
	GoreWarmup.warm(self)


func _find_skeleton(from: Node) -> Skeleton3D:
	if from == null:
		return null
	if from is Skeleton3D:
		return from
	var found := from.find_children("*", "Skeleton3D", true, false)
	return found[0] as Skeleton3D if found.size() > 0 else null


## Rebuild the mesh with each vertex's rest position in CUSTOM0, and cache the data
## needed to cut limbs out of it later.
func _prepare_mesh(mi: MeshInstance3D) -> void:
	var src := mi.mesh
	var surf_count := src.get_surface_count()
	var overrides := []
	for s in surf_count:
		overrides.append(mi.get_surface_override_material(s))

	var am := ArrayMesh.new()
	var bs_values := []
	if src is ArrayMesh:
		var sam := src as ArrayMesh
		for i in sam.get_blend_shape_count():
			am.add_blend_shape(sam.get_blend_shape_name(i))
			bs_values.append(mi.get_blend_shape_value(i))
		am.blend_shape_mode = sam.blend_shape_mode
		am.custom_aabb = sam.custom_aabb

	var surfaces := []
	for s in surf_count:
		var arrays := src.surface_get_arrays(s)
		var fmt: int = src.surface_get_format(s)
		var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		if fmt & Mesh.ARRAY_FORMAT_CUSTOM0:
			push_warning("GoreComponent: %s surface %d already uses CUSTOM0; it will be replaced." % [mi.name, s])
		var custom := PackedFloat32Array()
		custom.resize(verts.size() * 4)
		for i in verts.size():
			var v := verts[i]
			custom[i * 4] = v.x
			custom[i * 4 + 1] = v.y
			custom[i * 4 + 2] = v.z
			custom[i * 4 + 3] = 1.0
		arrays[Mesh.ARRAY_CUSTOM0] = custom

		var flags := Mesh.ARRAY_CUSTOM_RGBA_FLOAT << Mesh.ARRAY_FORMAT_CUSTOM0_SHIFT
		var wpv := 4
		if fmt & Mesh.ARRAY_FLAG_USE_8_BONE_WEIGHTS:
			flags |= Mesh.ARRAY_FLAG_USE_8_BONE_WEIGHTS
			wpv = 8
		am.add_surface_from_arrays(src.surface_get_primitive_type(s), arrays,
				src.surface_get_blend_shape_arrays(s), {}, flags)
		am.surface_set_material(s, src.surface_get_material(s))
		if src is ArrayMesh:
			am.surface_set_name(s, (src as ArrayMesh).surface_get_name(s))

		var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX] if arrays[Mesh.ARRAY_INDEX] != null else PackedInt32Array()
		if indices.is_empty():
			indices.resize(verts.size())
			for i in verts.size():
				indices[i] = i
		surfaces.append({
			"primitive": src.surface_get_primitive_type(s),
			"verts": verts,
			"normals": arrays[Mesh.ARRAY_NORMAL] if arrays[Mesh.ARRAY_NORMAL] != null else PackedVector3Array(),
			"uvs": arrays[Mesh.ARRAY_TEX_UV] if arrays[Mesh.ARRAY_TEX_UV] != null else PackedVector2Array(),
			"indices": indices,
			"bones": arrays[Mesh.ARRAY_BONES] if arrays[Mesh.ARRAY_BONES] != null else PackedInt32Array(),
			"weights": arrays[Mesh.ARRAY_WEIGHTS] if arrays[Mesh.ARRAY_WEIGHTS] != null else PackedFloat32Array(),
			"wpv": wpv,
			"custom": custom,
			"material": overrides[s] if overrides[s] != null else src.surface_get_material(s),
		})

	mi.mesh = am
	for s in surf_count:
		if overrides[s] != null:
			mi.set_surface_override_material(s, overrides[s])
	for i in bs_values.size():
		mi.set_blend_shape_value(i, bs_values[i])
	if double_sided:
		for s in surf_count:
			var m := mi.get_active_material(s) as BaseMaterial3D
			if m and m.cull_mode != BaseMaterial3D.CULL_DISABLED:
				var dm := m.duplicate() as BaseMaterial3D
				dm.cull_mode = BaseMaterial3D.CULL_DISABLED
				mi.set_surface_override_material(s, dm)
				surfaces[s].material = dm

	# Skin binds: ARRAY_BONES indexes into these, not into the skeleton directly.
	var binds: Array[Transform3D] = []
	var bind_bone := PackedInt32Array()
	var bone_bind := {}
	if mi.skin:
		for i in mi.skin.get_bind_count():
			var b := mi.skin.get_bind_bone(i)
			if b < 0:
				b = skeleton.find_bone(mi.skin.get_bind_name(i))
			binds.append(mi.skin.get_bind_pose(i))
			bind_bone.append(b)
	else:
		for i in skeleton.get_bone_count():
			binds.append(skeleton.get_bone_global_rest(i).affine_inverse())
			bind_bone.append(i)
	for i in bind_bone.size():
		if bind_bone[i] >= 0 and not bone_bind.has(bind_bone[i]):
			bone_bind[bind_bone[i]] = i

	var mat := ShaderMaterial.new()
	mat.shader = OVERLAY_SHADER
	mat.set_shader_parameter("blood_color", Vector3(blood_color.r, blood_color.g, blood_color.b))
	mi.material_overlay = mat

	_mesh_data.append({
		"mi": mi,
		"material": mat,
		"surfaces": surfaces,
		"binds": binds,
		"bind_bone": bind_bone,
		"bone_bind": bone_bind,
		"wounds": [],
	})
	for surf in surfaces:
		_build_topology(surf, bind_bone)


## Per-surface lookups that make severing proportional to the limb, not the whole mesh:
##   weld:      vertex -> id shared by vertices at the same position (UV seams don't split edges)
##   bone_vw:   skeleton bone -> [vertex indices, weights] of the vertices it moves
##   vt_start/vt_list: vertex -> the triangles that use it (compressed rows)
## Cut triangles are later collapsed in place (all three indices equal), so triangle ids stay valid.
func _build_topology(surf: Dictionary, bind_bone: PackedInt32Array) -> void:
	var verts: PackedVector3Array = surf.verts
	var bones: PackedInt32Array = surf.bones
	var weights: PackedFloat32Array = surf.weights
	var wpv: int = surf.wpv
	var nv := verts.size()
	surf.skinned = surf.primitive == Mesh.PRIMITIVE_TRIANGLES and wpv > 0 and bones.size() >= nv * wpv
	if not surf.skinned:
		return
	var weld := PackedInt32Array()
	weld.resize(nv)
	var ids := {}
	for i in nv:
		var key := Vector3i((verts[i] * 10000.0).round())
		var id: int = ids.get(key, -1)
		if id < 0:
			id = ids.size()
			ids[key] = id
		weld[i] = id
	surf.weld = weld
	surf.weld_count = ids.size()
	# (Packed arrays are values in GDScript: collect in plain arrays, then pack once.)
	var vlists := {}
	var wlists := {}
	for i in nv:
		for k in wpv:
			var w := weights[i * wpv + k]
			if w <= 0.0:
				continue
			var bi := bones[i * wpv + k]
			if bi < 0 or bi >= bind_bone.size() or bind_bone[bi] < 0:
				continue
			var b := bind_bone[bi]
			if not vlists.has(b):
				vlists[b] = []
				wlists[b] = []
			vlists[b].append(i)
			wlists[b].append(w)
	var bone_vw := {}
	for b in vlists:
		bone_vw[b] = [PackedInt32Array(vlists[b]), PackedFloat32Array(wlists[b])]
	surf.bone_vw = bone_vw
	var indices: PackedInt32Array = surf.indices
	var count := PackedInt32Array()
	count.resize(nv + 1)
	count.fill(0)
	for t in indices.size():
		count[indices[t] + 1] += 1
	for i in nv:
		count[i + 1] += count[i]
	var fill := count.duplicate()
	var lst := PackedInt32Array()
	lst.resize(indices.size())
	for t in indices.size():
		var v := indices[t]
		lst[fill[v]] = t / 3
		fill[v] += 1
	surf.vt_start = count
	surf.vt_list = lst


## Records the welded edges of triangle t whose two ends are both flagged in `on`: key -> [a, b].
static func _mark_edges(indices: PackedInt32Array, t: int, on: PackedByteArray, weld: PackedInt32Array,
		wc: int, into: Dictionary, _bit: int) -> void:
	var v := [indices[t * 3], indices[t * 3 + 1], indices[t * 3 + 2]]
	for e in 3:
		var p: int = v[e]
		var q: int = v[(e + 1) % 3]
		if on[p] and on[q]:
			var wa := weld[p]
			var wb := weld[q]
			var key := mini(wa, wb) * wc + maxi(wa, wb)
			if not into.has(key):
				into[key] = [p, q]


## Splits every mesh for a cut through bone_set. For each mesh and surface: inw (each vertex's
## weight on the limb), limb_tris (triangle ids going with the limb: all three vertices >= 0.5)
## and edge_verts (vertices on the open edge between limb and body). Touches only the limb.
func _limb_split(bone_set: Dictionary) -> Array:
	var out := []
	for md in _mesh_data:
		var per := []
		for surf in md.surfaces:
			if not surf.get("skinned", false):
				per.append({})
				continue
			var nv: int = (surf.verts as PackedVector3Array).size()
			var inw := PackedFloat32Array()
			inw.resize(nv)
			inw.fill(0.0)
			var touched := PackedInt32Array()
			for b in bone_set:
				if not surf.bone_vw.has(b):
					continue
				var vi: PackedInt32Array = surf.bone_vw[b][0]
				var vw: PackedFloat32Array = surf.bone_vw[b][1]
				for j in vi.size():
					if inw[vi[j]] == 0.0:
						touched.append(vi[j])
					inw[vi[j]] += vw[j]
			var indices: PackedInt32Array = surf.indices
			var vt_start: PackedInt32Array = surf.vt_start
			var vt_list: PackedInt32Array = surf.vt_list
			var weld: PackedInt32Array = surf.weld
			var wc: int = surf.weld_count
			var seen_tri := PackedByteArray()
			seen_tri.resize(indices.size() / 3)
			seen_tri.fill(0)
			var limb_tris := PackedInt32Array()
			var body_tris := PackedInt32Array()   # body triangles touching the limb's vertices
			# Pass 1: classify the triangles around the limb's vertices. Mark limb vertices that a body
			# triangle also uses: only edges between two such vertices can lie on the cut.
			var on_body := PackedByteArray()
			on_body.resize(nv)
			on_body.fill(0)
			for v in touched:
				for e in range(vt_start[v], vt_start[v + 1]):
					var t := vt_list[e]
					if seen_tri[t]:
						continue
					seen_tri[t] = 1
					var a := indices[t * 3]
					var b2 := indices[t * 3 + 1]
					var c := indices[t * 3 + 2]
					if a == b2 and b2 == c:
						continue   # already cut away
					if inw[a] >= 0.5 and inw[b2] >= 0.5 and inw[c] >= 0.5:
						limb_tris.append(t)
					else:
						body_tris.append(t)
						if inw[a] >= 0.5:
							on_body[a] = 1
						if inw[b2] >= 0.5:
							on_body[b2] = 1
						if inw[c] >= 0.5:
							on_body[c] = 1
			# Pass 2: the cut edges are the welded edges used by a body triangle and a limb triangle.
			var body_edges := {}
			for t in body_tris:
				_mark_edges(indices, t, on_body, weld, wc, body_edges, 2)
			var edge_verts := PackedInt32Array()
			if not body_edges.is_empty():
				var both := {}
				for t in limb_tris:
					var a := indices[t * 3]
					var b2 := indices[t * 3 + 1]
					var c := indices[t * 3 + 2]
					if on_body[a] + on_body[b2] + on_body[c] < 2:
						continue   # inside the limb
					_mark_edges(indices, t, on_body, weld, wc, both, 1)
				var seen_v := PackedByteArray()
				seen_v.resize(nv)
				seen_v.fill(0)
				for key in both:
					if body_edges.has(key):
						for vi2 in both[key]:
							if not seen_v[vi2]:
								seen_v[vi2] = 1
								edge_verts.append(vi2)
			per.append({"inw": inw, "limb_tris": limb_tris, "edge_verts": edge_verts})
		out.append(per)
	return out


func _build_bone_tables() -> void:
	var count := skeleton.get_bone_count()
	_bone_base.resize(count)
	var is_hitbox := []
	is_hitbox.resize(count)
	for b in count:
		var c := classify_bone(skeleton.get_bone_name(b))
		_bone_base[b] = c[0]
		is_hitbox[b] = c[0] != "" and not c[2]
		if c[0] != "":
			var region := StringName(c[0] if c[1] == "" or c[0] in ["head", "neck", "torso"] else "%s_%s" % [c[0], c[1]])
			_bone_region[b] = region

	# Two passes: bones with too few vertices lose their hitbox and merge into their parent.
	var stats := {}
	for _pass in 2:
		_compute_owners(is_hitbox)
		stats = _gather_hitbox_stats()
		var changed := false
		for b in count:
			if is_hitbox[b] and int(stats.get(b, {}).get("n", 0)) < MIN_HITBOX_VERTS:
				is_hitbox[b] = false
				changed = true
		if not changed:
			break
	_compute_owners(is_hitbox)
	stats = _gather_hitbox_stats()

	for b in _bone_region.keys():
		if not is_hitbox[b]:
			_bone_region.erase(b)

	# Region roots: the top-most hitbox bone of each region.
	for b in _bone_region.keys():
		var region: StringName = _bone_region[b]
		var p := skeleton.get_bone_parent(b)
		while p >= 0 and not _bone_region.has(p):
			p = skeleton.get_bone_parent(p)
		if p < 0 or _bone_region[p] != region:
			if not _region_root.has(region) or _bone_depth(b) < _bone_depth(_region_root[region]):
				_region_root[region] = b
	for region in _region_root.keys():
		var hp: float = REGION_DEFAULTS[_region_base(region)].hp
		if hp > 0.0:
			_region_hp[region] = hp

	set_meta("_gore_stats", stats)


func _compute_owners(is_hitbox: Array) -> void:
	var count := skeleton.get_bone_count()
	_hitbox_owner.resize(count)
	for b in count:
		var o := b
		while o >= 0 and not is_hitbox[o]:
			o = skeleton.get_bone_parent(o)
		_hitbox_owner[b] = o


## For every hitbox bone, measure the vertices it owns in its own rest-pose frame.
func _gather_hitbox_stats() -> Dictionary:
	var stats := {}
	var rest_global: Array[Transform3D] = []
	var rest_inv: Array[Transform3D] = []
	for b in skeleton.get_bone_count():
		var t := skeleton.get_bone_global_rest(b)
		rest_global.append(t)
		rest_inv.append(t.affine_inverse())
	for md in _mesh_data:
		var binds: Array[Transform3D] = md.binds
		var bind_bone: PackedInt32Array = md.bind_bone
		var owner_verts := {}   # hitbox bone -> rest positions of the vertices it owns
		md["owner_verts"] = owner_verts
		for surf in md.surfaces:
			var verts: PackedVector3Array = surf.verts
			var bones: PackedInt32Array = surf.bones
			var weights: PackedFloat32Array = surf.weights
			var wpv: int = surf.wpv
			if bones.size() < verts.size() * wpv:
				continue
			for i in verts.size():
				var best_w := -1.0
				var best_bind := -1
				for k in wpv:
					var w := weights[i * wpv + k]
					if w > best_w:
						best_w = w
						best_bind = bones[i * wpv + k]
				if best_bind < 0 or best_bind >= bind_bone.size():
					continue
				var dom := bind_bone[best_bind]
				if dom < 0:
					continue
				var owner_bone := _hitbox_owner[dom]
				if owner_bone < 0:
					continue
				var p: Vector3 = rest_inv[owner_bone] * (rest_global[dom] * (binds[best_bind] * verts[i]))
				if not owner_verts.has(owner_bone):
					owner_verts[owner_bone] = PackedVector3Array()
				var ov: PackedVector3Array = owner_verts[owner_bone]
				ov.append(verts[i])
				owner_verts[owner_bone] = ov
				var st: Dictionary = stats.get(owner_bone, {})
				if st.is_empty():
					st = {"n": 0, "ymin": INF, "ymax": -INF, "sx": 0.0, "sz": 0.0, "sr2": 0.0,
							"xmin": INF, "xmax": -INF, "zmin": INF, "zmax": -INF}
					stats[owner_bone] = st
				st.n += 1
				st.ymin = minf(st.ymin, p.y)
				st.ymax = maxf(st.ymax, p.y)
				st.sx += p.x
				st.sz += p.z
				st.sr2 += p.x * p.x + p.z * p.z
				st.xmin = minf(st.xmin, p.x)
				st.xmax = maxf(st.xmax, p.x)
				st.zmin = minf(st.zmin, p.z)
				st.zmax = maxf(st.zmax, p.z)
				if dom == owner_bone:
					# Skin on the bone itself, not its children (for the hand: the palm, without fingers).
					if not st.has("own"):
						st["own"] = AABB(p, Vector3.ZERO)
					st.own = (st.own as AABB).expand(p)
	return stats


func _build_hitboxes() -> void:
	var stats: Dictionary = get_meta("_gore_stats")
	remove_meta("_gore_stats")
	for b in _bone_region.keys():
		var st: Dictionary = stats.get(b, {})
		if st.is_empty():
			continue
		var n := float(st.n)
		var mx: float = st.sx / n
		var mz: float = st.sz / n
		var rms := sqrt(maxf(st.sr2 / n - mx * mx - mz * mz, 1e-6))
		var radius := rms * 1.1
		var length: float = st.ymax - st.ymin
		var cap := CapsuleShape3D.new()
		cap.radius = radius
		cap.height = maxf(length, radius * 2.0 + 0.002)

		var body := StaticBody3D.new()
		body.name = "Hitbox_" + skeleton.get_bone_name(b)
		body.collision_layer = hitbox_layer
		body.collision_mask = 0
		body.set_meta("gore_component", self)
		body.set_meta("gore_bone", b)
		body.set_meta("gore_region", _bone_region[b])
		var cs := CollisionShape3D.new()
		cs.shape = cap
		cs.position = Vector3(mx, (st.ymin + st.ymax) * 0.5, mz)
		# Hands get a simple box around the palm (the skin on the hand bone itself; the fingers are left
		# out, so a round can pass between or through them without counting as a hand hit).
		if hand_box_hitboxes and _region_base(_bone_region[b]) == "hand":
			var palm: AABB = st.get("own", AABB(Vector3(st.xmin, st.ymin, st.zmin),
					Vector3(st.xmax - st.xmin, st.ymax - st.ymin, st.zmax - st.zmin)))
			var bx := BoxShape3D.new()
			bx.size = Vector3(maxf(palm.size.x, 0.01), maxf(palm.size.y, 0.01), maxf(palm.size.z, 0.01))
			cs.shape = bx
			cs.position = palm.get_center()
			body.set_meta("capsule", [cap.radius, cap.height, Vector3(mx, (st.ymin + st.ymax) * 0.5, mz)])   # for the ragdoll
		body.add_child(cs)
		_get_attachment(b).add_child(body)
		_hitbox_bodies[b] = body
		_hitbox_radius[b] = radius


## The bones as they are drawn: the pose after every skeleton modifier (the ragdoll, the arms' IK, a
## flinch), kept from the skeleton's last update. Skeleton3D.get_bone_global_pose() read outside an update
## gives the animation's pose from before them, so on a ragdolled corpse it is the pose it fell from,
## standing: wounds, severed pieces and stump caps placed from it hung in the air above the body.
var _shown_pose: Array[Transform3D] = []
func _on_skeleton_updated() -> void:
	var n := skeleton.get_bone_count()
	if _shown_pose.size() != n:
		_shown_pose.resize(n)
	for b in n:
		_shown_pose[b] = skeleton.get_bone_global_pose(b)


func _pose(bone: int) -> Transform3D:
	if bone >= 0 and bone < _shown_pose.size():
		return _shown_pose[bone]
	return skeleton.get_bone_global_pose(bone)


func _get_attachment(bone: int) -> BoneAttachment3D:
	if _attachments.has(bone) and is_instance_valid(_attachments[bone]):
		return _attachments[bone]
	var att := BoneAttachment3D.new()
	att.name = "GoreAttach_" + skeleton.get_bone_name(bone)
	skeleton.add_child(att)
	att.bone_name = skeleton.get_bone_name(bone)
	_attachments[bone] = att
	return att


# --------------------------------------------------------------------------------------
# Bone name classification
# --------------------------------------------------------------------------------------

## Returns [region_base, side ("l"/"r"/""), excluded_from_hitboxes].
static func classify_bone(bone_name: String) -> Array:
	var n := bone_name.to_lower()
	var colon := n.rfind(":")
	if colon >= 0:
		n = n.substr(colon + 1)
	var side := _detect_side(n)
	var core := n.replace("left", "").replace("right", "")
	for s in ["_l", ".l", "-l", "_r", ".r", "-r"]:
		if core.ends_with(s):
			core = core.left(core.length() - 2)
	for s in ["l_", "l.", "r_", "r."]:
		if core.begins_with(s):
			core = core.substr(2)

	var excluded := false
	for kw in EXCLUDE_KEYWORDS:
		if n.contains(kw):
			excluded = true
			break

	var base := ""
	if _has_any(core, ["hand", "wrist", "palm"]):
		base = "hand"
	elif _has_any(core, ["forearm", "lowerarm", "lower_arm", "elbow"]):
		base = "arm_lower"
	elif _has_any(core, ["upperarm", "upper_arm", "uparm"]) or core.begins_with("arm"):
		base = "arm_upper"
	elif _has_any(core, ["foot", "ankle"]):
		base = "foot"
	elif _has_any(core, ["calf", "shin", "lowerleg", "lower_leg", "knee"]) or core.begins_with("leg"):
		base = "leg_lower"
	elif _has_any(core, ["thigh", "upperleg", "upper_leg", "upleg"]):
		base = "leg_upper"
	elif _has_any(core, ["head", "skull"]):
		base = "head"
	elif core.contains("neck"):
		base = "neck"
	elif _has_any(core, ["spine", "chest", "pelvis", "hips", "hip", "torso", "abdomen", "belly",
			"clavicle", "shoulder", "collar", "waist"]):
		base = "torso"
	if base in ["head", "neck", "torso"]:
		side = ""
	elif side == "" and base != "":
		excluded = true  # a limb bone with no side would merge left and right
	return [base, side, excluded]


static func _detect_side(n: String) -> String:
	if n.contains("left"):
		return "l"
	if n.contains("right"):
		return "r"
	for s in ["l", "r"]:
		for suf in ["_" + s, "." + s, "-" + s]:
			if n.ends_with(suf):
				return s
		for pre in [s + "_", s + "."]:
			if n.begins_with(pre):
				return s
		if n.contains("_" + s + "_") or n.contains("." + s + "."):
			return s
	return ""


static func _has_any(s: String, keys: Array) -> bool:
	for k in keys:
		if s.contains(k):
			return true
	return false


func _region_base(region: StringName) -> String:
	var r := String(region)
	if r.ends_with("_l") or r.ends_with("_r"):
		return r.left(r.length() - 2)
	return r


func _bone_depth(b: int) -> int:
	var d := 0
	var p := skeleton.get_bone_parent(b)
	while p >= 0:
		d += 1
		p = skeleton.get_bone_parent(p)
	return d


func _is_severed(bone: int) -> bool:
	var b := bone
	while b >= 0:
		if _severed.has(b):
			return true
		b = skeleton.get_bone_parent(b)
	return false


func _collect_subtree(root: int) -> Dictionary:
	var out := {}
	var stack := [root]
	while not stack.is_empty():
		var b: int = stack.pop_back()
		out[b] = true
		stack.append_array(skeleton.get_bone_children(b))
	return out


func _collect_unsevered_subtree(root: int) -> Dictionary:
	var out := {}
	var stack := [root]
	while not stack.is_empty():
		var b: int = stack.pop_back()
		out[b] = true
		for c in skeleton.get_bone_children(b):
			if not _severed.has(c):
				stack.append(c)
	return out


func _nearest_hitbox_bone(world_pos: Vector3) -> int:
	var best := -1
	var best_d := INF
	for b in _hitbox_bodies.keys():
		var body: StaticBody3D = _hitbox_bodies[b]
		var cs := body.get_child(0) as Node3D
		var d := cs.global_position.distance_squared_to(world_pos)
		if d < best_d:
			best_d = d
			best = b
	return best


# --------------------------------------------------------------------------------------
# Wounds
# --------------------------------------------------------------------------------------

## Adds the wound to every mesh and returns the hit point snapped onto the outermost surface
## (hitboxes are capsules, so raw hit points sit a little off the skin).
func _add_wound(world_pos: Vector3, world_normal: Vector3, bone: int, sev: float, wound_type: int, swing_dir: Vector3,
		radius := -1.0, aspect := 1.0, long_axis := Vector3.ZERO, exit := false) -> Vector3:
	var r_world: float
	match wound_type:
		WoundType.SLASH:
			r_world = 0.06 + 0.08 * sev
		WoundType.BLUNT:
			r_world = 0.045 + 0.05 * sev
		_:
			r_world = 0.035 + 0.04 * sev
	r_world *= gore_scale
	if radius > 0.0:
		r_world = radius
	var seed := randf() * 100.0
	var pose := _pose(bone)
	var cand := _neighbor_hitbox_bones(bone)
	var surface_pos := world_pos
	var best_out := -INF

	for md in _mesh_data:
		var mi: MeshInstance3D = md.mi
		var bind: Transform3D
		if md.bone_bind.has(bone):
			bind = md.binds[md.bone_bind[bone]]
		else:
			bind = skeleton.get_bone_global_rest(bone).affine_inverse()
		# world = mesh_instance * bone_pose * bind * rest_vertex  ->  invert it.
		var world_to_rest: Transform3D = bind.affine_inverse() * pose.affine_inverse() * mi.global_transform.affine_inverse()
		var p := world_to_rest * world_pos
		var scale := world_to_rest.basis.get_scale().x
		var r := r_world * scale
		var snapped := _snap_to_surface(md, cand, p, (world_to_rest.basis * world_normal).normalized(), scale)
		if snapped != p:
			p = snapped
			var wp: Vector3 = mi.global_transform * (pose * (bind * p))
			var outward := (wp - world_pos).dot(world_normal)
			if outward > best_out:
				best_out = outward
				surface_pos = wp
				_last_wound_mesh = mi
		var drip := (world_to_rest.basis * Vector3.DOWN).normalized()
		var slash := Vector3.ZERO
		if swing_dir.length() > 0.001:
			slash = (world_to_rest.basis * swing_dir).normalized()
		elif long_axis.length() > 0.001:
			slash = (world_to_rest.basis * long_axis).normalized()   # a bullet wound's long axis
		else:
			slash = drip.cross(Vector3.FORWARD if absf(drip.z) < 0.9 else Vector3.RIGHT).normalized()

		var wounds: Array = md.wounds
		var merged := false
		for w in wounds:
			if w.type == wound_type and (w.pos as Vector3).distance_to(p) < float(w.radius) * 0.5:
				w.sev = minf(1.0, float(w.sev) + sev * 0.5)
				w.radius = minf(float(w.radius) * 1.15, r * 2.0)
				merged = true
				break
		if not merged:
			wounds.append({"pos": p, "radius": r, "sev": sev, "type": wound_type, "time": _time,
					"seed": seed, "drip": drip, "slash": slash, "aspect": aspect, "exit": exit})
			if wounds.size() > MAX_WOUNDS:
				wounds.remove_at(0)
		_upload_wounds(md)
	return surface_pos


## The hit bone plus the hitbox bones next to it (a hit near a joint may belong to either side).
func _neighbor_hitbox_bones(bone: int) -> Array[int]:
	var out: Array[int] = [bone]
	var p := skeleton.get_bone_parent(bone)
	if p >= 0 and _hitbox_owner[p] >= 0:
		out.append(_hitbox_owner[p])
	for b in _bone_region.keys():
		var bp := skeleton.get_bone_parent(b)
		if bp >= 0 and _hitbox_owner[bp] == bone and b != bone:
			out.append(b)
	return out


## Finds the mesh vertex closest to the line through p along n (a short ray through the hit),
## in rest space. Returns p unchanged if nothing is close.
func _snap_to_surface(md: Dictionary, bones: Array[int], p: Vector3, n: Vector3, scale: float) -> Vector3:
	var owner_verts: Dictionary = md.get("owner_verts", {})
	var max_depth := 0.25 * scale
	var max_perp2 := pow(0.05 * scale, 2)
	var best := INF
	var best_v := p
	for b in bones:
		if not owner_verts.has(b):
			continue
		var arr: PackedVector3Array = owner_verts[b]
		for v in arr:
			var d := v - p
			var t := d.dot(n)
			if absf(t) > max_depth:
				continue
			var perp2 := (d - n * t).length_squared()
			if perp2 > max_perp2:
				continue
			var score := perp2 + 0.02 * t * t
			if score < best:
				best = score
				best_v = v
	return best_v


func _upload_wounds(md: Dictionary) -> void:
	var pos := PackedVector4Array()
	var info := PackedVector4Array()
	var drip := PackedVector4Array()
	var slash := PackedVector4Array()
	pos.resize(MAX_WOUNDS)
	info.resize(MAX_WOUNDS)
	drip.resize(MAX_WOUNDS)
	slash.resize(MAX_WOUNDS)
	var wounds: Array = md.wounds
	for i in wounds.size():
		var w: Dictionary = wounds[i]
		var p: Vector3 = w.pos
		var d: Vector3 = w.drip
		var s: Vector3 = w.slash
		pos[i] = Vector4(p.x, p.y, p.z, w.radius)
		info[i] = Vector4(w.sev, float(w.type), w.time, w.seed)
		drip[i] = Vector4(d.x, d.y, d.z, 1.0 if w.get("exit", false) else 0.0)
		slash[i] = Vector4(s.x, s.y, s.z, float(w.get("aspect", 1.0)))
	var mat: ShaderMaterial = md.material
	mat.set_shader_parameter("wound_count", wounds.size())
	mat.set_shader_parameter("wound_pos", pos)
	mat.set_shader_parameter("wound_info", info)
	mat.set_shader_parameter("wound_drip", drip)
	mat.set_shader_parameter("wound_slash", slash)


# --------------------------------------------------------------------------------------
# Particles and splats
# --------------------------------------------------------------------------------------

func _fx_root() -> Node:
	var cs := get_tree().current_scene
	return cs if cs != null else get_tree().root


## Entry and exit wound radii (x, y) for a bullet hitting `bone`: the exit is exit_wound_scale
## times the entry. On a thin limb both shrink together, keeping the ratio.
func bullet_wound_radii(bone: int) -> Vector2:
	var e := bullet_entry_radius * gore_scale
	var x := e * exit_wound_scale
	var cap := float(_hitbox_radius.get(bone, 0.1)) * 0.9
	if x > cap:
		var f := cap / x
		e *= f
		x *= f
	return Vector2(e, x)


## A round hitting the body at `entry` (on a hitbox) travelling along `dir`. The direct path runs to
## where it leaves the struck hitbox (its exit wound), and the round's damage cone opens from the
## entry wound to the 2.5x exit wound (see apply_through_shot). Rounds below min_exit_damage stay in.
## Returns the shot report (see apply_through_shot).
func shoot(entry: Vector3, dir: Vector3, damage: float, hit_collider: Object = null, can_sever := true) -> Dictionary:
	dir = dir.normalized()
	var body := hit_collider as StaticBody3D
	if body == null or not body.has_meta("gore_bone"):
		var b := _nearest_hitbox_bone(entry)
		body = _hitbox_bodies.get(b) as StaticBody3D
	var exit := hitbox_exit(body, entry, dir) if body else entry + dir * 0.2
	return apply_through_shot(entry, exit, dir, damage, body, damage >= min_exit_damage, 0.0, can_sever)


## Where a ray from `from` (on or in the hitbox) along `dir` leaves the hitbox (capsule or box).
func hitbox_exit(body: StaticBody3D, from: Vector3, dir: Vector3) -> Vector3:
	var cs := body.get_child(0) as CollisionShape3D
	var xf := cs.global_transform
	var inv := xf.affine_inverse()
	var o := inv * from
	var d := (inv.basis * dir).normalized()
	if cs.shape is BoxShape3D:
		var h := (cs.shape as BoxShape3D).size * 0.5
		var tb := INF
		for k in 3:
			if absf(d[k]) > 1e-9:
				tb = minf(tb, ((h[k] if d[k] > 0.0 else -h[k]) - o[k]) / d[k])
		return xf * (o + d * maxf(tb, 0.0))
	var cap := cs.shape as CapsuleShape3D
	var half := maxf(cap.height * 0.5 - cap.radius, 0.0)
	var r := cap.radius
	var t := -1.0
	# The cylinder's far side...
	var a := d.x * d.x + d.z * d.z
	if a > 1e-9:
		var bq := 2.0 * (o.x * d.x + o.z * d.z)
		var c := o.x * o.x + o.z * o.z - r * r
		var disc := bq * bq - 4.0 * a * c
		if disc >= 0.0:
			var t1 := (-bq + sqrt(disc)) / (2.0 * a)
			if absf(o.y + d.y * t1) <= half:
				t = t1
	# ...or one of the rounded ends.
	if t < 0.0:
		for cy in [half, -half]:
			var oc := o - Vector3(0, cy, 0)
			var bb := oc.dot(d)
			var cc := oc.dot(oc) - r * r
			var disc2 := bb * bb - cc
			if disc2 >= 0.0:
				var tf := -bb + sqrt(disc2)
				var py := o.y + d.y * tf
				if (cy > 0.0 and py >= half - 1e-4) or (cy < 0.0 and py <= -half + 1e-4) or half == 0.0:
					t = maxf(t, tf)
	if t <= 0.0:
		t = r
	return xf * (o + d * t)


## The medical body part (head, body, left/right arm, left/right leg) a skeleton bone belongs to.
func body_part(bone: int) -> String:
	var region := String(_bone_region.get(bone, "torso"))
	var base := _region_base(region)
	if base == "head" or base == "neck":
		return "head"
	if base == "torso":
		return "body"
	var side := "left" if region.ends_with("_l") else "right"
	if base.begins_with("arm") or base == "hand":
		return side + "_arm"
	return side + "_leg"


## A round passing through the body, from `entry` along `dir`, leaving at `exit` (has_exit = false
## if it stays inside).
##   * Direct path: organs it passes through are hit in full; a bone it strikes breaks, and its
##     fragments are driven out through the exit inside the damage cone.
##   * Damage cone: from the entry wound (radius bullet_entry_radius) to the exit wound
##     (exit_wound_scale x): organs inside it but off the path are bruised by the cavity. Bones that
##     aren't struck aren't broken.
##   * Wounds: entry and exit (torn tissue, spray), and the medical model gets the wounds, any
##     fracture, organ and spinal injuries.
## Returns GoreInternals.report() for the path plus "bones_broken", "organs_cone", "part" and
## "medical" (a one-line summary, if use_medical).
func apply_through_shot(entry: Vector3, exit: Vector3, dir: Vector3, damage: float,
		entry_collider: Object = null, has_exit := true, ricochet_chance := 0.0, can_sever := true) -> Dictionary:
	dir = dir.normalized()
	var bone := _nearest_hitbox_bone(entry)
	if entry_collider and entry_collider.has_meta("gore_bone"):
		bone = int(entry_collider.get_meta("gore_bone"))
	var radii := bullet_wound_radii(bone)
	var length := entry.distance_to(exit) if has_exit else minf(0.3, entry.distance_to(exit))
	var shot := GoreInternals.plan_shot(self, entry - dir * 0.02, dir, length + 0.03, ricochet_chance, randi())
	var report := GoreInternals.report(shot.hits)
	var end := exit if has_exit else entry + dir * length
	var r_end := radii.y if has_exit else radii.x
	var was_dead := is_dead
	var hp := health
	health = INF   # settle damage once, below
	_medical_quiet = true
	apply_hit(entry, -dir, damage, WoundType.BULLET, entry_collider)
	for h in shot.hits:
		GoreInternals.apply(self, h, dir)
	# Bones the round actually strikes break; their fragments go out through the cone.
	var struck := []
	var budget := [GoreInternals.MAX_EJECTED]
	for h in shot.hits:
		if h.kind == "bone" and not struck.has(h.name):
			struck.append(h.name)
			GoreInternals.break_bone(self, h.node, h.entry, dir, entry, end, radii.x, r_end, has_exit, budget)
	report["bones_broken"] = struck
	# Organs in the cavity's reach (not on the path).
	report["organs_cone"] = GoreInternals.cone_organs(self, entry, end, radii.x, r_end, report.organs)
	if _debug:
		_debug.draw_shot(entry, end, radii.x, r_end, shot.hits, has_exit)
	if has_exit:
		apply_hit(exit, dir, damage * 0.7, WoundType.BULLET, null, Vector3.ZERO, true)
	_medical_quiet = false
	health = hp
	report["part"] = body_part(bone)
	report["severed"] = sever_at_joints(report, damage, dir) if can_sever else []
	# A corpse comes apart: rounds wear its limbs down (each takes its limb health, REGION_DEFAULTS, in
	# damage) until the limb comes off at its root joint, wherever on the limb they strike.
	if was_dead and can_sever and enable_dismemberment and bone >= 0 and not _is_severed(bone):
		var region: StringName = _bone_region.get(bone, &"torso")
		var cfg: Dictionary = REGION_DEFAULTS[_region_base(region)]
		if bool(cfg.severable) and _region_hp.has(region) and not (report.severed as Array).has(region):
			_region_hp[region] = float(_region_hp[region]) - damage * corpse_limb_damage
			if float(_region_hp[region]) <= 0.0:
				sever_region(region, dir * (1.0 + damage * 0.03))
				(report.severed as Array).append(region)
	shot_resolved.emit(entry, dir, damage, report)
	if medical:
		_medical_shot(bone, damage, radii, report, has_exit)
		report["medical"] = medical.summary()
	elif not was_dead and not is_dead:
		health -= damage * float(report.damage_mult)
		if report.lethal or health <= 0.0:
			_die()
	return report


## Severs the limb at each joint a round passed through (simple model; joint_sever_damage). Returns the
## regions cut off.
func sever_at_joints(report: Dictionary, damage: float, dir: Vector3) -> Array:
	var out := []
	if internal_model != 0 or not enable_dismemberment or damage < joint_sever_damage:
		return out
	for region in report.get("joint_regions", []):
		if _region_root.has(region) and not _is_severed(_region_root[region]):
			sever_region(region, dir * (1.0 + damage * 0.03))
			out.append(region)
	return out


## Reports a shot's injuries to the medical model.
func _medical_shot(bone: int, damage: float, radii: Vector2, report: Dictionary, has_exit: bool) -> void:
	var part := body_part(bone)
	var cfg: Dictionary = REGION_DEFAULTS[_region_base(_bone_region.get(bone, &"torso"))]
	var tdmg := damage * float(cfg.mult) * medical_damage_scale
	var size_in := clampf(radii.x / 0.05, 0.1, 1.0)
	var bone_struck: bool = not (report.bones_broken as Array).is_empty()
	# Fractures come from the bones the round actually struck, not chance.
	var fc := medical.fracture_chance
	medical.fracture_chance = 0.0
	medical.add_wound(part, "velocity" if damage >= min_exit_damage else "puncture", size_in, tdmg * (0.4 if has_exit else 1.0))
	if has_exit:
		# The exit: 2.5x the entry, torn wider by bone fragments when a bone was struck.
		medical.add_wound(part, "avulsion" if bone_struck else "velocity", minf(size_in * exit_wound_scale * (1.2 if bone_struck else 1.0), 1.0),
				tdmg * 0.6)
	medical.fracture_chance = fc
	# A limb shot off at a joint: an amputation, bleeding hard until a tourniquet goes on above it.
	for region in report.get("severed", []):
		var p := body_part(int(_region_root[region]))
		medical.add_wound(p, "avulsion", 1.0, tdmg)
		medical.add_wound(p, "velocity", 1.0, 0.0)
		medical.fracture(p)
	for b in report.bones_broken:
		var nm := String(b)
		if nm.contains("vertebra"):
			var spine := "spine_lumbar"
			if nm.contains("cervical") or nm.contains("C1") or nm.contains("C2") or nm.contains("atlas") or nm.contains("axis"):
				spine = "spine_cervical"
			elif nm.contains("thoracic"):
				spine = "spine_thoracic"
			medical.add_internal(spine, 1.0)
		elif part != "body" and part != "head":
			medical.fracture(part)
	for organ in report.organs:
		medical.add_internal(organ, 1.0)
	for organ in report.organs_cone:
		medical.add_internal(organ, 0.25)


func _on_medical_state(s: int) -> void:
	match s:
		GoreMedical.State.UNCONSCIOUS, GoreMedical.State.CARDIAC_ARREST:
			start_ragdoll()
		GoreMedical.State.DEAD:
			if not is_dead:
				_die()


## A pulsing arterial bleed at a point on the body (e.g. when a shot cuts a major vessel inside).
func bleed_arterial(world_pos: Vector3, world_normal: Vector3, sev: float, seconds: float) -> void:
	var bone := _nearest_hitbox_bone(world_pos)
	if bone >= 0 and not _is_severed(bone):
		GoreBlood.of(self).arterial(bone, world_pos, world_normal, sev, seconds)


## Whether a mesh is clothing (it tears like fabric) rather than the body, hair or eyes. Override
## with the "gore_clothing" meta (true / false) on the MeshInstance3D.
func _is_clothing(mi: MeshInstance3D) -> bool:
	if mi == null:
		return false
	if mi.has_meta("gore_clothing"):
		return bool(mi.get_meta("gore_clothing"))
	var n := String(mi.name).to_lower()
	if n == "body" or n.ends_with("_body"):
		return false
	for k in ["hair", "short0", "long0", "bob0", "ponytail", "braid", "brow", "lash", "eye", "teeth", "tongue", "beard"]:
		if n.contains(k):
			return false
	return true


## Average colour of a mesh's first surface (albedo colour x texture), for torn flaps of skin or cloth.
## A material's albedo texture as an image small enough to sample on the CPU (cached), or null.
var _albedo_images := {}
func _albedo_image(mat: Variant) -> Image:
	var bm := mat as BaseMaterial3D
	if bm == null or bm.albedo_texture == null:
		return null
	var key := bm.get_instance_id()
	if _albedo_images.has(key):
		return _albedo_images[key]
	var img := bm.albedo_texture.get_image()
	if img:
		img = img.duplicate()
		if img.is_compressed():
			img.decompress()
		if img.get_width() > 256:
			img.resize(256, 256 * img.get_height() / img.get_width(), Image.INTERPOLATE_BILINEAR)
	_albedo_images[key] = img
	return img


func _surface_color(mi: MeshInstance3D) -> Color:
	var fallback := Color(0.72, 0.52, 0.42)
	if mi == null or mi.mesh == null or mi.mesh.get_surface_count() == 0:
		return fallback
	var mat := mi.get_active_material(0) as BaseMaterial3D
	if mat == null:
		return fallback
	var key := mat.get_instance_id()
	if _surface_colors.has(key):
		return _surface_colors[key]
	var c := mat.albedo_color
	var tex := mat.albedo_texture
	if tex:
		var img := tex.get_image()
		if img:
			img = img.duplicate()
			if img.is_compressed():
				img.decompress()
			img.resize(16, 16, Image.INTERPOLATE_NEAREST)   # 256 samples is plenty for an average
			var sum := Color(0, 0, 0, 0)
			for y in img.get_height():
				for x in img.get_width():
					sum += img.get_pixel(x, y)
			var nn := float(img.get_width() * img.get_height())
			c = c * Color(sum.r / nn, sum.g / nn, sum.b / nn, 1.0)
	_surface_colors[key] = c
	return c


## Slow dripping that follows the bone while it moves.
func _start_bleed(bone: int, pos: Vector3, sev: float, seconds: float) -> void:
	if seconds <= 0.0:
		return
	var p := GoreBlood.of(self).drip(_get_attachment(bone), pos, sev)
	_bleeds.append({"id": p.get_instance_id(), "bone": bone})
	while _bleeds.size() > max_active_bleeds:
		var old := instance_from_id(_bleeds.pop_front().id) as Node
		if old:
			old.queue_free()
	_stop_emitter_later(p, seconds, true)


func _spawn_floor_splat(pos: Vector3, sev: float, delay: float, size := -1.0) -> void:
	if delay > 0.0:
		get_tree().create_timer(delay).timeout.connect(_spawn_floor_splat.bind(pos, sev, 0.0, size))
		return
	if not is_inside_tree():
		return
	var q := PhysicsRayQueryParameters3D.create(pos, pos + Vector3.DOWN * 3.0, ground_mask)
	var excl: Array[RID] = []
	var n: Node = skeleton
	while n != null:
		if n is CollisionObject3D:
			excl.append((n as CollisionObject3D).get_rid())
		n = n.get_parent()
	q.exclude = excl
	var hit := skeleton.get_world_3d().direct_space_state.intersect_ray(q)
	if hit.is_empty():
		return
	var s := size if size > 0.0 else (0.25 + 0.45 * sev) * gore_scale
	var dec: Node3D
	if RenderingServer.get_current_rendering_method() == "gl_compatibility":
		# Decals aren't supported by the Compatibility renderer: use a flat quad instead.
		var quad := MeshInstance3D.new()
		var qm := QuadMesh.new()
		qm.size = Vector2(s, s)
		qm.orientation = PlaneMesh.FACE_Y
		var mat := StandardMaterial3D.new()
		mat.albedo_texture = _splat_texture
		mat.albedo_color = blood_color
		mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		mat.roughness = 0.2
		qm.material = mat
		quad.mesh = qm
		quad.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		dec = quad
	else:
		var decal := Decal.new()
		decal.size = Vector3(s, 0.3, s)
		decal.texture_albedo = _splat_texture
		decal.modulate = blood_color
		decal.upper_fade = 0.3
		decal.lower_fade = 0.3
		dec = decal
	_fx_root().add_child(dec)
	var up: Vector3 = hit.normal
	dec.global_transform = Transform3D(_basis_from_up(up).rotated(up, randf() * TAU), hit.position + up * 0.003)
	_splats.append(dec.get_instance_id())
	while _splats.size() > max_floor_splats:
		var old := instance_from_id(_splats.pop_front()) as Node
		if old:
			old.queue_free()
	_free_later(dec, floor_splat_lifetime)


# Timers hold instance ids, not node references, so nodes freed early are simply skipped.
func _free_later(node: Node, seconds: float) -> void:
	get_tree().create_timer(seconds).timeout.connect(_free_by_id.bind(node.get_instance_id()))


func _free_by_id(id: int) -> void:
	_splats.erase(id)
	var node := instance_from_id(id) as Node
	if node:
		node.queue_free()


func _stop_emitter_later(p: Node, seconds: float, free_after: bool) -> void:
	get_tree().create_timer(seconds).timeout.connect(_stop_emitter_by_id.bind(p.get_instance_id(), free_after))


func _stop_emitter_by_id(id: int, free_after: bool) -> void:
	var p := instance_from_id(id) as Node
	if p:
		p.set("emitting", false)
		if free_after:
			_free_later(p, float(p.get("lifetime")) + 0.2)


static func _basis_from_up(up: Vector3) -> Basis:
	var y := up.normalized()
	var x := Vector3.RIGHT if absf(y.dot(Vector3.RIGHT)) < 0.9 else Vector3.FORWARD
	var z := x.cross(y).normalized()
	x = y.cross(z).normalized()
	return Basis(x, y, z)


static func _make_splat_texture() -> Texture2D:
	var size := 128
	var img := Image.create_empty(size, size, false, Image.FORMAT_RGBA8)
	var noise := FastNoiseLite.new()
	noise.seed = 1337
	noise.frequency = 0.05
	noise.fractal_octaves = 3
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	var blobs := []
	for i in 12:
		var ang := rng.randf() * TAU
		var dist := rng.randf_range(0.3, 0.46)
		blobs.append([Vector2(cos(ang), sin(ang)) * dist, rng.randf_range(0.012, 0.045)])
	for y in size:
		for x in size:
			var uv := Vector2((x + 0.5) / size - 0.5, (y + 0.5) / size - 0.5)
			var nz := noise.get_noise_2d(x, y)
			var a := 1.0 - smoothstep(0.22, 0.3, uv.length() + nz * 0.09)
			for bl in blobs:
				var d: float = uv.distance_to(bl[0])
				a = maxf(a, 1.0 - smoothstep(bl[1] * 0.7, bl[1], d))
			img.set_pixel(x, y, Color(1, 1, 1, a))
	img.generate_mipmaps()
	return ImageTexture.create_from_image(img)


# --------------------------------------------------------------------------------------
# Dismemberment
# --------------------------------------------------------------------------------------

func _make_cap(radius: float) -> MeshInstance3D:
	var cap := MeshInstance3D.new()
	var sm := SphereMesh.new()
	sm.radius = radius * 1.08
	sm.height = radius * 1.1
	sm.radial_segments = 16
	sm.rings = 8
	sm.material = _flesh_mat
	cap.mesh = sm
	return cap


## Removes the triangles skinned to bone_set from every mesh (the same ones the severed piece
## takes), leaving a real opening at the seam instead of squashing the limb into the joint.
func _remove_triangles(bone_set: Dictionary) -> void:
	if _split.is_empty():
		_split = _limb_split(bone_set)
	for mi_idx in _mesh_data.size():
		var md: Dictionary = _mesh_data[mi_idx]
		var any := false
		for sp in _split[mi_idx]:
			if not sp.is_empty() and not (sp.limb_tris as PackedInt32Array).is_empty():
				any = true
		if not any:
			continue   # the cut doesn't touch this mesh
		var mi: MeshInstance3D = md.mi
		var src := mi.mesh as ArrayMesh
		var overrides := []
		for si in src.get_surface_count():
			overrides.append(mi.get_surface_override_material(si))
		var bs_values := []
		var am := ArrayMesh.new()
		for i in src.get_blend_shape_count():
			am.add_blend_shape(src.get_blend_shape_name(i))
			bs_values.append(mi.get_blend_shape_value(i))
		am.blend_shape_mode = src.blend_shape_mode
		am.custom_aabb = src.custom_aabb
		var changed := false
		for si in src.get_surface_count():
			var surf: Dictionary = md.surfaces[si]
			var arrays := src.surface_get_arrays(si)
			var fmt: int = src.surface_get_format(si)
			var indices: PackedInt32Array = surf.indices
			var kept := indices
			var sp: Dictionary = _split[mi_idx][si]
			if not sp.is_empty() and not (sp.limb_tris as PackedInt32Array).is_empty():
				# Collapse the limb's triangles to a point: nothing is drawn, and triangle ids
				# (and the topology built on them) stay valid for later cuts.
				kept = indices.duplicate()
				for t in sp.limb_tris:
					var v0 := kept[t * 3]
					kept[t * 3 + 1] = v0
					kept[t * 3 + 2] = v0
				changed = true
				surf.indices = kept
			arrays[Mesh.ARRAY_INDEX] = kept
			var flags := Mesh.ARRAY_CUSTOM_RGBA_FLOAT << Mesh.ARRAY_FORMAT_CUSTOM0_SHIFT
			if fmt & Mesh.ARRAY_FLAG_USE_8_BONE_WEIGHTS:
				flags |= Mesh.ARRAY_FLAG_USE_8_BONE_WEIGHTS
			am.add_surface_from_arrays(src.surface_get_primitive_type(si), arrays,
					src.surface_get_blend_shape_arrays(si), {}, flags)
			am.surface_set_material(si, src.surface_get_material(si))
			am.surface_set_name(si, src.surface_get_name(si))
		if not changed:
			continue
		mi.mesh = am
		for si in overrides.size():
			if overrides[si] != null:
				mi.set_surface_override_material(si, overrides[si])
		for i in bs_values.size():
			mi.set_blend_shape_value(i, bs_values[i])


## World positions (current pose) of the vertices on the cut's open edge: edges shared by a
## triangle that goes with the limb and one that stays on the body. Both caps are fitted to these.
var _cut_layers: Array = []                # [mean radius, MeshInstance3D] of each layer cut (skin, sleeve...)
func _cut_edge_points(bone_set: Dictionary, root: int = -1) -> PackedVector3Array:
	if _split.is_empty():
		_split = _limb_split(bone_set)
	# One ring per mesh (skin, sleeve, ...); the outermost ring is the visible opening.
	var best := PackedVector3Array()
	var best_r := -1.0
	_cut_layers = []
	var rp := skeleton.global_transform * _pose(root) if root >= 0 else Transform3D()
	var axis := rp.basis.y.normalized()
	for mi_idx in _mesh_data.size():
		var md: Dictionary = _mesh_data[mi_idx]
		var out := PackedVector3Array()
		var out_col := PackedColorArray()
		var mi: MeshInstance3D = md.mi
		var binds: Array[Transform3D] = md.binds
		var bind_bone: PackedInt32Array = md.bind_bone
		var skin_xf: Array[Transform3D] = []
		for i in bind_bone.size():
			skin_xf.append(mi.global_transform * _pose(bind_bone[i]) * binds[i] if bind_bone[i] >= 0 else mi.global_transform)
		for si in md.surfaces.size():
			var sp: Dictionary = _split[mi_idx][si]
			if sp.is_empty():
				continue
			var surf: Dictionary = md.surfaces[si]
			var verts: PackedVector3Array = surf.verts
			var bones: PackedInt32Array = surf.bones
			var weights: PackedFloat32Array = surf.weights
			var wpv: int = surf.wpv
			var uvs: PackedVector2Array = surf.uvs
			var img := _albedo_image(surf.get("material"))
			var flat := _surface_color(mi)
			for vi in sp.edge_verts:
				var pw := Vector3.ZERO
				for k in wpv:
					var wk := weights[vi * wpv + k]
					if wk > 0.0:
						pw += (skin_xf[bones[vi * wpv + k]] * verts[vi]) * wk
				out.append(pw)
				# the colour there (the jeans' blue, not the whole outfit's average)
				if img and vi < uvs.size():
					var uv := uvs[vi]
					var px := img.get_pixel(clampi(int(fposmod(uv.x, 1.0) * img.get_width()), 0, img.get_width() - 1),
							clampi(int(fposmod(uv.y, 1.0) * img.get_height()), 0, img.get_height() - 1))
					var mat := surf.get("material") as BaseMaterial3D
					out_col.append(px * (mat.albedo_color if mat else Color.WHITE))
				else:
					out_col.append(flat)
		if out.size() < 6:
			continue
		var mean_r := 0.0
		for p in out:
			var d := p - rp.origin
			mean_r += (d - axis * d.dot(axis)).length()
		mean_r /= out.size()
		_cut_layers.append([mean_r, mi, out, out_col])
		if mean_r > best_r:
			best_r = mean_r
			best = out
	return best


func _stub_out(stub_world: Transform3D, cap: Node3D, centroid := Vector3.ZERO) -> float:
	if not cap.has_meta("world_frame"):
		return 0.02
	var f: Transform3D = cap.get_meta("world_frame")
	var axis := stub_world.basis.y.normalized()
	var nrm := f.basis.y.normalized()
	var denom := axis.dot(nrm)
	if absf(denom) < 0.2:
		return 0.02
	var t := (f.origin - stub_world.origin).dot(nrm) / denom
	return clampf(t + 0.015, 0.012, 0.12)


func _track_stump(bone: int, node: Node) -> void:
	if not _stump_nodes.has(bone):
		_stump_nodes[bone] = []
	(_stump_nodes[bone] as Array).append(node.get_instance_id())


func _bind_for(md: Dictionary, bone: int) -> Transform3D:
	if md.bone_bind.has(bone):
		return md.binds[md.bone_bind[bone]]
	return skeleton.get_bone_global_rest(bone).affine_inverse()


## Outline of the cut where `root` separates from its parent, measured in the rest pose from the
## seam vertices: the ones skinned partly to the cut-off limb and partly to the body. The stump
## and the severed piece share this open edge, so both caps use it.
## Returns {} if no seam is found.
##   frame: cap frame in the first mesh's rest space, fitted to the seam (+Y = toward the limb)
##   radii: outline radius per angle around the seam, shrunk to sit inside the surface
##   dome:  how far the cap bulges outward
func _cross_section(root: int, side: float = -1.0, given_pts: PackedVector3Array = PackedVector3Array()) -> Dictionary:
	if root < 0 or _mesh_data.is_empty():
		return {}
	# Everything is measured in world space, on the mesh as it is posed right now.
	var root_pose := skeleton.global_transform * _pose(root)
	var joint := root_pose.origin
	var n := root_pose.basis.y.normalized()
	var u := n.cross(Vector3.FORWARD if absf(n.z) < 0.9 else Vector3.RIGHT).normalized()
	var w := u.cross(n).normalized()
	var subtree := {}
	var stack := [root]
	while not stack.is_empty():
		var bb: int = stack.pop_back()
		subtree[bb] = true
		stack.append_array(skeleton.get_bone_children(bb))
	# Seam = the open edge left on both sides when the limb's triangles are removed.
	var lo_w := 0.3
	var hi_w := 0.7

	var pts := given_pts
	for md in (_mesh_data if given_pts.is_empty() else []):
		var binds_bone: PackedInt32Array = md.bind_bone
		var binds: Array[Transform3D] = md.binds
		var in_tree := []
		var skin_xf: Array[Transform3D] = []
		for bi in binds_bone.size():
			in_tree.append(binds_bone[bi] >= 0 and subtree.has(binds_bone[bi]))
			skin_xf.append((md.mi as MeshInstance3D).global_transform * _pose(binds_bone[bi]) * binds[bi]
					if binds_bone[bi] >= 0 else (md.mi as MeshInstance3D).global_transform)
		for surf in md.surfaces:
			var verts: PackedVector3Array = surf.verts
			var bones: PackedInt32Array = surf.bones
			var weights: PackedFloat32Array = surf.weights
			var wpv: int = surf.wpv
			if bones.size() < verts.size() * wpv:
				continue
			for i in verts.size():
				var wt := 0.0
				for k in wpv:
					var bi := bones[i * wpv + k]
					if bi >= 0 and bi < in_tree.size() and in_tree[bi]:
						wt += weights[i * wpv + k]
				if wt <= lo_w or wt >= hi_w:
					continue
				var pw := Vector3.ZERO
				for k in wpv:
					var wk := weights[i * wpv + k]
					if wk > 0.0:
						pw += (skin_xf[bones[i * wpv + k]] * verts[i]) * wk
				pts.append(pw)
	if pts.size() < 8:
		return {}

	# Fit a plane to the seam ring: it can be tilted (an elbow seam runs diagonally).
	var c := Vector3.ZERO
	for p in pts:
		c += p
	c /= pts.size()
	var cxx := 0.0; var cxy := 0.0; var cxz := 0.0; var cyy := 0.0; var cyz := 0.0; var czz := 0.0
	for p in pts:
		var d := p - c
		cxx += d.x * d.x; cxy += d.x * d.y; cxz += d.x * d.z
		cyy += d.y * d.y; cyz += d.y * d.z; czz += d.z * d.z
	var cov := Basis(Vector3(cxx, cxy, cxz), Vector3(cxy, cyy, cyz), Vector3(cxz, cyz, czz))
	var tr := cxx + cyy + czz
	var shifted := Basis(Vector3(tr, 0, 0), Vector3(0, tr, 0), Vector3(0, 0, tr))
	for col in 3:
		shifted[col] -= cov[col]
	var nn := n
	for _it in 40:   # power iteration -> smallest-variance direction of the ring
		nn = (shifted * nn).normalized()
	if nn.dot(n) < 0.0:
		nn = -nn
	if nn.dot(n) < 0.5:
		nn = n   # degenerate ring: fall back to the bone axis
	n = nn
	u = n.cross(Vector3.FORWARD if absf(n.z) < 0.9 else Vector3.RIGHT).normalized()
	w = u.cross(n).normalized()

	var band := 0.025
	var bins := CAP_BINS
	var radii := PackedFloat32Array()
	radii.resize(bins)
	for p in pts:
		var d := p - c
		if absf(d.dot(n)) > band:
			continue
		var q := d - n * d.dot(n)
		var a := atan2(q.dot(w), q.dot(u))
		var bi := int(floor((a + PI) / TAU * bins)) % bins
		radii[bi] = maxf(radii[bi], q.length())
	var filled := []
	for r in radii:
		if r > 0.0:
			filled.append(r)
	if filled.size() < bins / 3:
		return {}
	filled.sort()
	var median: float = filled[filled.size() / 2]
	for i in bins:
		radii[i] = minf(radii[i], median * 1.5)
	for i in bins:
		if radii[i] > 0.0:
			continue
		var lo := 0.0
		var hi := 0.0
		for k in range(1, bins):
			if lo == 0.0 and radii[(i - k + bins) % bins] > 0.0:
				lo = radii[(i - k + bins) % bins]
			if hi == 0.0 and radii[(i + k) % bins] > 0.0:
				hi = radii[(i + k) % bins]
		radii[i] = (lo + hi) * 0.5
	for _pass in 2:
		var sm := radii.duplicate()
		for i in bins:
			sm[i] = radii[(i - 1 + bins) % bins] * 0.25 + radii[i] * 0.5 + radii[(i + 1) % bins] * 0.25
		radii = sm
	var mean := 0.0
	for i in bins:
		radii[i] *= CAP_INSET
		mean += radii[i]
	mean /= bins
	# Stump: the skin between the seam and the joint is pinched into a cone; the dome covers it.
	var dome := mean * 0.1
	return {"frame": Transform3D(Basis(u, n, w), c), "radii": radii, "dome": dome}


## A cap shaped to the limb's cross-section: muscle with a fat layer at the rim, domed slightly
## outward (+1 = along the cut-off limb, for the stump; -1 for the severed piece).
## Its world-space frame is stored in meta "world_frame". Falls back to the old ellipsoid.
func _fitted_cap_for_joint(root: int, outward: float, fallback_radius: float) -> MeshInstance3D:
	var cs := _cross_section(root, outward, _cut_points)
	if cs.is_empty():
		return _make_cap(fallback_radius)
	var rng := RandomNumberGenerator.new()
	rng.randomize()
	# A limb torn off, not sawn: finer than the cross-section's bins, every layer's edge irregular.
	var src: PackedFloat32Array = cs.radii
	var bins := 64
	var radii := PackedFloat32Array()
	radii.resize(bins)
	for i in bins:
		var x := float(i) * src.size() / bins
		var i0 := int(x) % src.size()
		radii[i] = lerpf(src[i0], src[(i0 + 1) % src.size()], x - floor(x))
	var mean := 0.0
	for r in radii:
		mean += r
	mean /= bins
	var dome: float = float(cs.dome) * outward
	# (Vertex colours are linear: dark, wet muscle and blood-stained fat.)
	var flesh_in := Color(0.06, 0.003, 0.003)
	var flesh_mid := Color(0.15, 0.011, 0.009)
	var flesh_hi := Color(0.24, 0.02, 0.016)
	var fat := Color(0.5, 0.32, 0.12)
	var blood := Color(0.09, 0.0, 0.0)
	# Rings from the centre out: [fraction of the outline, colour, how much it wanders]. The fat layer
	# under the skin is thin in places and thick in others; the muscle's edge wanders.
	var rings := [[0.0, flesh_in, 0.0], [0.3, flesh_mid, 0.08], [0.6, flesh_hi, 0.1], [0.84, flesh_mid, 0.06],
			[0.9, fat, 0.05], [1.0, fat, 0.0]]
	var wav := func(n: int) -> Array:
		# a smooth random wave round the ring: a few harmonics with random phases
		var h := []
		for k in n:
			h.append([rng.randi_range(2, 9), rng.randf() * TAU, rng.randf_range(0.3, 1.0)])
		return h
	var wave := func(h: Array, a: float) -> float:
		var v := 0.0
		for e in h:
			v += sin(a * float(e[0]) + float(e[1])) * float(e[2])
		return v / maxf(1.0, float(h.size()) * 0.6)
	var rim_h: Array = wav.call(4)
	# Muscle bellies bulge out of the cut unevenly (they pull back by different amounts when torn).
	var bulges := []
	for k in rng.randi_range(3, 6):
		bulges.append([rng.randf() * TAU, rng.randf_range(0.25, 0.75), rng.randf_range(0.25, 0.6), mean * rng.randf_range(0.2, 0.55)])
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var pts := []
	var cols := []
	var rim_r := PackedFloat32Array()
	rim_r.resize(bins)
	for ri in rings.size():
		var f: float = rings[ri][0]
		var h: Array = wav.call(3)
		var row := []
		var crow := []
		for i in bins:
			var a := -PI + (i + 0.5) * TAU / bins
			var ff := clampf(f + float(rings[ri][2]) * wave.call(h, a) + (rng.randf_range(-0.02, 0.02) if f > 0.0 else 0.0), 0.0, 1.0)
			# the skin's own edge: retracted unevenly, with small nicks
			var rr: float = radii[i] * ff * (1.0 + (0.07 * wave.call(rim_h, a) + rng.randf_range(-0.03, 0.02) if ri == rings.size() - 1 else 0.0))
			if ri == rings.size() - 1:
				rim_r[i] = rr
			var y := dome * (1.0 - ff * ff)
			for bg in bulges:
				var da := absf(wrapf(a - float(bg[0]), -PI, PI))
				var dr := absf(ff - float(bg[1]))
				y += outward * float(bg[3]) * exp(-(da * da) / (float(bg[2]) * float(bg[2])) - dr * dr / 0.03)
			y += outward * mean * 0.05 * rng.randf_range(-1.0, 1.0) * ff * (1.0 - ff) * 4.0
			row.append(Vector3(cos(a) * rr, y, sin(a) * rr))
			var c: Color = rings[ri][1]
			crow.append(c.lerp(blood, rng.randf_range(0.0, 0.45)) if ri < rings.size() - 2 else c.lerp(blood, rng.randf_range(0.1, 0.5)))
		pts.append(row)
		cols.append(crow)
	for ri in range(0, rings.size() - 1):
		for i in bins:
			var j := (i + 1) % bins
			for k in [[ri, i], [ri + 1, i], [ri, j], [ri, j], [ri + 1, i], [ri + 1, j]]:
				st.set_color(cols[k[0]][k[1]])
				st.add_vertex(pts[k[0]][k[1]])
	# Shreds of muscle hanging out of the cut.
	for k in rng.randi_range(5, 9):
		var a := rng.randf() * TAU
		var f := rng.randf_range(0.3, 0.85)
		var ri := radii[int((a / TAU) * bins) % bins]
		var base := Vector3(cos(a - PI) * ri * f, dome * (1.0 - f * f), sin(a - PI) * ri * f)
		var radial := Vector3(base.x, 0, base.z).normalized()
		var tip := base + Vector3(0, outward * mean * rng.randf_range(0.3, 0.8), 0) + radial * mean * rng.randf_range(-0.05, 0.15) \
				+ Vector3(rng.randf_range(-1, 1), 0, rng.randf_range(-1, 1)) * mean * 0.08
		var side := radial.cross(Vector3.UP).normalized() * mean * rng.randf_range(0.1, 0.25)
		var mid := base.lerp(tip, 0.55) + radial * mean * rng.randf_range(-0.05, 0.08)
		# a blunt, torn end, not a point
		var t0 := tip - side * rng.randf_range(0.2, 0.5)
		var t1 := tip + side * rng.randf_range(0.2, 0.5) + Vector3(0, outward * mean * rng.randf_range(-0.15, 0.1), 0)
		for q in [[base - side, flesh_mid], [base + side, flesh_mid], [mid + side * 0.7, flesh_hi], [base - side, flesh_mid], [mid + side * 0.7, flesh_hi], [mid - side * 0.7, flesh_hi],
				[mid - side * 0.7, flesh_hi], [mid + side * 0.7, flesh_hi], [t1, blood], [mid - side * 0.7, flesh_hi], [t1, blood], [t0, blood]]:
			st.set_color(q[1])
			st.add_vertex(q[0])
	# Torn layers round the edge: each cut layer (the clothes over the skin) torn ragged and peeled
	# outward, coloured from its own texture where it was cut, bloodied at the root. Cloth tears in
	# strips with notches and loose threads; skin in a short, uneven margin.
	var layers := _cut_layers.duplicate()
	layers.sort_custom(func(x, y): return float(x[0]) > float(y[0]))
	var outer_r: float = float(layers[0][0]) if not layers.is_empty() else 1.0
	var inv_frame: Transform3D = (cs.frame as Transform3D).affine_inverse()
	var done_skin := false
	var fr := SurfaceTool.new()
	fr.begin(Mesh.PRIMITIVE_TRIANGLES)
	var fringe := false
	for li in mini(layers.size(), 3):
		var mi: MeshInstance3D = layers[li][1]
		var cloth := _is_clothing(mi)
		if not cloth:
			if done_skin:
				continue
			done_skin = true
		var scale: float = clampf(float(layers[li][0]) / outer_r, 0.6, 1.0)
		# the layer's colour round the ring, from its cut vertices
		var ring_col := []
		ring_col.resize(bins)
		var lp: PackedVector3Array = layers[li][2]
		var lc: PackedColorArray = layers[li][3]
		var flat := _surface_color(mi)
		for i in bins:
			ring_col[i] = flat
		var bin_n := PackedInt32Array()
		bin_n.resize(bins)
		var bin_c := []
		for i in bins:
			bin_c.append(Color(0, 0, 0, 0))
		for k in lp.size():
			var q := inv_frame * lp[k]
			var bi := int(floor((atan2(q.z, q.x) + PI) / TAU * bins)) % bins
			bin_c[bi] += lc[k]
			bin_n[bi] += 1
		for i in bins:
			for d in bins / 2:      # the nearest bin with a sample
				var b2 := (i + (d / 2 + 1) * (1 if d % 2 == 0 else -1) + bins) % bins if d > 0 else i
				if bin_n[b2] > 0:
					ring_col[i] = (bin_c[b2] as Color) / float(bin_n[b2])
					break
		fringe = true
		var tear: float = mean * (0.45 if cloth else 0.4)
		var flare := 0.5 if cloth else 0.45
		# the torn edge's reach round the ring: a slow wander, strips torn long, notches torn short
		var lh: Array = wav.call(3)
		var reach := PackedFloat32Array()
		reach.resize(bins * 2)
		for k in bins * 2:
			var a := -PI + (k * 0.5 + 0.25) * TAU / bins
			reach[k] = tear * clampf(0.45 + 0.3 * wave.call(lh, a) + rng.randf_range(-0.25, 0.25), 0.05, 1.2)
		for n_strip in (rng.randi_range(2, 4) if cloth else rng.randi_range(1, 3)):
			var k0 := rng.randi_range(0, bins * 2 - 1)
			var wd := rng.randi_range(2, 6)
			var gain := rng.randf_range(1.6, 2.6)
			for k in wd:
				reach[(k0 + k) % (bins * 2)] *= gain * (0.85 + 0.3 * rng.randf())
		for n_notch in rng.randi_range(3, 7):
			var k0 := rng.randi_range(0, bins * 2 - 1)
			for k in rng.randi_range(1, 3):
				reach[(k0 + k) % (bins * 2)] *= rng.randf_range(0.05, 0.3)
		var lift := -outward * mean * 0.02
		for i in bins:
			var j := (i + 1) % bins
			var a0 := -PI + (i + 0.5) * TAU / bins
			var a1 := -PI + (i + 1.5) * TAU / bins
			var r0: float = rim_r[i] * scale * 1.01
			var r1: float = rim_r[j] * scale * 1.01
			var p0 := Vector3(cos(a0) * r0, lift, sin(a0) * r0)
			var p1 := Vector3(cos(a1) * r1, lift, sin(a1) * r1)
			var tips := []
			for h in 2:
				var k := i * 2 + h
				var at := lerpf(a0, a1, h * 0.5 + rng.randf_range(-0.15, 0.15))
				var rr: float = lerpf(r0, r1, h * 0.5) * (1.0 + flare * reach[k] / maxf(mean, 1e-4))
				tips.append(Vector3(cos(at) * rr, lift + outward * reach[k] * rng.randf_range(0.6, 0.95), sin(at) * rr))
			var k2 := (j * 2) % (bins * 2)
			var rr2: float = r1 * (1.0 + flare * reach[k2] / maxf(mean, 1e-4))
			var at2 := a1 + rng.randf_range(-0.1, 0.1) * TAU / bins
			var t2 := Vector3(cos(at2) * rr2, lift + outward * reach[k2] * 0.8, sin(at2) * rr2)
			var c0: Color = (ring_col[i] as Color).srgb_to_linear()
			var c1: Color = (ring_col[j] as Color).srgb_to_linear()
			var root0 := c0.lerp(blood, 0.6)
			var root1 := c1.lerp(blood, 0.6)
			var tip_c := c0.lerp(blood, 0.15 if cloth else 0.3).darkened(rng.randf_range(0.0, 0.2))
			for q in [[p0, root0], [p1, root1], [tips[1], tip_c], [p0, root0], [tips[1], tip_c], [tips[0], tip_c],
					[p1, root1], [t2, tip_c], [tips[1], tip_c]]:
				fr.set_color(q[1])
				fr.add_vertex(q[0])
		if cloth:
			# loose threads hanging from the torn edge
			for n_th in rng.randi_range(4, 9):
				var i := rng.randi_range(0, bins - 1)
				var a := -PI + (i + 0.5) * TAU / bins
				var r: float = rim_r[i] * scale * 1.02
				var base := Vector3(cos(a) * r, lift + outward * reach[i * 2] * 0.5, sin(a) * r)
				var tip := base + Vector3(cos(a) * mean * rng.randf_range(0.05, 0.3), outward * tear * rng.randf_range(0.8, 2.0),
						sin(a) * mean * rng.randf_range(0.05, 0.3))
				var sd := Vector3(-sin(a), 0, cos(a)) * 0.0012
				var tc: Color = (ring_col[i] as Color).srgb_to_linear()
				for q in [base - sd, base + sd, tip]:
					fr.set_color(tc)
					fr.add_vertex(q)
	st.generate_normals()
	var mi_cap := MeshInstance3D.new()
	var am: ArrayMesh = st.commit()
	am.surface_set_material(0, cap_material())
	if fringe:
		# (torn skin and cloth are matte; the wet flesh's gloss made the flaps glare white)
		fr.generate_normals()
		fr.commit(am)
		am.surface_set_material(am.get_surface_count() - 1, _fringe_material())
	mi_cap.mesh = am
	mi_cap.set_meta("world_frame", cs.frame)
	return mi_cap


var _fringe_mat: StandardMaterial3D
func _fringe_material() -> StandardMaterial3D:
	if _fringe_mat == null:
		_fringe_mat = StandardMaterial3D.new()
		_fringe_mat.vertex_color_use_as_albedo = true
		_fringe_mat.roughness = 0.9
		_fringe_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	return _fringe_mat


func cap_material() -> StandardMaterial3D:
	if _cap_mat == null:
		_cap_mat = StandardMaterial3D.new()
		_cap_mat.vertex_color_use_as_albedo = true
		_cap_mat.roughness = 0.3
		_cap_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	return _cap_mat


## Cuts the triangles skinned to bone_set out of every mesh, in their current pose,
## and drops them as a rigid body.
func _build_severed_piece(bone_set: Dictionary, joint_world: Vector3, bone_dir: Vector3,
		radius: float, fling: Vector3) -> void:
	var pieces := []          # [md, ArrayMesh]
	var all_points := PackedVector3Array()
	var sum := Vector3.ZERO
	var nsum := 0

	if _split.is_empty():
		_split = _limb_split(bone_set)
	for mi_idx in _mesh_data.size():
		var md: Dictionary = _mesh_data[mi_idx]
		var mi: MeshInstance3D = md.mi
		var binds: Array[Transform3D] = md.binds
		var bind_bone: PackedInt32Array = md.bind_bone
		var to_world := mi.global_transform
		var skin_xf: Array[Transform3D] = []
		for i in binds.size():
			var b := bind_bone[i]
			skin_xf.append(to_world * _pose(b) * binds[i] if b >= 0 else to_world)

		var am := ArrayMesh.new()
		for si in md.surfaces.size():
			var surf: Dictionary = md.surfaces[si]
			var sp: Dictionary = _split[mi_idx][si]
			if sp.is_empty() or (sp.limb_tris as PackedInt32Array).is_empty():
				continue
			var verts: PackedVector3Array = surf.verts
			var bones: PackedInt32Array = surf.bones
			var weights: PackedFloat32Array = surf.weights
			var wpv: int = surf.wpv
			var indices: PackedInt32Array = surf.indices
			var remap := {}
			var out_idx := PackedInt32Array()
			for t in sp.limb_tris:
				for k3 in 3:
					var vi := indices[t * 3 + k3]
					if not remap.has(vi):
						remap[vi] = remap.size()
					out_idx.append(remap[vi])

			var normals: PackedVector3Array = surf.normals
			var uvs: PackedVector2Array = surf.uvs
			var custom: PackedFloat32Array = surf.custom
			var nv := remap.size()
			var o_verts := PackedVector3Array()
			var o_norm := PackedVector3Array()
			var o_uv := PackedVector2Array()
			var o_custom := PackedFloat32Array()
			o_verts.resize(nv)
			o_norm.resize(nv)
			o_uv.resize(nv if uvs.size() == verts.size() else 0)
			o_custom.resize(nv * 4)
			for vi in remap.keys():
				var j: int = remap[vi]
				var pos := Vector3.ZERO
				var nrm := Vector3.ZERO
				var has_n := normals.size() == verts.size()
				for k in wpv:
					var w := weights[vi * wpv + k]
					if w <= 0.0:
						continue
					var xf: Transform3D = skin_xf[bones[vi * wpv + k]]
					pos += (xf * verts[vi]) * w
					if has_n:
						nrm += (xf.basis * normals[vi]) * w
				o_verts[j] = pos
				o_norm[j] = nrm.normalized() if has_n else Vector3.UP
				if o_uv.size() > 0:
					o_uv[j] = uvs[vi]
				for q in 4:
					o_custom[j * 4 + q] = custom[vi * 4 + q]
				all_points.append(pos)
				sum += pos
				nsum += 1
			var arrays := []
			arrays.resize(Mesh.ARRAY_MAX)
			arrays[Mesh.ARRAY_VERTEX] = o_verts
			arrays[Mesh.ARRAY_NORMAL] = o_norm
			if o_uv.size() > 0:
				arrays[Mesh.ARRAY_TEX_UV] = o_uv
			arrays[Mesh.ARRAY_CUSTOM0] = o_custom
			arrays[Mesh.ARRAY_INDEX] = out_idx
			am.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays, [], {},
					Mesh.ARRAY_CUSTOM_RGBA_FLOAT << Mesh.ARRAY_FORMAT_CUSTOM0_SHIFT)
			am.surface_set_material(am.get_surface_count() - 1, surf.material)
		if am.get_surface_count() > 0:
			pieces.append([md, am])

	if nsum == 0:
		return
	var centroid := sum / float(nsum)

	var body := RigidBody3D.new()
	body.name = "SeveredPiece"
	body.collision_layer = debris_layer
	body.collision_mask = ground_mask
	body.mass = 2.0
	for pc in pieces:
		var md: Dictionary = pc[0]
		var am: ArrayMesh = pc[1]
		# Vertices were built in world space; shift them so the body origin is the centroid.
		var shifted := ArrayMesh.new()
		for s in am.get_surface_count():
			var arr := am.surface_get_arrays(s)
			var v: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
			for i in v.size():
				v[i] -= centroid
			arr[Mesh.ARRAY_VERTEX] = v
			shifted.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr, [], {},
					Mesh.ARRAY_CUSTOM_RGBA_FLOAT << Mesh.ARRAY_FORMAT_CUSTOM0_SHIFT)
			shifted.surface_set_material(s, am.surface_get_material(s))
		var pmi := MeshInstance3D.new()
		pmi.mesh = shifted
		pmi.material_overlay = md.material   # wounds stay visible on the severed piece
		body.add_child(pmi)

	var hull := PackedVector3Array()
	var step := maxi(1, all_points.size() / 200)
	for i in range(0, all_points.size(), step):
		hull.append(all_points[i] - centroid)
	var shape := ConvexPolygonShape3D.new()
	shape.points = hull
	var cs := CollisionShape3D.new()
	cs.shape = shape
	body.add_child(cs)

	# Caps: at the cut, and at any joint further down that was already severed earlier.
	var md0: Dictionary = _mesh_data[0]
	var mi0: MeshInstance3D = md0.mi
	var root_bone := -1
	for b in bone_set.keys():
		if not bone_set.has(skeleton.get_bone_parent(b)):
			root_bone = b
	var cap := _fitted_cap_for_joint(root_bone, -1.0, radius)
	body.add_child(cap)
	if cap.has_meta("world_frame"):
		var wt: Transform3D = cap.get_meta("world_frame")
		cap.transform = Transform3D(wt.basis, wt.origin - centroid)
	else:
		cap.transform = Transform3D(_basis_from_up(bone_dir), joint_world - centroid)
	# The limb's bones go with it; the cut bone ends stick out of the open end.
	for b in bone_set.keys():
		if not _bones.has(b):
			continue
		var bw: Transform3D = skeleton.global_transform * _pose(b)
		var parts: Array = _bones[b].get("pieces", [])
		if parts.is_empty() and _bones[b].mesh != null:
			parts = [[_bones[b].mesh, Transform3D(), ""]]
		for e in parts:
			var bm := MeshInstance3D.new()
			bm.mesh = e[0]
			bm.material_override = GoreBones.cartilage_material() if GoreAnatomy.is_cartilage(String(e[2])) else GoreBones.bone_material()
			body.add_child(bm)
			var pw: Transform3D = bw * (e[1] as Transform3D)
			bm.transform = Transform3D(pw.basis, pw.origin - centroid)
		if b == root_bone:
			for e in _bones[b].prox:
				var sw: Transform3D = bw * Transform3D(Basis(Vector3.RIGHT, PI), e[0])
				var stub := GoreBones.make_stub(float(e[1]), 0.03, _stub_out(sw, cap, centroid))
				body.add_child(stub)
				stub.transform = Transform3D(sw.basis, sw.origin - centroid)

	_fx_root().add_child(body, true)
	body.global_transform = Transform3D(Basis.IDENTITY, centroid)
	# Caps and bone ends from earlier cuts further down this limb travel with the piece.
	for b in bone_set.keys():
		for nid in _stump_nodes.get(b, []):
			var node := instance_from_id(nid) as Node3D
			if node:
				node.reparent(body, true)
		_stump_nodes.erase(b)
	body.linear_velocity = fling + Vector3.UP * 1.5 + Vector3(randf_range(-0.5, 0.5), 0, randf_range(-0.5, 0.5))
	body.angular_velocity = Vector3(randf_range(-6, 6), randf_range(-6, 6), randf_range(-6, 6))

	# A short bleed from the cut end of the piece.
	var drip := GoreBlood.of(self).drip(body, joint_world, 1.0)
	_stop_emitter_later(drip, bleed_seconds, false)
	if debris_lifetime > 0.0:
		_free_later(body, debris_lifetime)


func _die() -> void:
	is_dead = true
	health = 0.0
	if medical and medical.state != GoreMedical.State.DEAD:
		medical.die("killed")
	died.emit()
	if ragdoll_on_death:
		start_ragdoll()


var _ragdolled := false


## Goes limp (unconscious, cardiac arrest or dead): starts the ragdoll if one was built.
func start_ragdoll() -> void:
	if _ragdolled or not skeleton:
		return
	_ragdolled = true
	if true:
		for sim in skeleton.find_children("*", "PhysicalBoneSimulator3D", true, false):
			var pbs := sim.find_children("*", "PhysicalBone3D", true, false)
			if pbs.size() > 0:
				GoreRagdollBuilder.refresh_exceptions(sim, skeleton)
				# Start from the body's pose now: after a ragdoll has stopped (a character who came
				# round and got up) its bodies stay where they fell and would start from there.
				for n in pbs:
					var pb := n as PhysicalBone3D
					var bi := skeleton.find_bone(pb.bone_name)
					if bi >= 0:
						pb.global_transform = skeleton.global_transform * _pose(bi) * pb.body_offset
						pb.linear_velocity = Vector3.ZERO
						pb.angular_velocity = Vector3.ZERO
				(sim as PhysicalBoneSimulator3D).physical_bones_start_simulation()
		# Keep the dismember modifier running after the ragdoll.
		if _modifier:
			skeleton.move_child(_modifier, -1)
