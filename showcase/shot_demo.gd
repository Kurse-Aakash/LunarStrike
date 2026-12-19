## Shot resolution and medical demo: two rounds into the chest. The first passes between the ribs (soft
## tissue: lung, no bone, no fragments); the second strikes bone (it breaks and its fragments blow out
## of the exit). Drawn over the body: the struck hitbox, each round's direct path to the box exit, and
## its damage cone (entry wound -> 2.5x exit wound). Then an x-ray orbit, with the target's vitals
## (GoreMedical) running fast-forward in the panel.
##   godot --path . --rendering-driver opengl3 --rendering-method gl_compatibility \
##       --write-movie out/f.png --fixed-fps 30 res://showcase/shot_demo.tscn
extends "res://showcase/showcase.gd"

const LAST := 420
var _lines := []          # [{entry, exit, ra, rb, col}]
var _overlay: MeshInstance3D
var _im := ImmediateMesh.new()
var _hud: GoreMedicalHUD
var _label: Label
var _hc := Vector3.ZERO
var _reports := []
var _hidden := false


func _process(_delta: float) -> void:
	if not gore or not gore._ready_done:
		return
	if frame == 0:
		_setup()
	_animate_idle()
	var dir := Vector3(0.0, -0.05, -1.0).normalized()
	match frame:
		40:
			Engine.time_scale = 0.25
			_fire(_lines[0], "Round 1: between the ribs")
		120:
			_fire(_lines[1], "Round 2: strikes bone")
		200:
			Engine.time_scale = 1.0
	# Fast-forward the medical simulation once both rounds are in (a minute per second of video).
	if frame > 130:
		for i in 2:
			gore.medical.step(1.0)
	if frame >= 230 and not _hidden:
		_hidden = true
		_xray(true)
		_label.text = "X-ray: direct paths (yellow), damage cones, the broken rib, fragments outside"
	_draw_overlay()
	# Cameras.
	var c := _hc + Vector3(0.0, -0.05, 0.0)
	if frame < 40:
		cam.look_at_from_position(c + Vector3(0.55, 0.1, 0.9), c)
	elif frame < 130:
		cam.look_at_from_position(c + Vector3(0.95, 0.05, -0.25), c + Vector3(0, 0, -0.1))
	elif frame < 230:
		cam.look_at_from_position(c + Vector3(0.45, 0.1, -1.0), c + Vector3(0, -0.1, -0.25))
	else:
		var a := deg_to_rad(70.0 - (frame - 230) * 0.9)
		cam.look_at_from_position(c + Vector3(sin(a) * 0.6, 0.08, cos(a) * 0.6), c + Vector3(0, -0.04, 0))
	if still_frames.has(frame):
		_save_still.call_deferred(frame)
	frame += 1
	if frame > LAST or (still_frames.size() > 0 and frame > still_frames[still_frames.size() - 1] + 2):
		get_tree().quit()


func _setup() -> void:
	GoreRagdollBuilder.build(gore)
	GoreInternals.ensure(gore)
	gore.enable_dismemberment = false
	# Keep him standing for the demo (normally unconscious = ragdoll).
	gore.medical.state_changed.disconnect(gore._on_medical_state)
	gore.medical.pain_unconscious_chance = 0.0
	gore.medical.tick = 1e9
	var n := 0
	for mi in GoreInternals.organ_nodes(gore):
		if mi.get_meta("organ") == "heart":
			_hc += mi.global_transform * mi.mesh.get_aabb().get_center()
			n += 1
	_hc /= maxf(n, 1)
	var dir := Vector3(0.0, -0.05, -1.0).normalized()
	var space := get_world_3d().direct_space_state
	var cands := []
	for dx in [-0.07, -0.05, -0.09, 0.0, 0.03, -0.03, 0.05, 0.08, -0.11]:
		for dy in [0.03, 0.0, -0.03, -0.06, 0.06]:
			var p := _hc + Vector3(dx, dy, 0.0)
			var h := space.intersect_ray(PhysicsRayQueryParameters3D.create(p - dir, p + dir, gore.hitbox_layer))
			if h.is_empty():
				continue
			var ex := gore.hitbox_exit(h.collider, h.position, dir)
			var bh := GoreInternals.trace_segment(gore, h.position - dir * 0.02, ex).filter(func(x): return x.kind == "bone")
			cands.append({"entry": h.position, "exit": ex, "collider": h.collider, "bone": not bh.is_empty()})
	var soft: Dictionary = cands.filter(func(e): return not e.bone)[0]
	var bone: Dictionary = cands.filter(func(e): return e.bone and (e.entry as Vector3).distance_to(soft.entry) > 0.06)[0]
	var radii := gore.bullet_wound_radii(skel.find_bone("spine_03"))
	soft.merge({"ra": radii.x, "rb": radii.y, "col": Color(0.3, 0.8, 1.0)})
	bone.merge({"ra": radii.x, "rb": radii.y, "col": Color(1.0, 0.55, 0.2)})
	_lines = [soft, bone]
	_overlay = MeshInstance3D.new()
	_overlay.mesh = _im
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.vertex_color_use_as_albedo = true
	m.no_depth_test = true
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.render_priority = 10
	_overlay.material_override = m
	add_child(_overlay)
	var layer := CanvasLayer.new()
	add_child(layer)
	_hud = GoreMedicalHUD.new()
	_hud.patient = gore.medical
	_hud.patient_name = "Target"
	layer.add_child(_hud)
	_label = Label.new()
	_label.position = Vector2(20, 16)
	_label.add_theme_color_override("font_outline_color", Color.BLACK)
	_label.add_theme_constant_override("outline_size", 6)
	_label.add_theme_font_size_override("font_size", 22)
	_label.text = "Two rounds into the chest, from the front"
	layer.add_child(_label)


