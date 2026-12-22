## Voxel wound cavities: each round tears a real hole through the body.
##
## Every bullet wound gets a small voxel grid (RES voxels) laid along its channel, from just outside
## the entry wound to past the exit. The round removes tissue along a cone that opens from the entry
## wound to the 2.5x exit (GoreComponent.bullet_wound_radii), wandering with smooth noise, widest a
## little past the middle (the permanent cavity), and when it struck bone the fragments blow out extra
## lobes round the exit. Each voxel stores how much tissue is gone (R) and whether it is inside the body
## (G, from the struck hitbox capsules, for the walls).
##
## All of a character's cavities share one 3D texture atlas (4 x 4 tiles). The skin and clothing are
## drawn by gore_flesh.gdshader, which drops the surface wherever tissue is gone, so the hole is real:
## you see into it and, through a through-and-through wound, out of the other side. Inside, a box riding
## the struck bone (gore_cavity_wall.gdshader) marches each view ray through the voxels and draws the
## torn walls (wet muscle, fat under the skin), with the bones and organs that are really there showing
## where the channel reaches them. Each cavity rides the bone of the struck region nearest its channel,
## and the skin is cut against the box where it is every frame, so the hole and its walls stay together
## alive or as a ragdoll; a corpse shot again and again comes apart.
class_name GoreCavity
extends RefCounted

const RES := Vector3i(16, 16, 24)
const TILES := Vector2i(4, 4)
const MAX := 16
const SHELL := 10            # columns across a cavity for the body's shell
const FLESH_SHADER := preload("gore_flesh.gdshader")
const WALL_SHADER := preload("gore_cavity_wall.gdshader")

var gore: GoreComponent
var slots: Array = []                 # per tile: {bone, box (world unit cube at the hit), on_bone, proxy, wall, time}
var _images: Array[Image] = []
var _tex: ImageTexture3D
var _noise: FastNoiseLite
var _next := 0
## ms the last carve took (for the tests and GORE_PROFILE)
var last_ms := 0.0


static func of(g: GoreComponent) -> GoreCavity:
	if not g.has_meta("gore_cavity"):
		g.set_meta("gore_cavity", GoreCavity.new(g))
	return g.get_meta("gore_cavity")


func _init(g: GoreComponent) -> void:
	gore = g
	var w := RES.x * TILES.x
	var h := RES.y * TILES.y
	for z in RES.z:
		var b := PackedByteArray()
		b.resize(w * h * 2)
		_images.append(Image.create_from_data(w, h, false, Image.FORMAT_RG8, b))
	_tex = ImageTexture3D.new()
	_tex.create(Image.FORMAT_RG8, w, h, RES.z, false, _images)
	_noise = FastNoiseLite.new()
	_noise.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	_noise.frequency = 1.0
	_noise.fractal_octaves = 2
	_noise.seed = randi()


## The skin or clothing material as a ShaderMaterial that cuts the cavities out of it (same look).
static func flesh_material(base: BaseMaterial3D) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = FLESH_SHADER
	m.set_shader_parameter("albedo", base.albedo_color)
	if base.albedo_texture:
		m.set_shader_parameter("texture_albedo", base.albedo_texture)
	else:
		m.set_shader_parameter("texture_albedo", _white())
	if base.normal_enabled and base.normal_texture:
		m.set_shader_parameter("use_normal_map", true)
		m.set_shader_parameter("texture_normal", base.normal_texture)
		m.set_shader_parameter("normal_scale", base.normal_scale)
	m.set_shader_parameter("roughness", base.roughness)
	m.set_shader_parameter("specular", base.metallic_specular)
	m.set_shader_parameter("uv1_scale", base.uv1_scale)
	m.set_shader_parameter("uv1_offset", base.uv1_offset)
	m.set_meta("base", base)
	return m


static var _white_tex: ImageTexture
static func _white() -> ImageTexture:
	if _white_tex == null:
		var img := Image.create(1, 1, false, Image.FORMAT_RGBA8)
		img.fill(Color.WHITE)
		_white_tex = ImageTexture.create_from_image(img)
	return _white_tex


