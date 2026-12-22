## Internal ballistics for GoreComponent: traces a shot through the anatomical bones and organs,
## breaks bones by swapping in pre-baked fracture variants (anatomy/fracture.glb, made offline by
## anatomy/bp3d_fracture.py), opens wound channels in organs (gore_organ_damage.gdshader) and
## reports what was hit, with per-organ lethality.
##
## Performance: nothing is simulated on a hit. The trace is a handful of AABB checks plus a BVH
## segment test per candidate mesh (TriangleMesh, cached per mesh). A fracture is a visibility swap
## to an existing chunk set (shared by every character) and a few kinematic splinters; organ damage
## is a shader uniform. Internals stay hidden unless the kill cam or an x-ray view shows them.
##
##   var shot := GoreInternals.plan_shot(gore, from, dir, length)
##   for h in shot.hits: GoreInternals.apply(gore, h, dir)
##   var report := GoreInternals.report(shot.hits)    # {lethal, damage_mult, bleed_mult, organs, bones}
class_name GoreInternals
extends RefCounted

const FRACTURE_GLB := "res://gore/anatomy/fracture.glb"
const FRACTURE_JSON := "res://gore/anatomy/fracture.json"
const DAMAGE_SHADER := preload("gore_organ_damage.gdshader")
const BONE_CUT_SHADER_PATH := "res://gore/gore_bone_cut.gdshader"
const MAX_HOLES := 6
const TRI_SCALE := 100.0

## Organ -> gameplay effect: lethal (instant kill), mult (damage multiplier), bleed (bleed-out multiplier).
const ORGAN_EFFECTS := {
	"brain": {"lethal": true, "mult": 10.0, "bleed": 1.0},
	"cerebellum": {"lethal": true, "mult": 10.0, "bleed": 1.0},
	"heart": {"lethal": true, "mult": 8.0, "bleed": 4.0},
	"aorta": {"lethal": true, "mult": 6.0, "bleed": 5.0},
	"abdomen": {"lethal": false, "mult": 1.8, "bleed": 2.0},
	"lung_l": {"lethal": false, "mult": 2.2, "bleed": 2.5},
	"lung_r": {"lethal": false, "mult": 2.2, "bleed": 2.5},
	"trachea": {"lethal": false, "mult": 2.0, "bleed": 1.5},
	"liver": {"lethal": false, "mult": 2.2, "bleed": 3.0},
	"spleen": {"lethal": false, "mult": 1.8, "bleed": 2.5},
	"kidney_l": {"lethal": false, "mult": 1.8, "bleed": 2.0},
	"kidney_r": {"lethal": false, "mult": 1.8, "bleed": 2.0},
	"stomach": {"lethal": false, "mult": 1.4, "bleed": 1.5},
	"pancreas": {"lethal": false, "mult": 1.5, "bleed": 1.5},
	"small_intestine": {"lethal": false, "mult": 1.3, "bleed": 1.2},
	"colon": {"lethal": false, "mult": 1.3, "bleed": 1.2},
	"bladder": {"lethal": false, "mult": 1.2, "bleed": 1.0},
	"oesophagus": {"lethal": false, "mult": 1.3, "bleed": 1.2},
	"gallbladder": {"lethal": false, "mult": 1.2, "bleed": 1.0},
}
## Bones a bullet can glance off (dense cortical bone); keyword match on the anatomical name.
const RICOCHET_BONES := ["femur", "hip bone", "sacrum", "frontal", "parietal", "occipital", "temporal",
		"humerus", "tibia", "scapula", "vertebra", "mandible"]

static var _tm := {}            # mesh instance id -> TriangleMesh
static var _frac_meshes := {}   # chunk name -> Mesh
static var _frac := {}          # piece id -> [{c: [x,y,z], n: chunks}]
static var _inner_mat: StandardMaterial3D
static var _cut_bone: ShaderMaterial
static var _cut_inner: ShaderMaterial
static var _cut_cart: ShaderMaterial
static var _cut_gore: GoreComponent    # character whose cutaway is on, if any
static var _verts := {}                # mesh instance id -> PackedVector3Array (sampled, for cone tests)
const MAX_EJECTED := 14                # bone fragments blown out per shot


