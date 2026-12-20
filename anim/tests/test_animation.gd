## Self-test for the motion-capture animation: the library, the controller on a gore character,
## patrol movement, injuries changing the gait, hit flinches, and the hand-over to the ragdoll.
##   godot --headless --path . -s res://anim/tests/test_animation.gd
extends SceneTree

var fails := 0


func check(cond: bool, msg: String) -> void:
	print(("PASS  " if cond else "FAIL  ") + msg)
	if not cond:
		fails += 1


func _initialize() -> void:
	run.call_deferred()


func frames(n: int) -> void:
	for i in n:
		await process_frame


func spawn(world: Node3D, pos: Vector3) -> GoreComponent:
	var model: Node3D = (load("res://makehuman_male.glb") as PackedScene).instantiate()
	var holder := Node3D.new()
	world.add_child(holder)
	holder.add_child(model)
	holder.global_position = pos
	var g := GoreComponent.new()
	holder.add_child(g)
	return g


func run() -> void:
	var lib: AnimationLibrary = load("res://anim/cmu_library.res")
	var names := lib.get_animation_list()
	check(names.size() >= 18, "library: %d clips" % names.size())
	for n in ["idle", "walk", "run", "limp_l", "limp_r", "limp_drag_l", "crawl", "stumble", "fall_forward"]:
		check(names.has(n), "clip " + n)
	var walk := lib.get_animation("walk")
	check(walk.loop_mode == Animation.LOOP_LINEAR and float(walk.get_meta("speed")) > 0.7 and float(walk.get_meta("speed")) < 1.5,
			"walk loops at %.2f m/s" % float(walk.get_meta("speed")))
	check(float(lib.get_animation("run").get_meta("speed")) > 2.5, "run is faster")
	_check_shoulders(lib)
	_check_feet_and_loops(lib)
	_check_upright(lib)

	var world := Node3D.new()
	root.add_child(world)
	current_scene = world
	var ground := StaticBody3D.new()
	var gs := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(60, 0.2, 60)
	gs.shape = box
	gs.position.y = -0.1
	ground.add_child(gs)
	world.add_child(ground)
	var g := spawn(world, Vector3(0, 0, 0))
	await frames(3)
	while not g._ready_done:
		await process_frame
	GoreRagdollBuilder.build(g)
	var anim := CharacterAnimator.new()
	anim.patrol = [Vector3(-3, 0, 0), Vector3(3, 0, 0)]
	g.get_parent().add_child(anim)
	await frames(5)
	for i in 100:
		if anim.moving and anim.speed > 0.6:
			break
		await create_timer(0.05).timeout
	var sk := g.skeleton
	var holder := g.get_parent() as Node3D
	check(anim.current.contains("walk"), "patrolling: " + anim.current)
	var thigh := sk.find_bone("thigh_l")
	var p0 := sk.get_bone_pose_rotation(thigh)
	var x0 := holder.global_position
	var hb: Node3D = g._hitbox_bodies[sk.find_bone("calf_l")]
	var hb0 := hb.global_position
	await create_timer(0.6).timeout
	check(sk.get_bone_pose_rotation(thigh).angle_to(p0) > 0.05, "the legs move")
	check(holder.global_position.distance_to(x0) > 0.1, "the character walks along the patrol (%.2f m)" % holder.global_position.distance_to(x0))
	check(hb.global_position.distance_to(hb0) > 0.05, "the hitboxes follow the animated bones")
	var head_y := (sk.global_transform * sk.get_bone_global_pose(sk.find_bone("head")).origin).y
	check(head_y > 1.45 and head_y < 1.85, "upright while walking (head at %.2f m)" % head_y)
	# Feet on the ground.
	var lowest := INF
	for f in 60:
		await create_timer(0.03).timeout
		for side in ["l", "r"]:
			lowest = minf(lowest, (sk.global_transform * sk.get_bone_global_pose(sk.find_bone("ball_" + side)).origin).y)
	check(lowest > -0.04 and lowest < 0.08, "feet reach the ground and don't sink (lowest toe %.3f m)" % lowest)

	# A heavy hit while walking: a small stumble (the walk carries on, a knee gives, the hips dip), no
	# spin.
	anim.stumble_chance = 1.0
	while not anim.moving:
		await create_timer(0.05).timeout
	var yaw_of := func() -> float:
		var a := sk.global_transform * sk.get_bone_global_pose(sk.find_bone("thigh_l")).origin
		var b2 := sk.global_transform * sk.get_bone_global_pose(sk.find_bone("thigh_r")).origin
		var f := (a - b2).cross(Vector3.UP)
		return angle_difference(holder.rotation.y, atan2(f.x, f.z))   # relative to the way he's heading
	# (Read the pose as the skeleton finishes each update: that includes the modifiers' changes.)
	var last_pel := [0.0]
	var on_upd := func(): last_pel[0] = (sk.global_transform * sk.get_bone_global_pose(sk.find_bone("pelvis")).origin).y
	sk.skeleton_updated.connect(on_upd)
	var pel_y := func() -> float:
		return last_pel[0]
	var base_lo := INF
	var n_s := 0
	while n_s < 30:
		await create_timer(0.03).timeout
		if anim.moving:
			base_lo = minf(base_lo, pel_y.call())
			n_s += 1
	while not anim.moving or anim._wait > 0.0:
		await create_timer(0.02).timeout
	var y0: float = yaw_of.call()
	var clip_before := anim.current
	anim._on_shot(sk.global_transform * sk.get_bone_global_pose(sk.find_bone("spine_02")).origin, Vector3(0, 0, -1), 50.0, {"part": "left_leg"})
	await process_frame
	await process_frame
	check(anim.flinch.stumbling() and anim.pace < 1.0, "a heavy hit on the move: a small stumble, a step's pace lost (stumbling %s, pace %.2f, moving %s, speed %.2f)" % [anim.flinch.stumbling(), anim.pace, anim.moving, anim.speed])
	var worst := 0.0
	var lo := INF
	while anim.flinch.stumbling():
		await create_timer(0.03).timeout
		worst = maxf(worst, absf(angle_difference(y0, yaw_of.call())))
		lo = minf(lo, pel_y.call())
	check(anim.current == clip_before, "the walk carries on (" + anim.current + ")")
	check(base_lo - lo > 0.015 and base_lo - lo < 0.09, "the hips dip %.1f cm below the walk's lowest" % ((base_lo - lo) * 100.0))
	check(worst < deg_to_rad(20.0), "no spin (turns at most %.0f deg)" % rad_to_deg(worst))
	sk.skeleton_updated.disconnect(on_upd)
	await create_timer(0.2).timeout
	await create_timer(0.4).timeout
	check(is_equal_approx(anim.pace, 1.0), "back to full pace")
	anim.stumble_chance = 0.0

	# A round through the left thigh: it flinches, and from then on he limps on that leg.
	g.medical.state_changed.disconnect(g._on_medical_state)   # (keep him up for these checks)
	g.medical.pain_unconscious_chance = 0.0
	var sp := sk.global_transform * (sk.get_bone_global_pose(thigh) * Vector3(0, 0.2, 0))
	var q := PhysicsRayQueryParameters3D.create(sp + Vector3(0, 0, 0.6), sp - Vector3(0, 0, 0.6), g.hitbox_layer)
	var h := world.get_world_3d().direct_space_state.intersect_ray(q)
	check(not h.is_empty(), "thigh in the line of fire")
	if not h.is_empty():
		var rep := g.shoot(h.position, Vector3(0, 0, -1), 55.0, h.collider)
		var side := "_l" if String(rep.part) == "left_leg" else "_r"
		await frames(2)
		check(anim.flinch._state.size() > 0, "the hit makes the body flinch")
		await create_timer(2.0).timeout
		var seen := ""
		for i in 120:
			await create_timer(0.05).timeout
			if anim.moving and anim.current.contains("limp"):
				seen = anim.current
				break
		check(String(rep.part).ends_with("leg") and anim._move_clip().contains("limp") and anim._move_clip().ends_with(side) and seen.ends_with(side),
				"limps on the hurt leg (%s): %s" % [rep.part, seen])
		check(anim.flinch._state.is_empty(), "the flinch settles")
	# Broken leg -> dragging limp.
	var hurt := "left_leg" if anim._move_clip().ends_with("_l") else "right_leg"
	g.medical.fracture(hurt)
	await create_timer(2.0).timeout
	check(anim._move_clip() == "limp_drag_" + hurt.substr(0, 1), "broken leg: dragging limp (" + anim._move_clip() + ")")
	# Paralysed legs -> crawl.
	g.medical.paralysed_legs = true
	await create_timer(2.0).timeout
	var crawl_seen := false
	for i in 120:
		await create_timer(0.05).timeout
		if anim.current == "cmu/crawl":
			crawl_seen = true
			break
	check(anim._move_clip() == "crawl" and crawl_seen, "paralysed legs: crawls")
	# Unconscious: the animation stops and the ragdoll takes over.
	g.medical.state_changed.connect(g._on_medical_state)
	g.medical._set_state(GoreMedical.State.UNCONSCIOUS)
	await frames(3)
	check(not anim.tree.active and g._ragdolled, "unconscious: animation off, ragdoll on")
	print("\n%d failure(s)" % fails)
	quit(1 if fails > 0 else 0)


