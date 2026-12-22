## Self-test for the shooter state map: the movement states (stances, prone and getting up, crawl,
## sprint, jump, falling off a ledge, landings), the weapon layer (hip ready, aiming, firing,
## reload, swap, melee, grenade, hands on the weapon) and the overrides (downed, death).
##   godot --headless --path . --fixed-fps 30 -s res://anim/tests/test_states.gd
extends SceneTree

var failures := 0
var world: Node3D
var g: GoreComponent
var anim: CharacterAnimator
var holder: Node3D


func check(cond: bool, msg: String) -> void:
	print(("PASS  " if cond else "FAIL  ") + msg)
	if not cond:
		failures += 1


func _initialize() -> void:
	run.call_deferred()


func frames(n: int) -> void:
	for i in n:
		await process_frame


func secs(s: float) -> void:
	await frames(int(s * 30))


func _block(pos: Vector3, size: Vector3) -> void:
	var body := StaticBody3D.new()
	body.collision_layer = 1
	var cs := CollisionShape3D.new()
	var bs := BoxShape3D.new()
	bs.size = size
	cs.shape = bs
	body.add_child(cs)
	body.position = pos
	world.add_child(body)


func run() -> void:
	world = Node3D.new()
	root.add_child(world)
	current_scene = world
	_block(Vector3(0, -0.1, 0), Vector3(80, 0.2, 80))
	_block(Vector3(20, 0.8, 0), Vector3(4, 1.6, 4))        # a 1.6 m ledge, away from the rest
	var model: Node3D = (load("res://makehuman_male.glb") as PackedScene).instantiate()
	holder = Node3D.new()
	world.add_child(holder)
	holder.add_child(model)
	g = GoreComponent.new()
	holder.add_child(g)
	while not g._ready_done:
		await process_frame
	g.medical.pain_unconscious_chance = 0.0
	GoreRagdollBuilder.build(g)
	anim = CharacterAnimator.new()
	anim.drive = true
	anim.armed = true
	holder.add_child(anim)
	await secs(0.5)
	check(anim.loco_state == "idle" and anim.weapon.state == "hip ready", "standing: idle, hip ready (%s, %s)" % [anim.loco_state, anim.weapon.state])
	await _hands_on("rifle at hip ready")
	await _clipping("rifle at hip ready")

	# --- stances
	anim.set_stance("crouch")
	await secs(0.8)
	check(anim.loco_state == "crouch idle" and anim.current == "cmu/idle_crouch", "crouch idle (%s)" % anim.current)
	anim.move_input = Vector3(0, 0, 1)
	await secs(1.0)
	check(anim.loco_state == "crouch walk" and anim.current == "cmu/crouch_walk", "crouch walk (%s)" % anim.current)
	anim.move_input = Vector3.ZERO
	await secs(0.8)
	anim.set_stance("prone")
	await secs(0.3)
	check(anim.mode == "prone_down" and anim.loco_state == "prone", "going prone plays the transition (%s)" % anim.mode)
	await secs(2.0)
	check(anim.mode == "ground" and anim.current == "cmu/prone", "lying prone (%s)" % anim.current)
	var hips_y := _bone_y("pelvis")
	check(hips_y < 0.3, "prone: the hips are near the floor (%.2f m)" % hips_y)
	await _prone_rifle()
	await _clipping("prone")
	var z0 := holder.global_position.z
	anim.move_input = Vector3(0, 0, 1)
	await secs(1.5)
	check(anim.loco_state == "crawl" and holder.global_position.z - z0 > 0.2, "belly crawl moves (%.2f m)" % (holder.global_position.z - z0))
	anim.move_input = Vector3.ZERO
	await secs(0.5)
	anim.set_stance("stand")
	await secs(0.3)
	check(anim.loco_detail == "getting up", "getting up plays the transition")
	await secs(2.0)
	check(anim.mode == "ground" and anim.loco_state == "idle" and _bone_y("head") > 1.5, "standing again (head at %.2f m)" % _bone_y("head"))

	# --- jump
	anim.jump()
	await frames(3)
	check(anim.loco_state == "jump", "jump: takeoff")
	var peak := 0.0
	var seen := {}
	for i in 90:
		await process_frame
		peak = maxf(peak, holder.global_position.y)
		seen[anim.loco_state] = true
	check(seen.has("falling") and seen.has("land"), "jump: takeoff, falling, land (%s)" % [seen.keys()])
	check(peak > 0.35 and peak < 0.7, "jump height %.2f m" % peak)
	check(absf(holder.global_position.y) < 0.01, "back on the floor")

	# --- sprint, then crouching on the move
	anim.sprint = true
	anim.move_input = Vector3(0, 0, 1)
	await secs(1.6)
	check(anim.loco_state == "sprint" and anim.speed > 3.0, "sprint (%.1f m/s)" % anim.speed)
	check(anim.weapon.state == "hip ready", "sprinting: the weapon carried (no aiming)")
	anim.sprint = false
	anim.set_stance("crouch")
	await secs(1.8)
	check(anim.stance_mode == "crouch" and anim.loco_state == "crouch walk", "crouch walk from the sprint (%s)" % anim.loco_state)
	check(not (anim.player.get_animation_library("cmu") as AnimationLibrary).has_animation("slide"), "no slide clip")
	anim.move_input = Vector3.ZERO
	anim.set_stance("stand")
	await secs(1.0)

	# --- off a ledge: falling, a hard landing
	holder.global_position = Vector3(20, 1.6, 0.5)
	holder.rotation.y = 0.0
	await secs(0.5)
	check(absf(holder.global_position.y - 1.6) < 0.01, "standing on the ledge")
	anim.move_input = Vector3(0, 0, 1)
	seen = {}
	var land := ""
	for i in 150:
		await process_frame
		seen[anim.loco_state] = true
		if anim.mode.begins_with("land"):
			land = anim.mode
	check(seen.has("falling") and land == "land_hard", "walked off: falling, then a hard landing (%s)" % land)
	check(absf(holder.global_position.y) < 0.01, "down on the floor")
	anim.move_input = Vector3.ZERO
	await secs(1.0)

	# --- the weapon layer
	var w := anim.weapon
	w.aim(true)
	await secs(1.2)
	check(w.state == "aiming", "aiming")
	await _hands_on("rifle aimed")
	var rf := anim.weapon.rifle.global_basis.z.normalized()
	var sk := g.skeleton
	var eyes := []
	var grab := func():
		# the eye on the final (modified) head pose: its turn from rest carries the eye offset
		var hb := sk.get_bone_global_pose(sk.find_bone("head"))
		var turn := hb.basis.orthonormalized() * sk.get_bone_global_rest(sk.find_bone("head")).basis.orthonormalized().inverse()
		eyes.append([sk.global_transform * (hb.origin + turn * Vector3(-0.034, 0.075, 0.095)),
				anim.weapon.rifle.global_transform * WeaponRig.RIFLE_OPTIC_TOP,
				anim.weapon.rifle.global_transform * WeaponRig.RIFLE_BUTT,
				sk.global_transform * sk.get_bone_global_pose(sk.find_bone("upperarm_r")).origin])
	sk.skeleton_updated.connect(grab)
	await frames(2)
	sk.skeleton_updated.disconnect(grab)
	var e: Array = eyes[eyes.size() - 1]
	var eye: Vector3 = e[0]
	var fwd := holder.global_basis.z.normalized()
	var optic_rel: Vector3 = (e[1] as Vector3) - eye
	var optic_off := (optic_rel - fwd * optic_rel.dot(fwd)).length()
	var butt_sh: float = (e[2] as Vector3).distance_to(e[3])
	check(rf.dot(fwd) > cos(deg_to_rad(6.0)) and butt_sh < 0.2 and optic_off > 0.05,
			"aimed: the rifle points ahead (%.1f deg off), its butt in the right shoulder (%.0f cm from the joint), the optic off your line of sight (%.0f cm)" % [rad_to_deg(acos(clampf(rf.dot(fwd), -1, 1))), butt_sh * 100, optic_off * 100])
	await _clipping("rifle aimed")
	w.fire()
	await frames(2)
	check(w.state == "firing", "firing")
	w.aim(false)
	await secs(0.6)
	w.reload()
	await secs(0.8)
	check(w.state == "reload" and w._mag_at == "hand", "reload: the magazine in the left hand")
	var mag_mesh := w.rifle_mag.find_child("LC20C_Mag", true, false)
	var lh_pos := sk.global_transform * sk.get_bone_global_pose(sk.find_bone("hand_l")).origin
	check(mag_mesh != null and w.rifle_mag.global_position.distance_to(lh_pos) < 0.15,
			"the LC-20C's own magazine goes with the hand (%.0f cm from the wrist)" % (w.rifle_mag.global_position.distance_to(lh_pos) * 100.0))
	await secs(2.0)
	check(w.state == "hip ready" and w._mag_at == "rifle", "reload done, magazine back in the rifle")
	w.swap()
	await secs(1.4)
	check(w.weapon == "pistol" and w._rifle_at == "sling", "swapped to the pistol, the rifle slung")
	await _hands_on("pistol at the ready")
	w.swap()
	await secs(1.4)
	check(w.weapon == "rifle" and w._pistol_at == "holster", "swapped back to the rifle, the pistol holstered")
	w.melee()
	await frames(4)
	check(w.state == "melee / grenade", "melee")
	await secs(1.0)
	var thrown := []
	w.grenade_thrown.connect(func(b): thrown.append(b))
	w.throw_grenade()
	await secs(1.3)
	check(thrown.size() == 1 and (thrown[0] as RigidBody3D).linear_velocity.length() > 2.0, "grenade thrown")

	# --- overrides
	g.medical.add_internal("spine_lumbar", 0.8)
	anim.move_input = Vector3(0, 0, 1)
	await secs(1.0)
	check(anim.override_state == "downed" and anim.current == "cmu/crawl" and anim.loco_state == "crawl", "spine hit: downed, crawling (%s)" % anim.current)
	check(w.state == "", "downed: no weapon state")
	g.medical.add_internal("heart", 0.9)
	await secs(0.5)
	check(anim.override_state == "death", "heart: death (%s)" % anim.override_state)
	await secs(1.5)
	var head_y := -1.0
	for pb in holder.find_children("*", "PhysicalBone3D", true, false):
		if (pb as PhysicalBone3D).bone_name == "head":
			head_y = (pb as PhysicalBone3D).global_position.y
	check(head_y >= 0.0 and head_y < 0.45, "the ragdoll slumps (head at %.2f m)" % head_y)
	print("%d failure(s)" % failures)
	quit(1 if failures else 0)


