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
var _bench_on := false
var _rows := []            # FPBENCH: the hands and the rifle in the camera's frame, each frame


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
	_at(11.0, "Aiming: the rifle tight in the shoulder, the helmet's reticle (the optic feeds it)", func(): _yaw_rate = 0.0; _pitch_to = -2.0; Input.action_press("fps_aim"))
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
	if OS.get_environment("FPBENCH") != "" and not _bench_on and p.body_anim.weapon:
		_bench_on = true
		var sk := p.body_gore.skeleton
		sk.skeleton_updated.connect(func():
			var inv := p.camera.global_transform.affine_inverse()
			var row := [t, caption.text]
			for b in ["hand_r", "hand_l"]:
				row.append(inv * (sk.global_transform * sk.get_bone_global_pose(sk.find_bone(b)).origin))
			row.append(inv * p.body_anim.weapon.rifle.global_position)
			_rows.append(row))
	var pitch := rad_to_deg(p._pitch)
	var step := clampf(_pitch_to - pitch, -90.0 * delta, 90.0 * delta)
	p.look(Vector2(deg_to_rad(_yaw_rate * delta), -deg_to_rad(step)))
	if _firing and int(t * 30) % 4 == 0:
		p.fire()
	if t > 17.0:
		if OS.get_environment("FPBENCH") != "":
			# shake: frame-to-frame change in velocity (second difference), in mm, per part of the film
			var by := {}
			for i in range(2, _rows.size()):
				var cap: String = _rows[i][1]
				if not by.has(cap):
					by[cap] = [[], [], []]
				for k in 3:
					var a: Vector3 = _rows[i][k + 2]
					var b: Vector3 = _rows[i - 1][k + 2]
					var c: Vector3 = _rows[i - 2][k + 2]
					by[cap][k].append((a - 2.0 * b + c).length() * 1000.0)
			for cap in by:
				var line := "%-55s" % cap.left(55)
				for k in 3:
					var v: Array = by[cap][k]
					v.sort()
					line += "  %s p50 %5.1f p95 %5.1f" % [["hand_r", "hand_l", "rifle"][k], v[v.size() / 2], v[int(v.size() * 0.95)]]
				print(line)
		get_tree().quit()
