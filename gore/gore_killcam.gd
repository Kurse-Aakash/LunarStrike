## Sniper-style x-ray kill cam for a GoreComponent target.
##
##   var kc := GoreKillCam.new()
##   add_child(kc)
##   kc.play(gore, muzzle_pos, aim_point, 60.0)
##   var report = await kc.finished      # {lethal, organs, bones, ...} from GoreInternals.report
##
## The shot is resolved up front: entry and exit on the target's hitboxes, then GoreInternals traces
## the path through bones and organs (with an optional ricochet off dense bone). Playback is
## choreographed on unscaled time while Engine.time_scale holds the world almost still:
##   1. chase: the camera rides behind the round on its way in;
##   2. close: it swings round to the side, the target turns x-ray (skin see-through, bones and
##      organs shown), the round slows to a crawl;
##   3. inside: the round moves along its path at `inside_speed`; each bone it meets breaks and each
##      organ opens as the round reaches it; the camera slowly orbits;
##   4. hold, then x-ray off, the kill (ragdoll) and time ramping back to normal.
## Damage is applied with the effects; a lethal organ (heart, brain, aorta) kills at the end.
class_name GoreKillCam
extends Node

signal finished(report: Dictionary)

@export var slow_time_scale := 0.02
@export var approach_time := 1.3     ## real seconds for the chase from the muzzle
@export var close_time := 1.0        ## real seconds for the last metre and the switch to x-ray
@export var inside_speed := 0.28     ## m per real second through the body
@export var hold_time := 1.3
@export var recover_time := 1.4
@export var orbit_distance := 0.62
@export var ricochet_chance := 0.3
@export var letterbox := true
@export var cutaway := true          ## cut away tissue between the camera and the bullet path
@export var cutaway_radius := 0.055

const SKIN_SHADER := preload("gore_killcam_skin.gdshader")

var active := false
var report: Dictionary = {}

var _gore: GoreComponent
var _muzzle: Vector3
var _dir: Vector3
var _side: Vector3
var _damage := 0.0
var _path := PackedVector3Array()
var _cum := PackedFloat32Array()
var _events: Array[Dictionary] = []
var _entry: Vector3
var _entry_collider: Object
var _exit := Vector3.ZERO
var _has_exit := false
var _centre: Vector3
var _t := 0.0
var _cam: Camera3D
var _prev_cam: Camera3D
var _prev_scale := 1.0
var _bullet: Node3D
var _skin_mat: ShaderMaterial
var _saved_mats := {}
var _xray := false
var _saved_health := 0.0
var _bars: CanvasLayer
var _done_inside := false
var _end_inside_t := 0.0
var _died := false
var _prev_dismember := true
var _settled := false
var _cone := []              # [entry, exit, entry radius, exit radius]
var _shot_hits: Array = []
var _entry_bone := -1
var _struck: Array = []
var _eject_budget := [GoreInternals.MAX_EJECTED]


func _init() -> void:
	name = "GoreKillCam"
	process_mode = Node.PROCESS_MODE_ALWAYS


