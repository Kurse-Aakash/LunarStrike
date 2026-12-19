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
	check(not p._killcam_active() and g0.medical.state >= GoreMedical.State.CARDIAC_ARREST and g0._ragdolled,
			"kill cam finished, target down: " + g0.medical.summary())
	check(p.camera.current and absf(Engine.time_scale - 1.0) < 1e-4, "player camera and time restored")

	# Leg shot on the second target, no kill cam: wounds and damage applied directly.
	var g1: GoreComponent = t[1]
	p.killcam_enabled = false
	p._cooldown = 0.0
	var sk := g1.skeleton
	var thigh := sk.global_transform * (sk.get_bone_global_pose(sk.find_bone("thigh_r")) * Vector3(0, 0.2, 0))
	aim(p, thigh)
	await physics_frame
	var r2 := p.fire()
	check(r2.get("gore") == g1 and not g1.is_dead and g1.medical.part_bleeding().right_leg > 0.0,
			"thigh shot wounds without killing: %s %s" % [str(g1.medical.log.slice(-3)), g1.medical.summary()])
	for i in 60:
		g1.medical.step(1.0)
	check(g1.medical.blood_volume < 5.9 and g1.medical.heart_rate > 85.0, "the wounded target bleeds: " + g1.medical.summary())
	# Medical panel: treat the wounded target.
	p.global_position = g1.get_parent().global_position + Vector3(0, 0, 1.6)
	aim(p, sk.global_transform * (sk.get_bone_global_pose(sk.find_bone("spine_03")).origin))
	await physics_frame
	p.toggle_treatment()
	check(p.medical_hud.patient == g1.medical, "E: the panel shows the target under the crosshair")
	p.medical_hud.selected_part = "right_leg"
	p.medical_hud.treat(2)
	p.medical_hud.treat(1)
	p.medical_hud.treat(1)
	p.medical_hud.treat(2)
	g1.medical.step(1.0)
	check(g1.medical.part_bleeding().right_leg == 0.0, "tourniquet and dressings stop the leg bleeding")
	p.toggle_treatment()
	check(p.medical_hud.patient == p.medical, "panel closed: back to your own vitals")
	# The player's own wounds: limping slows you.
	p.take_hit("left_leg", "velocity", 0.6, 0.6)
	check(p.medical.limping() and not p.medical.can_sprint(), "player leg wound: limping")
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