## Loads the fracture data and builds the organs (hidden) if this character has none yet.
static func ensure(gore: GoreComponent) -> void:
	if _frac.is_empty() and ResourceLoader.exists(FRACTURE_GLB) and FileAccess.file_exists(FRACTURE_JSON):
		_frac = JSON.parse_string(FileAccess.get_file_as_string(FRACTURE_JSON))
		var inst := (load(FRACTURE_GLB) as PackedScene).instantiate()
		var found := inst.find_children("F_*", "MeshInstance3D", true, false)
		for n in found:
			_frac_meshes[String(n.name)] = (n as MeshInstance3D).mesh
		inst.free()
	if not gore.has_meta("gore_organ_nodes"):
		if gore.skeleton.find_children("Organ_*", "MeshInstance3D", true, false).is_empty():
			GoreOrgans.build(gore, false)
		var nodes: Array[MeshInstance3D] = []
		for n in gore.skeleton.find_children("Organ_*", "MeshInstance3D", true, false):
			var mi := n as MeshInstance3D
			nodes.append(mi)
			_damage_material(mi)
		gore.set_meta("gore_organ_nodes", nodes)
	if gore.internal_model == 0 and not gore.has_meta("gore_volumes") and gore.has_meta("gore_organ_nodes"):
		GoreVolumes.build(gore)
	if not gore.has_meta("gore_fx"):
		var fx := GoreFxAnimator.new()
		gore.add_child(fx)
		gore.set_meta("gore_fx", fx)


static func organ_nodes(gore: GoreComponent) -> Array[MeshInstance3D]:
	ensure(gore)
	var out: Array[MeshInstance3D] = []
	for n in gore.get_meta("gore_organ_nodes"):
		if is_instance_valid(n):
			out.append(n)
	return out


static func bone_nodes(gore: GoreComponent) -> Array[MeshInstance3D]:
	var out: Array[MeshInstance3D] = []
	for b in gore._bones.keys():
		var node: Node = gore._bones[b].node
		if not is_instance_valid(node):
			continue
		for c in node.get_children():
			if c is MeshInstance3D and c.has_meta("pid"):
				out.append(c)
	return out


static func fx(gore: GoreComponent) -> GoreFxAnimator:
	ensure(gore)
	return gore.get_meta("gore_fx")


## Shows or hides the internals (bones, broken bone chunks and organs).
static func set_internals_visible(gore: GoreComponent, on: bool) -> void:
	gore.show_bones = on
	for mi in organ_nodes(gore):
		mi.visible = on


# ------------------------------------------------------------------------------ tracing

## Traces a shot from `from` along `dir` for `length` metres through this character's bones and
## organs. With `ricochet_chance` > 0 the round can glance off one dense bone (RICOCHET_BONES),
## deflecting (towards `deflect_hint` if given) with reduced energy.
## Returns {path: PackedVector3Array (the round's polyline), hits: [hit...], ricochet: bool}, hits in
## the order the round meets them. A hit is {kind ("bone"/"organ"), node, name, pid, entry, exit,
## normal (at entry), s (distance along the path to the entry), s_out}.
static func plan_shot(gore: GoreComponent, from: Vector3, dir: Vector3, length: float,
		ricochet_chance := 0.0, seed := 0, deflect_hint := Vector3.ZERO) -> Dictionary:
	ensure(gore)
	var rng := RandomNumberGenerator.new()
	rng.seed = seed
	var path := PackedVector3Array([from])
	var hits: Array[Dictionary] = []
	var a := from
	var d := dir.normalized()
	var remaining := length
	var s0 := 0.0
	var bounced := false
	var glanced: Object = null
	while remaining > 0.001:
		var b := a + d * remaining
		var seg := trace_segment(gore, a, b)
		var cut := -1.0
		var cut_normal := Vector3.ZERO
		var cut_node: Object = null
		if not bounced and ricochet_chance > 0.0:
			for h in seg:
				if h.kind == "bone" and _dense(h.name) and rng.randf() < ricochet_chance:
					cut = h.t_in
					cut_normal = h.normal
					cut_node = h.node
					break
		for h in seg:
			if cut >= 0.0 and h.t_in > cut + 1e-5:
				continue
			if h.node == glanced:
				continue   # the bone it just glanced off
			h.s = s0 + h.t_in * remaining
			h.s_out = s0 + (minf(h.t_out, cut) if cut >= 0.0 else h.t_out) * remaining
			if cut >= 0.0 and h.t_out > cut:
				h.exit = a + d * remaining * cut
			hits.append(h)
		if cut < 0.0:
			path.append(b)
			break
		var p := a + d * remaining * cut
		path.append(p)
		glanced = cut_node
		s0 += remaining * cut
		remaining = minf(remaining * (1.0 - cut) * 0.6, 0.3)
		# Glance: part reflection, part carry-on, plus scatter (or a hint, for scripted shots).
		var refl := d.bounce(cut_normal) if cut_normal.length() > 0.5 else -d
		var nd := (refl * 0.45 + d * 0.55).normalized()
		if deflect_hint.length() > 0.01:
			nd = (nd * 0.25 + deflect_hint.normalized()).normalized()
		else:
			var axis := nd.cross(Vector3(rng.randf_range(-1, 1), rng.randf_range(-1, 1), rng.randf_range(-1, 1))).normalized()
			if axis.length() > 0.5:
				nd = nd.rotated(axis, deg_to_rad(rng.randf_range(10.0, 30.0)))
		if nd.angle_to(d) < deg_to_rad(20.0):
			var ax := d.cross(Vector3.UP if absf(d.y) < 0.9 else Vector3.RIGHT).normalized()
			nd = d.rotated(ax, deg_to_rad(20.0))
		d = nd
		a = p + d * 0.003
		bounced = true
	return {"path": path, "hits": hits, "ricochet": bounced}


