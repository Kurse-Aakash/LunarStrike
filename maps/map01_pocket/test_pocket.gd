## Self-test for the pocket city: the level imports with its colliders, the player starts on the platform
## beside the rails and stays on it, and can walk up a spiral stair, a compound's private stair and a residents' stair.
## Run:  godot --headless --path <project> -s res://maps/map01_pocket/test_pocket.gd
extends SceneTree

var fails := 0


func check(cond: bool, msg: String) -> void:
	printerr(("PASS  " if cond else "FAIL  ") + msg)
	if not cond:
		fails += 1


func _initialize() -> void:
	run.call_deferred()


func physics(n: int) -> void:
	for i in n:
		await physics_frame


## Walks the player round a spiral (centre c, radius r, anticlockwise seen from above, i.e. up the stair)
## for the given time; returns the height gained.
func climb(p: FPSPlayer, c: Vector3, r: float, seconds: float) -> float:
	var y0 := p.global_position.y
	Input.action_press("fps_forward")
	for i in int(seconds * 60):
		var d := p.global_position - c
		d.y = 0
		var ang := atan2(-d.z, d.x)                           # angle in Blender's plan (x east, -z north)
		# keep to the walking radius, and face along the climb (anticlockwise in plan)
		var want := Vector3(c.x + r * cos(ang), p.global_position.y, c.z - r * sin(ang))
		var tangent := Vector3(-sin(ang), 0, -cos(ang))
		var dir := (tangent + (want - p.global_position) * 1.5).normalized()
		p.rotation.y = atan2(-dir.x, -dir.z)
		await physics_frame
	Input.action_release("fps_forward")
	return p.global_position.y - y0


## Walks the player round a centre at a fixed radius for the given time; returns the angle swept (radians).
func walk_round(p: FPSPlayer, c: Vector3, r: float, seconds: float) -> float:
	var swept := 0.0
	var last := atan2(-(p.global_position - c).z, (p.global_position - c).x)
	Input.action_press("fps_forward")
	for i in int(seconds * 60):
		var d := p.global_position - c
		var ang := atan2(-d.z, d.x)
		swept += wrapf(ang - last, -PI, PI); last = ang
		var want := Vector3(c.x + r * cos(ang), p.global_position.y, c.z - r * sin(ang))
		var tangent := Vector3(-sin(ang), 0, -cos(ang))
		var dir := (tangent + (want - p.global_position) * 1.5).normalized()
		p.rotation.y = atan2(-dir.x, -dir.z)
		await physics_frame
	Input.action_release("fps_forward")
	return swept


