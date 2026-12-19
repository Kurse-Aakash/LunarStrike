## Procedural hit reactions layered on top of the animation: a round's impact pushes the struck part
## of the body (and, less, the spine and head) away from the shot, and a damped spring brings it back.
## Created by CharacterAnimator; runs after the AnimationPlayer and before the gore system's modifier.
class_name HitFlinch
extends SkeletonModifier3D

## Spring stiffness (1/s²) and damping (1/s).
@export var stiffness := 120.0
@export var damping := 11.0
## Largest bend from one hit, radians.
@export var max_angle := 0.55

var _state := {}     # bone -> [angle Vector3 (rotation vector, world), angular velocity Vector3, weight]
var _chains := {}


## A round hit `bone` (skeleton bone index) at world `point`, travelling along `dir`, with `strength`
## 0..1 (damage scaled). The bone and its parents up the chain take the push.
func hit(bone: int, point: Vector3, dir: Vector3, strength: float) -> void:
	var sk := get_skeleton()
	if sk == null or bone < 0:
		return
	var chain := []
	var b := bone
	var w := 1.0
	while b >= 0 and chain.size() < 5:
		chain.append([b, w])
		# Stop at the pelvis: above it is the rig's root, and turning that would turn the whole body.
		if sk.get_bone_parent(b) < 0 or sk.get_bone_parent(sk.get_bone_parent(b)) < 0:
			break
		w *= 0.55
		b = sk.get_bone_parent(b)
	for e in chain:
		var bb: int = e[0]
		var head := sk.global_transform * sk.get_bone_global_pose(bb).origin
		# Torque about the joint: the lever from the joint to the impact, crossed with the push.
		var lever := point - head
		var axis := lever.cross(dir)
		if axis.length() < 1e-4:
			axis = Vector3.UP.cross(dir)
		var kick := axis.normalized() * strength * float(e[1]) * 9.0
		var st: Array = _state.get(bb, [Vector3.ZERO, Vector3.ZERO])
		st[1] += kick
		_state[bb] = st


func _process_modification() -> void:
	var sk := get_skeleton()
	if sk == null or _state.is_empty():
		return
	var dt := get_process_delta_time() if is_inside_tree() else 0.016
	dt = minf(dt, 0.05)
	var done := []
	for bb in _state.keys():
		var st: Array = _state[bb]
		var a: Vector3 = st[0]
		var v: Vector3 = st[1]
		v += (-stiffness * a - damping * v) * dt
		a += v * dt
		if a.length() > max_angle:
			a = a.normalized() * max_angle
		st[0] = a
		st[1] = v
		if a.length() < 1e-4 and v.length() < 1e-3:
			done.append(bb)
			continue
		# Apply the world-space rotation to the bone's global pose.
		var g := sk.get_bone_global_pose(bb)
		var wb := sk.global_basis.orthonormalized()
		var rot_sk := wb.inverse() * Basis(a.normalized(), a.length()) * wb
		g.basis = rot_sk * g.basis
		sk.set_bone_global_pose(bb, g)
	for bb in done:
		_state.erase(bb)