## Carves the channel of one round: struck `bone`, from `entry` to `end` (the exit, or where it stopped)
## along `dir`, entry and exit radii, whether it went through, and whether it struck bone. The voxels
## are filled on a worker thread; the hole opens when they're done (a frame or two), see flush().
func carve(bone: int, entry: Vector3, end: Vector3, r_entry: float, r_exit: float, has_exit: bool, struck_bone: bool,
		bone_hits: Array = []) -> void:
	if bone < 0 or gore._mesh_data.is_empty():
		return
	var t0 := Time.get_ticks_usec()
	var dir := (end - entry).normalized()
	var length := entry.distance_to(end)
	if length < 0.005:
		return
	var back := 0.035                          # outside the skin before the entry (the hitbox sits inside it)
	var fwd := 0.035 if has_exit else 0.02
	var r_far := r_exit if has_exit else r_entry * 1.8
	var half := maxf(r_far, r_entry) * (2.0 if struck_bone else 1.6) + 0.012
	var z := dir
	var x := z.cross(Vector3.UP if absf(z.y) < 0.9 else Vector3.RIGHT).normalized()
	var y := z.cross(x).normalized()
	var span := length + back + fwd
	# the box: the unit cube's corner at (-half, -half, -back) in the channel's frame
	var box := Transform3D(Basis(x * 2.0 * half, y * 2.0 * half, z * span), entry - x * half - y * half - z * back)
	# blow-out lobes where struck bone burst out round the exit
	var lobes := []
	if struck_bone:
		for k in randi_range(3, 5):
			var a := randf() * TAU
			var rr := r_far * randf_range(0.2, 0.75)
			lobes.append([Vector3(cos(a) * rr, sin(a) * rr, length * randf_range(0.55, 1.0)), r_far * randf_range(0.45, 0.85)])
	# the body's capsules in the channel's frame (x, y across, z along from the entry)
	var to_local := Transform3D(Basis(x, y, z), entry).affine_inverse()
	var caps := []
	for cp in _capsules(bone):
		caps.append([to_local * (cp[0] as Vector3), to_local * (cp[1] as Vector3), float(cp[2])])
	# the skin and clothes round the wound (each bone's own vertices, rigid with it), in the channel's
	# frame: the body's shell along the channel, for the walls
	var shell := []
	for b in gore._neighbor_hitbox_bones(bone):
		var pb := gore._pose(b)
		for md in gore._mesh_data:
			var ov: PackedVector3Array = (md.get("owner_verts", {}) as Dictionary).get(b, PackedVector3Array())
			if ov.is_empty():
				continue
			var bind: Transform3D = md.binds[md.bone_bind[b]] if md.bone_bind.has(b) else gore.skeleton.get_bone_global_rest(b).affine_inverse()
			shell.append([ov, to_local * (md.mi as MeshInstance3D).global_transform * pb * bind])
	# where the round went through bone ([entry, exit] each): the bone is laid open there and the
	# fragments blow the wound out from it to the exit
	var bones := []
	for bh in bone_hits:
		var a: Vector3 = to_local * (bh[0] as Vector3)
		var b: Vector3 = to_local * (bh[1] as Vector3)
		var ax: Vector3 = to_local.basis * (bh[2] as Vector3) if bh.size() > 2 else Vector3.ZERO
		bones.append([(a + b) * 0.5, clampf(a.distance_to(b) * 0.5, 0.004, 0.03), ax])
	if not bones.is_empty():
		half = maxf(half, r_far * 1.5 + 0.03)
		box = Transform3D(Basis(x * 2.0 * half, y * 2.0 * half, z * span), entry - x * half - y * half - z * back)
	var job := {"shell": shell, "bones": bones, "r_entry": r_entry, "r_exit": r_exit, "r_far": r_far, "has_exit": has_exit, "length": length,
			"back": back, "span": span, "half": half, "lobes": lobes, "caps": caps,
			"seed": Vector3(randf() * 100.0, randf() * 100.0, randf() * 100.0), "buf": PackedByteArray()}

	# ride the bone of the struck region nearest the channel (the torso's hitbox belongs to the lowest
	# spine bone; a chest wound should bend with the chest)
	var hit_bone := bone
	bone = _nearest_region_bone(bone, entry + dir * minf(length * 0.5, 0.1))
	var slot := _next
	_next = (_next + 1) % MAX
	var entry_slot := {"bone": bone, "hit_bone": hit_bone, "box": box, "time": Time.get_ticks_msec()}
	var pose := gore._pose(bone)
	# on the bone as it is drawn now: the box rides it from here, and the skin is cut against it
	# where it is each frame
	entry_slot["on_bone"] = (gore.skeleton.global_transform * pose).affine_inverse() * box * Transform3D(Basis(), Vector3(0.5, 0.5, 0.5))
	job["slot"] = slot
	job["entry"] = entry_slot
	if threaded:
		job["task"] = WorkerThreadPool.add_task(_fill.bind(job), false, "gore cavity")
		_pending.append(job)
		var tree := gore.get_tree()
		if tree and not tree.process_frame.is_connected(_poll):
			tree.process_frame.connect(_poll)
	else:
		_fill(job)
		_install(job)
	last_ms = (Time.get_ticks_usec() - t0) / 1000.0


