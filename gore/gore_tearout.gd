## Torn tissue on the outside of the body at bullet wounds.
##
## Skin exit wounds are irregular, never round: the round leaves yawing, so the hole is a lopsided
## slit with two to five ragged tears running out from it (mostly from the ends of its long axis),
## skin flaps of different sizes peeled outward showing raw fat underneath, and torn muscle heaped
## more on one side. Clothing rips along its weave instead: straight L, T or X shaped tears with
## angular flaps folded back and loose threads hanging from the torn edges. Entry wounds: a small,
## slightly oval puncture with a raw lip. Each wound is also stretched along its own long axis and
## turned at random, and the pieces burst open over a fraction of a second (unscaled time, so they
## read in slow motion).
class_name GoreTearout
extends RefCounted

const SHADER := preload("gore_tearout.gdshader")
const VARIANTS := 12

static var _exit_meshes: Array[ArrayMesh] = []
static var _cloth_meshes: Array[ArrayMesh] = []
static var _entry_meshes: Array[ArrayMesh] = []
# open in the middle, for a character whose rounds tear real holes (GoreComponent.cavities): the lip
# and flaps round the hole, not a crater plugging it
static var _exit_open: Array[ArrayMesh] = []


## Adds torn tissue at a wound. normal: outward (an exit wound's is the bullet's direction).
## radius: of the hole, in metres. surface_color: the skin or cloth. cloth: rip like fabric.
## long_axis / aspect: the wound's elongation (as drawn by the wound overlay).
static func spawn(gore: GoreComponent, bone: int, pos: Vector3, normal: Vector3, radius: float,
		exit: bool, surface_color: Color, cloth := false, long_axis := Vector3.ZERO, aspect := 1.0) -> MeshInstance3D:
	if gore.cavities and (not exit or cloth):
		return null      # (the hole itself, its torn margin and the overlay's raw rim are the wound in cloth
						 # and at an entry)
	_ensure_meshes()
	var mi := MeshInstance3D.new()
	mi.name = "Tearout"
	var list := _entry_meshes
	if exit:
		list = _cloth_meshes if cloth else (_exit_open if gore.cavities else _exit_meshes)
	mi.mesh = list[randi() % list.size()]
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var mat := ShaderMaterial.new()
	mat.shader = SHADER
	mat.set_shader_parameter("skin_color", surface_color)
	mat.set_shader_parameter("open", 0.0)
	mat.set_shader_parameter("cloth", cloth and exit)
	mat.set_shader_parameter("channel_dark", 0.1 if exit else 1.0)
	mi.material_override = mat
	var att := gore._get_attachment(bone)
	att.add_child(mi, true)   # readable unique names (Tearout2, ...), so they can be found by name
	var n := normal.normalized()
	# X across the surface: cloth tears follow the weave (roughly vertical on a garment); skin
	# follows the wound's long axis.
	var x := Vector3.ZERO
	if cloth and exit:
		var up := Vector3.UP - n * Vector3.UP.dot(n)
		x = up.normalized() if up.length() > 0.2 else n.cross(Vector3.RIGHT).normalized()
		x = x.rotated(n, deg_to_rad(randf_range(-8.0, 8.0)))
	elif long_axis.length() > 0.01:
		x = (long_axis - n * long_axis.dot(n)).normalized()
	if x.length() < 0.5:
		x = n.cross(Vector3.UP if absf(n.y) < 0.9 else Vector3.RIGHT).normalized()
	var y := n.cross(x).normalized()
	if randf() < 0.5:
		x = -x   # turned half way round: twice the variety
		y = -y
	var stretch := aspect if not (cloth and exit) else 1.0
	var b := Basis(x * radius * sqrt(stretch), y * radius / sqrt(stretch), n * radius)
	# Sunk a little so the flaps' roots meet the surface.
	mi.global_transform = Transform3D(b, pos - n * radius * 0.08)
	gore._track_stump(bone, mi)
	GoreInternals.fx(gore).add_tween(mat, "open", 0.0, 1.0, 0.22 if exit else 0.1)
	return mi


