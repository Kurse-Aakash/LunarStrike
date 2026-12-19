## Blood effects for a GoreComponent: wound sprays and pulsing arterial bleeds.
##
##   * entry: back-spatter, a fine mist and small droplets thrown back towards the shooter;
##   * exit: forward spatter, a cone of droplets of mixed sizes, a mist cloud and tissue fragments;
##   * slash: a fan of droplets flung along the blade's path;
##   * arterial: a jet that pulses with the heartbeat and weakens as blood pressure falls (faster
##     once the character is dead), with a steady dribble between beats.
## Droplets are stretched along their direction of travel and wet-looking. Droplets that reach the
## ground leave small splats where they land (worked out ballistically, no physics). In slow motion
## (Engine.time_scale < 1) sprays play at a watchable pace (`slowmo_pace` of real speed).
## One per GoreComponent, created on first use: GoreBlood.of(gore).
class_name GoreBlood
extends Node

const BLOOD := Color(0.30, 0.012, 0.01)
const ARTERIAL := Color(0.2, 0.008, 0.007)   # (linear vertex colour)

## In slow motion, blood moves at this fraction of real speed (instead of freezing).
var slowmo_pace := 0.08
## Heart rate (beats per second) for arterial bleeds.
var heart_rate := 1.4

var gore: GoreComponent
var _paced: Array[int] = []           # emitters whose speed follows slow motion
var _pulses: Array[Dictionary] = []

static var _drop_mesh: CapsuleMesh
static var _round_mesh: SphereMesh
static var _mist_mesh: QuadMesh
static var _chunk_mesh: SphereMesh


static func of(g: GoreComponent) -> GoreBlood:
	if g.has_meta("gore_blood") and is_instance_valid(g.get_meta("gore_blood")):
		return g.get_meta("gore_blood")
	var b := GoreBlood.new()
	b.gore = g
	b.name = "GoreBlood"
	b.process_mode = Node.PROCESS_MODE_ALWAYS
	g.add_child(b)
	g.set_meta("gore_blood", b)
	return b


## A one-off spray at a wound. `dir`: outward from the wound (the surface normal; for an exit wound
## the bullet's direction). kind: "entry", "exit" or "slash" (swing: the blade's direction).
func spray(pos: Vector3, dir: Vector3, sev: float, kind := "entry", swing := Vector3.ZERO) -> void:
	sev = clampf(sev, 0.0, 1.0)
	var s := gore.gore_scale
	dir = dir.normalized()
	match kind:
		"exit":
			_emit(_drops(int((120 + 200 * sev) * s), 1.7, 24.0, 1.5, 6.5 + 3.0 * sev, 0.4, 2.6, true), pos, dir, 0.004)
			_emit(_drops(int((40 + 60 * sev) * s), 1.5, 18.0, 3.0, 7.5 + 3.0 * sev, 0.6, 1.6), pos, dir, 0.004)
			_emit(_mist(int(40 + 40 * sev), 0.9, 55.0, 0.4, 2.6, 1.6), pos, dir, 0.01)
			_emit(_chunks(int(5 + 9 * sev), 1.5, 30.0, 1.2, 4.0), pos, dir, 0.006)
			_land_splats(pos, dir, 22.0, 2.0, 6.5 + 3.0 * sev, 8, sev)
		"slash":
			var fan := (dir * 0.6 + swing.normalized() * 0.8).normalized() if swing.length() > 0.01 else dir
			_emit(_drops(int((60 + 90 * sev) * s), 1.3, 40.0, 0.8, 3.5, 0.4, 2.0, true), pos, fan, 0.02)
			_emit(_drops(int((20 + 30 * sev) * s), 1.2, 35.0, 1.2, 3.5, 0.6, 1.4), pos, fan, 0.02)
			_emit(_mist(int(15 + 15 * sev), 0.6, 70.0, 0.2, 1.0, 1.0), pos, dir, 0.01)
			_land_splats(pos, fan, 40.0, 0.8, 3.5, 6, sev)
		_:   # entry: back-spatter
			_emit(_drops(int((30 + 50 * sev) * s), 1.1, 35.0, 0.6, 2.8, 0.3, 1.2, true), pos, dir, 0.003)
			_emit(_mist(int(25 + 25 * sev), 0.6, 60.0, 0.2, 1.1, 1.0), pos, dir, 0.006)
			_land_splats(pos, dir, 35.0, 0.6, 2.8, 4, sev * 0.6)


