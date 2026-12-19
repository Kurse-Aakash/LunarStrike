## Kill cam demo on the MakeHuman character: a scope view, the shot, then GoreKillCam.
## SHOT = chest | head | hip (hip is forced to ricochet off the femur into the abdomen).
##   godot --path . --write-movie out/f.png --fixed-fps 30 res://showcase/killcam_demo.tscn
extends "res://showcase/showcase.gd"

const SCOPE_TIME := 1.4
const AFTER_TIME := 1.8

var shot := OS.get_environment("SHOT") if OS.get_environment("SHOT") != "" else "chest"
var _real := 0.0
var _game := 0.0
var _phase := 0
var _aim: Vector3
var _muzzle: Vector3
var _opts := {}
var _scope: CanvasLayer
var _after := 0.0
var _kc: GoreKillCam


func _process(delta: float) -> void:
	if not gore or not gore._ready_done:
		return
	var rdt := delta / maxf(Engine.time_scale, 1e-4)
	_real += rdt
	_game += delta
	if _phase == 0:
		GoreRagdollBuilder.build(gore)
		GoreInternals.ensure(gore)
		_setup_shot()
		if OS.get_environment("DEBUG_PATH") != "":
			var d := (_aim - _muzzle).normalized()
			var sp := GoreInternals.plan_shot(gore, _aim - d * 0.15, d, 0.4, float(_opts.ricochet_chance), 0, _opts.get("deflect_hint", Vector3.ZERO))
			print("PATH ", sp.path)
			for h in sp.hits:
				print("  ", h.kind, " ", h.name, " s=", snappedf(h.s, 0.001))
			for mi in GoreInternals.organ_nodes(gore):
				print("  organ ", mi.get_meta("organ"), " ", (mi.global_transform * mi.mesh.get_aabb()).get_center())
			get_tree().quit()
			return
		_make_scope()
		_phase = 1
	if not gore.is_dead and OS.get_environment("NOIDLE") == "":
		_idle(_game)
	match _phase:
		1:
			# Through the scope, a little breathing sway.
			var sway := Vector3(sin(_real * 1.3) * 0.004, sin(_real * 0.9 + 1.0) * 0.003, 0.0)
			cam.fov = 4.2
			cam.look_at_from_position(_muzzle, _aim + sway * maxf(0.0, 1.0 - _real / SCOPE_TIME))
			if _real >= SCOPE_TIME:
				_scope.queue_free()
				_kc = GoreKillCam.new()
				add_child(_kc)
				_kc.play(gore, _muzzle, _aim, 60.0, _opts)
				_kc.finished.connect(_on_done)
				_phase = 2
		3:
			_after += rdt
			if _after > AFTER_TIME:
				get_tree().quit()
	if still_frames.has(frame):
		_save_still.call_deferred(frame)
	frame += 1
	if still_frames.size() > 0 and frame > still_frames[still_frames.size() - 1] + 2:
		get_tree().quit()


func _on_done(r: Dictionary) -> void:
	print("KILLCAM ", shot, " ", JSON.stringify({"organs": r.organs, "bones": r.bones, "lethal": r.lethal,
			"killed": r.get("killed"), "ricochet": r.ricochet, "exit": r.exit}))
	# Carry on from the kill cam's closing wide shot to watch the fall.
	if _kc and is_instance_valid(_kc._cam):
		cam.global_transform = _kc._cam.global_transform
		cam.fov = _kc._cam.fov
	else:
		cam.fov = 50
	cam.current = true
	_phase = 3


func _setup_shot() -> void:
	match shot:
		"head":
			_aim = _organ_centre("brain")
			_muzzle = _aim + Vector3(1.0, 0.02, 0.18).normalized() * 30.0
			_opts = {"ricochet_chance": 0.0, "side": -1.0}
		"hip":
			_aim = skel.global_transform * skel.get_bone_global_pose(skel.find_bone("thigh_r")).origin + Vector3(0.0, -0.02, 0.0)
			_muzzle = _aim + Vector3(-0.3, -0.04, 1.0).normalized() * 30.0
			_opts = {"ricochet_chance": 1.0, "deflect_hint": Vector3(1.0, 0.1, 0.0), "side": 1.0}
		_:
			_aim = _organ_centre("heart")
			_muzzle = _aim + Vector3(-0.38, 0.04, 1.0).normalized() * 30.0
			_opts = {"ricochet_chance": 0.0, "side": 1.0}


func _organ_centre(nm: String) -> Vector3:
	var box := AABB()
	var first := true
	for mi in GoreInternals.organ_nodes(gore):
		if mi.get_meta("organ", "") == nm:
			var b := mi.global_transform * mi.mesh.get_aabb()
			box = b if first else box.merge(b)
			first = false
	return box.get_center()


func _make_scope() -> void:
	_scope = CanvasLayer.new()
	add_child(_scope)
	var c := Control.new()
	c.set_anchors_preset(Control.PRESET_FULL_RECT)
	_scope.add_child(c)
	c.draw.connect(func():
		var sz := c.size
		var ctr := sz * 0.5
		var r := sz.y * 0.44
		c.draw_arc(ctr, r + 1000.0, 0.0, TAU, 96, Color.BLACK, 2000.0, true)
		c.draw_arc(ctr, r, 0.0, TAU, 96, Color(0.05, 0.05, 0.05), 6.0, true)
		var k := Color(0.02, 0.02, 0.02)
		c.draw_line(ctr - Vector2(r, 0), ctr - Vector2(r * 0.08, 0), k, 2.0)
		c.draw_line(ctr + Vector2(r * 0.08, 0), ctr + Vector2(r, 0), k, 2.0)
		c.draw_line(ctr - Vector2(0, r), ctr - Vector2(0, r * 0.08), k, 2.0)
		c.draw_line(ctr + Vector2(0, r * 0.08), ctr + Vector2(0, r), k, 4.0)
		for i in range(1, 5):
			c.draw_line(ctr + Vector2(-r * 0.03, r * 0.1 * i), ctr + Vector2(r * 0.03, r * 0.1 * i), k, 1.5))


func _idle(t: float) -> void:
	var breathe := sin(t * 1.6) * 0.02
	_rot_world("spine_02", Vector3.RIGHT, breathe)
	_rot_world("spine_03", Vector3.RIGHT, breathe * 0.8 + sin(t * 0.7) * 0.015)
	_rot_world("neck_01", Vector3.UP, sin(t * 0.45) * 0.12)
	_rot_world("upperarm_l", Vector3.BACK, -0.42 + sin(t * 0.9) * 0.05)
	_rot_world("upperarm_r", Vector3.BACK, 0.42 - sin(t * 0.9 + 0.6) * 0.05)
	_rot_world("lowerarm_l", Vector3.BACK, -0.12)
	_rot_world("lowerarm_r", Vector3.BACK, 0.12)
