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


## Aims, lets the body's head (and so the camera, at its eye) settle into the new pitch, aims again.
func aim_settled(p: FPSPlayer, at: Vector3) -> void:
	for i in 4:
		aim(p, at)
		await process_frame
		await process_frame
	aim(p, at)


func run() -> void:
	var scene: Node = (load("res://fps/fps_demo.tscn") as PackedScene).instantiate()
	scene.animate_targets = false   # (still targets: these checks aim at fixed points; see test_animation.gd)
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
	check(p.medical_hud.hit_target == g1 and GoreMedicalHUD.hit_lines(r2.report).size() >= 1 and not p.medical_hud.show_treatment,
			"the panel shows the target's vitals and what the round did: " + str(GoreMedicalHUD.hit_lines(r2.report)))
	# The rifle punches through a joint but doesn't take the limb off.
	var g2: GoreComponent = t[2]
	GoreInternals.ensure(g2)
	var knee_v: Node3D = (GoreVolumes.build(g2).filter(func(v): return v.name == "knee left")[0] as Dictionary).node
	p.global_position = g2.get_parent().global_position + Vector3(0.2, 0, 3.0)
	await physics_frame
	await aim_settled(p, knee_v.global_transform.origin)
	await physics_frame
	p._cooldown = 0.0
	var rk := p.fire()
	check(rk.get("gore") == g2 and (rk.report.get("joints", []) as Array).has("knee left") and (rk.report.get("severed", []) as Array).is_empty()
			and g2._severed.is_empty(), "rifle through the knee: joint struck %s, leg stays on" % str(rk.report.get("joints")))
	# A dead body comes apart: the same rifle, aimed at the fallen body's knee, takes off whatever limb it
	# strikes (a forearm lying across the knee, in this fall), and rounds into the other forearm wear it off.
	g2._die()
	for i in 45:
		await physics_frame
	knee_v = (GoreVolumes.build(g2).filter(func(v): return v.name == "knee left")[0] as Dictionary).node
	await aim_settled(p, knee_v.global_transform.origin)
	await physics_frame
	p._cooldown = 0.0
	var rd := p.fire()
	# (a thigh takes two rounds; a forearm lying across the knee, one)
	for extra in 2:
		if not g2._severed.is_empty():
			break
		await physics_frame
		p._cooldown = 0.0
		rd = p.fire()
	var hit_bone := g2.skeleton.get_bone_name(int((rd.collider as Node).get_meta("gore_bone"))) if rd.get("collider") and (rd.collider as Node).has_meta("gore_bone") else "?"
	check(rd.get("gore") == g2 and g2._severed.size() >= 1,
			"a corpse comes apart: the rifle, which can't sever on the living, takes off the limb it strikes (%s: %d off)" % [hit_bone, g2._severed.size()])
	var fa: Node3D = g2._hitbox_bodies[g2.skeleton.find_bone("lowerarm_r")]
	var fa_c: Node3D = fa.get_child(0) as Node3D     # (the forearm's capsule: its middle, not the elbow)
	var before := g2._severed.size()
	for k in 3:
		await aim_settled(p, fa_c.global_position)
		await physics_frame
		p._cooldown = 0.0
		p.fire()
		if g2._severed.size() > before:
			break
	check(g2._severed.size() > before, "rounds into a corpse's forearm wear it off (%d severed)" % g2._severed.size())
	for i in 60:
		g1.medical.step(1.0)
	check(g1.medical.blood_volume < 5.9 and g1.medical.heart_rate > 85.0, "the wounded target bleeds: " + g1.medical.summary())
	# Medical panel: treat the wounded target.
	p.global_position = g1.get_parent().global_position + Vector3(0, 0, 1.6)
	aim(p, sk.global_transform * (sk.get_bone_global_pose(sk.find_bone("spine_03")).origin))
	await physics_frame
	p.toggle_treatment()
	check(p.medical_hud.patient == g1.medical, "E: the panel shows the target under the crosshair")
	var fd0 := p.inventory.count("field_dressing")
	check(p.treat("tourniquet", "right_leg") == "" and p.medic.busy(), "tourniquet started on the target's leg")
	var t0m := Time.get_ticks_msec()
	while p.medic.busy() and Time.get_ticks_msec() - t0m < 15000:
		await process_frame
	check(g1.medical.tourniquets.right_leg >= 0.0 and p.inventory.count("tourniquet") == 1, "tourniquet on after ~6 s, one left in the kit")
	for k in 4:
		if g1.medical.wounds.right_leg.any(func(w): return not w.bandaged and float(w.bleeding) > 0.0):
			p.treat("packing_bandage" if k % 2 else "field_dressing", "right_leg")
			p.medic.finish_now()
	p.treat("tourniquet", "right_leg")
	p.medic.finish_now()
	g1.medical.step(1.0)
	check(g1.medical.part_bleeding().right_leg == 0.0 and p.inventory.count("tourniquet") == 2,
			"dressed, tourniquet off and back in the kit")
	check(p.inventory.count("field_dressing") < fd0, "dressings used from the player's inventory (%d -> %d)" % [fd0, p.inventory.count("field_dressing")])
	check(p.treat("splint", "left_arm") != "", "can't splint an arm that isn't broken: " + p.treat("splint", "left_arm"))
	# Moving cancels a treatment.
	p.treat("morphine", "body")
	Input.action_press("fps_forward")
	await physics_frame
	await physics_frame
	Input.action_release("fps_forward")
	check(not p.medic.busy() and p.inventory.count("morphine") == 2, "walking away cancels the injection")
	p.toggle_treatment()
	check(p.medical_hud.patient == p.medical, "panel closed: back to your own vitals")
	# Supply crate: look at it, press F.
	var crate := GorePickup.new()
	crate.items = {"quikclot": 3, "splint": 1}
	scene.add_child(crate)
	crate.global_position = p.global_position + Vector3(0, 0, -1.2)
	aim(p, crate.global_position + Vector3(0, 0.15, 0))
	await physics_frame
	var q0 := p.inventory.count("quikclot")
	var got := p.interact()
	check(got.get("quikclot", 0) == 3 and p.inventory.count("quikclot") == q0 + 3, "F on a crate: supplies taken " + str(got))
	await process_frame
	check(not is_instance_valid(crate) or crate.is_queued_for_deletion(), "the empty crate goes")
	# Loot the downed heart-shot target's kit.
	var hb: Node3D = g0._hitbox_bodies[g0.skeleton.find_bone("spine_03")]
	var hbc: Vector3 = (hb.get_child(0) as Node3D).global_position
	p.global_position = Vector3(hbc.x, 0.05, hbc.z + 1.3)
	await physics_frame
	aim(p, hbc)
	await physics_frame
	var tq := p.inventory.count("tourniquet")
	var loot := p.interact()
	check(loot.get("tourniquet", 0) == 1 and p.inventory.count("tourniquet") == tq + 1, "F on a downed target: its kit taken " + str(loot))
	# Debug view: F3 shows every character's hitboxes, and the last shot.
	var ev := InputEventKey.new()
	ev.physical_keycode = KEY_F3
	ev.pressed = true
	p._unhandled_input(ev)
	await process_frame
	await process_frame
	var dbg: GoreDebug = g1._debug
	check(t.all(func(g): return g.debug_show_hitboxes and g._debug != null), "F3: debug view on for every character")
	check(dbg != null and dbg._boxes.size() == g1._hitbox_bodies.size() and dbg._boxes.size() >= 15,
			"one outlined capsule per hitbox (%d)" % (dbg._boxes.size() if dbg else 0))
	g1.shoot(g1._hitbox_bodies[g1.skeleton.find_bone("spine_03")].global_position + Vector3(0, 0, 0.3), Vector3(0, 0, -1), 40.0)
	check(dbg._shot_im.get_surface_count() == 1, "the last shot's path and cone drawn")
	p._unhandled_input(ev)
	await process_frame
	check(not GoreDebug.show_capsules and g1.debug_show_hitboxes, "F3 again: internal volumes only")
	p._unhandled_input(ev)
	await process_frame
	check(t.all(func(g): return not g.debug_show_hitboxes and g._debug == null), "F3 a third time: off")
	# The player's own wounds: limping slows you.
	p.take_hit("left_leg", "velocity", 0.6, 0.6)
	check(p.medical.limping() and not p.medical.can_sprint(), "player leg wound: limping")
	# (exit wounds' torn skin, and with wound cavities the holes torn through the body)
	var torn := scene.find_children("*", "MeshInstance3D", true, false).filter(func(m): return String(m.name).contains("Tearout") or String(m.name).begins_with("Cavity"))
	check(torn.size() >= 1, "torn tissue at the wounds (%d)" % torn.size())

	# Scenery.
	p._cooldown = 0.0
	aim(p, Vector3(-4, 0.5, -7.5))
	await physics_frame
	var r3 := p.fire()
	check(r3.get("collider") != null and r3.get("gore") == null, "a shot into cover hits scenery")
	print("%d failure(s)" % fails)
	quit(1 if fails > 0 else 0)
