## Close-ups of voxel wound cavities: rounds through the chest, a thigh (striking the femur) and a
## forearm of a standing target, seen from the entry side and the exit side.
##   godot --path . --rendering-driver opengl3 --rendering-method gl_compatibility --resolution 1280x720 \
##       --write-movie out/f.png --fixed-fps 30 --quit-after 200 res://showcase/cavity_still.tscn
extends Node3D

var scene: Node
var g: GoreComponent
var cam: Camera3D
var t := 0
var shots := []
## [frame, bone, from side (target's local), distance]
var views := []


func _ready() -> void:
	seed(int(OS.get_environment("SEED")) if OS.get_environment("SEED") != "" else 5)
	scene = (load("res://fps/fps_demo.tscn") as PackedScene).instantiate()
	scene.animate_targets = false
	add_child(scene)
	for l in scene.player.find_children("*", "CanvasLayer", true, false):
		(l as CanvasLayer).visible = false
	cam = Camera3D.new()
	cam.fov = 35.0
	add_child(cam)


func _bone_w(name: String) -> Vector3:
	return g.skeleton.global_transform * g._pose(g.skeleton.find_bone(name)).origin


## A round from `from_local` (in the target's frame, metres from the bone) at the bone.
func _shoot(bone: String, from_local: Vector3) -> Dictionary:
	var at := _bone_w(bone)
	var basis := (g.get_parent() as Node3D).global_basis
	var from := at + basis * from_local
	var q := PhysicsRayQueryParameters3D.create(from, at + (at - from).normalized() * 0.5, g.hitbox_layer)
	var hit := get_world_3d().direct_space_state.intersect_ray(q)
	if hit.is_empty():
		return {}
	return g.shoot(hit.position, (at - from).normalized(), 55.0, hit.collider, false)


func _physics_process(_d: float) -> void:
	if g == null:
		if scene.targets.size() > 0 and scene.targets[0]._ready_done:
			g = scene.targets[0]
			g.ragdoll_on_death = false
			g.max_health = 100000.0
			g.health = 100000.0
			if g.medical and g.medical.state_changed.is_connected(g._on_medical_state):
				g.medical.state_changed.disconnect(g._on_medical_state)   # (stays standing for the close-ups)
		return
	t += 1
	if t == 20:
		var r1 := _shoot("spine_03", Vector3(0.05, 0.02, 1.0))
		var r2 := _shoot("thigh_l", Vector3(0.0, 0.0, 1.0))
		var r3 := _shoot("lowerarm_r", Vector3(-1.0, 0.0, 0.2))
		print("shots: ", [r1.get("bones_broken"), r2.get("bones_broken"), r3.get("bones_broken")], " cavities ", GoreCavity.of(g).count(), " last carve ", GoreCavity.of(g).last_ms, " ms")


func _process(_d: float) -> void:
	if g == null:
		return
	cam.current = true
	var basis := (g.get_parent() as Node3D).global_basis
	var v := [["spine_03", Vector3(0.06, 0.03, 0.32)], ["spine_03", Vector3(-0.05, 0.03, -0.36)], ["thigh_l", Vector3(0.05, 0.0, 0.32)],
			["thigh_l", Vector3(0.05, 0.03, -0.32)], ["lowerarm_r", Vector3(-0.25, 0.04, 0.08)], ["lowerarm_r", Vector3(0.25, 0.04, 0.0)]]
	var i := clampi((t - 30) / 25, 0, v.size() - 1)
	var at := _bone_w(v[i][0])
	cam.global_position = at + basis * (v[i][1] as Vector3)
	cam.look_at(at)
	if t > 30 + 25 * v.size():
		get_tree().quit()
