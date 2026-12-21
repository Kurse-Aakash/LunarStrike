## The upper-body weapon layer of the shooter state map, on top of whatever the legs are doing:
## hip ready, aiming (ADS), firing (additive recoil), reload, swap weapon (rifle <-> pistol), melee (a
## rifle jab) and grenade (thrown). A procedural layer: the weapon is placed for the state (carried by
## the chest, or in front of the right eye when aiming), and the arms reach it by two-bone IK with the
## fingers curled round the grips, so the hands are on the weapon whatever the body does.
## `state` names the current upper-body state; `weapon` is "rifle" or "pistol".
##
## Created by CharacterAnimator (`armed`); runs after the hit flinch and before the gore system's
## modifier. Sprinting carries the weapon high across the chest; prone, it lies forward at eye level.
class_name WeaponRig
extends SkeletonModifier3D

signal grenade_thrown(body: RigidBody3D)

var animator: Node                 # the CharacterAnimator (its stance and movement state)
var weapon := "rifle"
var state := "hip ready"
## Aim: world direction to aim along when aiming (zero: straight ahead of the character).
var aim_dir := Vector3.ZERO
var aiming := false
## Carry the rifle in the shoulder just below the sight line instead of low at the hip (a player's
## own body seen in first person: the rifle stays in view and hip fire leaves from near the view).
var shouldered := false
## The eye the sights line up with (skeleton space; it tips onto the stock with the head when aiming).
## Updated with the pose each frame: put a first-person camera at sk.global_transform * eye_sk.
var eye_sk := Vector3.ZERO
## Looking up or down (radians, down positive): the upper back, neck and head bend with the view, so the
## body looks where its eyes do (a first-person player looking down sees past the chest).
var look_pitch := 0.0
## The left hand's grip on the rifle's handguard: [wrist, fingers, palm normal] in the rifle's frame.
var support_grip: Array = RIFLE_FORE_L
## Which way the left elbow points (body frame: +X the character's left, -Y down).
var support_pole := Vector3(0.4, -1, -0.1)     # down and a little out (tucked under the rifle)
## A little sway (1 = normal, 0 = none): the weapon bobs with the steps, drifts with the breathing and
## trails a turn of the view a touch. A quarter of it when aiming.
var sway := 1.0
var _sway_phase := 0.0
var _sway_trail := Vector2.ZERO     # radians: yaw, pitch the weapon trails the aim by
var _last_aim := Vector3.ZERO
var _eye_w := 0.0                  # how far the smoothing frame has moved from the chest to the eye
var _rh_on := 0.0                  # how far each hand is held exactly on its grip (vs smoothed)
var _lh_on := 0.0
const LOOK_SHARE := {"spine_02": 0.12, "spine_03": 0.18, "neck_01": 0.3, "head": 0.4}

var rifle: Node3D
var pistol: Node3D
var rifle_mag: Node3D
var _t := 0.0                      # time into the current timeline
var _action := ""                  # "", reload, swap, melee, grenade
var _fired := -10.0
var _clock := 0.0
var _recoil := 0.0                 # 0..1, decays
var _rifle_T := Transform3D()      # smoothed weapon placements (skeleton space)
var _pistol_T := Transform3D()
var _lh := Transform3D()           # smoothed hand targets (wrist)
var _rh := Transform3D()
var _flt := {}                     # three-stage smoothing state per channel (see _filt)
var _lw := 1.0                     # how much each arm is on its IK target (0: the animation's)
var _rw := 1.0
var _ads := 0.0
var _rifle_at := "hand"            # hand, sling
var _pistol_at := "holster"        # hand, holster
var _mag_at := "rifle"             # rifle, hand
var _grenade: MeshInstance3D
var _started := false
var _rest := {}
var _swap_to := ""

# --- weapon geometry (weapon space: +Z forward along the barrel, +Y up, origin at the grip)
const RIFLE_GRIP_R := [Vector3(-0.035, 0.03, -0.075), Vector3(0, -0.42, 0.91), Vector3(1, 0, 0)]   # wrist, fingers, palm
# The support hand on the handguard (y 0.03..0.09, z 0.25..0.49, 5.8 cm wide): the palm against its lower
# left side (turned 35 degrees up from underneath), the fingers 10 degrees across it, to curl round under
# to the right side; the thumb along the left. Palm straight up asked the forearm for ~130 degrees of
# supination from the bind pose (the wrist skin wrung); this needs about 45, like the captured motion.
const RIFLE_FORE_L := [Vector3(0.0405, 0.0249, 0.2361), Vector3(-0.142, -0.100, 0.985), Vector3(-0.574, 0.819, 0.000)]
const RIFLE_SIGHT := Vector3(0, 0.13, -0.06)
const RIFLE_MAG := Vector3(0, -0.03, 0.115)
const RIFLE_MUZZLE := Vector3(0, 0.07, 0.64)
const PISTOL_GRIP_R := [Vector3(-0.03, -0.01, -0.065), Vector3(0, -0.32, 0.95), Vector3(1, 0, 0)]
const PISTOL_SUPPORT_L := [Vector3(0.045, -0.055, -0.03), Vector3(-0.45, -0.25, 0.86), Vector3(-1, 0.15, 0)]
const PISTOL_SIGHT := Vector3(0, 0.095, 0.0)
const PISTOL_MUZZLE := Vector3(0, 0.075, 0.17)
const RELOAD_TIME := 2.3
const SWAP_TIME := 1.2
const MELEE_TIME := 0.65
const GRENADE_TIME := 1.15


func aim(on: bool) -> void:
	aiming = on


func fire() -> void:
	if _action != "" or not _armed_now():
		return
	_fired = _clock
	_recoil = 1.0
	_flash()


func reload() -> void:
	if _action == "" and weapon == "rifle" and _armed_now():
		_start("reload")


func swap() -> void:
	if _action == "" and _armed_now():
		_swap_to = "pistol" if weapon == "rifle" else "rifle"
		_start("swap")