## A pulsing arterial bleed from `pos` along `normal`, following `bone`, for up to `seconds`.
func arterial(bone: int, pos: Vector3, normal: Vector3, sev: float, seconds: float) -> void:
	var att := gore._get_attachment(bone)
	var jet := _drops(380, 1.1, 5.0, 1.5, 2.6, 1.2, 2.2)   # streaks: reads as a continuous stream
	jet.one_shot = false
	jet.explosiveness = 0.0
	var bright := Gradient.new()
	bright.set_color(0, ARTERIAL)
	bright.set_color(1, Color(0.3, 0.012, 0.01))
	jet.color_initial_ramp = bright
	var dribble := _drops(22, 0.9, 50.0, 0.05, 0.35, 0.8, 1.6, true)
	dribble.one_shot = false
	dribble.explosiveness = 0.0
	for p in [jet, dribble]:
		att.add_child(p)
		p.global_transform = Transform3D(Basis.IDENTITY, pos)
		p.direction = normal.normalized()   # the node starts world-aligned, then turns with the bone
		p.local_coords = false
		p.emitting = true
		_pace(p)
	_pulses.append({"jet": jet.get_instance_id(), "dribble": dribble.get_instance_id(), "t": 0.0,
			"v": 1.6 + 2.2 * clampf(sev, 0.0, 1.0), "left": seconds, "pressure": 1.0, "bone": bone})
	gore._bleeds.append({"id": jet.get_instance_id(), "bone": bone})
	gore._bleeds.append({"id": dribble.get_instance_id(), "bone": bone})


func _process(delta: float) -> void:
	var ts := maxf(Engine.time_scale, 1e-4)
	var pace := maxf(1.0, slowmo_pace / ts)
	for i in range(_paced.size() - 1, -1, -1):
		var p := instance_from_id(_paced[i]) as CPUParticles3D
		if p == null:
			_paced.remove_at(i)
		else:
			p.speed_scale = pace
	# Heartbeat: the jet fires during systole with a launch speed that rises and falls, and the
	# pressure decays as blood is lost (much faster once the heart stops).
	for i in range(_pulses.size() - 1, -1, -1):
		var u := _pulses[i]
		var jet := instance_from_id(u.jet) as CPUParticles3D
		var dribble := instance_from_id(u.dribble) as CPUParticles3D
		if jet == null:
			_pulses.remove_at(i)
			continue
		var dt := delta * pace
		u.t += dt
		u.left -= dt
		var dead := gore.is_dead
		u.pressure *= exp(-dt / (1.2 if dead else 9.0))
		var rate := heart_rate * (0.6 if dead else 1.0)
		var phase := fmod(float(u.t) * rate, 1.0)
		var systole := phase < 0.32
		jet.emitting = systole and u.pressure > 0.12 and u.left > 0.0
		var k := sin(PI * phase / 0.32) if systole else 0.0
		var v: float = float(u.v) * float(u.pressure) * (0.45 + 0.55 * k)
		jet.initial_velocity_min = v * 0.85
		jet.initial_velocity_max = v
		if dribble:
			dribble.emitting = u.left > 0.0 and u.pressure > 0.03
		if u.left <= 0.0 or u.pressure <= 0.03:
			jet.emitting = false
			if dribble:
				dribble.emitting = false
				gore._free_later(dribble, 2.0)
			gore._free_later(jet, 2.0)
			_pulses.remove_at(i)


## A slow drip of drops from `pos` that follows `parent` (a bone attachment or a severed piece).
## Keeps emitting until stopped (`emitting = false`).
func drip(parent: Node3D, pos: Vector3, sev: float) -> CPUParticles3D:
	var p := _drops(int(8 + 16 * sev), 1.0, 60.0, 0.05, 0.4, 0.6, 1.3)
	p.one_shot = false
	p.explosiveness = 0.0
	parent.add_child(p)
	p.global_transform = Transform3D(Basis.IDENTITY, pos)
	p.direction = Vector3.DOWN
	p.local_coords = false
	p.emitting = true
	_pace(p)
	return p


