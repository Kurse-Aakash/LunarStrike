## Basic first-person shooter controller wired to the gore system.
##
## Movement: WASD, Shift to sprint, Ctrl / C to crouch, Space to jump, mouse to look.
## Weapon: left mouse fires a hitscan rifle; right mouse aims down sights; Esc frees the mouse.
## A hit on a GoreComponent character gets an entry wound, the internal trace (bones and organs), an
## exit wound where the round leaves the body, and organ-based damage. A shot that will kill can play
## the x-ray kill cam.
##
## The player has the same physical body as the other characters (`physical_body`): the MakeHuman
## model with its GoreComponent (hitboxes, skeleton, organs) and a CharacterAnimator following this
## controller. Rounds that hit it (`shot_by`) are traced through its bones and organs like anyone's; the
## body's medical model is the player's own (`medical`). In first person (`first_person_body`) you see
## the body without its head, from its own eye, holding its own rifle; when you go down the camera
## stays on its head, and if you come round you get up again.
##
## Input actions are created at startup if the project doesn't define them, so it works as a drop-in.
class_name FPSPlayer
extends CharacterBody3D

@export_group("Movement")
@export var walk_speed := 4.0
@export var sprint_speed := 7.0
@export var crouch_speed := 2.0
@export var jump_velocity := 4.6
@export var mouse_sensitivity := 0.0022
@export var acceleration := 12.0
@export var air_control := 0.3

@export_group("Weapon")
@export var damage := 55.0
@export var fire_interval := 0.35        ## seconds between shots
@export var max_range := 300.0
@export_flags_3d_physics var world_mask: int = 1
@export_flags_3d_physics var hitbox_mask: int = 1 << 5   ## GoreComponent.hitbox_layer
@export var recoil := 0.018              ## radians of kick per shot
@export var ads_fov := 30.0

@export_group("Medical")
## How far away a character can be inspected and treated (E).
@export var treat_range := 2.5
## What the player carries at the start (item id -> count; see GoreInventory.ITEMS).
@export var loadout := {
	"field_dressing": 8, "packing_bandage": 4, "elastic_bandage": 4, "quikclot": 4, "tourniquet": 2,
	"splint": 2, "morphine": 2, "epinephrine": 2, "painkillers": 4, "blood_500": 2, "saline_500": 1,
	"surgical_kit": 1, "personal_aid_kit": 1,
}

@export_group("Body")
## Give the player a physical body (hitboxes, skeleton and organs; animated, ragdolls when down).
@export var physical_body := true
@export_file("*.glb", "*.tscn") var body_model := "res://makehuman_male.glb"
## Render layer for your own body: your camera doesn't draw it (other cameras do).
@export_flags_3d_render var body_render_layer: int = 1 << 19
## Render layer for the first-person rifle on the camera (the view model, used only without
## first_person_body): other cameras should leave it out of their cull mask.
@export_flags_3d_render var view_model_render_layer: int = 1 << 18
## See your own body in first person: a copy of it without the head and neck (render layer below,
## drawn only by your camera), the camera at the body's eye, and the body's own arms and rifle in
## place of the view model. Off: the body is invisible to you and the view-model rifle is shown.
@export var first_person_body := true
## Render layer for that headless copy: other cameras should leave it out (they draw the whole body).
@export_flags_3d_render var first_person_render_layer: int = 1 << 17

@export_group("Kill cam")
@export var killcam_enabled := true
@export_range(0.0, 1.0) var killcam_chance := 1.0   ## of lethal shots
## Share of the round's damage that carries on into the next hitbox after leaving one.
@export_range(0.0, 1.0) var overpenetration := 0.55
## Whether this weapon can take a limb off at a joint. A rifle round punches through a joint
## (breaking it, bleeding hard) but doesn't sever; heavy weapons can.
@export var severs_limbs := false
## Whether the rifle can take limbs off a dead body (a joint shot severs it; rounds anywhere on a limb
## wear it down, see GoreComponent.corpse_limb_damage), even when it can't sever on the living.
@export var severs_corpses := true
@export var ricochet_chance := 0.25

signal fired(hit: Dictionary)
signal hit_character(gore: GoreComponent, report: Dictionary)

var camera: Camera3D
var muzzle: Node3D
var _head: Node3D
var _base_fov := 75.0
var _pitch := 0.0
var _cooldown := 0.0
var _recoil_kick := 0.0
var _crouched := false
var _shape: CollisionShape3D
var _gun: Node3D
var _flash: OmniLight3D
var _crosshair: Control
var _reticle: Control
var _busy_killcam: GoreKillCam
## The player's own health (ACE3-style medical simulation).
var medical: GoreMedical
var medical_hud: GoreMedicalHUD
## What the player carries, and the treatment actions.
var inventory: GoreInventory
var medic: GoreMedic
var _patient_gore: GoreComponent
var _treat_pos := Vector3.ZERO
var _hurt: ColorRect
## The physical body (physical_body): its holder, gore component and animator.
var body: Node3D
var body_gore: GoreComponent
var body_anim: CharacterAnimator
var _down := false                  # the body is a ragdoll (unconscious, in arrest or dead)

