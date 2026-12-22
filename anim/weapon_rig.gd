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
var _contact_T := Transform3D()     # skeleton space -> the held rifle's frame, for the finger contact
var _contact_r := false
var _contact_l := false
var _solid_inv := []
var _blade_w := 0.0                # 0..1: the rifle up in the shoulder (the chest turned, see _blade)
var _prone_w := 0.0
var relax_hands := true
var relax_support := true
var prone_grip: Array = RIFLE_PRONE_L       # the support hand's grip prone            # settle the hands on their grips where the wrists are easiest (see _relax_grip)
var _grip_last := {}
var _tips := {}                    # each hand's finger joints and tips as last closed, in the rifle's frame
var _elbow_p := {}                 # the eased elbow swivel and grip turn per arm (see _elbow_dir, _relax_grip)
var grip_r_now: Array = RIFLE_GRIP_R   # the grips as settled this frame
var grip_l_now: Array = RIFLE_FORE_L
var _push_want := 0.0
var _body_tick := 0
var _push := 0.0                   # how far the rifle is slid forward to keep it out of the chest
var _body_pts := []                # chest and collar skin points [bind slots, weights, vertex] (see _off_body)
var _body_binds := []              # [bone, bind pose] for each slot
var _body_mesh: MeshInstance3D                # 0..1: lying prone (the support hand comes back along the shroud)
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
# The LC-20C (weapons/lc20c.glb): the bore on y 0.0595, the shroud round it 6.4 cm across from z -0.163 (the
# stock's front) to the muzzle brake at 0.548; the pistol grip 5 cm wide, raked 19 degrees, its top at the
# origin; the magazine in front of it; the optic (a sensor that feeds the helmet: its back face is a
# status screen, not an eyepiece) on a riser on top, 0.153 at its highest.
const RIFLE_SCENE := preload("res://weapons/lc20c.glb")
# The right hand on the pistol grip: the web high on its back, the palm along its right side, the knuckles at
# its front edge (found by search on the skinned mesh: the palm and fingers on the grip, not into it).
const RIFLE_GRIP_R := [Vector3(-0.0690, -0.0294, -0.1080), Vector3(0.0993, -0.0174, 0.9949), Vector3(0.9801, -0.1712, -0.1008)]   # wrist, fingers, palm
# The support hand on the shroud (6.4 cm across, its axis at y 0.0595): the palm cupped under its lower left
# side (55 degrees round from underneath), the fingers 50 degrees across it, closing round under it to the
# right side (see _curl), the thumb along the left. Prone (RIFLE_PRONE_L) the hand is back by the magazine
# and further under (15 degrees round), so the elbow rests on the floor.
const RIFLE_FORE_L := [Vector3(0.0743, 0.0636, 0.2514), Vector3(-0.4394, -0.6275, 0.6428), Vector3(-0.8192, 0.5736, -0.0000)]
const RIFLE_PRONE_L := [Vector3(0.0459, 0.0040, 0.1080), Vector3(-0.4830, -0.1294, 0.8660), Vector3(-0.2588, 0.9659, -0.0000)]
# Aiming you don't look through or over the optic: it feeds the helmet, which draws the reticle; the rifle
# comes into the shoulder pocket (AIM_POCKET). RIFLE_SIGHT is where the view-model rifle (when the body isn't
# drawn in first person) is held 7 cm in front of the eye: the optic's top 6.5 cm under it, 3.5 cm right.
const RIFLE_SIGHT := Vector3(0.035, 0.218, -0.068)
const RIFLE_OPTIC_TOP := Vector3(0, 0.153, -0.068)
const RIFLE_BUTT := Vector3(0, 0.03, -0.291)        # the middle of the butt plate
# What the fingers close on (weapon frame): rounded boxes [centre/orientation, half size, rounding]. A finger
# joint curls toward the palm until the finger meets one of them; the head and arms keep off them too.
const GRIP_RAKE := 0.3316     # the pistol grip's rake, 19 degrees
const FINGER_RADIUS := 0.011  # from a finger's bone line to its skin (measured on the mesh, with a little to spare)
var RIFLE_SOLIDS := [
	[Transform3D(Basis(), Vector3(0, 0.0595, 0.1745)), Vector3(0.032, 0.032, 0.3375), 0.008],    # shroud
	[Transform3D(Basis(), Vector3(0, 0.0891, 0.2695)), Vector3(0.0369, 0.0138, 0.2075), 0.003],  # fins
	[Transform3D(Basis(Vector3.RIGHT, GRIP_RAKE), Vector3(0, -0.034, -0.0367)), Vector3(0.025, 0.065, 0.021), 0.01],   # pistol grip
	[Transform3D(Basis(), Vector3(0, -0.0153, 0.0714)), Vector3(0.017, 0.0798, 0.009), 0.003],   # magazine
	[Transform3D(Basis(), Vector3(0, 0.0065, 0.0715)), Vector3(0.0256, 0.037, 0.0175), 0.004],   # magazine well
	[Transform3D(Basis(), Vector3(0, 0.0305, -0.227)), Vector3(0.0322, 0.061, 0.064), 0.006],    # stock
	[Transform3D(Basis(), Vector3(0, 0.1382, -0.023)), Vector3(0.018, 0.015, 0.065), 0.004],     # optic
	[Transform3D(Basis(), Vector3(0, 0.109, -0.018)), Vector3(0.016, 0.0142, 0.05), 0.003],      # riser
]
# Prone with the rifle the chest comes down this much (the captured prone is propped up on straight arms;
# on the elbows, with the hands on a rifle at the shoulder, the elbows couldn't reach the floor).
const PRONE_CHEST_DROP := 0.105
const PRONE_TURN := 0.35
const ELBOW_RADIUS := 0.04
# With the rifle in the shoulder the chest turns this far to the right (the left shoulder forward, the
# head still facing the aim): squared up, the left hand couldn't reach the shroud with the butt in the
# right shoulder.
const BLADE := 0.5
const MAX_PUSH := 0.12     # the most the rifle is slid forward off the chest
const BLADE_SHARE := {"spine_01": 0.3, "spine_02": 0.35, "spine_03": 0.35, "neck_01": -0.5, "head": -0.5}
# Where the butt plate sits from the right shoulder joint (forward along the aim, in toward the chest, up),
# found on the skinned mesh: in the pocket in front of the shoulder, touching it, not into the collarbone,
# the neck or the arm.
const AIM_POCKET := Vector3(0.15, 0.02, 0.0)
const PRONE_POCKET := Vector3(0.08, 0.02, 0.0)
const RIFLE_MAG := Vector3(0, 0.0645, 0.0714)      # the top of the magazine
const RIFLE_MUZZLE := Vector3(0, 0.0595, 0.548)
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
	# The LC-20C coilgun (weapons/lc20c.glb, exported from weapons/source/LC-20C_rifle.blend by
	# weapons/tools/export_lc20c.py already in this frame): one mesh for the rifle, one for the magazine.
	var r := (RIFLE_SCENE.instantiate() as Node3D)
	r.name = "Rifle"
	var mag_mesh := r.find_child("LC20C_Mag", true, false) as MeshInstance3D
	rifle_mag = Node3D.new()
	rifle_mag.name = "Mag"
	rifle_mag.position = RIFLE_MAG
	r.add_child(rifle_mag)
	mag_mesh.owner = null
	mag_mesh.get_parent().remove_child(mag_mesh)
	mag_mesh.transform = Transform3D()
	rifle_mag.add_child(mag_mesh)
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
## The rifle with its butt in the right shoulder pocket, along the aim. `at`: the butt plate's middle from
## the shoulder joint: forward along the aim, in toward the chest, up.
func _pocket(sk: Skeleton3D, at: Vector3) -> Transform3D:
	var sh := _sh_sk
	var ch := sk.get_bone_global_pose(sk.find_bone("spine_03")).origin
	var a := _aim_sk(sk)
	var med := ch - sh
	med = med - a * med.dot(a)
	med.y = 0.0
	med = med.normalized() if med.length() > 0.001 else Vector3.ZERO
	var t := _frame(Vector3.ZERO, a)
	t.origin = sh + a * at.x + med * at.y + Vector3.UP * at.z - t.basis * RIFLE_BUTT
	return t