## Carve on a worker thread (the hole opens a frame or two after the hit) or at once.
var threaded := true
var _pending: Array = []


## Waits for every carve under way and opens their holes now.
func flush() -> void:
	for job in _pending:
		WorkerThreadPool.wait_for_task_completion(job.task)
		_install(job)
	_pending.clear()
	for sl in slots:
		sl["open"] = 1.0
	_tiles_dirty = true
	_per_frame()


func _poll() -> void:
	var left := []
	for job in _pending:
		if WorkerThreadPool.is_task_completed(job.task):
			WorkerThreadPool.wait_for_task_completion(job.task)
			_install(job)
		else:
			left.append(job)
	_pending = left
	if _pending.is_empty():
		var tree := gore.get_tree() if is_instance_valid(gore) else null
		if tree and tree.process_frame.is_connected(_poll):
			tree.process_frame.disconnect(_poll)


## The voxels of one cavity (R = tissue removed, G = inside the body), into job.buf. No nodes touched:
## it runs on a worker thread.
func _fill(job: Dictionary) -> void:
	var t0 := Time.get_ticks_usec()
	var buf := PackedByteArray()
	buf.resize(RES.x * RES.y * RES.z * 2)
	var r_entry: float = job.r_entry
	var r_exit: float = job.r_exit
	var r_far: float = job.r_far
	var has_exit: bool = job.has_exit
	var length: float = job.length
	var back: float = job.back
	var span: float = job.span
	var half: float = job.half
	var lobes: Array = job.lobes
	var caps: Array = job.caps
	var seed: Vector3 = job.seed
	var soft := 0.004
	var swell := clampf((length - 0.08) / 0.15, 0.0, 1.0)
	var bones: Array = job.bones
	# The body's shell along the channel: per column across it (SHELL x SHELL), the nearest and furthest
	# skin or cloth vertex along it. Inside the body is between the two.
	var nb := SHELL
	var zmin := PackedFloat32Array()
	var zmax := PackedFloat32Array()
	zmin.resize(nb * nb)
	zmax.resize(nb * nb)
	zmin.fill(INF)
	zmax.fill(-INF)
	for src in job.shell:
		var verts: PackedVector3Array = src[0]
		var xf: Transform3D = src[1]
		for v in verts:
			var p := xf * v
			if absf(p.x) >= half or absf(p.y) >= half or p.z < -back - 0.1 or p.z > span:
				continue
			var bi := int((p.x / (2.0 * half) + 0.5) * nb)
			var bj := int((p.y / (2.0 * half) + 0.5) * nb)
			var c := bj * nb + bi
			zmin[c] = minf(zmin[c], p.z)
			zmax[c] = maxf(zmax[c], p.z)
	# columns the vertices missed (sparse mesh): from their neighbours, two passes
	for _pass in 2:
		var zmin2 := zmin.duplicate()
		var zmax2 := zmax.duplicate()
		for bj in nb:
			for bi in nb:
				var c := bj * nb + bi
				if zmin[c] < INF:
					continue
				var lo := 0.0
				var hi := 0.0
				var n := 0
				for d in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
					var ni: int = bi + d.x
					var nj: int = bj + d.y
					if ni < 0 or nj < 0 or ni >= nb or nj >= nb or zmin[nj * nb + ni] == INF:
						continue
					lo += zmin[nj * nb + ni]
					hi += zmax[nj * nb + ni]
					n += 1
				if n >= 2:
					zmin2[c] = lo / n
					zmax2[c] = hi / n
		zmin = zmin2
		zmax = zmax2
	var o := 0
	for k in RES.z:
		var lz := (k + 0.5) / RES.z * span - back
		var s := clampf(lz / length, 0.0, 1.0)
		var r: float
		# narrow for the first part of the path, opening toward the exit (the round yaws as it goes);
		# a long path through the trunk swells in the middle (the permanent cavity)
		if has_exit:
			r = lerpf(r_entry, r_exit, pow(s, 2.2)) + r_exit * 0.15 * sin(PI * s) * swell
		else:
			r = lerpf(r_entry, r_far, s * s)
		var reach := r * 1.3 + soft
		var near_lobes := lobes.filter(func(l): return absf(lz - (l[0] as Vector3).z) < float(l[1]) * 1.3 + soft)
		for j in RES.y:
			var ly := ((j + 0.5) / RES.y - 0.5) * 2.0 * half
			for i in RES.x:
				var lx := ((i + 0.5) / RES.x - 0.5) * 2.0 * half
				var d := sqrt(lx * lx + ly * ly)
				var gone := 0.0
				if d < reach and lz > -back * 0.92:
					var n := _noise.get_noise_3d(lx * 45.0 + seed.x, ly * 45.0 + seed.y, lz * 30.0 + seed.z)
					var rn := r * (1.0 + 0.25 * n)
					gone = clampf((rn - d) / (2.0 * soft) + 0.5, 0.0, 1.0)
					if not has_exit and lz > length:
						# a blind channel ends rounded where the round stopped
						var de := sqrt(d * d + (lz - length) * (lz - length))
						gone = minf(gone, clampf((rn - de) / (2.0 * soft) + 0.5, 0.0, 1.0))
				# struck bone: a pocket round it, and from it out to the exit a wider blowout, so the broken
				# bone lies open in the wound
				for bh in bones:
					var c: Vector3 = bh[0]
					var th: float = bh[1]
					if lz < c.z - th - 0.02:
						continue
					var f := clampf((lz - c.z) / maxf(length + (0.02 if has_exit else 0.0) - c.z, 0.01), 0.0, 1.0)
					var cx := c.x * (1.0 - f)
					var cy := c.y * (1.0 - f)
					var rb := lerpf(th * 1.3 + 0.024, (r_exit if has_exit else r_far) * 1.35, smoothstep(0.0, 1.0, f))
					var db := sqrt((lx - cx) * (lx - cx) + (ly - cy) * (ly - cy))
					if lz < c.z:
						db = Vector3(lx - c.x, ly - c.y, lz - c.z).length()
					if db > rb * 1.35 + soft:
						continue
					var nb2 := _noise.get_noise_3d(lx * 50.0 + seed.z, ly * 50.0 + seed.x, lz * 40.0)
					gone = maxf(gone, clampf((rb * (1.0 + 0.3 * nb2) - db) / (2.0 * soft) + 0.5, 0.0, 1.0))
				# and a trench along the struck bone, so its broken ends lie bare
				for bh in bones:
					var ax: Vector3 = bh[2]
					if ax == Vector3.ZERO:
						continue
					var c: Vector3 = bh[0]
					var th: float = bh[1]
					var q := Vector3(lx, ly, lz) - c
					var along := clampf(q.dot(ax), -(0.05 + th), 0.05 + th)
					var dt := (q - ax * along).length()
					var rt := th + 0.015
					if dt < rt * 1.3 + soft:
						var nt := _noise.get_noise_3d(lx * 70.0 + seed.x, ly * 70.0, lz * 70.0 + seed.y)
						gone = maxf(gone, clampf((rt * (1.0 + 0.25 * nt) - dt) / (2.0 * soft) + 0.5, 0.0, 1.0))
				for lobe in near_lobes:
					var c: Vector3 = lobe[0]
					var dl := Vector3(lx - c.x, ly - c.y, lz - c.z).length()
					if dl > float(lobe[1]) * 1.3 + soft:
						continue      # (out of its reach whatever the noise)
					var rl: float = float(lobe[1]) * (1.0 + 0.3 * _noise.get_noise_3d(lx * 60.0 + seed.y, ly * 60.0, lz * 60.0))
					gone = maxf(gone, clampf((rl - dl) / (2.0 * soft) + 0.5, 0.0, 1.0))
				# inside the body: between the shell's two sides in this column (a little inside them, so
				# tissue never stands out past the skin or clothes); where the mesh gave nothing, deep
				# inside the struck hitbox capsules
				var c := int(((ly / (2.0 * half)) + 0.5) * nb) * nb + int(((lx / (2.0 * half)) + 0.5) * nb)
				var inside := 0.0
				if zmin[c] < INF and zmax[c] - zmin[c] > 0.01:
					var depth := minf(lz - zmin[c], zmax[c] - lz) - 0.003
					inside = clampf(depth / 0.006 + 0.5, 0.0, 1.0)
				else:
					var p := Vector3(lx, ly, lz)
					var sd := INF
					for cp in caps:
						var a: Vector3 = cp[0]
						var ab: Vector3 = cp[1] - a
						var t := clampf((p - a).dot(ab) / maxf(ab.length_squared(), 1e-8), 0.0, 1.0)
						sd = minf(sd, p.distance_to(a + ab * t) - float(cp[2]))
					inside = clampf(0.5 - (sd + 0.02) / 0.012, 0.0, 1.0)
				buf[o] = int(gone * 255.0)
				buf[o + 1] = int(inside * 255.0)
				o += 2
	job.buf = buf
	job.fill_ms = (Time.get_ticks_usec() - t0) / 1000.0


