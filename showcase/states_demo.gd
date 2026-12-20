## The shooter state map, played through on the MakeHuman character with a live overlay showing the
## active locomotion, upper-body and override states:
##   godot --path . --rendering-driver opengl3 --rendering-method gl_compatibility --resolution 1280x720 \
##       --write-movie out/f.png --fixed-fps 30 res://showcase/states_demo.tscn
## It starts on a 1.6 m platform (walking off it falls and lands hard), then runs through sprint,
## crouch, reload, prone, crawl, getting up, a jump, a pistol swap, a melee jab and a grenade,
## and is then shot: a flinch and stagger (the leg wound makes it limp), the lower spine (downed: it
## crawls) and the heart (death: the ragdoll takes over).
## CLOSE=R or CLOSE=L films the arms and the weapon close up from the right or the left; END=seconds stops
## early; BENCH=1 prints how smooth the motion is (BENCH=2 also writes every frame to user://).
extends Node3D

var g: GoreComponent
var anim: CharacterAnimator
var cam: Camera3D
var map: Control
var caption: Label
var t := 0.0
var frame := 0
var _cam_target := Vector3.ZERO
var _events := []
var _move := Vector3.ZERO
var _rec := []            # BENCH: head, right hand, pelvis on the final pose, per frame
var _last := []           # the latest final pose (the skeleton doesn't update every frame)

const PLATFORM_TOP := 1.6


func _ready() -> void:
	_build_world()
	var model: Node3D = (load("res://makehuman_male.glb") as PackedScene).instantiate()
	var holder := Node3D.new()
	holder.name = "Soldier"
	add_child(holder)
	holder.add_child(model)
	holder.global_position = Vector3(0, PLATFORM_TOP, 0.2)
	g = GoreComponent.new()
	holder.add_child(g)
	cam = Camera3D.new()
	cam.fov = 48
	add_child(cam)
	_overlay()
	_script()


func _build_world() -> void:
	var env := WorldEnvironment.new()
	var e := Environment.new()
	e.background_mode = Environment.BG_COLOR
	e.background_color = Color(0.5, 0.57, 0.65)
	e.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	e.ambient_light_color = Color(0.62, 0.64, 0.68)
	e.ambient_light_energy = 0.55
	env.environment = e
	add_child(env)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-52, 35, 0)
	sun.shadow_enabled = true
	add_child(sun)
	_block(Vector3(0, -0.1, 10), Vector3(40, 0.2, 60), Color(0.5, 0.51, 0.47))          # ground
	_block(Vector3(0, PLATFORM_TOP / 2, -1.5), Vector3(4, PLATFORM_TOP, 7.0), Color(0.42, 0.4, 0.37))   # platform
	for z in [6.0, 12.0, 18.0, 24.0]:                                                     # distance markers
		_block(Vector3(-2.6, 0.02, z), Vector3(0.6, 0.04, 0.08), Color(0.8, 0.78, 0.7), false)


func _block(pos: Vector3, size: Vector3, c: Color, solid := true) -> void:
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = size
	mi.mesh = bm
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	m.roughness = 0.9
	mi.material_override = m
	mi.position = pos
	add_child(mi)
	if solid:
		var body := StaticBody3D.new()
		body.collision_layer = 1
		var cs := CollisionShape3D.new()
		var bs := BoxShape3D.new()
		bs.size = size
		cs.shape = bs
		body.add_child(cs)
		body.position = pos
		add_child(body)


# --------------------------------------------------------------------------------------- script
func _at(time: float, text: String, f: Callable) -> void:
	_events.append([time, text, f])


