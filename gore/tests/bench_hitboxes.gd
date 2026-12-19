## Benchmark for the hitbox system: ray casts against the hitboxes, shot resolution (simple volumes
## vs anatomical triangles), a full shot with effects, and the per-frame cost of characters' hitboxes
## following an animated skeleton.
##   godot --headless --path . -s res://gore/tests/bench_hitboxes.gd      (CHARS=4 for the frame test)
extends SceneTree

const GLB := "res://makehuman_male.glb"

var world: Node3D
var plain: Array[Skeleton3D] = []


func _initialize() -> void:
	run.call_deferred()


func frames(n: int) -> void:
	for i in n:
		await process_frame


func spawn(pos: Vector3, with_gore := true) -> GoreComponent:
	var doc := GLTFDocument.new()
	var state := GLTFState.new()
	doc.append_from_file(ProjectSettings.globalize_path(GLB), state)
	var model: Node3D = doc.generate_scene(state)
	var holder := Node3D.new()
	world.add_child(holder)
	holder.add_child(model)
	holder.position = pos
	if not with_gore:
		plain.append(model.find_children("*", "Skeleton3D", true, false)[0])
		return null
	var g := GoreComponent.new()
	g.use_medical = true
	holder.add_child(g)
	return g


func ms(us: int, n: int) -> String:
	return "%.3f ms" % (us / 1000.0 / maxf(n, 1))


func run() -> void:
	world = Node3D.new()
	root.add_child(world)
	current_scene = world
	var t0 := Time.get_ticks_usec()
	var g := spawn(Vector3.ZERO)
	while not g._ready_done:
		await process_frame
	var t_setup := Time.get_ticks_usec() - t0
	t0 = Time.get_ticks_usec()
	GoreInternals.ensure(g)
	var t_ensure := Time.get_ticks_usec() - t0
	await frames(3)
	var vols: Array = g.get_meta("gore_volumes", [])
	print("character setup (meshes, hitboxes, topology): %s" % ms(t_setup, 1))
	print("internals + volumes, first shot only:         %s" % ms(t_ensure, 1))
	print("outer hitboxes: %d (%d capsules, %d boxes); inner volumes: %d cylinders, %d joint spheres, %d organ ellipsoids" % [
		g._hitbox_bodies.size(),
		g._hitbox_bodies.values().filter(func(b): return (b.get_child(0) as CollisionShape3D).shape is CapsuleShape3D).size(),
		g._hitbox_bodies.values().filter(func(b): return (b.get_child(0) as CollisionShape3D).shape is BoxShape3D).size(),
		vols.filter(func(v): return v.shape == "cylinder").size(), vols.filter(func(v): return v.kind == "joint").size(),
		vols.filter(func(v): return v.kind == "organ").size()])

	await frame_test(g)

	# Random lines through the body, front to back.
	var rng := RandomNumberGenerator.new()
	rng.seed = 11
	var box := AABB()
	var first := true
	for b in g._hitbox_bodies.values():
		var p: Vector3 = (b.get_child(0) as Node3D).global_position
		box = AABB(p, Vector3.ZERO) if first else box.expand(p)
		first = false
	var lines := []
	for i in 2000:
		var p := Vector3(rng.randf_range(box.position.x, box.end.x), rng.randf_range(box.position.y, box.end.y), 0.0)
		var d := Vector3(rng.randf_range(-0.3, 0.3), rng.randf_range(-0.2, 0.2), -1.0).normalized()
		lines.append([p - d * 0.6, p + d * 0.6, d])

	# 1. Ray cast against the hitbox layer (what the gun does first).
	var space := world.get_world_3d().direct_space_state
	var hits := 0
	t0 = Time.get_ticks_usec()
	for l in lines:
		var q := PhysicsRayQueryParameters3D.create(l[0], l[1], g.hitbox_layer)
		if not space.intersect_ray(q).is_empty():
			hits += 1
	print("\n1. ray cast vs the outer hitboxes:   %s per ray (%d of %d hit)" % [ms(Time.get_ticks_usec() - t0, lines.size()), hits, lines.size()])

	# 2. Resolving the inside: simple volumes vs anatomical triangles, on lines that hit the body (after
	# a warm-up pass: the first trace of each bone builds its triangle tree once).
	var body_lines := lines.filter(func(l): return not space.intersect_ray(PhysicsRayQueryParameters3D.create(l[0], l[1], g.hitbox_layer)).is_empty())
	for model in [0, 1]:
		g.internal_model = model
		for l in body_lines:
			GoreInternals.trace_segment(g, l[0], l[1])
	lines = body_lines
	for model in [0, 1]:
		g.internal_model = model
		var worst := 0
		var n_hits := 0
		t0 = Time.get_ticks_usec()
		for l in lines:
			var s := Time.get_ticks_usec()
			n_hits += GoreInternals.trace_segment(g, l[0], l[1]).size()
			worst = maxi(worst, Time.get_ticks_usec() - s)
		print("2. inside, %-10s %s per shot, worst %s (%.1f things hit per line)" % [
				["simple:", "anatomical:"][model], ms(Time.get_ticks_usec() - t0, lines.size()), ms(worst, 1), float(n_hits) / lines.size()])
	g.internal_model = 0

	# 3. The box exit (direct path end).
	var with_hit := []
	for l in lines:
		var h := space.intersect_ray(PhysicsRayQueryParameters3D.create(l[0], l[1], g.hitbox_layer))
		if not h.is_empty():
			with_hit.append([h, l[2]])
	t0 = Time.get_ticks_usec()
	for e in with_hit:
		g.hitbox_exit(e[0].collider, e[0].position, e[1])
	print("3. box exit (capsule / box maths):  %s per shot" % ms(Time.get_ticks_usec() - t0, with_hit.size()))

	# 4. A whole shot: resolution, wounds, fractures, fragments, blood, torn tissue, medical.
	g.enable_dismemberment = false
	g.medical.state_changed.disconnect(g._on_medical_state)
	var shot_t := []
	for i in 24:
		var e: Array = with_hit[(i * 37) % with_hit.size()]
		t0 = Time.get_ticks_usec()
		g.shoot(e[0].position, e[1], 45.0, e[0].collider)
		shot_t.append(Time.get_ticks_usec() - t0)
		await process_frame
	shot_t.sort()
	print("4. whole shot incl. effects:        median %s, slowest %s (of %d)" % [ms(shot_t[shot_t.size() / 2], 1), ms(shot_t[-1], 1), shot_t.size()])

	quit()