func _ads_pose(sk: Skeleton3D, sight: Vector3, ahead: float) -> Transform3D:
	var eye := _eye(sk)
	var a := _aim_sk(sk)
	var t := _frame(Vector3.ZERO, a)
	t.origin = eye + a * ahead - t.basis * sight
	return t


## The right shoulder as the rifle goes with it: the eye's place plus the shoulder's offset from it, with
## that offset eased (~0.3 s). A shouldered rifle moves with the head: the walk clip's shoulders roll
## and bob a few centimetres against the head every stride, and a rifle anchored to the shoulder
## itself danced about in front of the eye.
var _sh_sk := Vector3.ZERO
var _sh_off := Vector3.INF
func _shoulder_update(sk: Skeleton3D, dt: float) -> void:
	var sh := sk.get_bone_global_pose(sk.find_bone("upperarm_r")).origin
	var f := _frame(Vector3.ZERO, _aim_sk(sk)).basis
	var local := f.inverse() * (sh - eye_sk)
	if _sh_off == Vector3.INF or _sh_off.distance_to(local) > 0.25:
		_sh_off = local      # (the first frame, or a jump: a teleport, getting up)
	# (slow while aiming, when the view must be steadiest; quicker at the hip, so the upper arm swaying
	# with the idle doesn't push into the stock)
	_sh_off = _sh_off.lerp(local, 1.0 - exp(-dt * lerpf(10.0, 3.0, _ads)))
	_sh_sk = eye_sk + f * _sh_off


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
			# the butt in the right shoulder pocket, the rifle along the aim: the elbows down on the floor
			# instead of reaching out past the head
			ready = _pocket(sk, PRONE_POCKET)
		elif sprinting:
			ready = _carry(sk, Vector3(-0.15, 1.2, 0.28), Vector3(0.55, 0.5, 0.67), Vector3(0.3, 0.6, -0.6))
		elif shouldered:
			# in the shoulder pocket, pointing where you look, a little lower than aiming
			ready = _pocket(sk, AIM_POCKET + Vector3(0, -0.02, -0.03))
		else:
			# (5 cm further right than the chest's middle line, the butt clears the chest)
			ready = _carry(sk, Vector3(-0.17, 1.2, 0.18), Vector3(0.3, -0.25, 0.92))
		# aiming: the butt in the shoulder pocket, the rifle along your view (you don't look through or
		# over the optic: it feeds the helmet's reticle)
		var ads := _pocket(sk, AIM_POCKET) if not prone else ready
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
			var cant := _carry(sk, Vector3(-0.14, 1.2, 0.2), Vector3(0.3, -0.1, 0.95), Vector3(-0.5, 0.87, 0))
			out.weapon = cant if t < RELOAD_TIME - 0.3 else out.weapon
			var well := (out.weapon as Transform3D) * Transform3D(Basis(), RIFLE_MAG + Vector3(0.045, -0.12, 0.01))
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
	var lying: bool = animator != null and animator.loco_state in ["prone", "crawl"] and animator.override_state == ""
	_prone_w = move_toward(_prone_w, 1.0 if lying and armed and weapon == "rifle" else 0.0, dt * 3.0)
	_prone_chest(sk)
	var up: bool = (shouldered or aiming) and armed and weapon == "rifle" and _action == "" and not lying and animator != null \
			and animator.loco_state != "sprint" and animator.override_state == "" and animator.mode == "ground"
	_blade_w = move_toward(_blade_w, 1.0 if up else 0.0, dt * 3.0)
	_blade(sk)
	if _action != "":
		_t += dt
		_run_events()
	_ads = move_toward(_ads, 1.0 if (aiming and _action == "" and animator.loco_state != "sprint") else 0.0, dt * 5.0)
	eye_sk = _eye(sk)
	_shoulder_update(sk, dt)
	_recoil = maxf(_recoil - dt * 9.0, 0.0)
	var tg := _targets(sk)
	# how quickly the hands and the weapon move to a new place: a jab or a throw is quicker
	var rate: float = {"melee": 40.0, "grenade": 26.0, "swap": 18.0}.get(_action, 24.0)
	# The smoothing's frame: the chest for poses carried on the chest; the shoulder (rifle) or the eye
	# (pistol) and the aim for a weapon held up (shouldered, aiming, prone), so it goes with them without lag.
	var loco: String = animator.loco_state if animator else "idle"
	var on_eye := (shouldered or aiming) and _action == "" and armed and not loco in ["sprint", "prone", "crawl"]
	_eye_w = move_toward(_eye_w, 1.0 if on_eye else 0.0, dt * 4.0)
	var frame := sk.get_bone_global_pose(sk.find_bone("spine_03"))
	if _eye_w > 0.0:
		# the rifle sits in the shoulder: smoothed in the shoulder's frame along the aim (in the eye's, the
		# head's sway against the chest walked the butt in and out of it); the pistol is held to the eye
		var anchor := _sh_sk if weapon == "rifle" else eye_sk
		frame = frame.interpolate_with(_frame(anchor, _aim_sk(sk)), smoothstep(0.0, 1.0, _eye_w))
	if _prone_w > 0.0:
		frame = frame.interpolate_with(_frame(_sh_sk, _aim_sk(sk)), smoothstep(0.0, 1.0, _prone_w))
	var held := rifle if weapon == "rifle" else pistol
	var cur := _filt(weapon, tg.weapon, rate, dt, frame)
	cur = _sway(sk, cur, dt, loco)
	if weapon == "rifle" and tg.rh == "weapon":
		cur = _off_body(sk, cur, dt)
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
	if weapon == "rifle" and _prone_w > 0.0:
		var pw := smoothstep(0.0, 1.0, _prone_w)
		grip_l = [(grip_l[0] as Vector3).lerp(prone_grip[0], pw), (grip_l[1] as Vector3).slerp((prone_grip[1] as Vector3).normalized(), pw),
				(grip_l[2] as Vector3).slerp((prone_grip[2] as Vector3).normalized(), pw)]
	# prone, the elbows rest on the floor
	var floor_y := NAN
	if _prone_w > 0.0:
		var hp := _holder().global_position
		floor_y = (sk.global_transform.affine_inverse() * hp).y + ELBOW_RADIUS
	var turn := _chest_turn(sk)
	var pole_r := turn * Vector3(-1, -0.7, -0.35)
	var pole_l := turn * support_pole
	# Each hand settles on its grip where its wrist is easiest (see _relax_grip): the right hand turns a
	# little about its palm on the pistol grip, the left rolls round the shroud and turns about its palm.
	if weapon == "rifle" and relax_hands:
		if tg.rh == "weapon":
			grip_r = _relax_grip(sk, "r", cur, grip_r, pole_r, floor_y, dt)
		if not (tg.lh is Transform3D) and relax_support:
			grip_l = _relax_grip(sk, "l", cur, grip_l, pole_l, floor_y, dt)

	grip_r_now = grip_r
	grip_l_now = grip_l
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
	# the fingers close on the rifle only while the hand is on it
	_contact_T = cur.affine_inverse() if weapon == "rifle" else Transform3D()
	_contact_r = weapon == "rifle" and _rh_on > 0.5
	_contact_l = weapon == "rifle" and tg.rh == "weapon"      # (on the shroud, or at the magazine in a reload)
	# the IK weights ease in and out (a linear ramp starts and stops the arm with a jolt)
	_solve_arm(sk, "r", _rh, pole_r, smoothstep(0.0, 1.0, _rw), not rh_free, floor_y, _prone_w, weapon == "rifle" and tg.rh == "weapon")
	_solve_arm(sk, "l", _lh, pole_l, smoothstep(0.0, 1.0, _lw), true, floor_y, _prone_w, weapon == "rifle" and not (tg.lh is Transform3D))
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
func _solve_arm(sk: Skeleton3D, side: String, target: Transform3D, pole: Vector3, w: float, set_hand: bool, floor_y := NAN, floor_w := 0.0, relax := false) -> void:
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
	var best := _elbow_dir(side, S, T, l1, l2, pole, floor_y, floor_w, target.basis if relax else Basis(), relax, 2)
	var want_p: Vector3 = best[0]
	if relax and weapon == "rifle":
		want_p = _clear_of_rifle(S, u, a, h, d, want_p)
	# (eased: the best swivel can jump between two near-equal elbows)
	var key := "swivel_" + side
	if not _elbow_p.has(key) or not relax:
		_elbow_p[key] = want_p
	else:
		_elbow_p[key] = (_elbow_p[key] as Vector3).slerp(want_p, 0.25).normalized()
	p = (_elbow_p[key] as Vector3)
	p = (p - u * p.dot(u)).normalized() if (p - u * p.dot(u)).length() > 1e-4 else p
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


