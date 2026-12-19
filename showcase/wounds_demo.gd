## Close-ups of the wound effects: a through-and-through chest shot in slow motion (back-spatter at the
## entry; at the exit, 2.5x the entry, forward spray, torn tissue and the ribs and spine in the cone
## of damage blown out), a thigh shot through the femur that also opens the femoral artery (pulsing
## spurts), then close-ups of the exit and entry wounds.
##   godot --path . --rendering-driver opengl3 --rendering-method gl_compatibility \
##       --write-movie out/f.png --fixed-fps 30 res://showcase/wounds_demo.tscn
extends "res://showcase/showcase.gd"

const LAST := 370
var _chest_in: Vector3
var _chest_out: Vector3
var _thigh_in: Vector3
var _thigh_out: Vector3


func _process(_delta: float) -> void:
	if not gore or not gore._ready_done:
		return
	if frame == 0:
		gore.max_health = 5000.0
		gore.health = 5000.0
		gore.enable_dismemberment = false
	_animate_idle()
	var spine := skel.global_transform * skel.get_bone_global_pose(skel.find_bone("spine_03")).origin
	var thigh_b := skel.find_bone("thigh_l")
	var thigh := skel.global_transform * (skel.get_bone_global_pose(thigh_b) * Vector3(0, 0.17, 0))
	match frame:
		30:
			Engine.time_scale = 0.3
			var r := _shoot(spine + Vector3(0.05, 0.02, 0.0), Vector3(0.0, -0.05, -1.0).normalized(), 60.0)
			_chest_in = r[0]
			_chest_out = r[1]
		100:
			Engine.time_scale = 1.0
		120:
			var tr := _shoot(thigh, Vector3(-0.25, 0.0, -1.0).normalized(), 45.0)
			_thigh_in = tr[0]
			_thigh_out = tr[1]
	# Cameras.
	if frame < 100:
		var t := spine + Vector3(0.02, 0.0, -0.12)
		cam.look_at_from_position(t + Vector3(0.75, 0.15, -0.95), t)
	elif frame < 250:
		var t2 := thigh + Vector3(0.0, -0.1, 0.0)
		cam.look_at_from_position(t2 + Vector3(0.85, 0.12, 0.6), t2 + Vector3(0.0, -0.18, 0.3))
	else:
		# Close-ups, all from the same distance so the wounds compare: entry, then exit.
		var views := [[_chest_in, Vector3(0, 0, 1)], [_chest_out, Vector3(0, 0, -1)],
				[_thigh_in, Vector3(0.25, 0, 1).normalized()], [_thigh_out, Vector3(-0.25, 0, -1).normalized()]]
		var v: Array = views[clampi((frame - 250) / 30, 0, 3)]
		cam.fov = 40.0
		cam.look_at_from_position(v[0] + (v[1] as Vector3) * 0.3 + Vector3.UP * 0.03, v[0])
	if still_frames.has(frame):
		_save_still.call_deferred(frame)
	frame += 1
	if frame > LAST or (still_frames.size() > 0 and frame > still_frames[still_frames.size() - 1] + 2):
		get_tree().quit()


## A round through the body along `dir` past `target`: entry and exit wounds on the hitboxes.
func _shoot(target: Vector3, dir: Vector3, dmg: float) -> Array:
	var space := get_world_3d().direct_space_state
	var a := space.intersect_ray(PhysicsRayQueryParameters3D.create(target - dir * 1.0, target + dir * 1.0, gore.hitbox_layer))
	var b := space.intersect_ray(PhysicsRayQueryParameters3D.create(target + dir * 1.0, target - dir * 1.0, gore.hitbox_layer))
	var pin: Vector3 = a.position if not a.is_empty() else target
	var pout: Vector3 = b.position if not b.is_empty() else target
	gore.apply_through_shot(pin, pout, dir, dmg, a.get("collider"))
	return [pin, pout]
