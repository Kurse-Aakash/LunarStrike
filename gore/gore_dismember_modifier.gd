## Runs after animation each frame: holds the root bone of a cut limb still relative to its
## parent (so the stump's open edge doesn't move), and can collapse bones to a point.
## GoreComponent creates this automatically as a child of the Skeleton3D.
class_name GoreDismemberModifier
extends SkeletonModifier3D

const COLLAPSED_SCALE := Vector3(0.001, 0.001, 0.001)

var collapsed_bones: PackedInt32Array = PackedInt32Array()
## bone -> local pose Transform3D held every frame (a cut limb's root stays put relative to its parent)
var frozen: Dictionary = {}


func freeze(bone: int, local_pose: Transform3D) -> void:
	if bone >= 0:
		frozen[bone] = local_pose


func collapse(bone: int) -> void:
	if bone >= 0 and not collapsed_bones.has(bone):
		collapsed_bones.append(bone)


func restore_all() -> void:
	collapsed_bones.clear()
	frozen.clear()


func _process_modification() -> void:
	var skel := get_skeleton()
	if skel == null:
		return
	for b in frozen:
		var t: Transform3D = frozen[b]
		skel.set_bone_pose_position(b, t.origin)
		skel.set_bone_pose_rotation(b, t.basis.get_rotation_quaternion())
	for b in collapsed_bones:
		skel.set_bone_pose_scale(b, COLLAPSED_SCALE)
