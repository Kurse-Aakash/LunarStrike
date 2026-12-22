## Close-ups of bone blowout: rounds through the middle of a thigh (the femur) and an upper arm (the
## humerus), filmed from the exit side as the wound bursts open and lays the broken bone bare.
##   godot --path . --rendering-driver opengl3 --rendering-method gl_compatibility --resolution 1280x720 \
##       --write-movie out/f.png --fixed-fps 30 res://showcase/blowout_still.tscn
extends Node3D

var scene: Node
var g: GoreComponent
var cam: Camera3D
var caption: Label
var t := 0.0
var _events := []
var _view := Callable()


func _ready() -> void:
	seed(int(OS.get_environment("SEED")) if OS.get_environment("SEED") != "" else 3)
	scene = (load("res://fps/fps_demo.tscn") as PackedScene).instantiate()
	scene.animate_targets = false
	add_child(scene)
	for l in scene.player.find_children("*", "CanvasLayer", true, false):
		(l as CanvasLayer).visible = false
	cam = Camera3D.new()
	cam.fov = 38.0
	add_child(cam)
	var layer := CanvasLayer.new()
	layer.layer = 10
	add_child(layer)
	caption = Label.new()
	caption.position = Vector2(24, 660)
	caption.add_theme_font_size_override("font_size", 24)
	caption.add_theme_color_override("font_outline_color", Color(0, 0, 0))
	caption.add_theme_constant_override("outline_size", 6)
	layer.add_child(caption)
	_at(0.3, "Through the thigh: the exit, as the round breaks the femur", func():
		var at := _mid("thigh_l", "calf_l", 0.45)
		_view = func(): return [_mid("thigh_l", "calf_l", 0.45) + _b(Vector3(0.12, 0.06, -0.38)), _mid("thigh_l", "calf_l", 0.45) + _b(Vector3(0, 0, -0.05))]
		_shoot_at(at, _b(Vector3(0, 0, 1))))
	_at(3.0, "Through the upper arm: the humerus laid bare", func():
		var at := _mid("upperarm_r", "lowerarm_r", 0.5)
		_view = func(): return [_mid("upperarm_r", "lowerarm_r", 0.5) + _b(Vector3(-0.1, 0.05, -0.34)), _mid("upperarm_r", "lowerarm_r", 0.5) + _b(Vector3(0, 0, -0.03))]
		_shoot_at(at, _b(Vector3(0.1, 0, 1))))
	_at(6.0, "", func(): get_tree().quit())


func _at(time: float, text: String, fn: Callable) -> void:
	_events.append([time, text, fn])


func _bone(name: String) -> Vector3:
	return g.skeleton.global_transform * g._pose(g.skeleton.find_bone(name)).origin


func _mid(a: String, b: String, f: float) -> Vector3:
	return _bone(a).lerp(_bone(b), f)


func _b(v: Vector3) -> Vector3:
	return (g.get_parent() as Node3D).global_basis * v


func _shoot_at(at: Vector3, from_dir: Vector3) -> void:
	var from := at + from_dir.normalized()
	var q := PhysicsRayQueryParameters3D.create(from, at - from_dir.normalized() * 0.5, g.hitbox_layer)
	var hit := get_world_3d().direct_space_state.intersect_ray(q)
	if not hit.is_empty():
		var r := g.shoot(hit.position, -from_dir.normalized(), 55.0, hit.collider, false)
		print("shot: bones ", r.get("bones_broken"))


func _process(delta: float) -> void:
	if g == null:
		if scene.targets.size() > 0 and scene.targets[0]._ready_done:
			g = scene.targets[0]
			g.ragdoll_on_death = false
			g.max_health = 100000.0
			g.health = 100000.0
			if g.medical and g.medical.state_changed.is_connected(g._on_medical_state):
				g.medical.state_changed.disconnect(g._on_medical_state)
			_view = func(): return [_mid("thigh_l", "calf_l", 0.45) + _b(Vector3(0.12, 0.06, -0.38)), _mid("thigh_l", "calf_l", 0.45) + _b(Vector3(0, 0, -0.05))]
		return
	t += delta
	while not _events.is_empty() and t >= float(_events[0][0]):
		var e: Array = _events.pop_front()
		caption.text = e[1]
		(e[2] as Callable).call()
	var v: Array = _view.call()
	cam.current = true
	cam.global_transform = Transform3D(Basis(), v[0] as Vector3).looking_at(v[1] as Vector3)
