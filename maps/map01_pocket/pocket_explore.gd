## Map 1, the pocket city: walk it in first person. The level geometry and props come from
## map01_pocket.glb (built in Blender by source/build_pocket3.py); meshes named -col are solid, the stairs
## are walked on invisible ramps (-colonly). The player starts on the station platform beside the rails.
## The readout in the corner gives the level and grid square, to match the atlas (map01_pocket_atlas.pdf).
## Every doorway has a door, closed to start with: F (the interact key) opens it away from you and shuts it.
## Signs name the businesses over their street doors, the plazas, the streets, each stair and the floor
## you are on, the residents' doors and the bathrooms.
## R reloads.
extends Node3D

const LEVEL_GLB := "res://maps/map01_pocket/map01_pocket.glb"
const LIGHTS_JSON := "res://maps/map01_pocket/lights.json"
const MAPDATA_JSON := "res://maps/map01_pocket/mapdata.json"
const STOREY := 3.5

## Start on the platform by the north gate, a metre and a bit from its edge, looking south along the rails.
## (The metro runs north-south: Godot's -Z is north on the plans.)
@export var spawn_position := Vector3(1.3, 0.05, -25.5)
@export var spawn_yaw_degrees := 180.0
## Ceiling lights along the streets, alleys, stairs and platform (no shadows; faded out with distance).
@export var street_lights := true
## Doors in every doorway (closed at the start) and the signs.
@export var doors := true
@export var signs := true

var player: FPSPlayer
var level: Node3D
var door_nodes: Array[PocketDoor] = []
var _readout: Label


func _ready() -> void:
	level = (load(LEVEL_GLB) as PackedScene).instantiate()
	level.name = "Pocket"
	add_child(level)
	_environment()
	if street_lights:
		_lights()
	var md: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(MAPDATA_JSON))
	if doors:
		_doors(md)
	if signs:
		_signs(md)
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


func _doors(md: Dictionary) -> void:
	var holder := Node3D.new()
	holder.name = "Doors"
	add_child(holder)
	var leaf := StandardMaterial3D.new()
	leaf.albedo_color = Color(0.48, 0.36, 0.26)
	leaf.roughness = 0.7
	var frame := StandardMaterial3D.new()
	frame.albedo_color = Color(0.81, 0.79, 0.74)
	for d in md.get("doors", []):
		var z := float(d["k"]) * STOREY
		var a := Vector3(d["a"][0], z, -float(d["a"][1]))
		var b := Vector3(d["b"][0], z, -float(d["b"][1]))
		var door := PocketDoor.make(a, b, leaf)
		holder.add_child(door)
		door_nodes.append(door)
		# the lintel over it, up to the ceiling (the doorway itself is cut to the ceiling)
		var li := MeshInstance3D.new()
		var bm := BoxMesh.new()
		bm.size = Vector3(a.distance_to(b), 3.2 - PocketDoor.HEIGHT, float(d["th"]))
		li.mesh = bm
		li.material_override = frame
		li.position = (a + b) / 2.0 + Vector3(0, (3.2 + PocketDoor.HEIGHT) / 2.0, 0)
		li.rotation.y = door.rotation.y
		holder.add_child(li)


const SIGN_COLORS := {"business": Color(0.16, 0.13, 0.11), "homes": Color(0.23, 0.18, 0.42), "plaza": Color(0.12, 0.25, 0.22),
		"street": Color(0.10, 0.20, 0.32), "stair": Color(0.45, 0.28, 0.06), "wc": Color(0.12, 0.3, 0.42)}


func _signs(md: Dictionary) -> void:
	var holder := Node3D.new()
	holder.name = "Signs"
	add_child(holder)
	var mats := {}
	for s in md.get("signs", []):
		var kind: String = s["kind"]
		if not mats.has(kind):
			var m := StandardMaterial3D.new()
			m.albedo_color = SIGN_COLORS.get(kind, Color(0.15, 0.15, 0.15))
			mats[kind] = m
		var size := float(s.get("size", 1.0))
		var text: String = s["text"]
		var w := 0.11 * size * text.length() + 0.2 * size
		var h := 0.3 * size
		var yaw := atan2(float(s["nx"]), -float(s["ny"]))      # the board faces along its normal (map y is Godot -z)
		var sides := [0.0, PI] if s.get("two", false) else [0.0]
		var at := Vector3(s["x"], s["z"], -float(s["y"]))
		var board := MeshInstance3D.new()
		var bm := BoxMesh.new()
		bm.size = Vector3(w, h, 0.04)
		board.mesh = bm
		board.material_override = mats[kind]
		board.position = at
		board.rotation.y = yaw
		holder.add_child(board)
		for side in sides:
			var l := Label3D.new()
			l.text = text
			l.font_size = 64
			l.pixel_size = 0.0028 * size
			l.outline_size = 0
			l.modulate = Color(0.97, 0.93, 0.82)
			l.position = at + Vector3(sin(yaw + side), 0, cos(yaw + side)) * 0.025
			l.rotation.y = yaw + side
			l.double_sided = false
			holder.add_child(l)
