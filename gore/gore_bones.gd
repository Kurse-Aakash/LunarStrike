## Procedural anatomical skeleton fitted to a humanoid rig: humerus, radius + ulna, hand bones and
## phalanges, femur, tibia + fibula, foot bones, clavicles, vertebral column, ribcage + sternum,
## pelvis and skull. Built once from the rig's rest pose, one mesh per bone, each riding its bone
## rigidly (bones don't bend). GoreComponent uses them for severed limbs and stumps, and they can be
## shown for an x-ray view.
##
## Sizes are average adult measurements (metres), scaled by the character's height.
class_name GoreBones
extends RefCounted

const SEGS := 12
const BONE_COLOR := Color(0.89, 0.85, 0.75)
const MARROW_COLOR := Color(0.55, 0.12, 0.1)

static var _bone_mat: StandardMaterial3D
static var _cart_mat: StandardMaterial3D
const CARTILAGE_COLOR := Color(0.78, 0.8, 0.84)
static var _gore: GoreComponent
static var _stub_mat: StandardMaterial3D


## Builds bone meshes for every recognised bone. Returns bone index -> info dictionary:
##   mesh: ArrayMesh in bone-local space (+Y along the bone)
##   node: MeshInstance3D attached to the bone (hidden unless `visible`)
##   prox / dist: Array of [local offset, radius] of the bone shafts at each end (for cut stubs)
static func build(gore: GoreComponent, visible := false) -> Dictionary:
	var skel := gore.skeleton
	_gore = gore
	var out := {}
	var height := 0.0
	for b in skel.get_bone_count():
		height = maxf(height, (skel.global_transform * skel.get_bone_global_rest(b).origin).y)
	var s := clampf(height / 1.68, 0.5, 2.0)   # head joint of an average adult sits ~1.68 m up
	for b in skel.get_bone_count():
		var info := _recipe(skel, b, s)
		if info.is_empty():
			continue
		var mi := MeshInstance3D.new()
		mi.name = "Bone_" + skel.get_bone_name(b)
		mi.mesh = info.mesh
		mi.material_override = bone_material()
		mi.visible = visible
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		gore._get_attachment(b).add_child(mi)
		info.node = mi
		out[b] = info
	# Real anatomy (BodyParts3D meshes fitted to this rig) replaces the procedural shapes.
	if gore.anatomical_meshes and GoreAnatomy.load_data(gore.anatomy_glb, gore.anatomy_json):
		var fitted := GoreAnatomy.fit(gore)
		for b in fitted.bones.keys():
			var cont := Node3D.new()
			cont.name = "BoneSet_" + skel.get_bone_name(b)
			cont.visible = visible
			for e in fitted.bones[b]:
				var pm := MeshInstance3D.new()
				pm.name = "Bone_%s_%s" % [skel.get_bone_name(b), e[2]]
				pm.mesh = e[0]
				pm.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
				pm.transform = e[1]
				pm.set_meta("pid", e[2])
				if GoreAnatomy.is_cartilage(e[2]):
					pm.set_meta("cartilage", true)
				pm.material_override = material_for(pm)
				cont.add_child(pm)
			gore._get_attachment(b).add_child(cont)
			if out.has(b):
				(out[b].node as Node).free()
				out[b].node = cont
				out[b].pieces = fitted.bones[b]
			else:
				out[b] = {"node": cont, "mesh": null, "pieces": fitted.bones[b], "prox": [], "dist": []}
	return out


## Hyaline cartilage (the costal cartilages joining the ribs to the sternum): bluish white, smooth.
static func cartilage_material() -> StandardMaterial3D:
	if _cart_mat == null:
		_cart_mat = StandardMaterial3D.new()
		_cart_mat.albedo_color = CARTILAGE_COLOR
		_cart_mat.roughness = 0.3
		_cart_mat.rim_enabled = true
		_cart_mat.rim = 0.25
		_cart_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	return _cart_mat