## A filled cavity into the atlas, its wall box on the bone, and every material told.
func _install(job: Dictionary) -> void:
	if not is_instance_valid(gore):
		return
	var slot: int = job.slot
	var tile := Vector2i(slot % TILES.x, slot / TILES.x)
	var buf: PackedByteArray = job.buf
	var n := RES.x * RES.y * 2
	for k in RES.z:
		var img := Image.create_from_data(RES.x, RES.y, false, Image.FORMAT_RG8, buf.slice(k * n, (k + 1) * n))
		_images[k].blit_rect(img, Rect2i(0, 0, RES.x, RES.y), Vector2i(tile.x * RES.x, tile.y * RES.y))
	_tex.update(_images)
	var entry_slot: Dictionary = job.entry
	if slot < slots.size():
		_free_proxy(slots[slot])
		slots[slot] = entry_slot
	else:
		while slots.size() < slot:
			slots.append({"bone": -1, "dead": true})
		slots.append(entry_slot)
	entry_slot["open"] = 0.0
	_reveal(entry_slot)
	var b: int = entry_slot.bone
	if not gore._is_severed(b):
		_make_proxy(slot, b, entry_slot.on_bone)
	_upload()
	last_fill_ms = float(job.get("fill_ms", 0.0))
	if OS.get_environment("GORE_PROFILE") != "":
		printerr("cavity: voxels %.1f ms (worker thread)" % last_fill_ms)


