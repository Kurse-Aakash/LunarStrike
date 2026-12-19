## Drives a gore character with the CMU motion-capture library (res://anim/cmu_library.res):
##   * idles (varied), walk, run, careful walk, crouch walk; patrols between points if given;
##   * injuries change the gait: a leg wound or fracture -> limp on that leg (a dragging limp if it's
##     bad or broken), a bleeding torso -> hunched walk, paralysed legs -> crawl;
##   * every round that hits makes the struck part flinch (HitFlinch), and a heavy hit to the legs or
##     body makes a moving character stumble a little (a knee gives, the hips dip, a step's pace is lost);
##   * unconscious, in cardiac arrest or dead: the animation stops and the ragdoll takes over.
## Add it as a child of the character's root (the node holding the model and the GoreComponent).
##
##   var anim := CharacterAnimator.new()
##   anim.patrol = [Vector3(-3, 0, -15), Vector3(3, 0, -15)]
##   holder.add_child(anim)
class_name CharacterAnimator
extends Node

const LIBRARY := "res://anim/cmu_library.res"
const IDLES := ["idle", "idle_wait"]

## Points to walk between (world space, on the ground). Empty: stand.
@export var patrol: Array[Vector3] = []
## Seconds to wait at each patrol point.
@export var patrol_pause := 1.5
## "walk", "walk_careful", "run", "creep", "crouch_walk".
@export var gait := "walk"
## Standing: "idle" (cycles the calm idles), "alert_look", "idle_crouch".
@export var stance := "idle"
## Crossfade between clips, seconds.
@export var blend := 0.3
## Crossfade when an injury changes the walk (a limp coming on), seconds.
@export var injury_blend := 0.8
## Chance that a heavy hit to the legs or body staggers someone on the move.
@export_range(0.0, 1.0) var stumble_chance := 0.6

var gore: GoreComponent
var player: AnimationPlayer
var flinch: HitFlinch
var model: Node3D
var current := ""
var moving := false
var _target := 0
var _wait := 0.0
var _idle_i := 0
var _stumble := 0.0
var _stopped := false
var _speeds := {}


func _ready() -> void:
	var root := get_parent()
	for c in root.get_children():
		if c is GoreComponent:
			gore = c
	var sk: Skeleton3D = root.find_children("*", "Skeleton3D", true, false)[0]
	model = sk.owner if sk.owner else sk.get_parent().get_parent()
	if model == null or not root.is_ancestor_of(model):
		model = sk.get_parent().get_parent() as Node3D
	player = AnimationPlayer.new()
	player.name = "MocapPlayer"
	model.add_child(player)
	player.root_node = player.get_path_to(model)
	var lib: AnimationLibrary = load(LIBRARY)
	player.add_animation_library("cmu", lib)
	for n in lib.get_animation_list():
		_speeds[String(n)] = float(lib.get_animation(n).get_meta("speed", 0.0))
	player.playback_default_blend_time = blend
	player.animation_finished.connect(_on_finished)
	flinch = HitFlinch.new()
	flinch.name = "HitFlinch"
	sk.add_child(flinch)
	# The gore system's own modifier must stay last (it hides severed parts after everything else).
	if gore and gore._modifier:
		sk.move_child(gore._modifier, -1)
	if gore:
		gore.shot_resolved.connect(_on_shot)
	_idle_i = randi() % IDLES.size()
	_play(_stand_clip())


## The clip to play standing still.
func _stand_clip() -> String:
	if stance == "idle":
		return IDLES[_idle_i]
	return stance


## The clip to move with, given injuries.
func _move_clip() -> String:
	var m := gore.medical if gore else null
	if m:
		if m.paralysed_legs:
			return "crawl"
		var bad := _worst_leg(m)
		if bad != "":
			var broken: bool = m.fractures[bad] == 1
			var severe: bool = broken or float(m.part_damage[bad]) > 0.8
			return ("limp_drag_" if severe else "limp_") + ("l" if bad == "left_leg" else "r")
		if m.part_bleeding().body > 0.15 or m.perceived_pain() > 0.7:
			return "walk_hurt_stomach"
	return gait