func melee() -> void:
	if _action == "" and weapon == "rifle" and _armed_now():
		_start("melee")


func throw_grenade() -> void:
	if _action == "" and weapon == "rifle" and _armed_now():
		_start("grenade")


func busy() -> bool:
	return _action != ""


func _start(a: String) -> void:
	_action = a
	_t = 0.0


## Whether the arms are on the weapon at all (not while crawling on hands and knees, getting up, or down).
func _armed_now() -> bool:
	if animator == null:
		return true
	if animator.override_state in ["downed", "death"]:
		return false
	return not (animator.mode in ["prone_down", "prone_up"])


# ---------------------------------------------------------------------------------------- setup
func _setup(sk: Skeleton3D) -> void:
	_started = true
	for b in ["spine_03", "head", "pelvis", "hand_l", "hand_r", "middle_01_l", "middle_01_r", "index_01_l",
			"index_01_r", "pinky_01_l", "pinky_01_r", "upperarm_l", "upperarm_r", "lowerarm_l", "lowerarm_r"]:
		_rest[b] = sk.get_bone_global_rest(sk.find_bone(b))
	rifle = _build_rifle()
	pistol = _build_pistol()
	_holder().get_parent().add_child(rifle)
	_holder().get_parent().add_child(pistol)
	_grenade = MeshInstance3D.new()
	var gm := SphereMesh.new()
	gm.radius = 0.035
	gm.height = 0.075
	_grenade.mesh = gm
	_grenade.material_override = _mat(Color(0.22, 0.27, 0.18))
	_grenade.visible = false
	_holder().get_parent().add_child(_grenade)


func _holder() -> Node3D:
	return (animator.get_parent() if animator else get_skeleton().get_parent()) as Node3D


func _mat(c: Color, rough := 0.6, metal := 0.3) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	m.roughness = rough
	m.metallic = metal
	return m


func _box(parent: Node3D, size: Vector3, pos: Vector3, mat: Material, rot := Vector3.ZERO) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = size
	mi.mesh = bm
	mi.position = pos
	mi.rotation_degrees = rot
	mi.material_override = mat
	parent.add_child(mi)
	return mi


func _cyl(parent: Node3D, r: float, length: float, pos: Vector3, mat: Material) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = r
	cm.bottom_radius = r
	cm.height = length
	mi.mesh = cm
	mi.position = pos
	mi.rotation_degrees = Vector3(90, 0, 0)       # along Z
	mi.material_override = mat
	parent.add_child(mi)
	return mi


func _build_rifle() -> Node3D:
	var r := Node3D.new()
	r.name = "Rifle"
	var metal := _mat(Color(0.13, 0.13, 0.14), 0.45, 0.7)
	var poly := _mat(Color(0.2, 0.19, 0.16), 0.8, 0.0)
	_box(r, Vector3(0.05, 0.075, 0.36), Vector3(0, 0.065, 0.10), metal)          # receiver
	_box(r, Vector3(0.058, 0.06, 0.24), Vector3(0, 0.06, 0.37), poly)            # handguard
	_cyl(r, 0.011, 0.18, Vector3(0, 0.07, 0.57), metal)                          # barrel
	_box(r, Vector3(0.045, 0.1, 0.25), Vector3(0, 0.035, -0.19), poly)           # stock
	_box(r, Vector3(0.03, 0.1, 0.045), Vector3(0, -0.02, 0.0), poly, Vector3(-18, 0, 0))   # pistol grip
	_box(r, Vector3(0.02, 0.012, 0.05), Vector3(0, 0.106, 0.06), metal)          # sight mount (below the tube)
	# a red-dot sight: an open tube on the sight line (you look through it when aiming) with the dot
	# at its front
	var tube := _cyl(r, 0.019, 0.12, Vector3(0, 0.13, 0.06), metal.duplicate())
	(tube.mesh as CylinderMesh).cap_top = false
	(tube.mesh as CylinderMesh).cap_bottom = false
	(tube.material_override as StandardMaterial3D).cull_mode = BaseMaterial3D.CULL_DISABLED
	var dot := MeshInstance3D.new()
	var dm := SphereMesh.new()
	dm.radius = 0.0012
	dm.height = 0.0024
	dot.mesh = dm
	var dmat := StandardMaterial3D.new()
	dmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	dmat.albedo_color = Color(1.0, 0.1, 0.05)
	dot.material_override = dmat
	dot.position = Vector3(0, 0.13, 0.115)
	r.add_child(dot)
	rifle_mag = Node3D.new()
	rifle_mag.name = "Mag"
	rifle_mag.position = RIFLE_MAG
	_box(rifle_mag, Vector3(0.028, 0.16, 0.065), Vector3(0, -0.07, 0.01), metal, Vector3(12, 0, 0))
	r.add_child(rifle_mag)
	return r


func _build_pistol() -> Node3D:
	var p := Node3D.new()
	p.name = "Pistol"
	var metal := _mat(Color(0.1, 0.1, 0.11), 0.4, 0.7)
	_box(p, Vector3(0.03, 0.035, 0.19), Vector3(0, 0.07, 0.065), metal)          # slide
	_box(p, Vector3(0.028, 0.11, 0.045), Vector3(0, 0.0, 0.0), metal, Vector3(-14, 0, 0))   # grip
	return p


# ------------------------------------------------------------------------------------------ poses
static func _frame(origin: Vector3, fwd: Vector3, up := Vector3.UP) -> Transform3D:
	var z := fwd.normalized()
	var y := (up - z * up.dot(z)).normalized()
	return Transform3D(Basis(y.cross(z), y, z), origin)


## A weapon placement given in the rest pose (skeleton space, character upright facing +Z), carried by
## the chest's turn from rest.
const LEVEL := 0.75   # how much of the chest's lean a carried weapon doesn't follow (see _carry)


