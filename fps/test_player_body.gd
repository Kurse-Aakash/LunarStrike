## Self-test for the player's physical body: set up, hidden from your own camera, animated from the
## controller, ignored by your own shots, hit like any character (bones and organs into your own
## medical model), down into a ragdoll with the camera on its head, and back up again.
## Run:  godot --headless --path <project> --fixed-fps 30 -s res://fps/test_player_body.gd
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


func physics(n: int) -> void:
	for i in n:
		await physics_frame


func run() -> void:
	var scene: Node = (load("res://fps/fps_demo.tscn") as PackedScene).instantiate()
	scene.animate_targets = false
	root.add_child(scene)
	current_scene = scene
	var p: FPSPlayer = scene.player
	for i in 120:
		await process_frame
		if p.body_anim != null:
			break
	await frames(10)

	# --- set up
	check(p.body != null and p.body_gore != null and p.body_gore._ready_done, "the body and its gore component are set up")
	check(p.body_anim != null and p.body_anim.follow, "an animator follows the controller")
	check(p.body_gore.medical == p.medical, "the body's medical model is the player's own")
	check(p.body_gore._hitbox_bodies.size() > 10, "the body has hitboxes (%d)" % p.body_gore._hitbox_bodies.size())
	GoreInternals.ensure(p.body_gore)
	check(GoreInternals.organ_nodes(p.body_gore).size() > 5, "and organs (%d)" % GoreInternals.organ_nodes(p.body_gore).size())
	var vis := p.body.get_parent().find_children("*", "VisualInstance3D", true, false)
	check(vis.size() > 0 and vis.all(func(v): return (v as VisualInstance3D).layers == p.body_render_layer),
			"every part of the body and its weapons is on its own render layer (%d)" % vis.size())
	check(p.camera.cull_mask & p.body_render_layer == 0, "which your own camera doesn't draw")

	# --- follows the controller
	var sk := p.body_gore.skeleton
	var pelvis := func() -> Vector3: return sk.global_transform * sk.get_bone_global_pose(sk.find_bone("pelvis")).origin
	Input.action_press("fps_forward")
	await physics(40)
	var st := p.body_anim.loco_state
	var off: Vector3 = pelvis.call() - p.global_position
	Input.action_release("fps_forward")
	check(st in ["walk", "sprint"], "walking: the body walks or runs (%s, %.1f m/s, clip %s)" % [st, p.velocity.length(), p.body_anim.current])
	check(Vector2(off.x, off.z).length() < 0.35, "and stays with the controller (pelvis %.2f m off)" % Vector2(off.x, off.z).length())
	var face: Vector3 = (sk.global_basis * Vector3(0, 0, 1)).normalized()
	check(face.dot(-p.global_basis.z) > 0.7, "facing the way you look")
	Input.action_press("fps_crouch")
	await physics(40)
	check(p.body_anim.stance_mode == "crouch", "crouching crouches the body")
	Input.action_release("fps_crouch")
	await physics(30)
	p.velocity = Vector3(0, 4.0, 0)
	await physics(4)
	var flew := false
	for i in 40:
		await physics_frame
		flew = flew or p.body_anim.loco_state == "falling"
	check(flew, "off the floor, the body falls")
	await physics(30)
	check(p.body_anim.mode == "ground" or p.body_anim.loco_state == "land", "and lands (%s)" % p.body_anim.loco_state)

	# --- your own shots don't hit your body (looking down through your own arms)
	p._pitch = deg_to_rad(-60)
	p._head.rotation.x = p._pitch
	await frames(2)
	p._cooldown = 0.0
	var out := p.fire()
	check(out.get("gore") != p.body_gore, "your own rounds pass through your own body")
	p._pitch = 0.0
	p._head.rotation.x = 0.0
	await physics(20)

	# --- knocked out: ragdoll, camera on the head; coming round: back up
	p.medical._set_state(GoreMedical.State.UNCONSCIOUS)
	await physics(30)
	check(p.body_gore._ragdolled and p._down, "unconscious: the body is a ragdoll")
	check(p.camera.top_level and p.camera.global_position.distance_to(pelvis.call()) < 1.2,
			"and the camera is on its head (%.2f m from the pelvis)" % p.camera.global_position.distance_to(pelvis.call()))
	p.medical._set_state(GoreMedical.State.OK)
	await physics(10)
	check(not p.body_gore._ragdolled and not p._down and not p.camera.top_level, "coming round: the ragdoll stops, the camera goes back to the eyes")
	var got_up := false
	for i in 90:
		await physics_frame
		got_up = got_up or (p.body_anim.mode == "ground" and p.body_anim.stance_mode == "stand" and p.body_anim.loco_state in ["idle", "walk"])
	check(got_up, "and the body gets up (%s / %s)" % [p.body_anim.mode, p.body_anim.loco_state])

	# --- a round through the thigh from the side: the femur breaks, you limp
	p.medical.reset()
	await physics(20)
	var thigh := Vector3.ZERO
	for vol in GoreVolumes.build(p.body_gore):
		if vol.name == "left femur":
			thigh = (vol.node as Node3D).global_transform.origin
	var side := p.global_basis.x
	var r2 := p.shot_by(thigh - side * 6.0, side, 55.0)
	check((r2.get("bones_broken", []) as Array).size() > 0 and p.medical.fractures.get("left_leg", 0) == 1,
			"a round through the thigh breaks the femur: %s (%s)" % [r2.get("bones_broken", []), r2.get("part", "missed")])
	check(p.medical.limping(), "and you limp")

	# --- shot through the chest from in front: traced through bones and organs into your medical model
	p.medical.reset()
	await physics(20)
	var heart := Vector3.ZERO
	for mi in GoreInternals.organ_nodes(p.body_gore):
		if mi.get_meta("organ") == "heart":
			heart = mi.global_transform * mi.mesh.get_aabb().get_center()
	var front := -p.global_basis.z
	var from := heart + front * 8.0
	var report := p.shot_by(from, heart - from, 60.0)
	check(not report.is_empty(), "a round from in front hits your body (%s)" % report.get("part", ""))
	var organs: Array = report.get("organs", []).duplicate()
	var parts := [report.get("part", "")]
	for r in report.get("through", []):
		organs.append_array(r.get("organs", []))
		parts.append(r.get("part", ""))
	check(organs.any(func(o): return String(o).begins_with("lung") or o == "heart"),
			"into the heart or a lung (hitboxes %s: %s)" % [parts, organs])
	check(p.medical.internal.size() > 0, "your medical model has the internal injuries: %s" % p.medical.summary())
	check(p.medical.wounds.get("body", []).size() >= 1, "and the entry and exit wounds on the body")

	printerr("%d failure(s)" % fails)
	quit(1 if fails > 0 else 0)
