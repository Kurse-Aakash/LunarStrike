## Self-test for the FPS controller on the shooting range.
## Run:  godot --headless --path <project> -s res://fps/test_fps.gd
extends SceneTree

var fails := 0


func check(cond: bool, msg: String) -> void:
	printerr(("PASS  " if cond else "FAIL  ") + msg)
	if not cond:
		fails += 1


func _initialize() -> void:
	run.call_deferred()


func frames(n: int) -> void:
	for i in n:
		await process_frame


func aim(p: FPSPlayer, at: Vector3) -> void:
	var cam := p.camera
	var d := (at - cam.global_position).normalized()
	var yaw := atan2(-d.x, -d.z)
	p.rotation.y = yaw
	p._pitch = asin(clampf(d.y, -1.0, 1.0))
	p._head.rotation.x = p._pitch
	p._recoil_kick = 0.0


func run() -> void:
	var scene: Node = (load("res://fps/fps_demo.tscn") as PackedScene).instantiate()
	root.add_child(scene)
	current_scene = scene
	await frames(12)
	var p: FPSPlayer = scene.player
	check(p != null and p.camera.current, "player and camera created")
	check(InputMap.has_action("fps_fire") and InputMap.has_action("fps_forward"), "input actions registered")
	var t: Array = scene.targets
	check(t.size() == 3 and t.all(func(g): return g._ready_done), "three targets set up")
	await physics_frame
	check(p.is_on_floor() or p.global_position.y < 0.1, "player stands on the floor")

	# Movement.
	var start := p.global_position
	Input.action_press("fps_forward")
	for i in 30:
		await physics_frame
	Input.action_release("fps_forward")
	check(p.global_position.z < start.z - 0.5, "W moves forward (%.2f m)" % (start.z - p.global_position.z))

	# Heart shot on the nearest target: lethal, so the kill cam plays.
	var g0: GoreComponent = t[0]
	GoreInternals.ensure(g0)
	var heart := Vector3.ZERO
	var n := 0
	for mi in GoreInternals.organ_nodes(g0):
		if mi.get_meta("organ") == "heart":
			heart += mi.global_transform * mi.mesh.get_aabb().get_center()
			n += 1
	heart /= maxf(n, 1)
	aim(p, heart)
	await physics_frame
	var r := p.fire()
	check(r.get("gore") == g0, "shot hits the target")
	check(r.get("killcam", false), "lethal heart shot starts the kill cam (organs: %s)" % str(r.report.get("organs")))
	var t0 := Time.get_ticks_msec()
	while p._killcam_active() and Time.get_ticks_msec() - t0 < 40000:
		await process_frame
	check(not p._killcam_active() and g0.is_dead, "kill cam finished and the target is dead")
	check(p.camera.current and absf(Engine.time_scale - 1.0) < 1e-4, "player camera and time restored")

	# Leg shot on the second target, no kill cam: wounds and damage applied directly.
	var g1: GoreComponent = t[1]
	p.killcam_enabled = false
	p._cooldown = 0.0
	var sk := g1.skeleton
	var thigh := sk.global_transform * (sk.get_bone_global_pose(sk.find_bone("thigh_r")) * Vector3(0, 0.2, 0))
	aim(p, thigh)
	await physics_frame
	var h0 := g1.health
	var r2 := p.fire()
	check(r2.get("gore") == g1 and not g1.is_dead and g1.health < h0, "thigh shot wounds without killing (%.0f -> %.0f)" % [h0, g1.health])
	var torn := scene.find_children("*", "MeshInstance3D", true, false).filter(func(m): return String(m.name).contains("Tearout"))
	check(torn.size() >= 1, "torn tissue at the wounds")

	# Scenery.
	p._cooldown = 0.0
	aim(p, Vector3(-4, 0.5, -7.5))
	await physics_frame
	var r3 := p.fire()
	check(r3.get("collider") != null and r3.get("gore") == null, "a shot into cover hits scenery")
	print("%d failure(s)" % fails)
	quit(1 if fails > 0 else 0)
