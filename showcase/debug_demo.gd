## The hitbox debug view (F3 in game) on the FPS range: one target shot through the chest.
##   STILLS=12 STILL_DIR=/tmp godot --path . --rendering-driver opengl3 \
##       --rendering-method gl_compatibility res://showcase/debug_demo.tscn
extends "res://fps/fps_demo.gd"

var frame := 0
var still_frames: PackedInt32Array = []


func _ready() -> void:
	super._ready()
	for s in OS.get_environment("STILLS").split(",", false):
		still_frames.append(int(s))


func _process(_delta: float) -> void:
	var g: GoreComponent = targets[0]
	if not g._ready_done:
		return
	var sk := g.skeleton
	var chest := sk.global_transform * sk.get_bone_global_pose(sk.find_bone("spine_03")).origin + Vector3(0, 0.12, 0)
	match frame:
		2:
			GoreDebug.set_all(get_tree(), OS.get_environment("NODEBUG") == "")
			g.medical.state_changed.disconnect(g._on_medical_state)   # keep him standing
			player.killcam_enabled = false
			player.global_position = Vector3(chest.x + 0.9, 0.05, chest.z + 1.3)
		4:
			_aim(chest + Vector3(-0.06, 0.0, 0.0))
			player._cooldown = 0.0
			player.fire()
			_aim(chest + Vector3(0.0, -0.15, 0.0))
	if frame == 10 and OS.get_environment("HAND") != "":
		var hand := sk.global_transform * sk.get_bone_global_pose(sk.find_bone("hand_l")).origin
		player.global_position = Vector3(hand.x + 0.3, 0.05, hand.z + 0.75)
		player.camera.fov = 45.0
		player._base_fov = 45.0
		_aim(hand + Vector3(0.06, -0.02, 0.0))
	if frame == 10 and OS.get_environment("INNER") != "":
		GoreDebug.show_capsules = false
		player.global_position = Vector3(chest.x + 0.6, 0.05, chest.z + 1.0)
		_aim(chest + Vector3(0.0, -0.25, 0.0))
	if still_frames.has(frame):
		_save.call_deferred(frame)
	frame += 1
	if still_frames.size() > 0 and frame > still_frames[still_frames.size() - 1] + 2:
		get_tree().quit()


func _aim(at: Vector3) -> void:
	var d := (at - player.camera.global_position).normalized()
	player.rotation.y = atan2(-d.x, -d.z)
	player._pitch = asin(clampf(d.y, -1.0, 1.0))
	player._head.rotation.x = player._pitch
	player._recoil_kick = 0.0


func _save(f: int) -> void:
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(OS.get_environment("STILL_DIR").path_join("debug_%04d.png" % f))