## A carry pose (hip ready, sprint, reload, melee...): placed on the chest like _chest, but turned
## mostly with the body's heading rather than the chest's lean, so leaning into a crouch or a stride
## doesn't point the muzzle at the floor (or the sky).
func _carry(sk: Skeleton3D, grip: Vector3, fwd: Vector3, up := Vector3.UP) -> Transform3D:
	var g := sk.get_bone_global_pose(sk.find_bone("spine_03"))
	var r: Transform3D = _rest["spine_03"]
	var turn := (g.basis * r.basis.inverse()).orthonormalized()
	var o := g.origin + turn * (grip - r.origin)
	var f := turn * Vector3(0, 0, 1)
	var heading := Basis(Vector3.UP, atan2(f.x, f.z))
	var orient := Basis(turn.get_rotation_quaternion().slerp(heading.get_rotation_quaternion(), LEVEL))
	return _frame(o, orient * fwd, orient * up)
func _chest(sk: Skeleton3D, grip: Vector3, fwd: Vector3, up := Vector3.UP, bone := "spine_03") -> Transform3D:
	var g := sk.get_bone_global_pose(sk.find_bone(bone))
	var r: Transform3D = _rest[bone]
	var turn := (g.basis * r.basis.inverse()).orthonormalized()
	var o := g.origin + turn * (grip - r.origin)
	return _frame(o, turn * fwd, turn * up)


## The right eye (skeleton space), where it will be once the head has tipped onto the stock (_cheek,
## applied after the IK).
func _eye(sk: Skeleton3D) -> Vector3:
	var hg := sk.get_bone_global_pose(sk.find_bone("head"))
	var hturn: Basis = (hg.basis * (_rest["head"] as Transform3D).basis.inverse()).orthonormalized()
	return hg.origin + _cheek_turn(sk, _ads) * hturn * Vector3(-0.034, 0.075, 0.095)


## The held weapon's muzzle (world), for effects that start there.
func muzzle_global() -> Transform3D:
	var held := rifle if weapon == "rifle" else pistol
	if held == null:
		return Transform3D()
	return held.global_transform * Transform3D(Basis(), RIFLE_MUZZLE if weapon == "rifle" else PISTOL_MUZZLE)


## Aiming: the weapon along the aim, its sight just in front of the right eye.
func _ads_pose(sk: Skeleton3D, sight: Vector3, ahead: float) -> Transform3D:
	var eye := _eye(sk)
	var a := _aim_sk(sk)
	var t := _frame(Vector3.ZERO, a)
	t.origin = eye + a * ahead - t.basis * sight
	return t


func _aim_sk(sk: Skeleton3D) -> Vector3:
	var inv := sk.global_basis.orthonormalized().inverse()
	if aim_dir.length() > 0.01:
		return (inv * aim_dir).normalized()
	return (inv * _holder().global_basis.z).normalized()


## The in-hand weapon's placement for the current state (skeleton space), and the hands' jobs.
func _targets(sk: Skeleton3D) -> Dictionary:
	var out := {"weapon": Transform3D(), "lh": "weapon", "rh": "weapon", "lw": 1.0, "rw": 1.0}
	var loco: String = animator.loco_state if animator else "idle"
	var prone := loco in ["prone", "crawl"]
	var sprinting := loco == "sprint"
	var ready: Transform3D
	if weapon == "rifle":
		if prone:
			# the captured prone head faces the floor: the sight line runs just above the head instead
			var hd := sk.get_bone_global_pose(sk.find_bone("head")).origin
			var a := _aim_sk(sk)
			ready = _frame(Vector3.ZERO, a)
			ready.origin = hd + Vector3.UP * 0.1 + a * 0.16 + Vector3(-0.03, 0, 0) - ready.basis * RIFLE_SIGHT
		elif sprinting:
			ready = _carry(sk, Vector3(-0.11, 1.2, 0.25), Vector3(0.55, 0.5, 0.67), Vector3(0.3, 0.6, -0.6))
		elif shouldered:
			# in the shoulder, the sight 10 cm under the eye and 6 cm to its right: the rifle points
		# where you look without covering the middle of the view
			ready = _ads_pose(sk, RIFLE_SIGHT + Vector3(0.06, 0.1, -0.02), 0.07)
		else:
			ready = _carry(sk, Vector3(-0.12, 1.2, 0.16), Vector3(0.3, -0.25, 0.92))
		var ads := _ads_pose(sk, RIFLE_SIGHT, 0.07) if not prone else ready
		out.weapon = ready.interpolate_with(ads, _ads)
	else:
		if sprinting:
			ready = _carry(sk, Vector3(-0.06, 1.12, 0.24), Vector3(0.1, -0.75, 0.65))
		elif shouldered:
			ready = _ads_pose(sk, PISTOL_SIGHT + Vector3(0.0, 0.12, 0.0), 0.36)
		else:
			ready = _carry(sk, Vector3(-0.05, 1.16, 0.28), Vector3(0.05, -0.4, 0.91))
		var ads := _ads_pose(sk, PISTOL_SIGHT, 0.38)
		out.weapon = ready.interpolate_with(ads, _ads)
	var t := _t
	match _action:
		"reload":
			var cant := _carry(sk, Vector3(-0.09, 1.2, 0.18), Vector3(0.3, -0.1, 0.95), Vector3(-0.5, 0.87, 0))
			out.weapon = cant if t < RELOAD_TIME - 0.3 else out.weapon
			var well := (out.weapon as Transform3D) * Transform3D(Basis(), RIFLE_MAG + Vector3(0.02, -0.12, 0.01))
			var pouch := _chest(sk, Vector3(0.2, 0.93, 0.12), Vector3(0, -1, 0.15), Vector3(0, 0, 1), "pelvis")
			if t < 0.3:
				pass
			elif t < 0.6:
				out.lh = _wrist_at(well, Vector3(0, -0.2, 0.3), Vector3(-1, 0, 0))
			elif t < 1.0:
				out.lh = _wrist_at(pouch, Vector3(0, -1, 0.2), Vector3(-1, 0, 0))
			elif t < 1.45:
				out.lh = _wrist_at(well, Vector3(0, -0.2, 0.3), Vector3(-1, 0, 0))
			elif t < 1.7:
				out.lh = _wrist_at(well * Transform3D(Basis(), Vector3(0, 0.03, 0)), Vector3(0, 0.3, 0.9), Vector3(-1, 0, 0))
		"melee":
			var back := _carry(sk, Vector3(-0.1, 1.22, 0.06), Vector3(0.25, 0.08, 0.96))
			var jab := _carry(sk, Vector3(-0.08, 1.3, 0.34), Vector3(0.2, 0.04, 0.98))
			out.weapon = back if t < 0.2 else (jab if t < 0.38 else out.weapon)
		"grenade":
			# the rifle hangs from the left hand; the right fetches, cocks and throws
			var low := _carry(sk, Vector3(0.02, 1.2, 0.16), Vector3(0.25, -0.4, 0.88))
			out.weapon = low if t < 0.95 else out.weapon
			if t < 0.95:
				out.rh = "free"
				var chest := _chest(sk, Vector3(-0.02, 1.22, 0.22), Vector3(0, 0, 1))
				var cock := _chest(sk, Vector3(-0.3, 1.62, -0.2), Vector3(0, 0, 1))
				var throw := _chest(sk, Vector3(-0.1, 1.55, 0.55), Vector3(0, 0, 1))
				out.rh_pos = chest.origin if t < 0.3 else (cock.origin if t < 0.58 else throw.origin)
		"swap":
			var shoulder := _chest(sk, Vector3(-0.2, 1.42, 0.1), Vector3(0.25, 0.92, -0.3))
			var holster := _chest(sk, Vector3(-0.21, 0.95, 0.04), Vector3(0.0, -1, 0.12), Vector3(-1, 0, 0), "pelvis")
			out.lw = 0.0 if t < SWAP_TIME - 0.3 else 1.0
			if _swap_to == "pistol":
				if t < 0.35:
					out.weapon = shoulder
				elif t < 0.65:
					out.rh = "draw"
					out.rh_T = holster * _wrist_T(PISTOL_GRIP_R)
			else:
				if t < 0.3:
					out.weapon = holster
				elif t < 0.6:
					out.rh = "draw"
					var sl := _sling(sk)
					out.rh_T = sl * _wrist_T(RIFLE_GRIP_R)
				elif t < 0.75:
					out.weapon = shoulder
	if weapon == "pistol" and _action == "" and not aiming:
		out.lw = 0.0 if sprinting else 1.0
	return out