## Starts the kill cam: a round from `muzzle` towards `aim` (a point on or in the target).
## opts: ricochet_chance (float), seed (int), deflect_hint (Vector3), side (+1 / -1: which side the
## camera orbits on).
func play(gore: GoreComponent, muzzle: Vector3, aim: Vector3, damage: float, opts := {}) -> void:
	_gore = gore
	_muzzle = muzzle
	_damage = damage
	_dir = (aim - muzzle).normalized()
	_side = _dir.cross(Vector3.UP)
	if _side.length() < 0.1:
		_side = Vector3.RIGHT
	_side = _side.normalized() * float(opts.get("side", 1.0))
	GoreInternals.ensure(gore)

	# Entry / exit on the hitboxes.
	var space: PhysicsDirectSpaceState3D = gore.skeleton.get_world_3d().direct_space_state
	var q := PhysicsRayQueryParameters3D.create(muzzle, aim + _dir * 1.5, gore.hitbox_layer)
	var hit: Dictionary = space.intersect_ray(q)
	_entry = hit.position if not hit.is_empty() else aim
	_entry_collider = hit.get("collider")
	# The direct path runs to where the round leaves the struck hitbox (its exit wound).
	var hb := _entry_collider as StaticBody3D
	if hb == null or not hb.has_meta("gore_bone"):
		hb = gore._hitbox_bodies.get(gore._nearest_hitbox_bone(_entry)) as StaticBody3D
	var box_exit: Vector3 = gore.hitbox_exit(hb, _entry, _dir) if hb else _entry + _dir * 0.3
	var through := _entry.distance_to(box_exit)
	var exits: bool = _damage >= gore.min_exit_damage
	var shot := GoreInternals.plan_shot(gore, _entry - _dir * 0.03, _dir, (through if exits else minf(through, 0.3)) + 0.03,
			float(opts.get("ricochet_chance", ricochet_chance)), int(opts.get("seed", 0)),
			opts.get("deflect_hint", Vector3.ZERO))
	_path = shot.path
	_cum = PackedFloat32Array([0.0])
	for i in range(1, _path.size()):
		_cum.append(_cum[i - 1] + _path[i - 1].distance_to(_path[i]))
	# Exit: the box exit for a straight shot; a deflected round leaves where its last leg leaves the box.
	_has_exit = exits
	_exit = box_exit
	if exits and shot.ricochet:
		var n := _path.size()
		var ld := (_path[n - 1] - _path[n - 2]).normalized()
		_exit = gore.hitbox_exit(hb, _path[n - 2], ld) if hb else _path[n - 1]
		if _path[n - 2].distance_to(_exit) > _path[n - 2].distance_to(_path[n - 1]) + 0.01:
			_has_exit = false
	if _has_exit:
		# The path ends at the exit wound.
		_path[_path.size() - 1] = _exit
		_cum[_cum.size() - 1] = _cum[_cum.size() - 2] + _path[_path.size() - 2].distance_to(_exit)
	report = GoreInternals.report(shot.hits)
	report["ricochet"] = shot.ricochet
	report["exit"] = _has_exit

	_events.clear()
	_events.append({"s": 0.03, "kind": "skin_in"})
	for h in shot.hits:
		_events.append({"s": h.s, "kind": "internal", "hit": h})
	if _has_exit:
		_events.append({"s": _s_of(_exit), "kind": "skin_out"})
	# Bones inside the cone between the entry and exit wounds break as the round reaches them and
	# blow out through the exit.
	var radii := gore.bullet_wound_radii(gore._nearest_hitbox_bone(_entry))
	_cone = [_entry, _exit if _has_exit else _path[_path.size() - 1], radii.x, radii.y if _has_exit else radii.x]
	if gore._debug:
		gore._debug.draw_shot(_cone[0], _cone[1], _cone[2], _cone[3], shot.hits, _has_exit)
	# Only bones the round strikes break (fragments thrown through the cone).
	for h in shot.hits:
		if h.kind == "bone":
			_events.append({"s": h.s, "kind": "cone_bone", "bone": {"node": h.node, "impact": h.entry}})
	_shot_hits = shot.hits
	_entry_bone = gore._nearest_hitbox_bone(_entry)
	if _entry_collider and _entry_collider.has_meta("gore_bone"):
		_entry_bone = int(_entry_collider.get_meta("gore_bone"))
	_events.sort_custom(func(a, b): return a.s < b.s)
	var mid_s := minf(_cum[_cum.size() - 1], _s_of(_exit) if _has_exit else _cum[_cum.size() - 1]) * 0.5
	_centre = _pos_at(mid_s)

	_make_bullet()
	_prev_cam = get_viewport().get_camera_3d()
	_cam = Camera3D.new()
	_cam.fov = 48.0
	_cam.near = 0.01
	add_child(_cam)
	_cam.current = true
	if letterbox:
		_make_bars()
	_prev_scale = Engine.time_scale
	Engine.time_scale = slow_time_scale
	_saved_health = gore.health
	gore.health = INF    # damage is settled at the end so the body doesn't fall mid-shot
	_prev_dismember = gore.enable_dismemberment
	gore.enable_dismemberment = false   # nothing comes off while the cam is inside the body
	_t = 0.0
	active = true
	_update(0.0)


