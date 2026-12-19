## Simple internal hit volumes (GoreComponent.internal_model = SIMPLE), inside the outer hitboxes:
##   * one cylinder per limb segment around its bones (humerus; radius and ulna; femur; tibia and
##     fibula), fitted to the bone meshes and riding the segment;
##   * a sphere at each limb joint (shoulder, elbow, wrist, hip, knee, ankle): a round through a joint
##     severs the limb there (GoreComponent.joint_sever_damage);
##   * an ellipsoid for each lung, the heart, the lower abdomen (small intestine, lower colon, bladder)
##     and the brain, fitted to the organ meshes.
## A shot is tested against these instead of the limb bones' and organs' triangles: cheaper, and easy
## to read and tune (they show in the debug view). The torso and skull bones are still traced exactly.
## A hit on a volume still breaks the real bone mesh, or opens a wound channel in the real organ.
class_name GoreVolumes
extends RefCounted

const LIMB_BONES := ["humerus", "radius", "ulna", "femur", "tibia", "fibula"]   # (patella, hands, feet: no)
const LIMB_REGIONS := ["arm_upper", "arm_lower", "hand", "leg_upper", "leg_lower", "foot"]
## Joint sphere radius, as a share of the thinner of the two hitboxes meeting there.
const JOINT_RADIUS := 0.8
const JOINT_NAMES := {"arm_upper": "shoulder", "arm_lower": "elbow", "hand": "wrist", "leg_upper": "hip",
		"leg_lower": "knee", "foot": "ankle"}
## Volume name -> organ meshes it's fitted to (and wounds).
const ORGAN_VOLUMES := {
	"lung_l": ["lung_l"], "lung_r": ["lung_r"], "heart": ["heart"],
	"abdomen": ["small_intestine", "colon", "bladder"], "brain": ["brain", "cerebellum"],
}
## Ellipsoid semi-axes = half the fitted box x this (an ellipsoid fills ~52% of its box; 1.0 would
## overshoot the organ at the middle of each face less than it misses the corners).
const ELLIPSOID_FILL := 0.95