func _sling(sk: Skeleton3D) -> Transform3D:
	return _chest(sk, Vector3(-0.12, 1.28, -0.19), Vector3(0.42, 0.88, -0.2), Vector3(0.1, 0.2, -1))


## A wrist transform holding something at `grip` (a transform), fingers along `f` and palm facing `n`
## there (grip space).
func _wrist_at(grip: Transform3D, f: Vector3, n: Vector3) -> Transform3D:
	var fw := (grip.basis * f).normalized()
	var nw := (grip.basis * n).normalized()
	return Transform3D(_hand_frame(fw, nw), grip.origin - fw * 0.05)


## The wrist's placement in weapon space for a grip entry [wrist, fingers, palm].
static func _wrist_T(g: Array) -> Transform3D:
	var f: Vector3 = (g[1] as Vector3).normalized()
	var n: Vector3 = g[2]
	n = (n - f * n.dot(f)).normalized()
	return Transform3D(Basis(n, f, n.cross(f)), g[0])


## A frame from fingers f and palm normal n (columns: palm, fingers, third).
static func _hand_frame(f: Vector3, n: Vector3) -> Basis:
	f = f.normalized()
	n = (n - f * n.dot(f)).normalized()
	return Basis(n, f, n.cross(f))


# ------------------------------------------------------------------------------------ the update
func _process_modification() -> void:
	var sk := get_skeleton()
	if sk == null:
		return
	if not _started:
		_setup(sk)
	var dt := minf(get_process_delta_time() if is_inside_tree() else 0.016, 0.05)
	_clock += dt
	_look(sk)
	var armed := _armed_now()
	if _action != "":
		_t += dt
		_run_events()
	_ads = move_toward(_ads, 1.0 if (aiming and _action == "" and animator.loco_state != "sprint") else 0.0, dt * 5.0)
	eye_sk = _eye(sk)
	_recoil = maxf(_recoil - dt * 9.0, 0.0)
	var tg := _targets(sk)
	# how quickly the hands and the weapon move to a new place: a jab or a throw is quicker
	var rate: float = {"melee": 40.0, "grenade": 26.0, "swap": 18.0}.get(_action, 24.0)
	# The smoothing's frame: the chest for poses carried on the chest; the eye and the aim for a weapon
	# held up to the eye (shouldered or aiming), so it goes with the view and the head without lag.
	var loco: String = animator.loco_state if animator else "idle"
	var on_eye := (shouldered or aiming) and _action == "" and armed and not loco in ["sprint", "prone", "crawl"]
	_eye_w = move_toward(_eye_w, 1.0 if on_eye else 0.0, dt * 4.0)
	var frame := sk.get_bone_global_pose(sk.find_bone("spine_03"))
	if _eye_w > 0.0:
		frame = frame.interpolate_with(_frame(eye_sk, _aim_sk(sk)), smoothstep(0.0, 1.0, _eye_w))
	var held := rifle if weapon == "rifle" else pistol
	var cur := _filt(weapon, tg.weapon, rate, dt, frame)
	cur = _sway(sk, cur, dt, loco)
	if _recoil > 0.0:
		# the kick is quick on purpose, so it goes on after the smoothing
		var kick := sin(_recoil * PI) * _recoil
		cur = cur * Transform3D(Basis(Vector3.RIGHT, -0.06 * kick), Vector3(0, 0.004, -0.035 * kick))
	if weapon == "rifle":
		_rifle_T = cur
	else:
		_pistol_T = cur
	var grip_r: Array = RIFLE_GRIP_R if weapon == "rifle" else PISTOL_GRIP_R
	var grip_l: Array = support_grip if weapon == "rifle" else PISTOL_SUPPORT_L
	# the hands' targets
	var rh_target: Transform3D = cur * _wrist_T(grip_r)
	var rh_free := false
	if tg.rh == "free":
		rh_free = true
		var p: Vector3 = tg.rh_pos
		rh_target = Transform3D(_rh.basis, p)
	elif tg.rh == "draw":
		rh_target = tg.rh_T
	var lh_target: Transform3D = cur * _wrist_T(grip_l)
	if tg.lh is Transform3D:
		lh_target = tg.lh
	# A hand on the weapon is exactly on its grip (smoothing it again would let it slide about on the
	# weapon); the smoothing carries it to and from anywhere else (the pouch, a throw, the holster).
	var rh_grip: Transform3D = cur * _wrist_T(grip_r)
	var lh_grip: Transform3D = cur * _wrist_T(grip_l)
	_rh_on = move_toward(_rh_on, 1.0 if tg.rh == "weapon" else 0.0, dt * 4.0)
	_lh_on = move_toward(_lh_on, 0.0 if tg.lh is Transform3D else 1.0, dt * 4.0)
	_rh = _filt("rh", rh_target, rate, dt, frame).interpolate_with(rh_grip, smoothstep(0.0, 1.0, _rh_on))
	_lh = _filt("lh", lh_target, rate, dt, frame).interpolate_with(lh_grip, smoothstep(0.0, 1.0, _lh_on))
	_lw = move_toward(_lw, (float(tg.lw) if armed else 0.0), dt * 3.0)
	_rw = move_toward(_rw, (1.0 if armed else 0.0), dt * 3.0)
	var turn := _chest_turn(sk)
	# the IK weights ease in and out (a linear ramp starts and stops the arm with a jolt)
	_solve_arm(sk, "r", _rh, turn * Vector3(-1, -0.7, -0.35), smoothstep(0.0, 1.0, _rw), not rh_free)
	_solve_arm(sk, "l", _lh, turn * support_pole, smoothstep(0.0, 1.0, _lw), true)
	if _ads > 0.01 and _rw > 0.5:
		_cheek(sk, _ads)
	# where the weapons are drawn
	var xf := sk.global_transform
	var in_hand_T := _palm_now(sk, "r") * _wrist_T(grip_r).affine_inverse()
	var weapon_T: Transform3D = in_hand_T if tg.rh == "weapon" else cur
	if weapon == "rifle":
		rifle.global_transform = xf * weapon_T
		pistol.global_transform = xf * _chest(sk, Vector3(-0.21, 0.95, 0.04), Vector3(0, -1, 0.12), Vector3(-1, 0, 0), "pelvis")
	else:
		pistol.global_transform = xf * weapon_T
		rifle.global_transform = xf * _sling(sk)
	var downed: bool = animator != null and animator.override_state == "downed"
	if _rifle_at == "sling" or (downed and weapon == "rifle"):
		rifle.global_transform = xf * _sling(sk)
	if downed and weapon == "pistol":
		pistol.global_transform = xf * _chest(sk, Vector3(-0.21, 0.95, 0.04), Vector3(0, -1, 0.12), Vector3(-1, 0, 0), "pelvis")
	if _pistol_at == "holster" and weapon != "pistol":
		pistol.global_transform = xf * _chest(sk, Vector3(-0.21, 0.95, 0.04), Vector3(0, -1, 0.12), Vector3(-1, 0, 0), "pelvis")
	if _mag_at == "hand":
		rifle_mag.global_transform = xf * _palm_now(sk, "l") * Transform3D(Basis(), Vector3(0.02, 0.07, 0.0))
	else:
		rifle_mag.transform = Transform3D(Basis(), RIFLE_MAG)
	if _grenade.visible:
		_grenade.global_transform = xf * _palm_now(sk, "r") * Transform3D(Basis(), Vector3(0.035, 0.07, 0.0))
	state = _state_name()


