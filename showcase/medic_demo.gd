## Medical treatment demo in the FPS range: a wounded target, the medical panel (equipment counts,
## what each treatment needs), the inventory, and a tourniquet going on.
##   STILLS=... STILL_DIR=... godot --path . --rendering-driver opengl3 --rendering-method gl_compatibility \
##       res://showcase/medic_demo.tscn       (or --write-movie for a video)
extends "res://fps/fps_demo.gd"

var frame := 0
var still_frames: PackedInt32Array = []
var _g: GoreComponent


func _ready() -> void:
	super._ready()
	for s in OS.get_environment("STILLS").split(",", false):
		still_frames.append(int(s))
	_g = targets[0]


func _process(_delta: float) -> void:
	if not _g._ready_done:
		return
	var sk := _g.skeleton
	match frame:
		2:
			_g.medical.state_changed.disconnect(_g._on_medical_state)   # keep him standing for the shot
			_g.medical.pain_unconscious_chance = 0.0
			var thigh := sk.global_transform * (sk.get_bone_global_pose(sk.find_bone("thigh_r")) * Vector3(0, 0.2, 0))
			var from := thigh + Vector3(0.0, 0.1, 3.0)
			var hit := get_world_3d().direct_space_state.intersect_ray(
					PhysicsRayQueryParameters3D.create(from, thigh - Vector3(0, 0, 0.5), _g.hitbox_layer))
			_g.shoot(hit.position, (thigh - from).normalized(), 55.0, hit.collider)
			for i in 40:
				_g.medical.step(1.0)
			var spine := sk.global_transform * sk.get_bone_global_pose(sk.find_bone("spine_01")).origin
			player.global_position = Vector3(spine.x + 0.35, 0.05, spine.z + 1.25)
		4:
			_aim(sk.global_transform * (sk.get_bone_global_pose(sk.find_bone("thigh_r")) * Vector3(0, 0.15, 0)))
			player.toggle_treatment()
			player.medical_hud.show_inventory = true
			player.medical_hud.selected_part = "right_leg"
			player.medical_hud.selected = GoreMedic.ORDER.find("tourniquet")
		30:
			player.treat("tourniquet", "right_leg")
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


func _save(f: int) -> void:
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(OS.get_environment("STILL_DIR").path_join("medic_%04d.png" % f))