## Builds (once) the volumes for a character. Each is a Node3D whose transform maps the unit shape
## (cylinder: |y| <= 1, x² + z² <= 1; ellipsoid: unit sphere) to the volume, parented to the bone or
## organ attachment it rides. Returns [{kind, name, node, meshes}].
static func build(gore: GoreComponent) -> Array:
	if gore.has_meta("gore_volumes"):
		return gore.get_meta("gore_volumes")
	var out := []
	gore.set_meta("gore_volumes", out)   # (filled below; set first so nothing builds it twice)
	# Limb bone cylinders: one per segment, around all of its long bones.
	for b in gore._bones.keys():
		var holder: Node = gore._bones[b].node
		if not is_instance_valid(holder):
			continue
		var meshes := []
		var names := []
		for c in holder.get_children():
			if not (c is MeshInstance3D and c.has_meta("pid")):
				continue
			var nm := GoreInternals._piece_name(c.get_meta("pid"))
			if LIMB_BONES.any(func(k): return nm.contains(k)):
				meshes.append(c)
				names.append(nm)
		if meshes.is_empty():
			continue
		names.sort()
		var side := "left " if names[0].begins_with("left") else ("right " if names[0].begins_with("right") else "")
		var label: String = names[0] if names.size() == 1 else side + " and ".join(PackedStringArray(names.map(func(n): return n.trim_prefix(side))))
		var n := Node3D.new()
		n.name = "Volume_" + label.replace(" ", "_")
		# On the bone's attachment, beside (not inside) the bone set, which is hidden unless the x-ray
		# is on.
		n.transform = (holder as Node3D).transform * _fit_cylinder(meshes)
		holder.get_parent().add_child(n)
		out.append({"kind": "bone", "shape": "cylinder", "name": label, "node": n, "meshes": meshes})
	# The spinal column: a cylinder over the vertebrae riding each spine bone of the rig (lumbar,
	# thoracic, cervical), so it follows the back as it bends.
	for b in gore._bones.keys():
		var holder: Node = gore._bones[b].node
		if not is_instance_valid(holder):
			continue
		var verts := []
		for c in holder.get_children():
			if c is MeshInstance3D and c.has_meta("pid") and GoreInternals._piece_name(c.get_meta("pid")).contains("vertebra"):
				verts.append(c)
		if verts.is_empty():
			continue
		var n := Node3D.new()
		n.name = "Volume_spine_" + gore.skeleton.get_bone_name(b)
		n.transform = (holder as Node3D).transform * _fit_stack(verts)
		holder.get_parent().add_child(n)
		out.append({"kind": "bone", "shape": "cylinder", "name": "spine (%s)" % gore.skeleton.get_bone_name(b), "node": n,
				"meshes": verts, "spine": true})
	# Joint spheres, where each limb region starts (its root bone's head).
	for region in gore._region_root.keys():
		var base := String(gore._region_base(region))
		if not LIMB_REGIONS.has(base):
			continue
		var root: int = gore._region_root[region]
		var parent := gore.skeleton.get_bone_parent(root)
		var r: float = gore._hitbox_radius.get(gore._hitbox_owner[root], 0.04)
		if parent >= 0 and not (base in ["arm_upper", "leg_upper"]):
			r = minf(r, float(gore._hitbox_radius.get(gore._hitbox_owner[parent], r)))
		r *= JOINT_RADIUS
		var att: Node3D = gore._get_attachment(root)
		var n := Node3D.new()
		n.name = "Joint_" + String(region)
		var head_w: Vector3 = gore.skeleton.global_transform * gore.skeleton.get_bone_global_pose(root).origin
		n.transform = Transform3D(Basis.from_scale(Vector3.ONE * r), att.global_transform.affine_inverse() * head_w)
		att.add_child(n)
		out.append({"kind": "joint", "shape": "ellipsoid", "name": JOINT_NAMES.get(base, base) + " " + ("left" if String(region).ends_with("_l") else "right"),
				"region": region, "node": n, "meshes": [], "bone": root})
	# The leg bone cylinders run on through the knee sphere (the femur's down, the tibia's up), so a
	# round through the knee also strikes bone.
	for vol in out.duplicate():
		if vol.shape != "cylinder" or vol.get("spine", false):
			continue
		var nm: String = vol.name
		if not (nm.contains("femur") or nm.contains("tibia")):
			continue
		var side := "left" if nm.begins_with("left") else "right"
		for j in out:
			if j.kind == "joint" and j.name == "knee " + side:
				var jn: Node3D = j.node
				_extend_through(vol.node, jn.global_transform.origin, jn.global_transform.basis.x.length())
	# Organ ellipsoids.
	var organs := GoreInternals.organ_nodes(gore)
	for vname in ORGAN_VOLUMES.keys():
		var meshes := organs.filter(func(o): return (ORGAN_VOLUMES[vname] as Array).has(String(o.get_meta("organ"))))
		if meshes.is_empty():
			continue
		var parent: Node3D = meshes[0].get_parent()
		var pts := PackedVector3Array()
		var inv := parent.global_transform.affine_inverse()
		var top := INF
		if vname == "abdomen":
			# The lower abdomen: below the top of the small intestine (the transverse colon and
			# stomach above it are left out).
			top = -INF
			for o in meshes:
				if o.get_meta("organ") == "small_intestine":
					var bx: AABB = o.global_transform * o.mesh.get_aabb()
					top = maxf(top, bx.end.y)
			if top == -INF:
				top = INF
		for o in meshes:
			var arr: Array = o.mesh.surface_get_arrays(0)
			for v in arr[Mesh.ARRAY_VERTEX]:
				var w: Vector3 = o.global_transform * v
				if w.y <= top:
					pts.append(inv * w)
		if pts.is_empty():
			continue
		var box := AABB(pts[0], Vector3.ZERO)
		for p in pts:
			box = box.expand(p)
		var n := Node3D.new()
		n.name = "Volume_" + vname
		n.transform = Transform3D(Basis.from_scale(box.size * 0.5 * ELLIPSOID_FILL), box.get_center())
		parent.add_child(n)
		out.append({"kind": "organ", "shape": "ellipsoid", "name": vname, "node": n, "meshes": meshes})
	gore.set_meta("gore_volumes", out)
	return out