# --------------------------------------------------------------------------------- emitters

func _emit(p: CPUParticles3D, pos: Vector3, dir: Vector3, radius: float) -> void:
	p.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
	p.emission_sphere_radius = radius
	gore._fx_root().add_child(p)
	p.global_transform = Transform3D(Basis.IDENTITY, pos)
	p.direction = dir
	p.emitting = true
	_pace(p)
	var pace := maxf(1.0, slowmo_pace / maxf(Engine.time_scale, 1e-4))
	gore._free_later(p, p.lifetime * 1.6 / pace + 0.1)   # timers run on game time


func _pace(p: CPUParticles3D) -> void:
	p.process_mode = Node.PROCESS_MODE_ALWAYS
	_paced.append(p.get_instance_id())
	p.speed_scale = maxf(1.0, slowmo_pace / maxf(Engine.time_scale, 1e-4))


## Droplets: wet, mixed sizes and shades, falling under gravity with air drag. Round drops by
## default; `round = false` gives drops stretched along their velocity (streaks).
func _drops(amount: int, life: float, spread: float, v0: float, v1: float, s0: float, s1: float, round := false) -> CPUParticles3D:
	if _drop_mesh == null:
		_drop_mesh = CapsuleMesh.new()
		_drop_mesh.radius = 0.0011
		_drop_mesh.height = 0.0075
		_drop_mesh.radial_segments = 6
		_drop_mesh.rings = 1
		_drop_mesh.material = _wet_material()
		_round_mesh = SphereMesh.new()
		_round_mesh.radius = 0.0014
		_round_mesh.height = 0.0028
		_round_mesh.radial_segments = 8
		_round_mesh.rings = 4
		_round_mesh.material = _drop_mesh.material
	var p := _base(maxi(amount, 1), life)
	p.mesh = _round_mesh if round else _drop_mesh
	p.particle_flag_align_y = not round
	p.spread = spread
	p.initial_velocity_min = v0
	p.initial_velocity_max = v1
	p.damping_min = 0.3
	p.damping_max = 1.5
	p.scale_amount_min = s0 * gore.gore_scale
	p.scale_amount_max = s1 * gore.gore_scale
	# Drops shrink a little as they thin out in flight.
	var c := Curve.new()
	c.add_point(Vector2(0.0, 1.0))
	c.add_point(Vector2(1.0, 0.7))
	p.scale_amount_curve = c
	# Each drop gets its own shade, from dark venous to bright red.
	var col := Gradient.new()
	col.set_color(0, Color(0.07, 0.002, 0.002))   # (linear) dark venous...
	col.set_color(1, Color(0.2, 0.008, 0.006))    # ...to arterial red
	p.color_initial_ramp = col
	return p


static func _wet_material() -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.vertex_color_use_as_albedo = true
	m.roughness = 0.05
	m.metallic_specular = 0.9
	m.rim_enabled = true
	m.rim = 0.25
	return m