const STAND_HEIGHT := 1.75
const CROUCH_HEIGHT := 1.1


func _ready() -> void:
	_ensure_input()
	_build()
	if DisplayServer.get_name() != "headless":
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


func _build() -> void:
	_shape = CollisionShape3D.new()
	var cap := CapsuleShape3D.new()
	cap.radius = 0.32
	cap.height = STAND_HEIGHT
	_shape.shape = cap
	_shape.position.y = STAND_HEIGHT * 0.5
	add_child(_shape)
	_head = Node3D.new()
	_head.position.y = STAND_HEIGHT - 0.12
	add_child(_head)
	camera = Camera3D.new()
	camera.fov = _base_fov
	camera.near = 0.03
	_head.add_child(camera)
	camera.current = true
	# The view-model rifle (when the body isn't drawn in first person): the LC-20C, held at the lower right.
	_gun = Node3D.new()
	_gun.position = Vector3(0.18, -0.17, -0.35)
	camera.add_child(_gun)
	var lc := WeaponRig.RIFLE_SCENE.instantiate() as Node3D
	# weapon frame -> view: turned to point down -Z, its sight line on the camera's axis when aiming
	# (the gun then sits at (0, -0.105, -0.3), the sight 7 cm ahead of the eye)
	lc.transform = Transform3D(Basis(Vector3.UP, PI), Vector3(0, 0.105, 0.23) - Basis(Vector3.UP, PI) * WeaponRig.RIFLE_SIGHT)
	_gun.add_child(lc)
	for mi in lc.find_children("*", "VisualInstance3D", true, false):
		(mi as VisualInstance3D).layers = view_model_render_layer
	muzzle = Node3D.new()
	muzzle.position = lc.transform * WeaponRig.RIFLE_MUZZLE
	_gun.add_child(muzzle)
	_flash = OmniLight3D.new()
	_flash.light_color = Color(1.0, 0.75, 0.4)
	_flash.omni_range = 3.0
	_flash.light_energy = 0.0
	muzzle.add_child(_flash)
	# Crosshair.
	var layer := CanvasLayer.new()
	add_child(layer)
	_crosshair = Control.new()
	_crosshair.set_anchors_preset(Control.PRESET_FULL_RECT)
	_crosshair.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layer.add_child(_crosshair)
	_crosshair.draw.connect(func():
		var c := _crosshair.size * 0.5
		var gap := 4.0 + _recoil_kick * 400.0
		var col := Color(1, 1, 1, 0.85)
		for d in [Vector2.RIGHT, Vector2.LEFT, Vector2.UP, Vector2.DOWN]:
			_crosshair.draw_line(c + d * gap, c + d * (gap + 8.0), col, 2.0)
		_crosshair.draw_circle(c, 1.5, col))
	# Aiming the rifle: its optic feeds the helmet, which draws the reticle (you look over the optic).
	_reticle = Control.new()
	_reticle.set_anchors_preset(Control.PRESET_FULL_RECT)
	_reticle.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_reticle.visible = false
	layer.add_child(_reticle)
	_reticle.draw.connect(func():
		var c := _reticle.size * 0.5
		var col := Color(0.48, 0.91, 0.88, 0.9)
		_reticle.draw_arc(c, 11.0, 0.0, TAU, 48, col, 1.5, true)
		for d in [Vector2.RIGHT, Vector2.LEFT, Vector2.DOWN]:
			_reticle.draw_line(c + d * 15.0, c + d * 24.0, col, 1.5, true)
		_reticle.draw_circle(c, 1.4, col))
	# Medical: own vitals, a pain / blood-loss vignette, and the treatment panel.
	medical = GoreMedical.new()
	add_child(medical)
	_hurt = ColorRect.new()
	_hurt.set_anchors_preset(Control.PRESET_FULL_RECT)
	_hurt.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hurt.color = Color(0, 0, 0, 0)
	layer.add_child(_hurt)
	inventory = GoreInventory.new()
	inventory.name = "Inventory"
	inventory.loadout = loadout.duplicate()
	add_child(inventory)
	medic = GoreMedic.new()
	medic.inventory = inventory
	add_child(medic)
	medical_hud = GoreMedicalHUD.new()
	layer.add_child(medical_hud)
	medical_hud.patient = medical
	medical_hud.medic = medic
	hit_character.connect(func(g, r): medical_hud.show_hit(g, r))
	medical_hud.inventory = inventory
	if physical_body:
		_build_body()


## The body: a holder facing the view (the model faces +Z, the view -Z), the model, and a gore
## component that uses the player's own medical model and inventory. The animator is added once the
## gore component is set up (see _process).
func _build_body() -> void:
	var root := Node3D.new()
	root.name = "BodyRoot"
	root.rotation.y = PI
	add_child(root)
	body = Node3D.new()
	body.name = "Body"
	root.add_child(body)
	get_tree().node_added.connect(_hide_own)
	var model: Node3D = (load(body_model) as PackedScene).instantiate()
	body.add_child(model)
	body_gore = GoreComponent.new()
	body_gore.name = "GoreComponent"
	body_gore.medical = medical          # one medical model: the HUD's and the body's
	body_gore.inventory = inventory
	medical.state_changed.connect(body_gore._on_medical_state)
	body.add_child(body_gore)
	camera.cull_mask &= ~body_render_layer
	if first_person_body:
		_gun.visible = false          # the body's own rifle instead
		camera.near = 0.02            # the camera sits in the head: the shoulders and the stock are close
	for n in root.find_children("*", "VisualInstance3D", true, false):
		_hide_own(n)


