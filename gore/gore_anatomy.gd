## Fits real anatomical meshes (BodyParts3D, see anatomy/CREDITS.md) onto a humanoid rig.
##
## anatomy.glb holds one mesh per bone/organ in a common space (metres, Y up, +Z forward) and
## anatomy.json the landmarks used to fit them:
##   * limb bones are aligned joint to joint (shoulder-elbow, elbow-wrist, hip-knee, knee-ankle,
##     wrist-knuckles, each finger joint) and rolled so their front/thumb side/palm match the rig;
##   * the torso skeleton (spine, ribcage, pelvis, shoulder girdle) and the chest and abdominal
##     organs are scaled as one block to the body's height, chest width and depth;
##   * the skull and brain are fitted inside the head.
## Each piece is then expressed in the local space of the rig bone it rides.
class_name GoreAnatomy
extends RefCounted

static var _meshes: Dictionary = {}
static var _data: Dictionary = {}


static func load_data(glb_path: String, json_path: String) -> bool:
	if not _data.is_empty():
		return true
	if not ResourceLoader.exists(glb_path) or not FileAccess.file_exists(json_path):
		return false
	var parsed = JSON.parse_string(FileAccess.get_file_as_string(json_path))
	var scene := load(glb_path) as PackedScene
	if parsed == null or scene == null:
		return false
	var inst := scene.instantiate()
	for n in inst.find_children("*", "MeshInstance3D", true, false):
		_meshes[String(n.name)] = (n as MeshInstance3D).mesh
	inst.free()
	_data = parsed
	return true


## Returns {"bones": {rig bone -> [[mesh, local Transform3D, piece id], ...]},
##          "organs": {organ -> [[mesh, local Transform3D, anchor bone], ...]}}
## Whether a piece is cartilage (the costal cartilages) rather than bone.
static func is_cartilage(pid: String) -> bool:
	return _data.has("pieces") and _data.pieces.has(pid) and String(_data.pieces[pid].name).contains("cartilage")


