## Self-test for GoreInternals (shot tracing, fracture, organ damage, lethality) and GoreKillCam,
## on the MakeHuman character (needs res://makehuman_male.glb).
## Run:  godot --headless --path <project> -s res://gore/tests/test_internals.gd
extends SceneTree

const GLB := "res://makehuman_male.glb"

var fails := 0


func check(cond: bool, msg: String) -> void:
	print(("PASS  " if cond else "FAIL  ") + msg)
	if not cond:
		fails += 1


func _initialize() -> void:
	run.call_deferred()


func frames(n: int) -> void:
	for i in n:
		await process_frame


func names(hits: Array) -> Array:
	return hits.map(func(h): return h.name)


func organ_centre(gore: GoreComponent, nm: String) -> Vector3:
	var box := AABB()
	var first := true
	for mi in GoreInternals.organ_nodes(gore):
		if mi.get_meta("organ", "") == nm:
			var b := mi.global_transform * mi.mesh.get_aabb()
			box = b if first else box.merge(b)
			first = false
	return box.get_center()


func space_q(world: Node3D, a: Vector3, b: Vector3, mask: int) -> Dictionary:
	return world.get_world_3d().direct_space_state.intersect_ray(PhysicsRayQueryParameters3D.create(a, b, mask))


func piece(gore: GoreComponent, contains: String) -> MeshInstance3D:
	for mi in GoreInternals.bone_nodes(gore):
		if GoreInternals._piece_name(mi.get_meta("pid")) == contains:
			return mi
	return null