## Every bone piece and organ the segment a->b passes through, sorted by entry.
## Hit fields as in plan_shot, plus t_in / t_out (0..1 along the segment).
static func trace_segment(gore: GoreComponent, a: Vector3, b: Vector3) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var len := a.distance_to(b)
	if len < 1e-5:
		return out
	var cands: Array[MeshInstance3D] = []
	if gore.internal_model == 0:
		# Simple: limb bones and organs are volumes; the torso and skull are traced exactly.
		out.append_array(GoreVolumes.trace(gore, a, b))
		if not gore.has_meta("gore_exact_pieces"):
			var exact: Array[MeshInstance3D] = []
			for mi in bone_nodes(gore):
				var bone_r := String(gore._region_base(gore._bone_region.get(_owner_bone(gore, mi), &"torso")))
				if not GoreVolumes.LIMB_REGIONS.has(bone_r) and not _piece_name(mi.get_meta("pid", "")).contains("vertebra"):
					exact.append(mi)   # (vertebrae are the spine cylinders)
			gore.set_meta("gore_exact_pieces", exact)
		for mi in gore.get_meta("gore_exact_pieces"):
			if is_instance_valid(mi):
				cands.append(mi)
	else:
		cands = bone_nodes(gore)
		cands.append_array(organ_nodes(gore))
	for mi in cands:
		if mi.get_meta("broken", false) or mi.mesh == null:
			continue
		if not gore.skeleton.is_ancestor_of(mi):
			continue   # carried off with a severed limb
		var gx := mi.global_transform
		var box := gx * mi.mesh.get_aabb()
		if not box.grow(0.002).intersects_segment(a, b):
			continue
		var tm := _tri_mesh(mi.mesh)
		var inv := gx.affine_inverse()
		var la := inv * a
		var lb := inv * b
		# The BVH is built at TRI_SCALE: Godot's triangle tests use a fixed epsilon on an unnormalised
		# determinant, which rejects millimetre-sized anatomy triangles at true scale.
		var r_in := tm.intersect_segment(la * TRI_SCALE, lb * TRI_SCALE)
		if r_in.is_empty():
			continue
		var r_out := tm.intersect_segment(lb * TRI_SCALE, la * TRI_SCALE)
		r_in.position = (r_in.position as Vector3) / TRI_SCALE
		if not r_out.is_empty():
			r_out.position = (r_out.position as Vector3) / TRI_SCALE
		var p_in: Vector3 = gx * (r_in.position as Vector3)
		var p_out: Vector3 = gx * (r_out.position as Vector3) if not r_out.is_empty() else p_in
		var n: Vector3 = (gx.basis.inverse().transposed() * (r_in.normal as Vector3)).normalized()
		var organ := mi.has_meta("organ")
		var pid: String = mi.get_meta("pid", "")
		out.append({"kind": "organ" if organ else ("cartilage" if mi.get_meta("cartilage", false) else "bone"), "node": mi,
				"name": String(mi.get_meta("organ")) if organ else _piece_name(pid),
				"pid": pid, "entry": p_in, "exit": p_out, "normal": n,
				"t_in": a.distance_to(p_in) / len, "t_out": a.distance_to(p_out) / len, "s": 0.0, "s_out": 0.0})
	out.sort_custom(func(x, y): return x.t_in < y.t_in)
	return out