func run() -> void:
	var scene: Node = (load("res://maps/map01_pocket/pocket_explore.tscn") as PackedScene).instantiate()
	root.add_child(scene)
	current_scene = scene
	await physics(30)
	var bodies := 0
	var ramps := 0
	var stack: Array = [scene.level]
	while stack:
		var n: Node = stack.pop_back()
		if n is StaticBody3D:
			bodies += 1
			if "ramp" in String(n.name): ramps += 1
		stack.append_array(n.get_children())
	check(bodies > 200, "level colliders imported (%d static bodies)" % bodies)
	check(ramps > 0, "stair ramps imported as collision (%d)" % ramps)
	check(scene.get_node("Lights").get_child_count() > 300, "lights placed (%d)" % scene.get_node("Lights").get_child_count())
	var p: FPSPlayer = scene.player
	await physics(60)
	check(p.is_on_floor() and absf(p.global_position.y) < 0.15, "player stands on the platform (y %.2f)" % p.global_position.y)
	check(p.global_position.x > 0.3 and p.global_position.x < 2.5, "beside the rails, the platform edge is within reach (x %.2f)" % p.global_position.x)
	check(scene.readout(p.global_position).begins_with("Level 0"), "readout: " + scene.readout(p.global_position))
	# walk south along the platform
	var z0 := p.global_position.z
	Input.action_press("fps_forward")
	await physics(90)
	Input.action_release("fps_forward")
	check(p.global_position.z - z0 > 3.0 and absf(p.global_position.y) < 0.2, "walks south along the platform (%.1f m)" % (p.global_position.z - z0))
	# out through the north gate onto Station Road: face east and walk
	p.global_position = Vector3(3.0, 0.05, -25.75)
	p.velocity = Vector3.ZERO
	p.rotation.y = deg_to_rad(-90.0)
	await physics(10)
	Input.action_press("fps_forward")
	await physics(120)
	Input.action_release("fps_forward")
	check(p.global_position.x > 6.5 and absf(p.global_position.y) < 0.2, "through the north gate onto Station Road (x %.1f)" % p.global_position.x)
	# the freight dock, west of the track: stand on it, then walk east through cargo door 2 and drop onto the track bed
	p.global_position = Vector3(-8.4, 0.05, 17.5)
	p.velocity = Vector3.ZERO
	p.rotation.y = deg_to_rad(-90.0)
	await physics(30)
	check(p.is_on_floor() and absf(p.global_position.y) < 0.15 and scene.readout(p.global_position).begins_with("Level 0"), "stands on the freight dock (y %.2f)" % p.global_position.y)
	Input.action_press("fps_forward")
	await physics(120)
	Input.action_release("fps_forward")
	await physics(30)
	check(p.global_position.x > -5.0 and p.global_position.y < -1.5, "through cargo door 2 onto the track bed (x %.1f, y %.2f)" % [p.global_position.x, p.global_position.y])
	# a public spiral stair: S2 (G2), levels -4 to +4; start on its landing at level 0 and climb anticlockwise
	var data: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://maps/map01_pocket/mapdata.json"))
	var s: Dictionary = data["stairs"].filter(func(s): return s["id"] == 2)[0]
	var c := Vector3(s["x"], 0.0, -s["y"])
	var la := deg_to_rad(float(s["landing_deg"]) + 45.0)
	p.global_position = c + Vector3(1.45 * cos(la), 0.05, -1.45 * sin(la))
	p.velocity = Vector3.ZERO
	await physics(60)
	check(p.is_on_floor() and absf(p.global_position.y) < 0.15, "stands on S2's landing at level 0 (y %.2f)" % p.global_position.y)
	p.velocity = Vector3.ZERO
	await physics(20)
	var gain := await climb(p, c, 1.45, 5.0)
	check(gain > 2.5, "climbs the public spiral stair S2 (%.2f m in 5 s)" % gain)
	# a compound's private stair: the first compound with its lowest floor at level 0 or above
	var comp: Dictionary = data["compounds"].filter(func(c): return c["k0"] >= 0 and c["k1"] > c["k0"])[0]
	var cc := Vector3(comp["x"], comp["k0"] * 3.5, -comp["y"])
	var lc := deg_to_rad(float(comp["landing_deg"]) + 30.0)
	p.global_position = cc + Vector3(1.0 * cos(lc), 0.05, -1.0 * sin(lc))
	p.velocity = Vector3.ZERO
	await physics(20)
	var gain2 := await climb(p, cc, 1.0, 5.0)
	check(gain2 > 2.5, "climbs compound C%d's private stair (%.2f m in 5 s)" % [comp["id"], gain2])
	# the residents' stair of Homes West, from its landing at level 0
	var hs: Dictionary = data["home_stairs"][0]
	var hc := Vector3(hs["x"], 0.0, -hs["y"])
	var lh := deg_to_rad(float(hs["landing_deg"]) + 30.0)
	p.global_position = hc + Vector3(1.0 * cos(lh), 0.05, -1.0 * sin(lh))
	p.velocity = Vector3.ZERO
	await physics(20)
	var gain3 := await climb(p, hc, 1.0, 5.0)
	check(gain3 > 2.5, "climbs the Homes West residents' stair (%.2f m in 5 s)" % gain3)
	# bathrooms are squares: four corners at right angles, every side 1.6 to 2.2 m
	var sq_bad := 0
	for w in data["bathrooms"]:
		var r: Array = w["room"]
		if r.size() != 4: sq_bad += 1; continue
		for i in 4:
			var qa := Vector2(r[i][0], r[i][1]); var qb := Vector2(r[(i + 1) % 4][0], r[(i + 1) % 4][1]); var qc := Vector2(r[(i + 2) % 4][0], r[(i + 2) % 4][1])
			if absf((qb - qa).length() - (qc - qb).length()) > 0.05 or (qb - qa).length() < 1.55 or (qb - qa).length() > 2.25 or absf((qb - qa).normalized().dot((qc - qb).normalized())) > 0.02: sq_bad += 1; break
	check(data["bathrooms"].size() > 400 and sq_bad == 0, "%d bathrooms, all square rooms, 1.6-2.2 m (%d not)" % [data["bathrooms"].size(), sq_bad])
	# looking up: atriums, mezzanines and street slots. Straight up from the floor of each atrium there is no slab until its
	# lit top; down through a mezzanine's void you see the floor below it; the street slots are open over level 0
	var space := scene.get_viewport().world_3d.direct_space_state
	check(data["atria"].size() >= 3 and data["mezzanines"].size() >= 2 and data["street_slots"].size() >= 2, "%d atriums, %d mezzanines, %d street slots" % [data["atria"].size(), data["mezzanines"].size(), data["street_slots"].size()])
	var at_ok := 0
	for at in data["atria"]:
		var top := Vector3(at["x"] + 2.0 * cos(deg_to_rad(120.0)), int(at["k1"]) * 3.5 + 3.0, -(at["y"] + 2.0 * sin(deg_to_rad(120.0))))      # beside the bridges
		var hit := space.intersect_ray(PhysicsRayQueryParameters3D.create(top, top - Vector3(0, 30, 0)))
		if hit and absf(hit["position"].y - int(at["k0"]) * 3.5) < 1.0: at_ok += 1
		elif hit: printerr("  atrium ray ", at["name"], " hit ", hit["collider"].get_parent().name, " y ", hit["position"].y)
	check(at_ok == data["atria"].size(), "%d of %d atriums open from top to bottom (a ray from the top lands on the bottom floor)" % [at_ok, data["atria"].size()])
	var mz_ok := 0
	for mz in data["mezzanines"]:
		var c3 := Vector3(mz["x"], 0, -mz["y"]); var best := false
		for tt in mz["tiles"]:
			var a := deg_to_rad(60.0 * tt + 60.0)          # the middle of the tile, 4 m out
			var pt := c3 + Vector3(4.0 * cos(a), (int(mz["k"]) + 1) * 3.5 + 1.0, -4.0 * sin(a))
			var hit := space.intersect_ray(PhysicsRayQueryParameters3D.create(pt, pt - Vector3(0, 6, 0)))
			if hit and absf(hit["position"].y - int(mz["k"]) * 3.5) < 1.2: best = true
			elif hit: printerr("  mezz ray ", mz["type"], " ", tt, " hit ", hit["collider"].get_parent().name, " y ", hit["position"].y)
		if best: mz_ok += 1
	check(mz_ok == data["mezzanines"].size(), "%d of %d mezzanines open to the floor below (7 m)" % [mz_ok, data["mezzanines"].size()])
	var sl_ok := 0
	for sl in data["street_slots"]:
		var pt := Vector3(sl["x"], int(sl["k"]) * 3.5 + 1.0, -(float(sl["y0"]) + float(sl["y1"])) / 2.0)
		var hit := space.intersect_ray(PhysicsRayQueryParameters3D.create(pt, pt - Vector3(0, 6, 0)))
		if hit and absf(hit["position"].y - (int(sl["k"]) - 1) * 3.5) < 0.6: sl_ok += 1
	check(sl_ok == data["street_slots"].size(), "%d of %d street slots open to the street below" % [sl_ok, data["street_slots"].size()])
	# doors and signs: every doorway has a door, all shut at the start; signs for the businesses, streets, plazas, stairs
	var dn: Array = scene.door_nodes
	check(dn.size() > 1000 and dn.all(func(d): return not d.is_open), "%d doors, all shut at the start" % dn.size())
	var kinds := {}
	for sg in data["signs"]: kinds[sg["kind"]] = kinds.get(sg["kind"], 0) + 1
	check(kinds.get("business", 0) > 300 and kinds.get("street", 0) > 50 and kinds.get("plaza", 0) >= 20 and kinds.get("stair", 0) > 80 and kinds.get("wc", 0) > 400 and scene.get_node("Signs").get_child_count() > 2000,
			"signs: %s" % str(kinds))
	# level 0 furnished by shape: every trade floor laid out from all of its tiles, those across hexagons too, with its
	# doors, bathroom door and stair landing still joined by a walkway
	var sh: Array = data["shapes"].filter(func(x): return x["k"] == 0)
	var sh_bad := sh.filter(func(x): return int(x["items"]) == 0 or not x["walk_ok"])
	var sh_x := sh.filter(func(x): return int(x["hexes"]) > 1)
	check(sh.size() >= 30 and sh_bad.size() == 0 and sh_x.size() >= 5, "level 0: %d trade floors furnished by shape (%d across hexagons), %d with no walkway or nothing in them" % [sh.size(), sh_x.size(), sh_bad.size()])
	# Homes West and East: each three hexagons packed round one corner, the stair on that corner, every flat on its landing
	for zs in data["home_stairs"]:
		var fl: Array = data["hall_homes"].filter(func(h): return Vector2(h["x"], h["y"]).distance_to(Vector2(zs["x"], zs["y"])) < 9.0)
		check(zs["cells"].size() == 3 and fl.size() >= int(zs["flats"]) and int(zs["flats"]) >= 40, "%s: three hexagons, %d flats on the landing of one stair over %d floors" % ["Homes West" if zs["zone"] == 0 else "Homes East", fl.size(), zs["k1"] - zs["k0"] + 1])
	# each residents' stair stands in a cylinder open only at its landing: out through the opening, then all the way round
	# it in the landing to every flat door: bottom, middle and top floor of each stack
	for zs in data["home_stairs"]:
		for dk in [int(zs["k0"]), int((int(zs["k0"]) + int(zs["k1"])) / 2.0), int(zs["k1"])]:
			var dc := Vector3(zs["x"], dk * 3.5, -zs["y"])
			var dla := deg_to_rad(float(zs["landing_deg"]) + 30.0)
			p.global_position = dc + Vector3(2.35 * cos(dla), 0.05, -2.35 * sin(dla))
			p.velocity = Vector3.ZERO
			await physics(15)
			var dsw := await walk_round(p, dc, 2.35, 7.0)
			check(dsw > 2.0 * PI * 0.95 and absf(p.global_position.y - dk * 3.5) < 0.2, "%s: walks right round the stair's cylinder on level %d (%.0f°)" % ["Homes West" if zs["zone"] == 0 else "Homes East", dk, rad_to_deg(dsw)])
	# level 0: side streets built over; a building left without a street merged into its neighbour, no alley rooms left
	var mg: Array = data["merged"].filter(func(m): return m["k"] == 0)
	check(mg.size() >= 10 and data["alleys"].get("0", []).size() == 0, "level 0: %d buildings merged inward, no alley rooms" % mg.size())
	# in from the street through a residents' street door (the one of Homes West on level 2), into the hallway
	var sds: Array = data["hallway_doors"].filter(func(d): return d["to"] == "street")
	check(sds.size() >= 20, "%d residents' street doors" % sds.size())
	var sd: Dictionary = sds.filter(func(d): return d["k"] == 2)[0] if sds.any(func(d): return d["k"] == 2) else sds[0]
	var n := Vector3(sd["nx"], 0.0, -sd["ny"])
	var dp := Vector3(sd["x"], sd["k"] * 3.5, -sd["y"])
	p.global_position = dp - n * 1.2 + Vector3(0, 0.05, 0)
	p.velocity = Vector3.ZERO
	p.rotation.y = atan2(-n.x, -n.z)
	await physics(20)
	# the door is shut: walking at it gets nowhere
	Input.action_press("fps_forward")
	await physics(45)
	Input.action_release("fps_forward")
	var shut_into := (p.global_position - dp).dot(n)
	check(shut_into < 0.0, "the residents' street door starts shut and stops you (%.2f m from it)" % shut_into)
	# F opens it, away from you; then in you go
	p.global_position = dp - n * 1.2 + Vector3(0, 0.05, 0)
	p.velocity = Vector3.ZERO
	await physics(10)
	var used: Dictionary = p.interact()
	check(used.has("used") and (used["used"] as PocketDoor).is_open, "F opens the door in front of you")
	await physics(40)
	Input.action_press("fps_forward")
	await physics(45)
	Input.action_release("fps_forward")
	var into := (p.global_position - dp).dot(n)
	check(into > 0.6 and absf(p.global_position.y - sd["k"] * 3.5) < 0.2, "walks in from the street through a residents' street door on level %d (%.2f m inside)" % [sd["k"], into])
	printerr("%d failures" % fails)
	quit(1 if fails else 0)
