## Compiles the gore effects' shaders before they're needed: draws one tiny copy of every effect
## material (blood drops, mist, tissue fragments, torn tissue, organ damage, kill cam cutaway and
## x-ray skin, floor splats, fracture surfaces) just in front of the camera for a couple of frames.
## The first shot then doesn't stall while the GPU builds those pipelines.
class_name GoreWarmup
extends RefCounted

static var _done := false
static var _warmed := {}   # material instance ids already drawn in the severed-piece vertex format


static func warm(gore: GoreComponent) -> void:
	var cam := gore.get_viewport().get_camera_3d() if gore.is_inside_tree() else null
	if cam == null:
		return
	var holder := Node3D.new()
	holder.name = "GoreWarmup"
	cam.add_child(holder)
	holder.position = Vector3(0, 0, -(cam.near + 0.05))
	holder.scale = Vector3.ONE * 0.001
	var meshes := []
	# This character's materials as a severed piece draws them (unskinned, no tangents), with the
	# wound overlay on top, plus the stump's cap and bone-stub materials.
	var piece_mesh := _piece_format_mesh()
	for md in gore._mesh_data:
		for surf in md.surfaces:
			var m: Material = surf.material
			if m and not _warmed.has(m.get_instance_id()):
				_warmed[m.get_instance_id()] = true
				var mi := MeshInstance3D.new()
				mi.mesh = piece_mesh
				mi.material_override = m
				mi.material_overlay = md.material
				holder.add_child(mi)
	var colored := _colored_mesh()
	for m in [gore.cap_material(), GoreBones.stub_material()]:
		if not _warmed.has(m.get_instance_id()):
			_warmed[m.get_instance_id()] = true
			meshes.append([colored, m])
	if _done:
		_finish_warm(gore, holder, meshes)
		return
	_done = true
	GoreTearout._ensure_meshes()
	var tear := ShaderMaterial.new()
	tear.shader = GoreTearout.SHADER
	meshes.append([GoreTearout._exit_meshes[0], tear])
	var organ := ShaderMaterial.new()
	organ.shader = GoreInternals.DAMAGE_SHADER
	var bone_cut := ShaderMaterial.new()
	bone_cut.shader = load(GoreInternals.BONE_CUT_SHADER_PATH)
	var skin := ShaderMaterial.new()
	skin.shader = GoreKillCam.SKIN_SHADER
	var wall := ShaderMaterial.new()
	wall.shader = GoreCavity.WALL_SHADER
	var box := BoxMesh.new()
	for m in [organ, bone_cut, skin, wall, GoreInternals.inner_material(), GoreBones.bone_material(), GoreBones.cartilage_material()]:
		meshes.append([box, m])
	_add(holder, meshes)
	# Particle emitters (multimesh pipelines) of each blood type, and a floor splat.
	var blood := GoreBlood.of(gore)
	for p in [blood._drops(1, 0.2, 0.0, 0.0, 0.0, 1.0, 1.0), blood._drops(1, 0.2, 0.0, 0.0, 0.0, 1.0, 1.0, true),
			blood._mist(1, 0.2, 0.0, 0.0, 0.0, 1.0), blood._chunks(1, 0.2, 0.0, 0.0, 0.0)]:
		p.gravity = Vector3.ZERO
		holder.add_child(p)
		p.emitting = true
	gore._spawn_floor_splat(cam.global_position + (-cam.global_basis.z) * 0.5, 0.1, 0.0, 0.001)
	_finish_warm(gore, holder, [])


static func _add(holder: Node3D, meshes: Array) -> void:
	for e in meshes:
		var mi := MeshInstance3D.new()
		mi.mesh = e[0]
		mi.material_override = e[1]
		holder.add_child(mi)


static func _finish_warm(gore: GoreComponent, holder: Node3D, meshes: Array) -> void:
	_add(holder, meshes)
	# A few frames is enough for the draws to be submitted.
	var tree := gore.get_tree()
	await tree.process_frame
	await tree.process_frame
	await tree.process_frame
	if is_instance_valid(holder):
		holder.queue_free()


## A triangle in the vertex format severed pieces use: position, normal, UV and CUSTOM0 (RGBA float).
static func _piece_format_mesh() -> ArrayMesh:
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = PackedVector3Array([Vector3.ZERO, Vector3.RIGHT, Vector3.UP])
	arrays[Mesh.ARRAY_NORMAL] = PackedVector3Array([Vector3.BACK, Vector3.BACK, Vector3.BACK])
	arrays[Mesh.ARRAY_TEX_UV] = PackedVector2Array([Vector2.ZERO, Vector2.RIGHT, Vector2.UP])
	var c := PackedFloat32Array()
	c.resize(12)
	arrays[Mesh.ARRAY_CUSTOM0] = c
	var am := ArrayMesh.new()
	am.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays, [], {},
			Mesh.ARRAY_CUSTOM_RGBA_FLOAT << Mesh.ARRAY_FORMAT_CUSTOM0_SHIFT)
	return am


## A triangle with vertex colours and normals (the stump cap and bone-stub format).
static func _colored_mesh() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for v in [Vector3.ZERO, Vector3.RIGHT, Vector3.UP]:
		st.set_color(Color.RED)
		st.add_vertex(v)
	st.generate_normals()
	return st.commit()
