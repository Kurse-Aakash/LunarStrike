## A simple procedural skinned "mannequin" with MPFB game_engine bone names.
## Used by the demo scene and the self-test so you can try the gore system
## before importing your own character.
class_name GoreDummy
extends RefCounted

# bone name, parent, head position, tail position, radius
const BONES := [
	["root", "", Vector3(0, 0, 0), Vector3(0, 0.1, 0), 0.0],
	["pelvis", "root", Vector3(0, 0.95, 0), Vector3(0, 1.1, 0), 0.14],
	["spine_01", "pelvis", Vector3(0, 1.1, 0), Vector3(0, 1.4, 0), 0.15],
	["neck_01", "spine_01", Vector3(0, 1.4, 0), Vector3(0, 1.5, 0), 0.05],
	["head", "neck_01", Vector3(0, 1.5, 0), Vector3(0, 1.75, 0), 0.1],
	["clavicle_l", "spine_01", Vector3(0.05, 1.38, 0), Vector3(0.18, 1.38, 0), 0.06],
	["upperarm_l", "clavicle_l", Vector3(0.18, 1.38, 0), Vector3(0.46, 1.38, 0), 0.05],
	["lowerarm_l", "upperarm_l", Vector3(0.46, 1.38, 0), Vector3(0.72, 1.38, 0), 0.04],
	["hand_l", "lowerarm_l", Vector3(0.72, 1.38, 0), Vector3(0.82, 1.38, 0), 0.035],
	["index_01_l", "hand_l", Vector3(0.82, 1.38, 0), Vector3(0.88, 1.38, 0), 0.01],
	["clavicle_r", "spine_01", Vector3(-0.05, 1.38, 0), Vector3(-0.18, 1.38, 0), 0.06],
	["upperarm_r", "clavicle_r", Vector3(-0.18, 1.38, 0), Vector3(-0.46, 1.38, 0), 0.05],
	["lowerarm_r", "upperarm_r", Vector3(-0.46, 1.38, 0), Vector3(-0.72, 1.38, 0), 0.04],
	["hand_r", "lowerarm_r", Vector3(-0.72, 1.38, 0), Vector3(-0.82, 1.38, 0), 0.035],
	["thigh_l", "pelvis", Vector3(0.1, 0.95, 0), Vector3(0.1, 0.5, 0), 0.075],
	["calf_l", "thigh_l", Vector3(0.1, 0.5, 0), Vector3(0.1, 0.08, 0), 0.055],
	["foot_l", "calf_l", Vector3(0.1, 0.08, 0), Vector3(0.1, 0.03, 0.15), 0.04],
	["thigh_r", "pelvis", Vector3(-0.1, 0.95, 0), Vector3(-0.1, 0.5, 0), 0.075],
	["calf_r", "thigh_r", Vector3(-0.1, 0.5, 0), Vector3(-0.1, 0.08, 0), 0.055],
	["foot_r", "calf_r", Vector3(-0.1, 0.08, 0), Vector3(-0.1, 0.03, 0.15), 0.04],
]


static func bone_basis(head: Vector3, tail: Vector3) -> Basis:
	var y := (tail - head).normalized()
	var ref := Vector3.FORWARD if absf(y.dot(Vector3.FORWARD)) < 0.9 else Vector3.RIGHT
	var x := ref.cross(y).normalized()
	var z := x.cross(y).normalized()
	return Basis(x, y, z)


static func build_character(parent: Node3D) -> Array:
	var skel := Skeleton3D.new()
	skel.name = "Skeleton3D"
	parent.add_child(skel)
	var globals := {}
	for bd in BONES:
		var idx := skel.add_bone(bd[0])
		var g := Transform3D(bone_basis(bd[2], bd[3]), bd[2])
		globals[bd[0]] = g
		var local := g
		if bd[1] != "":
			skel.set_bone_parent(idx, skel.find_bone(bd[1]))
			local = (globals[bd[1]] as Transform3D).affine_inverse() * g
		skel.set_bone_rest(idx, local)
	skel.reset_bone_poses()

	var verts := PackedVector3Array()
	var normals := PackedVector3Array()
	var uvs := PackedVector2Array()
	var bones := PackedInt32Array()
	var weights := PackedFloat32Array()
	var idx_arr := PackedInt32Array()
	var skin := Skin.new()
	for i in skel.get_bone_count():
		skin.add_named_bind(skel.get_bone_name(i), skel.get_bone_global_rest(i).affine_inverse())
	var segs := 16
	var rings := 8
	for bd in BONES:
		var r: float = bd[4]
		if r <= 0.0:
			continue
		var b := skel.find_bone(bd[0])
		var p := skel.get_bone_parent(b)
		var basis := bone_basis(bd[2], bd[3])
		var base := verts.size()
		for ri in rings + 1:
			var t := float(ri) / rings
			var c: Vector3 = (bd[2] as Vector3).lerp(bd[3], t)
			for si in segs:
				var a := TAU * si / segs
				var n := basis.x * cos(a) + basis.z * sin(a)
				verts.append(c + n * r)
				normals.append(n)
				uvs.append(Vector2(float(si) / segs, t))
				# blend into parent near the joint
				var wp := clampf(0.5 - t * 4.0, 0.0, 0.5) if p >= 0 and BONES[p][4] > 0.0 else 0.0
				bones.append_array([b, p if p >= 0 else 0, 0, 0])
				weights.append_array([1.0 - wp, wp, 0.0, 0.0])
		for ri in rings:
			for si in segs:
				var a0 := base + ri * segs + si
				var a1 := base + ri * segs + (si + 1) % segs
				var b0 := a0 + segs
				var b1 := a1 + segs
				idx_arr.append_array([a0, a1, b0, a1, b1, b0])
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	arrays[Mesh.ARRAY_BONES] = bones
	arrays[Mesh.ARRAY_WEIGHTS] = weights
	arrays[Mesh.ARRAY_INDEX] = idx_arr
	var am := ArrayMesh.new()
	am.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	var skin_mat := StandardMaterial3D.new()
	skin_mat.albedo_color = Color(0.85, 0.66, 0.55)
	am.surface_set_material(0, skin_mat)
	var mi := MeshInstance3D.new()
	mi.name = "Body"
	mi.mesh = am
	mi.skin = skin
	skel.add_child(mi)
	mi.skeleton = NodePath("..")
	return [skel, mi, verts]