static func _ensure_meshes() -> void:
	if not _exit_meshes.is_empty():
		return
	var rng := RandomNumberGenerator.new()
	for v in VARIANTS:
		rng.seed = 1000 + v
		_exit_meshes.append(_build_skin(rng, true))
		rng.seed = 1000 + v
		_exit_open.append(_build_skin(rng, true, true))
		rng.seed = 3000 + v
		_cloth_meshes.append(_build_cloth(rng))
		if v < 6:
			rng.seed = 2000 + v
			_entry_meshes.append(_build_skin(rng, false))


# ---------------------------------------------------------------------------------- skin

## Unit hole, +Z outward. COLOR.r = tissue (0 flap, 0.5 fat, 1 muscle), COLOR.g = depth.
static func _build_skin(rng: RandomNumberGenerator, exit: bool, open := false) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	# An irregular outline: the radius wobbles round the hole (a few random harmonics).
	var harm := []
	for k in 4:
		harm.append([k + 2, rng.randf_range(0.0, TAU), rng.randf_range(0.04, 0.16) * (1.0 if exit else 0.5)])
	var rim := func(a: float) -> float:
		var r := 1.0
		for h in harm:
			r += float(h[2]) * sin(float(h[0]) * a + float(h[1]))
		return r
	_core(st, rng, exit, rim, open)
	if exit:
		# Tears radiate mostly from the two ends of the long (X) axis, plus a few elsewhere.
		var n := rng.randi_range(2, 5)
		for k in n:
			var a := ((0.0 if k % 2 == 0 else PI) + rng.randf_range(-0.6, 0.6)) if k < 2 else rng.randf_range(0.0, TAU)
			_skin_flap(st, rng, a, rim.call(a))
	st.generate_normals()
	return st.commit()


## The torn tissue: a crater with a ragged, everted lip of muscle and fat (uneven all round, higher
## on one side) around the dark wound channel, set off-centre in the hole.
static func _core(st: SurfaceTool, rng: RandomNumberGenerator, exit: bool, rim: Callable, open := false) -> void:
	var rings := 7
	var segs := 28
	var h := 0.22 if exit else 0.1
	var off := Vector2(rng.randf_range(-0.25, 0.25), rng.randf_range(-0.2, 0.2)) * (1.0 if exit else 0.4)
	var lean := Vector2.from_angle(rng.randf_range(0.0, TAU)) * rng.randf_range(0.3, 0.9)
	# Lip height round the hole: a few lumps of random size, not a smooth ring.
	var lumps := []
	for k in rng.randi_range(3, 6):
		lumps.append([rng.randf_range(0.0, TAU), rng.randf_range(0.3, 0.9), rng.randf_range(0.4, 1.6)])
	var lip := func(a: float) -> float:
		var v := 0.35
		for l in lumps:
			var da := wrapf(a - float(l[0]), -PI, PI)
			v += float(l[2]) * exp(-pow(da / float(l[1]), 2.0))
		return v
	var grid := []
	for i in rings + 1:
		var row := []
		var rho := float(i) / rings
		for j in segs:
			var a := TAU * j / segs + (rng.randf_range(-0.07, 0.07) if i > 0 else 0.0)
			var edge: float = rim.call(a) * 0.95
			var rr := rho * edge * (1.0 + (rng.randf_range(-0.18, 0.18) if 0 < i and i < rings else 0.0))
			var p2 := Vector2(cos(a), sin(a)) * rr + off * (1.0 - rho)
			var heap := 1.0 + lean.dot(Vector2(cos(a), sin(a))) * rho
			# Low in the channel, a ragged lip about two thirds out, down to the skin at the edge.
			var prof := 0.12 + exp(-pow((rho - 0.62) / 0.2, 2.0))
			var z := h * prof * float(lip.call(a)) * heap * rng.randf_range(0.5, 1.5)
			if i == rings:
				z = 0.0
			var kind := 1.0
			if rho > 0.55 and rng.randf() < 0.14:
				kind = 0.5
			var depth := 1.0 - smoothstep(0.15, 0.5, rho)
			row.append([Vector3(p2.x, p2.y, z), p2 * 0.25, Color(kind, depth, 0.0)])
		grid.append(row)
	for i in range(4 if open else 0, rings):
		for j in segs:
			var j2 := (j + 1) % segs
			_tri(st, grid[i][j], grid[i + 1][j], grid[i][j2])
			_tri(st, grid[i][j2], grid[i + 1][j], grid[i + 1][j2])


