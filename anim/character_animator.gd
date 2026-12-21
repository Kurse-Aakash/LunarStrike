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
## Movement states (the shooter state map; `loco_state` names the current one):
##   standing: idle, walk, sprint; crouched: crouch idle, crouch walk; prone: prone, crawl (belly);
##   airborne: jump (takeoff), falling, land (soft, or hard from a height). Going prone and getting up play full-body transitions. A floor raycast (collision mask 1)
##   finds ledges: walking off one falls.
## Overrides (`override_state`): hit flinch, stagger, downed (legs paralysed: crawls), death (ragdoll).
## Two ways to drive it: a patrol (the exports below), or set `drive` and feed `move_input` (world
## direction, length 0..1 of the gait's speed), `sprint`, `set_stance()`, `jump()` each
## frame, as a player or AI controller would.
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
## Carry a rifle (and a holstered pistol): the upper-body weapon layer (WeaponRig, `weapon`).
@export var armed := false
## Chance that a heavy hit to the legs or body staggers someone on the move.
@export_range(0.0, 1.0) var stumble_chance := 0.6
## Drop the held weapon (a physics body) when going down. Off for a player's own body, which keeps
## its rifle slung so it can get up and carry on.
@export var drop_weapon := true

var gore: GoreComponent
var player: AnimationPlayer
var tree: AnimationTree
var flinch: HitFlinch
var weapon: WeaponRig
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

## Driven mode: a controller sets these instead of a patrol.
var drive := false
var move_input := Vector3.ZERO     # world direction to move, length 0..1 (fraction of the gait's speed)
var face_input := Vector3.ZERO     # world direction to face when not moving (zero: keep facing)
var sprint := false
## Follow an outside controller (a player's CharacterBody3D) instead of moving the holder: set
## follow_velocity (world, m/s) and follow_on_floor every frame. The controller places the holder;
## the animator picks the gait and paces it to the real speed (the feet keep to the ground), turns
## the hips toward the way it is going (at most FOLLOW_MAX_TURN off the view), and falls and lands
## as the controller does.
var follow := false
var follow_velocity := Vector3.ZERO
var follow_on_floor := true
var _off_floor := 0.0             # follow: how long the controller has been off the floor
var _follow_turn := 0.0           # follow: the hips' turn from the view (radians)
var _follow_base := 0.0           # follow: the holder's own yaw when following started
const FOLLOW_MAX_TURN := 70.0     # degrees the hips turn toward a sideways move
const FOLLOW_RUN := 2.2           # m/s: run from here up
## "stand", "crouch" or "prone" (change it with set_stance: prone plays the transition).
var stance_mode := "stand"
var _mode_t_prev := 0.0       # how long the previous mode lasted
var _skel: Skeleton3D
var _land_y := 0.0            # the pelvis height to start a landing at
var _lift := 0.0              # a height to add to the body on the next frame (takeoff to air)
var _anims := {}              # clip name -> Animation (for the pelvis height at a time)
var _prev_stance := "stand"   # the stance before the last change (held under a prone transition)
## Movement state for the state map: idle, walk, sprint, crouch idle, crouch walk, prone, crawl,
## jump, falling, land. `loco_detail` adds what's behind it (an injured gait, getting up...).
var loco_state := "idle"
var loco_detail := ""
## Full-body override: "" or hit flinch, stagger, downed, death.
var override_state := ""
## ground, takeoff, air, land_soft, land_hard, prone_down, prone_up
var mode := "ground"
var _mode_t := 0.0
var _vy := 0.0
var _peak_y := 0.0
var _last_hit := -10.0
var _clock := 0.0
const JUMP_SPEED := 3.1           # m/s up at takeoff: about 0.5 m
const GRAVITY := 9.8
const HARD_LANDING := 1.1         # a fall from higher than this lands hard
const WALK_PACE := 0.9            # m/s: at or above it, the locomotion is all gait, no standing
const PRONE_RATE := 1.0           # getting up / going down, times the authored speed
const FULL := {"takeoff": "jump_takeoff", "air": "jump_air", "land_soft": "land_soft", "land_hard": "land_hard",
		"prone_down": "prone_down", "prone_up": "prone_up"}