## Which cameras draw what of the body (also for anything added later):
## - the headless first-person copy: your camera only (first_person_render_layer);
## - the body itself, its organs, bones and wounds: other cameras only (body_render_layer);
## - its weapons and their effects (beside the body under BodyRoot): everyone in first person,
##   else other cameras only.
func _hide_own(n: Node) -> void:
	if body == null or not n is VisualInstance3D or not body.get_parent().is_ancestor_of(n):
		return
	var vi := n as VisualInstance3D
	if n.has_meta("first_person_view"):
		vi.layers = first_person_render_layer
	elif first_person_body and not body.is_ancestor_of(n):
		pass                                   # weapons: drawn for everyone
	else:
		vi.layers = body_render_layer


## The body as you see it in first person: each skinned mesh copied without the triangles on the head
## and neck (hair, eyebrows, eyes and lashes not at all), sharing the skin, the materials and the wound
## overlay, so wounds show on it too. Rebuilt when a limb is severed (that cuts the meshes).
func _build_first_person_view() -> void:
	var sk := body_gore.skeleton
	for c in sk.get_children():
		if c.has_meta("first_person_view"):
			sk.remove_child(c)
			c.queue_free()
	var head := {}
	var stack := [sk.find_bone("neck_01")]
	while not stack.is_empty():
		var b: int = stack.pop_back()
		if b < 0:
			continue
		head[b] = true
		stack.append_array(Array(sk.get_bone_children(b)))
	for c in sk.get_children():
		var mi := c as MeshInstance3D
		if mi == null or mi.skin == null or mi.mesh == null or not mi.visible or mi.has_meta("first_person_view"):
			continue
		var twin := _without_head(mi, head, sk)
		if twin == null:
			continue
		twin.name = "FirstPerson_" + mi.name
		twin.set_meta("first_person_view", true)
		sk.add_child(twin)
		twin.skeleton = NodePath("..")
		twin.transform = mi.transform
	# Your shadow: your camera doesn't draw the body (and so not its shadow either), so a shadow-only
	# copy of all of it, head and hair too, casts it for your view.
	for c in sk.get_children():
		var mi := c as MeshInstance3D
		if mi == null or mi.skin == null or mi.mesh == null or not mi.visible or mi.has_meta("first_person_view"):
			continue
		var sh := MeshInstance3D.new()
		sh.name = "FirstPersonShadow_" + mi.name
		sh.set_meta("first_person_view", true)
		sh.set_meta("shadow_only", true)
		sh.mesh = mi.mesh
		sh.skin = mi.skin
		sh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY
		sk.add_child(sh)
		sh.skeleton = NodePath("..")
		sh.transform = mi.transform


## A copy of a skinned mesh instance without the triangles whose corners are mostly weighted to the
## `head` bones (null if nothing is left).
func _without_head(mi: MeshInstance3D, head: Dictionary, sk: Skeleton3D) -> MeshInstance3D:
	var head_bind := {}
	for i in mi.skin.get_bind_count():
		var b := mi.skin.get_bind_bone(i)
		if b < 0:
			b = sk.find_bone(mi.skin.get_bind_name(i))
		if head.has(b):
			head_bind[i] = true
	var am := ArrayMesh.new()
	var mats := []
	for si in mi.mesh.get_surface_count():
		var arrays := mi.mesh.surface_get_arrays(si)
		var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var bones: PackedInt32Array = arrays[Mesh.ARRAY_BONES]
		var weights: PackedFloat32Array = arrays[Mesh.ARRAY_WEIGHTS]
		var n := verts.size()
		if n == 0 or bones.is_empty():
			continue
		var k := bones.size() / n
		var hw := PackedFloat32Array()
		hw.resize(n)
		for v in n:
			var w := 0.0
			for j in k:
				if head_bind.has(bones[v * k + j]):
					w += weights[v * k + j]
			hw[v] = w
		var idx: PackedInt32Array = arrays[Mesh.ARRAY_INDEX] if arrays[Mesh.ARRAY_INDEX] != null else PackedInt32Array(range(n))
		var keep := PackedInt32Array()
		for t in range(0, idx.size() - 2, 3):
			if hw[idx[t]] + hw[idx[t + 1]] + hw[idx[t + 2]] < 1.2:     # under 0.4 on average
				keep.append(idx[t])
				keep.append(idx[t + 1])
				keep.append(idx[t + 2])
		if keep.is_empty():
			continue
		arrays[Mesh.ARRAY_INDEX] = keep
		# keep the custom channels' formats (the wound overlay's data) and the 8-weight skinning
		var fmt: int = (mi.mesh as ArrayMesh).surface_get_format(si)
		var flags := Mesh.ARRAY_FLAG_USE_8_BONE_WEIGHTS if k == 8 else 0
		for c in 4:
			var shift := Mesh.ARRAY_FORMAT_CUSTOM0_SHIFT + c * Mesh.ARRAY_FORMAT_CUSTOM_BITS
			flags |= ((fmt >> shift) & Mesh.ARRAY_FORMAT_CUSTOM_MASK) << shift
		am.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays, [], {}, flags)
		mats.append(mi.get_active_material(si))
	if am.get_surface_count() == 0:
		return null
	var twin := MeshInstance3D.new()
	twin.mesh = am
	twin.skin = mi.skin
	for si in mats.size():
		twin.set_surface_override_material(si, mats[si])
	twin.material_overlay = mi.material_overlay
	twin.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF   # the body itself casts them
	return twin