## The material for a skeleton piece: cartilage or bone.
static func material_for(mi: Node) -> StandardMaterial3D:
	return cartilage_material() if mi.get_meta("cartilage", false) else bone_material()


static func bone_material() -> StandardMaterial3D:
	if _bone_mat == null:
		_bone_mat = StandardMaterial3D.new()
		_bone_mat.albedo_color = BONE_COLOR
		_bone_mat.roughness = 0.6
		_bone_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	return _bone_mat


# ----------------------------------------------------------------------------- recipes

## Extent of the body surface owned by bone b, in a world-aligned frame at the bone's head
## (x = side, y = up, z = forward), from the rest-pose mesh.
static func _body_extents(skel: Skeleton3D, b: int, body_only := false) -> Dictionary:
	if _gore == null:
		return {}
	# body_only: just the skin mesh named "Body" (no hair or clothing), when there is one.
	var use_all := not body_only
	if body_only:
		use_all = true
		for md in _gore._mesh_data:
			if String((md.mi as Node).name).to_lower() == "body":
				use_all = false
	var rg := skel.get_bone_global_rest(b)
	var mn := Vector3(INF, INF, INF)
	var mx := -mn
	var n := 0
	for md in _gore._mesh_data:
		if not use_all and String((md.mi as Node).name).to_lower() != "body":
			continue
		var ov: Dictionary = md.get("owner_verts", {})
		if not ov.has(b):
			continue
		var bind := _gore._bind_for(md, b)
		for v in (ov[b] as PackedVector3Array):
			var w := rg.basis * (bind * v)   # bone-local -> world-aligned offset from the head
			mn = mn.min(w)
			mx = mx.max(w)
			n += 1
	if n < 20:
		return {}
	return {"min": mn, "max": mx}

static func _length(skel: Skeleton3D, b: int, fallback: float) -> float:
	var l := 0.0
	for c in skel.get_bone_children(b):
		l = maxf(l, skel.get_bone_rest(c).origin.length())
	return l if l > 0.005 else fallback


## Bone-local axes: lateral (away from the body's midline), anterior (forward), along the bone.
static func _axes(skel: Skeleton3D, b: int) -> Array:
	var rg := skel.get_bone_global_rest(b)
	var inv := rg.basis.inverse()
	var y := Vector3.UP
	var side := signf(rg.origin.x)
	if side == 0.0:
		side = 1.0
	var fwd := (inv * Vector3(0, 0, 1)).normalized()
	fwd = (fwd - y * fwd.dot(y))
	if fwd.length() < 0.2:
		fwd = (inv * Vector3(0, 1, 0))
		fwd = fwd - y * fwd.dot(y)
	fwd = fwd.normalized()
	var lat := (inv * Vector3(side, 0, 0))
	lat = (lat - y * lat.dot(y) - fwd * lat.dot(fwd))
	if lat.length() < 0.2:
		lat = y.cross(fwd)
	lat = lat.normalized()
	return [lat, fwd, side, inv]


