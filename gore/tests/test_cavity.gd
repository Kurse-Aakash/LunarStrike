## Voxel wound cavities (GoreCavity): real holes torn through the body by each round.
##   godot --headless --path . -s res://gore/tests/test_cavity.gd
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


func bone_w(g: GoreComponent, name: String) -> Vector3:
	return g.skeleton.global_transform * g._pose(g.skeleton.find_bone(name)).origin


## A round at a bone from `from_dir` (world), through its hitbox, as the FPS rifle fires it.
func shoot(g: GoreComponent, bone: String, from_dir: Vector3, dmg := 55.0, sever := false) -> Dictionary:
	var at := bone_w(g, bone)
	var from := at + from_dir.normalized() * 1.0
	var q := PhysicsRayQueryParameters3D.create(from, at - from_dir.normalized() * 0.5, g.hitbox_layer)
	var hit := root.get_world_3d().direct_space_state.intersect_ray(q)
	if hit.is_empty():
		return {}
	var r := g.shoot(hit.position, -from_dir.normalized(), dmg, hit.collider, sever)
	r["entry_point"] = hit.position
	return r


func run() -> void:
	seed(4)
	var scene: Node = (load("res://fps/fps_demo.tscn") as PackedScene).instantiate()
	scene.animate_targets = false
	root.add_child(scene)
	current_scene = scene
	await frames(60)
	var g: GoreComponent = scene.targets[0]
	g.max_health = 100000.0
	g.health = 100000.0
	if g.medical and g.medical.state_changed.is_connected(g._on_medical_state):
		g.medical.state_changed.disconnect(g._on_medical_state)
	var fwd := (g.get_parent() as Node3D).global_basis.z

	# --- materials
	var flesh := 0
	var kept := 0
	for md in g._mesh_data:
		var mi: MeshInstance3D = md.mi
		for s in mi.mesh.get_surface_count():
			var m := mi.get_active_material(s)
			if m is ShaderMaterial and (m as ShaderMaterial).shader == GoreCavity.FLESH_SHADER:
				flesh += 1
			elif m is BaseMaterial3D and (m as BaseMaterial3D).transparency != BaseMaterial3D.TRANSPARENCY_DISABLED:
				kept += 1
	check(flesh >= 3 and kept >= 2, "opaque skin and clothing draw with the hole-cutting shader (%d), hair and eyes keep theirs (%d)" % [flesh, kept])
	var body_md: Dictionary = g._mesh_data[0]
	var base := GoreComponent._base_material(body_md.mi.get_active_material(0))
	check(base is BaseMaterial3D and g._surface_color(body_md.mi).r > 0.5, "the skin's own material and colour are kept behind it")

	# --- a round through the chest
	var cav := GoreCavity.of(g)
	var r := shoot(g, "spine_03", fwd)
	check(not r.is_empty(), "a round hits the chest")
	var t_main := cav.last_ms
	await frames(1)
	var waited := 0
	while not cav._pending.is_empty() and waited < 60:
		await frames(1)
		waited += 1
	check(cav.count() == 1 and waited < 30, "a cavity is carved (on a worker thread, in %d frame(s))" % waited)
	check(t_main < 2.0 and cav.last_fill_ms < 60.0, "cheap on the main thread: %.2f ms (the voxels %.1f ms on the worker)" % [t_main, cav.last_fill_ms])
	var entry: Vector3 = r.entry_point
	var dir := -fwd
	var mid := entry + dir * 0.08
	var off := entry + (fwd.cross(Vector3.UP).normalized()) * 0.15
	check(cav.removed_at(entry) > 0.5 and cav.removed_at(mid) > 0.5, "tissue is gone along the channel (entry %.2f, 8 cm in %.2f)" % [cav.removed_at(entry), cav.removed_at(mid)])
	check(cav.removed_at(off) < 0.1, "and not 15 cm to the side (%.2f)" % cav.removed_at(off))
	var sl: Dictionary = cav.slots[0]
	var proxy: Node3D = sl.get("proxy")
	check(proxy != null and proxy.get_parent() == g._get_attachment(int(sl.bone)), "its walls ride the struck bone (%s)" % g.skeleton.get_bone_name(int(sl.bone)))
	# the exit end is wider than the entry
	var length: float = (sl.box as Transform3D).basis.z.length() - 0.07
	var w_in := 0
	var w_out := 0
	var side := fwd.cross(Vector3.UP).normalized()
	for k in 40:
		var o := (k - 20) * 0.003
		if cav.removed_at(entry + dir * 0.01 + side * o) > 0.5:
			w_in += 1
		if cav.removed_at(entry + dir * (length - 0.01) + side * o) > 0.5:
			w_out += 1
	check(w_out > w_in * 1.5, "the hole opens toward the exit: %.1f cm across at the entry, %.1f at the exit" % [w_in * 0.3, w_out * 0.3])
	# the skin and overlay are told about it
	var fm: ShaderMaterial = (body_md.flesh as Array)[0]
	check(int(fm.get_shader_parameter("cav_count")) == 1 and (body_md.material as ShaderMaterial).get_shader_parameter("cav_atlas") != null,
			"the skin and the wound overlay cut it out")

	# --- the skin is cut against the box where its bone is now
	var xf: Array = fm.get_shader_parameter("cav_xf")
	var now: Transform3D = (xf[0] as Transform3D).affine_inverse()
	check(now.origin.distance_to((sl.box as Transform3D).origin) < 0.01, "the skin is cut where the cavity is now (%.3f m off)" % now.origin.distance_to((sl.box as Transform3D).origin))

	# --- a limb cut off takes its cavity walls with it
	shoot(g, "lowerarm_l", fwd)
	cav.flush()
	var arm_slot: Dictionary = cav.slots[1]
	check(arm_slot.get("proxy") != null and arm_slot.bone == g.skeleton.find_bone("lowerarm_l"), "a second cavity in the forearm")
	g.sever_region(&"arm_lower_l")
	check(arm_slot.get("proxy") == null, "cutting the forearm off takes its cavity walls with it")

	# --- a corpse shot again and again: the oldest cavities make way
	for i in 20:
		shoot(g, ["spine_02", "spine_03", "thigh_r", "upperarm_r"][i % 4], fwd.rotated(Vector3.UP, randf_range(-0.6, 0.6)))
	cav.flush()
	check(cav.slots.size() == GoreCavity.MAX and cav.count() == GoreCavity.MAX, "up to %d cavities a body, the oldest reused (%d)" % [GoreCavity.MAX, cav.count()])

	# --- off
	var g2: GoreComponent = scene.targets[1]
	g2.cavities = false
	var r2 := shoot(g2, "spine_03", (g2.get_parent() as Node3D).global_basis.z)
	check(not r2.is_empty() and not g2.has_meta("gore_cavity"), "with cavities off, no cavity")
	print("%d failure(s)" % fails)
	quit(1 if fails > 0 else 0)
