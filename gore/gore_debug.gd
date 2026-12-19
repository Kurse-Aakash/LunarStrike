## Debug view for a GoreComponent: every hitbox capsule drawn on top of the character (see-through,
## coloured by region, outlined, with its bone name), and the last shot: the direct path to the box
## exit, the damage cone, and a marker at each bone (white), cartilage (blue) and organ (red) the path
## passed through. Created by GoreComponent when debug_show_hitboxes is on.
##
## Toggle every character at once with GoreDebug.set_all(get_tree(), on), or the F3 key in FPSPlayer.
## Start with it on: run the game with the environment variable GORE_DEBUG=1.
class_name GoreDebug
extends Node3D

const REGION_COLORS := {
	"head": Color(1.0, 0.25, 0.25), "neck": Color(1.0, 0.55, 0.15), "torso": Color(1.0, 0.9, 0.2),
	"arm_upper": Color(0.3, 1.0, 0.35), "arm_lower": Color(0.2, 0.9, 0.85), "hand": Color(0.3, 0.55, 1.0),
	"leg_upper": Color(0.7, 0.4, 1.0), "leg_lower": Color(1.0, 0.35, 0.85), "foot": Color(1.0, 0.65, 0.75),
}

## Show the outer hitbox capsules (off: only the internal volumes and the last shot). Shared by every
## character.
static var show_capsules := true

## Show the bone name over each hitbox.
@export var show_labels := true
## Show the last shot (path, cone, what it passed through).
@export var show_last_shot := true

var gore: GoreComponent
var _boxes := {}            # hitbox body -> [fill MeshInstance3D, outline MeshInstance3D, Label3D]
var _shot_mi: MeshInstance3D
var _shot_im := ImmediateMesh.new()
var _fill_mats := {}
var _line_mat: StandardMaterial3D
var _vol_outlines := {}     # volume node -> outline MeshInstance3D


## Turns the debug view on or off for every GoreComponent in the tree.
static func set_all(tree: SceneTree, on: bool) -> void:
	for g in tree.get_nodes_in_group(&"gore_components"):
		(g as GoreComponent).debug_show_hitboxes = on


## F3 in FPSPlayer: off -> hitboxes and internal volumes -> internal volumes only -> off.
static func cycle(tree: SceneTree) -> void:
	if not any_on(tree):
		show_capsules = true
		set_all(tree, true)
	elif show_capsules:
		show_capsules = false
	else:
		show_capsules = true
		set_all(tree, false)


## Whether any character currently shows it.
static func any_on(tree: SceneTree) -> bool:
	return tree.get_nodes_in_group(&"gore_components").any(func(g): return g.debug_show_hitboxes)


func _ready() -> void:
	name = "GoreDebug"
	top_level = true
	_line_mat = StandardMaterial3D.new()
	_line_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_line_mat.vertex_color_use_as_albedo = true
	_line_mat.no_depth_test = true
	_line_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_line_mat.render_priority = 12
	_shot_mi = MeshInstance3D.new()
	_shot_mi.mesh = _shot_im
	_shot_mi.material_override = _line_mat
	_shot_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_shot_mi)


func _process(_delta: float) -> void:
	if gore == null:
		return
	# Hitboxes come and go (severed limbs): keep the overlay in step.
	for body in _boxes.keys():
		if not is_instance_valid(body):
			for n in _boxes[body]:
				if is_instance_valid(n):
					n.queue_free()
			_boxes.erase(body)
	for b in gore._hitbox_bodies.keys():
		var body: StaticBody3D = gore._hitbox_bodies[b]
		if is_instance_valid(body) and not _boxes.has(body):
			_add_box(b, body)
	for body in _boxes.keys():
		var lbl: Label3D = _boxes[body][2]
		lbl.visible = show_labels and show_capsules
		(_boxes[body][0] as Node3D).visible = show_capsules
		(_boxes[body][1] as Node3D).visible = show_capsules
	# Internal volumes (GoreVolumes): bone cylinders white, organ ellipsoids red.
	if gore._ready_done and gore.internal_model == 0 and not gore.has_meta("gore_volumes"):
		GoreInternals.ensure(gore)
	if gore.has_meta("gore_volumes"):
		for vol in gore.get_meta("gore_volumes"):
			var vn: Node3D = vol.node
			if is_instance_valid(vn) and not _vol_outlines.has(vn):
				var om := MeshInstance3D.new()
				om.name = "DebugVolume"
				om.mesh = _unit_cylinder_lines(Color(1, 1, 1)) if vol.shape == "cylinder" else \
						_unit_sphere_lines(Color(0.35, 0.85, 1.0) if vol.kind == "joint" else _organ_color(vol.name))
				om.material_override = _line_mat
				om.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
				vn.add_child(om)
				_vol_outlines[vn] = om
			if _vol_outlines.has(vn) and is_instance_valid(_vol_outlines[vn]):
				_vol_outlines[vn].visible = GoreVolumes.attached(gore, vol)
	_shot_mi.visible = show_last_shot