## The skeleton bone whose bone set holds a piece.
static func _owner_bone(gore: GoreComponent, mi: Node) -> int:
	if mi.has_meta("gore_owner_bone"):
		return mi.get_meta("gore_owner_bone")
	var b := -1
	for k in gore._bones.keys():
		if gore._bones[k].node == mi.get_parent():
			b = k
			break
	mi.set_meta("gore_owner_bone", b)
	return b


## Organs the cavity of a shot (cone a -> b, radii ra -> rb) reaches without the path going through
## them (names, minus `exclude`).
static func cone_organs(gore: GoreComponent, a: Vector3, b: Vector3, ra: float, rb: float, exclude: Array) -> Array:
	if gore.internal_model == 0:
		return GoreVolumes.cone_organs(gore, a, b, ra, rb, exclude)
	var out := []
	for e in cone_nodes(organ_nodes(gore), gore, a, b, ra, rb):
		var nm: String = e.node.get_meta("organ", "")
		if nm != "" and not exclude.has(nm) and not out.has(nm):
			out.append(nm)
	return out


static func _tri_mesh(m: Mesh) -> TriangleMesh:
	var id := m.get_instance_id()
	if not _tm.has(id):
		var f := m.get_faces()
		for i in f.size():
			f[i] *= TRI_SCALE
		var arr := []
		arr.resize(Mesh.ARRAY_MAX)
		arr[Mesh.ARRAY_VERTEX] = f
		var am := ArrayMesh.new()
		am.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
		_tm[id] = am.generate_triangle_mesh()
	return _tm[id]


static func _piece_name(pid: String) -> String:
	if GoreAnatomy._data.has("pieces") and GoreAnatomy._data.pieces.has(pid):
		return GoreAnatomy._data.pieces[pid].name
	return pid


static func _dense(name: String) -> bool:
	for k in RICOCHET_BONES:
		if name.contains(k):
			return true
	return false


# ------------------------------------------------------------------------------ damage

## Applies one hit from plan_shot. Organs get their wound channel; bones only a puff of bone dust,
## since which bones break is decided by the cone between the entry and exit wounds (break_cone).
static func apply(gore: GoreComponent, hit: Dictionary, dir: Vector3) -> void:
	if hit.kind == "bone":
		_burst(gore, hit.entry, dir, Color(0.85, 0.8, 0.7), 18)
	elif hit.kind == "joint":
		_burst(gore, hit.entry, dir, Color(0.85, 0.78, 0.7), 14)
	elif hit.kind == "cartilage":
		# Cartilage doesn't shatter: the round punches a hole through it.
		_burst(gore, hit.entry, dir, Color(0.8, 0.75, 0.78), 10)
	else:
		wound_organ(gore, hit.node, hit.entry, hit.exit)
		_burst(gore, hit.entry, dir, gore.blood_color.lightened(0.15), 70)


## Swaps a bone piece for the pre-baked fracture variant whose impact centre is nearest `p`.
## Small chunks near the impact fly off as splinters; the big remainder pieces open along the
## cracks. Returns the number of chunks (0 if the piece has no fracture data or is already broken).
static func fracture(gore: GoreComponent, mi: MeshInstance3D, p: Vector3, dir: Vector3) -> int:
	ensure(gore)
	var pid: String = mi.get_meta("pid", "")
	if mi.get_meta("broken", false) or not _frac.has(pid):
		return 0
	var inv := mi.global_transform.affine_inverse()
	var pl := inv * p
	var variants: Array = _frac[pid]
	var best := 0
	var bd := INF
	for k in variants.size():
		var c: Array = variants[k].c
		var dd := pl.distance_to(Vector3(c[0], c[1], c[2]))
		if dd < bd:
			bd = dd
			best = k
	var holder := Node3D.new()
	holder.name = "Broken_" + pid
	holder.transform = mi.transform
	mi.get_parent().add_child(holder)
	mi.visible = false
	mi.set_meta("broken", true)
	mi.set_meta("broken_node", holder)
	var dl := (inv.basis * dir).normalized()
	var chunks := []
	var max_vol := 0.0
	for j in int(variants[best].n):
		var m: Mesh = _frac_meshes.get("F_%s__v%d__c%d" % [pid, best, j])
		if m == null:
			continue
		var bx := m.get_aabb()
		var vol := bx.size.x * bx.size.y * bx.size.z
		max_vol = maxf(max_vol, vol)
		chunks.append([m, bx.get_center(), vol])
	var anim := fx(gore)
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(pid) ^ int(p.x * 1000.0)
	for ch in chunks:
		var cmi := MeshInstance3D.new()
		cmi.mesh = ch[0]
		cmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		var cut := _cut_gore == gore
		cmi.set_surface_override_material(0, _cut_bone if cut else GoreBones.bone_material())
		if (ch[0] as Mesh).get_surface_count() > 1:
			cmi.set_surface_override_material(1, _cut_inner if cut else inner_material())
		holder.add_child(cmi)
		var away: Vector3 = (ch[1] as Vector3) - pl
		# (with real wound cavities only the small splinters fly: the rest of the shattered bone stays in
		# the wound, where it shows)
		if float(ch[2]) < max_vol * (0.04 if gore.cavities else 0.3):
			var jitter := Vector3(rng.randf_range(-1, 1), rng.randf_range(-1, 1), rng.randf_range(-1, 1))
			var v := (dl * 0.75 + away.normalized() * 0.55 + jitter * 0.3).normalized() * rng.randf_range(0.12, 0.35)
			anim.add_shard(cmi, ch[1], v, jitter.cross(dl), rng.randf_range(2.0, 7.0), rng.randf_range(0.18, 0.32))
		else:
			# The remainder separates a little along the fracture lines.
			cmi.position = away.normalized() * 0.0025
	return chunks.size()