func _chest_turn(sk: Skeleton3D) -> Basis:
	var g := sk.get_bone_global_pose(sk.find_bone("spine_03"))
	return (g.basis * (_rest["spine_03"] as Transform3D).basis.inverse()).orthonormalized()


func _state_name() -> String:
	if not _armed_now():
		return ""
	match _action:
		"reload":
			return "reload"
		"swap":
			return "swap weapon"
		"melee", "grenade":
			return "melee / grenade"
	if _clock - _fired < 0.14:
		return "firing"
	return "aiming" if _ads > 0.5 else "hip ready"


## Timeline events: magazines, weapons changing hands, the grenade leaving.
func _run_events() -> void:
	match _action:
		"reload":
			if _t >= 0.6 and _mag_at == "rifle" and _t < 1.0:
				_mag_at = "hand"
			if _t >= 0.98 and _t < 1.0 + 0.05:
				_drop_mag()
			if _t >= 1.62 and _mag_at == "hand":
				_mag_at = "rifle"
			if _t >= RELOAD_TIME:
				_action = ""
		"melee":
			if _t >= MELEE_TIME:
				_action = ""
		"grenade":
			if _t >= 0.22 and _t < 0.6 and not _grenade.visible:
				_grenade.visible = true
			if _t >= 0.66 and _grenade.visible:
				_grenade.visible = false
				_throw()
			if _t >= GRENADE_TIME:
				_action = ""
		"swap":
			if _swap_to == "pistol":
				if _t >= 0.35 and _rifle_at == "hand":
					_rifle_at = "sling"
				if _t >= 0.65 and weapon == "rifle":
					weapon = "pistol"
					_pistol_at = "hand"
					_flt.erase("pistol")
			else:
				if _t >= 0.3 and _pistol_at == "hand":
					_pistol_at = "holster"
				if _t >= 0.6 and weapon == "pistol":
					weapon = "rifle"
					_rifle_at = "hand"
					_flt.erase("rifle")
			if _t >= SWAP_TIME:
				_action = ""


