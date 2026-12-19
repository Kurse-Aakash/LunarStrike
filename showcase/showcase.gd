## Scripted showcase of the gore system on a MakeHuman character (makehuman_male.glb).
## Frame-based timeline; render with:  godot --path . --write-movie out/f.png --fixed-fps 30 res://showcase/showcase.tscn
extends Node3D

var GLB := OS.get_environment("GLB") if OS.get_environment("GLB") != "" else "res://makehuman_male.glb"
const END_FRAME := 600

var skel: Skeleton3D
var gore: GoreComponent
var body_md: Dictionary
var cam: Camera3D
var frame := 0
var still_frames: PackedInt32Array = []
var _rest_global := {}

# camera keys: [frame, position, target]
var CAM_KEYS := [
	[0, Vector3(1.0, 1.45, 2.8), Vector3(0.0, 1.05, 0.0)],
	[60, Vector3(0.8, 1.42, 2.3), Vector3(0.0, 1.15, 0.0)],
	[150, Vector3(0.55, 1.38, 1.55), Vector3(0.05, 1.22, 0.0)],
	[200, Vector3(0.28, 1.32, 0.9), Vector3(0.06, 1.2, 0.0)],
	[265, Vector3(0.3, 1.3, 0.85), Vector3(0.06, 1.18, 0.0)],
	[300, Vector3(1.0, 1.25, 1.15), Vector3(0.32, 1.05, 0.0)],
	[345, Vector3(1.1, 1.0, 1.5), Vector3(0.35, 0.6, 0.2)],
	[380, Vector3(0.45, 0.95, 1.45), Vector3(-0.05, 0.75, 0.0)],
	[440, Vector3(1.3, 1.45, 2.4), Vector3(0.0, 1.0, 0.0)],
	[500, Vector3(1.6, 1.2, 1.9), Vector3(0.0, 0.35, 0.1)],
	[600, Vector3(1.0, 0.85, 1.25), Vector3(0.05, 0.12, 0.0)],
]


func _ready() -> void:
	var sf := OS.get_environment("STILLS")
	if sf != "":
		for s in sf.split(","):
			still_frames.append(int(s))
	_build_world()
	_load_character()


func _build_world() -> void:
	var ground := StaticBody3D.new()
	var gs := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(30, 0.2, 30)
	gs.shape = box
	gs.position = Vector3(0, -0.1, 0)
	ground.add_child(gs)
	var gm := MeshInstance3D.new()
	var pm := PlaneMesh.new()
	pm.size = Vector2(30, 30)
	var gmat := StandardMaterial3D.new()
	gmat.albedo_color = Color(0.32, 0.32, 0.33)
	gmat.roughness = 0.9
	pm.material = gmat
	gm.mesh = pm
	ground.add_child(gm)
	add_child(ground)

	var key := DirectionalLight3D.new()
	key.shadow_enabled = true
	key.light_energy = 1.1
	key.directional_shadow_max_distance = 8.0
	add_child(key)
	key.rotation_degrees = Vector3(-48, 35, 0)
	var rim := DirectionalLight3D.new()
	rim.light_energy = 0.7
	rim.light_color = Color(0.75, 0.82, 1.0)
	add_child(rim)
	rim.rotation_degrees = Vector3(-20, 200, 0)

	var env := WorldEnvironment.new()
	var e := Environment.new()
	e.background_mode = Environment.BG_COLOR
	e.background_color = Color(0.11, 0.12, 0.14)
	e.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	e.ambient_light_color = Color(0.42, 0.43, 0.48)
	e.ambient_light_energy = 0.8
	e.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	e.fog_enabled = true
	e.fog_light_color = Color(0.11, 0.12, 0.14)
	e.fog_density = 0.04
	env.environment = e
	add_child(env)

	cam = Camera3D.new()
	cam.fov = 50
	add_child(cam)
	cam.current = true