## Opens a wound channel through an organ piece from `entry` to `exit` (world space).
static func wound_organ(gore: GoreComponent, mi: MeshInstance3D, entry: Vector3, exit: Vector3, radius := 0.013) -> void:
	var mat := mi.material_override as ShaderMaterial
	if mat == null or mat.shader != DAMAGE_SHADER:
		mat = _damage_material(mi)
	var count: int = mat.get_shader_parameter("hole_count")
	var idx := count if count < MAX_HOLES else MAX_HOLES - 1
	var inv := mi.global_transform.affine_inverse()
	var sc := mi.global_transform.basis.get_scale()
	var r_local := radius / maxf((sc.x + sc.y + sc.z) / 3.0, 1e-4)
	var name: String = mi.get_meta("organ", "")
	if name == "heart" or name.begins_with("lung") or name == "liver":
		r_local *= 1.4   # fluid-filled / spongy tissue tears wider
	# Extend the channel a little past the surfaces so it opens cleanly.
	var d := (exit - entry).normalized() if exit.distance_to(entry) > 1e-4 else Vector3.ZERO
	var a := inv * (entry - d * 0.01)
	var b := inv * (exit + d * 0.01)
	var ha: Array = mat.get_shader_parameter("hole_a")
	var hb: Array = mat.get_shader_parameter("hole_b")
	ha[idx] = Vector4(a.x, a.y, a.z, 0.0)
	hb[idx] = Vector4(b.x, b.y, b.z, 0.0)
	mat.set_shader_parameter("hole_a", ha)
	mat.set_shader_parameter("hole_b", hb)
	mat.set_shader_parameter("hole_count", mini(count + 1, MAX_HOLES))
	fx(gore).add_hole(mat, idx, r_local)
	mi.set_meta("wounded", true)


## Sums up a list of hits for gameplay: lethal (an instantly lethal organ was hit), damage_mult and
## bleed_mult (the worst organ's), and the organ and bone names hit.
static func report(hits: Array) -> Dictionary:
	var r := {"lethal": false, "damage_mult": 1.0, "bleed_mult": 1.0, "organs": [], "bones": [], "cartilage": [],
			"joints": [], "joint_regions": []}
	for h in hits:
		if h.kind == "organ":
			if not r.organs.has(h.name):
				r.organs.append(h.name)
			var e: Dictionary = ORGAN_EFFECTS.get(h.name, {"lethal": false, "mult": 1.2, "bleed": 1.0})
			r.lethal = r.lethal or bool(e.lethal)
			r.damage_mult = maxf(r.damage_mult, float(e.mult))
			r.bleed_mult = maxf(r.bleed_mult, float(e.bleed))
		elif h.kind == "cartilage":
			if not r.cartilage.has(h.name):
				r.cartilage.append(h.name)
		elif h.kind == "joint":
			if not r.joints.has(h.name):
				r.joints.append(h.name)
				r.joint_regions.append(h.region)
		elif not r.bones.has(h.name):
			r.bones.append(h.name)
	return r


