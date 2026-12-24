## Map 1, the pocket city: walk it in first person. The level geometry and props come from
## map01_pocket.glb (built in Blender by source/build_pocket3.py); meshes named -col are solid, the stairs
## are walked on invisible ramps (-colonly). The player starts on the station platform beside the rails.
## The readout in the corner gives the level and grid square, to match the atlas (map01_pocket_atlas.pdf).
## R reloads.
extends Node3D

const LEVEL_GLB := "res://maps/map01_pocket/map01_pocket.glb"
const LIGHTS_JSON := "res://maps/map01_pocket/lights.json"
const STOREY := 3.5

## Start on the platform by the north gate, a metre and a bit from its edge, looking south along the rails.
## (The metro runs north-south: Godot's -Z is north on the plans.)
@export var spawn_position := Vector3(1.3, 0.05, -25.5)
@export var spawn_yaw_degrees := 180.0
## Ceiling lights along the streets, alleys, stairs and platform (no shadows; faded out with distance).
@export var street_lights := true

var player: FPSPlayer
var level: Node3D
var _readout: Label


func _ready() -> void:
	level = (load(LEVEL_GLB) as PackedScene).instantiate()
	level.name = "Pocket"
	add_child(level)
	_environment()
	if street_lights:
		_lights()
	player = FPSPlayer.new()
	player.name = "Player"
	add_child(player)
	player.global_position = spawn_position
	player.rotation.y = deg_to_rad(spawn_yaw_degrees)
	_hud()


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and event.physical_keycode == KEY_R:
		get_tree().reload_current_scene()


func _process(_delta: float) -> void:
	if _readout and player:
		_readout.text = readout(player.global_position)


## "Level +2 · F4" for a position, in the atlas's terms: 3.5 m storeys with level 0 at the platform,
## 10 m grid squares lettered A to L west to east and numbered 1 to 9 north to south.
static func readout(p: Vector3) -> String:
	var k := int(floor((p.y + 0.5) / STOREY))
	var x := p.x
	var north := -p.z                       # Blender's +y (north on the plans) is Godot's -z
	var col := clampi(int(floor((x + 60.0) / 10.0)), 0, 11)
	var row := clampi(int(floor((45.0 - north) / 10.0)), 0, 8)
	var lv := "Level 0 (metro)" if k == 0 else "Level %+d" % k
	return "%s  ·  %s%d" % [lv, char(65 + col), row + 1]


func _environment() -> void:
	var env := WorldEnvironment.new()
	var e := Environment.new()
	e.background_mode = Environment.BG_COLOR
	e.background_color = Color(0.05, 0.05, 0.06)
	e.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	e.ambient_light_color = Color(0.78, 0.74, 0.66)       # warm work lights bouncing off concrete
	e.ambient_light_energy = 0.55
	e.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	e.fog_enabled = true                                   # a little haze: it is one sealed volume of air
	e.fog_light_color = Color(0.42, 0.40, 0.36)
	e.fog_density = 0.006
	e.glow_enabled = true
	e.glow_intensity = 0.4
	env.environment = e
	add_child(env)


func _lights() -> void:
	var data: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(LIGHTS_JSON))
	var holder := Node3D.new()
	holder.name = "Lights"
	add_child(holder)
	for l in data["lights"]:
		var o := OmniLight3D.new()
		o.position = Vector3(l[0], l[1], l[2])
		match l[3]:
			"plaza":
				o.omni_range = 16.0; o.light_energy = 1.4; o.light_color = Color(1.0, 0.92, 0.78)
			"platform", "tube":
				o.omni_range = 10.0; o.light_energy = 1.1; o.light_color = Color(0.86, 0.92, 1.0)
			"stair":
				o.omni_range = 6.0; o.light_energy = 0.7; o.light_color = Color(1.0, 0.85, 0.6)
			"alley":
				o.omni_range = 6.0; o.light_energy = 0.6; o.light_color = Color(1.0, 0.75, 0.5)
			_:
				o.omni_range = 9.0; o.light_energy = 0.9; o.light_color = Color(1.0, 0.88, 0.72)
		o.shadow_enabled = false
		o.distance_fade_enabled = true
		o.distance_fade_begin = 45.0
		o.distance_fade_length = 10.0
		holder.add_child(o)


func _hud() -> void:
	var layer := CanvasLayer.new()
	layer.layer = 5
	add_child(layer)
	_readout = Label.new()
	_readout.position = Vector2(16, 12)
	_readout.add_theme_font_size_override("font_size", 20)
	_readout.add_theme_color_override("font_color", Color(1, 1, 1, 0.9))
	_readout.add_theme_color_override("font_outline_color", Color(0, 0, 0))
	_readout.add_theme_constant_override("outline_size", 6)
	layer.add_child(_readout)