static func fit(gore: GoreComponent) -> Dictionary:
	var skel := gore.skeleton
	var out := {"bones": {}, "organs": {}}
	if _data.is_empty():
		return out
	var groups: Dictionary = _data.groups
	var lm: Dictionary = _data.landmarks
	var R := func(n: String) -> int: return _rig_bone(gore, n)
	var J := func(b: int) -> Vector3: return skel.get_bone_global_rest(b).origin

	# --- torso block -------------------------------------------------------------------
	var pelvis: int = _torso_chain(gore)[0] if not _torso_chain(gore).is_empty() else -1
	var chain := _torso_chain(gore)
	var neck: int = R.call("neck")
	var head: int = R.call("head")
	var thigh_l: int = R.call("leg_upper_l")
	var thigh_r: int = R.call("leg_upper_r")
	if pelvis < 0 or neck < 0 or thigh_l < 0 or thigh_r < 0:
		push_warning("GoreAnatomy: couldn't identify the rig's pelvis, neck and thighs.")
		return out
	var bp_hip := (_v(lm.hip_l) + _v(lm.hip_r)) * 0.5
	var bp_neck := _v(lm.neck_base)
	var rmin := _v(lm.ribcage_min)
	var rmax := _v(lm.ribcage_max)
	var rig_hip: Vector3 = (J.call(thigh_l) + J.call(thigh_r)) * 0.5
	var rig_neck: Vector3 = J.call(neck)
	var chest_bone := _bone_at_height(skel, chain, (rmin.y + rmax.y) * 0.5 * ((rig_neck.y - rig_hip.y) / (bp_neck.y - bp_hip.y)))
	var ce := GoreOrgans._abs_extents(skel, chest_bone)
	var sy := (rig_neck.y - rig_hip.y) / (bp_neck.y - bp_hip.y)
	var g := sy   # overall build ratio, used for limb thickness
	var front: float = ce.zf - 0.025
	var back: float = ce.zb + 0.045
	var sz := clampf((front - back) / (rmax.z - rmin.z), g * 0.85, g * 1.3)
	var sx := clampf((float(ce.xh) - 0.035) / ((rmax.x - rmin.x) * 0.5), g * 0.9, g * 1.3)
	var torso := Transform3D(Basis.from_scale(Vector3(sx, sy, sz)),
			Vector3(0.0, rig_hip.y - sy * bp_hip.y, (front + back) * 0.5 - sz * (rmin.z + rmax.z) * 0.5))

	for pid in groups.torso.pieces:
		var name: String = _data.pieces[pid].name
		var c: Vector3 = torso * _v(_data.pieces[pid].centroid)
		var b := -1
		if name.contains("scapula") or name.contains("clavicle"):
			b = R.call("clavicle_" + ("l" if name.begins_with("left") else "r"))
		elif name.contains("hip bone") or name == "sacrum":
			b = pelvis
		elif name.contains("cervical"):
			b = neck
		elif name.contains("rib") or name.contains("sternum") or name.contains("manubrium") or name.contains("cartilage") \
				or name.contains("xiphoid"):
			b = chest_bone
		else:
			b = _bone_at_height(skel, chain + [neck], c.y)
		if b < 0:
			b = chest_bone
		_add(out.bones, skel, b, pid, torso)
	if groups.has("hyoid"):
		for pid in groups.hyoid.pieces:
			_add(out.bones, skel, neck, pid, torso)

	# --- limbs -------------------------------------------------------------------------
	for sd in ["l", "r"]:
		var side := 1.0 if sd == "l" else -1.0
		var clav: int = R.call("clavicle_" + sd)
		var ua: int = R.call("arm_upper_" + sd)
		var la: int = R.call("arm_lower_" + sd)
		var hand: int = R.call("hand_" + sd)
		var th: int = R.call("leg_upper_" + sd)
		var calf: int = R.call("leg_lower_" + sd)
		var foot: int = R.call("foot_" + sd)
		var fingers := _finger_chains(gore, sd)
		if clav >= 0 and groups.has("clavicle_" + sd):
			for pid in groups["clavicle_" + sd].pieces:
				_add(out.bones, skel, clav, pid, torso)
		if ua >= 0 and la >= 0:
			var gr: Dictionary = groups["upperarm_" + sd]
			var shoulder: Vector3 = torso * _v(lm["shoulder_" + sd])
			_limb(out.bones, skel, ua, gr, shoulder, J.call(la), Vector3(0, 0, 1), g)
		if la >= 0 and hand >= 0:
			var thumb := _thumb_side(skel, fingers, J.call(la), J.call(hand))
			_limb(out.bones, skel, la, groups["lowerarm_" + sd], J.call(la), J.call(hand), thumb, g)
		var palm := Vector3.ZERO
		if hand >= 0 and fingers.size() >= 4:
			var kn := Vector3.ZERO
			var n := 0
			for f in ["index", "middle", "ring", "pinky"]:
				if fingers.has(f) and fingers[f].size() > 0:
					kn += J.call(fingers[f][0])
					n += 1
			kn /= maxi(n, 1)
			var hax: Vector3 = (kn - J.call(hand)).normalized()
			var ts := _thumb_side(skel, fingers, J.call(hand), kn)
			palm = (hax.cross(ts) * side).normalized()
			_limb(out.bones, skel, hand, groups["hand_" + sd], J.call(hand), kn, palm, g)
			if groups.has("carpals_" + sd):
				_limb(out.bones, skel, hand, groups["carpals_" + sd], J.call(hand), kn, palm, g)
			var hand_xf := _group_xform(groups["hand_" + sd], J.call(hand), kn, palm, g)
			for f in fingers.keys():
				var bones: Array = fingers[f]
				var offset := 0
				if f == "thumb" and groups.has("thumb_1_" + sd) and bones.size() > 0:
					# The rig's first thumb bone starts at the thumb's knuckle, so the thumb metacarpal
					# rides the hand: from where the hand fit puts its base to that knuckle.
					var mc: Dictionary = groups["thumb_1_" + sd]
					_limb(out.bones, skel, hand, mc, hand_xf * _v(mc.prox), J.call(bones[0]), palm, g)
					offset = 1
				for k in bones.size():
					var key := "%s_%d_%s" % [f, k + 1 + offset, sd]
					if not groups.has(key):
						continue
					var gr: Dictionary = groups[key]
					var b: int = bones[k]
					var a: Vector3 = J.call(b)
					var t: Vector3
					if k + 1 < bones.size():
						t = J.call(bones[k + 1])
					else:
						var bl := (_v(gr.dist) - _v(gr.prox)).length() * g
						t = a + skel.get_bone_global_rest(b).basis.y.normalized() * bl
					_limb(out.bones, skel, b, gr, a, t, palm, g)
		if th >= 0 and calf >= 0:
			var hipc: Vector3 = torso * _v(lm["hip_" + sd])
			_limb(out.bones, skel, th, groups["upperleg_" + sd], hipc, J.call(calf), Vector3(0, 0, 1), g)
		if calf >= 0 and foot >= 0:
			_limb(out.bones, skel, calf, groups["lowerleg_" + sd], J.call(calf), J.call(foot), Vector3(0, 0, 1), g)
		if foot >= 0:
			var ball := _child_named(skel, foot, ["ball", "toe"])
			var tip: Vector3 = J.call(ball) if ball >= 0 else J.call(foot) + Vector3(0, -0.06, 0.12)
			var fx := _limb(out.bones, skel, foot, groups["foot_" + sd], J.call(foot), tip, Vector3.UP, g)
			if groups.has("toes_" + sd):
				for pid in groups["toes_" + sd].pieces:
					_add(out.bones, skel, ball if ball >= 0 else foot, pid, fx)

	# --- skull ---------------------------------------------------------------------------
	var skull_x := Transform3D()
	if head >= 0:
		var he := GoreBones._body_extents(skel, head, true)
		var smin := _v(lm.skull_min)
		var smax := _v(lm.skull_max)
		var cmin := _v(lm.cranium_min)
		var cmax := _v(lm.cranium_max)
		var o: Vector3 = J.call(head)
		if not he.is_empty():
			var mn: Vector3 = o + (he.min as Vector3)
			var mx: Vector3 = o + (he.max as Vector3)
			var hsx := clampf((mx.x - mn.x - 0.045) / (smax.x - smin.x), g * 0.85, g * 1.25)
			var hsz := clampf((mx.z - mn.z - 0.032) / (smax.z - smin.z), g * 0.85, g * 1.25)
			var hsy := (hsx + hsz) * 0.5
			skull_x = Transform3D(Basis.from_scale(Vector3(hsx, hsy, hsz)),
					Vector3((mn.x + mx.x) * 0.5 - hsx * (smin.x + smax.x) * 0.5, mx.y - 0.007 - hsy * cmax.y, mn.z + 0.008 - hsz * cmin.z))
		else:
			skull_x = Transform3D(Basis.from_scale(Vector3(g, g, g)), o - g * Vector3(0, (cmin.y + cmax.y) * 0.5 - 0.06, (cmin.z + cmax.z) * 0.5))
		for pid in groups.skull.pieces:
			_add(out.bones, skel, head, pid, skull_x)

	# --- organs --------------------------------------------------------------------------
	var lumbar := _bone_at_height(skel, chain, (torso * Vector3(0, bp_hip.y + 0.25, 0)).y)
	for o in _data.organs:
		var anchor := chest_bone
		var xf := torso
		match String(o.anchor):
			"abdomen": anchor = lumbar
			"pelvis": anchor = pelvis
			"head":
				anchor = head
				xf = skull_x
		if anchor < 0 or not _meshes.has(o.piece):
			continue
		var name: String = o.organ
		if not out.organs.has(name):
			out.organs[name] = []
		(out.organs[name] as Array).append([_meshes[o.piece], skel.get_bone_global_rest(anchor).affine_inverse() * xf, anchor])
	return out


