## Torn tissue on the outside of the body at bullet wounds.
##
## Exit wounds: the skin (or clothing) tears into flaps that peel outward, showing their raw undersides
## of fat and blood, around a lumpy core of torn muscle and fat with the dark wound channel in the
## middle. Entry wounds: a small puncture with a raw, bloody lip. The pieces burst open over a fraction
## of a second (unscaled time, so they read in slow motion). Meshes are built once per variant at unit
## size and shared; each wound is one MeshInstance3D following its bone.
class_name GoreTearout
extends RefCounted

const SHADER := preload("gore_tearout.gdshader")
const VARIANTS := 4

static var _exit_meshes: Array[ArrayMesh] = []
static var _entry_meshes: Array[ArrayMesh] = []


## Adds torn tissue at a wound. normal: outward (an exit wound's is the bullet's direction).
## radius: of the hole, in metres. surface_color: the skin or cloth the flaps are made of.
static func spawn(gore: GoreComponent, bone: int, pos: Vector3, normal: Vector3, radius: float,
		exit: bool, surface_color: Color, cloth := false) -> MeshInstance3D:
	_ensure_meshes()
	var mi := MeshInstance3D.new()
	mi.name = "Tearout"
	var list := _exit_meshes if exit else _entry_meshes
	mi.mesh = list[randi() % list.size()]
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var mat := ShaderMaterial.new()
	mat.shader = SHADER
	mat.set_shader_parameter("skin_color", surface_color)
	mat.set_shader_parameter("open", 0.0)
	mat.set_shader_parameter("cloth", cloth)
	mi.material_override = mat
	var att := gore._get_attachment(bone)
	att.add_child(mi)
	var n := normal.normalized()
	var b := GoreComponent._basis_from_up(n)                 # Y = normal
	b = Basis(b.x, -b.z, b.y).rotated(n, randf() * TAU)       # Z = normal
	# Sunk a little so the flaps' roots meet the surface.
	mi.global_transform = Transform3D(b.scaled_local(Vector3.ONE * radius), pos - n * radius * 0.08)
	gore._track_stump(bone, mi)
	GoreInternals.fx(gore).add_tween(mat, "open", 0.0, 1.0, 0.22 if exit else 0.1)
	return mi


static func _ensure_meshes() -> void:
	if not _exit_meshes.is_empty():
		return
	var rng := RandomNumberGenerator.new()
	for v in VARIANTS:
		rng.seed = 1000 + v
		_exit_meshes.append(_build(rng, true))
		rng.seed = 2000 + v
		_entry_meshes.append(_build(rng, false))


## Unit hole radius, +Z outward. COLOR.r = tissue (0 flap, 0.5 fat, 1 muscle), COLOR.g = depth.
static func _build(rng: RandomNumberGenerator, exit: bool) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	# --- core of torn muscle and fat, dark in the middle (the channel) -------------------------
	var rings := 6
	var segs := 22
	var h := 0.26 if exit else 0.14
	var grid := []   # [ring][seg] -> [pos, closed xy, color]
	for i in rings + 1:
		var row := []
		var rho := 0.95 * float(i) / rings
		for j in segs:
			var a := TAU * j / segs + (rng.randf_range(-0.08, 0.08) if i > 0 else 0.0)
			var rr := rho * (1.0 + (rng.randf_range(-0.2, 0.2) if i > 0 else 0.0))
			# Low in the centre (the channel), heaped up mid-way, down to the skin at the rim.
			var z := h * (0.2 + 0.8 * sin(clampf(rho / 0.95, 0.0, 1.0) * PI * 0.92)) * rng.randf_range(0.35, 1.5)
			if i == rings:
				z = 0.0
			var p := Vector3(cos(a) * rr, sin(a) * rr, z)
			var kind := 1.0
			if rho > 0.5 and rng.randf() < 0.12:
				kind = 0.5   # fat
			var depth := 1.0 - smoothstep(0.0, 0.4, rho)
			row.append([p, Vector2(p.x, p.y) * 0.25, Color(kind, depth, 0.0)])
		grid.append(row)
	for i in rings:
		for j in segs:
			var j2 := (j + 1) % segs
			var a: Array = grid[i][j]
			var b: Array = grid[i][j2]
			var c: Array = grid[i + 1][j]
			var d: Array = grid[i + 1][j2]
			_tri(st, a, c, b)
			_tri(st, b, c, d)
	# --- flaps of skin (exit wounds): torn outward, peeled back towards the surface ------------
	if exit:
		var n := rng.randi_range(5, 7)
		for k in n:
			var phi_c := TAU * k / n + rng.randf_range(-0.25, 0.25)
			var w := TAU / n * rng.randf_range(0.6, 0.95)
			var length := rng.randf_range(0.55, 1.05)
			var curl := rng.randf_range(1.5, 2.6)
			var rc := length / curl
			var rows := 6
			var cols := 4
			var tip := []
			for u in cols + 1:
				tip.append(rng.randf_range(0.7, 1.0))   # ragged tip
			var fg := []
			for si in rows + 1:
				var row := []
				for u in cols + 1:
					var s := float(si) / rows * float(tip[u])
					var half := w * 0.5 * (1.0 - 0.55 * s)
					var phi := phi_c + (float(u) / cols - 0.5) * 2.0 * half
					# Starts straight up at the rim, bends outward and back down onto the skin.
					var r := 1.0 + rc * (1.0 - cos(s * curl))
					var z := rc * sin(s * curl) + 0.02
					var p := Vector3(cos(phi) * r, sin(phi) * r, z)
					# Before tearing, the flap covered the hole.
					var closed_r := maxf(1.0 - s * length * 0.95, 0.03)
					var closed := Vector2(cos(phi), sin(phi)) * closed_r
					row.append([p, closed, Color(0.0, 1.0 - s, 0.0)])
				fg.append(row)
			for si in rows:
				for u in cols:
					_tri(st, fg[si][u], fg[si][u + 1], fg[si + 1][u], true)
					_tri(st, fg[si][u + 1], fg[si + 1][u + 1], fg[si + 1][u], true)
	st.generate_normals()
	return st.commit()


## Adds a triangle, wound so its front faces +Z in the closed (flat) layout: for a flap, that's the
## skin's outer side.
static func _tri(st: SurfaceTool, a: Array, b: Array, c: Array, by_closed := false) -> void:
	var pa: Vector3 = Vector3((a[1] as Vector2).x, (a[1] as Vector2).y, 0.0) if by_closed else a[0]
	var pb: Vector3 = Vector3((b[1] as Vector2).x, (b[1] as Vector2).y, 0.0) if by_closed else b[0]
	var pc: Vector3 = Vector3((c[1] as Vector2).x, (c[1] as Vector2).y, 0.0) if by_closed else c[0]
	# Godot's front faces wind clockwise as seen from the front.
	var order := [a, b, c] if (pb - pa).cross(pc - pa).z < 0.0 else [a, c, b]
	for v in order:
		st.set_color(v[2])
		st.set_uv(Vector2(v[0].x, v[0].y))
		st.set_uv2(v[1])
		st.add_vertex(v[0])