## A ragged skin flap torn along direction `a` from the rim, peeled outward.
static func _skin_flap(st: SurfaceTool, rng: RandomNumberGenerator, a: float, root_r: float) -> void:
	var w := rng.randf_range(0.35, 1.2)
	var length := rng.randf_range(0.3, 1.4)
	var curl := rng.randf_range(1.2, 2.8)
	var rc := length / curl
	var rows := 6
	var cols := 4
	var skew := rng.randf_range(-0.35, 0.35)   # flaps tear off at an angle, not straight out
	var tip := []
	for u in cols + 1:
		tip.append(rng.randf_range(0.55, 1.0))
	var taper := []
	for si in rows + 1:
		taper.append(rng.randf_range(0.4, 0.75))
	var fg := []
	for si in rows + 1:
		var row := []
		for u in cols + 1:
			var s := float(si) / rows * float(tip[u])
			var half := w * 0.5 * (1.0 - float(taper[si]) * s)
			var phi := a + (float(u) / cols - 0.5) * 2.0 * half + skew * s
			var r := root_r + rc * (1.0 - cos(s * curl))
			var z := rc * sin(s * curl) + 0.02
			var closed_r := maxf(root_r - s * length * 0.95, 0.03)
			row.append([Vector3(cos(phi) * r, sin(phi) * r, z), Vector2(cos(phi), sin(phi)) * closed_r,
					Color(0.0, 1.0 - s, 0.0)])
		fg.append(row)
	_strip(st, fg, rows, cols)


# ---------------------------------------------------------------------------------- cloth

## Fabric rips along its weave: arms along the local X (warp) and Y (weft) axes from the hole, in an
## L, T or X; each corner between two neighbouring arms is a triangular flap folded back, and loose
## threads hang from the torn edges. Muscle shows through the middle.
static func _build_cloth(rng: RandomNumberGenerator) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var rim := func(_a: float) -> float: return 0.75
	_core(st, rng, true, rim)
	var shapes := [[0, 1, 2, 3], [0, 1, 2, 3], [0, 1, 3], [1, 2, 3], [0, 1], [1, 2]]   # X, X, T, T, L, L
	var arms_idx: Array = shapes[rng.randi() % shapes.size()]
	var arms := []
	for k in arms_idx:
		var ang := float(k) * PI * 0.5 + deg_to_rad(rng.randf_range(-6.0, 6.0))
		arms.append([ang, rng.randf_range(0.7, 1.5)])
	for i in arms.size():
		var a0: Array = arms[i]
		var a1: Array = arms[(i + 1) % arms.size()]
		var span := wrapf(float(a1[0]) - float(a0[0]), 0.0, TAU)
		if span > PI * 0.75:
			continue   # no flap across a gap wider than a right angle (an L has one flap)
		_cloth_flap(st, rng, a0, a1, span)
	# Loose threads along the tears.
	for arm in arms:
		for k in rng.randi_range(2, 5):
			var along := rng.randf_range(0.3, 1.0) * float(arm[1])
			var base := Vector2.from_angle(float(arm[0])) * along
			_thread(st, rng, Vector3(base.x, base.y, 0.03), Vector2.from_angle(float(arm[0]) + rng.randf_range(-1.6, 1.6)))
	st.generate_normals()
	return st.commit()