## How far the arm with its elbow toward `pp` goes into the rifle (metres summed over a few points
## along the upper arm and the forearm, each with the limb's radius).
func _arm_in_rifle(S: Vector3, u: Vector3, a: float, h: float, d: float, pp: Vector3) -> float:
	var E := S + u * a + pp * h
	var W := S + u * d
	var pen := 0.0
	for e in [[S.lerp(E, 0.45), 0.042], [S.lerp(E, 0.65), 0.041], [S.lerp(E, 0.85), 0.039], [E.lerp(W, 0.25), 0.036]]:
		pen += maxf(float(e[1]) - _solid_dist(_contact_T * (e[0] as Vector3)), 0.0)
	return pen


## The elbow swung round its circle by the least that takes the upper arm and forearm out of the
## rifle (the wrist-easiest elbow can lay the upper arm against the stock at the hip).
func _clear_of_rifle(S: Vector3, u: Vector3, a: float, h: float, d: float, pp: Vector3) -> Vector3:
	var best := pp
	var best_pen := _arm_in_rifle(S, u, a, h, d, pp)
	if best_pen <= 0.0:
		return pp
	for k in range(1, 7):
		for sgn in [1.0, -1.0]:
			var q := pp.rotated(u, sgn * deg_to_rad(8.0 * k))
			var pen := _arm_in_rifle(S, u, a, h, d, q)
			if pen < best_pen - 1e-4:
				best_pen = pen
				best = q
		if best_pen <= 0.0:
			break
	return best