func _process(delta: float) -> void:
	if not active:
		return
	# Clamped: a hitch (e.g. loading on the first shot) mustn't skip whole phases of the shot.
	_update(minf(delta / maxf(Engine.time_scale, 1e-4), 0.1))


func _update(rdt: float) -> void:
	_t += rdt
	var t_close := approach_time
	var t_inside := approach_time + close_time
	var total := _cum[_cum.size() - 1]
	var pre := _path[0] - _dir * 0.9
	var bpos: Vector3
	var look_dir := _dir

	if _t < t_close:
		var u := _t / approach_time
		bpos = _muzzle.lerp(pre, 1.0 - pow(1.0 - u, 2.2))
		_chase(bpos)
	elif _t < t_inside:
		var u := (_t - t_close) / close_time
		bpos = pre.lerp(_path[0], u)
		if u > 0.3 and not _xray:
			_set_xray(true)
		var w := smoothstep(0.0, 1.0, u)
		var chase := _chase_xform(bpos)
		var orbit := _orbit_xform(0.0)
		_cam.global_transform = Transform3D(chase.basis.slerp(orbit.basis, w).orthonormalized(),
				chase.origin.lerp(orbit.origin, w))
	else:
		var s := (_t - t_inside) * inside_speed
		while not _events.is_empty() and s >= float(_events[0].s):
			_fire(_events.pop_front())
		if s < total:
			bpos = _pos_at(s)
			look_dir = _dir_at(s)
		else:
			if not _done_inside:
				_done_inside = true
				_end_inside_t = _t
			var over := s - total
			var ld := (_path[_path.size() - 1] - _path[_path.size() - 2]).normalized()
			look_dir = ld
			bpos = _path[_path.size() - 1] + (ld * over * 3.0 if _has_exit else Vector3.ZERO)
		var span := total / inside_speed + hold_time
		var k := clampf((_t - t_inside) / span, 0.0, 1.2)
		if not _done_inside or _t - _end_inside_t < hold_time:
			_cam.global_transform = _orbit_xform(k)
		else:
			_recover(_t - _end_inside_t - hold_time)
	_update_cutaway()
	if _bullet:
		_bullet.global_position = bpos
		_orient(_bullet, look_dir)
		if _skin_mat:
			_skin_mat.set_shader_parameter("flash", maxf(0.0, float(_skin_mat.get_shader_parameter("flash")) - rdt * 1.6))


func _chase_xform(bpos: Vector3) -> Transform3D:
	var p := bpos - _dir * 0.38 + _side * 0.09 + Vector3.UP * 0.045
	return Transform3D.IDENTITY.translated(p).looking_at(bpos + _dir * 3.0, Vector3.UP)


func _chase(bpos: Vector3) -> void:
	_cam.global_transform = _chase_xform(bpos)


func _orbit_xform(k: float) -> Transform3D:
	var th := 0.12 + k * 0.7
	var dist := orbit_distance * (1.0 - 0.12 * k)
	var p := _centre + (_side * cos(th) - _dir * sin(th)) * dist + Vector3.UP * (0.12 - 0.05 * k)
	return Transform3D.IDENTITY.translated(p).looking_at(_centre, Vector3.UP)


func _recover(t: float) -> void:
	if not _settled:
		_settled = true
		if _xray:
			_set_xray(false)
		if _bullet:
			_bullet.queue_free()
			_bullet = null
		while not _events.is_empty():   # anything not yet shown still happens
			_fire(_events.pop_front())
		_settle_damage()
	var u := clampf(t / recover_time, 0.0, 1.0)
	Engine.time_scale = lerpf(slow_time_scale, _prev_scale, u * u)
	var from := _orbit_xform(1.2)
	var wide_c := Vector3(_centre.x, minf(_centre.y - 0.3, 0.75), _centre.z)   # low enough to see the fall
	var wide_p := wide_c + (_side * 0.8 - _dir * 0.6).normalized() * 2.3 + Vector3.UP * 0.5
	var to := Transform3D.IDENTITY.translated(wide_p).looking_at(wide_c, Vector3.UP)
	var w := smoothstep(0.0, 1.0, u)
	_cam.global_transform = Transform3D(from.basis.slerp(to.basis, w).orthonormalized(), from.origin.lerp(to.origin, w))
	if u >= 1.0:
		_finish()


