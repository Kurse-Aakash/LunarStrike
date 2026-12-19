## Procedural internal organs fitted to the character's torso and head: brain and cerebellum;
## lungs, heart, trachea and bronchi, oesophagus, aorta; liver, stomach, spleen, pancreas, kidneys,
## small intestine, colon; bladder. Simplified shapes placed by average adult anatomy, scaled to
## the body measured around each anchor bone. Each organ rides its anchor bone (chest organs on
## the upper spine, abdominal organs on the lumbar spine, bladder on the pelvis, brain on the head).
class_name GoreOrgans
extends RefCounted

const COLORS := {
	"brain": Color(0.85, 0.66, 0.66), "cerebellum": Color(0.78, 0.56, 0.58),
	"lung_l": Color(0.9, 0.55, 0.6), "lung_r": Color(0.9, 0.55, 0.6),
	"heart": Color(0.65, 0.1, 0.12), "aorta": Color(0.8, 0.12, 0.12),
	"trachea": Color(0.9, 0.85, 0.8), "oesophagus": Color(0.85, 0.5, 0.5),
	"liver": Color(0.45, 0.12, 0.1), "stomach": Color(0.88, 0.6, 0.55), "spleen": Color(0.45, 0.15, 0.35),
	"pancreas": Color(0.92, 0.75, 0.55), "kidney_l": Color(0.55, 0.15, 0.12), "kidney_r": Color(0.55, 0.15, 0.12),
	"small_intestine": Color(0.95, 0.65, 0.58), "colon": Color(0.8, 0.6, 0.45), "bladder": Color(0.9, 0.85, 0.5),
	"gallbladder": Color(0.4, 0.6, 0.3),
}