## The elbow's direction off the shoulder-wrist line: toward the pole; prone, where its circle meets the floor;
## with `relax`, swivelled round the circle (up to 90 degrees either way) to where the wrist, holding the
## hand frame `hand` (columns palm, fingers, third), is bent least. Returns [direction, wrist cost].
func _elbow_dir(side: String, S: Vector3, T: Vector3, l1: float, l2: float, pole: Vector3, floor_y: float, floor_w: float, hand: Basis, relax: bool, coarse := 1) -> Array:
	var d := clampf(S.distance_to(T), absf(l1 - l2) + 0.001, l1 + l2 - 0.001)
	var u := (T - S).normalized()
	var p := pole - u * pole.dot(u)
	if p.length() < 1e-4:
		p = u.cross(Vector3.RIGHT)
	p = p.normalized()
	var a := (l1 * l1 - l2 * l2 + d * d) / (2.0 * d)
	var h := sqrt(maxf(l1 * l1 - a * a, 0.0))
	var C := S + u * a
	if not is_nan(floor_y) and floor_w > 0.0 and h > 0.01:
		# the elbow on the floor: where the elbow's circle (about the shoulder-wrist line) meets the
		# floor, on the pole's side; the circle's lowest point if it doesn't reach
		var down := Vector3.DOWN - u * Vector3.DOWN.dot(u)
		if down.length() > 1e-4:
			var e1 := down.normalized()
			var e2 := u.cross(e1)
			var want := floor_y - C.y
			# y(t) = C.y + h (cos t e1.y + sin t e2.y); e1.y < 0, e2.y = 0 (e2 is level)
			var c := want / (h * e1.y) if absf(e1.y) > 1e-4 else 1.0
			var t := acos(clampf(c, -1.0, 1.0))
			var pf := e1 * cos(t) + e2 * sin(t)
			var pb := e1 * cos(t) - e2 * sin(t)
			var on_floor := pf if pf.dot(p) >= pb.dot(p) else pb
			if relax:
				# of the two places the elbow meets the floor, the one easier on the wrist
				var cf := _wrist_cost(side, S, C + pf * h, T, hand) + (0.0 if pf.dot(p) >= pb.dot(p) else 0.3)
				var cb := _wrist_cost(side, S, C + pb * h, T, hand) + (0.0 if pb.dot(p) > pf.dot(p) else 0.3)
				on_floor = pf if cf <= cb else pb
			p = p.slerp(on_floor.normalized(), floor_w).normalized()
		# (an elbow that can't reach the floor from this grip costs too)
		var lift := maxf((C + p * h).y - floor_y - 0.01, 0.0) / 0.02
		return [p, _wrist_cost(side, S, C + p * h, T, hand) + lift * lift if relax else 0.0]
	if not relax:
		return [p, 0.0]
	var best_p := p
	var best_c := INF
	for i in range(-9, 10, coarse):
		var sw := deg_to_rad(10.0 * i)
		var pi := p.rotated(u, sw)
		var c := _wrist_cost(side, S, C + pi * h, T, hand) + 0.25 * sw * sw
		if c < best_c:
			best_c = c
			best_p = pi
	return [best_p, best_c]


## How bent a wrist is when the forearm runs elbow E to wrist W and the hand holds the frame `hand`
## (columns palm normal, fingers, third): 0 at a slight extension and a slight ulnar lean (the relaxed
## grip), growing with the square of each angle past it; sideways bending counts double (it has the
## smaller range: ~20 degrees radial, ~30 ulnar, against ~70 each way up and down).
func _wrist_cost(side: String, S: Vector3, E: Vector3, W: Vector3, hand: Basis) -> float:
	var d := (W - E).normalized()
	var n := hand.x.normalized()
	var f := hand.y.normalized()
	var t := n.cross(f)
	var flex := atan2(-d.dot(n), d.dot(f))
	var dev := atan2(-d.dot(t), d.dot(f)) * (1.0 if side == "r" else -1.0)    # + ulnar
	var fc := (flex + deg_to_rad(10.0)) / deg_to_rad(30.0)
	var dc := (dev - deg_to_rad(5.0)) / deg_to_rad(12.0)
	# and the hand's turn about the forearm (shared by the forearm and the wrist, see _solve_arm): from
	# the forearm as the elbow's hinge leaves it, untwisted, to the palm wanted
	var hn := (E - S).cross(W - E)
	var tc := 0.0
	if hn.length() > 1e-5:
		var lb := _bone_frame(d, hn.normalized(), Vector3(0.99, 0.0, 0.16 if side == "l" else -0.16).normalized())
		var rest_rel := (_rest["lowerarm_" + side] as Transform3D).basis.inverse() * (_rest["hand_" + side] as Transform3D).basis
		var palm_local := (_rest["hand_" + side] as Transform3D).basis.inverse() * _rest_palm(side).x
		var p0 := lb * rest_rel * palm_local
		var a := p0 - d * p0.dot(d)
		var b := n - d * n.dot(d)
		if a.length() > 1e-4 and b.length() > 1e-4:
			var tw := a.signed_angle_to(b, d)
			# (the captured motion holds the rifle at about -45 left, +20 right: no cost inside 50)
			tc = maxf(absf(tw) - deg_to_rad(50.0), 0.0) / deg_to_rad(20.0)
	return fc * fc + dc * dc + tc * tc