## Follows `target` through three first-order stages in a row, in the chest's frame: the hands and
## the weapon go with the body at once, and a change of target (a new pose in a reload, a swap, a
## throw) is reached along a smooth, bell-shaped speed instead of starting at full speed in one
## frame. `rate` is each stage's rate (1/s); the whole lags about 3/rate. Small steps keep the
## stages accurate at any frame rate.
func _filt(key: String, target: Transform3D, rate: float, dt: float, frame: Transform3D) -> Transform3D:
	var local := frame.affine_inverse() * target
	var st: Array = _flt.get(key, [])
	if st.is_empty():
		st = [local, local, local]
		_flt[key] = st
	var steps := 4
	var k := 1.0 - exp(-dt / steps * rate)
	for i in steps:
		st[0] = (st[0] as Transform3D).interpolate_with(local, k)
		st[1] = (st[1] as Transform3D).interpolate_with(st[0], k)
		st[2] = (st[2] as Transform3D).interpolate_with(st[1], k)
	return frame * (st[2] as Transform3D)


# ------------------------------------------------------------------------------------------- IK
## Two-bone IK for one arm: the wrist to `target` (position and hand frame), the elbow toward `pole`,
## weighted against the animation by w. `set_hand`: also turn the hand to the target's frame.
func _solve_arm(sk: Skeleton3D, side: String, target: Transform3D, pole: Vector3, w: float, set_hand: bool) -> void:
	if w <= 0.001:
		return
	var ua := sk.find_bone("upperarm_" + side)
	var la := sk.find_bone("lowerarm_" + side)
	var ha := sk.find_bone("hand_" + side)
	# Near the edge of reach the collarbone rolls forward (the shoulder comes toward the target).
	var cl := sk.find_bone("clavicle_" + side)
	var gc := sk.get_bone_global_pose(cl)
	var sh := sk.get_bone_global_pose(ua).origin
	var reach := sh.distance_to(sk.get_bone_global_pose(la).origin) + sk.get_bone_global_pose(la).origin.distance_to(sk.get_bone_global_pose(ha).origin)
	var need := sh.distance_to(target.origin)
	if need > 0.9 * reach:
		var ang := clampf((need - 0.9 * reach) / 0.12, 0.0, 1.0) * 0.38 * w
		var from := (sh - gc.origin).normalized()
		var to := (target.origin - gc.origin).normalized()
		var ax := from.cross(to)
		if ax.length() > 1e-4:
			gc.basis = Basis(ax.normalized(), minf(ang, from.angle_to(to))) * gc.basis
			sk.set_bone_global_pose(cl, gc)
	var gu := sk.get_bone_global_pose(ua)
	var gl := sk.get_bone_global_pose(la)
	var gh := sk.get_bone_global_pose(ha)
	var S := gu.origin
	var E0 := gl.origin
	var W0 := gh.origin
	var l1 := S.distance_to(E0)
	var l2 := E0.distance_to(W0)
	var T := W0.lerp(target.origin, w)
	var d := clampf(S.distance_to(T), absf(l1 - l2) + 0.001, l1 + l2 - 0.001)
	var u := (T - S).normalized()
	var p := (pole - u * pole.dot(u))
	if p.length() < 1e-4:
		p = (E0 - S) - u * (E0 - S).dot(u)
	p = p.normalized()
	var a := (l1 * l1 - l2 * l2 + d * d) / (2.0 * d)
	var h := sqrt(maxf(l1 * l1 - a * a, 0.0))
	var E := S + u * a + p * h
	var W := S + u * d
	# Both arm bones from the elbow's hinge: each bone along its segment, its hinge axis across the
	# arm's plane, as the captured motion always has it (turning each bone the shortest way instead
	# kept whatever roll the clip had, twisting the elbow and the wrist).
	var n := (E - S).cross(W - E)
	if n.length() < 1e-5:
		n = u.cross(p)
	n = n.normalized()
	var hinge_u := Vector3(0.89, 0.0, 0.45 if side == "l" else -0.45).normalized()
	var hinge_l := Vector3(0.99, 0.0, 0.16 if side == "l" else -0.16).normalized()
	var old_ub := gu.basis
	gu.basis = _bone_frame((E - S).normalized(), n, hinge_u).scaled_local(gu.basis.get_scale())
	sk.set_bone_global_pose(ua, gu)
	var lb := _bone_frame((W - E).normalized(), n, hinge_l)
	var hb := gu.basis * old_ub.inverse() * gh.basis
	if set_hand:
		var want := _hand_basis(side, target.basis)
		hb = Basis(hb.get_rotation_quaternion().slerp(want.get_rotation_quaternion(), w))
	# The hand's twist about the forearm (pronation, supination) is shared: half rolls the forearm,
	# half stays at the wrist. With no twist bones the skin otherwise wrings at the wrist alone.
	var rest_rel := (_rest["lowerarm_" + side] as Transform3D).basis.inverse() * (_rest["hand_" + side] as Transform3D).basis
	var dq := (lb.inverse() * hb.orthonormalized() * rest_rel.inverse()).get_rotation_quaternion()
	var tw := Quaternion(0.0, dq.y, 0.0, dq.w).normalized()          # the twist about the bone's own Y
	var twist := 2.0 * atan2(tw.y, tw.w)
	twist = wrapf(twist, -PI, PI)
	lb = lb * Basis(Vector3.UP, clampf(twist * 0.5, -deg_to_rad(60.0), deg_to_rad(60.0)))
	gl.basis = lb.scaled_local(gl.basis.get_scale())
	gl.origin = E
	sk.set_bone_global_pose(la, gl)
	sk.set_bone_global_pose(ha, Transform3D(hb, W))
	if set_hand:
		_curl(sk, side, target.basis, w)