static func _recipe(skel: Skeleton3D, b: int, s: float) -> Dictionary:
	var name := skel.get_bone_name(b).to_lower()
	var c := GoreComponent.classify_bone(name)
	var base: String = c[0]
	var ax := _axes(skel, b)
	var lat: Vector3 = ax[0]
	var fwd: Vector3 = ax[1]
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var prox := []
	var dist := []
	var is_finger := false
	for k in ["thumb", "index", "middle", "ring", "pinky"]:
		if name.contains(k):
			is_finger = true

	if is_finger:
		var L := _length(skel, b, 0.018 * s)
		var r := 0.0045 * s if name.contains("_01") or name.contains("thumb") else 0.0036 * s
		_lathe(st, lat, fwd, [[0.0, r * 1.2], [0.15 * L, r * 0.9], [0.8 * L, r * 0.8], [L, r * 1.1], [L + r * 0.6, r * 0.5]])
		prox = [[Vector3.ZERO, r]]
		dist = [[Vector3(0, L, 0), r]]
	elif name.contains("twist") or name.contains("root") or name.contains("ik") or name.contains("eye"):
		return {}
	elif base == "arm_upper":   # humerus
		var L := _length(skel, b, 0.29 * s)
		_lathe(st, lat, fwd, [
			[-0.012 * s, 0.009 * s], [0.0, 0.02 * s], [0.02 * s, 0.024 * s, 0.023 * s], [0.045 * s, 0.02 * s],
			[0.08 * s, 0.013 * s], [0.15 * s, 0.011 * s], [L - 0.08 * s, 0.011 * s, 0.010 * s],
			[L - 0.04 * s, 0.02 * s, 0.012 * s], [L - 0.015 * s, 0.03 * s, 0.015 * s],
			[L + 0.004 * s, 0.026 * s, 0.013 * s], [L + 0.012 * s, 0.012 * s, 0.008 * s]])
		prox = [[Vector3.ZERO, 0.011 * s]]
		dist = [[Vector3(0, L, 0), 0.011 * s]]
	elif base == "arm_lower":   # radius (thumb side) + ulna
		var L := _length(skel, b, 0.25 * s)
		var tdir := _thumb_dir(skel, b, lat)
		var ro := tdir * 0.011 * s
		var uo := -tdir * 0.011 * s
		_lathe(st, lat, fwd, [
			[-0.022 * s, 0.009 * s, 0.012 * s], [0.0, 0.014 * s, 0.016 * s], [0.03 * s, 0.009 * s, 0.01 * s],
			[0.1 * s, 0.0068 * s], [L - 0.03 * s, 0.0048 * s], [L, 0.0075 * s], [L + 0.008 * s, 0.004 * s]], uo)
		_lathe(st, lat, fwd, [
			[-0.004 * s, 0.008 * s], [0.006 * s, 0.0105 * s], [0.022 * s, 0.0068 * s], [0.1 * s, 0.0072 * s],
			[L - 0.04 * s, 0.009 * s, 0.008 * s], [L - 0.01 * s, 0.016 * s, 0.011 * s],
			[L + 0.004 * s, 0.014 * s, 0.009 * s], [L + 0.011 * s, 0.006 * s]], ro)
		prox = [[uo, 0.009 * s], [ro, 0.007 * s]]
		dist = [[uo + Vector3(0, L, 0), 0.005 * s], [ro + Vector3(0, L, 0), 0.0095 * s]]
	elif base == "hand":   # carpals + metacarpals
		_ellipsoid(st, lat, fwd, Vector3(0, 0.022 * s, 0), Vector3(0.022, 0.02, 0.011) * s)
		for ch in skel.get_bone_children(b):
			var tip := skel.get_bone_rest(ch).origin
			var start := Vector3(tip.x * 0.35, 0.035 * s, tip.z * 0.35)
			if skel.get_bone_name(ch).to_lower().contains("thumb"):
				start = Vector3(tip.x * 0.2, 0.012 * s, tip.z * 0.2)
			_tube(st, [start, start.lerp(tip, 0.5), tip], [0.0055 * s, 0.004 * s, 0.0052 * s])
		prox = [[Vector3(0, 0.004 * s, 0), 0.012 * s]]
	elif base == "leg_upper":   # femur
		var L := _length(skel, b, 0.45 * s)
		_lathe(st, lat, fwd, [
			[-0.012 * s, 0.01 * s], [0.0, 0.022 * s], [0.02 * s, 0.025 * s], [0.045 * s, 0.02 * s],
			[0.07 * s, 0.016 * s], [0.12 * s, 0.0145 * s], [L - 0.1 * s, 0.0145 * s],
			[L - 0.05 * s, 0.024 * s, 0.018 * s], [L - 0.02 * s, 0.04 * s, 0.028 * s],
			[L, 0.036 * s, 0.026 * s], [L + 0.01 * s, 0.016 * s, 0.012 * s]])
		prox = [[Vector3.ZERO, 0.0145 * s]]
		dist = [[Vector3(0, L, 0), 0.0145 * s]]
	elif base == "leg_lower":   # tibia (front, inner) + fibula (outer, back)
		var L := _length(skel, b, 0.43 * s)
		var to := -lat * 0.006 * s + fwd * 0.004 * s
		var fo := lat * 0.027 * s - fwd * 0.007 * s
		_lathe(st, lat, fwd, [
			[-0.006 * s, 0.022 * s, 0.017 * s], [0.004 * s, 0.036 * s, 0.026 * s], [0.03 * s, 0.03 * s, 0.022 * s],
			[0.08 * s, 0.016 * s, 0.015 * s], [0.15 * s, 0.013 * s], [L - 0.06 * s, 0.013 * s],
			[L - 0.02 * s, 0.02 * s, 0.017 * s], [L + 0.004 * s, 0.022 * s, 0.017 * s], [L + 0.012 * s, 0.012 * s]], to)
		_lathe(st, lat, fwd, [
			[0.012 * s, 0.009 * s], [0.03 * s, 0.008 * s], [0.06 * s, 0.0055 * s], [L - 0.05 * s, 0.006 * s],
			[L + 0.004 * s, 0.0095 * s], [L + 0.025 * s, 0.006 * s]], fo)
		prox = [[to, 0.013 * s], [fo, 0.006 * s]]
		dist = [[to + Vector3(0, L, 0), 0.013 * s], [fo + Vector3(0, L, 0), 0.006 * s]]
	elif base == "foot" and not name.contains("ball") and not name.contains("toe"):   # tarsals + metatarsals
		var L := _length(skel, b, 0.15 * s)
		_ellipsoid(st, lat, fwd, Vector3(0, 0.02 * s, 0), Vector3(0.022, 0.03, 0.02) * s)
		_ellipsoid(st, lat, fwd, Vector3(0, -0.005 * s, -0.012 * s) + fwd * -0.02 * s, Vector3(0.017, 0.025, 0.02) * s)
		for i in 5:
			var off := lat * (-0.022 + 0.011 * i) * s
			_tube(st, [Vector3(0, 0.05 * s, 0) + off * 0.6, Vector3(0, L * 0.7, 0) + off * 0.9, Vector3(0, L, 0) + off],
				[0.006 * s, 0.0045 * s, 0.0058 * s])
		prox = [[Vector3(0, 0.01 * s, 0), 0.013 * s]]
	elif name.begins_with("ball") or (base == "foot" and name.contains("ball")):   # toe phalanges
		for i in 5:
			var off := lat * (-0.022 + 0.011 * i) * s
			var len := (0.035 - 0.004 * absf(i - 1)) * s
			_tube(st, [off, Vector3(0, len * 0.5, 0) + off, Vector3(0, len, 0) + off], [0.005 * s, 0.0038 * s, 0.0042 * s])
		prox = [[Vector3.ZERO, 0.006 * s]]
	elif name.contains("clavicle"):
		var L := _length(skel, b, 0.15 * s)
		_tube(st, [Vector3(0, 0, 0), Vector3(0, L * 0.3, 0) + fwd * 0.008 * s, Vector3(0, L * 0.7, 0) - fwd * 0.004 * s,
			Vector3(0, L, 0) - fwd * 0.008 * s], [0.0075 * s, 0.0058 * s, 0.006 * s, 0.009 * s])
		# shoulder blade on the back
		var rg := skel.get_bone_global_rest(b)
		var sd := signf(rg.origin.x) if rg.origin.x != 0.0 else 1.0
		var sp := skel.get_bone_parent(b)
		var back_z := -0.085 * s
		if sp >= 0:
			var pe := _body_extents(skel, sp)
			if not pe.is_empty():
				# parent (upper spine) extents are relative to its own head; shift to this bone's head
				back_z = (pe.min as Vector3).z + (skel.get_bone_global_rest(sp).origin - rg.origin).z + 0.02 * s
		_ellipsoid_frame(st, rg.basis.inverse(), Vector3(sd * 0.085 * s, -0.075 * s, back_z), Vector3(0.045, 0.065, 0.01) * s)
		prox = [[Vector3.ZERO, 0.007 * s]]
		dist = [[Vector3(0, L, 0) - fwd * 0.008 * s, 0.008 * s]]
	elif base == "neck":   # cervical vertebrae
		var L := _length(skel, b, 0.1 * s)
		var ext := _body_extents(skel, b)
		var depth := 0.0
		if not ext.is_empty():
			depth = (ext.min as Vector3).z + 0.055 * s
		_vertebrae(st, lat, fwd, L, 0.011 * s, 0.012 * s, s, depth)
		prox = [[fwd * depth, 0.011 * s]]
		dist = [[Vector3(0, L, 0) + fwd * depth, 0.011 * s]]
	elif base == "head":   # skull
		var inv := skel.get_bone_global_rest(b).basis.inverse()
		var ext := _body_extents(skel, b)
		var top := 0.2 * s
		var back := -0.09 * s
		var front := 0.11 * s
		var half_w := 0.075 * s
		if not ext.is_empty():
			top = (ext.max as Vector3).y
			back = (ext.min as Vector3).z
			front = (ext.max as Vector3).z
			half_w = ((ext.max as Vector3).x - (ext.min as Vector3).x) * 0.5
		# cranium: ~6 mm of scalp all round; face: maxilla, cheekbones, mandible
		var cr := Vector3(half_w - 0.008 * s, 0.085 * s, (front - back) * 0.5 - 0.02 * s)
		var cc := Vector3(0, top - 0.006 * s - cr.y, back + 0.006 * s + cr.z)
		_ellipsoid_frame(st, inv, cc, cr, 12, 16)
		var face_z := front - 0.022 * s
		_ellipsoid_frame(st, inv, Vector3(0, cc.y - 0.07 * s, face_z - 0.02 * s), Vector3(0.032, 0.024, 0.022) * s)
		for sd in [-1.0, 1.0]:
			_ellipsoid_frame(st, inv, Vector3(sd * 0.045 * s, cc.y - 0.045 * s, face_z - 0.03 * s), Vector3(0.016, 0.01, 0.018) * s)
		# mandible: chin -> body along each side -> angle -> ramus up to the joint in front of the ear
		var chin := Vector3(0, cc.y - 0.128 * s, face_z - 0.01 * s)
		var jaw := []
		for sd in [-1.0, 1.0]:
			var side_pts := [
				chin + Vector3(sd * 0.012 * s, 0, 0),
				Vector3(sd * half_w * 0.45, cc.y - 0.122 * s, face_z - 0.035 * s),
				Vector3(sd * half_w * 0.66, cc.y - 0.112 * s, cc.z + 0.03 * s),   # angle of the jaw
				Vector3(sd * half_w * 0.7, cc.y - 0.075 * s, cc.z + 0.02 * s),
				Vector3(sd * half_w * 0.72, cc.y - 0.045 * s, cc.z + 0.012 * s)]  # joint
			var lp := []
			for p in side_pts:
				lp.append(inv * p)
			_tube(st, lp, [0.009 * s, 0.008 * s, 0.008 * s, 0.006 * s, 0.006 * s], 8)
		_ellipsoid_frame(st, inv, chin + Vector3(0, 0.004 * s, -0.004 * s), Vector3(0.016, 0.012, 0.01) * s)
		prox = [[inv * Vector3(0, 0, cc.z - 0.02 * s), 0.011 * s]]
	elif name.contains("pelvis"):
		_pelvis(st, skel, b, lat, fwd, s)
		prox = []
	elif name.contains("spine"):
		var L := _length(skel, b, 0.1 * s)
		var lumbar := name.contains("01") or name.contains("02")
		var ext := _body_extents(skel, b)
		var body_r := (0.02 if lumbar else 0.015) * s
		var spin := (0.02 if lumbar else 0.013) * s
		# vertebral bodies sit about 5 cm (lumbar) / 4 cm (thoracic) inside the back skin
		var depth := 0.0
		if not ext.is_empty():
			depth = (ext.min as Vector3).z + (0.065 if lumbar else 0.072) * s
		_vertebrae(st, lat, fwd, minf(L, 0.3 * s) if not lumbar else L, body_r, spin, s, depth)
		if not lumbar:
			_ribcage(st, skel, b, s, ext, depth)
		prox = [[Vector3.ZERO, 0.018 * s]]
		dist = [[Vector3(0, L, 0), 0.015 * s]]
	else:
		return {}

	st.generate_normals()
	return {"mesh": st.commit(), "prox": prox, "dist": dist}