func _script() -> void:
	var fwd := Vector3(0, 0, 1)
	_at(0.0, "Idle, rifle at hip ready", func(): pass)
	_at(2.0, "Aiming down sights", func(): anim.weapon.aim(true))
	for k in 3:
		_at(2.7 + 0.3 * k, "Firing (additive recoil over the aim)", func(): anim.weapon.fire())
	_at(3.8, "Back to hip ready", func(): anim.weapon.aim(false))
	_at(4.2, "Walking", func(): _move = fwd)
	_at(6.6, "Walking off the ledge: falling, then a hard landing", func(): pass)
	_at(9.8, "Sprinting: the rifle carried high", func(): anim.sprint = true)
	_at(12.0, "Easing off the sprint, crouching", func(): anim.sprint = false; anim.set_stance("crouch"))
	_at(13.6, "Crouch walk", func(): pass)
	_at(15.3, "Crouch idle", func(): _move = Vector3.ZERO)
	_at(15.7, "Reload: old magazine dropped, a fresh one from the pouch", func(): anim.weapon.reload())
	_at(18.3, "Going prone", func(): anim.set_stance("prone"))
	_at(20.6, "Prone: aiming and firing", func(): anim.weapon.aim(true))
	for k in 2:
		_at(21.1 + 0.35 * k, "Prone: aiming and firing", func(): anim.weapon.fire())
	_at(21.9, "Crawling (on the belly)", func(): anim.weapon.aim(false); _move = fwd)
	_at(24.4, "Getting up", func(): _move = Vector3.ZERO; anim.set_stance("stand"))
	_at(26.6, "Walking", func(): _move = fwd)
	_at(27.3, "Jump: takeoff, falling, a soft landing", func(): anim.jump())
	_at(29.0, "Swap to the pistol (rifle slung on the back)", func(): _move = Vector3.ZERO; anim.weapon.swap())
	_at(30.4, "Pistol: aiming and firing", func(): anim.weapon.aim(true))
	for k in 2:
		_at(30.9 + 0.35 * k, "Pistol: aiming and firing", func(): anim.weapon.fire())
	_at(31.8, "Swap back to the rifle", func(): anim.weapon.aim(false); anim.weapon.swap())
	_at(33.3, "Melee: a rifle jab", func(): anim.weapon.melee())
	_at(34.3, "Grenade: fetch, cock back, throw", func(): anim.weapon.throw_grenade())
	_at(36.0, "Walking", func(): _move = fwd)
	_at(36.8, "Hit in the left thigh: a flinch and a stagger, then a limp", func(): _shoot("thigh_l", Vector3(0.6, 0.1, -1), 45.0))
	_at(39.6, "Hit in the lower spine: downed, crawling", func(): _shoot_spine())
	_at(43.0, "Hit in the heart: death, the ragdoll takes over", func(): _shoot_heart())


func _shoot(bone: String, from_dir: Vector3, damage: float) -> void:
	var sk := g.skeleton
	var p := sk.global_transform * sk.get_bone_global_pose(sk.find_bone(bone)) * Vector3(0, 0.15, 0)
	var dir := -from_dir.normalized()
	anim.stumble_chance = 1.0
	g.shoot(p - dir * 0.09, dir, damage)


func _shoot_spine() -> void:
	var sk := g.skeleton
	var p := sk.global_transform * sk.get_bone_global_pose(sk.find_bone("spine_01")).origin
	# across the small of the back, just behind the vertebrae (a round from in front or behind would
	# also go through the abdomen, which bleeds out)
	var holder := g.get_parent() as Node3D
	var fwd := holder.global_basis.z.normalized()
	var side := -holder.global_basis.x.normalized()
	var at := p - fwd * 0.03
	g.shoot(at - side * 0.2, side, 22.0)
	if not g.medical.paralysed_legs:      # (the round may miss the cord: make sure, for the film)
		g.medical.add_internal("spine_lumbar", 0.8)
	if OS.get_environment("STATES_LOG") != "":
		print("after spine shot: state ", g.medical.state, " conscious ", g.medical.is_conscious(), " paralysed ", g.medical.paralysed_legs, " ragdolled ", g._ragdolled, " log ", g.medical.log.slice(-6) if "log" in g.medical else "")


func _shoot_heart() -> void:
	GoreInternals.ensure(g)
	var c := Vector3.ZERO
	var n := 0
	for mi in GoreInternals.organ_nodes(g):
		if mi.get_meta("organ") == "heart":
			c += mi.global_transform * mi.mesh.get_aabb().get_center()
			n += 1
	c /= maxf(n, 1)
	var dir := Vector3(-0.3, -0.05, -1).normalized()
	g.shoot(c - dir * 0.14, dir, 80.0)
	if g.medical.state in [GoreMedical.State.OK, GoreMedical.State.UNCONSCIOUS]:
		g.medical.add_internal("heart", 0.9)


func _process(delta: float) -> void:
	if g._ready_done and anim == null:
		g.medical.pain_unconscious_chance = 0.0
		GoreRagdollBuilder.build(g)
		anim = CharacterAnimator.new()
		anim.drive = true
		anim.armed = true
		g.get_parent().add_child(anim)
		anim.weapon.grenade_thrown.connect(_on_grenade)
		if OS.get_environment("BENCH") != "":
			var sk := g.skeleton
			sk.skeleton_updated.connect(func():
				_last = []
				for b in ["head", "hand_r", "pelvis"]:
					_last.append(sk.global_transform * sk.get_bone_global_pose(sk.find_bone(b)).origin))
		_cam_target = (g.get_parent() as Node3D).global_position
		cam.global_position = _cam_target + Vector3(3.4, 1.7, 3.6)
	if anim == null:
		return
	for e in _events:
		if e[0] <= t and e[0] > t - delta - 1e-6:
			caption.text = e[1]
			(e[2] as Callable).call()
	anim.move_input = _move
	if OS.get_environment("BENCH") != "" and _last.size() == 3:
		_rec.append([caption.text if caption.text != "" else "-"] + _last)
	t += delta
	frame += 1
	_follow(delta)
	map.queue_redraw()
	if OS.get_environment("STATES_LOG") != "" and frame % 15 == 0:
		print("%5.1f %-13s %-16s %-10s %-11s y%.2f z%.2f %s" % [t, anim.loco_state, anim.weapon.state, anim.override_state, anim.current.replace("cmu/", ""), (g.get_parent() as Node3D).global_position.y, (g.get_parent() as Node3D).global_position.z, caption.text])
	if t > (float(OS.get_environment("END")) if OS.get_environment("END") != "" else 47.0):
		if OS.get_environment("BENCH") != "":
			_bench()
		get_tree().quit()