func _fire(l: Dictionary, title: String) -> void:
	var dir: Vector3 = ((l.exit as Vector3) - (l.entry as Vector3)).normalized()
	var r := gore.shoot(l.entry, dir, 60.0, l.collider)
	_reports.append(r)
	_label.text = "%s — path: %s, bones broken: %s" % [title, ", ".join(PackedStringArray(r.organs)) if not (r.organs as Array).is_empty() else "soft tissue",
			", ".join(PackedStringArray(r.bones_broken)) if not (r.bones_broken as Array).is_empty() else "none"]
	print(title, " ", r)


func _xray(on: bool) -> void:
	GoreInternals.set_internals_visible(gore, on)
	gore.show_bones = on
	for mi in skel.find_children("*", "MeshInstance3D", true, false):
		if mi.has_meta("organ") or mi.has_meta("pid") or String(mi.name).begins_with("Tearout") or mi.get_parent().has_meta("pid"):
			continue
		var n := String(mi.name).to_lower()
		if n == "body" or n.contains("suit") or n.contains("shirt") or n.contains("pants") or n.contains("hair") \
				or n.contains("eye") or n.contains("shoe") or n.contains("brow") or n.contains("lash") or n.contains("teeth") or n.contains("tongue"):
			var mat := StandardMaterial3D.new()
			mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
			mat.albedo_color = Color(0.85, 0.7, 0.6, 0.12)
			mat.cull_mode = BaseMaterial3D.CULL_BACK
			mat.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
			mi.material_override = mat


func _draw_overlay() -> void:
	_im.clear_surfaces()
	_im.surface_begin(Mesh.PRIMITIVE_LINES)
	var shown := 2 if frame >= 120 else (1 if frame >= 40 else 2)
	for i in _lines.size():
		var l: Dictionary = _lines[i]
		if frame >= 40 and frame < 230 and i >= shown:
			continue
		var a: Vector3 = l.entry
		var b: Vector3 = l.exit
		var col: Color = l.col
		var d := (b - a).normalized()
		# Direct path, carried a little past each end.
		_line(a - d * 0.25, a, Color(col, 0.5))
		_line(a, b, Color(1, 0.95, 0.2))
		_line(b, b + d * 0.08, Color(col, 0.5))
		# The cone: rings at the entry, middle and exit, and four sides.
		var u := d.cross(Vector3.UP).normalized()
		var v := d.cross(u).normalized()
		var rings := [[a, float(l.ra)], [(a + b) * 0.5, (float(l.ra) + float(l.rb)) * 0.5], [b, float(l.rb)]]
		for rg in rings:
			for k in 24:
				var t0 := TAU * k / 24.0
				var t1 := TAU * (k + 1) / 24.0
				_line(rg[0] + (u * cos(t0) + v * sin(t0)) * float(rg[1]), rg[0] + (u * cos(t1) + v * sin(t1)) * float(rg[1]), Color(col, 0.9))
		for k in 4:
			var t := TAU * k / 4.0
			var off := u * cos(t) + v * sin(t)
			_line(a + off * float(l.ra), b + off * float(l.rb), Color(col, 0.7))
	# The struck hitbox (the torso capsule), as rings.
	var hb := _lines[0].collider as StaticBody3D
	if hb:
		var cs := hb.get_child(0) as CollisionShape3D
		var cap := cs.shape as CapsuleShape3D
		var xf := cs.global_transform
		var half := cap.height * 0.5 - cap.radius
		for yy in [-half, 0.0, half]:
			for k in 32:
				var t0 := TAU * k / 32.0
				var t1 := TAU * (k + 1) / 32.0
				_line(xf * Vector3(cos(t0) * cap.radius, yy, sin(t0) * cap.radius), xf * Vector3(cos(t1) * cap.radius, yy, sin(t1) * cap.radius),
						Color(0.6, 1.0, 0.6, 0.35))
	_im.surface_end()


func _line(a: Vector3, b: Vector3, c: Color) -> void:
	_im.surface_set_color(c)
	_im.surface_add_vertex(a)
	_im.surface_set_color(c)
	_im.surface_add_vertex(b)