## The body's hitboxes (your own shots and the treatment ray pass through them).
func _own_hitboxes() -> Array[RID]:
	var out: Array[RID] = []
	if body_gore:
		for b in body_gore._hitbox_bodies.values():
			if is_instance_valid(b):
				out.append((b as CollisionObject3D).get_rid())
	return out


## Each frame: the animator once the body is set up, then what the controller is doing.
func _update_body(delta: float) -> void:
	if body_gore == null or not body_gore._ready_done:
		return
	if body_anim == null:
		GoreRagdollBuilder.build(body_gore)
		for pb in body.find_children("*", "PhysicalBone3D", true, false):
			add_collision_exception_with(pb)       # the ragdoll doesn't fight the capsule
		body_anim = CharacterAnimator.new()
		body_anim.name = "CharacterAnimator"
		body_anim.armed = true
		body_anim.drop_weapon = false
		body_anim.stumble_chance = 0.0
		body.add_child(body_anim)
		body_anim.start_following()
		if first_person_body:
			body_anim.weapon.shouldered = true
			_build_first_person_view()
			# the camera goes to the eye once the body's pose is final for the frame (placed earlier it
			# would be a frame behind the rifle, which is placed from the same eye)
			body_gore.skeleton.skeleton_updated.connect(_place_first_person_camera)
			body_gore.region_severed.connect(func(_r): _build_first_person_view.call_deferred())
	body_anim.follow_velocity = velocity
	body_anim.follow_on_floor = is_on_floor()
	body_anim.sprint = Input.is_action_pressed("fps_sprint") and velocity.length() > walk_speed + 0.5
	body_anim.set_stance("crouch" if _crouched else "stand")
	if body_anim.weapon:
		body_anim.weapon.aiming = Input.is_action_pressed("fps_aim") and is_conscious()
		body_anim.weapon.aim_dir = -_head.global_basis.z
		body_anim.weapon.look_pitch = -_pitch       # the body looks up and down with you
	# Down: the camera goes with the head. Up again: back to the eyes, and the body gets up.
	var ragdolled: bool = body_gore._ragdolled
	if ragdolled and not _down:
		_down = true
		camera.top_level = true
		_gun.visible = false
	if _down:
		if medical.is_conscious() and not body_gore.is_dead:
			_get_up()
		else:
			camera.global_transform = camera.global_transform.interpolate_with(_head_view(), minf(delta * 10.0, 1.0))


## Where the eyes are on the body's head, looking where the face points (for the camera when down).
## Read from the ragdoll's head body: outside the skeleton's update the bone poses are the animation's
## from before the ragdoll took over.
func _head_view() -> Transform3D:
	var sk := body_gore.skeleton
	var hb := sk.find_bone("head")
	var g := sk.get_bone_global_pose(hb)
	for n in sk.find_children("*", "PhysicalBone3D", true, false):
		var pb := n as PhysicalBone3D
		if pb.bone_name == "head":
			g = sk.global_transform.affine_inverse() * pb.global_transform * pb.body_offset.affine_inverse()
	var turn := (g.basis * sk.get_bone_global_rest(hb).basis.inverse()).orthonormalized()
	var xf := sk.global_transform
	var eye := xf * (g.origin + turn * Vector3(0, 0.09, 0.1))
	var fwd := (xf.basis * (turn * Vector3(0, 0, 1))).normalized()
	var up := (xf.basis * (turn * Vector3.UP)).normalized()
	return Transform3D(Basis.looking_at(fwd, up), eye)


## Come round after being down: the ragdoll stops, the capsule moves to where the body lies, the
## camera goes back to the eyes, and the body gets up from prone.
func _get_up() -> void:
	var sk := body_gore.skeleton
	var pelvis := sk.global_transform * sk.get_bone_global_pose(sk.find_bone("pelvis")).origin
	for n in sk.find_children("*", "PhysicalBone3D", true, false):
		if (n as PhysicalBone3D).bone_name == "pelvis":
			pelvis = (n as Node3D).global_position       # where the ragdoll lies
	for sim in sk.find_children("*", "PhysicalBoneSimulator3D", true, false):
		(sim as PhysicalBoneSimulator3D).physical_bones_stop_simulation()
	body_gore._ragdolled = false
	global_position = Vector3(pelvis.x, global_position.y, pelvis.z)
	velocity = Vector3.ZERO
	_down = false
	camera.top_level = false
	camera.transform = Transform3D()
	_gun.visible = not first_person_body
	body_anim.revive()