var last_fill_ms := 0.0


func _nearest_region_bone(bone: int, at: Vector3) -> int:
	var region: Variant = gore._bone_region.get(bone)
	if region == null:
		return bone
	var best := bone
	var best_d := INF
	for b in gore._bone_region:
		if gore._bone_region[b] != region or gore._is_severed(b):
			continue
		var d := at.distance_to(gore.skeleton.global_transform * gore._pose(b).origin)
		if d < best_d:
			best_d = d
			best = b
	return best


## The struck hitbox and its neighbours as capsules [a, b, radius] in world space (a box's palm counts
## as a capsule through its long axis).
func _capsules(bone: int) -> Array:
	var out := []
	for b in gore._neighbor_hitbox_bones(bone):
		var body: Node = gore._hitbox_bodies.get(b)
		if body == null:
			continue
		for c in body.get_children():
			var cs := c as CollisionShape3D
			if cs == null:
				continue
			var g := cs.global_transform
			if cs.shape is CapsuleShape3D:
				var cap := cs.shape as CapsuleShape3D
				var hh := maxf(cap.height * 0.5 - cap.radius, 0.0)
				var sc := g.basis.get_scale().x
				out.append([g * Vector3(0, -hh, 0), g * Vector3(0, hh, 0), cap.radius * sc])
			elif cs.shape is BoxShape3D:
				var bx := (cs.shape as BoxShape3D).size
				var ax := Vector3(0, bx.y * 0.5, 0) if bx.y >= bx.x and bx.y >= bx.z else (Vector3(bx.x * 0.5, 0, 0) if bx.x >= bx.z else Vector3(0, 0, bx.z * 0.5))
				var th := minf(bx.x, minf(bx.y, bx.z)) * 0.5
				out.append([g * (-ax), g * ax, th])
	return out