## Crossfade into each full-body state, and back to locomotion from it (seconds, eased).
const XFADE_IN := {"takeoff": 0.2, "air": 0.25, "land_soft": 0.18, "land_hard": 0.15,
		"prone_down": 0.4, "prone_up": 0.2}
const XFADE_OUT := {"takeoff": 0.2, "air": 0.2, "land_soft": 0.4, "land_hard": 0.5,
		"prone_down": 0.3, "prone_up": 0.45}
var _full_node: AnimationNodeTransition


func _ready() -> void:
	var root := get_parent()
	for c in root.get_children():
		if c is GoreComponent:
			gore = c
	var sk: Skeleton3D = root.find_children("*", "Skeleton3D", true, false)[0]
	_skel = sk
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
		_anims[String(n)] = a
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
	tree.set("parameters/full/transition_request", "loco")
	for k in FULL.keys():
		tree.set("parameters/%s_scale/scale" % k, PRONE_RATE if k.begins_with("prone") else 1.0)
	flinch = HitFlinch.new()
	flinch.name = "HitFlinch"
	sk.add_child(flinch)
	if armed:
		weapon = WeaponRig.new()
		weapon.name = "WeaponRig"
		weapon.animator = self
		sk.add_child(weapon)
	# The gore system's own modifier must stay last (it hides severed parts after everything else).
	if gore and gore._modifier:
		sk.move_child(gore._modifier, -1)
	if gore:
		gore.shot_resolved.connect(_on_shot)
	_idle_left = _lengths.get(_stand, 5.0) * (1 + randi() % 2)
	current = "cmu/" + _stand


const STANDS := ["idle", "idle_wait", "idle_head_down", "idle_crouch", "alert_look", "prone"]
const GAITS := ["walk", "run", "walk_careful", "creep", "crouch_walk", "limp_l", "limp_r", "limp_drag_l",
		"limp_drag_r", "walk_hurt_stomach", "crawl", "prone_crawl"]


## The tree (built once; switching only sets parameters, so nothing restarts):
##   loco: a blend space from standing (0) to moving (1), by speed
##     0: "stand", an eased crossfade between the standing clips
##     1: "go", an eased crossfade between the gaits, each behind a seek (to start it in step)
##   full: an eased crossfade (0.18 s) between all that ("loco") and the full-body one-shots (jump
##     takeoff, airborne, landings, going prone, getting up), each behind a seek (to start it
##     from the top) and a time scale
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
	var full := AnimationNodeTransition.new()
	full.xfade_time = 0.18
	full.xfade_curve = curve
	full.add_input("loco")
	var keys := FULL.keys()
	for k in keys:
		full.add_input(k)
		var an := AnimationNodeAnimation.new()
		an.animation = "cmu/" + FULL[k]
		bt.add_node(k + "_anim", an, Vector2(0, 200))
		bt.add_node(k + "_seek", AnimationNodeTimeSeek.new(), Vector2(200, 200))
		bt.add_node(k + "_scale", AnimationNodeTimeScale.new(), Vector2(400, 200))
		bt.connect_node(k + "_seek", 0, k + "_anim")
		bt.connect_node(k + "_scale", 0, k + "_seek")
	bt.add_node("full", full, Vector2(600, 0))
	_full_node = full
	bt.connect_node("full", 0, "loco")
	for i in keys.size():
		bt.connect_node("full", i + 1, keys[i] + "_scale")
	bt.add_node("pace", AnimationNodeTimeScale.new(), Vector2(800, 0))
	bt.connect_node("pace", 0, "full")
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


## The stance the loco layer shows: going prone or getting up, the old one until the
## transition has fully faded in over it, so nothing changes underneath while it is still showing.
func _loco_stance() -> String:
	if mode in ["prone_down", "prone_up"] and _mode_t < float(XFADE_IN[mode]) + 0.1:
		return _prev_stance
	return stance_mode


## The clip to stand with.
func _stand_clip() -> String:
	var st := _loco_stance()
	if st == "crouch":
		return "idle_crouch"
	if st == "prone":
		return "prone"
	if stance == "idle":
		return IDLES[_idle_i]
	return stance