## A round fired at the player from `from` along `dir`: traced through the body's hitboxes, bones and
## organs like a shot at any character (entry and exit wounds, fractures, organ injuries in your
## medical model), carrying on through an arm into the chest (overpenetration) as your own rounds do.
## Returns the report of the first hitbox it hit, with "through": the reports of the next ones
## ({} if it missed the body). Without a physical body, a hit is guessed from the height it passes at.
func shot_by(from: Vector3, dir: Vector3, dmg := 55.0) -> Dictionary:
	dir = dir.normalized()
	if body_gore == null or not body_gore._ready_done:
		var h := clampf(from.y + dir.y * from.distance_to(global_position) - global_position.y, 0.0, 2.0)
		take_hit("head" if h > 1.5 else ("body" if h > 0.9 else "left_leg"), "velocity", 0.5, dmg / 50.0)
		return {}
	var space := get_world_3d().direct_space_state
	var ex: Array[RID] = []
	for i in 8:     # past other characters' hitboxes to this body's
		var q := PhysicsRayQueryParameters3D.create(from, from + dir * max_range, hitbox_mask, ex)
		var hit := space.intersect_ray(q)
		if hit.is_empty():
			return {}
		if hit.collider.has_meta("gore_component") and hit.collider.get_meta("gore_component") == body_gore:
			return _shot_through(hit, dir, dmg)
		ex.append(hit.rid)
	return {}


func _shot_through(hit: Dictionary, dir: Vector3, dmg: float) -> Dictionary:
	var space := get_world_3d().direct_space_state
	var first := {}
	var through := []
	var done: Array[RID] = []
	for i in 3:
		var box := hit.collider as StaticBody3D
		var box_exit := body_gore.hitbox_exit(box, hit.position, dir)
		var r := body_gore.shoot(hit.position, dir, dmg, box, false)
		if first.is_empty():
			first = r
		else:
			through.append(r)
		dmg *= overpenetration
		if dmg < body_gore.min_exit_damage * 0.5:
			break
		done.append(box.get_rid())
		var q := PhysicsRayQueryParameters3D.create(box_exit + dir * 0.005, box_exit + dir * 0.6, hitbox_mask, done)
		hit = space.intersect_ray(q)
		if hit.is_empty() or not hit.collider.has_meta("gore_component") or hit.collider.get_meta("gore_component") != body_gore:
			break
	first["through"] = through
	return first


func _unhandled_input(event: InputEvent) -> void:
	if _killcam_active():
		return
	if event.is_action_pressed("fps_medical"):
		toggle_treatment()
		return
	if event.is_action_pressed("fps_debug"):
		GoreDebug.cycle(get_tree())
		return
	if event.is_action_pressed("fps_inventory"):
		medical_hud.show_inventory = not medical_hud.show_inventory
		return
	if event.is_action_pressed("fps_interact") and is_conscious():
		interact()
		return
	if medical_hud.show_treatment:
		if event is InputEventKey and event.pressed and not event.echo:
			match event.physical_keycode:
				KEY_TAB:
					medical_hud.next_part()
					return
				KEY_UP:
					medical_hud.select_next(-1)
					return
				KEY_DOWN:
					medical_hud.select_next(1)
					return
				KEY_ENTER, KEY_KP_ENTER:
					_treat()
					return
			var n: int = event.physical_keycode - KEY_0
			if n >= 1 and n <= 9:
				medical_hud.selected = n - 1
				_treat()
				return
		if event is InputEventMouseButton and event.pressed:
			match event.button_index:
				MOUSE_BUTTON_WHEEL_UP:
					medical_hud.select_next(-1)
					return
				MOUSE_BUTTON_WHEEL_DOWN:
					medical_hud.select_next(1)
					return
				MOUSE_BUTTON_LEFT:
					_treat()
					return
	if not is_conscious():
		return
	if event is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		look(event.relative * mouse_sensitivity * (ads_fov / _base_fov if Input.is_action_pressed("fps_aim") else 1.0))
	elif event.is_action_pressed("ui_cancel"):
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	elif event is InputEventMouseButton and event.pressed and Input.mouse_mode != Input.MOUSE_MODE_CAPTURED:
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


## Turns the view: x = yaw, y = pitch (radians).
func look(delta: Vector2) -> void:
	rotate_y(-delta.x)
	_pitch = clampf(_pitch - delta.y, deg_to_rad(-88), deg_to_rad(88))
	_head.rotation.x = _pitch