func _fire(ev: Dictionary) -> void:
	match ev.kind:
		"skin_in":
			_gore._medical_quiet = true
			_gore.apply_hit(_entry, -_dir, _damage, GoreComponent.WoundType.BULLET, _entry_collider)
			_gore._medical_quiet = false
		"skin_out":
			_gore._medical_quiet = true
			_gore.apply_hit(_exit, _dir, _damage * 0.7, GoreComponent.WoundType.BULLET, null, Vector3.ZERO, true)
			_gore._medical_quiet = false
			# A cut heart or aorta empties through the exit wound in spurts.
			if report.organs.has("heart") or report.organs.has("aorta"):
				_gore.bleed_arterial(_exit, _dir, 1.0, _gore.bleed_seconds)
		"internal":
			GoreInternals.apply(_gore, ev.hit, _dir_at(float(ev.s)))
		"cone_bone":
			var e: Dictionary = ev.bone
			if is_instance_valid(e.node):
				var nm := GoreInternals._piece_name(e.node.get_meta("pid", ""))
				if not _struck.has(nm):
					_struck.append(nm)
				GoreInternals.break_bone(_gore, e.node, e.impact, _dir, _cone[0], _cone[1], _cone[2], _cone[3],
						_has_exit, _eject_budget)


func _settle_damage() -> void:
	_gore.enable_dismemberment = _prev_dismember
	if _gore.medical:
		_gore.health = _saved_health
		var r := report.duplicate()
		r["bones_broken"] = _struck
		var cone_organs := []
		for e in GoreInternals.cone_nodes(GoreInternals.organ_nodes(_gore), _gore, _cone[0], _cone[1], _cone[2], _cone[3]):
			var nm: String = e.node.get_meta("organ", "")
			if nm != "" and not report.organs.has(nm) and not cone_organs.has(nm):
				cone_organs.append(nm)
		r["organs_cone"] = cone_organs
		_gore._medical_shot(_entry_bone, _damage, Vector2(_cone[2], _cone[3]), r, _has_exit)
		report["medical"] = _gore.medical.summary()
		report["killed"] = _gore.medical.state != GoreMedical.State.OK
		_died = _gore.is_dead
		return
	_gore.health = _saved_health - _damage * float(report.damage_mult) * (1.0 if not _has_exit else 1.3)
	if (report.lethal or _gore.health <= 0.0) and not _gore.is_dead:
		_died = true
		_gore._die()
	report["killed"] = _gore.is_dead


## Removed before it finished (scene change...): put the world back.
func _exit_tree() -> void:
	if active:
		active = false
		if _xray:
			_set_xray(false)
		if not _settled and is_instance_valid(_gore):
			_settled = true
			_settle_damage()
		Engine.time_scale = _prev_scale
		if _prev_cam and is_instance_valid(_prev_cam):
			_prev_cam.current = true


func _finish() -> void:
	active = false
	Engine.time_scale = _prev_scale
	if _prev_cam and is_instance_valid(_prev_cam):
		_prev_cam.current = true
	if _bars:
		_bars.queue_free()
	finished.emit(report)
	queue_free()


# ------------------------------------------------------------------------------ helpers

func _s_of(p: Vector3) -> float:
	var best := 0.0
	var bd := INF
	for i in range(1, _path.size()):
		var a := _path[i - 1]
		var b := _path[i]
		var q := Geometry3D.get_closest_point_to_segment(p, a, b)
		var d := q.distance_to(p)
		if d < bd:
			bd = d
			best = _cum[i - 1] + a.distance_to(q)
	return best