## The clip to move with, given injuries.
func _move_clip() -> String:
	var m := gore.medical if gore else null
	if m and m.paralysed_legs:
		return "crawl"
	var st := _loco_stance()
	if st == "prone":
		return "prone_crawl"
	if st == "crouch":
		return "crouch_walk"
	if m:
		var bad := _worst_leg(m)
		if bad != "":
			var broken: bool = m.fractures[bad] == 1
			var severe: bool = broken or float(m.part_damage[bad]) > 0.8
			return ("limp_drag_" if severe else "limp_") + ("l" if bad == "left_leg" else "r")
		if m.part_bleeding().body > 0.15 or m.perceived_pain() > 0.7:
			return "walk_hurt_stomach"
	if follow:
		return "run" if (sprint or speed > FOLLOW_RUN) else "walk"
	if drive:
		return "run" if sprint else "walk"
	return gait


## Jump (from standing or crouched, on the ground).
func jump() -> void:
	if mode == "ground" and stance_mode != "prone" and not _crawling():
		_enter("takeoff")


## "stand", "crouch" or "prone". Going prone and getting up play their transitions.
func set_stance(s: String) -> void:
	if mode != "ground" or s == stance_mode or _crawling():
		return
	_prev_stance = stance_mode
	if s == "prone":
		stance_mode = "prone"
		_enter("prone_down")
	elif stance_mode == "prone":
		stance_mode = s
		_enter("prone_up")
	else:
		stance_mode = s


func _crawling() -> bool:
	return gore != null and gore.medical != null and gore.medical.paralysed_legs


func _enter(m: String) -> void:
	var was := mode
	_mode_t_prev = _mode_t
	mode = m
	_mode_t = 0.0
	if m == "ground":
		_full_node.xfade_time = float(XFADE_OUT.get(was, 0.3))
		tree.set("parameters/full/transition_request", "loco")
		return
	var holder := get_parent() as Node3D
	var xfade := float(XFADE_IN.get(m, 0.25))
	var start := 0.0
	if m == "air" and was == "takeoff":
		# The takeoff and the airborne clips are one take, cut where the feet leave the ground, but
		# the airborne one is placed with its lowest sole on the floor: lift the body by the
		# difference so the pelvis carries on from where it was, at the speed it was rising, and
		# cut straight across (the two frames are next to each other in the take, so a crossfade
		# would only blend the lifted and the unlifted heights).
		# The tree shows the new clip from the next frame, so the lift waits for it too.
		var shown: Variant = tree.get("parameters/takeoff_seek/current_position")
		var t0 := float(shown) if shown != null else _mode_t_prev
		var dt := 1.0 / 30.0
		_vy = (_pelvis_y("jump_takeoff", t0) - _pelvis_y("jump_takeoff", t0 - dt)) / dt
		_lift = _pelvis_y("jump_takeoff", t0) - _pelvis_y("jump_air", 0.0)
		xfade = 0.0
	elif m in ["land_soft", "land_hard"] and was == "air":
		# Touchdown: start the landing where its pelvis is as high as the falling pose's, so the
		# body carries straight on down into the knees instead of stopping for the crossfade.
		var clip: String = FULL[m]
		var t := 0.0
		while t < 0.5 and _pelvis_y(clip, t) > _land_y:
			t += 1.0 / 60.0
		start = t
		# the soft landing comes from the same take as the fall (a cut is seamless); the hard one
		# from another, so it gets a two-frame blend
		xfade = 0.0 if m == "land_soft" else 0.06
	_full_node.xfade_time = xfade
	tree.set("parameters/%s_seek/seek_request" % m, start)
	tree.set("parameters/full/transition_request", m)
	_mode_t = start
	if m == "air":
		_peak_y = holder.global_position.y


## The pelvis height (holder space, metres) in a clip at time t.
func _pelvis_y(clip: String, t: float) -> float:
	var a: Animation = _anims.get(clip)
	if a == null:
		return 0.0
	var i := -1
	for k in a.get_track_count():
		if a.track_get_type(k) == Animation.TYPE_POSITION_3D and String(a.track_get_path(k)).ends_with(":pelvis"):
			i = k
			break
	if i < 0:
		return 0.0
	# the track is in the skeleton's space (Z up for this rig): bring it into the holder's
	var holder := get_parent() as Node3D
	var M := holder.global_transform.affine_inverse() * _skel.global_transform
	var parent := _skel.get_bone_parent(_skel.find_bone("pelvis"))
	if parent >= 0:
		M = M * _skel.get_bone_global_rest(parent)
	return (M * a.position_track_interpolate(i, clampf(t, 0.0, a.length))).y