func _bone_y(b: String) -> float:
	var sk := g.skeleton
	return (sk.global_transform * sk.get_bone_global_pose(sk.find_bone(b)).origin).y


## Both hands where the weapon's grips are (read after the modifiers have run).
## Nothing of the body goes into the rifle: every skinned vertex (the clothes too), posed on the CPU from
## the final pose, against the rifle's solids. A loose shirt may dimple a little (< 1.2 cm allowed).
func _clipping(what: String) -> void:
	var sk := g.skeleton
	var w := anim.weapon
	var res := []
	var cb := func():
		if not res.is_empty():
			return
		var inv := (sk.global_transform.affine_inverse() * w.rifle.global_transform).affine_inverse()
		var worst := {}
		for c in sk.get_children():
			var mi := c as MeshInstance3D
			if mi == null or mi.skin == null or mi.has_meta("first_person_view") or not mi.mesh is ArrayMesh:
				continue
			var mats := []
			var names := []
			for b in mi.skin.get_bind_count():
				var bi := sk.find_bone(mi.skin.get_bind_name(b)) if mi.skin.get_bind_name(b) != "" else mi.skin.get_bind_bone(b)
				mats.append(sk.get_bone_global_pose(bi) * mi.skin.get_bind_pose(b))
				names.append(sk.get_bone_name(bi))
			var m := mi.mesh as ArrayMesh
			for si in m.get_surface_count():
				var a := m.surface_get_arrays(si)
				if a[Mesh.ARRAY_BONES] == null:
					continue
				var v: PackedVector3Array = a[Mesh.ARRAY_VERTEX]
				var bo: PackedInt32Array = a[Mesh.ARRAY_BONES]
				var wt: PackedFloat32Array = a[Mesh.ARRAY_WEIGHTS]
				var k: int = wt.size() / v.size()
				for i in v.size():
					var p := Vector3.ZERO
					var top := 0
					var tw := 0.0
					for j in k:
						var ww := wt[i * k + j]
						if ww > 0.0:
							p += ((mats[bo[i * k + j]] as Transform3D) * v[i]) * ww
							if ww > tw:
								tw = ww
								top = bo[i * k + j]
					var d: float = w._solid_dist(inv * p)
					if d < -0.012:
						var key: String = names[top]
						worst[key] = minf(worst.get(key, 0.0), d)
		res.append(worst)
	sk.skeleton_updated.connect(cb)
	await frames(2)
	sk.skeleton_updated.disconnect(cb)
	var worst: Dictionary = res[0]
	var s := ""
	for key in worst:
		s += "%s %.1f cm, " % [key, -worst[key] * 100]
	check(worst.is_empty(), "%s: nothing of the body goes into the rifle%s" % [what, "" if worst.is_empty() else " (" + s + ")"])