static func _thumb_dir(skel: Skeleton3D, forearm: int, fallback: Vector3) -> Vector3:
	# Direction of the thumb across the forearm: that's where the radius lies.
	for h in skel.get_bone_children(forearm):
		for f in skel.get_bone_children(h):
			if skel.get_bone_name(f).to_lower().contains("thumb"):
				var hand_rest := skel.get_bone_rest(h)
				var p := hand_rest * skel.get_bone_rest(f).origin   # thumb base in forearm space
				var d := p - Vector3(0, p.y, 0)
				if d.length() > 0.001:
					return d.normalized()
	return fallback


# ----------------------------------------------------------------------------- shapes

## Surface of revolution along +Y. rings: [y, r] or [y, rx (lateral), rz (anterior)].
static func _lathe(st: SurfaceTool, lat: Vector3, fwd: Vector3, rings: Array, offset := Vector3.ZERO, segs := SEGS) -> void:
	var verts := []
	for r in rings:
		var rx: float = r[1]
		var rz: float = r[2] if r.size() > 2 else r[1]
		var row := []
		for i in segs:
			var a := TAU * i / segs
			row.append(offset + Vector3(0, r[0], 0) + lat * cos(a) * rx + fwd * sin(a) * rz)
		verts.append(row)
	for ri in verts.size() - 1:
		for i in segs:
			var j := (i + 1) % segs
			_quad(st, verts[ri][i], verts[ri][j], verts[ri + 1][j], verts[ri + 1][i])
	var bottom: Vector3 = offset + Vector3(0, rings[0][0], 0)
	var top: Vector3 = offset + Vector3(0, rings[rings.size() - 1][0], 0)
	for i in segs:
		var j := (i + 1) % segs
		_tri(st, bottom, verts[0][j], verts[0][i])
		_tri(st, top, verts[verts.size() - 1][i], verts[verts.size() - 1][j])