## The grip settled where the wrist is easiest: candidates turned about the palm (on the pistol grip, the
## hand can lean along its side; on the shroud it can also roll round it), each scored with its best
## elbow (_elbow_dir); the choice is eased so the hand doesn't jump.
func _relax_grip(sk: Skeleton3D, side: String, cur: Transform3D, grip: Array, pole: Vector3, floor_y: float, dt: float) -> Array:
	var S := sk.get_bone_global_pose(sk.find_bone("upperarm_" + side)).origin
	var l1 := ((_rest["lowerarm_" + side] as Transform3D).origin - (_rest["upperarm_" + side] as Transform3D).origin).length()
	var l2 := ((_rest["hand_" + side] as Transform3D).origin - (_rest["lowerarm_" + side] as Transform3D).origin).length()
	var wt := _wrist_T(grip)
	var palm := wt * Vector3(0, 0.06, 0)          # turn about the middle of the palm
	var key := "grip_" + side
	# A step of local search each frame from where the hand is (a grid every frame cost ~30 ms): it, and
	# a step each way in each freedom; the hand moves to the best if that is clearly better.
	var now: Vector3 = _elbow_p.get(key, Vector3.ZERO)
	var lo := Vector3(-16.0, 0.0, -0.08 if side == "l" else 0.0)
	var hi := Vector3(16.0, 0.0, 0.16 if side == "l" else 0.0)
	if side == "r" and _prone_w > 0.5:
		# (prone, the right hand turned back further lays the trigger finger into the magazine well)
		lo.x = -8.0
	now = now.clamp(lo, hi)
	# (the hands take turns, a step every other frame each; on the other hand's frame this one stays put:
	# searching without its own place to compare against, it stepped every frame and shook on the rifle)
	var my_turn := (Engine.get_process_frames() % 2 == 0) == (side == "l")
	var cands := [now] if my_turn else []
	for step in ([Vector3(3.0, 0, 0), Vector3(0, 3.0, 0), Vector3(0, 0, 0.01)] if my_turn else []):
		for sgn in [-1.0, 1.0]:
			var c3: Vector3 = (now + (step as Vector3) * sgn).clamp(lo, hi)
			if c3 != now:
				cands.append(c3)
	var best := now
	var best_c := INF
	var now_c := INF
	for cand in cands:
		var g := Transform3D(Basis(), Vector3(0, 0, cand.z)) * _turn_grip(wt, palm, deg_to_rad(cand.x), deg_to_rad(cand.y))
		var target := cur * g
		var r := _elbow_dir(side, S, target.origin, l1, l2, pole, floor_y, _prone_w, target.basis, true, 3)
		var c: float = r[1] + 0.4 * (deg_to_rad(cand.x) ** 2 + deg_to_rad(cand.y) ** 2) + 30.0 * cand.z * cand.z
		# the fingers as they last closed, turned with the hand: none may end up in the rifle
		for tip in _tips.get(side, []):
			if _solid_dist(g * (_grip_last.get(side, wt) as Transform3D).affine_inverse() * (tip as Vector3)) < FINGER_RADIUS:
				c += 10.0
		# nor the support palm (rolled round the shroud it can meet the magazine)
		if side == "l":
			for k in [Vector3(0, 0.02, 0), Vector3(0, 0.06, 0), Vector3(0, 0.10, 0), Vector3(0, 0.04, 0.035), Vector3(0, 0.04, -0.035), Vector3(0, 0.08, 0.035), Vector3(0, 0.08, -0.035)]:
				var pd := _solid_dist(g * k)
				if pd < 0.016 and pd < _solid_dist(wt * k) - 0.003:
					c += 3.0
		if cand == now:
			now_c = c
		if c < best_c:
			best_c = c
			best = cand
	# (a clear margin, so two places about as good don't trade back and forth)
	if best_c < now_c - 0.03:
		now = best
	_elbow_p[key] = now
	# The hand glides to the place the search settles on (a 3-degree, 1 cm step in one frame is a jolt
	# on the rifle), along an eased curve: ~0.4 s to get there.
	# (two easing stages in a row: the hand starts and stops gently, with no kick at either end)
	var mid: Vector3 = _elbow_p.get(key + "_mid", now)
	var shown: Vector3 = _elbow_p.get(key + "_shown", now)
	var k := 1.0 - exp(-dt * 9.0)
	mid = mid.lerp(now, k)
	shown = shown.lerp(mid, k)
	_elbow_p[key + "_mid"] = mid
	_elbow_p[key + "_shown"] = shown
	var g := Transform3D(Basis(), Vector3(0, 0, shown.z)) * _turn_grip(wt, palm, deg_to_rad(shown.x), deg_to_rad(shown.y))
	_grip_last[side] = g
	return [g.origin, g.basis.y, g.basis.x]


## A grip frame (wrist transform) leant by `lean` about its palm normal through `palm`, and rolled by
## `roll` round the shroud's axis (the support hand).
func _turn_grip(wt: Transform3D, palm: Vector3, lean: float, roll: float) -> Transform3D:
	var g := wt
	if lean != 0.0:
		var ax := wt.basis.x.normalized()
		g = Transform3D(Basis(ax, lean), palm) * Transform3D(Basis(), -palm) * g
	if roll != 0.0:
		var c := Vector3(0, 0.0595, g.origin.z)
		g = Transform3D(Basis(Vector3(0, 0, 1), roll), c) * Transform3D(Basis(), -c) * g
	return g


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