## Prone: the rifle's butt in the right shoulder and the elbows bent (not reaching out past the head),
## the rifle off the floor.
func _prone_rifle() -> void:
	var sk := g.skeleton
	var res := []
	var cb := func():
		var w := anim.weapon
		var P := func(b: String) -> Vector3: return sk.global_transform * sk.get_bone_global_pose(sk.find_bone(b)).origin
		var sh: Vector3 = P.call("upperarm_r")
		var el: Vector3 = P.call("lowerarm_r")
		var hr: Vector3 = P.call("hand_r")
		var bend := rad_to_deg((el - sh).angle_to(hr - el))
		var butt: Vector3 = w.rifle.global_transform * WeaponRig.RIFLE_BUTT
		var low := 10.0
		for pt in [Vector3(0, -0.16, -0.1), Vector3(0, -0.1, 0.07), Vector3(0, 0.0, 0.548)]:
			low = minf(low, (w.rifle.global_transform * pt).y)
		var hd: Vector3 = P.call("head")
		var lbend := rad_to_deg((P.call("lowerarm_l") - P.call("upperarm_l")).angle_to(P.call("hand_l") - P.call("lowerarm_l")))
		var lwant: Vector3 = w.rifle.global_transform * (w.grip_l_now[0] as Vector3)
		var elbows := Vector2(P.call("lowerarm_r").y, P.call("lowerarm_l").y)
		# the skull (a 9 cm ball 9 cm up the head bone) off the rifle: the face isn't pushed into the optic
		var hg := sk.global_transform * sk.get_bone_global_pose(sk.find_bone("head"))
		var skull: Vector3 = hg * (hg.basis.inverse() * (hg.basis.y.normalized() * 0.09))
		var head_gap: float = w._solid_dist(w.rifle.global_transform.affine_inverse() * skull) - 0.09
		res.append([butt.distance_to(sh), bend, low, w.rifle.global_transform.affine_inverse() * hd, hr.distance_to(w.rifle.global_transform * (w.grip_r_now[0] as Vector3)), lbend, P.call("hand_l").distance_to(lwant), elbows, head_gap, _wrists(w)])
	sk.skeleton_updated.connect(cb)
	await frames(3)
	sk.skeleton_updated.disconnect(cb)
	var d: Array = res[res.size() - 1]
	print("    prone: butt %.0f cm from the shoulder joint, right elbow bent %.0f deg, lowest point %.0f cm up, head in the weapon frame %s, right hand %.1f cm off the grip" % [d[0] * 100, d[1], d[2] * 100, d[3], d[4] * 100])
	var el: Vector2 = d[7]
	check(el.x < WeaponRig.ELBOW_RADIUS + 0.025 and el.y < WeaponRig.ELBOW_RADIUS + 0.025, "prone: both elbows on the floor (the joints %.0f and %.0f cm up; the arm is %.0f cm thick there)" % [el.x * 100, el.y * 100, WeaponRig.ELBOW_RADIUS * 200])
	check(d[0] < 0.15 and d[1] > 35.0, "prone: the butt in the shoulder (%.0f cm from the joint), the right elbow bent (%.0f deg)" % [d[0] * 100, d[1]])
	check(d[8] > -0.01, "prone: the head off the rifle and its optic (%.1f cm clear)" % (d[8] * 100))
	_wrists_ok("prone", d[9])
	check(d[2] > 0.0, "prone: the rifle clear of the floor (its lowest point %.0f cm up)" % (d[2] * 100))
	check(d[5] > 25.0 and d[6] < 0.04, "prone: the left hand on the shroud by the magazine (%.1f cm off), its elbow bent (%.0f deg), not reaching out" % [d[6] * 100, d[5]])