static func _ellipsoid(st: SurfaceTool, lat: Vector3, fwd: Vector3, center: Vector3, radii: Vector3, rings := 8) -> void:
	var rr := []
	for k in range(1, rings):
		var t := PI * k / rings
		rr.append([-cos(t) * radii.y, sin(t) * radii.x, sin(t) * radii.z])
	var poles := [[-radii.y, 0.0005, 0.0005]] + rr + [[radii.y, 0.0005, 0.0005]]
	_lathe(st, lat, fwd, poles, center)


## Tube through points (in bone-local space), with per-point or single radius.
static func _tube(st: SurfaceTool, pts: Array, radii: Array, segs := 8) -> void:
	var n := pts.size()
	var rows := []
	var prev_side := Vector3.ZERO
	for i in n:
		var p: Vector3 = pts[i]
		var t: Vector3 = ((pts[mini(i + 1, n - 1)] as Vector3) - (pts[maxi(i - 1, 0)] as Vector3)).normalized()
		var side := prev_side
		if side == Vector3.ZERO or absf(side.dot(t)) > 0.95:
			side = t.cross(Vector3.FORWARD if absf(t.z) < 0.9 else Vector3.RIGHT)
		side = (side - t * side.dot(t)).normalized()
		prev_side = side
		var up := t.cross(side).normalized()
		var r: float = radii[mini(i, radii.size() - 1)]
		var row := []
		for k in segs:
			var a := TAU * k / segs
			row.append(p + side * cos(a) * r + up * sin(a) * r)
		rows.append(row)
	for i in n - 1:
		for k in segs:
			var j := (k + 1) % segs
			_quad(st, rows[i][k], rows[i][j], rows[i + 1][j], rows[i + 1][k])
	for k in segs:
		var j := (k + 1) % segs
		_tri(st, pts[0], rows[0][j], rows[0][k])
		_tri(st, pts[n - 1], rows[n - 1][k], rows[n - 1][j])