## Cylinder along the bone's long axis (principal axis of its vertices), from end to end, as wide as
## the shaft plus some of the joint ends.
static func _fit_cylinder(meshes: Array) -> Transform3D:
	var pts := PackedVector3Array()
	for mi in meshes:
		var arr: Array = (mi as MeshInstance3D).mesh.surface_get_arrays(0)
		for v in arr[Mesh.ARRAY_VERTEX]:
			pts.append((mi as MeshInstance3D).transform * v)
	var mean := Vector3.ZERO
	for p in pts:
		mean += p
	mean /= pts.size()
	# Principal axis by power iteration on the covariance.
	var cxx := 0.0
	var cxy := 0.0
	var cxz := 0.0
	var cyy := 0.0
	var cyz := 0.0
	var czz := 0.0
	for p in pts:
		var d := p - mean
		cxx += d.x * d.x
		cxy += d.x * d.y
		cxz += d.x * d.z
		cyy += d.y * d.y
		cyz += d.y * d.z
		czz += d.z * d.z
	var axis := Vector3(1, 1, 1).normalized()
	for i in 40:
		axis = Vector3(cxx * axis.x + cxy * axis.y + cxz * axis.z, cxy * axis.x + cyy * axis.y + cyz * axis.z,
				cxz * axis.x + cyz * axis.y + czz * axis.z).normalized()
	var proj := PackedFloat32Array()
	for p in pts:
		proj.append((p - mean).dot(axis))
	var sorted := proj.duplicate()
	sorted.sort()
	var lo: float = sorted[int(sorted.size() * 0.01)]
	var hi: float = sorted[int(sorted.size() * 0.99) - 1]
	# Re-centre the axis on the shaft (the femoral neck, condyles etc. pull the mean off it): the line
	# through the centroids of two slices of the shaft.
	var c1 := Vector3.ZERO
	var c2 := Vector3.ZERO
	var n1 := 0
	var n2 := 0
	for i in pts.size():
		var f := (proj[i] - lo) / maxf(hi - lo, 1e-6)
		if f > 0.25 and f < 0.4:
			c1 += pts[i]
			n1 += 1
		elif f > 0.6 and f < 0.75:
			c2 += pts[i]
			n2 += 1
	if n1 > 3 and n2 > 3:
		c1 /= n1
		c2 /= n2
		var na := (c2 - c1).normalized()
		axis = na if na.dot(axis) > 0.0 else -na
		mean = (c1 + c2) * 0.5
		for i in pts.size():
			proj[i] = (pts[i] - mean).dot(axis)
		sorted = proj.duplicate()
		sorted.sort()
		lo = sorted[int(sorted.size() * 0.01)]
		hi = sorted[int(sorted.size() * 0.99) - 1]
	var mid_lo := lerpf(lo, hi, 0.2)
	var mid_hi := lerpf(lo, hi, 0.8)
	var shaft := PackedFloat32Array()
	var all := PackedFloat32Array()
	for i in pts.size():
		var d := pts[i] - mean
		var r := (d - axis * proj[i]).length()
		all.append(r)
		if proj[i] > mid_lo and proj[i] < mid_hi:
			shaft.append(r)
	shaft.sort()
	all.sort()
	var r_shaft: float = shaft[int(shaft.size() * 0.5)] if shaft.size() > 0 else all[all.size() / 2]
	var radius := r_shaft * 1.2
	var centre := mean + axis * (lo + hi) * 0.5
	var half := (hi - lo) * 0.5
	var u := axis.cross(Vector3.UP if absf(axis.y) < 0.9 else Vector3.RIGHT).normalized()
	var w := u.cross(axis).normalized()
	return Transform3D(Basis(u * radius, axis * half, w * radius), centre)