## Both wrists' bend (called in skeleton_updated): [flexion (+) / extension (-), ulnar (+) / radial (-)] per
## hand, in degrees: the forearm's line against the hand's (palm normal, fingers).
func _wrists(w: WeaponRig) -> Array:
	var sk := g.skeleton
	var out := []
	for side in ["r", "l"]:
		var la := sk.get_bone_global_pose(sk.find_bone("lowerarm_" + side))
		var ha := sk.get_bone_global_pose(sk.find_bone("hand_" + side))
		var d := (ha.origin - la.origin).normalized()
		var P := w._palm_now(sk, side).basis
		var n := P.x.normalized()
		var f := P.y.normalized()
		var t := n.cross(f)
		out.append(Vector2(rad_to_deg(atan2(-d.dot(n), d.dot(f))), rad_to_deg(atan2(-d.dot(t), d.dot(f))) * (1.0 if side == "r" else -1.0)))
	return out


## Relaxed wrists: up and down within -48..+25 degrees (the range is ~70 each way), sideways within -15
## (radial) .. +38 (ulnar) of ~20 and ~40.
func _wrists_ok(what: String, wr: Array) -> void:
	var r: Vector2 = wr[0]
	var l: Vector2 = wr[1]
	var ok := true
	for v in [r, l]:
		if v.x < -48.0 or v.x > 25.0 or v.y < -15.0 or v.y > 38.0:
			ok = false
	check(ok, "%s: relaxed wrists (right %+.0f up/down %+.0f sideways, left %+.0f %+.0f degrees)" % [what, r.x, r.y, l.x, l.y])