## Kill cam cutaway: tissue on the camera's side of the bullet path, within `radius` of it, is cut
## away (bones, fracture chunks and organs) so the wound channel can be seen. Call update_cutaway
## every frame while it's on (the camera moves).
static func set_cutaway(gore: GoreComponent, on: bool, radius := 0.07) -> void:
	ensure(gore)
	if _cut_bone == null:
		_cut_bone = ShaderMaterial.new()
		_cut_bone.shader = load(BONE_CUT_SHADER_PATH)
		_cut_bone.set_shader_parameter("color", GoreBones.bone_material().albedo_color)
		_cut_inner = ShaderMaterial.new()
		_cut_inner.shader = _cut_bone.shader
		_cut_inner.set_shader_parameter("color", Color(0.78, 0.5, 0.4))
		_cut_inner.set_shader_parameter("spongy", true)
		_cut_inner.set_shader_parameter("roughness", 0.95)
		_cut_cart = ShaderMaterial.new()
		_cut_cart.shader = _cut_bone.shader
		_cut_cart.set_shader_parameter("color", GoreBones.CARTILAGE_COLOR)
	_cut_gore = gore if on else null
	for m in _cut_materials(gore):
		m.set_shader_parameter("cut_on", on)
		m.set_shader_parameter("cut_r", radius)
	for mi in bone_nodes(gore):
		mi.material_override = (_cut_cart if mi.get_meta("cartilage", false) else _cut_bone) if on else GoreBones.material_for(mi)
		var holder: Node = mi.get_meta("broken_node") if mi.has_meta("broken_node") else null
		if holder:
			for c in holder.get_children():
				var cmi := c as MeshInstance3D
				cmi.set_surface_override_material(0, _cut_bone if on else GoreBones.bone_material())
				if cmi.mesh.get_surface_count() > 1:
					cmi.set_surface_override_material(1, _cut_inner if on else inner_material())


static func update_cutaway(gore: GoreComponent, path_point: Vector3, path_dir: Vector3, camera_pos: Vector3) -> void:
	var d := path_dir.normalized()
	var to_cam := camera_pos - path_point
	var n := to_cam - d * to_cam.dot(d)
	n = n.normalized() if n.length() > 1e-4 else Vector3.UP
	for m in _cut_materials(gore):
		m.set_shader_parameter("cut_p", path_point)
		m.set_shader_parameter("cut_d", d)
		m.set_shader_parameter("cut_n", n)


static func _cut_materials(gore: GoreComponent) -> Array[ShaderMaterial]:
	var out: Array[ShaderMaterial] = []
	if _cut_bone:
		out.append(_cut_bone)
		out.append(_cut_inner)
		out.append(_cut_cart)
	for mi in organ_nodes(gore):
		var m := mi.material_override as ShaderMaterial
		if m:
			out.append(m)
	return out


static func inner_material() -> StandardMaterial3D:
	if _inner_mat == null:
		_inner_mat = StandardMaterial3D.new()
		_inner_mat.albedo_color = Color(0.78, 0.5, 0.4)
		_inner_mat.roughness = 0.95
		var noise := FastNoiseLite.new()
		noise.noise_type = FastNoiseLite.TYPE_CELLULAR
		noise.frequency = 0.09
		var tex := NoiseTexture2D.new()
		tex.noise = noise
		tex.width = 128
		tex.height = 128
		tex.seamless = true
		_inner_mat.albedo_texture = tex
		_inner_mat.uv1_triplanar = true
		_inner_mat.uv1_scale = Vector3(60, 60, 60)
		_inner_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	return _inner_mat


static func _damage_material(mi: MeshInstance3D) -> ShaderMaterial:
	var mat := ShaderMaterial.new()
	mat.shader = DAMAGE_SHADER
	mat.set_shader_parameter("color", mi.get_meta("organ_color", Color(0.8, 0.4, 0.4)))
	var zeros := []
	for i in MAX_HOLES:
		zeros.append(Vector4.ZERO)
	mat.set_shader_parameter("hole_a", zeros.duplicate())
	mat.set_shader_parameter("hole_b", zeros.duplicate())
	mat.set_shader_parameter("hole_count", 0)
	mi.material_override = mat
	return mat


