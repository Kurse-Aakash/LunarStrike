## Front and side x-ray stills of the ribcage: ribs, costal cartilages, sternum.
##   STILLS=5,10 STILL_DIR=/tmp godot --path . --rendering-driver opengl3 \
##       --rendering-method gl_compatibility res://showcase/ribcage_still.tscn
extends "res://showcase/shot_demo.gd"


func _process(_delta: float) -> void:
	if not gore or not gore._ready_done:
		return
	if frame == 0:
		GoreInternals.ensure(gore)
		_xray(true)
		for mi in GoreInternals.organ_nodes(gore):
			mi.visible = false
	var c := skel.global_transform * skel.get_bone_global_pose(skel.find_bone("spine_03")).origin
	c += Vector3(0, 0.13, 0)
	if frame < 8:
		cam.look_at_from_position(c + Vector3(0.0, 0.03, 0.55), c)
	else:
		cam.look_at_from_position(c + Vector3(0.35, 0.05, 0.42), c + Vector3(0, 0, 0.05))
	if still_frames.has(frame):
		_save_still.call_deferred(frame)
	frame += 1
	if still_frames.size() > 0 and frame > still_frames[still_frames.size() - 1] + 2:
		get_tree().quit()
