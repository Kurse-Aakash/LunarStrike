## Self-test: builds GoreDummy, adds GoreComponent, applies hits, severs limbs and checks the maths.
## Run:  godot --headless --path <project> -s res://gore/tests/test_gore.gd
## (set SHOTS=/some/dir and run without --headless to also save screenshots)
extends SceneTree

var fails := 0
var shots_dir := ""

func check(cond: bool, msg: String) -> void:
	if cond:
		print("PASS  ", msg)
	else:
		print("FAIL  ", msg)
		fails += 1


func _initialize() -> void:
	shots_dir = OS.get_environment("SHOTS")
	run.call_deferred()


func frames(n: int) -> void:
	for i in n:
		await process_frame


func physics(n: int) -> void:
	for i in n:
		await physics_frame


func snap(name: String) -> void:
	if shots_dir == "" or DisplayServer.get_name() == "headless":
		return
	await RenderingServer.frame_post_draw
	var img := root.get_viewport().get_texture().get_image()
	img.save_png(shots_dir.path_join(name + ".png"))


func run() -> void:
	var world := Node3D.new()
	world.name = "World"
	root.add_child(world)
	current_scene = world

	var ground := StaticBody3D.new()
	var gs := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(20, 0.2, 20)
	gs.shape = box
	gs.position = Vector3(0, -0.1, 0)
	ground.add_child(gs)
	var gm := MeshInstance3D.new()
	var pm := PlaneMesh.new()
	pm.size = Vector2(6, 6)
	var gmat := StandardMaterial3D.new()
	gmat.albedo_color = Color(0.6, 0.6, 0.62)
	pm.material = gmat
	gm.mesh = pm
	ground.add_child(gm)
	world.add_child(ground)

	var light := DirectionalLight3D.new()
	world.add_child(light)
	light.rotation_degrees = Vector3(-50, 30, 0)
	var env := WorldEnvironment.new()
	env.environment = Environment.new()
	env.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.environment.ambient_light_color = Color(0.5, 0.5, 0.55)
	env.environment.background_mode = Environment.BG_COLOR
	env.environment.background_color = Color(0.2, 0.22, 0.25)
	world.add_child(env)

	var cam := Camera3D.new()
	world.add_child(cam)
	cam.look_at_from_position(Vector3(0.6, 1.4, 1.6), Vector3(0.3, 1.2, 0))
	cam.current = true

	var character := Node3D.new()
	character.name = "Character"
	world.add_child(character)
	var built := GoreDummy.build_character(character)
	var skel: Skeleton3D = built[0]
	var mi: MeshInstance3D = built[1]
	var rest_verts: PackedVector3Array = built[2]

	var gore := GoreComponent.new()
	gore.max_health = 1000.0
	character.add_child(gore)
	var died := [false]
	gore.died.connect(func(): died[0] = true)
	await frames(3)

	# --- classification
	check(GoreComponent.classify_bone("upperarm_l") == ["arm_upper", "l", false], "classify upperarm_l")
	check(GoreComponent.classify_bone("mixamorig:LeftForeArm")[0] == "arm_lower", "classify mixamo forearm")
	check(GoreComponent.classify_bone("mixamorig:LeftArm")[0] == "arm_upper", "classify mixamo arm")
	check(GoreComponent.classify_bone("mixamorig:RightLeg") == ["leg_lower", "r", false], "classify mixamo leg")
	check(GoreComponent.classify_bone("upperleg01.L") == ["leg_upper", "l", false], "classify MakeHuman default upperleg")
	check(GoreComponent.classify_bone("lowerarm_twist_01_l")[2] == true, "twist bones excluded")
	check(GoreComponent.classify_bone("index_01_l")[2] == true, "finger excluded")

	# --- setup
	var regions := gore.get_regions()
	regions.sort()
	print("Regions: ", regions)
	for r in ["head", "neck", "torso", "arm_upper_l", "arm_lower_l", "hand_l", "leg_upper_r", "foot_r"]:
		check(regions.has(StringName(r)), "region %s exists" % r)
	check(mi.mesh.surface_get_format(0) & Mesh.ARRAY_FORMAT_CUSTOM0, "CUSTOM0 baked")
	check(mi.material_overlay is ShaderMaterial, "overlay applied")
	var lower_b := skel.find_bone("lowerarm_l")
	var hb: StaticBody3D = gore._hitbox_bodies.get(lower_b)
	check(hb != null, "lowerarm_l hitbox exists")
	if hb:
		var cap: CapsuleShape3D = (hb.get_child(0) as CollisionShape3D).shape
		print("lowerarm_l capsule r=%.3f h=%.3f" % [cap.radius, cap.height])
		check(absf(cap.radius - 0.044) < 0.01, "capsule radius matches mesh (~0.04)")
		check(cap.height > 0.2 and cap.height < 0.35, "capsule height matches bone length")

	await snap("01_clean")

	# --- pose the arm and verify hit -> rest-space mapping
	var ua := skel.find_bone("upperarm_l")
	skel.set_bone_pose_rotation(ua, skel.get_bone_rest(ua).basis.get_rotation_quaternion() * Quaternion(Vector3(0, 0, 1), deg_to_rad(-70)))
	await physics(3)
	# Take a rest vertex fully weighted to lowerarm_l (middle ring) and skin it on the CPU.
	var bind_i: int = gore._mesh_data[0].bone_bind[lower_b]
	var bind: Transform3D = gore._mesh_data[0].binds[bind_i]
	var test_rest := Vector3()
	for v in rest_verts:
		if absf(v.x - 0.59) < 0.02 and v.z > 0.035:
			test_rest = v
			break
	var world_pt := mi.global_transform * skel.get_bone_global_pose(lower_b) * bind * test_rest
	print("rest vertex ", test_rest, " -> posed world ", world_pt)
	check(world_pt.distance_to(test_rest) > 0.1, "arm actually moved")

	# Raycast at the posed point to make sure hitboxes follow the pose.
	var space := skel.get_world_3d().direct_space_state
	var from := world_pt + Vector3(0, 0, 1.0)
	var q := PhysicsRayQueryParameters3D.create(from, world_pt - Vector3(0, 0, 0.2), gore.hitbox_layer)
	var hit := space.intersect_ray(q)
	check(not hit.is_empty() and hit.collider.get_meta("gore_bone") == lower_b, "raycast hits posed lowerarm_l hitbox")

	gore.apply_hit(world_pt, Vector3(0, 0, 1), 20.0, GoreComponent.WoundType.BULLET, hit.get("collider"))
	var w: Dictionary = gore._mesh_data[0].wounds[0]
	print("wound rest pos ", w.pos, " expected ", test_rest)
	check((w.pos as Vector3).distance_to(test_rest) < 0.001, "hit maps back to rest pose exactly")
	var drip: Vector3 = w.drip
	var expect_drip := (bind.affine_inverse() * skel.get_bone_global_pose(lower_b).affine_inverse()).basis * Vector3.DOWN
	check(drip.distance_to(expect_drip.normalized()) < 0.001, "drip direction = world down at hit time")

	# Slash on the torso, blunt on the head.
	var torso_pt := Vector3(0, 1.25, 0.15)
	gore.apply_hit(torso_pt, Vector3(0, 0, 1), 30.0, GoreComponent.WoundType.SLASH, null, Vector3(1, -0.3, 0))
	gore.apply_hit(Vector3(0.0, 1.65, 0.1), Vector3(0, 0, 1), 15.0, GoreComponent.WoundType.BLUNT)
	check(gore._mesh_data[0].wounds.size() == 3, "3 wounds stored")
	check(absf(gore.health - (1000.0 - 81.5)) < 0.01, "health reduced by region multipliers (%.1f)" % gore.health)

	await physics(30)
	await snap("02_wounds")
	var cam_t := cam.global_transform
	cam.look_at_from_position(Vector3(0.45, 1.25, 0.75), Vector3(0.2, 1.15, 0))
	await physics(240)
	await snap("02c_wounds_close_4s")
	cam.global_transform = cam_t
	await frames(60)
	await physics(60)

	var splats := world.find_children("*", "Decal", true, false) + world.find_children("*", "MeshInstance3D", true, false).filter(func(m): return m.mesh is QuadMesh)
	check(splats.size() >= 1, "floor splat decals spawned (%d)" % splats.size())

	# --- dismember: forearm via damage
	var before := world.get_child_count()
	for i in 4:
		gore.apply_hit(world_pt, Vector3(0, 0, 1), 20.0, GoreComponent.WoundType.SLASH, hit.get("collider"))
	check(gore._severed.has(lower_b), "forearm severed by damage")
	var pieces := world.find_children("*", "RigidBody3D", true, false)
	check(pieces.size() == 1, "one severed piece spawned")
	if pieces.size() > 0:
		var pmi := pieces[0].find_children("*", "MeshInstance3D", false, false)
		var tri := 0
		for m in pmi:
			if (m as MeshInstance3D).material_overlay is ShaderMaterial:
				tri += (m as MeshInstance3D).mesh.surface_get_array_index_len(0) / 3
		print("severed piece triangles: ", tri)
		check(tri > 100, "piece has the forearm + hand triangles")
	check(not gore._hitbox_bodies.has(skel.find_bone("hand_l")), "hand hitbox removed with forearm")
	var xs: Dictionary = gore._cross_section(lower_b, -1.0)
	check(not xs.is_empty(), "elbow cross-section measured")
	if not xs.is_empty():
		var rmax := 0.0
		var rmin := INF
		for r in (xs.radii as PackedFloat32Array):
			rmax = maxf(rmax, r)
			rmin = minf(rmin, r)
		print("piece cap radius %.4f..%.4f (forearm surface radius 0.040)" % [rmin, rmax])
		check(rmax < 0.04 and rmin > 0.035, "piece cap fits inside the forearm surface")
	await frames(2)
	var ua_b := skel.find_bone("upperarm_l")
	check(gore._bones.has(ua_b) and not gore._bones.has(lower_b), "body keeps the humerus, forearm bones moved to the piece")
	var piece_bones := 0
	var piece_stubs := 0
	for pc in world.find_children("*", "RigidBody3D", true, false):
		for m in pc.find_children("*", "MeshInstance3D", false, false):
			if (m as MeshInstance3D).material_override == GoreBones.bone_material():
				piece_bones += 1
			elif (m as MeshInstance3D).material_override == GoreBones._stub_mat:
				piece_stubs += 1
	check(piece_bones >= 2, "severed piece carries its bones (%d)" % piece_bones)
	check(piece_stubs == 2, "radius and ulna stick out of the piece (%d stubs)" % piece_stubs)
	var stump_stubs := 0
	for m in gore._get_attachment(ua_b).find_children("*", "MeshInstance3D", false, false):
		if (m as MeshInstance3D).material_override == GoreBones._stub_mat:
			stump_stubs += 1
	check(stump_stubs == 1, "humerus sticks out of the stump")
	# Cut triangles are collapsed to a point (not deleted), so count the ones that still have area.
	var idx_after: PackedInt32Array = (mi.mesh as ArrayMesh).surface_get_arrays(0)[Mesh.ARRAY_INDEX]
	var tris_after := 0
	for t in range(0, idx_after.size() - 2, 3):
		if not (idx_after[t] == idx_after[t + 1] and idx_after[t + 1] == idx_after[t + 2]):
			tris_after += 1
	print("body triangles after forearm sever: ", tris_after)
	check(tris_after < 4800 and tris_after > 3000, "forearm + hand triangles removed from the body")


	# Severing the parent afterwards should still work and add an elbow cap on the piece.
	gore.sever_region(&"arm_upper_l", Vector3(1, 0, 0))
	pieces = world.find_children("*", "RigidBody3D", true, false)
	check(pieces.size() == 2, "upper arm severed as a second piece")
	var n_pieces_before_r := pieces.size()

	# Cut the right hand, then the right forearm: nothing skinned to either may stay on the body.
	gore.sever_region(&"hand_r")
	gore.sever_region(&"arm_lower_r")
	var sub := gore._collect_subtree(skel.find_bone("lowerarm_r"))
	var left_over := 0
	for md in gore._mesh_data:
		for surf in md.surfaces:
			var idx: PackedInt32Array = surf.indices
			var bns: PackedInt32Array = surf.bones
			var wts: PackedFloat32Array = surf.weights
			for t in range(0, idx.size() - 2, 3):
				var all_limb := true
				for k3 in 3:
					var vi := idx[t + k3]
					var lw := 0.0
					for k in 4:
						if sub.has(md.bind_bone[bns[vi * 4 + k]]):
							lw += wts[vi * 4 + k]
					if lw < 0.5:
						all_limb = false
				if all_limb and idx[t] != idx[t + 1]:
					left_over += 1
	check(left_over == 0, "hand then forearm: no limb triangles left on the body (%d)" % left_over)

	# Already-severed regions are ignored.
	gore.sever_region(&"hand_l")
	check(world.find_children("*", "RigidBody3D", true, false).size() == n_pieces_before_r + 2, "no double sever")

	skel.set_bone_pose_rotation(ua, skel.get_bone_rest(ua).basis.get_rotation_quaternion())
	cam.look_at_from_position(Vector3(0.9, 1.3, 1.9), Vector3(0.2, 0.9, 0))
	await physics(40)
	await snap("03_severed")

	# --- headshot kills
	for i in 3:
		gore.apply_hit(Vector3(0, 1.62, 0.1), Vector3(0, 0, 1), 40.0, GoreComponent.WoundType.BULLET)
	check(died[0], "died signal fired on decapitation")
	check(gore._severed.has(skel.find_bone("head")), "head severed after heavy head damage")
	await physics(60)
	cam.look_at_from_position(Vector3(1.2, 1.4, 2.2), Vector3(0.1, 0.8, 0))
	await physics(30)
	await snap("04_final")

	print("\n%d failure(s)" % fails)
	quit(1 if fails > 0 else 0)