func _hands_on(what: String) -> void:
	var sk := g.skeleton
	var res := []
	var cb := func():
		var w := anim.weapon
		var held := w.rifle if w.weapon == "rifle" else w.pistol
		var gr: Array = w.grip_r_now if w.weapon == "rifle" else WeaponRig.PISTOL_GRIP_R
		var gl: Array = w.grip_l_now if w.weapon == "rifle" else WeaponRig.PISTOL_SUPPORT_L
		var want_r := held.global_transform * (gr[0] as Vector3)
		var want_l := held.global_transform * (gl[0] as Vector3)
		var hr := sk.global_transform * sk.get_bone_global_pose(sk.find_bone("hand_r")).origin
		var hl := sk.global_transform * sk.get_bone_global_pose(sk.find_bone("hand_l")).origin
		# the left palm and middle fingertip, in the weapon's frame
		var inv := held.global_transform.affine_inverse()
		var bone := func(b: String) -> Vector3: return inv * (sk.global_transform * sk.get_bone_global_pose(sk.find_bone(b)).origin)
		var palm: Vector3 = (bone.call("hand_l") + bone.call("middle_01_l")) * 0.5
		var tip: Vector3 = bone.call("middle_03_l")
		# the left wrist's twist against the forearm, from the pose the skin was bound in
		var la := sk.find_bone("lowerarm_l")
		var ha := sk.find_bone("hand_l")
		var rel := sk.get_bone_global_pose(la).basis.orthonormalized().inverse() * sk.get_bone_global_pose(ha).basis.orthonormalized()
		var rest := sk.get_bone_global_rest(la).basis.orthonormalized().inverse() * sk.get_bone_global_rest(ha).basis.orthonormalized()
		var dq := (rel * rest.inverse()).get_rotation_quaternion()
		var tq := Quaternion(0, dq.y, 0, dq.w).normalized()
		# the fingers against the rifle: the deepest any finger goes into it (from the bone line: a finger
		# is ~0.8 cm thick), and how far the fingertips are off it
		var deepest := 1.0
		var tips := []
		if w.weapon == "rifle":
			for sd in ["r", "l"]:
				for fn in ["index", "middle", "ring", "pinky", "thumb"]:
					var prev: Vector3 = bone.call("hand_" + sd)
					for j in ["01", "02", "03"]:
						var p: Vector3 = bone.call("%s_%s_%s" % [fn, j, sd])
						deepest = minf(deepest, w._solid_dist(p))
						if j == "03":
							var t3: Vector3 = p + (p - prev).normalized() * sk.get_bone_pose_position(sk.find_bone("%s_03_%s" % [fn, sd])).length() * 0.9
							deepest = minf(deepest, w._solid_dist(t3))
							if fn != "thumb":
								tips.append(w._solid_dist(t3))
						prev = p
		res.append([hr.distance_to(want_r), hl.distance_to(want_l), palm, tip, rad_to_deg(wrapf(2.0 * atan2(tq.y, tq.w), -PI, PI)), deepest, tips, _wrists(w)])
	sk.skeleton_updated.connect(cb)
	await frames(3)
	sk.skeleton_updated.disconnect(cb)
	var d: Array = res[res.size() - 1]
	check(d[0] < 0.03 and d[1] < 0.04, "%s: hands on the grips (right %.1f cm, left %.1f cm off)" % [what, d[0] * 100, d[1] * 100])
	if anim.weapon.weapon == "rifle":
		# the support hand holds the shroud (underside at y 0.0275, sides x +-0.032): the palm just under it
		var palm: Vector3 = d[2]
		var tip: Vector3 = d[3]
		print("    %s: left palm %s, middle fingertip %s (weapon frame, cm)" % [what, (palm * 100).snapped(Vector3.ONE * 0.1), (tip * 100).snapped(Vector3.ONE * 0.1)])
		check(palm.y > -0.025 and palm.y < 0.04 and palm.x > 0.0 and palm.x < 0.08 and palm.z > 0.15 and palm.z < 0.5,
				"%s: the left palm on the shroud's lower left side" % what)
		var tips: Array = d[6]
		var on := 0
		for t in tips:
			if t < 0.03:
				on += 1
		check(tip.x < -0.01 and tip.y < 0.06, "%s: the left fingers wrap under the shroud to its right side" % what)
		check(d[5] > 0.004 and on >= 6, "%s: the fingers close on the rifle, not through it (deepest %.1f cm from the bone line, %d of 8 fingertips on it)" % [what, d[5] * 100, on])
		# (no twist bones: past ~55 degrees the wrist's skin visibly wrings; the captured motion stays
		# within about -40..+10)
		check(absf(d[4]) < 55.0, "%s: the left wrist isn't wrung (twist %.0f degrees)" % [what, d[4]])
		_wrists_ok(what, d[7])
