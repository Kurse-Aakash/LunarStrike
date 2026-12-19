## Builds a ragdoll (PhysicalBoneSimulator3D + PhysicalBone3Ds) from a GoreComponent's hitboxes,
## so you don't have to set one up in the editor. GoreComponent starts it on death.
##
##     GoreRagdollBuilder.build(gore)   # after the GoreComponent has finished setting up
##
## One body per major segment (pelvis, chest, head, upper/lower arms, hands, thighs, shins, feet);
## small linking bones (spine segments between, neck, clavicles) follow their parent. Bodies collide
## with each other (except where they already touch), and every joint is a 6-DOF joint whose frame is
## aligned with the joint's anatomical axes, with each axis limited to its normal range of motion:
##   X: flexion (+) / extension (-)   Z: abduction / adduction (mirrored per side)   Y: twist along the bone
## Knees and elbows are near-pure hinges that can't hyperextend; hips and shoulders allow more flexion
## than extension; ankles more plantar- than dorsiflexion. Limits are relative to the pose the ragdoll
## is built in, so build it with the character in its rest pose.
class_name GoreRagdollBuilder
extends RefCounted

## Per region, degrees: [extension, flexion, adduction, abduction, twist (+/-)] relative to the build pose.
## Flexion direction: "fwd" = the bone swings forward, "back" = backward, "up" = toes up.
const JOINTS := {
	"torso": {"flex": "fwd", "lim": [20.0, 35.0, 20.0, 20.0, 20.0]},
	"head": {"flex": "fwd", "lim": [45.0, 60.0, 35.0, 35.0, 60.0]},
	"arm_upper": {"flex": "fwd", "lim": [45.0, 130.0, 40.0, 85.0, 55.0]},
	"arm_lower": {"flex": "fwd", "lim": [2.0, 145.0, 3.0, 3.0, 45.0]},
	"hand": {"flex": "fwd", "lim": [60.0, 70.0, 25.0, 25.0, 40.0]},   # twist = pronation/supination
	"leg_upper": {"flex": "fwd", "lim": [15.0, 110.0, 20.0, 45.0, 30.0]},
	"leg_lower": {"flex": "back", "lim": [2.0, 140.0, 3.0, 3.0, 8.0]},
	"foot": {"flex": "up", "lim": [45.0, 20.0, 20.0, 20.0, 5.0]},   # loaded feet overshoot ~10 degrees
}
## Joints that only bend one way (their side-bend and twist are locked).
const HINGES := ["arm_lower", "leg_lower"]
## Axes whose whole range is this small (degrees) are locked instead of limited.
const LOCK_BELOW := 16.0
const MASS := {
	"torso": 14.0, "head": 5.0, "arm_upper": 2.0, "arm_lower": 1.3, "hand": 0.5,
	"leg_upper": 8.0, "leg_lower": 3.5, "foot": 1.0,
}