func animate(skels: Array, f: int) -> void:
	for sk in skels:
		var sb: int = sk.find_bone("spine_02")
		sk.set_bone_pose_rotation(sb, Quaternion(Vector3.RIGHT, sin(f * 0.1) * 0.2))
		var ua: int = sk.find_bone("upperarm_l")
		sk.set_bone_pose_rotation(ua, Quaternion(Vector3.FORWARD, sin(f * 0.13) * 0.5))


## Median process + physics time per frame, ms.
func measure(skels: Array) -> float:
	await frames(60)   # (let one-off work such as the gore system's prewarm finish)
	var t := PackedFloat32Array()
	for f in 120:
		animate(skels, f)
		await physics_frame
		t.append((Performance.get_monitor(Performance.TIME_PROCESS) + Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS)) * 1000.0)
	t.sort()
	return t[t.size() / 2]


## 5. Per frame, before any shot: N animated characters without the gore system, then with it (its
## hitboxes and volumes follow the bones every frame).
func frame_test(g: GoreComponent) -> void:
	var n := int(OS.get_environment("CHARS")) if OS.get_environment("CHARS") != "" else 4
	for i in n:
		spawn(Vector3(-2.0 - i * 1.5, 0, 3), false)
	await measure(plain)
	var base := await measure(plain)
	var chars: Array[GoreComponent] = [g]
	while chars.size() < n:
		var c := spawn(Vector3(chars.size() * 1.5, 0, 3))
		while not c._ready_done:
			await process_frame
		chars.append(c)
	for sk in plain:
		sk.get_parent().get_parent().queue_free()
	await frames(2)
	var skels := chars.map(func(c): return c.skeleton)
	await measure(skels)
	var withg := await measure(skels)
	# The same characters with their hitboxes (and inner volumes) taken out: what the hitboxes cost.
	var parked := []
	for c in chars:
		for body in c._hitbox_bodies.values():
			parked.append([body, body.get_parent()])
			body.get_parent().remove_child(body)
	var nohb := await measure(skels)
	for e in parked:
		e[1].add_child(e[0])
	print("5. per frame, %d animated characters (process + physics, median):" % n)
	print("     plain characters          %.3f ms" % base)
	print("     with the gore system      %.3f ms" % withg)
	print("     ... its hitboxes removed  %.3f ms  -> %d hitbox bodies following the bones cost ~%.3f ms" % [
			nohb, chars.reduce(func(a, c): return a + c._hitbox_bodies.size(), 0), withg - nohb])
	for i in range(1, chars.size()):
		chars[i].get_parent().queue_free()
	await frames(2)
