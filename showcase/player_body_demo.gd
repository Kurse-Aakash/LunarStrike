## The player's physical body, filmed: your own view (the body isn't drawn), then a camera beside
## the player watching the body follow the controller (walk, strafe, crouch, jump, aim), a round
## through the thigh (the femur breaks: a limp), one through the heart (cardiac arrest: the ragdoll),
## and the view from the head once down.
##   godot --path . --rendering-driver opengl3 --rendering-method gl_compatibility --resolution 1280x720 \
##       --write-movie out/f.png --fixed-fps 30 res://showcase/player_body_demo.tscn
extends Node3D

var scene: Node
var p: FPSPlayer
var cam: Camera3D
var caption: Label
var t := 0.0
var _events := []
var _tracers := []


func _ready() -> void:
	scene = (load("res://fps/fps_demo.tscn") as PackedScene).instantiate()
	scene.animate_targets = false
	add_child(scene)
	p = scene.player
	cam = Camera3D.new()
	cam.fov = 50
	cam.cull_mask &= ~p.view_model_render_layer     # outside, the body's own rifle is the one to see
	add_child(cam)
	var layer := CanvasLayer.new()
	add_child(layer)
	caption = Label.new()
	caption.position = Vector2(24, 660)
	caption.add_theme_font_size_override("font_size", 24)
	caption.add_theme_color_override("font_outline_color", Color(0, 0, 0))
	caption.add_theme_constant_override("outline_size", 6)
	layer.add_child(caption)
	_at(0.0, "Your own view: your body isn't drawn for your camera", func(): pass)
	_at(2.5, "Seen from outside: the body follows the controller", func(): cam.current = true; _player_hud(false); Input.action_press("fps_forward"))
	_at(5.0, "Strafing: the hips turn toward the move", func(): Input.action_release("fps_forward"); Input.action_press("fps_right"))
	_at(6.6, "Crouching", func(): Input.action_release("fps_right"); Input.action_press("fps_crouch"); Input.action_press("fps_back"))
	_at(8.4, "Jumping: falling and landing with the controller", func(): Input.action_release("fps_crouch"); Input.action_release("fps_back"))
	_at(9.0, "Jumping: falling and landing with the controller", func(): p.velocity.y = p.jump_velocity)
	_at(10.6, "Aiming: the body's rifle follows your view", func(): Input.action_press("fps_aim"))
	_at(12.4, "Shot through the left thigh: the femur breaks, a limp", func(): Input.action_release("fps_aim"); _shoot("femur"))
	_at(13.4, "Shot through the left thigh: the femur breaks, a limp", func(): Input.action_press("fps_forward"))
	_at(15.6, "Shot through the heart: cardiac arrest, the ragdoll takes over", func(): Input.action_release("fps_forward"); _shoot("heart"))
	_at(18.6, "Down: your camera is on your head (shown without the blackout)", func(): p.camera.current = true)
	cam.current = false


## The player's screen overlays (crosshair, hurt vignette, medical HUD) belong to their own view.
func _player_hud(on: bool) -> void:
	for c in p.get_children():
		if c is CanvasLayer:
			(c as CanvasLayer).visible = on


func _at(time: float, text: String, f: Callable) -> void:
	_events.append([time, text, f])


## A round at the player from 7 m off to the side (thigh) or in front (heart), with a tracer.
func _shoot(what: String) -> void:
	var at := Vector3.ZERO
	if what == "femur":
		for vol in GoreVolumes.build(p.body_gore):
			if vol.name == "left femur":
				at = (vol.node as Node3D).global_transform.origin
	else:
		for mi in GoreInternals.organ_nodes(p.body_gore):
			if mi.get_meta("organ") == "heart":
				at = mi.global_transform * mi.mesh.get_aabb().get_center()
	var from := at + (-p.global_basis.x * 7.0 if what == "femur" else -p.global_basis.z * 7.0 + p.global_basis.x * 1.5)
	var r := p.shot_by(from, at - from, 60.0)
	print("%s: %s  organs %s  bones %s  |  %s" % [what, r.get("part", "missed"), r.get("organs", []), r.get("bones_broken", []), p.medical.summary()])
	var line := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(0.008, 0.008, from.distance_to(at) + 0.6)
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.albedo_color = Color(1.0, 0.85, 0.5)
	bm.material = m
	line.mesh = bm
	add_child(line)
	line.global_transform = Transform3D(Basis.looking_at((at - from).normalized()), (from + at) * 0.5)
	get_tree().create_timer(0.12).timeout.connect(line.queue_free)


func _process(delta: float) -> void:
	if p == null or p.body_anim == null:
		return
	p.medical.pain_unconscious_chance = 0.0     # (for the film: the thigh wound alone doesn't knock him out)
	for e in _events:
		if e[0] <= t and e[0] > t - delta - 1e-6:
			caption.text = e[1]
			(e[2] as Callable).call()
	t += delta
	# beside the player, a little ahead, looking at the body
	var sk := p.body_gore.skeleton
	var hips := sk.global_transform * sk.get_bone_global_pose(sk.find_bone("pelvis")).origin
	if p._down:
		for n in sk.find_children("*", "PhysicalBone3D", true, false):
			if (n as PhysicalBone3D).bone_name == "pelvis":
				hips = (n as Node3D).global_position
	var want := hips + p.global_basis * Vector3(2.6, 0.5, -2.4)
	cam.global_position = cam.global_position.lerp(want, 1.0 - exp(-delta * 4.0)) if t > 2.6 else want
	cam.look_at(hips + Vector3.UP * 0.25, Vector3.UP)
	if t > 21.0:
		get_tree().quit()