## The collarbones keep MakeHuman's natural downward slope in every clip (CMU's shoulder line points up
## at rest; copied outright, it hiked the shoulders 20-35 degrees).
func _check_shoulders(lib: AnimationLibrary) -> void:
	var model: Node3D = (load("res://makehuman_male.glb") as PackedScene).instantiate()
	root.add_child(model)
	var sk: Skeleton3D = model.get_node("Armature/Skeleton3D")
	var ap := AnimationPlayer.new()
	model.add_child(ap)
	ap.add_animation_library("cmu", lib)
	var worst := -90.0
	var worst_clip := ""
	for clip in lib.get_animation_list():
		var a := lib.get_animation(clip)
		for k in 6:
			ap.play("cmu/" + clip)
			ap.seek(a.length * k / 6.0, true)
			sk.force_update_all_bone_transforms()
			var up := sk.get_bone_global_pose(sk.find_bone("spine_03")).basis.y.normalized()
			for side in ["l", "r"]:
				var c := sk.get_bone_global_pose(sk.find_bone("clavicle_" + side)).origin
				var u := sk.get_bone_global_pose(sk.find_bone("upperarm_" + side)).origin
				var e := rad_to_deg(asin((u - c).normalized().dot(up)))
				if e > worst:
					worst = e
					worst_clip = clip
	check(worst < 0.0, "shoulders not hiked: collarbones slope down (highest %+.1f deg, %s)" % [worst, worst_clip])
	model.queue_free()