func _pos_at(s: float) -> Vector3:
	for i in range(1, _path.size()):
		if s <= _cum[i] or i == _path.size() - 1:
			var seg := maxf(_cum[i] - _cum[i - 1], 1e-6)
			return _path[i - 1].lerp(_path[i], clampf((s - _cum[i - 1]) / seg, 0.0, 1.0))
	return _path[_path.size() - 1]


func _dir_at(s: float) -> Vector3:
	for i in range(1, _path.size()):
		if s <= _cum[i] or i == _path.size() - 1:
			return (_path[i] - _path[i - 1]).normalized()
	return _dir


func _orient(n: Node3D, d: Vector3) -> void:
	var up := Vector3.UP if absf(d.dot(Vector3.UP)) < 0.95 else Vector3.RIGHT
	n.global_basis = Basis.looking_at(d, up)


func _make_bullet() -> void:
	_bullet = Node3D.new()
	_bullet.name = "KillCamBullet"
	add_child(_bullet)
	var body := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = 0.0012
	cm.bottom_radius = 0.0039
	cm.height = 0.031
	cm.radial_segments = 16
	cm.rings = 2
	var m := StandardMaterial3D.new()
	m.albedo_color = Color(0.78, 0.5, 0.28)
	m.metallic = 1.0
	m.roughness = 0.25
	cm.material = m
	body.mesh = cm
	body.rotation_degrees = Vector3(-90, 0, 0)   # cylinder +Y -> forward (-Z)
	_bullet.add_child(body)
	var trail := MeshInstance3D.new()
	var tm := CylinderMesh.new()
	tm.top_radius = 0.0015
	tm.bottom_radius = 0.005
	tm.height = 0.45
	tm.radial_segments = 12
	var tmat := StandardMaterial3D.new()
	tmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	tmat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	tmat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	tmat.albedo_color = Color(0.55, 0.65, 0.8, 0.05)
	tmat.cull_mode = BaseMaterial3D.CULL_DISABLED
	tm.material = tmat
	trail.mesh = tm
	trail.rotation_degrees = Vector3(-90, 0, 0)
	trail.position = Vector3(0, 0, 0.24)
	trail.name = "Trail"
	_bullet.add_child(trail)


func _make_bars() -> void:
	_bars = CanvasLayer.new()
	add_child(_bars)
	for top in [true, false]:
		var r := ColorRect.new()
		r.color = Color.BLACK
		r.anchor_left = 0.0
		r.anchor_right = 1.0
		r.anchor_top = 0.0 if top else 0.9
		r.anchor_bottom = 0.1 if top else 1.0
		_bars.add_child(r)


func _is_internal(n: Node) -> bool:
	while n and n != _gore.skeleton:
		var nm := String(n.name)
		if nm.begins_with("BoneSet_") or nm.begins_with("Broken_") or nm.begins_with("Organ_") or nm.begins_with("Bone_") \
				or nm.begins_with("Tearout"):
			return true
		n = n.get_parent()
	return false


func _set_xray(on: bool) -> void:
	_xray = on
	if on:
		_skin_mat = ShaderMaterial.new()
		_skin_mat.shader = SKIN_SHADER
		_skin_mat.set_shader_parameter("flash", 0.5)
		for n in _gore.skeleton.find_children("*", "MeshInstance3D", true, false):
			var mi := n as MeshInstance3D
			if _is_internal(mi):
				continue
			_saved_mats[mi.get_instance_id()] = [mi.material_override, mi.material_overlay, mi.cast_shadow]
			mi.material_override = _skin_mat
			mi.material_overlay = null
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	else:
		for id in _saved_mats.keys():
			var mi := instance_from_id(id) as MeshInstance3D
			if mi:
				var s: Array = _saved_mats[id]
				mi.material_override = s[0]
				mi.material_overlay = s[1]
				mi.cast_shadow = s[2]
		_saved_mats.clear()
	GoreInternals.set_internals_visible(_gore, on)
	GoreInternals.set_cutaway(_gore, on and cutaway, cutaway_radius)
	if on:
		_update_cutaway()


func _update_cutaway() -> void:
	if _xray and cutaway:
		GoreInternals.update_cutaway(_gore, _centre, _dir, _cam.global_position)