## Curl the fingers round the grip: each joint turns toward the palm. On the rifle, each joint closes only
## until the finger meets its surface (RIFLE_SOLIDS): a fixed curl went through a thick grip or stopped
## short of a thin one.
func _curl(sk: Skeleton3D, side: String, frame: Basis, w: float) -> void:
	var hand := sk.find_bone("hand_" + side)
	var hb := sk.get_bone_global_pose(hand).basis
	var axis_world := (frame.y.cross(frame.x)).normalized()     # turns the fingers toward the palm
	if side == "l":
		# The support thumb lies forward along the shroud, beside the fingers (left splayed out
		# from the palm, as the clips leave it, it stood straight up past the rifle).
		var t1 := sk.find_bone("thumb_01_l")
		var t2 := sk.find_bone("thumb_02_l")
		if t1 >= 0 and t2 >= 0:
			var g1 := sk.get_bone_global_pose(t1)
			var cur_dir := (sk.get_bone_global_pose(t2).origin - g1.origin).normalized()
			var want := (frame.y * 0.95 + frame.x * 0.12).normalized()     # forward, along the side
			var turn := Quaternion(cur_dir, cur_dir.slerp(want, 0.8 * w).normalized())
			g1.basis = Basis(turn) * g1.basis
			sk.set_bone_global_pose(t1, g1)
	var contact := _contact_r if side == "r" else _contact_l
	var tips_now := []
	var axis_h := hb.inverse() * axis_world
	for f in ["index", "middle", "ring", "pinky", "thumb"]:
		var bones := []
		for i in 3:
			bones.append(sk.find_bone("%s_0%d_%s" % [f, i + 1, side]))
		if bones.has(-1):
			continue
		var base := []        # the animated local rotations
		var axes := []        # each joint's curl axis, in its own frame
		var q := Basis()
		for i in 3:
			var lb := sk.get_bone_pose_rotation(bones[i])
			base.append(lb)
			q = q * Basis(lb)
			axes.append((q.inverse() * axis_h).normalized())
		var most := [0.75, 0.95, 0.6] if f != "thumb" else [0.15, 0.35, 0.25]
		var angles := [most[0] * w, most[1] * w, most[2] * w]
		if contact:
			most = [1.15, 1.35, 0.85] if f != "thumb" else [0.3, 0.5, 0.35]
			if side == "r" and f == "index":
				# the trigger finger lies straight along the side, above the trigger guard (off the trigger)
				most = [0.2, 0.15, 0.1]
			var least := [-0.25, -0.1, -0.1] if f != "thumb" else [-1.0, -0.8, -0.5]
			var parent_g := sk.get_bone_global_pose(sk.get_bone_parent(bones[0]))
			var tip_len := (sk.get_bone_pose_position(bones[2]) as Vector3).length() * 0.9
			# The support fingers wrap the shroud like a hand round a bar: each joint closes until the
			# next joint (the fingertip, for the last) meets it, so each bone lies along it; if that
			# leaves some later part in it, the base backs off a little and the rest close again.
			var wrapped := false
			if side == "l" and f != "thumb":
				var wmost := [1.6, 1.6, 1.2]
				var cap: float = wmost[0]
				var wa: Array = angles.duplicate()
				for attempt in 6:
					for i in 3:
						wa[i] = _close_to_next(sk, bones, base, axes, wa, parent_g, tip_len, i, cap if i == 0 else wmost[i], least[i])
					if _finger_clear(sk, bones, base, axes, wa, parent_g, tip_len, 0):
						wrapped = true
						angles = wa
						# (a finger that closed all the way without meeting the shroud would make a fist
						# beside it: it curls loosely instead, as a hand at rest does)
						if is_equal_approx(wa[0], wmost[0]) and is_equal_approx(wa[1], wmost[1]):
							angles = [0.85, 0.9, 0.55]
						break
					cap = maxf(wa[0] - 0.12, least[0])
			# otherwise each joint closes, the rest of the finger straight past it, until the finger touches
			for i in (0 if wrapped else 3):
				var trial: Array = angles.duplicate()
				for k in range(i, 3):
					trial[k] = 0.0
				trial[i] = most[i]
				var a: float = most[i]
				if not _finger_clear(sk, bones, base, axes, trial, parent_g, tip_len, i):
					trial[i] = least[i]
					if _finger_clear(sk, bones, base, axes, trial, parent_g, tip_len, i):
						var lo: float = least[i]
						var hi: float = most[i]
						for it in 6:
							trial[i] = (lo + hi) * 0.5
							if _finger_clear(sk, bones, base, axes, trial, parent_g, tip_len, i):
								lo = trial[i]
							else:
								hi = trial[i]
						a = lo
					else:
						# opened, it is still in the rifle (the hand turned it into it): close it
						# further instead, to the first angle that clears
						for it in 10:
							a += 0.12
							trial[i] = a
							if _finger_clear(sk, bones, base, axes, trial, parent_g, tip_len, i):
								break
				angles[i] = a
		for i in 3:
			angles[i] = angles[i] * (w if contact else 1.0)
		for i in 3:
			sk.set_bone_pose_rotation(bones[i], (base[i] as Quaternion) * Quaternion(axes[i], angles[i]))
		if contact and f != "thumb":
			# where this finger's middle and last joints ended, in the rifle's frame (see _relax_grip)
			var g2 := sk.get_bone_global_pose(bones[1]).origin
			var g3 := sk.get_bone_global_pose(bones[2]).origin
			tips_now.append(_contact_T * g2)
			tips_now.append(_contact_T * (g3 + (g3 - g2).normalized() * tip_len_f(sk, bones[2])))
	if contact:
		_tips[side] = tips_now


func tip_len_f(sk: Skeleton3D, b3: int) -> float:
	return (sk.get_bone_pose_position(b3) as Vector3).length() * 0.9


## The most joint `i` closes (up to `most`, down to `least`) with the point just past it (the next joint,
## or the fingertip) clear of the rifle.
func _close_to_next(sk: Skeleton3D, bones: Array, base: Array, axes: Array, angles: Array, parent_g: Transform3D, tip_len: float, i: int, most: float, least: float) -> float:
	var trial: Array = angles.duplicate()
	for k in range(i + 1, 3):
		trial[k] = 0.0
	trial[i] = most
	if _next_clear(sk, bones, base, axes, trial, parent_g, tip_len, i):
		return most
	var lo := least
	var hi := most
	trial[i] = lo
	if not _next_clear(sk, bones, base, axes, trial, parent_g, tip_len, i):
		return least
	for it in 7:
		trial[i] = (lo + hi) * 0.5
		if _next_clear(sk, bones, base, axes, trial, parent_g, tip_len, i):
			lo = trial[i]
		else:
			hi = trial[i]
	return lo