static func build(gore: GoreComponent, collision_layer: int = 1 << 7, ground_mask: int = 1) -> PhysicalBoneSimulator3D:
	var skel := gore.skeleton
	var sim := PhysicalBoneSimulator3D.new()
	sim.name = "GoreRagdoll"
	skel.add_child(sim)
	if gore._modifier:
		skel.move_child(gore._modifier, -1)

	# Pick the bones to simulate.
	var chosen := []
	var chest := -1
	var chest_r := 0.0
	for b in gore._hitbox_bodies.keys():
		var base := gore._region_base(gore._bone_region[b])
		if base == "torso":
			var p := skel.get_bone_parent(b)
			var is_root := p < 0 or not gore._bone_region.has(gore._hitbox_owner[p]) \
					or gore._region_base(gore._bone_region.get(gore._hitbox_owner[p], &"")) != "torso"
			if is_root:
				chosen.append(b)   # pelvis
			elif gore._hitbox_radius.get(b, 0.0) >= chest_r and not skel.get_bone_name(b).to_lower().contains("clavicle"):
				chest_r = gore._hitbox_radius[b]
				chest = b
		elif base != "neck":
			chosen.append(b)
	if chest >= 0:
		chosen.append(chest)
	# Parents before children, so each joint finds its parent body when it is created.
	chosen.sort()

	var bodies := []
	for b in chosen:
		var body: StaticBody3D = gore._hitbox_bodies[b]
		var cs := body.get_child(0) as CollisionShape3D
		var cap := cs.shape as CapsuleShape3D
		var cpos := cs.position
		if cap == null:
			# A box hitbox (hands): the ragdoll still gets the capsule the hitbox would have had.
			var dims: Array = body.get_meta("capsule", [0.04, 0.12, cs.position])
			cap = CapsuleShape3D.new()
			cap.radius = dims[0]
			cap.height = dims[1]
			cpos = dims[2]
		var base := gore._region_base(gore._bone_region[b])
		var pb := PhysicalBone3D.new()
		pb.name = "Ragdoll_" + skel.get_bone_name(b)
		pb.bone_name = skel.get_bone_name(b)
		pb.collision_layer = collision_layer
		pb.collision_mask = ground_mask | collision_layer
		pb.body_offset = Transform3D(Basis.IDENTITY, cpos)
		# Joint at the bone's head. `ab` is the anatomical frame (Y along the bone, Z the flexion
		# direction); `lim` holds the anatomical ranges in it (see JOINTS).
		var ab := _joint_basis(gore, b, base)
		var lim: Array = _limits(gore, b, base, ab)
		var hinge: bool = HINGES.has(base)
		# Jolt enforces an asymmetric range only on the joint's X axis (its "twist"); the other two
		# axes form a symmetric swing cone. Flexion/extension is the range that must stay asymmetric
		# (knees and elbows bend one way, hips flex far more than they extend...), so X is the flexion
		# axis for every joint, and abduction and twist get symmetric ranges (abduction: the average
		# of its two sides). Hinges (knee, elbow) have both locked.
		pb.joint_offset = Transform3D(ab, -cpos)
		pb.joint_type = PhysicalBone3D.JOINT_TYPE_6DOF
		for ax in ["x", "y", "z"]:
			pb.set("joint_constraints/%s/linear_limit_enabled" % ax, true)
			pb.set("joint_constraints/%s/linear_limit_upper" % ax, 0.0)
			pb.set("joint_constraints/%s/linear_limit_lower" % ax, 0.0)
			pb.set("joint_constraints/%s/angular_limit_enabled" % ax, true)
		var ha := (float(lim[3]) - float(lim[2])) * 0.5
		var tw := float(lim[4])
		if hinge or ha * 2.0 <= LOCK_BELOW:
			ha = 0.0
		if hinge or tw * 2.0 <= LOCK_BELOW:
			tw = 0.0
		# Ranges in the anatomical sense of rotation (+X flexes). The 6-DOF joint measures the parent
		# relative to the child, the opposite sense, so each is negated (ends swapped) when set.
		var r := {"x": [-float(lim[0]), float(lim[1])], "y": [-tw, tw], "z": [-ha, ha]}
		for ax in r.keys():
			pb.set("joint_constraints/%s/angular_limit_lower" % ax, -float(r[ax][1]))
			pb.set("joint_constraints/%s/angular_limit_upper" % ax, -float(r[ax][0]))
		# What is enforced, as [extension, flexion, abduction low, abduction high, twist].
		pb.set_meta("joint_limits", [lim[0], lim[1], -ha, ha, tw])
		pb.set_meta("anatomical_basis", ab)
		pb.mass = MASS.get(base, 1.0)
		pb.linear_damp = 0.2
		pb.angular_damp = 1.5
		pb.friction = 0.9
		var shape := CollisionShape3D.new()
		var c2 := CapsuleShape3D.new()
		# Slightly slimmer than the hitbox so neighbouring segments don't start out overlapping.
		c2.radius = cap.radius * 0.8
		c2.height = maxf(cap.height * 0.85, c2.radius * 2.0 + 0.001)
		shape.shape = c2
		pb.add_child(shape)
		# Place it before it enters the tree: its joint frames are taken from where it is then.
		pb.transform = skel.get_bone_global_pose(b) * pb.body_offset
		sim.add_child(pb)
		bodies.append([pb, c2])

	# Segments that already touch in the starting pose (shoulder vs chest, hand vs thigh...) would
	# push each other apart violently; let those pairs pass through each other, all others collide.
	for i in bodies.size():
		for j in range(i + 1, bodies.size()):
			if _capsules_touch(bodies[i], bodies[j], 0.01):
				(bodies[i][0] as PhysicalBone3D).add_collision_exception_with(bodies[j][0])
	return sim