static func _organ_color(n: String) -> Color:
	match n:
		"heart":
			return Color(1.0, 0.15, 0.2)
		"lung_l", "lung_r":
			return Color(1.0, 0.35, 0.85)
		"abdomen":
			return Color(0.95, 0.6, 0.2)
		"brain":
			return Color(0.85, 0.5, 1.0)
	return Color(1, 0.3, 0.3)


static func _lines_mesh(v: PackedVector3Array, col: Color) -> ArrayMesh:
	var c := PackedColorArray()
	c.resize(v.size())
	c.fill(Color(col, 0.95))
	var arr := []
	arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = v
	arr[Mesh.ARRAY_COLOR] = c
	var m := ArrayMesh.new()
	m.add_surface_from_arrays(Mesh.PRIMITIVE_LINES, arr)
	return m


## The unit cylinder (|y| <= 1, radius 1): end rings, a middle ring, four sides.
static func _unit_cylinder_lines(col: Color) -> ArrayMesh:
	var v := PackedVector3Array()
	for y in [-1.0, 0.0, 1.0]:
		for k in 16:
			var a0 := TAU * k / 16.0
			var a1 := TAU * (k + 1) / 16.0
			v.append(Vector3(cos(a0), y, sin(a0)))
			v.append(Vector3(cos(a1), y, sin(a1)))
	for k in 4:
		var a := TAU * k / 4.0
		v.append(Vector3(cos(a), -1, sin(a)))
		v.append(Vector3(cos(a), 1, sin(a)))
	return _lines_mesh(v, col)


## The unit sphere: three great circles.
static func _unit_sphere_lines(col: Color) -> ArrayMesh:
	var v := PackedVector3Array()
	for ax in 3:
		for k in 32:
			var a0 := TAU * k / 32.0
			var a1 := TAU * (k + 1) / 32.0
			var p0 := Vector3(cos(a0), sin(a0), 0)
			var p1 := Vector3(cos(a1), sin(a1), 0)
			if ax == 1:
				p0 = Vector3(p0.x, 0, p0.y)
				p1 = Vector3(p1.x, 0, p1.y)
			elif ax == 2:
				p0 = Vector3(0, p0.x, p0.y)
				p1 = Vector3(0, p1.x, p1.y)
			v.append(p0)
			v.append(p1)
	return _lines_mesh(v, col)


func _exit_tree() -> void:
	for om in _vol_outlines.values():
		if is_instance_valid(om):
			om.queue_free()
	_vol_outlines.clear()
	for body in _boxes.keys():
		for n in _boxes[body]:
			if is_instance_valid(n):
				n.queue_free()
	_boxes.clear()


func _add_box(b: int, body: StaticBody3D) -> void:
	var cs := body.get_child(0) as CollisionShape3D
	var region := String(gore._region_base(gore._bone_region.get(b, &"torso")))
	var col: Color = REGION_COLORS.get(region, Color.WHITE)
	# See-through fill, drawn over the body.
	var fill := MeshInstance3D.new()
	fill.name = "DebugFill"
	var outline_mesh: ArrayMesh
	if cs.shape is BoxShape3D:
		var bm := BoxMesh.new()
		bm.size = (cs.shape as BoxShape3D).size
		fill.mesh = bm
		outline_mesh = _box_lines((cs.shape as BoxShape3D).size, col)
	else:
		var cap := cs.shape as CapsuleShape3D
		var cm := CapsuleMesh.new()
		cm.radius = cap.radius
		cm.height = cap.height
		cm.radial_segments = 16
		cm.rings = 4
		fill.mesh = cm
		outline_mesh = _capsule_lines(cap.radius, cap.height, col)
	fill.material_override = _fill_material(col)
	fill.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	fill.transform = cs.transform
	body.add_child(fill)
	# Outline: rings round the cylinder, the end caps and four meridians.
	var out := MeshInstance3D.new()
	out.name = "DebugOutline"
	out.mesh = outline_mesh
	out.material_override = _line_mat
	out.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	out.transform = cs.transform
	body.add_child(out)
	var lbl := Label3D.new()
	lbl.name = "DebugLabel"
	lbl.text = gore.skeleton.get_bone_name(b)
	lbl.font_size = 32
	lbl.pixel_size = 0.0011
	lbl.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	lbl.no_depth_test = true
	lbl.render_priority = 13
	lbl.modulate = col.lightened(0.3)
	lbl.outline_size = 10
	lbl.outline_modulate = Color(0, 0, 0, 0.9)
	lbl.position = cs.position
	body.add_child(lbl)
	_boxes[body] = [fill, out, lbl]