## A triangular flap of cloth between two tears (from the hole out to each arm's tip), hinged along
## the line between the tips and folded back outward with a slight crumple.
static func _cloth_flap(st: SurfaceTool, rng: RandomNumberGenerator, a0: Array, a1: Array, span: float) -> void:
	var t0 := Vector2.from_angle(float(a0[0])) * float(a0[1])
	var t1 := Vector2.from_angle(float(a0[0]) + span) * float(a1[1])
	var hinge_mid := (t0 + t1) * 0.5
	var hinge_dir := (t1 - t0).normalized()
	var out := hinge_mid.normalized()
	var fold := rng.randf_range(2.0, 2.9)       # how far it's folded back (radians)
	var rows := 5
	var cols := 4
	var fg := []
	for si in rows + 1:
		var row := []
		var s := float(si) / rows                    # 0 at the hinge, 1 at the point (the hole's centre)
		for u in cols + 1:
			var uu := float(u) / cols
			# Flat: the triangle hinge (t0..t1) -> centre.
			var flat := t0.lerp(t1, uu).lerp(Vector2.ZERO, s)
			# Folded: turned about the hinge line by `fold`, crumpled a little.
			var rel := flat - hinge_mid
			var along := rel.dot(hinge_dir)
			var dist := rel.dot(-out)                # how far the point lies in from the hinge
			var ang := fold * (0.85 + 0.15 * s) + rng.randf_range(-0.12, 0.12) * s
			var p2 := hinge_mid + hinge_dir * along + out * (-cos(ang) * dist)
			# Cloth doesn't fold flat: crumple it.
			var z := sin(ang) * dist + 0.02 + rng.randf_range(-0.05, 0.09) * (0.3 + s)
			row.append([Vector3(p2.x, p2.y, z), flat, Color(0.0, 0.85 - 0.6 * s, 0.0)])
		fg.append(row)
	_strip(st, fg, rows, cols)


## A loose thread: a thin strip hanging off the torn edge.
static func _thread(st: SurfaceTool, rng: RandomNumberGenerator, base: Vector3, dir: Vector2) -> void:
	var length := rng.randf_range(0.15, 0.5)
	var w := 0.018
	var segs := 4
	var prev_l := Vector3.ZERO
	var prev_r := Vector3.ZERO
	var droop := rng.randf_range(0.2, 0.8)
	var closed := Vector2(base.x, base.y)
	var col := Color(0.0, 0.3, 0.0)
	for i in segs + 1:
		var s := float(i) / segs
		var c := base + Vector3(dir.x, dir.y, 0.0) * length * s \
				+ Vector3(0, 0, sin(s * PI) * length * 0.3 - s * s * droop * length)
		var side := Vector3(-dir.y, dir.x, 0.0) * w * (1.0 - 0.6 * s)
		var l := c - side
		var r := c + side
		if i > 0:
			_tri(st, [prev_l, closed, col], [prev_r, closed, col], [l, closed, col], false, true)
			_tri(st, [prev_r, closed, col], [r, closed, col], [l, closed, col], false, true)
		prev_l = l
		prev_r = r


# ---------------------------------------------------------------------------------- helpers

static func _strip(st: SurfaceTool, fg: Array, rows: int, cols: int) -> void:
	for si in rows:
		for u in cols:
			_tri(st, fg[si][u], fg[si][u + 1], fg[si + 1][u], true)
			_tri(st, fg[si][u + 1], fg[si + 1][u + 1], fg[si + 1][u], true)


## Adds a triangle, wound so its front faces +Z in the closed (flat) layout: for a flap, that's the
## skin's (or cloth's) outer side. `as_is` keeps the given order (threads).
static func _tri(st: SurfaceTool, a: Array, b: Array, c: Array, by_closed := false, as_is := false) -> void:
	var pa: Vector3 = Vector3((a[1] as Vector2).x, (a[1] as Vector2).y, 0.0) if by_closed else a[0]
	var pb: Vector3 = Vector3((b[1] as Vector2).x, (b[1] as Vector2).y, 0.0) if by_closed else b[0]
	var pc: Vector3 = Vector3((c[1] as Vector2).x, (c[1] as Vector2).y, 0.0) if by_closed else c[0]
	# Godot's front faces wind clockwise as seen from the front.
	var order := [a, b, c] if as_is or (pb - pa).cross(pc - pa).z < 0.0 else [a, c, b]
	for v in order:
		st.set_color(v[2])
		st.set_uv(Vector2(v[0].x, v[0].y))
		st.set_uv2(v[1])
		st.add_vertex(v[0])