## The more hurt leg, if either is ("" if neither).
static func _worst_leg(m: GoreMedical) -> String:
	if not m.limping():
		return ""
	var s := {}
	for p in ["left_leg", "right_leg"]:
		s[p] = float(m.part_damage[p]) + (2.0 if m.fractures[p] == 1 else 0.0) + (0.5 if m.fractures[p] == 2 else 0.0)
	return "left_leg" if s.left_leg >= s.right_leg else "right_leg"


func _play(clip: String, custom_blend := -1.0) -> void:
	var full := "cmu/" + clip
	if current == full or not player.has_animation(full):
		return
	current = full
	player.play(full, custom_blend)


func _process(delta: float) -> void:
	if _stopped:
		return
	# Down: hand over to the ragdoll.
	if gore and (gore.is_dead or gore._ragdolled or (gore.medical and not gore.medical.is_conscious())):
		_stop()
		return
	_stumble = maxf(_stumble - delta, 0.0)
	var holder := get_parent() as Node3D
	moving = false
	if _stumble <= 0.0 and player.speed_scale != 1.0:
		player.speed_scale = 1.0   # the stumble's lost pace is made up
	if patrol.size() >= 2:
		if _wait > 0.0:
			_wait -= delta
		else:
			var goal := patrol[_target]
			var to := goal - holder.global_position
			to.y = 0.0
			if to.length() < 0.15:
				_target = (_target + 1) % patrol.size()
				_wait = patrol_pause
			else:
				moving = true
				var clip := _move_clip()
				var was_moving_clip := current != "" and not current.begins_with("cmu/idle") and current != "cmu/alert_look"
				_play(clip, injury_blend if was_moving_clip and current != "cmu/" + clip else -1.0)
				# Move at the clip's own speed so the feet don't slide.
				var speed: float = _speeds.get(clip, 1.0) * player.speed_scale
				holder.global_position += to.normalized() * minf(speed * delta, to.length())
				var want := atan2(to.x, to.z)
				holder.rotation.y = lerp_angle(holder.rotation.y, want, minf(delta * 6.0, 1.0))
	if not moving:
		_play(_stand_clip())


func _on_finished(anim: StringName) -> void:
	if String(anim).ends_with("stumble") or String(anim).ends_with("stumble_walk"):
		_stumble = 0.0
		current = ""


## Idle loops: switch to another calm idle now and then.
func _physics_process(_d: float) -> void:
	if _stopped or moving or stance != "idle" or not player.is_playing():
		return
	if current.begins_with("cmu/idle") and player.current_animation_position > player.current_animation_length - 0.05 and randf() < 0.5:
		_idle_i = (_idle_i + 1) % IDLES.size()
		_play(IDLES[_idle_i], 0.6)


func _on_shot(entry: Vector3, dir: Vector3, damage: float, report: Dictionary) -> void:
	if _stopped or gore == null:
		return
	var b := gore._nearest_hitbox_bone(entry)
	flinch.hit(b, entry, dir, clampf(damage / 60.0, 0.15, 1.0))
	var part := String(report.get("part", ""))
	# A heavy hit to the legs or body makes someone on the move stumble a little: a knee gives, the
	# hips dip, they lose a step's pace, and walk on.
	if moving and damage >= 40.0 and (part.ends_with("leg") or part == "body") and randf() < stumble_chance:
		var side := "r" if part == "right_leg" else ("l" if part == "left_leg" else ("l" if randf() < 0.5 else "r"))
		flinch.stumble(side, clampf(damage / 60.0, 0.4, 1.0))
		_stumble = flinch.stumble_time
		player.speed_scale = 0.55


func _stop() -> void:
	_stopped = true
	player.stop(true)   # keep the current pose: the ragdoll starts from it
	player.active = false
	flinch.active = false