## A short spray of blood or bone dust inside the body, played on unscaled time.
static func _burst(gore: GoreComponent, at: Vector3, dir: Vector3, col: Color, amount: int) -> void:
	var p := CPUParticles3D.new()
	p.one_shot = true
	p.amount = amount
	p.lifetime = 0.7
	p.explosiveness = 0.9
	p.local_coords = false
	p.direction = dir
	p.spread = 35.0
	p.initial_velocity_min = 0.15
	p.initial_velocity_max = 0.45
	p.gravity = Vector3(0, -0.2, 0)
	p.damping_min = 0.4
	p.damping_max = 0.8
	p.scale_amount_min = 0.3
	p.scale_amount_max = 1.0
	var sm := SphereMesh.new()
	sm.radius = 0.0011
	sm.height = 0.0022
	sm.radial_segments = 6
	sm.rings = 3
	var m := StandardMaterial3D.new()
	m.albedo_color = col
	m.roughness = 0.2
	sm.material = m
	p.mesh = sm
	p.speed_scale = 1.0 / maxf(Engine.time_scale, 1e-3)
	p.process_mode = Node.PROCESS_MODE_ALWAYS
	gore._fx_root().add_child(p)
	p.global_position = at
	p.emitting = true
	gore._free_later(p, 2.0 * maxf(Engine.time_scale, 0.02))

# ------------------------------------------------------------------------------ cone of damage

## Bones that reach into the cone from `a` (radius ra, the entry wound) to `b` (radius rb, the exit
## wound): [{node, impact, s (0..1 along the cone)}], ordered from the entry.
static func cone_bones(gore: GoreComponent, a: Vector3, b: Vector3, ra: float, rb: float) -> Array:
	var nodes := bone_nodes(gore).filter(func(m): return not m.get_meta("broken", false))
	return cone_nodes(nodes, gore, a, b, ra, rb)


## Which of `nodes` (bone pieces or organs) reach into the cone a (radius ra) -> b (radius rb):
## [{node, impact, s}], ordered from a.
static func cone_nodes(nodes: Array, gore: GoreComponent, a: Vector3, b: Vector3, ra: float, rb: float) -> Array:
	var out := []
	var axis := b - a
	var length := axis.length()
	if length < 1e-4:
		return out
	var d := axis / length
	for mi: MeshInstance3D in nodes:
		if mi.mesh == null or not gore.skeleton.is_ancestor_of(mi):
			continue
		var gx := mi.global_transform
		if not (gx * mi.mesh.get_aabb()).grow(rb).intersects_segment(a, b):
			continue
		var best := -1.0
		var best_p := Vector3.ZERO
		for v in _sample_verts(mi.mesh):
			var p := gx * v
			var t := (p - a).dot(d)
			if t < 0.0 or t > length:
				continue
			var r := lerpf(ra, rb, t / length)
			if (p - a - d * t).length() <= r and (best < 0.0 or t < best):
				best = t
				best_p = p
		if best >= 0.0:
			out.append({"node": mi, "impact": best_p, "s": best / length})
	out.sort_custom(func(x, y): return x.s < y.s)
	return out


## Breaks every bone in the cone (see cone_bones). With `eject`, the fragments inside the cone are
## blown out through the exit wound as debris. Returns the anatomical names of the bones broken.
static func break_cone(gore: GoreComponent, a: Vector3, b: Vector3, ra: float, rb: float, dir: Vector3, eject := true) -> Array:
	var names := []
	var budget := [MAX_EJECTED]
	for e in cone_bones(gore, a, b, ra, rb):
		names.append(_piece_name(e.node.get_meta("pid", "")))
		break_bone(gore, e.node, e.impact, dir, a, b, ra, rb, eject, budget)
	return names