## The floor under a point (collision mask 1), or null.
func _floor_at(p: Vector3) -> Variant:
	var holder := get_parent() as Node3D
	var space := holder.get_world_3d().direct_space_state
	var q := PhysicsRayQueryParameters3D.create(p + Vector3.UP * 0.6, p + Vector3.DOWN * 60.0, 1)
	var hit := space.intersect_ray(q)
	return hit.position.y if not hit.is_empty() else null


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
		_update_states()
		if override_state in ["", "hit flinch", "stagger"]:
			override_state = "downed"
		loco_state = ""           # the ragdoll has the body
		loco_detail = "ragdoll"
		return
	# Down: hand over to the ragdoll.
	if gore and (gore.is_dead or gore._ragdolled or (gore.medical and not gore.medical.is_conscious())):
		_stop()
		return
	_stumble = maxf(_stumble - delta, 0.0)
	pace = 0.55 if _stumble > 0.0 else move_toward(pace, 1.0, delta * 2.0)
	tree.set("parameters/pace/scale", pace)
	var holder := get_parent() as Node3D
	_clock += delta
	_mode_t += delta
	if _lift != 0.0:
		holder.global_position.y += _lift
		_peak_y = holder.global_position.y
		_lift = 0.0
	var go_clip := _move_clip()
	var top_speed: float = maxf(float(_speeds.get(go_clip, 1.0)), 0.05)
	# Where to go, how fast, and facing which way.
	var want_speed := 0.0
	var want_dir := Vector3.ZERO
	if drive:
		want_dir = Vector3(move_input.x, 0, move_input.z)
		want_speed = top_speed * clampf(want_dir.length(), 0.0, 1.0)
		if want_dir.length() < 0.01 and face_input.length() > 0.01:
			want_dir = Vector3(face_input.x, 0, face_input.z)
	elif patrol.size() >= 2:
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
				want_dir = to
				# Brake in time to stop at the point.
				want_speed = minf(top_speed, sqrt(2.0 * deceleration * maxf(dist - 0.05, 0.0)))
	if follow:
		_follow_step(holder, delta, top_speed)
	match mode:
		"ground":
			if follow:
				pass
			elif want_dir.length() > 0.01:
				# Turn toward it at a limited rate; hold back speed while facing well off.
				var diff := angle_difference(holder.rotation.y, atan2(want_dir.x, want_dir.z))
				var step := deg_to_rad(turn_rate) * delta
				holder.rotation.y += clampf(diff, -step, step)
				var facing := clampf(cos(diff), 0.0, 1.0)
				want_speed *= facing * facing
			if not follow:
				var rate := acceleration if want_speed > speed else deceleration
				if go_clip == "run":
					rate *= 2.5            # a sprint gets going faster than a stroll
				speed = move_toward(speed, want_speed, rate * delta)
		"takeoff":
			speed = move_toward(speed, minf(speed, 3.5), delta)
			if _mode_t >= float(_lengths.get("jump_takeoff", 0.4)) - 0.02:
				_vy = JUMP_SPEED
				_enter("air")
		"air":
			if not follow:
				_vy -= GRAVITY * delta
				holder.global_position.y += _vy * delta
			_peak_y = maxf(_peak_y, holder.global_position.y)
		"land_soft", "land_hard":
			if not follow:
				speed = move_toward(speed, 0.0 if mode == "land_hard" else want_speed, 6.0 * delta)
			var hold := float(_lengths.get(mode, 1.0)) * (0.85 if mode == "land_hard" else 0.6)
			if _mode_t >= hold:
				_enter("ground")
		"prone_down", "prone_up":
			if not follow:
				speed = move_toward(speed, 0.0, 4.0 * delta)
			if _mode_t >= float(_lengths.get("prone_down", 1.5)) / PRONE_RATE - 0.12:
				_enter("ground")
	if speed > 0.0 and not follow:
		holder.global_position += holder.global_basis.z.normalized() * speed * pace * delta
	# The floor: stay on it, fall off ledges, land (a followed body: the controller does that).
	var fl: Variant = null if follow else _floor_at(holder.global_position)
	if fl != null:
		var floor_y: float = fl
		if mode == "air":
			# Touchdown, one frame ahead: the tree shows a new clip from the next frame, when the
			# body will have reached the floor, so ask for the landing now.
			var next_y: float = holder.global_position.y + (_vy - GRAVITY * delta) * delta
			if next_y <= floor_y and _vy < 0.0:
				holder.global_position.y = maxf(holder.global_position.y, floor_y)
				# where the pelvis will be next frame, had it gone on falling
				var air_t := minf(_mode_t, float(_lengths["jump_air"]))
				_land_y = _pelvis_y("jump_air", air_t) + next_y - floor_y
				_enter("land_hard" if _peak_y - floor_y > HARD_LANDING else "land_soft")
		elif holder.global_position.y - floor_y > 0.25 and mode == "ground":
			_vy = 0.0
			stance_mode = "stand" if stance_mode == "prone" else stance_mode
			_enter("air")                 # walked off a ledge
		elif mode != "takeoff":
			holder.global_position.y = floor_y
	moving = speed > 0.05
	# The pose: standing to the gait by the actual speed (the feet keep pace with the ground).
	# (Fully moving from a walking pace up: blending by the fraction of the gait's own top speed
	# dropped a sprint, as it started, to a third of the way back to standing for a frame.)
	tree.set("parameters/loco/blend_position", clampf(speed / minf(top_speed, WALK_PACE), 0.0, 1.0))
	_go_time = fposmod(_go_time + delta * pace, maxf(float(_lengths.get(_go, 1.0)), 0.01))
	# Change the gait (an injury, the stance) or the idle: crossfade.
	_idle_left -= delta
	var st := _loco_stance()
	var stand := _stand_clip() if (stance != "idle" or st != "stand") else _stand
	if stance == "idle" and st == "stand" and not moving and _idle_left <= 0.0:
		_idle_i = (_idle_i + 1) % IDLES.size()
		_idle_left = float(_lengths.get(IDLES[_idle_i], 5.0)) * (1 + randi() % 2)
		stand = IDLES[_idle_i]
	elif stance == "idle" and st == "stand" and not IDLES.has(stand):
		stand = IDLES[_idle_i]
	if go_clip != _go or stand != _stand:
		_switch(stand, go_clip)
	current = "cmu/" + (FULL[mode] if mode != "ground" else (_go if moving else _stand))
	_update_states()


