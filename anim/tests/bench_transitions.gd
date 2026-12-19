extends SceneTree
## Measures how smooth the animation is over a patrol (start, walk, brake, turn, idle, and a limp
## coming on): the largest frame-to-frame jumps in acceleration of the head and hands, and foot slide.
##   godot --headless --path . --fixed-fps 30 -s res://anim/tests/bench_transitions.gd
func _initialize():
	run.call_deferred()
func run():
	var world := Node3D.new()
	root.add_child(world)
	current_scene = world
	var model: Node3D = (load("res://makehuman_male.glb") as PackedScene).instantiate()
	var holder := Node3D.new()
	world.add_child(holder)
	holder.add_child(model)
	var g := GoreComponent.new()
	holder.add_child(g)
	for i in 4:
		await process_frame
	while not g._ready_done:
		await process_frame
	g.medical.state_changed.disconnect(g._on_medical_state)
	g.medical.pain_unconscious_chance = 0.0
	var anim: Node = CharacterAnimator.new()
	var pts: Array[Vector3] = [Vector3(-2.5, 0, 0), Vector3(2.5, 0, 0)]
	anim.patrol = pts
	holder.add_child(anim)
	var sk := g.skeleton
	var bones := ["head", "hand_l", "hand_r", "ball_l", "ball_r"]
	var trace := {}
	for b in bones:
		trace[b] = []
	var lim := false
	var states := []
	var upd := func():
		states.append(String(anim.current) + " v%.2f" % float(anim.get("speed") if anim.get("speed") != null else 0.0))
		for b in bones:
			trace[b].append(sk.global_transform * sk.get_bone_global_pose(sk.find_bone(b)).origin)
	sk.skeleton_updated.connect(upd)
	for f in 600:   # 20 s at 30 fps
		await process_frame
		if f == 330 and not lim:
			lim = true
			g.medical.add_wound("left_leg", "velocity", 0.6, 0.5)   # a limp comes on mid-walk
	sk.skeleton_updated.disconnect(upd)
	var dt := 1.0 / 30.0
	var out := []
	for b in ["head", "hand_l", "hand_r"]:
		var p: Array = trace[b]
		var acc := []
		for i in range(1, p.size() - 1):
			acc.append(((p[i + 1] - 2.0 * p[i] + p[i - 1]) / (dt * dt)).length())
		var jerk := []
		for i in range(1, acc.size()):
			jerk.append(absf(acc[i] - acc[i - 1]))
		var imax := 0
		for i in jerk.size():
			if jerk[i] > jerk[imax]:
				imax = i
		var top: float = jerk[imax]
		var srt := jerk.duplicate()
		srt.sort()
		out.append("%s jerk p99 %.0f max %.0f @%d (%s)" % [b, srt[int(srt.size() * 0.99)], top, imax, states[mini(imax + 2, states.size() - 1)]])
	var slide := 0.0
	var n := 0
	for b in ["ball_l", "ball_r"]:
		var p: Array = trace[b]
		for i in range(1, p.size()):
			if p[i].y < 0.04 and p[i - 1].y < 0.04:
				var v := Vector2(p[i].x - p[i - 1].x, p[i].z - p[i - 1].z).length() / dt
				slide += v
				n += 1
	out.append("planted-foot slide %.2f m/s avg" % (slide / maxf(n, 1)))
	print("animation smoothness: ", ", ".join(PackedStringArray(out)))
	quit()
