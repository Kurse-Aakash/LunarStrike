## Shooting range for the FPS controller: a floor, some cover and three MakeHuman targets with
## GoreComponent and ragdolls, and two medical supply crates. R reloads the range.
extends Node3D

const TARGET_GLB := "res://makehuman_male.glb"
const TARGET_DISTANCES := [15.0, 25.0, 40.0]

## Animate the targets with motion capture (idle, a patrol, an alert stance).
@export var animate_targets := true

var player: FPSPlayer
var targets: Array[GoreComponent] = []


func _ready() -> void:
	_build_world()
	player = FPSPlayer.new()
	player.name = "Player"
	add_child(player)
	player.global_position = Vector3(0, 0.05, 0)
	for i in TARGET_DISTANCES.size():
		var x := (i - 1) * 3.0
		targets.append(_spawn_target(Vector3(x, 0, -float(TARGET_DISTANCES[i]))))
	# Supply crates: walk up, look at one and press F.
	for spec in [[Vector3(2.0, 0, -3.0), {"field_dressing": 10, "packing_bandage": 6, "elastic_bandage": 6, "quikclot": 4, "tourniquet": 2}],
			[Vector3(-2.0, 0, -3.0), {"morphine": 4, "epinephrine": 4, "adenosine": 2, "splint": 3, "blood_500": 4, "plasma_500": 2, "personal_aid_kit": 2}]]:
		var crate := GorePickup.new()
		crate.items = spec[1]
		add_child(crate)
		crate.global_position = spec[0]

func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and event.physical_keycode == KEY_R:
		get_tree().reload_current_scene()


func _build_world() -> void:
	var ground := StaticBody3D.new()
	var gs := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(80, 0.2, 120)
	gs.shape = box
	gs.position = Vector3(0, -0.1, -40)
	ground.add_child(gs)
	var gm := MeshInstance3D.new()
	var pm := PlaneMesh.new()
	pm.size = Vector2(80, 120)
	var gmat := StandardMaterial3D.new()
	gmat.albedo_color = Color(0.36, 0.37, 0.33)
	gmat.roughness = 0.95
	pm.material = gmat
	gm.mesh = pm
	gm.position = Vector3(0, 0, -40)
	ground.add_child(gm)
	add_child(ground)
	# Cover: crates and a low wall.
	var cmat := StandardMaterial3D.new()
	cmat.albedo_color = Color(0.45, 0.36, 0.25)
	for spec in [[Vector3(-4, 0.5, -8), Vector3(1, 1, 1)], [Vector3(4.5, 0.6, -11), Vector3(1.2, 1.2, 1.2)],
			[Vector3(0, 0.45, -20), Vector3(6, 0.9, 0.4)], [Vector3(-6, 1.0, -30), Vector3(2, 2, 2)], [Vector3(0, 2.5, -55), Vector3(30, 5, 1)]]:
		var b := StaticBody3D.new()
		var s := CollisionShape3D.new()
		var bs := BoxShape3D.new()
		bs.size = spec[1]
		s.shape = bs
		b.add_child(s)
		var m := MeshInstance3D.new()
		var bm := BoxMesh.new()
		bm.size = spec[1]
		bm.material = cmat
		m.mesh = bm
		b.add_child(m)
		add_child(b)
		b.position = spec[0]
	var sun := DirectionalLight3D.new()
	sun.shadow_enabled = true
	sun.light_energy = 1.2
	add_child(sun)
	sun.rotation_degrees = Vector3(-50, 30, 0)
	var env := WorldEnvironment.new()
	var e := Environment.new()
	e.background_mode = Environment.BG_COLOR
	e.background_color = Color(0.55, 0.62, 0.72)
	e.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	e.ambient_light_color = Color(0.55, 0.57, 0.62)
	e.ambient_light_energy = 0.7
	e.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.environment = e
	add_child(env)


## A MakeHuman character with GoreComponent (ragdoll built once it's set up), facing the player.
func _spawn_target(pos: Vector3) -> GoreComponent:
	# The imported scene (instancing is fast; parsing the .glb at runtime is not).
	var model: Node3D = (load(TARGET_GLB) as PackedScene).instantiate()
	var holder := Node3D.new()
	holder.name = "Target"
	add_child(holder)
	holder.add_child(model)
	holder.global_position = pos
	var gore := GoreComponent.new()
	gore.max_health = 150.0
	holder.add_child(gore)
	_build_ragdoll_when_ready.call_deferred(gore)
	return gore


func _build_ragdoll_when_ready(gore: GoreComponent) -> void:
	while not gore._ready_done:
		await get_tree().process_frame
	GoreRagdollBuilder.build(gore)
	if animate_targets:
		var anim := CharacterAnimator.new()
		anim.name = "CharacterAnimator"
		var i := targets.find(gore)
		var pos := (gore.get_parent() as Node3D).global_position
		match i:
			1:
				anim.patrol = [pos + Vector3(3.5, 0, 0), pos + Vector3(8.0, 0, 0)]   # out to the right of the low wall
			2:
				anim.stance = "alert_look"
		gore.get_parent().add_child(anim)