## Follow mode, each frame: the speed, the hips' turn, the gait's pace, and falling and landing.
func _follow_step(holder: Node3D, delta: float, top_speed: float) -> void:
	var hv := Vector3(follow_velocity.x, 0.0, follow_velocity.z)
	speed = hv.length()
	# the hips toward the way it's going, within FOLLOW_MAX_TURN of the view (backing up: face ahead)
	var want := 0.0
	var parent := holder.get_parent() as Node3D
	if speed > 0.3 and parent:
		var local := parent.global_basis.orthonormalized().inverse() * hv
		var ang := angle_difference(_follow_base, atan2(local.x, local.z))
		if absf(ang) > deg_to_rad(110.0):
			ang = angle_difference(0.0, ang + PI)
		want = clampf(ang, -deg_to_rad(FOLLOW_MAX_TURN), deg_to_rad(FOLLOW_MAX_TURN))
	_follow_turn = move_toward(_follow_turn, want, deg_to_rad(turn_rate * 2.0) * delta)
	holder.rotation.y = _follow_base + _follow_turn
	# the gait's clip at the real speed (the clips are captured at their own speeds)
	if mode == "ground" and speed > 0.05 and _stumble <= 0.0:
		pace = clampf(speed / top_speed, 0.6, 2.2)
		tree.set("parameters/pace/scale", pace)
	# off the floor for more than a moment: falling; back on it: landing
	_off_floor = 0.0 if follow_on_floor else _off_floor + delta
	if mode == "ground" and _off_floor > 0.12:
		_vy = follow_velocity.y
		_enter("air")
		_peak_y = holder.global_position.y
	elif mode == "air" and follow_on_floor:
		_land_y = _pelvis_y("jump_air", minf(_mode_t, float(_lengths["jump_air"])))
		_enter("land_hard" if _peak_y - holder.global_position.y > HARD_LANDING else "land_soft")