func _on_grenade(body: RigidBody3D) -> void:
	get_tree().create_timer(1.7).timeout.connect(func():
		if not is_instance_valid(body):
			return
		var p := body.global_position
		body.queue_free()
		var light := OmniLight3D.new()
		light.light_color = Color(1.0, 0.7, 0.35)
		light.light_energy = 12.0
		light.omni_range = 9.0
		add_child(light)
		light.global_position = p + Vector3.UP * 0.4
		var ball := MeshInstance3D.new()
		var sm := SphereMesh.new()
		ball.mesh = sm
		var m := StandardMaterial3D.new()
		m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		m.albedo_color = Color(1.0, 0.65, 0.25, 0.85)
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		ball.material_override = m
		add_child(ball)
		ball.global_position = p
		var tw := create_tween()
		tw.tween_property(ball, "scale", Vector3.ONE * 2.6, 0.35)
		tw.parallel().tween_property(m, "albedo_color:a", 0.0, 0.35)
		tw.parallel().tween_property(light, "light_energy", 0.0, 0.4)
		tw.tween_callback(ball.queue_free)
		tw.tween_callback(light.queue_free))


func _follow(delta: float) -> void:
	var holder := g.get_parent() as Node3D
	var sk := g.skeleton
	var hips := sk.global_transform * sk.get_bone_global_pose(sk.find_bone("pelvis")).origin
	var close := OS.get_environment("CLOSE")       # a close look at the arms and the weapon
	var want := Vector3(hips.x, holder.global_position.y + (1.2 if close != "" else 0.85), hips.z)
	if anim.loco_state in ["prone", "crawl"] or anim.override_state in ["downed", "death"]:
		want.y = hips.y + 0.25
	var rate := 3.0 if close == "" else 9.0       # close up, keep up with a sprint
	_cam_target = _cam_target.lerp(want, 1.0 - exp(-delta * rate))
	var off := Vector3(3.3, 1.5, 3.5)
	if close == "R":
		off = Vector3(1.5, 0.3, 1.4)
	elif close == "L":
		off = Vector3(-1.6, 0.3, 1.2)
	cam.global_position = cam.global_position.lerp(_cam_target + off, 1.0 - exp(-delta * rate))
	cam.look_at(_cam_target, Vector3.UP)


# -------------------------------------------------------------------------------------- overlay
func _overlay() -> void:
	var layer := CanvasLayer.new()
	add_child(layer)
	map = Control.new()
	map.set_anchors_preset(Control.PRESET_FULL_RECT)
	map.draw.connect(_draw_map)
	layer.add_child(map)
	caption = Label.new()
	caption.position = Vector2(24, 664)
	caption.size = Vector2(760, 40)
	caption.add_theme_font_size_override("font_size", 22)
	caption.add_theme_color_override("font_color", Color(1, 1, 1))
	caption.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.8))
	caption.add_theme_constant_override("outline_size", 5)
	layer.add_child(caption)


const LOCO := [["idle", "walk", "sprint"], ["crouch idle", "crouch walk", ""], ["prone", "crawl", ""]]
const AIR := ["jump", "falling", "land"]
const UPPER := [["hip ready", "aiming", "firing"], ["reload", "swap weapon", "melee / grenade"]]
const OVER := ["hit flinch", "stagger", "downed", "death"]


