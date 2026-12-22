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
	# what each camera draws
	var sk0 := p.body_gore.skeleton
	var originals := sk0.get_children().filter(func(c): return c is MeshInstance3D and (c as MeshInstance3D).skin != null and not c.has_meta("first_person_view"))
	var twins := sk0.get_children().filter(func(c): return c.has_meta("first_person_view") and not c.has_meta("shadow_only"))
	var shadows := sk0.get_children().filter(func(c): return c.has_meta("shadow_only"))
	check(originals.all(func(m): return (m as VisualInstance3D).layers == p.body_render_layer), "the body's own meshes are drawn by other cameras only")
	check(p.camera.cull_mask & p.body_render_layer == 0 and p.camera.cull_mask & p.first_person_render_layer != 0, "your camera draws the first-person copy instead")
	var tnames := twins.map(func(t): return String(t.name))
	check(tnames.has("FirstPerson_Body") and tnames.any(func(n): return n.begins_with("FirstPerson_Body_male_casualsuit")) and tnames.has("FirstPerson_Body_shoes02"), "a first-person copy of the body, clothes and shoes: %s" % [tnames])
	check(not tnames.any(func(n): return n.contains("Eye") or n.contains("eyebrow") or n.contains("eyelash") or n.contains("short02")), "none of the hair, eyes, brows or lashes")
	check(twins.all(func(t): return (t as VisualInstance3D).layers == p.first_person_render_layer), "drawn by your camera only")
	check(shadows.size() == originals.size() and shadows.all(func(t): return (t as GeometryInstance3D).cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY and (t as VisualInstance3D).layers == p.first_person_render_layer),
			"and a shadow-only copy of the whole body casts your shadow in your view (%d)" % shadows.size())
	var neck_y := sk0.get_bone_global_rest(sk0.find_bone("neck_01")).origin.y
	var top := -INF
	var fb := twins.filter(func(t): return t.name == "FirstPerson_Body")[0] as MeshInstance3D
	for si in fb.mesh.get_surface_count():
		var arr := fb.mesh.surface_get_arrays(si)
		var vv: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
		for i in (arr[Mesh.ARRAY_INDEX] as PackedInt32Array):
			top = maxf(top, vv[i].y)
	var head_rest_y := sk0.get_bone_global_rest(sk0.find_bone("head")).origin.y
	check(top < head_rest_y, "with no head: its highest point %.2f m, below the head joint %.2f m (neck %.2f)" % [top, head_rest_y, neck_y])
	var rig := p.body_anim.weapon
	var weapons := p.body.get_parent().find_children("*", "VisualInstance3D", true, false).filter(func(v): return rig.rifle.is_ancestor_of(v))
	check(weapons.size() > 0 and weapons.all(func(v): return (v as VisualInstance3D).layers & p.first_person_render_layer == 0 and (v as VisualInstance3D).layers & 1 != 0),
			"the body's rifle is drawn for everyone (%d parts)" % weapons.size())
	check(not p._gun.visible, "and the separate view-model rifle is gone")
	await frames(3)
	var eye: Vector3 = sk0.global_transform * rig.eye_sk
	var headb: Vector3 = sk0.global_transform * sk0.get_bone_global_pose(sk0.find_bone("head")).origin
	check(p.camera.global_position.distance_to(eye) < 0.02 and p.camera.global_position.distance_to(headb) < 0.2,
			"the camera is at the body's eye (%.1f cm off; %.1f cm from the head joint)" % [p.camera.global_position.distance_to(eye) * 100, p.camera.global_position.distance_to(headb) * 100])
	# at the hip the rifle points where you look; aiming, its sight is on the crosshair
	var fwd := -p.camera.global_basis.z
	var muzzle_dir: Vector3 = rig.rifle.global_basis.z.normalized()
	check(muzzle_dir.dot(fwd) > 0.97, "at the hip, the rifle points where you look (%.0f° off)" % rad_to_deg(acos(clampf(muzzle_dir.dot(fwd), -1, 1))))
	Input.action_press("fps_aim")
	await physics(45)
	var aim_dir: Vector3 = rig.rifle.global_basis.z.normalized()
	var optic: Vector3 = rig.rifle.global_transform * WeaponRig.RIFLE_OPTIC_TOP - p.camera.global_position
	var optic_off := (optic - (-p.camera.global_basis.z) * optic.dot(-p.camera.global_basis.z)).length()
	var aimed_ok := aim_dir.dot(-p.camera.global_basis.z) > cos(deg_to_rad(1.5))
	var reticle_on: bool = p._reticle.visible
	Input.action_release("fps_aim")
	check(aimed_ok, "aiming, the body's rifle comes into the shoulder pointing where you look (%.1f° off)" % rad_to_deg(acos(clampf(aim_dir.dot(-p.camera.global_basis.z), -1, 1))))
	check(optic_off > 0.06, "you don't look through or over the optic: it's %.1f cm off your line of sight" % (optic_off * 100))
	check(reticle_on, "the helmet draws the reticle")
	await physics(20)
	# --- steady in the hands: standing at the hip, then aimed, the rifle doesn't shake in front of the eye
	# and the hands don't slide about on it (frame-to-frame change of velocity, mm; the 90th percentile)
	for aimed in [false, true]:
		if aimed:
			Input.action_press("fps_aim")
		await physics(40)
		var skel := p.body_gore.skeleton
		var rows := []
		var grab := func():
			var inv: Transform3D = rig.rifle.global_transform.affine_inverse()
			rows.append([p.camera.global_transform.affine_inverse() * rig.rifle.global_position,
					inv * (skel.global_transform * skel.get_bone_global_pose(skel.find_bone("hand_l")).origin),
					inv * (skel.global_transform * skel.get_bone_global_pose(skel.find_bone("hand_r")).origin)])
		skel.skeleton_updated.connect(grab)
		await frames(60)
		skel.skeleton_updated.disconnect(grab)
		Input.action_release("fps_aim")
		var shake := []
		for k in 3:
			var v := []
			for i in range(2, rows.size()):
				v.append(((rows[i][k] as Vector3) - 2.0 * (rows[i - 1][k] as Vector3) + (rows[i - 2][k] as Vector3)).length() * 1000.0)
			v.sort()
			shake.append(v[int(v.size() * 0.9)])
		check(shake[0] < 2.5 and shake[1] < 2.5 and shake[2] < 2.5, "%s, steady: the rifle shakes %.1f mm in view, the hands slide %.1f / %.1f mm on it"
				% ["aimed" if aimed else "at the hip", shake[0], shake[1], shake[2]])
	await physics(20)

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