func _physics_process(delta: float) -> void:
	if _killcam_active():
		velocity = Vector3.ZERO
		return
	_crouched = Input.is_action_pressed("fps_crouch")
	var target_h := CROUCH_HEIGHT if _crouched else STAND_HEIGHT
	var cap := _shape.shape as CapsuleShape3D
	cap.height = move_toward(cap.height, target_h, delta * 4.0)
	_shape.position.y = cap.height * 0.5
	_head.position.y = cap.height - 0.12
	if not is_on_floor():
		velocity += get_gravity() * delta
	elif Input.is_action_just_pressed("fps_jump") and not _crouched:
		velocity.y = jump_velocity
	var input := Input.get_vector("fps_left", "fps_right", "fps_forward", "fps_back")
	if medic.busy() and (input.length() > 0.1 or Input.is_action_just_pressed("fps_jump")):
		medic.cancel()
	if not is_conscious() or medic.busy():
		input = Vector2.ZERO
	var dir := (transform.basis * Vector3(input.x, 0, input.y)).normalized()
	var sprint := Input.is_action_pressed("fps_sprint") and input.y < 0 and medical.can_sprint()
	var speed := crouch_speed if _crouched else (sprint_speed if sprint else walk_speed)
	if medical.limping():
		speed *= 0.55
	var k := acceleration * (1.0 if is_on_floor() else air_control) * delta
	velocity.x = lerpf(velocity.x, dir.x * speed, minf(k, 1.0))
	velocity.z = lerpf(velocity.z, dir.z * speed, minf(k, 1.0))
	move_and_slide()
	if physical_body:
		_update_body(delta)


func _process(delta: float) -> void:
	_cooldown = maxf(_cooldown - delta, 0.0)
	_flash.light_energy = maxf(_flash.light_energy - delta * 60.0, 0.0)
	if _killcam_active():
		return
	var aiming := Input.is_action_pressed("fps_aim")
	camera.fov = lerpf(camera.fov, ads_fov if aiming else _base_fov, minf(delta * 12.0, 1.0))
	if body_anim and body_anim.weapon and not _down:
		# the view as it is this frame (mouse look comes after the physics step)
		body_anim.weapon.aim_dir = -_head.global_basis.z
		body_anim.weapon.look_pitch = -_pitch
	_gun.position = _gun.position.lerp(Vector3(0.0, -0.105, -0.3) if aiming else Vector3(0.18, -0.17, -0.35), minf(delta * 12.0, 1.0))
	# Recoil recovers.
	if _recoil_kick > 0.0:
		var back := minf(_recoil_kick, delta * 0.12)
		_recoil_kick -= back
		look(Vector2(0, back))
	_gun.position.z += _recoil_kick * 2.0
	_crosshair.visible = not aiming
	var rifle_up := body_anim == null or body_anim.weapon == null or body_anim.weapon.weapon == "rifle"
	_reticle.visible = aiming and rifle_up and is_conscious()
	_crosshair.queue_redraw()
	# Pain and blood loss darken the view; unconscious, it goes black.
	var dim := 0.0 if is_conscious() else 0.97
	dim = maxf(dim, clampf((GoreMedical.DEFAULT_BLOOD - medical.blood_volume) / 2.4, 0.0, 0.75))
	dim = maxf(dim, medical.perceived_pain() * 0.35)
	_hurt.color = Color(0.12 * (1.0 - dim), 0, 0, dim)
	# Sway from pain and broken arms.
	var sway := medical.aim_sway()
	if sway > 0.0:
		var t := Time.get_ticks_msec() * 0.001
		look(Vector2(sin(t * 1.3), cos(t * 1.7)) * sway * delta * 0.02)
	if medical_hud.show_treatment and not medic.busy():
		_update_treatment_target()
	if medic.busy() and _patient_gore and global_position.distance_to(_treat_pos) > 0.6:
		medic.cancel()
	if Input.is_action_pressed("fps_fire") and is_conscious() and not medical_hud.show_treatment and not medic.busy():
		fire()


func is_conscious() -> bool:
	return medical == null or medical.is_conscious()


## The player is hit: `part` is one of GoreMedical.PARTS. size 0..1, damage in trauma units.
func take_hit(part: String, wound_type := "velocity", size := 0.4, trauma := 0.8) -> void:
	medical.add_wound(part, wound_type, size, trauma)


## Opens / closes the medical panel. With it open, the character under the crosshair (within
## treat_range) is the patient, else yourself. Tab picks the body part, the wheel or arrows pick a
## treatment, LMB / Enter (or 1-9) starts it. Equipment comes from your inventory, then the patient's.
func toggle_treatment() -> void:
	medical_hud.show_treatment = not medical_hud.show_treatment
	if medical_hud.show_treatment:
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
		_update_treatment_target()
	else:
		medic.cancel()
		_set_patient(null)


## Starts the selected treatment on the selected part of the current patient.
func _treat() -> String:
	_treat_pos = global_position
	return medical_hud.apply_selected()


## Starts treatment `id` on `part` of the current patient (see GoreMedic.TREATMENTS).
func treat(id: String, part: String) -> String:
	medical_hud.selected_part = part
	_treat_pos = global_position
	return medical_hud.apply_selected(id)


func _set_patient(g: GoreComponent) -> void:
	_patient_gore = g
	if g and g.medical:
		medical_hud.patient = g.medical
		medical_hud.patient_inventory = g.inventory
		medical_hud.patient_name = String(g.get_parent().name)
	else:
		medical_hud.patient = medical
		medical_hud.patient_inventory = null
		medical_hud.patient_name = "You"