## A bone's basis with its own Y along `along` and its local `hinge` axis along `n` (n across `along`).
static func _bone_frame(along: Vector3, n: Vector3, hinge: Vector3) -> Basis:
	var local := Basis(hinge, Vector3.UP, hinge.cross(Vector3.UP))
	var world := Basis(n, along, n.cross(along))
	return world * local.inverse()


## The hand's palm frame at rest (columns palm normal, fingers, third), skeleton space.
func _rest_palm(side: String) -> Basis:
	var r: Transform3D = _rest["hand_" + side]
	var fingers := ((_rest["middle_01_" + side] as Transform3D).origin - r.origin).normalized()
	var across := (_rest["index_01_" + side] as Transform3D).origin - (_rest["pinky_01_" + side] as Transform3D).origin
	var n := fingers.cross(across).normalized() * (1.0 if side == "l" else -1.0)
	return _hand_frame(fingers, n)


## The hand bone's basis that puts its fingers and palm along the frame `f` (columns palm, fingers).
func _hand_basis(side: String, f: Basis) -> Basis:
	return (f * _rest_palm(side).inverse()) * (_rest["hand_" + side] as Transform3D).basis


## Where the hand is now, as a palm frame at the wrist (the frame the grips are given in).
func _palm_now(sk: Skeleton3D, side: String) -> Transform3D:
	var g := sk.get_bone_global_pose(sk.find_bone("hand_" + side))
	var turn := g.basis.orthonormalized() * (_rest["hand_" + side] as Transform3D).basis.orthonormalized().inverse()
	return Transform3D(turn * _rest_palm(side), g.origin)


## Curl the fingers round the grip: each joint turns toward the palm.
func _curl(sk: Skeleton3D, side: String, frame: Basis, w: float) -> void:
	var hb := sk.get_bone_global_pose(sk.find_bone("hand_" + side)).basis
	var axis_world := (frame.y.cross(frame.x)).normalized()     # turns the fingers toward the palm
	if side == "l":
		# The support thumb lies forward along the handguard, beside the fingers (left splayed out
		# from the palm, as the clips leave it, it stood straight up past the rifle).
		var t1 := sk.find_bone("thumb_01_l")
		var t2 := sk.find_bone("thumb_02_l")
		if t1 >= 0 and t2 >= 0:
			var g1 := sk.get_bone_global_pose(t1)
			var cur_dir := (sk.get_bone_global_pose(t2).origin - g1.origin).normalized()
			var want := (frame.y * 0.85 + frame.x * 0.35).normalized()     # forward, a little into the grip
			var turn := Quaternion(cur_dir, cur_dir.slerp(want, 0.8 * w).normalized())
			g1.basis = Basis(turn) * g1.basis
			sk.set_bone_global_pose(t1, g1)
	var axis_h := hb.inverse() * axis_world
	for f in ["index", "middle", "ring", "pinky", "thumb"]:
		var q := Basis()
		var angles := [0.75, 0.95, 0.6] if f != "thumb" else [0.15, 0.35, 0.25]
		for i in 3:
			var b := sk.find_bone("%s_0%d_%s" % [f, i + 1, side])
			if b < 0:
				continue
			var lb := sk.get_bone_pose_rotation(b)
			q = q * Basis(lb)
			var a := (q.inverse() * axis_h).normalized()
			sk.set_bone_pose_rotation(b, lb * Quaternion(a, angles[i] * w))


## The sway (see `sway`), about the eye along the aim, so it reads the same however you hold it.
func _sway(sk: Skeleton3D, cur: Transform3D, dt: float, loco: String) -> Transform3D:
	var aim := _aim_sk(sk)
	# trail a turn of the view: the weapon lags the aim a little, then catches up
	if _last_aim != Vector3.ZERO and dt > 0.0:
		var yaw := atan2(aim.x, aim.z) - atan2(_last_aim.x, _last_aim.z)
		yaw = wrapf(yaw, -PI, PI)
		var pitch := asin(clampf(aim.y, -1, 1)) - asin(clampf(_last_aim.y, -1, 1))
		var want := Vector2(clampf(-yaw / dt * 0.02, -0.045, 0.045), clampf(-pitch / dt * 0.02, -0.045, 0.045))
		_sway_trail = _sway_trail.lerp(want, 1.0 - exp(-dt * 12.0))
	_last_aim = aim
	var k := sway * lerpf(1.0, 0.25, _ads)
	if k <= 0.0 or loco in ["prone", "crawl"] or (animator and animator.override_state != ""):
		return cur
	var spd: float = animator.speed if animator else 0.0
	var m := clampf(spd / 1.5, 0.0, 1.5)
	_sway_phase += dt * TAU * (0.8 + 0.4 * spd)               # a stride: two steps
	var t := _clock
	var off := Vector3(0.004 * m * sin(_sway_phase),                                  # side to side
			-0.003 * m * (1.0 - cos(2.0 * _sway_phase)) + 0.0015 * sin(t * TAU * 0.25),  # the steps, breathing
			0.0)
	var rot := Basis(Vector3(0, 0, 1), deg_to_rad(0.8) * m * sin(_sway_phase))       # a slight roll
	rot = Basis(Vector3(1, 0, 0), deg_to_rad(0.3) * sin(t * TAU * 0.25) + _sway_trail.y) * rot
	rot = Basis(Vector3(0, 1, 0), _sway_trail.x) * rot
	var e := _frame(eye_sk, aim)
	var q := Quaternion().slerp(rot.get_rotation_quaternion(), k)
	return e * Transform3D(Basis(q), off * k) * e.affine_inverse() * cur


