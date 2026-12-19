## Drives a gore character with the CMU motion-capture library (res://anim/cmu_library.res):
##   * idles (varied), walk, run, careful walk, crouch walk; patrols between points if given;
##   * injuries change the gait: a leg wound or fracture -> limp on that leg (a dragging limp if it's
##     bad or broken), a bleeding torso -> hunched walk, paralysed legs -> crawl;
##   * every round that hits makes the struck part flinch (HitFlinch), and a heavy hit to the legs or
##     body makes a moving character stumble a little (a knee gives, the hips dip, a step's pace is lost);
##   * unconscious, in cardiac arrest or dead: the animation stops and the ragdoll takes over.
##
## Smooth transitions (an AnimationTree):
##   * starting and stopping: the character speeds up and slows down (accelerating, and braking before
##     a patrol point), and the pose blends between standing and the gait by the actual speed, so
##     the feet keep pace with the ground;
##   * turning: at a limited rate, holding back speed while facing well off, so it turns on the spot
##     rather than sweeping round;
##   * changing gait or stance (a limp coming on, a new idle): an eased crossfade, with the new gait
##     started in step with the old one (left foot where the left foot was). The tree is built once
##     with every clip in it, so a change never restarts what is playing.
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
## Crossfade when the gait or stance changes, seconds (eased in and out).
@export var crossfade := 0.6
## Speeding up and slowing down, m/s².
@export var acceleration := 1.6
@export var deceleration := 2.2
## Turning rate, degrees per second.
@export var turn_rate := 150.0
## Chance that a heavy hit to the legs or body staggers someone on the move.
@export_range(0.0, 1.0) var stumble_chance := 0.6

var gore: GoreComponent
var player: AnimationPlayer
var tree: AnimationTree
var flinch: HitFlinch
var model: Node3D
## The clip showing: the gait's while moving, else the stance's ("cmu/<name>").
var current := ""
var moving := false
var speed := 0.0          # current ground speed, m/s
var pace := 1.0           # animation and movement rate (a stumble slows it for a moment)
var _stand := ""          # the standing clip and the gait in use
var _go := ""
var _go_time := 0.0       # playback time in the active gait clip (for switching gaits in step)
var _target := 0
var _wait := 0.0
var _idle_i := 0
var _idle_left := 0.0
var _stumble := 0.0
var _stopped := false
var _speeds := {}
var _phase0 := {}
var _lengths := {}


func _ready() -> void:
	var root := get_parent()
	for c in root.get_children():
		if c is GoreComponent:
			gore = c
	var sk: Skeleton3D = root.find_children("*", "Skeleton3D", true, false)[0]
	model = sk.owner as Node3D
	if model == null or not root.is_ancestor_of(model):
		model = sk.get_parent().get_parent() as Node3D
	player = AnimationPlayer.new()
	player.name = "MocapPlayer"
	model.add_child(player)
	var lib: AnimationLibrary = load(LIBRARY)
	player.add_animation_library("cmu", lib)
	for n in lib.get_animation_list():
		var a := lib.get_animation(n)
		_speeds[String(n)] = float(a.get_meta("speed", 0.0))
		_phase0[String(n)] = float(a.get_meta("phase0", 0.0))
		_lengths[String(n)] = a.length
	_idle_i = randi() % IDLES.size()
	_stand = _stand_clip()
	_go = gait
	tree = AnimationTree.new()
	tree.name = "MocapTree"
	model.add_child(tree)
	tree.anim_player = tree.get_path_to(player)
	tree.root_node = tree.get_path_to(model)
	tree.tree_root = _build_tree()
	tree.active = true
	tree.set("parameters/loco/0/stand/transition_request", _stand)
	tree.set("parameters/loco/1/go/transition_request", _go)
	tree.set("parameters/pace/scale", 1.0)
	flinch = HitFlinch.new()
	flinch.name = "HitFlinch"
	sk.add_child(flinch)
	# The gore system's own modifier must stay last (it hides severed parts after everything else).
	if gore and gore._modifier:
		sk.move_child(gore._modifier, -1)
	if gore:
		gore.shot_resolved.connect(_on_shot)
	_idle_left = _lengths.get(_stand, 5.0) * (1 + randi() % 2)
	current = "cmu/" + _stand


const STANDS := ["idle", "idle_wait", "idle_head_down", "idle_crouch", "alert_look"]
const GAITS := ["walk", "run", "walk_careful", "creep", "crouch_walk", "limp_l", "limp_r", "limp_drag_l",
		"limp_drag_r", "walk_hurt_stomach", "crawl"]