## The character or pickup under the crosshair, within treat_range: {gore} or {pickup} or {}.
func look_target() -> Dictionary:
	var from := camera.global_position
	var to := from - camera.global_transform.basis.z * treat_range
	var space := get_world_3d().direct_space_state
	var qh := PhysicsRayQueryParameters3D.create(from, to, hitbox_mask, _own_hitboxes())
	var hh := space.intersect_ray(qh)
	var qw := PhysicsRayQueryParameters3D.create(from, to, world_mask)
	qw.exclude = [get_rid()]
	var hw := space.intersect_ray(qw)
	# A character's hitbox counts unless a wall is in the way (its own ragdoll bones don't count).
	if not hh.is_empty() and hh.collider.has_meta("gore_component"):
		var wall: bool = not hw.is_empty() and not (hw.collider is PhysicalBone3D) \
				and from.distance_to(hw.position) < from.distance_to(hh.position) - 0.05
		if not wall:
			return {"gore": hh.collider.get_meta("gore_component")}
	if not hw.is_empty() and hw.collider is GorePickup:
		return {"pickup": hw.collider}
	if not hw.is_empty() and hw.collider.has_method("player_interact"):     # a door, a switch: anything usable
		return {"use": hw.collider}
	return {}


## F: picks up a supply crate, takes the medical kit off a downed character, or opens/shuts a door.
func interact() -> Dictionary:
	var t := look_target()
	if t.has("use"):
		medical_hud.message = str(t.use.player_interact(self))
		medical_hud.message_time = 1.5
		return {"used": t.use}
	if t.has("pickup"):
		var got: Dictionary = (t.pickup as GorePickup).take_into(inventory)
		medical_hud.message = _got_text(got)
		medical_hud.message_time = 3.0
		return got
	if t.has("gore"):
		var g: GoreComponent = t.gore
		if g.inventory and g.medical and g.medical.state != GoreMedical.State.OK:
			var got := g.inventory.transfer_to(inventory, "medical")
			medical_hud.message = _got_text(got)
			medical_hud.message_time = 3.0
			return got
	return {}


static func _got_text(got: Dictionary) -> String:
	if got.is_empty():
		return "nothing taken"
	var parts := PackedStringArray()
	for id in got.keys():
		parts.append("%d %s" % [got[id], GoreInventory.item_name(id)])
	return "took " + ", ".join(parts)


func _update_treatment_target() -> void:
	var t := look_target()
	_set_patient(t.get("gore") if t.has("gore") and (t.gore as GoreComponent).medical else null)


func _killcam_active() -> bool:
	return _busy_killcam != null and is_instance_valid(_busy_killcam)


## In first person, the camera at the body's eye (where the weapon rig lines the sights up), and the
## muzzle (kill cam, effects) at the body's rifle.
func _place_first_person_camera() -> void:
	if not first_person_body or body_anim == null or _down or body_anim.weapon == null:
		return
	var w := body_anim.weapon
	if w.eye_sk != Vector3.ZERO:
		camera.global_position = body_gore.skeleton.global_transform * w.eye_sk
	muzzle.global_transform = w.muzzle_global()


## Fires one round from the centre of the view. Returns what it hit:
## {position, normal, collider, gore (or null), report (internal hits), killcam (bool)}.
func fire() -> Dictionary:
	if _cooldown > 0.0 or _killcam_active():
		return {}
	_cooldown = fire_interval
	_flash.light_energy = 6.0
	if first_person_body and body_anim and body_anim.weapon:
		body_anim.weapon.fire()       # the body's rifle: flash, case, kick
	var from := camera.global_position
	var dir := -camera.global_basis.z
	# Recoil kicks the view after the round has left.
	_recoil_kick += recoil
	look(Vector2(randf_range(-0.3, 0.3) * recoil, -recoil))
	var space := get_world_3d().direct_space_state
	var mine: Array[RID] = [get_rid()]
	mine.append_array(_own_hitboxes())
	var q := PhysicsRayQueryParameters3D.create(from, from + dir * max_range, world_mask | hitbox_mask, mine)
	var hit := space.intersect_ray(q)
	var out := {"position": hit.get("position"), "normal": hit.get("normal"), "collider": hit.get("collider"),
			"gore": null, "report": {}, "killcam": false}
	if hit.is_empty():
		fired.emit(out)
		return out
	var col: Object = hit.collider
	if col.has_meta("gore_component"):
		var gore: GoreComponent = col.get_meta("gore_component")
		out.gore = gore
		_hit_gore(gore, hit, dir, out)
	else:
		_impact(hit.position, hit.normal)
	fired.emit(out)
	return out