## The look bend (look_pitch), shared out from the upper back to the head about the body's side-to-side
## axis. Not lying down, crawling, falling or going down (the clips there own the head).
func _look(sk: Skeleton3D) -> void:
	if absf(look_pitch) < 0.001 or animator == null:
		return
	if animator.override_state != "" or animator.mode != "ground" or animator.loco_state in ["prone", "crawl"]:
		return
	var p := clampf(look_pitch, deg_to_rad(-70.0), deg_to_rad(80.0))
	var axis := (_chest_turn(sk) * Vector3(1, 0, 0)).normalized()
	for b in LOOK_SHARE:
		var bi := sk.find_bone(b)
		if bi < 0:
			continue
		var g := sk.get_bone_global_pose(bi)
		g.basis = Basis(axis, p * float(LOOK_SHARE[b])) * g.basis
		sk.set_bone_global_pose(bi, g)


## Cheek on the stock: the head tips down and toward the right shoulder a little.
func _cheek(sk: Skeleton3D, w: float) -> void:
	var hb := sk.find_bone("head")
	var g := sk.get_bone_global_pose(hb)
	g.basis = _cheek_turn(sk, w) * g.basis
	sk.set_bone_global_pose(hb, g)


func _cheek_turn(sk: Skeleton3D, w: float) -> Basis:
	var turn := _chest_turn(sk)
	return Basis(turn * Vector3(0, 0, 1), deg_to_rad(9.0 * w)) * Basis(turn * Vector3(1, 0, 0), deg_to_rad(7.0 * w))


## Let go: the weapon in hand falls as a physics body (death).
func drop() -> void:
	var held := rifle if weapon == "rifle" else pistol
	if held == null or held.get_parent() is RigidBody3D:
		return
	var root := _holder().get_parent()
	var body := RigidBody3D.new()
	body.collision_layer = 0
	body.collision_mask = 1
	body.mass = 3.5 if weapon == "rifle" else 0.9
	var cs := CollisionShape3D.new()
	var bs := BoxShape3D.new()
	bs.size = Vector3(0.06, 0.12, 0.85) if weapon == "rifle" else Vector3(0.03, 0.12, 0.2)
	cs.shape = bs
	cs.position = Vector3(0, 0.05, 0.15)
	body.add_child(cs)
	root.add_child(body)
	body.global_transform = held.global_transform
	held.reparent(body)
	held.transform = Transform3D()
	active = false


# ------------------------------------------------------------------------------ effects in the world
func _flash() -> void:
	var held := rifle if weapon == "rifle" else pistol
	var muzzle := held.global_transform * (RIFLE_MUZZLE if weapon == "rifle" else PISTOL_MUZZLE)
	var fwd := held.global_basis.z.normalized()
	var root := _holder().get_parent()
	var light := OmniLight3D.new()
	light.light_color = Color(1.0, 0.75, 0.4)
	light.light_energy = 6.0
	light.omni_range = 3.0
	root.add_child(light)
	light.global_position = muzzle + fwd * 0.05
	var flash := MeshInstance3D.new()
	var sm := SphereMesh.new()
	sm.radius = 0.045
	sm.height = 0.14
	flash.mesh = sm
	var fm := StandardMaterial3D.new()
	fm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	fm.albedo_color = Color(1.0, 0.85, 0.45)
	flash.material_override = fm
	root.add_child(flash)
	flash.global_position = muzzle + fwd * 0.07
	var tracer := MeshInstance3D.new()
	var tb := BoxMesh.new()
	tb.size = Vector3(0.012, 0.012, 12.0)
	tracer.mesh = tb
	var tm := StandardMaterial3D.new()
	tm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	tm.albedo_color = Color(1.0, 0.9, 0.5)
	tracer.material_override = tm
	root.add_child(tracer)
	tracer.global_transform = Transform3D(_frame(Vector3.ZERO, fwd).basis, muzzle + fwd * 6.5)
	for n in [light, flash, tracer]:
		get_tree().create_timer(0.06).timeout.connect(n.queue_free)
	# a spent case out of the right side
	var case := RigidBody3D.new()
	case.collision_layer = 0
	case.collision_mask = 1
	case.mass = 0.01
	var cs := CollisionShape3D.new()
	var cb := BoxShape3D.new()
	cb.size = Vector3(0.01, 0.01, 0.03)
	cs.shape = cb
	case.add_child(cs)
	_box(case, Vector3(0.01, 0.01, 0.03), Vector3.ZERO, _mat(Color(0.75, 0.6, 0.25), 0.3, 0.9))
	root.add_child(case)
	case.global_position = held.global_transform * Vector3(-0.04, 0.08, 0.12)
	case.linear_velocity = -held.global_basis.x * 2.2 + Vector3.UP * 1.2
	get_tree().create_timer(3.0).timeout.connect(case.queue_free)


func _drop_mag() -> void:
	var root := _holder().get_parent()
	var body := RigidBody3D.new()
	body.collision_layer = 0
	body.collision_mask = 1
	body.mass = 0.4
	var cs := CollisionShape3D.new()
	var bs := BoxShape3D.new()
	bs.size = Vector3(0.03, 0.16, 0.065)
	cs.shape = bs
	body.add_child(cs)
	_box(body, Vector3(0.028, 0.16, 0.065), Vector3.ZERO, _mat(Color(0.13, 0.13, 0.14), 0.45, 0.7))
	root.add_child(body)
	body.global_transform = rifle_mag.global_transform
	get_tree().create_timer(6.0).timeout.connect(body.queue_free)


func _throw() -> void:
	var root := _holder().get_parent()
	var body := RigidBody3D.new()
	body.collision_layer = 0
	body.collision_mask = 1
	body.mass = 0.4
	var cs := CollisionShape3D.new()
	var ss := SphereShape3D.new()
	ss.radius = 0.035
	cs.shape = ss
	body.add_child(cs)
	var mi := MeshInstance3D.new()
	mi.mesh = _grenade.mesh
	mi.material_override = _grenade.material_override
	body.add_child(mi)
	root.add_child(body)
	body.global_position = _grenade.global_position
	var fwd := _holder().global_basis.z.normalized()
	body.linear_velocity = fwd * 9.0 + Vector3.UP * 4.0
	body.angular_velocity = _holder().global_basis.x * 8.0
	grenade_thrown.emit(body)
