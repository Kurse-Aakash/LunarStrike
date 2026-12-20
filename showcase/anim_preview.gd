## Every CMU clip in the animation library, played on the MakeHuman character in a grid.
##   STILLS=20 STILL_DIR=/tmp godot --path . --rendering-driver opengl3 --rendering-method gl_compatibility \
##       res://showcase/anim_preview.tscn          (CLIPS=walk,run to pick some; --write-movie for video;
##       LIB=res://other_library.res to compare a different build of the library; CLOSE or TOP for
##       a close view from the front or from above and behind)
extends Node3D

const COLS := 6
var frame := 0
var still_frames: PackedInt32Array = []
var cam: Camera3D
var flinches := []


func _ready() -> void:
	for s in OS.get_environment("STILLS").split(",", false):
		still_frames.append(int(s))
	var lib: AnimationLibrary = load(OS.get_environment("LIB") if OS.get_environment("LIB") != "" else "res://anim/cmu_library.res")
	var names: Array = Array(lib.get_animation_list())
	if OS.get_environment("CLIPS") != "":
		names = Array(OS.get_environment("CLIPS").split(","))
	var scene: PackedScene = load("res://makehuman_male.glb")
	for i in names.size():
		var m: Node3D = scene.instantiate()
		add_child(m)
		var col := i % COLS
		var row := i / COLS
		var cols := mini(COLS, names.size())
		m.position = Vector3((col - (cols - 1) * 0.5) * 1.6, 0, -row * 2.2)
		if OS.get_environment("SIDE") != "":
			m.rotation_degrees.y = 90
		var ap := AnimationPlayer.new()
		m.add_child(ap)
		ap.add_animation_library("cmu", lib)
		ap.play("cmu/" + names[i])
		if OS.get_environment("STUMBLE") != "":
			var fl := HitFlinch.new()
			m.find_children("*", "Skeleton3D", true, false)[0].add_child(fl)
			flinches.append(fl)
		var l := Label3D.new()
		l.text = names[i]
		l.font_size = 48
		l.pixel_size = 0.004
		l.position = Vector3(0, 2.05, 0)
		l.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		m.add_child(l)
	var ground := MeshInstance3D.new()
	var pm := PlaneMesh.new()
	pm.size = Vector2(40, 40)
	ground.mesh = pm
	var gm := StandardMaterial3D.new()
	gm.albedo_color = Color(0.55, 0.56, 0.52)
	ground.material_override = gm
	add_child(ground)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-50, 30, 0)
	sun.shadow_enabled = true
	add_child(sun)
	var env := WorldEnvironment.new()
	var e := Environment.new()
	e.background_mode = Environment.BG_COLOR
	e.background_color = Color(0.55, 0.62, 0.7)
	e.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	e.ambient_light_color = Color(0.6, 0.6, 0.65)
	e.ambient_light_energy = 0.6
	env.environment = e
	add_child(env)
	cam = Camera3D.new()
	add_child(cam)
	var rows := (names.size() + COLS - 1) / COLS
	if OS.get_environment("TOP") != "":
		# from above and behind: the legs' spread
		cam.look_at_from_position(Vector3(0, 4.2, -3.2), Vector3(0, 0.0, -0.4))
	elif OS.get_environment("CLOSE") != "":
		cam.look_at_from_position(Vector3(0, 1.3, 5.5), Vector3(0, 0.9, 0))
	else:
		cam.look_at_from_position(Vector3(0, 3.2, 6.5 + rows * 0.8), Vector3(0, 0.6, -rows * 1.0))
	cam.fov = 50


func _process(_d: float) -> void:
	if frame == int(OS.get_environment("STUMBLE")) and OS.get_environment("STUMBLE") != "":
		# (The first character stumbles; the others carry on, for comparison.)
		if not flinches.is_empty():
			flinches[0].stumble("l", 1.0)
	if still_frames.has(frame):
		_save.call_deferred(frame)
	frame += 1
	if still_frames.size() > 0 and frame > still_frames[still_frames.size() - 1] + 2:
		get_tree().quit()


func _save(f: int) -> void:
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(OS.get_environment("STILL_DIR").path_join("anim_%04d.png" % f))