func _load_character() -> void:
	var doc := GLTFDocument.new()
	var state := GLTFState.new()
	var err := doc.append_from_file(ProjectSettings.globalize_path(GLB), state)
	assert(err == OK)
	var model: Node3D = doc.generate_scene(state)
	var character := Node3D.new()
	character.name = "Character"
	add_child(character)
	character.add_child(model)
	skel = model.find_children("*", "Skeleton3D", true, false)[0]
	# Rebuild materials as plain StandardMaterial3Ds (keeps textures; compiles fast on software GPUs).
	for n in skel.find_children("*", "MeshInstance3D", true, false):
		var mi := n as MeshInstance3D
		var lname := String(mi.name).to_lower()
		for si in mi.mesh.get_surface_count():
			var src := mi.mesh.surface_get_material(si) as BaseMaterial3D
			var m := StandardMaterial3D.new()
			if src:
				m.albedo_texture = src.albedo_texture
				m.albedo_color = src.albedo_color
				if src.normal_texture:
					m.normal_enabled = true
					m.normal_texture = src.normal_texture
			m.roughness = 0.85
			if lname == "body":
				m.roughness = 0.55
				m.subsurf_scatter_enabled = true
				m.subsurf_scatter_strength = 0.25
				if m.albedo_texture == null:
					m.albedo_color = Color(0.78, 0.56, 0.45)
			elif lname.contains("eye") and not lname.contains("brow") and not lname.contains("lash"):
				m.roughness = 0.1
				if m.albedo_texture == null:
					m.albedo_color = Color(0.18, 0.11, 0.07)
			elif lname.contains("hair") or lname.contains("short") or lname.contains("brow") or lname.contains("lash"):
				# Alpha blend with depth pre-pass. (Alpha scissor looks crisper on a real GPU.)
				m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_DEPTH_PRE_PASS
				m.cull_mode = BaseMaterial3D.CULL_DISABLED
				m.roughness = 0.6
			mi.set_surface_override_material(si, m)
	for b in skel.get_bone_count():
		_rest_global[b] = skel.get_bone_global_rest(b)
	gore = GoreComponent.new()
	gore.max_health = 290.0
	character.add_child(gore)


var _ready_extra := false


func _process(_delta: float) -> void:
	if not gore or not gore._ready_done:
		return
	if not _ready_extra:
		_ready_extra = true
		GoreRagdollBuilder.build(gore)
		if OS.get_environment("SECTION") != "":
			_apply_section(OS.get_environment("SECTION"))
		if OS.get_environment("XRAY") != "":
			var xr = preload("res://showcase/xray.gd").new()
			add_child(xr)
			xr.setup(skel)
			gore.show_bones = true
		for md in gore._mesh_data:
			if (md.mi as MeshInstance3D).name == "Body":
				body_md = md
		print("Regions: ", gore.get_regions())
	_animate_idle()
	_update_camera()
	_timeline()
	if still_frames.has(frame):
		_save_still.call_deferred(frame)
	frame += 1
	if frame > END_FRAME or (still_frames.size() > 0 and frame > still_frames[still_frames.size() - 1] + 2):
		get_tree().quit()


## X-ray cross-section view. mode: "full", "coronal" (front half cut away), "sagittal"
## (right half cut away, seen from the side) or "axial:<height>" (a 2.4 cm slice seen from above).
func _apply_section(mode: String) -> void:
	gore.show_bones = true
	if mode == "bones":
		# Solid, lit skeleton with the body hidden.
		for node in skel.find_children("*", "MeshInstance3D", true, false):
			var nm := String(node.name)
			if not nm.begins_with("Bone_"):
				(node as MeshInstance3D).visible = false
		for c in get_children():
			if c is WorldEnvironment:
				var e: Environment = (c as WorldEnvironment).environment
				e.background_color = Color(0.16, 0.17, 0.19)
				e.fog_enabled = false
		var mat := GoreBones.bone_material()
		mat.albedo_color = Color(0.86, 0.82, 0.72)
		mat.roughness = 0.75
		return
	GoreOrgans.build(gore, true)
	var shader := preload("res://showcase/xray_section.gdshader")
	var cut := 0
	var n := Vector3.RIGHT
	var d := 0.0
	if mode == "coronal":
		cut = 1
		n = Vector3(0, 0, 1)
		d = (skel.global_transform * skel.get_bone_global_rest(skel.find_bone("spine_03")).origin).z + 0.02
	elif mode == "sagittal":
		cut = 1
		n = Vector3(-1, 0, 0)   # keep the character's left half (+x)
		d = 0.0
	elif mode.begins_with("axial"):
		cut = 2
		n = Vector3.UP
		d = float(mode.split(":")[1])
	for node in skel.find_children("*", "MeshInstance3D", true, false):
		var mi := node as MeshInstance3D
		var nm := String(mi.name)
		var m := ShaderMaterial.new()
		m.shader = shader
		m.set_shader_parameter("cut_mode", cut)
		m.set_shader_parameter("cut_normal", n)
		m.set_shader_parameter("cut_d", d)
		if nm.begins_with("Bone_"):
			m.set_shader_parameter("tint", Color(0.92, 0.95, 1.0))
			m.set_shader_parameter("base", 0.13)
			m.set_shader_parameter("edge", 0.75)
		elif nm.begins_with("Organ_"):
			m.set_shader_parameter("tint", mi.get_meta("organ_color"))
			m.set_shader_parameter("base", 0.2)
			m.set_shader_parameter("edge", 0.7)
		elif nm == "Body":
			m.set_shader_parameter("tint", Color(0.45, 0.65, 1.0))
			m.set_shader_parameter("base", 0.02)
			m.set_shader_parameter("edge", 0.55)
		elif nm.to_lower().contains("eye") and not nm.to_lower().contains("brow") and not nm.to_lower().contains("lash"):
			m.set_shader_parameter("tint", Color(0.9, 0.95, 1.0))
			m.set_shader_parameter("base", 0.15)
		else:   # clothing, hair: faint
			m.set_shader_parameter("tint", Color(0.35, 0.45, 0.6))
			m.set_shader_parameter("base", 0.008)
			m.set_shader_parameter("edge", 0.18)
		mi.material_override = m
		mi.material_overlay = null
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	for c in get_children():
		if c is StaticBody3D:
			c.visible = false
			for k in c.get_children():
				if k is Node3D:
					(k as Node3D).visible = false
		if c is WorldEnvironment:
			var e: Environment = (c as WorldEnvironment).environment
			e.background_color = Color(0.0, 0.01, 0.03)
			e.fog_enabled = false
			e.tonemap_mode = Environment.TONE_MAPPER_LINEAR