# ------------------------------------------------------------------------------ helpers

static func _v(a) -> Vector3:
	return Vector3(a[0], a[1], a[2])


static func _add(bones: Dictionary, skel: Skeleton3D, b: int, pid: String, xf: Transform3D) -> void:
	if b < 0 or not _meshes.has(pid):
		return
	if not bones.has(b):
		bones[b] = []
	(bones[b] as Array).append([_meshes[pid], skel.get_bone_global_rest(b).affine_inverse() * xf, pid])


## Orthonormal frame: +Y along axis, +X toward `roll` (made perpendicular).
static func _frame(axis: Vector3, roll: Vector3) -> Basis:
	var y := axis.normalized()
	var x := roll - y * roll.dot(y)
	if x.length() < 1e-4:
		x = y.cross(Vector3.FORWARD if absf(y.z) < 0.9 else Vector3.RIGHT)
	x = x.normalized()
	return Basis(x, y, x.cross(y).normalized())


static func _group_xform(gr: Dictionary, a: Vector3, t: Vector3, rig_roll: Vector3, lateral: float) -> Transform3D:
	var p := _v(gr.prox)
	var d := _v(gr.dist)
	var lin := _frame(t - a, rig_roll) * Basis.from_scale(Vector3(lateral, (t - a).length() / maxf((d - p).length(), 1e-6), lateral)) \
			* _frame(d - p, _v(gr.roll)).transposed()
	return Transform3D(lin, a - lin * p)