## Breaks one bone piece at `impact` and, with `eject`, blows the fragments that lie inside the cone
## (a..b, radii ra..rb) out along the shot as debris (up to budget[0], which is decremented).
static func break_bone(gore: GoreComponent, mi: MeshInstance3D, impact: Vector3, dir: Vector3, a: Vector3, b: Vector3,
		ra: float, rb: float, eject: bool, budget := [MAX_EJECTED]) -> void:
	if fracture(gore, mi, impact, dir) == 0 and not mi.get_meta("broken", false):
		return
	_burst(gore, impact, dir, Color(0.85, 0.8, 0.7), 18)
	if not eject:
		return
	var holder := mi.get_meta("broken_node") as Node3D
	if holder == null:
		return
	var axis := b - a
	var length := maxf(axis.length(), 1e-4)
	var d := axis / length
	var max_vol := 0.0
	for c in holder.get_children():
		var bx := (c as MeshInstance3D).mesh.get_aabb()
		max_vol = maxf(max_vol, bx.size.x * bx.size.y * bx.size.z)
	for c in holder.get_children():
		if budget[0] <= 0:
			return
		var cmi := c as MeshInstance3D
		if cmi == null or not cmi.visible:
			continue
		var bx := cmi.mesh.get_aabb()
		var centre := cmi.global_transform * bx.get_center()
		var t := clampf((centre - a).dot(d), 0.0, length)
		var r := lerpf(ra, rb, t / length) * 1.3
		# Out go the splinters shattered at the impact, and any piece lying in the cone.
		var splinter := bx.size.x * bx.size.y * bx.size.z < max_vol * (0.04 if gore.cavities else 0.3) and centre.distance_to(impact) < r * 3.0
		if not splinter and (centre - a - d * t).length() > r:
			continue
		if not splinter and gore.cavities:
			# A large piece in the round's path stays in the wound, shoved toward the exit and turned:
			# with real wound cavities the shattered bone lies open in it
			var lp := (cmi.get_parent() as Node3D).global_transform.affine_inverse()
			var push := (lp.basis * dir).normalized() * randf_range(0.006, 0.016)
			cmi.position += push
			cmi.rotate_object_local(Vector3(randf_range(-1, 1), randf_range(-1, 1), randf_range(-1, 1)).normalized(),
					deg_to_rad(randf_range(8.0, 22.0)))
			continue
		_eject(gore, cmi, centre, dir)
		budget[0] -= 1


const FRAGMENT_FALL_TIME := 3.0   # seconds a fragment falling through the floor lives


## A bone fragment blown out of the body: a small rigid body in the world, visible from outside.
static func _eject(gore: GoreComponent, cmi: MeshInstance3D, centre: Vector3, dir: Vector3) -> void:
	var body := RigidBody3D.new()
	body.name = "BoneFragment"
	body.mass = 0.02
	if gore.bone_fragments_land:
		body.collision_layer = gore.debris_layer
		body.collision_mask = gore.ground_mask
		body.continuous_cd = true   # small and fast: don't tunnel through thin floors
	else:
		body.collision_layer = 0    # out through the exit and on down through the floor
		body.collision_mask = 0
	var piece := MeshInstance3D.new()
	piece.mesh = cmi.mesh
	for si in cmi.mesh.get_surface_count():
		piece.set_surface_override_material(si, GoreBones.bone_material() if si == 0 else inner_material())
	body.add_child(piece)
	var shape := CollisionShape3D.new()
	var sph := SphereShape3D.new()
	var size := (cmi.global_basis * cmi.mesh.get_aabb().size).abs()
	sph.radius = clampf(minf(size.x, minf(size.y, size.z)) * 0.5, 0.002, 0.02)
	shape.shape = sph
	body.add_child(shape)
	gore._fx_root().add_child(body, true)
	body.global_position = centre
	piece.global_transform = cmi.global_transform
	cmi.visible = false   # it left the body
	var spread := Vector3(randf_range(-1, 1), randf_range(-1, 1), randf_range(-1, 1)) * 0.35
	var v := (dir.normalized() + spread).normalized() * randf_range(3.0, 8.0) + Vector3.UP * 0.6
	v.x *= gore.fragment_horizontal_speed     # mostly a spray out of the wound, not a long throw
	v.z *= gore.fragment_horizontal_speed
	body.linear_velocity = v
	body.angular_velocity = Vector3(randf_range(-25, 25), randf_range(-25, 25), randf_range(-25, 25))
	if not gore.bone_fragments_land:
		gore._free_later(body, FRAGMENT_FALL_TIME)   # well below the floor by then
	elif gore.debris_lifetime > 0.0:
		gore._free_later(body, gore.debris_lifetime)


## Up to ~300 of a mesh's vertices (enough to test whether a bone reaches into the cone).
static func _sample_verts(m: Mesh) -> PackedVector3Array:
	var id := m.get_instance_id()
	if not _verts.has(id):
		var all := PackedVector3Array()
		for si in m.get_surface_count():
			all.append_array(m.surface_get_arrays(si)[Mesh.ARRAY_VERTEX])
		var step := maxi(1, all.size() / 300)
		var out := PackedVector3Array()
		for i in range(0, all.size(), step):
			out.append(all[i])
		_verts[id] = out
	return _verts[id]
