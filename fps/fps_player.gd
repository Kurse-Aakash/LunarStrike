## Basic first-person shooter controller wired to the gore system.
##
## Movement: WASD, Shift to sprint, Ctrl / C to crouch, Space to jump, mouse to look.
## Weapon: left mouse fires a hitscan rifle; right mouse aims down sights; Esc frees the mouse.
## A hit on a GoreComponent character gets an entry wound, the internal trace (bones and organs), an
## exit wound where the round leaves the body, and organ-based damage. A shot that will kill can play
## the x-ray kill cam.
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

@export_group("Kill cam")
@export var killcam_enabled := true
@export_range(0.0, 1.0) var killcam_chance := 1.0   ## of lethal shots
## Share of the round's damage that carries on into the next hitbox after leaving one.
@export_range(0.0, 1.0) var overpenetration := 0.55
## Whether this weapon can take a limb off at a joint. A rifle round punches through a joint
## (breaking it, bleeding hard) but doesn't sever; heavy weapons can.
@export var severs_limbs := false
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
	# A simple rifle: receiver, barrel and scope, held at the lower right.
	_gun = Node3D.new()
	_gun.position = Vector3(0.18, -0.17, -0.35)
	camera.add_child(_gun)
	var gm := StandardMaterial3D.new()
	gm.albedo_color = Color(0.12, 0.12, 0.13)
	gm.metallic = 0.7
	gm.roughness = 0.4
	for part in [[Vector3(0.05, 0.07, 0.42), Vector3(0, 0, 0)], [Vector3(0.022, 0.022, 0.45), Vector3(0, 0.015, -0.42)],
			[Vector3(0.04, 0.045, 0.2), Vector3(0, 0.07, -0.02)], [Vector3(0.045, 0.12, 0.07), Vector3(0, -0.07, 0.12)]]:
		var mi := MeshInstance3D.new()
		var bm := BoxMesh.new()
		bm.size = part[0]
		bm.material = gm
		mi.mesh = bm
		mi.position = part[1]
		_gun.add_child(mi)
	muzzle = Node3D.new()
	muzzle.position = Vector3(0, 0.015, -0.66)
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


func _process(delta: float) -> void:
	_cooldown = maxf(_cooldown - delta, 0.0)
	_flash.light_energy = maxf(_flash.light_energy - delta * 60.0, 0.0)
	if _killcam_active():
		return
	var aiming := Input.is_action_pressed("fps_aim")
	camera.fov = lerpf(camera.fov, ads_fov if aiming else _base_fov, minf(delta * 12.0, 1.0))
	_gun.position = _gun.position.lerp(Vector3(0.0, -0.105, -0.3) if aiming else Vector3(0.18, -0.17, -0.35), minf(delta * 12.0, 1.0))
	# Recoil recovers.
	if _recoil_kick > 0.0:
		var back := minf(_recoil_kick, delta * 0.12)
		_recoil_kick -= back
		look(Vector2(0, back))
	_gun.position.z += _recoil_kick * 2.0
	_crosshair.visible = not aiming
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
	var qh := PhysicsRayQueryParameters3D.create(from, to, hitbox_mask)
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
	return {}


## F: picks up a supply crate, or takes the medical kit off a downed character.
func interact() -> Dictionary:
	var t := look_target()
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


## Fires one round from the centre of the view. Returns what it hit:
## {position, normal, collider, gore (or null), report (internal hits), killcam (bool)}.
func fire() -> Dictionary:
	if _cooldown > 0.0 or _killcam_active():
		return {}
	_cooldown = fire_interval
	_flash.light_energy = 6.0
	var from := camera.global_position
	var dir := -camera.global_basis.z
	# Recoil kicks the view after the round has left.
	_recoil_kick += recoil
	look(Vector2(randf_range(-0.3, 0.3) * recoil, -recoil))
	var space := get_world_3d().direct_space_state
	var q := PhysicsRayQueryParameters3D.create(from, from + dir * max_range, world_mask | hitbox_mask, [get_rid()])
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
		out.report = gore.shoot(entry, dir, damage, hit.collider, severs_limbs)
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
		q.exclude = [box.get_rid()]
		var nxt := space.intersect_ray(q)
		if not nxt.is_empty() and nxt.collider.has_meta("gore_component"):
			var g2: GoreComponent = nxt.collider.get_meta("gore_component")
			var r2 := g2.shoot(nxt.position, dir, left, nxt.collider, severs_limbs)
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
