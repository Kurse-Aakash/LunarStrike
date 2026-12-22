## Voxel wound cavities on film: rounds tear real holes through a standing target (the chest, seen from
## the entry side and then the exit side, and a thigh), then a burst into the fallen body opens it up.
##   godot --path . --rendering-driver opengl3 --rendering-method gl_compatibility --resolution 1280x720 \
##       --write-movie out/f.png --fixed-fps 30 res://showcase/cavity_demo.tscn
extends Node3D

var scene: Node
var g: GoreComponent
var cam: Camera3D
var caption: Label
var t := 0.0
var _events := []
var _view := Callable()
var _look := Vector3.INF


func _ready() -> void:
	seed(11)
	scene = (load("res://fps/fps_demo.tscn") as PackedScene).instantiate()
	scene.animate_targets = false
	add_child(scene)
	for l in scene.player.find_children("*", "CanvasLayer", true, false):
		(l as CanvasLayer).visible = false
	cam = Camera3D.new()
	cam.fov = 45.0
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
	var f := func(): return (g.get_parent() as Node3D).global_basis.z
	_at(0.5, "A round through the chest: the entry", func():
		_view = func(): return [_bone("spine_03") + _b(Vector3(0.12, 0.05, 0.45)), _bone("spine_03")]
		_shoot("spine_03", f.call()))
	_at(2.6, "...and the exit, 2.5 times wider, torn open", func():
		_view = func(): return [_bone("spine_03") + _b(Vector3(-0.15, 0.08, -0.5)), _bone("spine_03")])
	_at(4.6, "Through the thigh, striking the femur", func():
		_view = func(): return [_bone("calf_l") + _b(Vector3(0.25, 0.25, -0.45)), _bone("thigh_l").lerp(_bone("calf_l"), 0.5)]
		_shoot_at(_bone("thigh_l").lerp(_bone("calf_l"), 0.45), f.call()))
	_at(7.0, "Dead: the body falls", func():
		if g.medical and not g.medical.state_changed.is_connected(g._on_medical_state):
			g.medical.state_changed.connect(g._on_medical_state)
		g.ragdoll_on_death = true
		g._die()
		_view = func(): return [_pelvis() + Vector3(0.9, 1.1, 0.6), _pelvis()])
	_at(9.0, "A tight burst into the corpse: the channels merge into one torn crater", func():
		_aim = _bone("spine_03").lerp(_bone("spine_02"), 0.5)
		_view = func(): return [_aim + Vector3(0.25, 0.55, 0.2), _aim])
	for k in 7:
		_at(9.4 + k * 0.2, "A tight burst into the corpse: the channels merge into one torn crater", func():
			var c := cam.global_position
			var at := _aim + Vector3(randf_range(-0.018, 0.018), 0, randf_range(-0.018, 0.018))
			_shoot_at(at, (c - at).normalized()))
	_at(14.0, "", func(): get_tree().quit())


func _at(time: float, text: String, fn: Callable) -> void:
	_events.append([time, text, fn])


func _bone(name: String) -> Vector3:
	return g.skeleton.global_transform * g._pose(g.skeleton.find_bone(name)).origin


## From the far side of the body, level with the floor: the exits face the camera.
var _side := Vector3.RIGHT
var _aim := Vector3.ZERO
func _away() -> Vector3:
	return (-_side + Vector3(0, 0.6, 0)).normalized()


func _pelvis() -> Vector3:
	return _bone("pelvis")


func _b(v: Vector3) -> Vector3:
	return (g.get_parent() as Node3D).global_basis * v


func _shoot(bone: String, from_dir: Vector3) -> void:
	_shoot_at(_bone(bone), from_dir)


func _shoot_at(at: Vector3, from_dir: Vector3) -> void:
	var from := at + from_dir.normalized()
	var q := PhysicsRayQueryParameters3D.create(from, at - from_dir.normalized() * 0.5, g.hitbox_layer)
	var hit := get_world_3d().direct_space_state.intersect_ray(q)
	if not hit.is_empty():
		g.shoot(hit.position, -from_dir.normalized(), 55.0, hit.collider, false)


func _process(delta: float) -> void:
	if g == null:
		if scene.targets.size() > 0 and scene.targets[0]._ready_done:
			g = scene.targets[0]
			g.ragdoll_on_death = false
			g.max_health = 100000.0
			g.health = 100000.0
			if g.medical and g.medical.state_changed.is_connected(g._on_medical_state):
				g.medical.state_changed.disconnect(g._on_medical_state)
			_view = func(): return [_bone("spine_03") + _b(Vector3(0.6, 0.2, 1.4)), _bone("spine_03")]
		return
	t += delta
	while not _events.is_empty() and t >= float(_events[0][0]):
		var e: Array = _events.pop_front()
		caption.text = e[1]
		(e[2] as Callable).call()
	var v: Array = _view.call()
	var want := Transform3D(Basis(), v[0] as Vector3).looking_at(v[1] as Vector3)
	cam.current = true
	cam.global_transform = want if _look == Vector3.INF else cam.global_transform.interpolate_with(want, 1.0 - exp(-delta * 5.0))
	_look = v[1]