## A cylinder over a stack of vertebrae: along the line from the lowest vertebra's centre to the
## highest's (end to end), as wide as the vertebral bodies plus part of the arches.
static func _fit_stack(meshes: Array) -> Transform3D:
	var cents := []
	var pts := PackedVector3Array()
	for mi in meshes:
		var arr: Array = (mi as MeshInstance3D).mesh.surface_get_arrays(0)
		var c := Vector3.ZERO
		var k := 0
		for v in arr[Mesh.ARRAY_VERTEX]:
			var p: Vector3 = (mi as MeshInstance3D).transform * v
			pts.append(p)
			c += p
			k += 1
		cents.append(c / maxf(k, 1))
	cents.sort_custom(func(a, b): return a.y < b.y)
	var axis: Vector3 = (cents[cents.size() - 1] - cents[0])
	if axis.length() < 0.01 or cents.size() < 2:
		axis = Vector3.UP
	axis = axis.normalized()
	var base: Vector3 = cents[0]
	var lo := INF
	var hi := -INF
	var rad := PackedFloat32Array()
	for p in pts:
		var t := (p - base).dot(axis)
		lo = minf(lo, t)
		hi = maxf(hi, t)
		rad.append((p - base - axis * t).length())
	rad.sort()
	var radius: float = rad[int(rad.size() * 0.5)]
	var centre := base + axis * (lo + hi) * 0.5
	var u := axis.cross(Vector3.FORWARD if absf(axis.z) < 0.9 else Vector3.RIGHT).normalized()
	var w := u.cross(axis).normalized()
	return Transform3D(Basis(u * radius, axis * (hi - lo) * 0.5, w * radius), centre)


## Lengthens a cylinder volume (along its axis, at the nearer end) so it passes through a sphere
## (world centre `c`, radius r) and out the far side.
static func _extend_through(n: Node3D, c: Vector3, r: float) -> void:
	var g := n.global_transform
	var axis := g.basis.y
	var half := axis.length()
	var ax := axis / half
	var top := g.origin + ax * half
	var bot := g.origin - ax * half
	var t := (c - g.origin).dot(ax)
	if t >= 0.0:
		top = g.origin + ax * maxf(half, t + r)
	else:
		bot = g.origin - ax * maxf(half, -t + r)
	var nc := (top + bot) * 0.5
	var nb := g.basis
	nb.y = ax * (top - bot).length() * 0.5
	n.global_transform = Transform3D(nb, nc)


## Volume hits along the segment a -> b, in the same form as GoreInternals.trace_segment:
## {kind, node (the mesh to break / wound), name, pid, entry, exit, normal, t_in, t_out, s, s_out}.
static func trace(gore: GoreComponent, a: Vector3, b: Vector3) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for vol in build(gore):
		var n: Node3D = vol.node
		if not is_instance_valid(n) or not n.is_inside_tree() or not gore.skeleton.is_ancestor_of(n):
			continue   # gone with a severed limb
		var gx := n.global_transform
		# Quick reject: the segment against the volume's bounding sphere.
		var br := gx.basis.x.length() + gx.basis.y.length() + gx.basis.z.length()
		var ab := b - a
		var tq := clampf((gx.origin - a).dot(ab) / maxf(ab.length_squared(), 1e-12), 0.0, 1.0)
		if (a + ab * tq).distance_squared_to(gx.origin) > br * br:
			continue
		var inv := gx.affine_inverse()
		var la := inv * a
		var lb := inv * b
		var r: Vector2 = _hit_cylinder(la, lb) if vol.shape == "cylinder" else _hit_sphere(la, lb)
		if r.x < 0.0:
			continue
		var p_in := a.lerp(b, r.x)
		var p_out := a.lerp(b, r.y)
		var lp := la.lerp(lb, r.x)
		var ln := Vector3(lp.x, 0.0, lp.z) if vol.shape == "cylinder" and absf(lp.y) < 0.999 else lp
		if vol.shape == "cylinder" and absf(lp.y) >= 0.999:
			ln = Vector3(0, signf(lp.y), 0)
		var normal := (gx.basis.inverse().transposed() * ln).normalized()
		if vol.kind == "joint":
			if gore._is_severed(vol.bone):
				continue
			out.append({"kind": "joint", "node": n, "name": vol.name, "pid": "", "region": vol.region,
					"entry": p_in, "exit": p_out, "normal": normal, "t_in": r.x, "t_out": r.y, "s": 0.0, "s_out": 0.0,
					"volume": n})
			continue
		var target := _nearest_mesh(vol.meshes, p_in)
		if target == null or not gore.skeleton.is_ancestor_of(target):
			continue   # (a bone carried off with a severed limb)
		if vol.kind == "bone" and target.get_meta("broken", false):
			continue
		out.append({"kind": vol.kind, "node": target, "name": GoreInternals._piece_name(target.get_meta("pid", "")) if vol.kind == "bone" else vol.name,
				"segment": vol.name, "pid": String(target.get_meta("pid", "")),
				"entry": p_in, "exit": p_out, "normal": normal, "t_in": r.x, "t_out": r.y, "s": 0.0, "s_out": 0.0,
				"volume": n})
	return out