func _draw_map() -> void:
	if anim == null:
		return
	var font := ThemeDB.fallback_font
	var x0 := 832.0
	var w := 132.0
	var h := 28.0
	var gap := 8.0
	map.draw_rect(Rect2(x0 - 14, 12, 1280 - x0 + 4, 568), Color(0.06, 0.07, 0.09, 0.72))
	var y := 24.0
	var teal := Color(0.11, 0.62, 0.46)
	var coral := Color(0.85, 0.36, 0.19)
	var purple := Color(0.5, 0.45, 0.85)
	var title := func(text: String, yy: float) -> void:
		map.draw_string(font, Vector2(x0, yy + 14), text, HORIZONTAL_ALIGNMENT_LEFT, -1, 15, Color(0.85, 0.87, 0.9))
	var box := func(text: String, x: float, yy: float, bw: float, on: bool, c: Color) -> void:
		if text == "":
			return
		var r := Rect2(x, yy, bw, h)
		if on:
			map.draw_rect(r, c)
		else:
			map.draw_rect(r, Color(1, 1, 1, 0.05))
		map.draw_rect(r, c if on else Color(1, 1, 1, 0.22), false, 1.0)
		var tw := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, 14).x
		map.draw_string(font, Vector2(x + (bw - tw) / 2, yy + 19), text, HORIZONTAL_ALIGNMENT_LEFT, -1, 14,
				Color(1, 1, 1) if on else Color(0.72, 0.74, 0.78))
	title.call("Locomotion: grounded", y)
	y += 24
	for row in LOCO:
		for i in row.size():
			box.call(row[i], x0 + i * (w + gap), y, w, anim.loco_state == row[i], teal)
		y += h + gap
	title.call("Locomotion: airborne", y + 2)
	y += 26
	for i in AIR.size():
		box.call(AIR[i], x0 + i * (w + gap), y, w, anim.loco_state == AIR[i], coral)
	y += h + 18
	var up_state: String = anim.weapon.state if anim.weapon else ""
	title.call("Upper body: %s" % (anim.weapon.weapon if anim.weapon else "-"), y)
	y += 24
	for row in UPPER:
		for i in row.size():
			box.call(row[i], x0 + i * (w + gap), y, w, up_state == row[i], purple)
		y += h + gap
	y += 10
	title.call("Full-body overrides", y)
	y += 24
	var ow := (3 * w + 2 * gap - 3 * gap) / 4.0
	for i in OVER.size():
		box.call(OVER[i], x0 + i * (ow + gap), y, ow, anim.override_state == OVER[i], coral)
	y += h + 14
	var detail := anim.loco_detail
	var clip := anim.current.replace("cmu/", "")
	map.draw_string(font, Vector2(x0, y + 12), "clip: %s%s" % [clip, ("   (" + detail + ")") if detail != "" else ""],
			HORIZONTAL_ALIGNMENT_LEFT, -1, 13, Color(0.75, 0.77, 0.8))
	map.draw_string(font, Vector2(x0, y + 32), "speed %.1f m/s   stance %s" % [anim.speed, anim.stance_mode],
			HORIZONTAL_ALIGNMENT_LEFT, -1, 13, Color(0.75, 0.77, 0.8))



## Jerk (m/s³, third difference) of the head, right hand and pelvis through the run, ignoring the
## ragdoll at the end: overall 99th percentile, and the worst moments with what was happening.
func _bench() -> void:
	var rows := _rec.slice(0, int(42.5 * 30))
	var dt := 1.0 / 30.0
	var all := []
	var worst := []
	for i in range(3, rows.size()):
		var j := 0.0
		for k in [1, 2, 3]:
			var p0: Vector3 = rows[i][k]
			var p1: Vector3 = rows[i - 1][k]
			var p2: Vector3 = rows[i - 2][k]
			var p3: Vector3 = rows[i - 3][k]
			j = maxf(j, ((p0 - 3.0 * p1 + 3.0 * p2 - p3) / (dt * dt * dt)).length())
		all.append(j)
		worst.append([j, i, rows[i][0]])
	if OS.get_environment("BENCH") == "2":       # every row, for a closer look
		var f := FileAccess.open("user://bench_rows.csv", FileAccess.WRITE)
		for i in rows.size():
			var line := "%.4f" % (i * dt)
			for k in [1, 2, 3]:
				var v: Vector3 = rows[i][k]
				line += ",%.5f,%.5f,%.5f" % [v.x, v.y, v.z]
			f.store_line(line + "," + str(rows[i][0]).replace(",", ";"))
		print("rows: ", ProjectSettings.globalize_path("user://bench_rows.csv"))
	all.sort()
	worst.sort_custom(func(a, b): return a[0] > b[0])
	print("jerk p50 %.0f  p90 %.0f  p99 %.0f  max %.0f m/s^3" % [all[all.size() / 2], all[int(all.size() * 0.9)], all[int(all.size() * 0.99)], all[all.size() - 1]])
	var seen := {}
	var n := 0
	for w in worst:
		if seen.has(w[2]) or n >= 8:
			continue
		seen[w[2]] = true
		n += 1
		print("  %6.0f at %5.2f s  %s" % [w[0], w[1] / 30.0, w[2]])