static func _vertebrae(st: SurfaceTool, lat: Vector3, fwd: Vector3, L: float, body_r: float, spine_len: float, s: float, depth := 0.0) -> void:
	# depth: how far forward of the bone line the vertebral bodies sit
	var count := maxi(1, int(round(L / (0.028 * s))))
	var step := L / count
	for i in count:
		var y := step * (i + 0.5)
		var c := Vector3(0, y, 0) + fwd * depth
		_lathe(st, lat, fwd, [[-step * 0.32, body_r * 0.8], [-step * 0.28, body_r], [step * 0.28, body_r], [step * 0.32, body_r * 0.8]], c, 10)
		# spinous process (backward) and transverse processes (sideways)
		_tube(st, [c - fwd * body_r, c - fwd * (body_r + spine_len) - Vector3(0, step * 0.25, 0)], [0.004 * s, 0.003 * s], 6)
		for sd in [-1.0, 1.0]:
			_tube(st, [c - fwd * body_r * 0.8, c - fwd * body_r * 1.2 + lat * sd * (body_r + spine_len * 0.6)], [0.0035 * s, 0.0025 * s], 6)


static func _ribcage(st: SurfaceTool, skel: Skeleton3D, b: int, s: float, ext: Dictionary, spine_depth: float) -> void:
	# Built in a world-aligned frame at the bone (character faces +Z), then mapped to bone-local space.
	# Fitted to the chest: ribs run from the spine round to ~2 cm inside the front of the chest.
	var inv := skel.get_bone_global_rest(b).basis.inverse()
	var back := spine_depth
	var front := 0.12 * s
	var half_w := 0.15 * s
	if not ext.is_empty():
		front = (ext.max as Vector3).z - 0.02 * s
		half_w = minf((ext.max as Vector3).x, -(ext.min as Vector3).x)
		half_w = minf(half_w, 0.17 * s) - 0.025 * s
	var zc := (front + back) * 0.5 - 0.01 * s
	var d := (front - back) * 0.5 + 0.01 * s
	var count := 10
	for i in count:
		var f := float(i) / (count - 1)
		var y := (0.26 - f * 0.22) * s
		var a := half_w * (0.55 + 0.45 * sin(PI * (0.25 + 0.6 * f)))
		var dd := d * (0.8 + 0.2 * sin(PI * (0.2 + 0.7 * f)))
		for side in [-1.0, 1.0]:
			var pts := []
			for k in 9:
				var u := float(k) / 8.0
				var th := lerpf(0.12, 0.86 * PI, u)
				pts.append(inv * Vector3(side * a * sin(th), y - 0.05 * s * u, zc - dd * cos(th)))
			_tube(st, pts, [0.0045 * s, 0.004 * s], 6)
	_ellipsoid_frame(st, inv, Vector3(0, 0.17 * s, front - 0.004 * s), Vector3(0.014, 0.085, 0.006) * s)


