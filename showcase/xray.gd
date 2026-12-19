## X-ray view: makes the character's meshes see-through and draws every bone as an
## octahedral bone shape (like Blender's), on top of everything, in the skeleton's live pose.
extends MeshInstance3D

var skel: Skeleton3D
var _len := {}
var _im := ImmediateMesh.new()


func setup(skeleton: Skeleton3D) -> void:
	skel = skeleton
	mesh = _im
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.vertex_color_use_as_albedo = true
	m.no_depth_test = true
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	m.render_priority = 10
	material_override = m
	for b in skel.get_bone_count():
		var kids := skel.get_bone_children(b)
		var l := 0.06
		if kids.size() > 0:
			l = skel.get_bone_rest(kids[0]).origin.length()
		_len[b] = maxf(l, 0.02)
	if OS.get_environment("XRAY_STICKS") != "":
		skel.skeleton_updated.connect(_redraw)
	# See-through meshes.
	for n in skel.find_children("*", "MeshInstance3D", true, false):
		var mi := n as MeshInstance3D
		if mi == self or String(mi.name).begins_with("Bone_"):
			continue
		for si in mi.mesh.get_surface_count():
			var src := mi.get_active_material(si) as BaseMaterial3D
			var g := StandardMaterial3D.new()
			g.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
			g.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
			g.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
			g.cull_mode = BaseMaterial3D.CULL_DISABLED
			var c := Color(0.55, 0.75, 1.0, 0.07) if String(mi.name).to_lower() == "body" else Color(0.6, 0.7, 0.9, 0.05)
			g.albedo_color = c
			mi.set_surface_override_material(si, g)


func _redraw() -> void:
	_im.clear_surfaces()
	_im.surface_begin(Mesh.PRIMITIVE_TRIANGLES)
	for b in skel.get_bone_count():
		var pose := skel.get_bone_global_pose(b)
		if pose.basis.get_scale().x < 0.01:
			continue  # collapsed (severed) bone
		if skel.get_bone_name(b).to_lower() == "root":
			continue
		var l: float = _len[b]
		var x := pose.basis.x.normalized()
		var z := pose.basis.z.normalized()
		var h := pose.origin
		var y := pose.basis.y.normalized()
		# Point at the first child's joint when there is one (that's where the bone really ends).
		var kids := skel.get_bone_children(b)
		if kids.size() > 0:
			var cp := skel.get_bone_global_pose(kids[0])
			if cp.basis.get_scale().x > 0.01 and cp.origin.distance_to(h) > 0.005:
				y = (cp.origin - h).normalized()
				l = cp.origin.distance_to(h)
				x = y.cross(pose.basis.z).normalized()
				z = x.cross(y).normalized()
		var t := h + y * l
		var mid := h + y * l * 0.15
		var w := l * 0.1
		var ring := [mid + x * w, mid + z * w, mid - x * w, mid - z * w]
		var name := skel.get_bone_name(b).to_lower()
		var col := Color(1.0, 0.85, 0.35, 0.9)
		if name.ends_with("_l"):
			col = Color(0.45, 1.0, 0.55, 0.9)
		elif name.ends_with("_r"):
			col = Color(1.0, 0.5, 0.45, 0.9)
		for i in 4:
			var a: Vector3 = ring[i]
			var c: Vector3 = ring[(i + 1) % 4]
			var shade := 0.75 + 0.25 * float(i % 2)
			_tri(h, a, c, Color(col.r * shade, col.g * shade, col.b * shade, col.a))
			_tri(t, c, a, Color(col.r * shade * 0.85, col.g * shade * 0.85, col.b * shade * 0.85, col.a))
	_im.surface_end()


func _tri(a: Vector3, b: Vector3, c: Vector3, col: Color) -> void:
	for p in [a, b, c]:
		_im.surface_set_color(col)
		_im.surface_add_vertex(skel.global_transform * p)