## Returns organ name -> MeshInstance3D (attached to its anchor bone, hidden unless visible).
static func build(gore: GoreComponent, visible := false) -> Dictionary:
	var skel := gore.skeleton
	GoreBones._gore = gore
	var out := {}
	var B := func(n: String) -> int: return _find(skel, n)
	var pelvis: int = B.call("pelvis")
	var lumbar: int = B.call("spine_01")
	var chest: int = B.call("spine_03")
	var neck: int = B.call("neck")
	var head: int = B.call("head")
	if chest < 0 or lumbar < 0 or pelvis < 0:
		push_warning("GoreOrgans: couldn't find the spine bones; no organs built.")
		return out
	var s := 1.0
	if head >= 0:
		s = clampf(skel.get_bone_global_rest(head).origin.y / 1.68, 0.5, 2.0)

	# Landmarks in skeleton space (rest pose).
	var y_sp3 := skel.get_bone_global_rest(chest).origin.y
	var y_sp1 := skel.get_bone_global_rest(lumbar).origin.y
	var y_pel := skel.get_bone_global_rest(pelvis).origin.y
	var y_neck := skel.get_bone_global_rest(neck).origin.y if neck >= 0 else y_sp3 + 0.36 * s
	var ce := _abs_extents(skel, chest)
	var ae := _abs_extents(skel, lumbar)
	var cz_f: float = ce.zf - 0.025 * s
	var cz_b: float = ce.zb + 0.045 * s
	var czm := (cz_f + cz_b) * 0.5
	var cdep := cz_f - cz_b
	var cxh: float = minf(ce.xh, 0.17 * s) - 0.03 * s
	var az_f: float = ae.zf - 0.025 * s
	var az_b: float = ae.zb + 0.05 * s
	var azm := (az_f + az_b) * 0.5
	var adep := az_f - az_b
	var axh: float = minf(ae.xh, 0.16 * s) - 0.03 * s
	var y_dia := y_sp3 + 0.07 * s        # dome of the diaphragm

	# --- chest ---------------------------------------------------------------------------
	for side in [1.0, -1.0]:   # +x is the character's left
		var nm := "lung_l" if side > 0 else "lung_r"
		var st := _begin()
		var w := cxh * (0.4 if side > 0 else 0.44)
		_ellip(st, skel, chest, Vector3(side * cxh * 0.52, y_sp3 + 0.17 * s, czm - 0.005 * s), Vector3(w, 0.105 * s, cdep * 0.4))
		_ellip(st, skel, chest, Vector3(side * cxh * 0.5, y_sp3 + 0.255 * s, czm - 0.01 * s), Vector3(w * 0.6, 0.04 * s, cdep * 0.25))
		out[nm] = _finish(st, nm, skel, chest, gore, visible)
	var st_h := _begin()
	_ellip(st_h, skel, chest, Vector3(cxh * 0.12, y_sp3 + 0.115 * s, czm + cdep * 0.16), Vector3(0.05, 0.062, 0.045) * s)
	_ellip(st_h, skel, chest, Vector3(cxh * 0.2, y_sp3 + 0.085 * s, czm + cdep * 0.18), Vector3(0.035, 0.035, 0.035) * s)
	out["heart"] = _finish(st_h, "heart", skel, chest, gore, visible)

	var tz := czm + cdep * 0.12
	var st_t := _begin()
	_tube(st_t, skel, chest, [Vector3(0, y_neck + 0.06 * s, tz + 0.01 * s), Vector3(0, y_sp3 + 0.27 * s, tz), Vector3(0, y_sp3 + 0.21 * s, tz)], [0.009 * s])
	for side in [1.0, -1.0]:
		_tube(st_t, skel, chest, [Vector3(0, y_sp3 + 0.21 * s, tz), Vector3(side * cxh * 0.3, y_sp3 + 0.18 * s, tz - 0.01 * s),
			Vector3(side * cxh * 0.45, y_sp3 + 0.16 * s, czm)], [0.0065 * s, 0.005 * s])
	out["trachea"] = _finish(st_t, "trachea", skel, chest, gore, visible)

	var oz := cz_b + cdep * 0.12
	var st_o := _begin()
	_tube(st_o, skel, chest, [Vector3(0, y_neck + 0.06 * s, oz + 0.02 * s), Vector3(0, y_sp3 + 0.2 * s, oz), Vector3(0.01 * s, y_sp3 + 0.08 * s, oz + 0.005 * s),
		Vector3(0.03 * s, y_dia - 0.01 * s, azm)], [0.007 * s])
	out["oesophagus"] = _finish(st_o, "oesophagus", skel, chest, gore, visible)

	var st_a := _begin()
	_tube(st_a, skel, chest, [Vector3(cxh * 0.05, y_sp3 + 0.15 * s, czm + cdep * 0.1), Vector3(0.0, y_sp3 + 0.215 * s, czm + cdep * 0.05),
		Vector3(0.02 * s, y_sp3 + 0.22 * s, czm - cdep * 0.15), Vector3(0.022 * s, y_sp3 + 0.15 * s, cz_b + cdep * 0.12),
		Vector3(0.02 * s, y_sp3, az_b + adep * 0.12), Vector3(0.012 * s, y_sp1, az_b + adep * 0.14)], [0.012 * s, 0.012 * s, 0.011 * s, 0.01 * s])
	out["aorta"] = _finish(st_a, "aorta", skel, chest, gore, visible)

	# --- abdomen -------------------------------------------------------------------------
	var st_l := _begin()
	_ellip(st_l, skel, lumbar, Vector3(-axh * 0.35, y_dia - 0.045 * s, azm + adep * 0.05), Vector3(axh * 0.62, 0.06 * s, adep * 0.38))
	_ellip(st_l, skel, lumbar, Vector3(axh * 0.15, y_dia - 0.035 * s, azm + adep * 0.12), Vector3(axh * 0.35, 0.03 * s, adep * 0.25))
	out["liver"] = _finish(st_l, "liver", skel, lumbar, gore, visible)

	var st_s := _begin()
	_tube(st_s, skel, lumbar, [Vector3(0.03 * s, y_dia - 0.01 * s, azm), Vector3(axh * 0.6, y_dia - 0.04 * s, azm + adep * 0.05),
		Vector3(axh * 0.7, y_dia - 0.09 * s, azm + adep * 0.12), Vector3(axh * 0.35, y_dia - 0.125 * s, azm + adep * 0.2),
		Vector3(-0.01 * s, y_dia - 0.11 * s, azm + adep * 0.15)], [0.02 * s, 0.032 * s, 0.03 * s, 0.022 * s, 0.012 * s], 10)
	out["stomach"] = _finish(st_s, "stomach", skel, lumbar, gore, visible)

	var st_sp := _begin()
	_ellip(st_sp, skel, lumbar, Vector3(axh * 0.78, y_dia - 0.05 * s, az_b + adep * 0.28), Vector3(0.025, 0.045, 0.03) * s)
	out["spleen"] = _finish(st_sp, "spleen", skel, lumbar, gore, visible)

	var st_p := _begin()
	_tube(st_p, skel, lumbar, [Vector3(-0.035 * s, y_dia - 0.12 * s, azm - adep * 0.05), Vector3(0.02 * s, y_dia - 0.11 * s, azm - adep * 0.1),
		Vector3(axh * 0.65, y_dia - 0.085 * s, az_b + adep * 0.3)], [0.013 * s, 0.01 * s, 0.007 * s])
	out["pancreas"] = _finish(st_p, "pancreas", skel, lumbar, gore, visible)

	for side in [1.0, -1.0]:
		var nm := "kidney_l" if side > 0 else "kidney_r"
		var st_k := _begin()
		var ky := y_sp1 + (0.085 if side > 0 else 0.07) * s   # the right kidney sits a little lower
		_ellip(st_k, skel, lumbar, Vector3(side * 0.058 * s, ky, az_b + adep * 0.16), Vector3(0.027, 0.052, 0.022) * s)
		out[nm] = _finish(st_k, nm, skel, lumbar, gore, visible)

	var st_c := _begin()
	var colon := [
		Vector3(-axh * 0.7, y_pel + 0.0 * s, azm + adep * 0.1), Vector3(-axh * 0.78, y_pel + 0.08 * s, azm + adep * 0.05),
		Vector3(-axh * 0.78, y_dia - 0.12 * s, azm + adep * 0.05), Vector3(-axh * 0.3, y_dia - 0.14 * s, azm + adep * 0.3),
		Vector3(axh * 0.3, y_dia - 0.14 * s, azm + adep * 0.3), Vector3(axh * 0.8, y_dia - 0.1 * s, azm),
		Vector3(axh * 0.82, y_pel + 0.06 * s, azm - adep * 0.05), Vector3(axh * 0.5, y_pel - 0.02 * s, azm + adep * 0.1),
		Vector3(0.0, y_pel - 0.04 * s, azm - adep * 0.1)]
	_tube(st_c, skel, lumbar, colon, [0.022 * s], 10)
	out["colon"] = _finish(st_c, "colon", skel, lumbar, gore, visible)

	# Small intestine: loops packed inside the colon's frame.
	var st_i := _begin()
	var pts := []
	var rows := 6
	for r in rows:
		var y := y_dia - 0.165 * s - (y_dia - 0.165 * s - (y_pel + 0.02 * s)) * float(r) / (rows - 1)
		for k in 13:
			var u := float(k) / 12.0
			if r % 2 == 1:
				u = 1.0 - u
			var x := lerpf(-axh * 0.5, axh * 0.5, u)
			var z := azm + adep * (0.18 + 0.12 * sin(u * TAU * 2.0 + r))
			pts.append(Vector3(x, y + 0.012 * s * sin(u * TAU * 3.0 + r * 1.7), z))
	_tube(st_i, skel, lumbar, pts, [0.011 * s], 8)
	out["small_intestine"] = _finish(st_i, "small_intestine", skel, lumbar, gore, visible)

	var st_b := _begin()
	_ellip(st_b, skel, pelvis, Vector3(0, y_pel - 0.065 * s, azm + adep * 0.22), Vector3(0.035, 0.03, 0.03) * s)
	out["bladder"] = _finish(st_b, "bladder", skel, pelvis, gore, visible)

	# --- head ----------------------------------------------------------------------------
	if head >= 0:
		var he := GoreBones._body_extents(skel, head)
		if not he.is_empty():
			var o := skel.get_bone_global_rest(head).origin
			var top: float = (he.max as Vector3).y
			var back: float = (he.min as Vector3).z
			var front: float = (he.max as Vector3).z
			var hw: float = ((he.max as Vector3).x - (he.min as Vector3).x) * 0.5
			# Same cranium as GoreBones, then ~6 mm of skull inside it.
			var cr := Vector3(hw - 0.008 * s, 0.085 * s, (front - back) * 0.5 - 0.02 * s)
			var cc := Vector3(0, top - 0.006 * s - cr.y, back + 0.006 * s + cr.z)
			var st_br := _begin()
			_ellip(st_br, skel, head, o + cc + Vector3(0, 0.008 * s, 0.004 * s), cr - Vector3(0.008, 0.014, 0.01) * s)
			out["brain"] = _finish(st_br, "brain", skel, head, gore, visible)
			var st_cb := _begin()
			_ellip(st_cb, skel, head, o + cc + Vector3(0, -0.05 * s, -cr.z * 0.5), Vector3(0.045, 0.024, 0.032) * s)
			out["cerebellum"] = _finish(st_cb, "cerebellum", skel, head, gore, visible)
	# --- real organ meshes (BodyParts3D) replace the procedural ones they cover ----------
	if gore.anatomical_meshes and GoreAnatomy.load_data(gore.anatomy_glb, gore.anatomy_json):
		var fitted := GoreAnatomy.fit(gore)
		for nm in fitted.organs.keys():
			if out.has(nm):
				(out[nm] as Node).free()
			var first: MeshInstance3D = null
			for e in fitted.organs[nm]:
				var mi := MeshInstance3D.new()
				mi.name = "Organ_" + nm
				mi.mesh = e[0]
				mi.transform = e[1]
				var m := StandardMaterial3D.new()
				m.albedo_color = COLORS.get(nm, Color(0.8, 0.4, 0.4))
				m.roughness = 0.35
				m.cull_mode = BaseMaterial3D.CULL_DISABLED
				mi.material_override = m
				mi.set_meta("organ_color", m.albedo_color)
				mi.set_meta("organ", nm)
				mi.visible = visible
				mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
				gore._get_attachment(e[2]).add_child(mi, true)
				if first == null:
					first = mi
			out[nm] = first

	return out


