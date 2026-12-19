## Animation transitions up close: a character patrols between two points (speeding up, braking,
## turning on the spot, idling), then a leg wound brings on a limp mid-stride.
##   godot --path . --rendering-driver opengl3 --rendering-method gl_compatibility \
##       --write-movie out/f.png --fixed-fps 30 res://showcase/transitions_demo.tscn
extends Node3D

var frame := 0
var g: GoreComponent
var cam: Camera3D
var anim: CharacterAnimator


func _ready() -> void:
	var model: Node3D = (load("res://makehuman_male.glb") as PackedScene).instantiate()
	var holder := Node3D.new()
	holder.name = "Walker"
	add_child(holder)
	holder.add_child(model)
	g = GoreComponent.new()
	holder.add_child(g)
	var ground := MeshInstance3D.new()
	var pm := PlaneMesh.new()
	pm.size = Vector2(30, 30)
	ground.mesh = pm
	var gm := StandardMaterial3D.new()
	gm.albedo_color = Color(0.55, 0.56, 0.52)
	ground.material_override = gm
	add_child(ground)
	for x in [-2.5, 2.5]:
		var mk := MeshInstance3D.new()
		var cm := CylinderMesh.new()
		cm.top_radius = 0.06
		cm.bottom_radius = 0.06
		cm.height = 0.02
		mk.mesh = cm
		mk.position = Vector3(x, 0.01, 0)
		add_child(mk)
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
	cam.look_at_from_position(Vector3(0.0, 1.3, 3.6), Vector3(0, 0.85, 0))
	cam.fov = 50


func _process(_d: float) -> void:
	if g._ready_done and anim == null:
		g.medical.state_changed.disconnect(g._on_medical_state)
		g.medical.pain_unconscious_chance = 0.0
		anim = CharacterAnimator.new()
		var pts: Array[Vector3] = [Vector3(-2.5, 0, 0), Vector3(2.5, 0, 0)]
		anim.patrol = pts
		g.get_parent().add_child(anim)
	var hx := (g.get_parent() as Node3D).global_position.x
	cam.global_position.x = lerpf(cam.global_position.x, hx * 0.6, 0.05)
	cam.look_at(Vector3(cam.global_position.x * 0.9, 0.85, 0))
	if frame == 330:
		g.medical.add_wound("left_leg", "velocity", 0.6, 0.5)
	frame += 1
	if frame > 540:
		get_tree().quit()
