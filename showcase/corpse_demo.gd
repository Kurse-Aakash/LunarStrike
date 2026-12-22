## Bodies come apart after death: a target is shot dead, falls as a ragdoll, and rounds into the corpse
## take its limbs off (a forearm in one round, a thigh in two; GoreComponent.corpse_limb_damage).
##   godot --path . --rendering-driver opengl3 --rendering-method gl_compatibility --resolution 1280x720 \
##       --write-movie out/f.png --fixed-fps 30 res://showcase/corpse_demo.tscn
extends Node3D

var scene: Node
var g: GoreComponent
var cam: Camera3D
var caption: Label
var t := 0.0
var _events := []
var _look := Vector3.INF


func _ready() -> void:
	scene = (load("res://fps/fps_demo.tscn") as PackedScene).instantiate()
	scene.animate_targets = false
	add_child(scene)
	scene.player.killcam_enabled = false
	for l in scene.player.find_children("*", "CanvasLayer", true, false):
		(l as CanvasLayer).visible = false      # (the player's crosshair and panels)
	cam = Camera3D.new()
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
	_at(0.8, "Alive: a round to the chest", func(): _shot("spine_03", 60.0); _shot("head", 80.0))
	_at(1.0, "Dead: the body falls", func(): if not g.is_dead: g._die())
	_at(3.0, "A round into the corpse's forearm takes it off", func(): _shot("lowerarm_l", 55.0))
	_at(4.3, "Two into the thigh", func(): _shot("thigh_r", 55.0))
	_at(4.7, "Two into the thigh", func(): _shot("thigh_r", 55.0))
	_at(6.0, "And the other hand", func(): _shot("hand_r", 55.0))


func _at(time: float, text: String, f: Callable) -> void:
	_events.append([time, text, f])


func _shot(bone: String, dmg: float) -> void:
	var b := g.skeleton.find_bone(bone)
	var at: Vector3 = g._hitbox_bodies[b].global_position if g._hitbox_bodies.has(b) else g.skeleton.global_transform * g.skeleton.get_bone_global_pose(b).origin
	var from := cam.global_position
	var dir := (at - from).normalized()
	g.shoot(at - dir * 0.03, dir, dmg, g._hitbox_bodies.get(b), true)


func _process(delta: float) -> void:
	if g == null:
		if scene.targets.size() > 0 and scene.targets[0]._ready_done:
			g = scene.targets[0]
		else:
			return
	t += delta
	# follow the body (its pelvis, as drawn), easing so the camera doesn't jerk with the fall
	var pel := g.skeleton.global_transform * g._pose(g.skeleton.find_bone("pelvis")).origin
	_look = pel if _look == Vector3.INF else _look.lerp(pel, 1.0 - exp(-delta * 3.0))
	cam.current = true
	cam.global_position = Vector3(_look.x, 0.0, _look.z) + Vector3(1.6, 1.5, 1.2)
	cam.look_at(Vector3(_look.x, minf(_look.y, 0.9) * 0.6, _look.z))
	while not _events.is_empty() and t >= float(_events[0][0]):
		var e: Array = _events.pop_front()
		caption.text = e[1]
		(e[2] as Callable).call()
	if t > 8.0:
		get_tree().quit()