func _make_proxy(slot: int, bone: int, on_bone: Transform3D) -> void:
	var mi := MeshInstance3D.new()
	mi.name = "Cavity"
	var bm := BoxMesh.new()
	bm.size = Vector3.ONE
	mi.mesh = bm
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var mat := ShaderMaterial.new()
	mat.shader = WALL_SHADER
	mat.set_shader_parameter("own", slot)
	mat.set_shader_parameter("seed", randf() * 50.0)
	if OS.get_environment("CAV_DEBUG") != "":
		mat.set_shader_parameter("debug", int(OS.get_environment("CAV_DEBUG")))
	mi.material_override = mat
	# drawn by whichever cameras draw the body
	mi.layers = (gore._mesh_data[0].mi as VisualInstance3D).layers
	gore._get_attachment(bone).add_child(mi)
	mi.transform = on_bone
	slots[slot]["proxy"] = mi
	slots[slot]["wall"] = mat


func _free_proxy(sl: Dictionary) -> void:
	var p: Node = sl.get("proxy")
	if p and is_instance_valid(p):
		p.queue_free()
	sl.erase("proxy")


## The bones and organs inside a cavity come into sight (they're hidden inside the body otherwise;
## behind unbroken skin they stay out of sight anyway).
func _reveal(sl: Dictionary) -> void:
	var box := (sl.box as Transform3D) * AABB(Vector3.ZERO, Vector3.ONE)
	box = box.grow(0.02)
	var shown := []
	for b in gore._bones.keys():
		var node: Node3D = gore._bones[b].node
		if node == null or not is_instance_valid(node):
			continue
		for c in node.find_children("*", "MeshInstance3D", true, false):
			var mi := c as MeshInstance3D
			if mi.mesh and box.intersects(mi.global_transform * mi.mesh.get_aabb()):
				node.visible = true
				shown.append(node)
				break
	for mi in GoreInternals.organ_nodes(gore):
		if mi.mesh and box.intersects(mi.global_transform * mi.mesh.get_aabb()):
			mi.visible = true
			shown.append(mi)
	sl["revealed"] = shown


func reveal_all() -> void:
	for sl in slots:
		for n in sl.get("revealed", []):
			if is_instance_valid(n):
				(n as Node3D).visible = true


## A limb came off: its cavities' walls go with it (the holes on the piece stay in its skin).
func severed(bone_set: Dictionary) -> void:
	for sl in slots:
		if bone_set.has(int(sl.bone)):
			_free_proxy(sl)


func count() -> int:
	var n := 0
	for sl in slots:
		if not sl.get("dead", false):
			n += 1
	return n


## How much tissue is gone at a world point (0..1), read back from the voxels: valid while the body
## hasn't moved since the hits (the tests, and gameplay checks right after a shot).
func removed_at(world: Vector3) -> float:
	var m := 0.0
	for i in slots.size():
		var sl: Dictionary = slots[i]
		if sl.get("dead", false):
			continue
		var u: Vector3 = (sl.box as Transform3D).affine_inverse() * world
		if u.x < 0 or u.y < 0 or u.z < 0 or u.x >= 1 or u.y >= 1 or u.z >= 1:
			continue
		var vx := Vector3i(int(u.x * RES.x), int(u.y * RES.y), int(u.z * RES.z))
		var tile := Vector2i(i % TILES.x, i / TILES.x)
		m = maxf(m, _images[vx.z].get_pixel(tile.x * RES.x + vx.x, tile.y * RES.y + vx.y).r)
	return m


## Cavity i's world box as it is now (riding its bone), or null once its walls are gone (severed).
func _box_now(i: int) -> Variant:
	var p: Node3D = slots[i].get("proxy")
	if p == null or not is_instance_valid(p) or not p.is_inside_tree():
		return null
	return p.global_transform * Transform3D(Basis(), Vector3(-0.5, -0.5, -0.5))


