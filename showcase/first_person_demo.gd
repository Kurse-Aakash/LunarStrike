## First person with your own body: what you see looking ahead, down at yourself standing, walking and
## crouching, aiming down the body's own sights, and firing.
##   godot --path . --rendering-driver opengl3 --rendering-method gl_compatibility --resolution 1280x720 \
##       --write-movie out/f.png --fixed-fps 30 res://showcase/first_person_demo.tscn
extends Node3D

var scene: Node
var p: FPSPlayer
var caption: Label
var t := 0.0
var _events := []
var _pitch_to := 0.0       # degrees; the view eases toward it
var _yaw_rate := 0.0       # degrees per second
var _firing := false


func _ready() -> void:
	scene = (load("res://fps/fps_demo.tscn") as PackedScene).instantiate()
	scene.animate_targets = false
	add_child(scene)
	p = scene.player
	p.killcam_enabled = false
	var layer := CanvasLayer.new()
	layer.layer = 10
	add_child(layer)
	caption = Label.new()
	caption.position = Vector2(24, 660)
	caption.add_theme_font_size_override("font_size", 24)
	caption.add_theme_color_override("font_outline_color", Color(0, 0, 0))
	caption.add_theme_constant_override("outline_size", 6)
	layer.add_child(caption)
	_at(0.0, "Looking ahead: the body's own rifle, in the shoulder", func(): _pitch_to = -4.0)
	_at(2.5, "Looking down at yourself", func(): _pitch_to = -80.0)
	_at(5.0, "Walking, looking down", func(): Input.action_press("fps_forward"))
	_at(7.5, "Crouching", func(): Input.action_release("fps_forward"); Input.action_press("fps_crouch"))
	_at(9.5, "Turning", func(): Input.action_release("fps_crouch"); _pitch_to = -35.0; _yaw_rate = 60.0)
	_at(11.0, "Aiming down the body's own sights", func(): _yaw_rate = 0.0; _pitch_to = -2.0; Input.action_press("fps_aim"))
	_at(13.0, "Firing", func(): _firing = true)
	_at(15.0, "Back to the hip", func(): _firing = false; Input.action_release("fps_aim"))


func _at(time: float, text: String, f: Callable) -> void:
	_events.append([time, text, f])


func _process(delta: float) -> void:
	if p == null or p.body_anim == null:
		return
	for e in _events:
		if e[0] <= t and e[0] > t - delta - 1e-6:
			caption.text = e[1]
			(e[2] as Callable).call()
	t += delta
	var pitch := rad_to_deg(p._pitch)
	var step := clampf(_pitch_to - pitch, -90.0 * delta, 90.0 * delta)
	p.look(Vector2(deg_to_rad(_yaw_rate * delta), -deg_to_rad(step)))
	if _firing and int(t * 30) % 4 == 0:
		p.fire()
	if t > 17.0:
		get_tree().quit()