## Ellipsoid in a world-aligned frame (inv maps world directions to bone-local).
static func _ellipsoid_frame(st: SurfaceTool, inv: Basis, center_w: Vector3, radii: Vector3, rings := 8, segs := 10) -> void:
	var rows := []
	for k in range(0, rings + 1):
		var t := PI * k / rings
		var row := []
		for i in segs:
			var a := TAU * i / segs
			var w := center_w + Vector3(sin(t) * cos(a) * radii.x, -cos(t) * radii.y, sin(t) * sin(a) * radii.z)
			row.append(inv * w)
		rows.append(row)
	for k in rings:
		for i in segs:
			var j := (i + 1) % segs
			_quad(st, rows[k][i], rows[k][j], rows[k + 1][j], rows[k + 1][i])


static func _pelvis(st: SurfaceTool, skel: Skeleton3D, b: int, lat: Vector3, fwd: Vector3, s: float) -> void:
	var rg := skel.get_bone_global_rest(b)
	var inv := rg.basis.inverse()
	var hips := []
	for c in skel.get_bone_children(b):
		var n := skel.get_bone_name(c).to_lower()
		if n.contains("thigh") or n.contains("upleg") or n.contains("upperleg"):
			hips.append(rg.basis * skel.get_bone_rest(c).origin)   # world-aligned offset from pelvis head
	var hx := 0.1 * s
	var hy := 0.0
	if hips.size() == 2:
		hx = absf((hips[0] as Vector3).x)
		hy = ((hips[0] as Vector3).y + (hips[1] as Vector3).y) * 0.5
	# iliac wings, sacrum, pubic arch, hip sockets
	for sd in [-1.0, 1.0]:
		_ellipsoid_frame(st, inv, Vector3(sd * hx * 0.95, hy + 0.1 * s, -0.015 * s), Vector3(0.05, 0.06, 0.012) * s)
		_ellipsoid_frame(st, inv, Vector3(sd * hx * 0.92, hy + 0.005 * s, 0.0), Vector3(0.026, 0.026, 0.026) * s)
	_ellipsoid_frame(st, inv, Vector3(0, hy + 0.06 * s, -0.055 * s), Vector3(0.04, 0.055, 0.016) * s)
	var arch := []
	for i in 9:
		var t := float(i) / 8.0 * 2.0 - 1.0
		arch.append(inv * Vector3(t * hx * 0.9, hy - 0.03 * s - (1.0 - absf(t)) * 0.025 * s, (1.0 - absf(t)) * 0.06 * s))
	_tube(st, arch, [0.011 * s], 8)