## Organ volumes the cone a (radius ra) -> b (radius rb) reaches into without the path passing
## through them. Returns their names.
static func cone_organs(gore: GoreComponent, a: Vector3, b: Vector3, ra: float, rb: float, exclude: Array) -> Array:
	var out := []
	for vol in build(gore):
		if vol.kind != "organ" or exclude.has(vol.name) or not is_instance_valid(vol.node):
			continue
		var gx: Transform3D = (vol.node as Node3D).global_transform
		var c := gx.origin
		var ab := b - a
		var t := clampf((c - a).dot(ab) / maxf(ab.length_squared(), 1e-8), 0.0, 1.0)
		var q := a + ab * t
		# Distance from the axis point to the ellipsoid surface, approximately: scale the offset into
		# the unit sphere and back along the same direction.
		var off := q - c
		var lu := gx.affine_inverse().basis * off
		var dist_surface := off.length() * (1.0 - 1.0 / maxf(lu.length(), 1e-6)) if lu.length() > 1.0 else 0.0
		if dist_surface <= lerpf(ra, rb, t) * 1.3:
			out.append(vol.name)
	return out


## Whether a volume is still part of the body (its bone or organ hasn't gone with a severed limb).
static func attached(gore: GoreComponent, vol: Dictionary) -> bool:
	if vol.kind == "joint":
		return is_instance_valid(vol.node) and not gore._is_severed(vol.bone)
	return is_instance_valid(vol.node) and (vol.meshes as Array).any(func(m): return is_instance_valid(m) and gore.skeleton.is_ancestor_of(m))


static func _nearest_mesh(meshes: Array, p: Vector3) -> MeshInstance3D:
	var best: MeshInstance3D = null
	var bd := INF
	for m in meshes:
		if not is_instance_valid(m):
			continue
		var d: float = (m.global_transform * (m as MeshInstance3D).mesh.get_aabb().get_center()).distance_to(p)
		if d < bd:
			bd = d
			best = m
	return best


## Segment a->b against the unit sphere: (t_in, t_out) in 0..1, or (-1, -1).
static func _hit_sphere(a: Vector3, b: Vector3) -> Vector2:
	var d := b - a
	var A := d.dot(d)
	var B := 2.0 * a.dot(d)
	var C := a.dot(a) - 1.0
	var disc := B * B - 4.0 * A * C
	if A < 1e-12 or disc < 0.0:
		return Vector2(-1, -1)
	var s := sqrt(disc)
	var t0 := (-B - s) / (2.0 * A)
	var t1 := (-B + s) / (2.0 * A)
	if t1 < 0.0 or t0 > 1.0:
		return Vector2(-1, -1)
	return Vector2(maxf(t0, 0.0), minf(t1, 1.0))


## Segment a->b against the unit capped cylinder (axis y, |y| <= 1, radius 1).
static func _hit_cylinder(a: Vector3, b: Vector3) -> Vector2:
	var d := b - a
	var t0 := 0.0
	var t1 := 1.0
	# Side: x² + z² <= 1.
	var A := d.x * d.x + d.z * d.z
	var B := 2.0 * (a.x * d.x + a.z * d.z)
	var C := a.x * a.x + a.z * a.z - 1.0
	if A < 1e-12:
		if C > 0.0:
			return Vector2(-1, -1)
	else:
		var disc := B * B - 4.0 * A * C
		if disc < 0.0:
			return Vector2(-1, -1)
		var s := sqrt(disc)
		t0 = maxf(t0, (-B - s) / (2.0 * A))
		t1 = minf(t1, (-B + s) / (2.0 * A))
	# Caps: -1 <= y <= 1.
	if absf(d.y) < 1e-12:
		if absf(a.y) > 1.0:
			return Vector2(-1, -1)
	else:
		var ya := (-1.0 - a.y) / d.y
		var yb := (1.0 - a.y) / d.y
		t0 = maxf(t0, minf(ya, yb))
		t1 = minf(t1, maxf(ya, yb))
	if t0 > t1:
		return Vector2(-1, -1)
	return Vector2(t0, t1)