## The tree (built once; switching only sets parameters, so nothing restarts):
##   loco: a blend space from standing (0) to moving (1), by speed
##     0: "stand", an eased crossfade between the standing clips
##     1: "go", an eased crossfade between the gaits, each behind a seek (to start it in step)
##   pace: a time scale on top (the stumble's lost pace).
func _build_tree() -> AnimationNodeBlendTree:
	var curve := Curve.new()
	curve.add_point(Vector2(0, 0), 0, 0)
	curve.add_point(Vector2(1, 1), 0, 0)   # flat at both ends: eases in and out
	var stand_bt := AnimationNodeBlendTree.new()
	var st := AnimationNodeTransition.new()
	st.xfade_time = crossfade
	st.xfade_curve = curve
	for i in STANDS.size():
		st.add_input(STANDS[i])
		var an := AnimationNodeAnimation.new()
		an.animation = "cmu/" + STANDS[i]
		stand_bt.add_node(STANDS[i], an, Vector2(0, i * 100))
	stand_bt.add_node("stand", st, Vector2(300, 0))
	for i in STANDS.size():
		stand_bt.connect_node("stand", i, STANDS[i])
	stand_bt.connect_node("output", 0, "stand")
	var go_bt := AnimationNodeBlendTree.new()
	var gt := AnimationNodeTransition.new()
	gt.xfade_time = crossfade
	gt.xfade_curve = curve
	for i in GAITS.size():
		gt.add_input(GAITS[i])
		var an := AnimationNodeAnimation.new()
		an.animation = "cmu/" + GAITS[i]
		go_bt.add_node(GAITS[i], an, Vector2(0, i * 100))
		go_bt.add_node(GAITS[i] + "_seek", AnimationNodeTimeSeek.new(), Vector2(200, i * 100))
		go_bt.connect_node(GAITS[i] + "_seek", 0, GAITS[i])
	go_bt.add_node("go", gt, Vector2(400, 0))
	for i in GAITS.size():
		go_bt.connect_node("go", i, GAITS[i] + "_seek")
	go_bt.connect_node("output", 0, "go")
	var loco := AnimationNodeBlendSpace1D.new()
	loco.min_space = 0.0
	loco.max_space = 1.0
	loco.add_blend_point(stand_bt, 0.0)
	loco.add_blend_point(go_bt, 1.0)
	var bt := AnimationNodeBlendTree.new()
	bt.add_node("loco", loco, Vector2(0, 0))
	bt.add_node("pace", AnimationNodeTimeScale.new(), Vector2(300, 0))
	bt.connect_node("pace", 0, "loco")
	bt.connect_node("output", 0, "pace")
	return bt


## Crossfades the standing clip and/or the gait; a new gait starts in step with the old one.
func _switch(stand: String, go: String) -> void:
	if stand != _stand and STANDS.has(stand):
		tree.set("parameters/loco/0/stand/transition_request", stand)
		_stand = stand
	if go != _go and GAITS.has(go):
		# In step: the same fraction of the stride, counted from each clip's left-foot strike.
		var p := fposmod((_go_time - float(_phase0.get(_go, 0.0))) / maxf(float(_lengths.get(_go, 1.0)), 0.01), 1.0)
		var new_t := fposmod(float(_phase0.get(go, 0.0)) + p * float(_lengths[go]), float(_lengths[go]))
		tree.set("parameters/loco/1/%s_seek/seek_request" % go, new_t)
		tree.set("parameters/loco/1/go/transition_request", go)
		_go = go
		_go_time = new_t


## The clip to stand with.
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


func _process(delta: float) -> void:
	if _stopped:
		return
	# Down: hand over to the ragdoll.
	if gore and (gore.is_dead or gore._ragdolled or (gore.medical and not gore.medical.is_conscious())):
		_stop()
		return
	_stumble = maxf(_stumble - delta, 0.0)
	pace = 0.55 if _stumble > 0.0 else move_toward(pace, 1.0, delta * 2.0)
	tree.set("parameters/pace/scale", pace)
	var holder := get_parent() as Node3D
	var go_clip := _move_clip()
	var top_speed: float = maxf(float(_speeds.get(go_clip, 1.0)), 0.05)
	# Where to go, how fast, and facing which way.
	var want_speed := 0.0
	if patrol.size() >= 2:
		if _wait > 0.0:
			_wait -= delta
		else:
			var to := patrol[_target] - holder.global_position
			to.y = 0.0
			var dist := to.length()
			if dist < 0.15 and speed < 0.35:
				_target = (_target + 1) % patrol.size()
				_wait = patrol_pause
			else:
				# Turn toward it at a limited rate; hold back speed while facing well off.
				var want_yaw := atan2(to.x, to.z)
				var diff := angle_difference(holder.rotation.y, want_yaw)
				var step := deg_to_rad(turn_rate) * delta
				holder.rotation.y += clampf(diff, -step, step)
				var facing := clampf(cos(diff), 0.0, 1.0)
				# Brake in time to stop at the point.
				var brake := sqrt(2.0 * deceleration * maxf(dist - 0.05, 0.0))
				want_speed = minf(top_speed, brake) * facing * facing
	var rate := acceleration if want_speed > speed else deceleration
	speed = move_toward(speed, want_speed, rate * delta)
	if speed > 0.0:
		holder.global_position += holder.global_basis.z.normalized() * speed * pace * delta
	moving = speed > 0.05
	# The pose: standing to the gait by the actual speed (the feet keep pace with the ground).
	tree.set("parameters/loco/blend_position", clampf(speed / top_speed, 0.0, 1.0))
	_go_time = fposmod(_go_time + delta * pace, maxf(float(_lengths.get(_go, 1.0)), 0.01))
	# Change the gait (an injury) or the idle: crossfade.
	_idle_left -= delta
	var stand := _stand
	if stance != "idle":
		stand = stance
	elif not moving and _idle_left <= 0.0:
		_idle_i = (_idle_i + 1) % IDLES.size()
		_idle_left = float(_lengths.get(IDLES[_idle_i], 5.0)) * (1 + randi() % 2)
		stand = IDLES[_idle_i]
	if go_clip != _go or stand != _stand:
		_switch(stand, go_clip)
	current = "cmu/" + (_go if moving else _stand)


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


func _stop() -> void:
	_stopped = true
	tree.active = false   # the skeleton keeps its last pose: the ragdoll starts from it
	flinch.active = false