## The cavities' tiles and the atlas, and which overlap, to every material that draws them (on a
## change); their boxes as they are now go every frame (_per_frame).
func _upload() -> void:
	for m in _materials():
		m.set_shader_parameter("cav_count", slots.size())
		m.set_shader_parameter("cav_atlas", _tex)
	_tiles_dirty = true
	_per_frame()
	if not RenderingServer.frame_pre_draw.is_connected(_per_frame):
		RenderingServer.frame_pre_draw.connect(_per_frame)


func _materials() -> Array:
	var out := []
	for md in gore._mesh_data:
		out.append_array(md.get("flesh", []))
		out.append(md.material)
	for sl in slots:
		if sl.get("wall") != null and sl.get("proxy") != null:
			out.append(sl.wall)
	return out


## Every frame before drawing: each cavity's box where its bone is now, to the skin, clothes, overlay
## and walls, and which walls overlap which.
## How long a wound takes to burst open (seconds of game time: slow in the kill cam's slow motion).
const OPEN_TIME := 0.2
var _tiles_dirty := true
var _last_us := 0


func _per_frame() -> void:
	if not is_instance_valid(gore) or not gore.is_inside_tree():
		if RenderingServer.frame_pre_draw.is_connected(_per_frame):
			RenderingServer.frame_pre_draw.disconnect(_per_frame)
		return
	# each new wound bursts open from the channel outward
	var now := Time.get_ticks_usec()
	var dt := clampf((now - _last_us) / 1e6, 0.0, 0.1) * Engine.time_scale if _last_us > 0 else 0.0
	_last_us = now
	var opening := false
	for sl in slots:
		var o: float = sl.get("open", 1.0)
		if o < 1.0:
			sl["open"] = minf(o + dt / OPEN_TIME, 1.0)
			opening = true
	if opening or _tiles_dirty:
		_tiles_dirty = opening
		var tiles := PackedVector4Array()
		tiles.resize(MAX)
		for i in slots.size():
			var o: float = slots[i].get("open", 1.0)
			tiles[i] = Vector4(i % TILES.x, i / TILES.x, 1.0 - pow(1.0 - o, 3.0), 0)
		for m in _materials():
			m.set_shader_parameter("cav_tile", tiles)
	var xf: Array[Transform3D] = []
	var boxes := []
	for i in MAX:
		var b: Variant = _box_now(i) if i < slots.size() else null
		if b == null:
			xf.append(Transform3D(Basis(), Vector3(-1e4, -1e4, -1e4)))
			boxes.append(AABB())
		else:
			xf.append((b as Transform3D).affine_inverse())
			boxes.append((b as Transform3D) * AABB(Vector3.ZERO, Vector3.ONE))
	for md in gore._mesh_data:
		for m in md.get("flesh", []):
			(m as ShaderMaterial).set_shader_parameter("cav_xf", xf)
		(md.material as ShaderMaterial).set_shader_parameter("cav_xf", xf)
	for i in slots.size():
		var m: ShaderMaterial = slots[i].get("wall")
		var p: Node3D = slots[i].get("proxy")
		if m == null or p == null or not is_instance_valid(p):
			continue
		m.set_shader_parameter("cav_xf", xf)
		m.set_shader_parameter("box_world", p.global_transform)
		var ov := PackedInt32Array()
		for j in slots.size():
			if j != i and ov.size() < 8 and (boxes[j] as AABB).has_volume() and (boxes[i] as AABB).intersects(boxes[j]):
				ov.append(j)
		var n := ov.size()
		ov.resize(8)
		m.set_shader_parameter("overlap_n", n)
		m.set_shader_parameter("overlap", ov)


## A severed piece keeps the skin's look but not the body's cavities (it has left them behind).
static func piece_material(m: Material) -> Material:
	if m is ShaderMaterial and (m as ShaderMaterial).shader == FLESH_SHADER:
		var c := (m as ShaderMaterial).duplicate() as ShaderMaterial
		c.set_shader_parameter("cav_count", 0)
		c.set_meta("base", m.get_meta("base"))
		return c
	return m