func _save_still(f: int) -> void:
	await RenderingServer.frame_post_draw
	var dir := OS.get_environment("STILL_DIR") if OS.get_environment("STILL_DIR") != "" else "user://"
	get_viewport().get_texture().get_image().save_png(dir.path_join("showcase_%04d.png" % f))


# ------------------------------------------------------------------ idle animation

func _rot_world(bone_name: String, axis: Vector3, angle: float) -> void:
	var b := skel.find_bone(bone_name)
	if b < 0:
		return
	var p := skel.get_bone_parent(b)
	var pg: Basis = (_rest_global[p] as Transform3D).basis if p >= 0 else Basis.IDENTITY
	var bg: Basis = (_rest_global[b] as Transform3D).basis
	var local := pg.inverse() * Basis(axis.normalized(), angle) * bg
	skel.set_bone_pose_rotation(b, local.get_rotation_quaternion())


func _animate_idle() -> void:
	if gore.is_dead or OS.get_environment("SECTION") != "":
		return
	var t := frame / 30.0
	var breathe := sin(t * 1.6) * 0.02
	_rot_world("spine_02", Vector3.RIGHT, breathe)
	_rot_world("spine_03", Vector3.RIGHT, breathe * 0.8 + sin(t * 0.7) * 0.015)
	_rot_world("neck_01", Vector3.UP, sin(t * 0.45) * 0.12)
	_rot_world("upperarm_l", Vector3.BACK, -0.42 + sin(t * 0.9) * 0.05)
	_rot_world("upperarm_r", Vector3.BACK, 0.42 - sin(t * 0.9 + 0.6) * 0.05)
	_rot_world("lowerarm_l", Vector3.BACK, -0.12)
	_rot_world("lowerarm_r", Vector3.BACK, 0.12)


func _update_camera() -> void:
	if OS.get_environment("CAM") != "":
		var parts := OS.get_environment("CAM").split(";")
		var a := parts[0].split_floats(",")
		var b := parts[1].split_floats(",")
		cam.look_at_from_position(Vector3(a[0], a[1], a[2]), Vector3(b[0], b[1], b[2]))
		return
	if OS.get_environment("CLOSEUP") != "" and frame >= 318:
		var tgt: Vector3
		if frame < 340:
			# the stump at the left elbow
			tgt = skel.global_transform * skel.get_bone_global_pose(skel.find_bone("lowerarm_l")).origin
			cam.look_at_from_position(tgt + Vector3(0.14, -0.26, 0.2), tgt)
		else:
			# the severed forearm on the floor
			var pieces := find_children("SeveredPiece*", "RigidBody3D", true, false)
			if pieces.size() > 0:
				tgt = (pieces[pieces.size() - 1] as Node3D).global_position
				cam.look_at_from_position(tgt + Vector3(0.05, 0.3, 0.35), tgt)
		return
	var k0 = CAM_KEYS[0]
	var k1 = CAM_KEYS[CAM_KEYS.size() - 1]
	for i in CAM_KEYS.size() - 1:
		if frame >= CAM_KEYS[i][0] and frame <= CAM_KEYS[i + 1][0]:
			k0 = CAM_KEYS[i]
			k1 = CAM_KEYS[i + 1]
			break
	var span := maxf(float(k1[0] - k0[0]), 1.0)
	var u := smoothstep(0.0, 1.0, clampf((frame - k0[0]) / span, 0.0, 1.0))
	var pos: Vector3 = (k0[1] as Vector3).lerp(k1[1], u)
	var tgt: Vector3 = (k0[2] as Vector3).lerp(k1[2], u)
	cam.look_at_from_position(pos, tgt)