## Mist: soft billboards that spread out and fade.
func _mist(amount: int, life: float, spread: float, v0: float, v1: float, grow: float) -> CPUParticles3D:
	if _mist_mesh == null:
		_mist_mesh = QuadMesh.new()
		_mist_mesh.size = Vector2(0.032, 0.032)
		var m := StandardMaterial3D.new()
		m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		m.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		m.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
		m.vertex_color_use_as_albedo = true
		m.cull_mode = BaseMaterial3D.CULL_DISABLED
		var g := Gradient.new()
		g.set_color(0, Color(1, 1, 1, 1))
		g.set_color(1, Color(1, 1, 1, 0))
		var tex := GradientTexture2D.new()
		tex.gradient = g
		tex.fill = GradientTexture2D.FILL_RADIAL
		tex.fill_from = Vector2(0.5, 0.5)
		tex.fill_to = Vector2(1.0, 0.5)
		tex.width = 64
		tex.height = 64
		m.albedo_texture = tex
		_mist_mesh.material = m
	var p := _base(maxi(amount, 1), life)
	p.mesh = _mist_mesh
	p.spread = spread
	p.initial_velocity_min = v0
	p.initial_velocity_max = v1
	p.damping_min = 3.0
	p.damping_max = 6.0
	p.gravity = Vector3(0, -0.6, 0)
	p.scale_amount_min = 0.6 * gore.gore_scale
	p.scale_amount_max = 1.4 * gore.gore_scale
	var c := Curve.new()
	c.max_value = 4.0
	c.add_point(Vector2(0.0, 0.5))
	c.add_point(Vector2(1.0, 0.5 + grow * 2.0))
	p.scale_amount_curve = c
	var col := Gradient.new()
	col.set_color(0, Color(0.16, 0.006, 0.006, 0.7))
	col.set_color(1, Color(0.09, 0.003, 0.003, 0.0))
	p.color_ramp = col
	return p


## Small fragments of tissue thrown from an exit wound.
func _chunks(amount: int, life: float, spread: float, v0: float, v1: float) -> CPUParticles3D:
	if _chunk_mesh == null:
		_chunk_mesh = SphereMesh.new()
		_chunk_mesh.radius = 0.0028
		_chunk_mesh.height = 0.0035
		_chunk_mesh.radial_segments = 5
		_chunk_mesh.rings = 3
		var m := StandardMaterial3D.new()
		m.vertex_color_use_as_albedo = true
		m.roughness = 0.25
		_chunk_mesh.material = m
	var p := _base(maxi(amount, 1), life)
	p.mesh = _chunk_mesh
	p.spread = spread
	p.initial_velocity_min = v0
	p.initial_velocity_max = v1
	p.angular_velocity_min = -400.0
	p.angular_velocity_max = 400.0
	p.particle_flag_rotate_y = true
	p.scale_amount_min = 0.6
	p.scale_amount_max = 1.8
	var col := Gradient.new()
	col.set_color(0, Color(0.1, 0.006, 0.005))
	col.set_color(1, Color(0.4, 0.24, 0.1))
	p.color_ramp = col
	p.color_initial_ramp = col
	return p


func _base(amount: int, life: float) -> CPUParticles3D:
	var p := CPUParticles3D.new()
	p.one_shot = true
	p.explosiveness = 0.95
	p.amount = amount
	p.lifetime = life
	p.lifetime_randomness = 0.35
	p.local_coords = false
	p.gravity = Vector3(0, -9.8, 0)
	p.randomness = 0.6
	p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return p


## Where a few droplets of the spray would land: small splats on the ground, timed to arrive with
## them (ignores air drag, so they land a little far, which reads fine).
func _land_splats(pos: Vector3, dir: Vector3, spread: float, v0: float, v1: float, count: int, sev: float) -> void:
	var space := gore.skeleton.get_world_3d().direct_space_state
	var q := PhysicsRayQueryParameters3D.create(pos, pos + Vector3.DOWN * 4.0, gore.ground_mask)
	var hit := space.intersect_ray(q)
	if hit.is_empty():
		return
	var h: float = pos.y - (hit.position as Vector3).y
	var pace := maxf(1.0, slowmo_pace / maxf(Engine.time_scale, 1e-4))
	for i in count:
		var axis := dir.cross(Vector3(randf_range(-1, 1), randf_range(-1, 1), randf_range(-1, 1))).normalized()
		var d := dir.rotated(axis, deg_to_rad(randf_range(0.0, spread))) if axis.length() > 0.5 else dir
		var v := d * randf_range(v0, v1) * 0.7   # drag
		var t := (v.y + sqrt(maxf(v.y * v.y + 2.0 * 9.8 * h, 0.0))) / 9.8
		var land := Vector3(pos.x + v.x * t, (hit.position as Vector3).y, pos.z + v.z * t)
		gore._spawn_floor_splat(land + Vector3.UP * 0.05, sev * 0.3, t / pace, randf_range(0.025, 0.07) * gore.gore_scale)