## Re-checks which segments touch in the skeleton's *current* pose and lets those pass through each
## other. Call right before starting the simulation: the pose at death (arms down against the
## thighs, say) differs from the one the ragdoll was built in, and overlapping capsules would be
## shoved apart violently. Also moves every part onto its bone.
static func refresh_exceptions(sim: PhysicalBoneSimulator3D, skel: Skeleton3D) -> void:
	var bodies := []
	for n in sim.get_children():
		var pb := n as PhysicalBone3D
		if pb == null:
			continue
		var b := skel.find_bone(pb.bone_name)
		var cs: CollisionShape3D = null
		for c in pb.get_children():
			if c is CollisionShape3D:
				cs = c
		if b < 0 or cs == null or not (cs.shape is CapsuleShape3D):
			continue
		pb.global_transform = skel.global_transform * skel.get_bone_global_pose(b) * pb.body_offset
		bodies.append([pb, cs.shape])
	for i in bodies.size():
		for j in range(i + 1, bodies.size()):
			if _capsules_touch(bodies[i], bodies[j], 0.015):
				(bodies[i][0] as PhysicalBone3D).add_collision_exception_with(bodies[j][0])


## Joint frame in the body's space: Y along the bone, Z the way the bone swings when the joint flexes,
## X = Y x Z, so +X rotation is flexion and Z rotation is abduction/adduction.
static func _joint_basis(gore: GoreComponent, b: int, base: String) -> Basis:
	var skel := gore.skeleton
	var gb := skel.global_basis.orthonormalized()
	var pose := skel.get_bone_global_pose(b)
	var y := (gb * pose.basis.y).normalized()
	var kids := skel.get_bone_children(b)
	if kids.size() > 0:
		var tip := skel.get_bone_global_pose(kids[0]).origin
		if tip.distance_to(pose.origin) > 0.01:
			y = (gb * (tip - pose.origin)).normalized()
	var fwd := gb.z.normalized()
	var up := gb.y.normalized()
	var d: Vector3 = {"fwd": fwd, "back": -fwd, "up": up}[JOINTS.get(base, JOINTS.torso).flex]
	var z := d - y * d.dot(y)
	if z.length() < 0.2:   # flexion direction along the bone: fall back to "up" / "fwd"
		var alt := up if absf(up.dot(y)) < 0.8 else fwd
		z = alt - y * alt.dot(y)
	z = z.normalized()
	var x := y.cross(z).normalized()
	# World frame -> body space (the body is oriented like the bone).
	var body_basis := (gb * pose.basis).orthonormalized()
	return (body_basis.inverse() * Basis(x, y, z)).orthonormalized()


## [extension, flexion, z lower, z upper, twist], with abduction mapped to +Z or -Z by side.
static func _limits(gore: GoreComponent, b: int, base: String, jb: Basis) -> Array:
	var l: Array = JOINTS.get(base, JOINTS.torso).lim
	var skel := gore.skeleton
	var gb := skel.global_basis.orthonormalized()
	var pose := skel.get_bone_global_pose(b)
	var body_basis := (gb * pose.basis).orthonormalized()
	var x_world := (body_basis * jb).x
	# Which way is "away from the midline" for this bone?
	var lateral := gb.x.normalized()
	var side := signf(pose.origin.x) if absf(pose.origin.x) > 0.03 else 0.0   # skeleton space: +x = character's left
	var add_ab := [l[2], l[3]]
	# +Z rotation swings the bone towards -X.
	if side != 0.0 and (-x_world).dot(lateral * side) < 0.0:
		add_ab = [l[3], l[2]]
	return [l[0], l[1], -float(add_ab[0]), float(add_ab[1]), l[4]]


static func _capsules_touch(a: Array, b: Array, margin: float) -> bool:
	var pa := _segment(a)
	var pb := _segment(b)
	var d := _segment_distance(pa[0], pa[1], pb[0], pb[1])
	return d < (a[1] as CapsuleShape3D).radius + (b[1] as CapsuleShape3D).radius + margin


static func _segment(e: Array) -> Array:
	var body: Node3D = e[0]
	var c: CapsuleShape3D = e[1]
	var half := maxf(c.height * 0.5 - c.radius, 0.0)
	var t := body.global_transform
	return [t * Vector3(0, -half, 0), t * Vector3(0, half, 0)]


static func _segment_distance(p1: Vector3, q1: Vector3, p2: Vector3, q2: Vector3) -> float:
	var best := INF
	for i in 11:
		var x := p1.lerp(q1, i / 10.0)
		var dir := q2 - p2
		var t := clampf((x - p2).dot(dir) / maxf(dir.length_squared(), 1e-9), 0.0, 1.0)
		best = minf(best, x.distance_to(p2 + dir * t))
	for i in 11:
		var y := p2.lerp(q2, i / 10.0)
		var dir := q1 - p1
		var t := clampf((y - p1).dot(dir) / maxf(dir.length_squared(), 1e-9), 0.0, 1.0)
		best = minf(best, y.distance_to(p1 + dir * t))
	return best