## Feet: standing still, both feet are flat on the floor (CMU's flat foot slopes 11-21 deg, MakeHuman's
## 27 deg: copied outright, the toes lifted and the heels sank). Loops: the last frame is the first (they
## used to snap at the wrap, up to 70 deg). Limps: the arms stay near the body (the old take flailed them).
func _check_feet_and_loops(lib: AnimationLibrary) -> void:
	var model: Node3D = (load("res://makehuman_male.glb") as PackedScene).instantiate()
	root.add_child(model)
	var sk: Skeleton3D = model.get_node("Armature/Skeleton3D")
	var ap := AnimationPlayer.new()
	model.add_child(ap)
	ap.add_animation_library("cmu", lib)
	var rest_pitch := {}
	for side in ["l", "r"]:
		var f := sk.get_bone_global_rest(sk.find_bone("foot_" + side)).origin
		var b := sk.get_bone_global_rest(sk.find_bone("ball_" + side)).origin
		rest_pitch[side] = rad_to_deg(asin((b - f).normalized().y))
	var pose := func(clip: String, t: float) -> void:
		ap.play("cmu/" + clip)
		ap.seek(t, true)
		sk.force_update_all_bone_transforms()
	var worst_pitch := 0.0
	var worst_floor := 0.0
	for clip in ["idle", "idle_wait", "idle_head_down", "alert_look"]:
		var a := lib.get_animation(clip)
		for k in 8:
			pose.call(clip, a.length * k / 8.0)
			# the supporting (lower) foot: flat and on the floor
			var low_side := ""
			var low_y := 1e9
			for side in ["l", "r"]:
				var y := (sk.global_transform * sk.get_bone_global_pose(sk.find_bone("ball_" + side))).origin.y
				if y < low_y:
					low_y = y
					low_side = side
			var fi := sk.find_bone("foot_" + low_side)
			var ft := sk.global_transform * sk.get_bone_global_pose(fi)
			var f := ft.origin
			var b := (sk.global_transform * sk.get_bone_global_pose(sk.find_bone("ball_" + low_side))).origin
			if clip in ["idle", "idle_head_down"]:   # calm: the others turn on the ball of the foot, as the actor did
				worst_pitch = maxf(worst_pitch, absf(rad_to_deg(asin((b - f).normalized().y)) - rest_pitch[low_side]))
			# the sole: the lower of the ball (its rest height above the floor) and the heel (on the floor
			# under the ankle at rest, 5 cm back), carried by the foot
			var fr := sk.get_bone_global_rest(fi)
			var heel0 := Vector3(fr.origin.x, 0.0, fr.origin.z - 0.05)
			var heel := ft * (fr.affine_inverse() * heel0)
			var sole := minf(heel.y, b.y - sk.get_bone_global_rest(sk.find_bone("ball_" + low_side)).origin.y)
			worst_floor = maxf(worst_floor, absf(sole))
	check(worst_pitch < 6.0 and worst_floor < 0.015,
			"standing: the supporting foot flat on the floor (pitch off rest %.1f deg, sole %.1f cm off the floor)" % [worst_pitch, worst_floor * 100])
	var worst_seam := 0.0
	var worst_clip := ""
	for clip in lib.get_animation_list():
		var a := lib.get_animation(clip)
		if a.loop_mode != Animation.LOOP_LINEAR:
			continue
		var first := {}
		pose.call(clip, 0.0)
		for i in sk.get_bone_count():
			first[i] = sk.get_bone_pose_rotation(i)
		pose.call(clip, a.length - 0.0001)
		for i in sk.get_bone_count():
			var d := rad_to_deg((first[i] as Quaternion).angle_to(sk.get_bone_pose_rotation(i)))
			if d > worst_seam:
				worst_seam = d
				worst_clip = clip
	check(worst_seam < 1.0, "loops meet themselves at the wrap (worst %.2f deg, %s)" % [worst_seam, worst_clip])
	var worst_abd := 0.0
	for clip in ["limp_l", "limp_r"]:
		var a := lib.get_animation(clip)
		for k in 12:
			pose.call(clip, a.length * k / 12.0)
			var across := (sk.get_bone_global_pose(sk.find_bone("thigh_l")).origin - sk.get_bone_global_pose(sk.find_bone("thigh_r")).origin).normalized()
			for side in ["l", "r"]:
				var sh := sk.get_bone_global_pose(sk.find_bone("upperarm_" + side)).origin
				var el := sk.get_bone_global_pose(sk.find_bone("lowerarm_" + side)).origin
				var outward := (el - sh).normalized().dot(across * (1.0 if side == "l" else -1.0))
				worst_abd = maxf(worst_abd, rad_to_deg(asin(clampf(outward, -1, 1))))
	check(worst_abd < 25.0, "limping arms stay near the body (widest %.0f deg out)" % worst_abd)
	model.queue_free()