# ------------------------------------------------------------------ hits

## Finds the body vertex nearest a probe point (rest space), skins it to its current world
## position, then fires a ray at it along the surface normal, like a weapon would.
func _hit(probe: Vector3, type: int, dmg: float, swing := Vector3.ZERO) -> void:
	# Nearest vertex over every gore mesh (body skin under clothes is removed by MakeHuman).
	var best := -1
	var bd := INF
	var bmd: Dictionary
	var bsurf: Dictionary
	for md in gore._mesh_data:
		for surf in md.surfaces:
			var verts: PackedVector3Array = surf.verts
			if (surf.bones as PackedInt32Array).size() < verts.size() * int(surf.wpv):
				continue
			for i in verts.size():
				var d := verts[i].distance_squared_to(probe)
				if d < bd:
					bd = d
					best = i
					bmd = md
					bsurf = surf
	var verts2: PackedVector3Array = bsurf.verts
	var bones: PackedInt32Array = bsurf.bones
	var weights: PackedFloat32Array = bsurf.weights
	var normals: PackedVector3Array = bsurf.normals
	var wpv: int = bsurf.wpv
	var mi: MeshInstance3D = bmd.mi
	var wpos := Vector3.ZERO
	var wn := Vector3.ZERO
	for k in wpv:
		var w := weights[best * wpv + k]
		if w <= 0.0:
			continue
		var bi := bones[best * wpv + k]
		var xf: Transform3D = mi.global_transform * skel.get_bone_global_pose(bmd.bind_bone[bi]) * bmd.binds[bi]
		wpos += (xf * verts2[best]) * w
		wn += (xf.basis * normals[best]) * w
	wn = wn.normalized()
	var q := PhysicsRayQueryParameters3D.create(wpos + wn * 0.6, wpos - wn * 0.15, gore.hitbox_layer)
	var hit := get_world_3d().direct_space_state.intersect_ray(q)
	if hit.is_empty():
		gore.apply_hit(wpos, wn, dmg, type, null, swing)
	else:
		gore.apply_hit(hit.position, hit.normal, dmg, type, hit.collider, swing)


func _timeline() -> void:
	if OS.get_environment("SECTION") != "":
		return
	match frame:
		45:
			_hit(Vector3(0.085, 1.30, 0.6), GoreComponent.WoundType.BULLET, 25.0)
		75:
			_hit(Vector3(-0.06, 1.07, 0.6), GoreComponent.WoundType.BULLET, 22.0)
		105:
			_hit(Vector3(0.04, 1.17, 0.6), GoreComponent.WoundType.SLASH, 30.0, Vector3(1.0, 0.45, 0.0))
		130:
			_hit(Vector3(0.07, 1.56, 0.5), GoreComponent.WoundType.BLUNT, 12.0)
		285:
			_hit(Vector3(0.36, 1.12, 0.5), GoreComponent.WoundType.SLASH, 22.0, Vector3(0.2, 1.0, 0.3))
		300:
			_hit(Vector3(0.39, 1.06, 0.5), GoreComponent.WoundType.SLASH, 30.0, Vector3(0.3, 1.0, 0.2))
		390:
			_hit(Vector3(-0.11, 0.62, 0.5), GoreComponent.WoundType.SLASH, 26.0, Vector3(1.0, -0.2, 0.0))
		405:
			_hit(Vector3(-0.03, 1.12, 0.6), GoreComponent.WoundType.BULLET, 20.0)
		455:
			_hit(Vector3(0.0, 1.63, 0.6), GoreComponent.WoundType.BULLET, 50.0)
