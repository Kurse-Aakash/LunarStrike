## Close-ups of the wound effects: a through-and-through chest shot in slow motion (back-spatter at the
## entry, forward spray and torn tissue at the exit), a thigh shot that opens the femoral artery
## (pulsing spurts), then close-ups of the exit and entry wounds.
##   godot --path . --rendering-driver opengl3 --rendering-method gl_compatibility \
##       --write-movie out/f.png --fixed-fps 30 res://showcase/wounds_demo.tscn
extends "res://showcase/showcase.gd"

const LAST := 330
var _chest_in: Vector3
var _chest_out: Vector3
var _thigh_in: Vector3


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
			_thigh_in = _shoot(thigh, Vector3(-0.25, 0.0, -1.0).normalized(), 45.0)[0]
	# Cameras.
	if frame < 100:
		var t := spine + Vector3(0.02, 0.0, -0.12)
		cam.look_at_from_position(t + Vector3(0.75, 0.15, -0.95), t)
	elif frame < 250:
		var t2 := thigh + Vector3(0.0, -0.1, 0.0)
		cam.look_at_from_position(t2 + Vector3(0.85, 0.12, 0.6), t2 + Vector3(0.0, -0.18, 0.3))
	elif frame < 290:
		cam.look_at_from_position(_chest_out + Vector3(0.12, 0.08, -0.24), _chest_out)
	else:
		cam.look_at_from_position(_chest_in + Vector3(0.06, 0.04, 0.17), _chest_in)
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
	gore.apply_hit(pin, -dir, dmg, GoreComponent.WoundType.BULLET, a.get("collider"))
	gore.apply_hit(pout, dir, dmg * 0.8, GoreComponent.WoundType.BULLET, b.get("collider"), Vector3.ZERO, true)
	return [pin, pout]