static func _quad(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, d: Vector3) -> void:
	_tri(st, a, b, c)
	_tri(st, a, c, d)


static func _tri(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3) -> void:
	st.add_vertex(a)
	st.add_vertex(c)
	st.add_vertex(b)


# ----------------------------------------------------------------------------- cut stubs

## A short piece of cut bone: shaft along +Y from -inside to +outside, the cut face at +outside
## showing cortical bone around the marrow.
static func make_stub(radius: float, inside := 0.03, outside := 0.02) -> MeshInstance3D:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var segs := 14
	var rng := RandomNumberGenerator.new()
	rng.randomize()
	var top := []
	var bot := []
	for i in segs:
		var a := TAU * i / segs
		var dir := Vector3(cos(a), 0, sin(a))
		bot.append(dir * radius + Vector3(0, -inside, 0))
		top.append(dir * radius + Vector3(0, outside + rng.randf_range(-0.25, 0.25) * radius, 0))
	for i in segs:
		var j := (i + 1) % segs
		for p in [[bot[i], top[i], top[j]], [bot[i], top[j], bot[j]]]:
			for v in [p[0], p[2], p[1]]:
				st.set_color(BONE_COLOR)
				st.add_vertex(v)
	# cut face: cortical ring + marrow
	var c := Vector3(0, outside, 0)
	for i in segs:
		var j := (i + 1) % segs
		var ri: Vector3 = (top[i] as Vector3).lerp(c, 0.35)
		var rj: Vector3 = (top[j] as Vector3).lerp(c, 0.35)
		for v in [top[i], ri, rj, top[i], rj, top[j]]:
			st.set_color(BONE_COLOR)
			st.add_vertex(v)
		for v in [ri, c, rj]:
			st.set_color(MARROW_COLOR)
			st.add_vertex(v)
	st.generate_normals()
	var mi := MeshInstance3D.new()
	mi.mesh = st.commit()
	mi.material_override = stub_material()
	return mi


static func stub_material() -> StandardMaterial3D:
	if _stub_mat == null:
		_stub_mat = StandardMaterial3D.new()
		_stub_mat.vertex_color_use_as_albedo = true
		_stub_mat.roughness = 0.5
		_stub_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	return _stub_mat
