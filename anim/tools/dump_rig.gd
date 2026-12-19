## Writes the character's skeleton (names, parents, rest poses) to JSON for the retargeting script.
##   godot --headless --path . -s res://anim/tools/dump_rig.gd -- OUT.json
extends SceneTree


func _initialize() -> void:
	var out: String = OS.get_cmdline_user_args()[0]
	var doc := GLTFDocument.new()
	var state := GLTFState.new()
	doc.append_from_file(ProjectSettings.globalize_path("res://makehuman_male.glb"), state)
	var model: Node3D = doc.generate_scene(state)
	var sk: Skeleton3D = model.find_children("*", "Skeleton3D", true, false)[0]
	var bones := []
	for b in sk.get_bone_count():
		var g := sk.get_bone_global_rest(b)
		var r := sk.get_bone_rest(b)
		var q := g.basis.get_rotation_quaternion()
		var lq := r.basis.get_rotation_quaternion()
		bones.append({"name": sk.get_bone_name(b), "parent": sk.get_bone_parent(b),
				"gpos": [g.origin.x, g.origin.y, g.origin.z], "grot": [q.x, q.y, q.z, q.w],
				"lpos": [r.origin.x, r.origin.y, r.origin.z], "lrot": [lq.x, lq.y, lq.z, lq.w],
				"scale": [g.basis.get_scale().x, g.basis.get_scale().y, g.basis.get_scale().z]})
	var skx := sk.global_transform
	var f := FileAccess.open(out, FileAccess.WRITE)
	f.store_string(JSON.stringify({"skeleton_path": String(model.get_path_to(sk)), "bones": bones,
			"skeleton_xform": [skx.basis.x.x, skx.basis.x.y, skx.basis.x.z, skx.basis.y.x, skx.basis.y.y, skx.basis.y.z,
				skx.basis.z.x, skx.basis.z.y, skx.basis.z.z, skx.origin.x, skx.origin.y, skx.origin.z]}, " "))
	f.close()
	print("bones ", bones.size())
	quit()