## Fits a limb group: its prox->dist landmarks onto rig points a->t, its roll reference onto
## rig_roll; stretched along the bone to the rig's length, `lateral` times across.
static func _limb(bones: Dictionary, skel: Skeleton3D, b: int, gr: Dictionary, a: Vector3, t: Vector3, rig_roll: Vector3, lateral: float) -> Transform3D:
	var p := _v(gr.prox)
	var d := _v(gr.dist)
	var fb := _frame(d - p, _v(gr.roll))
	var fr := _frame(t - a, rig_roll)
	var s_ax := (t - a).length() / maxf((d - p).length(), 1e-6)
	var lin := fr * Basis.from_scale(Vector3(lateral, s_ax, lateral)) * fb.transposed()
	var xf := Transform3D(lin, a - lin * p)
	for pid in gr.pieces:
		_add(bones, skel, b, pid, xf)
	return xf


static func _rig_bone(gore: GoreComponent, key: String) -> int:
	var skel := gore.skeleton
	if gore._region_root.has(StringName(key)):
		return gore._region_root[StringName(key)]
	if key.begins_with("clavicle"):
		var sd := key.right(1)
		for b in skel.get_bone_count():
			var n := skel.get_bone_name(b).to_lower()
			if (n.contains("clavicle") or n.contains("shoulder")) and GoreComponent._detect_side(n) == sd:
				return b
	return -1


## Torso hitbox bones from the pelvis up, by height.
static func _torso_chain(gore: GoreComponent) -> Array:
	var skel := gore.skeleton
	var out := []
	for b in gore._bone_region.keys():
		if gore._bone_region[b] == &"torso" and not skel.get_bone_name(b).to_lower().contains("clavicle") \
				and GoreComponent._detect_side(skel.get_bone_name(b).to_lower()) == "":
			out.append(b)
	out.sort_custom(func(a, b): return skel.get_bone_global_rest(a).origin.y < skel.get_bone_global_rest(b).origin.y)
	return out


static func _bone_at_height(skel: Skeleton3D, chain: Array, y: float) -> int:
	var best := -1
	for b in chain:
		if b < 0:
			continue
		if skel.get_bone_global_rest(b).origin.y <= y + 0.005:
			if best < 0 or skel.get_bone_global_rest(b).origin.y > skel.get_bone_global_rest(best).origin.y:
				best = b
	return best if best >= 0 else (chain[0] if chain.size() > 0 else -1)


## finger name -> bones from the hand outward, for one side.
static func _finger_chains(gore: GoreComponent, sd: String) -> Dictionary:
	var skel := gore.skeleton
	var out := {}
	for f in ["thumb", "index", "middle", "ring", "pinky"]:
		var bs := []
		for b in skel.get_bone_count():
			var n := skel.get_bone_name(b).to_lower()
			var key: String = f
			if f == "pinky" and not n.contains("pinky") and n.contains("little"):
				key = "little"
			if n.contains(key) and GoreComponent._detect_side(n) == sd and not n.contains("meta"):
				bs.append(b)
		bs.sort_custom(func(a, b): return _depth(skel, a) < _depth(skel, b))
		if bs.size() > 0:
			out[f] = bs
	return out


static func _depth(skel: Skeleton3D, b: int) -> int:
	var d := 0
	var p := skel.get_bone_parent(b)
	while p >= 0:
		d += 1
		p = skel.get_bone_parent(p)
	return d


## Direction across the limb toward the thumb.
static func _thumb_side(skel: Skeleton3D, fingers: Dictionary, a: Vector3, t: Vector3) -> Vector3:
	var ax := (t - a).normalized()
	if fingers.has("thumb") and fingers.has("middle"):
		var d: Vector3 = skel.get_bone_global_rest(fingers.thumb[0]).origin - skel.get_bone_global_rest(fingers.middle[0]).origin
		d -= ax * d.dot(ax)
		if d.length() > 1e-4:
			return d.normalized()
	return Vector3(0, 0, 1)


static func _child_named(skel: Skeleton3D, b: int, keys: Array) -> int:
	for c in skel.get_bone_children(b):
		var n := skel.get_bone_name(c).to_lower()
		for k in keys:
			if n.contains(k):
				return c
	return -1