func run() -> void:
	var world := Node3D.new()
	root.add_child(world)
	current_scene = world
	var ground := StaticBody3D.new()
	var gs := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(80, 0.2, 80)
	gs.shape = box
	gs.position = Vector3(0, -0.1, 0)
	ground.add_child(gs)
	world.add_child(ground)
	var cam := Camera3D.new()
	world.add_child(cam)
	cam.current = true

	var doc := GLTFDocument.new()
	var state := GLTFState.new()
	check(doc.append_from_file(ProjectSettings.globalize_path(GLB), state) == OK, "character loads")
	var model: Node3D = doc.generate_scene(state)
	var character := Node3D.new()
	world.add_child(character)
	character.add_child(model)
	var skel: Skeleton3D = model.find_children("*", "Skeleton3D", true, false)[0]
	var gore := GoreComponent.new()
	gore.max_health = 200.0
	character.add_child(gore)
	await frames(4)
	GoreRagdollBuilder.build(gore)
	GoreInternals.ensure(gore)
	await frames(3)

	# --- data -----------------------------------------------------------------------------
	check(GoreInternals._frac.size() >= 80, "fracture variants loaded for %d bones" % GoreInternals._frac.size())
	check(GoreInternals._frac_meshes.size() >= 1000, "fracture chunks loaded (%d)" % GoreInternals._frac_meshes.size())
	var bones := GoreInternals.bone_nodes(gore)
	var organs := GoreInternals.organ_nodes(gore)
	check(bones.size() > 150, "anatomical bone pieces traced (%d)" % bones.size())
	check(organs.size() > 10 and organs.all(func(o): return (o.material_override as ShaderMaterial) != null),
			"organs built with the damage shader (%d)" % organs.size())
	check(organs.all(func(o): return not o.visible), "internals hidden by default")

	# --- tracing --------------------------------------------------------------------------
	var hc := organ_centre(gore, "heart")
	var hits := GoreInternals.trace_segment(gore, hc + Vector3(-0.3, 0, 0), hc + Vector3(0.3, 0, 0))
	var hn := names(hits)
	check(hn.has("heart") and hn.has("lung_l") and hn.has("lung_r"), "trace through the chest: " + str(hn))
	var sorted := true
	for i in range(1, hits.size()):
		sorted = sorted and hits[i].t_in >= hits[i - 1].t_in
	check(sorted, "hits ordered along the shot")
	check(hits.all(func(h): return h.t_out >= h.t_in), "each hit has its exit after its entry")
	var bc := organ_centre(gore, "bladder")
	gore.internal_model = 1   # the anatomical model: organs traced by their triangles
	check(names(GoreInternals.trace_segment(gore, bc + Vector3(-0.3, 0.012, 0), bc + Vector3(0.3, 0.012, 0))).has("bladder"),
			"anatomical model: small-triangle organ found (bladder, off-centre line)")
	gore.internal_model = 0
	check(names(GoreInternals.trace_segment(gore, bc + Vector3(-0.3, 0.012, 0), bc + Vector3(0.3, 0.012, 0))).has("abdomen"),
			"simple model: the same line hits the lower-abdomen ellipsoid")

	# --- simple volumes: limb bone cylinders, organ ellipsoids ------------------------------
	var vols: Array = GoreVolumes.build(gore)
	var cyl := vols.filter(func(v): return v.shape == "cylinder" and not v.get("spine", false)).map(func(v): return v.name)
	var spine_v := vols.filter(func(v): return v.get("spine", false))
	var ell := vols.filter(func(v): return v.kind == "organ").map(func(v): return v.name)
	var jts := vols.filter(func(v): return v.kind == "joint").map(func(v): return v.name)
	check(cyl.size() == 8 and cyl.has("left femur") and cyl.has("right humerus") and cyl.has("left radius and ulna")
			and cyl.has("right fibula and tibia"), "one cylinder per limb segment: " + str(cyl))
	check(jts.size() == 12 and jts.has("knee left") and jts.has("shoulder right"), "a sphere at each limb joint: " + str(jts))
	check(ell.size() == 5 and ell.has("heart") and ell.has("lung_l") and ell.has("lung_r") and ell.has("abdomen"),
			"ellipsoids for the lungs, heart, lower abdomen (and brain): " + str(ell))
	check(gore._hitbox_bodies.size() >= 15, "the outer hitboxes are still there (%d)" % gore._hitbox_bodies.size())
	check(spine_v.size() >= 3, "the spinal column as cylinders along the spine bones: " + str(spine_v.map(func(v): return v.name)))
	var hand_hb: StaticBody3D = gore._hitbox_bodies[skel.find_bone("hand_l")]
	check((hand_hb.get_child(0) as CollisionShape3D).shape is BoxShape3D, "the hand hitbox is a box %s" % str(((hand_hb.get_child(0) as CollisionShape3D).shape as BoxShape3D).size))
	var hcs := hand_hb.get_child(0) as CollisionShape3D
	var hpos := hcs.global_position
	var hin2 := space_q(world, hpos + Vector3(0, 0.5, 0), hpos, gore.hitbox_layer)
	if not hin2.is_empty():
		var hex := gore.hitbox_exit(hand_hb, hin2.position, Vector3.DOWN)
		var hloc := hcs.global_transform.affine_inverse() * hex
		var hsz := (hcs.shape as BoxShape3D).size * 0.5
		check(absf(absf(hloc.x) - hsz.x) < 1e-3 or absf(absf(hloc.y) - hsz.y) < 1e-3 or absf(absf(hloc.z) - hsz.z) < 1e-3,
				"a round leaves the hand box through one of its faces")
	# Back to front through the middle of the back: the spine cylinder.
	var sp: Node3D = spine_v[spine_v.size() / 2].node
	var spc := sp.global_transform.origin
	var spine_hits := GoreInternals.trace_segment(gore, spc - Vector3(0, 0, 0.25), spc + Vector3(0, 0, 0.05))
	check(spine_hits.any(func(h): return h.kind == "bone" and String(h.name).contains("vertebra")),
			"through the middle of the back: a vertebra in the spine cylinder " + str(names(spine_hits)))
	# Through the knee: the joint and the leg bone cylinders that run through it.
	var knee: Node3D = vols.filter(func(v): return v.name == "knee right")[0].node
	var knc := knee.global_transform.origin
	var knee_hits := GoreInternals.trace_segment(gore, knc + Vector3(0, 0, 0.3), knc - Vector3(0, 0, 0.3))
	check(knee_hits.any(func(h): return h.kind == "joint") and knee_hits.any(func(h): return h.kind == "bone" and (String(h.name).contains("femur") or String(h.name).contains("tibia"))),
			"through the knee: the joint and the leg bone " + str(names(knee_hits)))
	var fem_vol: Node3D = vols.filter(func(v): return v.name == "left femur")[0].node
	# A round through the left elbow joint severs the forearm. (Kept standing: no ragdoll collapse
	# from the medical model while the rest of the tests run.)
	gore.medical.state_changed.disconnect(gore._on_medical_state)
	var elbow: Node3D = vols.filter(func(v): return v.name == "elbow left")[0].node
	var ec := elbow.global_transform.origin
	var el_hit := space_q(world, ec + Vector3(0, 0, 0.4), ec - Vector3(0, 0, 0.4), gore.hitbox_layer)
	check(not el_hit.is_empty(), "elbow: outer hitbox struck")
	if not el_hit.is_empty():
		var rs := gore.shoot(el_hit.position, Vector3(0, 0, -1), 40.0, el_hit.collider)
		check((rs.joints as Array).has("elbow left") and (rs.severed as Array).has(&"arm_lower_l") and gore._is_severed(gore._region_root[&"arm_lower_l"]),
				"through the elbow: forearm severed %s %s" % [str(rs.joints), str(rs.severed)])
		check(gore.medical.part_bleeding().left_arm > 0.25, "amputation bleeds hard (%.2f)" % gore.medical.part_bleeding().left_arm)
	# A round through the mid-forearm (not a joint) doesn't sever the arm.
	var fa: Dictionary = vols.filter(func(v): return v.name == "right radius and ulna")[0]
	var fac: Vector3 = (fa.node as Node3D).global_transform.origin
	var fa_hit := space_q(world, fac + Vector3(0, 0, 0.4), fac - Vector3(0, 0, 0.4), gore.hitbox_layer)
	if not fa_hit.is_empty():
		var rf := gore.shoot(fa_hit.position, Vector3(0, 0, -1), 40.0, fa_hit.collider)
		check((rf.severed as Array).is_empty() and not gore._is_severed(gore._region_root[&"arm_lower_r"])
				and (rf.bones_broken as Array).any(func(n): return n == "right radius" or n == "right ulna"),
				"mid-forearm: bone broken %s, arm stays on" % str(rf.bones_broken))
	gore.medical.reset()
	gore.medical.state_changed.connect(gore._on_medical_state)
	var fx := fem_vol.global_transform
	var fem_c := fx.origin
	var fside := fx.basis.y.normalized().cross(Vector3(0, 0, 1)).normalized()
	var fem_r := fx.basis.x.length()
	var through_bone := GoreInternals.trace_segment(gore, fem_c + Vector3(0, 0, 0.3), fem_c - Vector3(0, 0, 0.3))
	check(names(through_bone).has("left femur"), "a shot through the thigh's middle hits the femur cylinder")
	var off := fem_c + fside * (fem_r + 0.012)
	var beside := GoreInternals.trace_segment(gore, off + Vector3(0, 0, 0.3), off - Vector3(0, 0, 0.3))
	check(not names(beside).has("left femur"), "1 cm outside the cylinder: muscle only, no bone (%.1f cm radius)" % (fem_r * 100.0))
	var brc := organ_centre(gore, "brain")
	var hh := names(GoreInternals.trace_segment(gore, brc + Vector3(0.3, 0, 0), brc + Vector3(-0.3, 0, 0)))
	check(hh.has("brain") and hh.filter(func(n): return n.contains("parietal") or n.contains("temporal")).size() >= 2,
			"head shot passes skull, brain, skull: " + str(hh))
	var t0 := Time.get_ticks_usec()
	for i in 20:
		GoreInternals.trace_segment(gore, hc + Vector3(-0.3, 0.01 * i, 0.2), hc + Vector3(0.3, 0.01 * i, -0.2))
	var per := (Time.get_ticks_usec() - t0) / 20000.0
	check(per < 8.0, "trace cost %.2f ms per shot" % per)

	# --- shot planning / ricochet ----------------------------------------------------------
	var straight := GoreInternals.plan_shot(gore, hc + Vector3(-0.3, 0, 0), Vector3.RIGHT, 0.6)
	check(not straight.ricochet and straight.path.size() == 2, "no ricochet unless asked")
	var hip := skel.global_transform * skel.get_bone_global_pose(skel.find_bone("thigh_r")).origin
	var rd := Vector3(0.3, 0.04, -1.0).normalized()
	var rshot := GoreInternals.plan_shot(gore, hip - rd * 0.15, rd, 0.4, 1.0, 0, Vector3(1.0, 0.1, 0.0))
	var femur_hits := names(rshot.hits).filter(func(n): return n == "right femur").size()
	check(rshot.ricochet and rshot.path.size() == 3, "forced ricochet bends the path")
	check(femur_hits == 1, "the glanced bone is hit once (%d)" % femur_hits)
	var abdo := ["bladder", "colon", "small_intestine", "abdomen"]
	check(names(rshot.hits).any(func(x): return abdo.has(x)), "deflected round reaches the lower abdomen: " + str(names(rshot.hits)))

	# --- fracture ---------------------------------------------------------------------------
	var femur := piece(gore, "left femur")
	check(femur != null, "left femur piece found")
	var fp: Vector3 = femur.global_transform * femur.mesh.get_aabb().get_center()
	var n := GoreInternals.fracture(gore, femur, fp, Vector3.FORWARD)
	var holder: Node3D = femur.get_meta("broken_node") if femur.has_meta("broken_node") else null
	check(n >= 5, "femur breaks into %d chunks" % n)
	check(not femur.visible and holder != null and holder.get_child_count() == n, "intact femur swapped for its chunks")
	check(GoreInternals.fracture(gore, femur, fp, Vector3.FORWARD) == 0, "a broken bone doesn't break again")
	var t1 := Time.get_ticks_usec()
	var tib := piece(gore, "left tibia")
	GoreInternals.fracture(gore, tib, tib.global_transform * tib.mesh.get_aabb().get_center(), Vector3.FORWARD)
	check((Time.get_ticks_usec() - t1) / 1000.0 < 10.0, "fracture swap cost %.2f ms" % ((Time.get_ticks_usec() - t1) / 1000.0))
	var before := []
	for c in holder.get_children():
		before.append((c as Node3D).transform.origin)
	await frames(20)
	var moved := 0
	for i in holder.get_child_count():
		if (holder.get_child(i) as Node3D).transform.origin.distance_to(before[i]) > 0.005:
			moved += 1
	check(moved >= 1 and moved < holder.get_child_count(), "splinters fly, the remainder stays (%d of %d moved)" % [moved, holder.get_child_count()])
	var top := femur.global_transform * (femur.mesh.get_aabb().position + femur.mesh.get_aabb().size * Vector3(0.5, 0.95, 0.5))
	var pid: String = femur.get_meta("pid")
	var vars: Array = GoreInternals._frac[pid]
	var pick := func(p: Vector3) -> int:
		var pl: Vector3 = femur.global_transform.affine_inverse() * p
		var best := 0
		for k in vars.size():
			if pl.distance_to(Vector3(vars[k].c[0], vars[k].c[1], vars[k].c[2])) < pl.distance_to(Vector3(vars[best].c[0], vars[best].c[1], vars[best].c[2])):
				best = k
		return best
	check(pick.call(top) != pick.call(fp), "impact position selects a different fracture variant")

	# --- organ damage -----------------------------------------------------------------------
	var heart: MeshInstance3D = organs.filter(func(o): return o.get_meta("organ") == "heart")[0]
	GoreInternals.wound_organ(gore, heart, hc + Vector3(-0.05, 0, 0), hc + Vector3(0.05, 0, 0))
	var mat := heart.material_override as ShaderMaterial
	check(int(mat.get_shader_parameter("hole_count")) == 1, "wound channel added to the heart")
	await frames(12)
	check((mat.get_shader_parameter("hole_a")[0] as Vector4).w > 0.005, "wound channel opened")
	var r1 := GoreInternals.report(GoreInternals.trace_segment(gore, hc + Vector3(-0.3, 0, 0), hc + Vector3(0.3, 0, 0)))
	check(r1.lethal and r1.damage_mult >= 8.0, "heart shot is lethal")
	var r2 := GoreInternals.report(rshot.hits)
	check(not r2.lethal and r2.organs.size() > 0, "lower abdominal shot is not instantly lethal " + str(r2.organs))

	# --- ribcage: costal cartilages join the ribs to the sternum ----------------------------------
	var pieces := GoreInternals.bone_nodes(gore)
	var by_name := {}
	for mi in pieces:
		by_name[GoreInternals._piece_name(mi.get_meta("pid", ""))] = mi
	var carts := pieces.filter(func(mi): return mi.get_meta("cartilage", false))
	check(carts.size() == 20, "20 costal cartilages fitted (%d)" % carts.size())
	check(by_name.has("manubrium") and by_name.has("xiphoid process") and not by_name.has("manubrium of sternum"),
			"real manubrium and xiphoid (no stand-in)")
	var wv := func(mi: MeshInstance3D) -> PackedVector3Array:
		var out := PackedVector3Array()
		var arr: Array = mi.mesh.surface_get_arrays(0)
		for v in arr[Mesh.ARRAY_VERTEX]:
			out.append(mi.global_transform * v)
		return out
	var gap := func(a: PackedVector3Array, b: PackedVector3Array) -> float:
		var best := INF
		for i in range(0, a.size(), 3):
			for j in range(0, b.size(), 2):
				best = minf(best, a[i].distance_squared_to(b[j]))
		return sqrt(best)
	var sternum := PackedVector3Array()
	for nm in ["body of sternum", "manubrium", "xiphoid process"]:
		if by_name.has(nm):
			sternum.append_array(wv.call(by_name[nm]))
	var worst_rib := 0.0
	var worst_st := 0.0
	for side in ["left", "right"]:
		for o in ["first", "second", "third", "fourth", "fifth", "sixth", "seventh"]:
			var c: MeshInstance3D = by_name.get("%s %s costal cartilage" % [side, o])
			var r: MeshInstance3D = by_name.get("%s %s rib" % [side, o])
			if c == null or r == null:
				worst_rib = INF
				continue
			var cv: PackedVector3Array = wv.call(c)
			worst_rib = maxf(worst_rib, gap.call(cv, wv.call(r)))
			worst_st = maxf(worst_st, gap.call(cv, sternum))
	check(worst_rib < 0.006 and worst_st < 0.006, "true ribs 1-7 reach the sternum through their cartilage (worst gap %.1f mm to a rib, %.1f mm to the sternum)" % [worst_rib * 1000.0, worst_st * 1000.0])
	# A round through a costal cartilage punches through it: no fracture, no fragments.
	var cc: MeshInstance3D = by_name["left sixth costal cartilage"]
	var cvs: PackedVector3Array = wv.call(cc)
	var ccc := cvs[0]
	for v in cvs:
		if absf(v.y - ccc.y) < 0.02 and v.z > ccc.z:
			ccc = v
	ccc += Vector3(0, 0.0005, 0)
	var cart_hits := GoreInternals.trace_segment(gore, ccc + Vector3(0, 0, 0.2), ccc - Vector3(0, 0, 0.03))
	check(cart_hits.any(func(h): return h.kind == "cartilage"), "trace reports cartilage: " + str(cart_hits.map(func(h): return [h.kind, h.name])))

	# --- through-shot: entry / exit wounds and the cone of bone damage ---------------------------
	var spine_b := skel.find_bone("spine_03")
	var radii := gore.bullet_wound_radii(spine_b)
	check(absf(radii.y / radii.x - 2.5) < 1e-3, "exit wound is 2.5x the entry (%.1f / %.1f cm)" % [radii.y * 100.0, radii.x * 100.0])
	var space := world.get_world_3d().direct_space_state
	var tgt := hc + Vector3(-0.07, 0.03, 0.0)   # right of the sternum: ribs, lung
	var sdir := Vector3(0.0, -0.05, -1.0).normalized()
	var hin := space.intersect_ray(PhysicsRayQueryParameters3D.create(tgt - sdir, tgt + sdir, gore.hitbox_layer))
	var hout := space.intersect_ray(PhysicsRayQueryParameters3D.create(tgt + sdir, tgt - sdir, gore.hitbox_layer))
	check(not hin.is_empty() and not hout.is_empty(), "chest entry and exit found")
	var md_body: Dictionary = gore._mesh_data[0]
	for md in gore._mesh_data:
		if String((md.mi as MeshInstance3D).name).contains("casualsuit"):
			md_body = md
	var nw: int = md_body.wounds.size()
	var box_exit := gore.hitbox_exit(hin.collider, hin.position, sdir)
	check(box_exit.distance_to(hin.position) > 0.12 and (box_exit - hin.position).normalized().dot(sdir) > 0.999,
			"direct path runs to the far side of the struck hitbox (%.0f cm)" % (box_exit.distance_to(hin.position) * 100.0))
	var path_hits := GoreInternals.trace_segment(gore, hin.position - sdir * 0.02, box_exit + sdir * 0.01)
	var on_path: Array = path_hits.filter(func(h): return h.kind == "bone").map(func(h): return h.name)
	var in_cone: Array = GoreInternals.cone_bones(gore, hin.position, box_exit, radii.x, radii.y).map(
			func(e): return GoreInternals._piece_name(e.node.get_meta("pid", "")))
	var g_frag := world.find_children("BoneFragment*", "RigidBody3D", true, false).size()
	var rep := gore.shoot(hin.position, sdir, 40.0, hin.collider)
	await physics_frame
	# This line passes between the ribs: soft tissue only.
	check(on_path.is_empty() and (rep.bones_broken as Array).is_empty()
			and world.find_children("BoneFragment*", "RigidBody3D", true, false).size() == g_frag,
			"between the ribs: no bone struck, none broken, no fragments (cone held %s)" % str(in_cone))
	check(gore.medical != null and gore.medical.part_bleeding().body > 0.0 and gore.medical.internal.size() > 0,
			"medical: wounds bleed, organs injured " + str(gore.medical.internal.keys()))
	check((rep.organs_cone as Array).all(func(o): return not (rep.organs as Array).has(o)),
			"cavity organs %s listed apart from the path's %s" % [str(rep.organs_cone), str(rep.organs)])
	var ws: Array = md_body.wounds
	if ws.size() >= nw + 2:
		# Wounds are ovals of the same area as a circle of the nominal radius: compare that radius.
		var eq := func(w: Dictionary) -> float: return float(w.radius) * sqrt(float(w.get("aspect", 1.0)))
		check(absf(eq.call(ws[ws.size() - 1]) / eq.call(ws[ws.size() - 2]) - 2.5) < 0.05, "exit wound drawn 2.5x the entry on the shirt")
		check(float(ws[ws.size() - 1].aspect) > 1.25, "the exit wound is stretched, not round (%.2f : 1)" % float(ws[ws.size() - 1].aspect))

	# --- a round that strikes bone: it breaks, fragments go out through the exit ---------------
	var bin := {}
	var bexit := Vector3.ZERO
	var bpath: Array = []
	for dx in [0.0, 0.03, -0.03, 0.05, -0.05, 0.08]:
		for dy in [-0.06, -0.03, 0.0, 0.03]:
			var c := hc + Vector3(dx, dy, 0.0)
			var h1 := space.intersect_ray(PhysicsRayQueryParameters3D.create(c - sdir, c + sdir, gore.hitbox_layer))
			if h1.is_empty():
				continue
			var ex := gore.hitbox_exit(h1.collider, h1.position, sdir)
			var bh := GoreInternals.trace_segment(gore, h1.position - sdir * 0.02, ex + sdir * 0.01).filter(
					func(h): return h.kind == "bone" and not h.node.get_meta("broken", false))
			if not bh.is_empty():
				bin = h1
				bexit = ex
				bpath = bh.map(func(h): return h.name)
				break
		if not bin.is_empty():
			break
	check(not bin.is_empty(), "found a line that strikes bone: " + str(bpath))
	if not bin.is_empty():
		var bcone: Array = GoreInternals.cone_bones(gore, bin.position, bexit, radii.x, radii.y).map(
				func(e): return GoreInternals._piece_name(e.node.get_meta("pid", "")))
		var before_frag := world.find_children("BoneFragment*", "RigidBody3D", true, false).size()
		var rb := gore.shoot(bin.position, sdir, 40.0, bin.collider)
		var broken: Array = rb.bones_broken
		check(broken.size() >= 1 and broken.all(func(n): return bpath.has(n)), "the struck bones break, only those: %s of path %s" % [str(broken), str(bpath)])
		var spared := bcone.filter(func(n): return not bpath.has(n))
		check(spared.all(func(n): return not broken.has(n)), "bones only inside the cone stay whole: " + str(spared))
		check(not broken.any(func(n): return n.contains("femur") or n.contains("skull") or n.contains("parietal")), "bones outside the cone don't")
		var frags := world.find_children("BoneFragment*", "RigidBody3D", true, false).slice(before_frag)
		check(frags.size() > 0, "bone fragments blown out through the exit (%d)" % frags.size())
		var p0: Array = frags.map(func(f): return (f as Node3D).global_position)
		for i in 20:
			await physics_frame
		var outward := 0
		for i in frags.size():
			if ((frags[i] as Node3D).global_position - p0[i]).dot(sdir) > 0.05:
				outward += 1
		check(outward >= frags.size() * 0.6, "fragments fly out along the shot (%d of %d)" % [outward, frags.size()])
		var fast := frags.filter(func(f): return is_instance_valid(f) and Vector2((f as RigidBody3D).linear_velocity.x, (f as RigidBody3D).linear_velocity.z).length() > 8.0 * gore.fragment_horizontal_speed + 0.01)
		check(fast.is_empty(), "fragments leave at most %.1f m/s sideways" % (8.0 * gore.fragment_horizontal_speed))
		for i in 120:
			await physics_frame
		var below := frags.filter(func(f): return is_instance_valid(f) and (f as Node3D).global_position.y < -0.5)
		check(below.size() == frags.size(), "fragments fall on through the floor " + str(frags.map(func(f): return (f as Node3D).global_position if is_instance_valid(f) else null)))
		await create_timer(GoreInternals.FRAGMENT_FALL_TIME).timeout
		check(frags.all(func(f): return not is_instance_valid(f)), "and are freed after %.0f s" % GoreInternals.FRAGMENT_FALL_TIME)
		check(gore.medical.internal.size() > 0, "medical after both shots: " + gore.medical.summary())

	# --- kill cam ---------------------------------------------------------------------------
	var kc := GoreKillCam.new()
	kc.approach_time = 0.2
	kc.close_time = 0.2
	kc.inside_speed = 2.0
	kc.hold_time = 0.1
	kc.recover_time = 0.2
	world.add_child(kc)
	var brain := organ_centre(gore, "brain")
	var res := {}
	kc.finished.connect(func(r): res.merge(r))
	# (The target may be lying down by now, unconscious: shoot down onto the head, clear of the arms.)
	var severed_before := gore._severed.size()
	kc.play(gore, brain + Vector3(4, 12, 2), brain, 60.0, {"ricochet_chance": 0.0})
	check(Engine.time_scale < 0.1, "kill cam slows time")
	for i in 400:
		await process_frame
		if not res.is_empty():
			break
	check(not res.is_empty(), "kill cam finished")
	check(res.get("organs", []).has("brain") and res.get("killed", false), "head shot kill: " + str(res.get("organs")))
	check(absf(Engine.time_scale - 1.0) < 1e-4, "time scale restored")
	check(gore.enable_dismemberment and gore._severed.size() == severed_before + (res.get("severed", []) as Array).size(),
			"nothing severed during the kill cam (only at its end, at joints: %s)" % str(res.get("severed", [])))
	check(organs.all(func(o): return not o.visible) and cam.current, "x-ray and camera restored")
	await physics_frame
	var neck := skel.find_bone("neck_01")
	var pel := skel.find_bone("pelvis")
	var rest_len := skel.get_bone_global_rest(neck).origin.distance_to(skel.get_bone_global_rest(pel).origin)
	for i in 150:
		await physics_frame
	var mx := 0.0
	for pb in skel.find_children("*", "PhysicalBone3D", true, false):
		mx = maxf(mx, (pb as PhysicalBone3D).linear_velocity.length())
	var now_len := (skel.get_bone_global_pose(neck).origin).distance_to(skel.get_bone_global_pose(pel).origin)
	check(mx < 10.0, "ragdoll stable after the kill (max speed %.2f m/s)" % mx)
	check(absf(now_len - rest_len) < 0.05, "ragdoll keeps its proportions (%.3f vs %.3f m)" % [now_len, rest_len])

	print("%d failure(s)" % fails)
	quit(1 if fails > 0 else 0)