func _fill_material(col: Color) -> StandardMaterial3D:
	if not _fill_mats.has(col):
		var m := StandardMaterial3D.new()
		m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		m.albedo_color = Color(col, 0.16)
		m.no_depth_test = true
		m.cull_mode = BaseMaterial3D.CULL_BACK
		m.render_priority = 11
		_fill_mats[col] = m
	return _fill_mats[col]


static func _box_lines(size: Vector3, col: Color) -> ArrayMesh:
	var h := size * 0.5
	var v := PackedVector3Array()
	for a in 3:
		for s1 in [-1.0, 1.0]:
			for s2 in [-1.0, 1.0]:
				var p0 := Vector3.ZERO
				var p1 := Vector3.ZERO
				var b := (a + 1) % 3
				var c := (a + 2) % 3
				p0[a] = -h[a]
				p1[a] = h[a]
				p0[b] = s1 * h[b]
				p1[b] = s1 * h[b]
				p0[c] = s2 * h[c]
				p1[c] = s2 * h[c]
				v.append(p0)
				v.append(p1)
	return _lines_mesh(v, col)


static func _capsule_lines(r: float, h: float, col: Color) -> ArrayMesh:
	var v := PackedVector3Array()
	var half := maxf(h * 0.5 - r, 0.0)
	var seg := 24
	for y in [-half, 0.0, half]:
		for k in seg:
			var a0 := TAU * k / seg
			var a1 := TAU * (k + 1) / seg
			v.append(Vector3(cos(a0) * r, y, sin(a0) * r))
			v.append(Vector3(cos(a1) * r, y, sin(a1) * r))
	# Meridians: straight down the side, round over each cap.
	for k in 4:
		var a := TAU * k / 4.0
		var d := Vector3(cos(a), 0, sin(a))
		v.append(d * r + Vector3(0, -half, 0))
		v.append(d * r + Vector3(0, half, 0))
		for sgn in [1.0, -1.0]:
			for j in 8:
				var t0 := PI * 0.5 * j / 8.0
				var t1 := PI * 0.5 * (j + 1) / 8.0
				v.append(d * cos(t0) * r + Vector3(0, sgn * (half + sin(t0) * r), 0))
				v.append(d * cos(t1) * r + Vector3(0, sgn * (half + sin(t1) * r), 0))
	var c := PackedColorArray()
	c.resize(v.size())
	c.fill(Color(col, 0.9))
	var arr := []
	arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = v
	arr[Mesh.ARRAY_COLOR] = c
	var m := ArrayMesh.new()
	m.add_surface_from_arrays(Mesh.PRIMITIVE_LINES, arr)
	return m


## Draws a shot: entry -> exit (the direct path), the cone (radii ra -> rb), and the hits.
func draw_shot(entry: Vector3, exit: Vector3, ra: float, rb: float, hits: Array, has_exit: bool) -> void:
	_shot_im.clear_surfaces()
	_shot_im.surface_begin(Mesh.PRIMITIVE_LINES)
	var d := (exit - entry).normalized()
	_line(entry - d * 0.3, entry, Color(1, 1, 1, 0.35))
	_line(entry, exit, Color(1, 0.95, 0.2))
	if has_exit:
		_line(exit, exit + d * 0.15, Color(1, 0.95, 0.2, 0.35))
	var u := d.cross(Vector3.UP if absf(d.y) < 0.95 else Vector3.RIGHT).normalized()
	var w := d.cross(u).normalized()
	var cone := Color(0.3, 0.85, 1.0)
	for f in [0.0, 0.5, 1.0]:
		var c := entry.lerp(exit, f)
		var r := lerpf(ra, rb, f)
		for k in 20:
			var a0 := TAU * k / 20.0
			var a1 := TAU * (k + 1) / 20.0
			_line(c + (u * cos(a0) + w * sin(a0)) * r, c + (u * cos(a1) + w * sin(a1)) * r, cone)
	for k in 4:
		var off := u * cos(TAU * k / 4.0) + w * sin(TAU * k / 4.0)
		_line(entry + off * ra, exit + off * rb, Color(cone, 0.6))
	# What the path passed through: a cross at each entry point.
	for h in hits:
		var hc := Color(1, 0.2, 0.2) if h.kind == "organ" else (Color(0.5, 0.7, 1.0) if h.kind == "cartilage" else Color(1, 1, 1))
		var p: Vector3 = h.entry
		var s := 0.008
		_line(p - u * s, p + u * s, hc)
		_line(p - w * s, p + w * s, hc)
		_line(p - d * s, p + d * s, hc)
	_shot_im.surface_end()


func _line(a: Vector3, b: Vector3, c: Color) -> void:
	_shot_im.surface_set_color(c)
	_shot_im.surface_add_vertex(a)
	_shot_im.surface_set_color(c)
	_shot_im.surface_add_vertex(b)
