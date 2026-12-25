## A hinged door in a doorway of the pocket city: a leaf 2.1 m high that starts closed and swings
## open (away from whoever opens it) when the player uses it (F, the interact key), and shut again.
## The leaf is an AnimatableBody3D on the hinge, so it blocks the way while closed and pushes nothing
## through walls while it moves.
class_name PocketDoor
extends AnimatableBody3D

const HEIGHT := 2.1
const LEAF := 0.05
const SWING := deg_to_rad(100.0)
const TIME := 0.45

var width := 0.9
var is_open := false
var _tween: Tween


## A door from hinge `a` to `b` (Godot coordinates, on the floor), leaf mesh and material shared.
static func make(a: Vector3, b: Vector3, mesh_mat: Material) -> PocketDoor:
	var d := PocketDoor.new()
	d.width = maxf(0.4, a.distance_to(b) - 0.04)
	d.position = a
	var dir := (b - a).normalized()
	d.rotation.y = atan2(-dir.z, dir.x)          # local +X runs from the hinge to the latch side
	d.sync_to_physics = true
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(d.width, HEIGHT, LEAF + 0.03)
	shape.shape = box
	shape.position = Vector3(0.02 + d.width / 2.0, HEIGHT / 2.0, 0)
	d.add_child(shape)
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(d.width, HEIGHT - 0.01, LEAF)
	mi.mesh = bm
	mi.material_override = mesh_mat
	mi.position = shape.position
	d.add_child(mi)
	var knob := MeshInstance3D.new()
	var km := BoxMesh.new()
	km.size = Vector3(0.05, 0.05, LEAF + 0.1)
	knob.mesh = km
	knob.position = Vector3(d.width - 0.06, 1.0, 0)
	d.add_child(knob)
	return d


## Called by the player's interact (see FPSPlayer.look_target): open away from them, or shut.
func player_interact(by: Node3D) -> String:
	if is_open:
		swing_to(0.0)
		is_open = false
		return "door closed"
	var local := to_local(by.global_position)
	swing_to(SWING if local.z > 0.0 else -SWING)
	is_open = true
	return "door opened"


func swing_to(angle: float) -> void:
	if _tween:
		_tween.kill()
	var target := Vector3(rotation.x, _base_yaw() + angle, rotation.z)
	_tween = create_tween()
	_tween.tween_property(self, "rotation", target, TIME).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)


var _yaw0 := INF
func _base_yaw() -> float:
	if _yaw0 == INF:
		_yaw0 = rotation.y
	return _yaw0


func _ready() -> void:
	_base_yaw()