# ------------------------------------------------------------------------------- helpers

static func _find(skel: Skeleton3D, key: String) -> int:
	for b in skel.get_bone_count():
		var n := skel.get_bone_name(b).to_lower()
		if n == key or n.begins_with(key + "_0") or (key == "neck" and n.begins_with("neck")):
			return b
	for b in skel.get_bone_count():
		if skel.get_bone_name(b).to_lower().contains(key):
			return b
	return -1


## Body extents around a bone, in skeleton space: front/back z and half width.
static func _abs_extents(skel: Skeleton3D, b: int) -> Dictionary:
	var e := GoreBones._body_extents(skel, b)
	var o := skel.get_bone_global_rest(b).origin
	if e.is_empty():
		return {"zf": o.z + 0.12, "zb": o.z - 0.1, "xh": 0.15}
	return {"zf": o.z + (e.max as Vector3).z, "zb": o.z + (e.min as Vector3).z,
		"xh": minf((e.max as Vector3).x, -(e.min as Vector3).x)}


static func _begin() -> SurfaceTool:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	return st


## Ellipsoid given in skeleton space (rest pose), stored in the anchor bone's local space.
static func _ellip(st: SurfaceTool, skel: Skeleton3D, anchor: int, center: Vector3, radii: Vector3) -> void:
	var rg := skel.get_bone_global_rest(anchor)
	GoreBones._ellipsoid_frame(st, rg.basis.inverse(), center - rg.origin, radii, 10, 14)


