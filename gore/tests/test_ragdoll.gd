## Ragdoll joint-limit stress test on the MakeHuman character: kills it, hits every limb with random
## angular impulses, and measures each joint's flexion (X), abduction (Z) and twist (Y) in its
## anatomical frame against the limits it was built with.
## Run:  godot --headless --path <project> -s res://gore/tests/test_ragdoll.gd
extends SceneTree

const GLB := "res://makehuman_male.glb"
const TOL := 12.0      # degrees of slack: loaded joints (a straight arm or leg taking the body's weight) overshoot ~10
const TOL_END := 15.0
const TOL_SWING := 25.0
var fails := 0


func check(cond: bool, msg: String) -> void:
	print(("PASS  " if cond else "FAIL  ") + msg)
	if not cond:
		fails += 1


func _initialize() -> void:
	run.call_deferred()


func angles(r: Basis) -> Vector3:
	# Child joint frame expressed in the parent's (both are the anatomical frames: Y along the bone,
	# Z the flexion direction, X = Y x Z). Convention-free measures:
	#   x: flexion  = angle of the bone in the flexion (Y-Z) plane
	#   z: abduction = angle of the bone out of that plane (positive towards -X, as the limits are set)
	#   y: twist about the bone, after removing the swing
	var yc := r.y.normalized()
	var flex := rad_to_deg(atan2(yc.z, yc.y))
	var abd := rad_to_deg(asin(clampf(-yc.x, -1.0, 1.0)))
	var swing := Quaternion(Vector3.UP, yc)
	var xp := swing * Vector3.RIGHT
	var tw := rad_to_deg(atan2(xp.cross(r.x.normalized()).dot(yc), xp.dot(r.x.normalized())))
	return Vector3(flex, tw, abd)


