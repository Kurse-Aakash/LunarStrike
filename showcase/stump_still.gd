## Close-ups of torn stumps: a forearm and a thigh cut off a standing target, then the severed pieces.
##   godot --path . --rendering-driver opengl3 --rendering-method gl_compatibility --resolution 1280x720 \
##       --write-movie out/f.png --fixed-fps 30 res://showcase/stump_still.tscn
extends Node3D

var scene: Node
var g: GoreComponent
var cam: Camera3D
var t := 0
var _cut := false


func _ready() -> void:
	seed(int(OS.get_environment("SEED")) if OS.get_environment("SEED") != "" else 3)
	scene = (load("res://fps/fps_demo.tscn") as PackedScene).instantiate()
	scene.animate_targets = false
	add_child(scene)
	for l in scene.player.find_children("*", "CanvasLayer", true, false):
		(l as CanvasLayer).visible = false
	cam = Camera3D.new()
	cam.fov = 40.0
	add_child(cam)


func _bone_w(name: String) -> Vector3:
	return g.skeleton.global_transform * g._pose(g.skeleton.find_bone(name)).origin


func _process(_delta: float) -> void:
	if g == null:
		if scene.targets.size() > 0 and scene.targets[0]._ready_done:
			g = scene.targets[0]
			g.ragdoll_on_death = false
		else:
			return
	t += 1
	if t == (int(OS.get_environment("CUT_AT")) if OS.get_environment("CUT_AT") != "" else 5) and not _cut:
		_cut = true
		g.sever_region(&"arm_lower_l", Vector3.ZERO)
		g.sever_region(&"leg_lower_r", Vector3.ZERO)
	cam.current = true
	var fwd: Vector3 = (g.get_parent() as Node3D).global_basis.z
	var side: Vector3 = (g.get_parent() as Node3D).global_basis.x
	if t < 40:
		var e := _bone_w("lowerarm_l")
		cam.global_position = e + Vector3(0.0, -0.22, 0.0) + (fwd * 0.12 + side * 0.12)
		cam.look_at(e)
	elif t < 70:
		var k := _bone_w("calf_r")
		cam.global_position = k + Vector3(0.0, -0.25, 0.0) + fwd * 0.3 + side * -0.1
		cam.look_at(k)
	elif t < 100:
		for pc in get_tree().root.find_children("SeveredPiece", "RigidBody3D", true, false):
			cam.global_position = (pc as Node3D).global_position + Vector3(0.35, 0.35, 0.35)
			cam.look_at((pc as Node3D).global_position)
			break
	else:
		get_tree().quit()