static func _tube(st: SurfaceTool, skel: Skeleton3D, anchor: int, pts_world: Array, radii: Array, segs := 8) -> void:
	var inv := skel.get_bone_global_rest(anchor).affine_inverse()
	var local := []
	# Smooth the path a little (Catmull-Rom) so organs aren't faceted.
	for i in pts_world.size() - 1:
		var p0: Vector3 = pts_world[maxi(i - 1, 0)]
		var p1: Vector3 = pts_world[i]
		var p2: Vector3 = pts_world[i + 1]
		var p3: Vector3 = pts_world[mini(i + 2, pts_world.size() - 1)]
		for k in 4:
			var t := k / 4.0
			local.append(inv * (0.5 * ((2.0 * p1) + (-p0 + p2) * t + (2.0 * p0 - 5.0 * p1 + 4.0 * p2 - p3) * t * t
				+ (-p0 + 3.0 * p1 - 3.0 * p2 + p3) * t * t * t)))
	local.append(inv * (pts_world[pts_world.size() - 1] as Vector3))
	var rr := []
	for i in local.size():
		var f := float(i) / maxf(local.size() - 1, 1)
		rr.append(radii[mini(int(f * (radii.size() - 1) + 0.5), radii.size() - 1)])
	GoreBones._tube(st, local, rr, segs)


static func _finish(st: SurfaceTool, name: String, skel: Skeleton3D, anchor: int, gore: GoreComponent, visible: bool) -> MeshInstance3D:
	st.generate_normals()
	var mi := MeshInstance3D.new()
	mi.name = "Organ_" + name
	mi.mesh = st.commit()
	var m := StandardMaterial3D.new()
	m.albedo_color = COLORS.get(name, Color(0.8, 0.4, 0.4))
	m.roughness = 0.35
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	mi.material_override = m
	mi.set_meta("organ_color", m.albedo_color)
	mi.set_meta("organ", name)
	mi.visible = visible
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	gore._get_attachment(anchor).add_child(mi)
	return mi