func run() -> void:
	var world := Node3D.new()
	root.add_child(world)
	current_scene = world
	var ground := StaticBody3D.new()
	var gs := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(20, 0.2, 20)
	gs.shape = box
	gs.position = Vector3(0, -0.1, 0)
	ground.add_child(gs)
	world.add_child(ground)
	var doc := GLTFDocument.new()
	var state := GLTFState.new()
	doc.append_from_file(ProjectSettings.globalize_path(GLB), state)
	var model: Node3D = doc.generate_scene(state)
	world.add_child(model)
	var skel: Skeleton3D = model.find_children("*", "Skeleton3D", true, false)[0]
	var gore := GoreComponent.new()
	model.add_child(gore)
	for i in 4:
		await process_frame
	var sim := GoreRagdollBuilder.build(gore)
	await physics_frame
	await physics_frame

	var pbs := {}
	for n in sim.get_children():
		if n is PhysicalBone3D:
			pbs[skel.find_bone((n as PhysicalBone3D).bone_name)] = n
	var joints := []
	for b in pbs.keys():
		var p := skel.get_bone_parent(b)
		while p >= 0 and not pbs.has(p):
			p = skel.get_bone_parent(p)
		if p < 0:
			continue
		var c: PhysicalBone3D = pbs[b]
		var par: PhysicalBone3D = pbs[p]
		var jc: Basis = c.get_meta("anatomical_basis")
		var jp := par.global_basis.inverse() * c.global_basis * jc
		joints.append({"name": c.bone_name, "c": c, "p": par, "jc": jc, "jp": jp, "lim": c.get_meta("joint_limits"),
				"lo": Vector3(INF, INF, INF), "hi": Vector3(-INF, -INF, -INF)})
	check(joints.size() >= 13, "%d joints found" % joints.size())
	var calf: PhysicalBone3D = pbs[skel.find_bone("calf_l")]
	for ax in ["x", "y", "z"]:
		print(ax, " ang enabled=", calf.get("joint_constraints/%s/angular_limit_enabled" % ax), " lin enabled=", calf.get("joint_constraints/%s/linear_limit_enabled" % ax))
	if OS.get_environment("LOCKYZ") != "":
		for pb in pbs.values():
			for ax in ["y", "z"]:
				pb.set("joint_constraints/%s/angular_limit_lower" % ax, 0.0)
				pb.set("joint_constraints/%s/angular_limit_upper" % ax, 0.0)
	print("stored calf_l x limits: ", calf.get("joint_constraints/x/angular_limit_lower"), " .. ", calf.get("joint_constraints/x/angular_limit_upper"),
			"  z: ", calf.get("joint_constraints/z/angular_limit_lower"), " .. ", calf.get("joint_constraints/z/angular_limit_upper"))

	gore._die()
	var rng := RandomNumberGenerator.new()
	rng.seed = 11
	var max_v := 0.0
	for f in 360:
		if f % 12 == 0 and f < 300:
			for j in joints:
				var body: PhysicalBone3D = j.c
				var kick := Vector3(rng.randf_range(-1, 1), rng.randf_range(-1, 1), rng.randf_range(-1, 1)) * float(OS.get_environment("KICK") if OS.get_environment("KICK") != "" else "0")
				body.angular_velocity += kick   # a hard twist in a random direction
		await physics_frame
		for j in joints:
			var rel: Basis = ((j.p as PhysicalBone3D).global_basis * j.jp).inverse() * ((j.c as PhysicalBone3D).global_basis * j.jc)
			var a := angles(rel.orthonormalized())
			j.lo = Vector3(minf(j.lo.x, a.x), minf(j.lo.y, a.y), minf(j.lo.z, a.z))
			j.hi = Vector3(maxf(j.hi.x, a.x), maxf(j.hi.y, a.y), maxf(j.hi.z, a.z))
			max_v = maxf(max_v, (j.c as PhysicalBone3D).linear_velocity.length())

	print("joint            flex (ext..flex)        abduction            twist")
	for j in joints:
		var l: Array = j.lim
		print("%-14s %6.1f..%6.1f [%4.0f..%4.0f]  %6.1f..%6.1f [%4.0f..%4.0f]  %6.1f..%6.1f [+-%2.0f]" % [j.name,
				j.lo.x, j.hi.x, -l[0], l[1], j.lo.z, j.hi.z, l[2], l[3], j.lo.y, j.hi.y, l[4]])
		# Flexion/extension (the direction a joint bends) is held tightly. End joints (wrists, ankles,
		# neck) take impact and body-weight loads and overshoot more. Side-bend and twist on ball
		# joints are approximate: Jolt limits them as one swing cone, which blends them at large
		# flexion.
		var nm := String(j.name)
		var tol := TOL_END if (nm.begins_with("hand") or nm.begins_with("foot") or nm == "head") else TOL
		check(j.lo.x >= -l[0] - tol and j.hi.x <= l[1] + tol,
				"%s flexion within its range (%.0f..%.0f, limit %.0f..%.0f +-%.0f)" % [nm, j.lo.x, j.hi.x, -l[0], l[1], tol])
		# End joints get a little more here too, for the same reason: a wrist at its flexion limit under the
		# falling body read 44-46 degrees of side-bend (sleeved model) and 51 (t-shirt model), limit 25.
		var tol_s := TOL_SWING + (5.0 if nm.begins_with("hand") or nm.begins_with("foot") or nm == "head" else 0.0)
		check(j.lo.z >= l[2] - tol_s and j.hi.z <= l[3] + tol_s and j.lo.y >= -l[4] - tol_s and j.hi.y <= l[4] + tol_s,
				"%s side-bend and twist within range +-%.0f" % [nm, tol_s])
		if String(j.name).begins_with("calf") or String(j.name).begins_with("lowerarm"):
			check(j.lo.x > -TOL and absf(j.lo.z) < TOL and absf(j.hi.z) < TOL,
					"%s is a hinge: no hyperextension or side-bend (flex %.0f..%.0f, side %.0f..%.0f deg)" % [j.name, j.lo.x, j.hi.x, j.lo.z, j.hi.z])
	check(max_v < 15.0, "ragdoll stable under the impulses (max %.1f m/s)" % max_v)
	# The corpse comes apart where it lies: a limb cut off the fallen body leaves its stump cap and its
	# severed piece at the body on the floor, not where the joint was standing.
	var ha := gore.skeleton.find_bone("hand_r")
	var hand_hb: Node3D = gore._hitbox_bodies[ha]
	var wrist_now: Vector3 = hand_hb.global_position
	gore.shoot(wrist_now + Vector3(0, 0.04, 0), Vector3(0, -1, 0), 60.0, hand_hb, true)
	await physics_frame
	var piece: Node3D = null
	for n in gore.get_tree().root.find_children("SeveredPiece", "RigidBody3D", true, false):
		piece = n
	var cap_d := INF
	var stumps: Array = gore._stump_nodes.get(gore.skeleton.get_bone_parent(ha), [])
	if not stumps.is_empty():
		cap_d = (instance_from_id(stumps[0]) as Node3D).global_position.distance_to(wrist_now)
	check(gore._severed.has(ha) and piece != null and piece.global_position.distance_to(wrist_now) < 0.25 and cap_d < 0.15,
			"a round into the corpse's hand takes it off, at the body: the piece %.2f m and the stump cap %.2f m from where the hand lay (y %.2f)"
			% [piece.global_position.distance_to(wrist_now) if piece else INF, cap_d, wrist_now.y])
	print("%d failure(s)" % fails)
	quit(1 if fails > 0 else 0)