## Starts following an outside controller (see `follow`), keeping the holder's present yaw as the view.
func start_following() -> void:
	follow = true
	drive = false
	_follow_base = (get_parent() as Node3D).rotation.y


## Back on its feet after the ragdoll (a player waking up): the animation takes the body again,
## lying prone where it is, and it gets up.
func revive() -> void:
	if not _stopped:
		return
	_stopped = false
	tree.active = true
	flinch.active = true
	override_state = ""
	mode = "ground"
	_mode_t = 0.0
	stance_mode = "prone"
	_prev_stance = "prone"
	_switch("prone", "prone_crawl")
	tree.set("parameters/full/transition_request", "loco")
	set_stance("stand")


## The state-map names for what's playing.
func _update_states() -> void:
	loco_detail = ""
	match mode:
		"takeoff":
			loco_state = "jump"
		"air":
			loco_state = "falling"
		"land_soft", "land_hard":
			loco_state = "land"
			loco_detail = "hard" if mode == "land_hard" else "soft"
		"prone_down":
			loco_state = "prone"
			loco_detail = "going down"
		"prone_up":
			loco_state = "crouch idle" if stance_mode == "crouch" else "idle"
			loco_detail = "getting up"
		_:
			if _crawling():
				loco_state = "crawl" if moving else "prone"
				loco_detail = "on hands and knees"
			elif stance_mode == "prone":
				loco_state = "crawl" if moving else "prone"
			elif stance_mode == "crouch":
				loco_state = "crouch walk" if moving else "crouch idle"
			elif moving:
				# (followed: a fast walk can play the run clip; it's a sprint only when sprinting)
				loco_state = "sprint" if _go == "run" and (sprint or not follow) else "walk"
			else:
				loco_state = "idle"
			if moving and not (_go in ["walk", "run", "crouch_walk", "prone_crawl"]):
				loco_detail = _go.replace("_", " ")
	if gore and (gore.is_dead or (gore.medical and gore.medical.state == GoreMedical.State.CARDIAC_ARREST)):
		override_state = "death"
	elif _crawling() or (gore and gore.medical and not gore.medical.is_conscious()):
		override_state = "downed"
	elif flinch and flinch.stumbling():
		override_state = "stagger"
	elif _clock - _last_hit < 0.45:
		override_state = "hit flinch"
	else:
		override_state = ""


func _on_shot(entry: Vector3, dir: Vector3, damage: float, report: Dictionary) -> void:
	if _stopped or gore == null:
		return
	var b := gore._nearest_hitbox_bone(entry)
	flinch.hit(b, entry, dir, clampf(damage / 60.0, 0.15, 1.0))
	_last_hit = _clock
	var part := String(report.get("part", ""))
	# A heavy hit to the legs or body makes someone on the move stumble a little: a knee gives, the
	# hips dip, they lose a step's pace, and walk on.
	if moving and damage >= 40.0 and (part.ends_with("leg") or part == "body") and randf() < stumble_chance:
		var side := "r" if part == "right_leg" else ("l" if part == "left_leg" else ("l" if randf() < 0.5 else "r"))
		flinch.stumble(side, clampf(damage / 60.0, 0.4, 1.0))
		_stumble = flinch.stumble_time


func _stop() -> void:
	_stopped = true
	_update_states()
	if override_state in ["", "hit flinch", "stagger"]:
		override_state = "downed"
	tree.active = false   # the skeleton keeps its last pose: the ragdoll starts from it
	flinch.active = false
	if weapon and drop_weapon:
		weapon.drop()
	# The ragdoll starts at rest; give it the body's momentum and let the upper body go (no muscle
	# tone), so a propped-up pose (on hands and knees, kneeling) slumps instead of holding.
	var holder := get_parent() as Node3D
	var v := holder.global_basis.z.normalized() * speed * pace
	get_tree().create_timer(0.05).timeout.connect(func():
		if not is_instance_valid(holder):
			return
		for pb in holder.find_children("*", "PhysicalBone3D", true, false):
			var b := pb as PhysicalBone3D
			var n := String(b.bone_name if "bone_name" in b else b.name)
			var limp := Vector3.DOWN * 1.6 if (n.contains("spine") or n.contains("neck") or n.contains("head") or n.contains("clavicle") or n.contains("upperarm")) else Vector3.ZERO
			b.apply_central_impulse((v + limp) * b.mass))
