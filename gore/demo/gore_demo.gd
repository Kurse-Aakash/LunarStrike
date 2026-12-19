## Demo: a mannequin to shoot at. Open gore_demo.tscn and press F6.
##   Left click = bullet, right click = slash (drag the mouse while clicking to angle the cut),
##   middle click = blunt, 1-9 = sever a region, R = reset.
extends Node3D

const ShooterScript := preload("../gore_test_shooter.gd")


func _ready() -> void:
	var ground := StaticBody3D.new()
	var gs := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(20, 0.2, 20)
	gs.shape = box
	gs.position = Vector3(0, -0.1, 0)
	ground.add_child(gs)
	var gm := MeshInstance3D.new()
	var pm := PlaneMesh.new()
	pm.size = Vector2(20, 20)
	var gmat := StandardMaterial3D.new()
	gmat.albedo_color = Color(0.55, 0.55, 0.57)
	pm.material = gmat
	gm.mesh = pm
	ground.add_child(gm)
	add_child(ground)

	var light := DirectionalLight3D.new()
	light.shadow_enabled = true
	add_child(light)
	light.rotation_degrees = Vector3(-50, 30, 0)
	var env := WorldEnvironment.new()
	env.environment = Environment.new()
	env.environment.background_mode = Environment.BG_COLOR
	env.environment.background_color = Color(0.18, 0.2, 0.23)
	env.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.environment.ambient_light_color = Color(0.55, 0.55, 0.6)
	add_child(env)

	var cam := Camera3D.new()
	cam.set_script(ShooterScript)
	add_child(cam)
	cam.look_at_from_position(Vector3(0.0, 1.35, 2.2), Vector3(0, 1.1, 0))
	cam.current = true

	var label := Label.new()
	label.text = "Left: bullet   Right (drag): slash   Middle: blunt   1-9: sever region   R: reset"
	label.position = Vector2(12, 10)
	add_child(label)

	_spawn()


func _spawn() -> void:
	var character := Node3D.new()
	character.name = "Mannequin"
	add_child(character)
	GoreDummy.build_character(character)
	var gore := GoreComponent.new()
	character.add_child(gore)


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and event.keycode == KEY_R:
		get_tree().reload_current_scene()