## Whether the point just past joint `i` (the next joint, or the fingertip) is clear of the rifle.
func _next_clear(sk: Skeleton3D, bones: Array, base: Array, axes: Array, angles: Array, parent_g: Transform3D, tip_len: float, i: int) -> bool:
	var g := parent_g
	for k in mini(i + 2, 3):
		g = g * Transform3D(Basis((base[k] as Quaternion) * Quaternion(axes[k], angles[k])), sk.get_bone_pose_position(bones[k]))
	if i < 2:
		return _solid_dist(_contact_T * g.origin) >= FINGER_RADIUS
	return _solid_dist(_contact_T * (g * Vector3(0, tip_len, 0))) >= FINGER_RADIUS * 0.85


## Whether a finger, its joints turned by `angles` (forward kinematics from its parent), keeps clear of the
## rifle past joint `from` (its later joints and the fingertip, a finger's thickness off the surface).
func _finger_clear(sk: Skeleton3D, bones: Array, base: Array, axes: Array, angles: Array, parent_g: Transform3D, tip_len: float, from: int) -> bool:
	var g := parent_g
	for i in 3:
		var local := Transform3D(Basis((base[i] as Quaternion) * Quaternion(axes[i], angles[i])), sk.get_bone_pose_position(bones[i]))
		g = g * local
		if i > from and _solid_dist(_contact_T * g.origin) < FINGER_RADIUS:
			return false
	var tip := g * Vector3(0, tip_len, 0)
	return _solid_dist(_contact_T * tip) >= FINGER_RADIUS * 0.85


## Distance from a point (weapon frame) to the rifle's surface (negative inside).
func _solid_dist(p: Vector3) -> float:
	if _solid_inv.is_empty():
		for s in RIFLE_SOLIDS:
			_solid_inv.append((s[0] as Transform3D).affine_inverse())
	var best := 10.0
	for k in RIFLE_SOLIDS.size():
		var s: Array = RIFLE_SOLIDS[k]
		var lp: Vector3 = (_solid_inv[k] as Transform3D) * p
		var r: float = s[2]
		var qv: Vector3 = lp.abs() - ((s[1] as Vector3) - Vector3(r, r, r))
		var d := Vector3(maxf(qv.x, 0.0), maxf(qv.y, 0.0), maxf(qv.z, 0.0)).length() + minf(maxf(qv.x, maxf(qv.y, qv.z)), 0.0) - r
		best = minf(best, d)
	return best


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
## The rifle slid forward along its bore just enough to keep it out of the chest, collar and neck: the
## skin (the clothes on it too) is sampled there each frame, so whichever clip, stance or shirt, the
## stock rests on the body instead of going into it.
func _off_body(sk: Skeleton3D, cur: Transform3D, dt: float) -> Transform3D:
	if _body_pts.is_empty() or not is_instance_valid(_body_mesh):
		_sample_body(sk)
	# checked every third frame (the push is eased anyway)
	_body_tick = (_body_tick + 1) % 3
	if _body_tick != 0:
		_push = _ease_push(_push, _push_want, dt)
		return cur * Transform3D(Basis(), Vector3(0, 0, _push))
	var mats := []
	for slot in _body_binds:
		mats.append(sk.get_bone_global_pose(slot[0]) * (slot[1] as Transform3D))
	# The skin near the stock, in the rifle's frame where it would be unpushed.
	var inv0 := cur.affine_inverse()
	var near := PackedVector3Array()
	for pt in _body_pts:
		var slots: PackedInt32Array = pt[0]
		var wts: PackedFloat32Array = pt[1]
		var v: Vector3 = pt[2]
		var p := Vector3.ZERO
		for j in slots.size():
			p += ((mats[slots[j]] as Transform3D) * v) * wts[j]
		var lp := inv0 * p
		# only near the stock and the receiver (the back half of the rifle, and as far as it may slide)
		if lp.z < 0.05 + MAX_PUSH and absf(lp.x) < 0.07 and lp.y > -0.1 and lp.y < 0.2:
			near.append(lp)
	# How far forward the rifle must slide to clear it, worked out from the pose alone (no feedback from
	# the push itself: a correction made from where it had already been pushed overshot and came back,
	# shaking the rifle in the shoulder): a slide clearing the deepest point, checked again there.
	var want := 0.0
	for it in 3:
		var deepest := 0.0
		for lp in near:
			deepest = minf(deepest, _solid_dist(lp - Vector3(0, 0, want)))
		if deepest >= 0.0:
			break
		want = minf(want - deepest + 0.004, MAX_PUSH)
	_push_want = want
	_push = _ease_push(_push, _push_want, dt)
	return cur * Transform3D(Basis(), Vector3(0, 0, _push))


## The push eased toward where it is wanted: out quickly, back in slowly, never in a jolt.
func _ease_push(now: float, want: float, dt: float) -> float:
	return lerpf(now, want, 1.0 - exp(-dt * (14.0 if want > now else 4.0)))