func _hit_gore(gore: GoreComponent, hit: Dictionary, dir: Vector3, out: Dictionary) -> void:
	var entry: Vector3 = hit.position
	if gore.is_dead:
		out.report = gore.shoot(entry, dir, damage, hit.collider, severs_limbs or severs_corpses)
		hit_character.emit(gore, out.report)
		return
	# The direct path: from the entry to where the round leaves the struck hitbox.
	var box := hit.collider as StaticBody3D
	var box_exit := gore.hitbox_exit(box, entry, dir)
	var exits := damage >= gore.min_exit_damage
	var length := entry.distance_to(box_exit) if exits else minf(entry.distance_to(box_exit), 0.3)
	var shot := GoreInternals.plan_shot(gore, entry - dir * 0.02, dir, length + 0.03, 0.0, 0)
	var report := GoreInternals.report(shot.hits)
	out.report = report
	if report.lethal and killcam_enabled and randf() < killcam_chance:
		out.killcam = true
		_busy_killcam = GoreKillCam.new()
		get_tree().current_scene.add_child(_busy_killcam)
		_busy_killcam.play(gore, muzzle.global_position, entry + dir * 0.05, damage,
				{"ricochet_chance": ricochet_chance, "side": 1.0 if randf() < 0.5 else -1.0, "sever": severs_limbs})
		if _busy_killcam._cam:       # an outside view: the whole body, not your first-person copy
			_busy_killcam._cam.cull_mask &= ~(first_person_render_layer | view_model_render_layer)
		_busy_killcam.finished.connect(func(r): hit_character.emit(gore, r))
		return
	# Entry wound, organs and struck bones on the path, cavity cone, fragments out through the exit.
	report = gore.shoot(entry, dir, damage, box, severs_limbs)
	out.report = report
	hit_character.emit(gore, report)
	# Over-penetration: what's left of the round carries on into the next hitbox it meets (an arm,
	# then the chest).
	var left := damage * overpenetration
	if exits and left >= gore.min_exit_damage * 0.5:
		var from := box_exit + dir * 0.005
		var space := get_world_3d().direct_space_state
		var q := PhysicsRayQueryParameters3D.create(from, from + dir * 0.6, hitbox_mask)
		var skip: Array[RID] = [box.get_rid()]
		skip.append_array(_own_hitboxes())
		q.exclude = skip
		var nxt := space.intersect_ray(q)
		if not nxt.is_empty() and nxt.collider.has_meta("gore_component"):
			var g2: GoreComponent = nxt.collider.get_meta("gore_component")
			var r2 := g2.shoot(nxt.position, dir, left, nxt.collider, severs_limbs or (severs_corpses and g2.is_dead))
			out["report_through"] = r2
			hit_character.emit(g2, r2)


## Bullet hole and a puff of dust on scenery.
func _impact(pos: Vector3, normal: Vector3) -> void:
	var root := get_tree().current_scene
	var hole := MeshInstance3D.new()
	var qm := QuadMesh.new()
	qm.size = Vector2(0.025, 0.025)
	var m := StandardMaterial3D.new()
	m.albedo_color = Color(0.05, 0.05, 0.05)
	qm.material = m
	hole.mesh = qm
	root.add_child(hole)
	var up := Vector3.UP if absf(normal.y) < 0.95 else Vector3.FORWARD
	hole.global_transform = Transform3D(Basis.looking_at(-normal, up), pos + normal * 0.002)
	var puff := CPUParticles3D.new()
	puff.one_shot = true
	puff.explosiveness = 1.0
	puff.amount = 12
	puff.lifetime = 0.5
	puff.direction = normal
	puff.spread = 30.0
	puff.initial_velocity_min = 0.5
	puff.initial_velocity_max = 2.0
	var sm := SphereMesh.new()
	sm.radius = 0.006
	sm.height = 0.012
	var pm := StandardMaterial3D.new()
	pm.albedo_color = Color(0.6, 0.58, 0.55)
	sm.material = pm
	puff.mesh = sm
	root.add_child(puff)
	puff.global_position = pos
	puff.emitting = true
	get_tree().create_timer(1.0).timeout.connect(puff.queue_free)
	get_tree().create_timer(30.0).timeout.connect(hole.queue_free)


static func _ensure_input() -> void:
	var binds := {
		"fps_forward": [KEY_W, KEY_UP], "fps_back": [KEY_S, KEY_DOWN], "fps_left": [KEY_A, KEY_LEFT],
		"fps_right": [KEY_D, KEY_RIGHT], "fps_jump": [KEY_SPACE], "fps_sprint": [KEY_SHIFT],
		"fps_crouch": [KEY_CTRL, KEY_C], "fps_medical": [KEY_E],
		"fps_inventory": [KEY_I], "fps_interact": [KEY_F], "fps_debug": [KEY_F3],
	}
	for a in binds.keys():
		if InputMap.has_action(a):
			continue
		InputMap.add_action(a)
		for k in binds[a]:
			var e := InputEventKey.new()
			e.physical_keycode = k
			InputMap.action_add_event(a, e)
	for pair in [["fps_fire", MOUSE_BUTTON_LEFT], ["fps_aim", MOUSE_BUTTON_RIGHT]]:
		if not InputMap.has_action(pair[0]):
			InputMap.add_action(pair[0])
			var mb := InputEventMouseButton.new()
			mb.button_index = pair[1]
			InputMap.action_add_event(pair[0], mb)
