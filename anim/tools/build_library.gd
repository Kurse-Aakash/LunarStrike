## Builds the AnimationLibrary (res://anim/cmu_library.res) from cmu_retarget.py's JSON.
##   godot --headless --path . -s res://anim/tools/build_library.gd -- CLIPS.json [OUT.res]
extends SceneTree

const SKEL := "Armature/Skeleton3D"


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	var data: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(args[0]))
	var out: String = args[1] if args.size() > 1 else "res://anim/cmu_library.res"
	var lib := AnimationLibrary.new()
	var fps: float = data.fps
	var info := {}
	for c in data.clips:
		var anim := Animation.new()
		var n: int = (c.pelvis as Array).size()
		anim.length = maxf((n - 1) / fps, 1.0 / fps)
		anim.loop_mode = Animation.LOOP_LINEAR if c.loop else Animation.LOOP_NONE
		var pt := anim.add_track(Animation.TYPE_POSITION_3D)
		anim.track_set_path(pt, NodePath(SKEL + ":pelvis"))
		for f in n:
			var p: Array = c.pelvis[f]
			anim.position_track_insert_key(pt, f / fps, Vector3(p[0], p[1], p[2]))
		for bone in data.bones:
			var keys: Array = c.rot[bone]
			var t := anim.add_track(Animation.TYPE_ROTATION_3D)
			anim.track_set_path(t, NodePath(SKEL + ":" + bone))
			for f in keys.size():
				var q: Array = keys[f]
				anim.rotation_track_insert_key(t, f / fps, Quaternion(q[0], q[1], q[2], q[3]).normalized())
		# Drop redundant keys (~4x smaller, no visible change).
		anim.optimize()
		anim.set_meta("speed", c.speed)
		anim.set_meta("phase0", c.get("phase0", 0.0))
		anim.set_meta("source", "CMU mocap " + String(c.source))
		lib.add_animation(c.name, anim)
		info[c.name] = {"speed": c.speed, "loop": c.loop, "length": anim.length}
	var err := ResourceSaver.save(lib, out, ResourceSaver.FLAG_COMPRESS)
	print("saved ", out, " (", lib.get_animation_list().size(), " clips) err ", err)
	print(JSON.stringify(info))
	quit()