## Skin points on the front of the chest and the neck, from every skinned mesh on the
## skeleton (not the first-person copies), and the skin bind each one uses.
func _sample_body(sk: Skeleton3D) -> void:
	_body_pts.clear()
	_body_binds.clear()
	_body_mesh = null
	var keep := {}
	for b in ["spine_02", "spine_03", "neck_01"]:
		keep[sk.find_bone(b)] = true
	# the collarbones count toward the trunk (the top of the chest is skinned partly to them), but skin
	# mostly on them is left out: they roll forward as the hands reach, so it would chase a rifle slid
	# forward
	var collar := {sk.find_bone("clavicle_l"): true, sk.find_bone("clavicle_r"): true}
	var chest := sk.get_bone_global_rest(sk.find_bone("spine_03")).origin
	for c in sk.get_children():
		var mi := c as MeshInstance3D
		if mi == null or mi.skin == null or mi.has_meta("first_person_view") or not mi.mesh is ArrayMesh:
			continue
		_body_mesh = mi
		var slot_of := {}
		var m := mi.mesh as ArrayMesh
		for si in m.get_surface_count():
			var a := m.surface_get_arrays(si)
			if a[Mesh.ARRAY_BONES] == null:
				continue
			var v: PackedVector3Array = a[Mesh.ARRAY_VERTEX]
			var bo: PackedInt32Array = a[Mesh.ARRAY_BONES]
			var wt: PackedFloat32Array = a[Mesh.ARRAY_WEIGHTS]
			var k: int = wt.size() / maxi(v.size(), 1)
			for i in v.size():
				# the front of the chest, the right side (the bind pose faces +Z, its left is +X)
				var r := v[i] - chest
				if r.z < -0.04 or r.x > 0.12 or r.y < -0.35 or r.y > 0.35:
					continue
				var top := -1
				var tw := 0.0
				for j in k:
					if wt[i * k + j] > tw:
						tw = wt[i * k + j]
						top = bo[i * k + j]
				if top < 0 or not keep.has(_bind_bone(sk, mi.skin, top)):
					continue
				# only skin that moves with the chest and neck alone (not with an arm, which follows the
				# rifle: skin moved by it would chase the rifle forward)
				var on_trunk := 0.0
				var on_collar := 0.0
				for j in k:
					if wt[i * k + j] <= 0.0:
						continue
					var bb := _bind_bone(sk, mi.skin, bo[i * k + j])
					if keep.has(bb):
						on_trunk += wt[i * k + j]
					elif collar.has(bb):
						on_collar += wt[i * k + j]
				if on_trunk + on_collar < 0.97 or on_collar > 0.3:
					continue
				var slots := PackedInt32Array()
				var ws := PackedFloat32Array()
				for j in k:
					if wt[i * k + j] <= 0.0:
						continue
					var bind := bo[i * k + j]
					if not slot_of.has(bind):
						slot_of[bind] = _body_binds.size()
						_body_binds.append([_bind_bone(sk, mi.skin, bind), mi.skin.get_bind_pose(bind)])
					slots.append(slot_of[bind])
					ws.append(wt[i * k + j])
				_body_pts.append([slots, ws, v[i]])


static func _bind_bone(sk: Skeleton3D, skin: Skin, bind: int) -> int:
	var n := skin.get_bind_name(bind)
	return sk.find_bone(n) if n != "" else skin.get_bind_bone(bind)


func _blade(sk: Skeleton3D) -> void:
	if _blade_w <= 0.0:
		return
	# turned to BLADE right of the aim, from however the clip has the chest (the idles differ: one
	# stands half turned), so the shoulders sit the same way to the rifle whichever plays
	var fwd := _chest_turn(sk) * Vector3(0, 0, 1)
	fwd.y = 0.0
	var a := _aim_sk(sk)
	a.y = 0.0
	var now := 0.0
	if fwd.length() > 0.01 and a.length() > 0.01:
		now = a.normalized().signed_angle_to(fwd.normalized(), Vector3.UP)
	var ang := clampf(-BLADE - now, -0.9, 0.5) * smoothstep(0.0, 1.0, _blade_w)
	for b in BLADE_SHARE:
		var bi := sk.find_bone(b)
		if bi < 0:
			continue
		var g := sk.get_bone_global_pose(bi)
		g.basis = Basis(Vector3.UP, ang * float(BLADE_SHARE[b])) * g.basis
		sk.set_bone_global_pose(bi, g)


func _prone_chest(sk: Skeleton3D) -> void:
	if _prone_w <= 0.0:
		return
	var b2 := sk.find_bone("spine_02")
	var g := sk.get_bone_global_pose(b2)
	var mid := (sk.get_bone_global_pose(sk.find_bone("upperarm_l")).origin + sk.get_bone_global_pose(sk.find_bone("upperarm_r")).origin) * 0.5
	var axis := (_chest_turn(sk) * Vector3(1, 0, 0)).normalized()
	var r := mid - g.origin
	var reach := (r - axis * r.dot(axis)).length()
	if reach < 0.05:
		return
	var ang := asin(clampf(PRONE_CHEST_DROP * smoothstep(0.0, 1.0, _prone_w) / reach, 0.0, 0.5))
	# the way that lowers the shoulders
	if (Basis(axis, ang) * r).y > (Basis(axis, -ang) * r).y:
		ang = -ang
	g.basis = Basis(axis, ang) * g.basis
	sk.set_bone_global_pose(b2, g)
	# and the shoulders turned on the floor, the left one forward, like a shooter lying at an angle to
	# the line of fire (square on, the left hand couldn't reach the rifle with its elbow down); the head
	# turned back past straight at the neck, so it sits left of the stock, and the face along the rifle
	var turn := -PRONE_TURN * smoothstep(0.0, 1.0, _prone_w)
	for b in [["spine_03", 1.0], ["neck_01", -1.4], ["head", 0.4]]:
		var bi := sk.find_bone(b[0])
		var gb := sk.get_bone_global_pose(bi)
		gb.basis = Basis(Vector3.UP, turn * float(b[1])) * gb.basis
		sk.set_bone_global_pose(bi, gb)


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
	if weapon == "rifle":
		return        # a coilgun: the slug leaves no case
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
	bs.size = Vector3(0.034, 0.16, 0.018)
	cs.shape = bs
	cs.position = Vector3(0, -0.08, 0)        # the magazine hangs below its origin
	body.add_child(cs)
	for c in rifle_mag.get_children():
		if c is MeshInstance3D:
			var mi := MeshInstance3D.new()
			mi.mesh = (c as MeshInstance3D).mesh
			mi.layers = (c as MeshInstance3D).layers
			body.add_child(mi)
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