## Posture: standing and walking, the back is upright (the line from the hip joints to the base of the
## neck within a few degrees of its rest lean, as the CMU actors' are) and the standing face looks ahead.
## (CMU actors pitch their chest joint forward and straighten again at the neck joint; copying the chest
## joint alone leaned the character 3-5 deg forward, and one subject's head markers tipped the face 30 deg
## down.)
func _check_upright(lib: AnimationLibrary) -> void:
	var model: Node3D = (load("res://makehuman_male.glb") as PackedScene).instantiate()
	root.add_child(model)
	var sk: Skeleton3D = model.get_node("Armature/Skeleton3D")
	var ap := AnimationPlayer.new()
	model.add_child(ap)
	ap.add_animation_library("cmu", lib)
	var lean_of := func(pose_of: Callable) -> float:
		var hips: Vector3 = (pose_of.call("thigh_l") + pose_of.call("thigh_r")) * 0.5
		var v: Vector3 = (pose_of.call("neck_01") - hips).normalized()
		return rad_to_deg(atan2(v.z, v.y))     # + leaning forward (the rig faces +Z)
	var rest_lean: float = lean_of.call(func(b): return sk.get_bone_global_rest(sk.find_bone(b)).origin)
	var report := []
	var worst := 0.0
	var worst_face := 0.0
	for clip in ["idle", "idle_wait", "walk"]:
		var a := lib.get_animation(clip)
		var sum := 0.0
		for k in 12:
			ap.play("cmu/" + clip)
			ap.seek(a.length * k / 12.0, true)
			sk.force_update_all_bone_transforms()
			sum += lean_of.call(func(b): return sk.get_bone_global_pose(sk.find_bone(b)).origin) - rest_lean
			if clip != "walk":
				var hb := sk.get_bone_global_pose(sk.find_bone("head")).basis * sk.get_bone_global_rest(sk.find_bone("head")).basis.inverse()
				worst_face = maxf(worst_face, rad_to_deg(asin(-(hb * Vector3(0, 0, 1)).normalized().y)))
		var mean := sum / 12.0
		report.append("%s %+.1f" % [clip, mean])
		worst = maxf(worst, absf(mean))
	check(worst < 4.0, "standing and walking upright (back lean from rest: %s deg)" % ", ".join(report))
	check(worst_face < 25.0, "standing, the face looks ahead (at most %.0f deg down)" % worst_face)
	model.queue_free()
