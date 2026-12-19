## Self-test for GoreMedical (the ACE3-style medical simulation). No scene needed.
## Run:  godot --headless --path <project> -s res://gore/tests/test_medical.gd
extends SceneTree

var fails := 0


func check(cond: bool, msg: String) -> void:
	print(("PASS  " if cond else "FAIL  ") + msg)
	if not cond:
		fails += 1


func _initialize() -> void:
	seed(7)
	var m := GoreMedical.new()
	_run(m)
	m.free()
	print("\n%d failure(s)" % fails)
	quit(1 if fails > 0 else 0)


func fresh() -> GoreMedical:
	var m := GoreMedical.new()
	m.fracture_chance = 0.0
	return m


func run_for(m: GoreMedical, seconds: float) -> void:
	for i in int(seconds):
		m.step(1.0)


func _run(_m0: GoreMedical) -> void:
	# Healthy at rest.
	var m := fresh()
	run_for(m, 60)
	check(m.state == GoreMedical.State.OK and absf(m.heart_rate - 80.0) < 1.0 and m.blood_volume == 6.0,
			"healthy: steady at 80 bpm, 6 L — " + m.summary())
	check(m.blood_pressure.y > 110 and m.blood_pressure.y < 130 and m.blood_pressure.x > 70 and m.blood_pressure.x < 90,
			"healthy blood pressure ~120/80 (%d/%d)" % [m.blood_pressure.y, m.blood_pressure.x])
	m.free()

	# A rifle round through the thigh, untreated: bleeds, heart rate climbs, bleeds out in minutes.
	m = fresh()
	m.add_wound("left_leg", "velocity", 0.5, 0.4)
	m.add_wound("left_leg", "avulsion", 1.0, 0.6)
	check(m.limping(), "leg wound: limping")
	run_for(m, 30)
	check(m.blood_loss_rate > 0.0 and m.heart_rate > 85.0, "bleeding raises heart rate (%d bpm, %.0f mL/min)" % [m.heart_rate, m.blood_loss_rate * 60000])
	var t := 30
	var cls3 := -1
	while m.state != GoreMedical.State.DEAD and t < 3600:
		m.step(1.0)
		t += 1
		if cls3 < 0 and m.hemorrhage_class() >= 3:
			cls3 = t
	check(cls3 > 0 and cls3 < 900, "class III haemorrhage after %d s" % cls3)
	check(m.state == GoreMedical.State.DEAD and t > 120 and t < 2400, "untreated: dies after %d s (%s)" % [t, m.cause_of_death])
	m.free()

	# Same wound, tourniquet then dressing: survives.
	m = fresh()
	m.add_wound("left_leg", "velocity", 0.5, 0.4)
	m.add_wound("left_leg", "avulsion", 1.0, 0.6)
	run_for(m, 20)
	m.apply_tourniquet("left_leg")
	run_for(m, 5)
	check(m.blood_loss_rate == 0.0, "tourniquet stops limb bleeding")
	m.bandage("left_leg", "basic")
	m.remove_tourniquet("left_leg")
	run_for(m, 5)
	check(m.blood_loss_rate == 0.0, "dressed: no bleeding with the tourniquet off")
	run_for(m, 600)
	check(m.state != GoreMedical.State.DEAD and m.blood_volume > 5.0, "treated: survives — " + m.summary())
	m.free()

	# Tourniquet left on starts to hurt.
	m = fresh()
	m.apply_tourniquet("right_arm")
	run_for(m, 400)
	check(m.pain > 0.1, "tourniquet left on hurts (pain %.2f)" % m.pain)
	m.free()

	# Fractures and splints.
	m = fresh()
	m.fracture("right_leg")
	check(m.limping() and not m.can_sprint(), "broken leg: limping, no sprint")
	m.splint("right_leg")
	check(not m.limping() and not m.can_sprint(), "splinted: walks, still can't sprint")
	m.fracture("left_arm")
	check(m.aim_sway() > 0.9, "broken arm: weapon sway")
	m.free()

	# Pain and morphine.
	m = fresh()
	m.add_wound("body", "velocity", 0.6, 0.6)
	m.bandage("body", "basic")
	var p0 := m.perceived_pain()
	m.give("morphine")
	run_for(m, 40)
	check(p0 > 0.4 and m.perceived_pain() < p0 * 0.4, "morphine suppresses pain (%.2f -> %.2f)" % [p0, m.perceived_pain()])
	check(m.heart_rate < 95.0, "morphine slows the heart (%d)" % m.heart_rate)
	m.free()

	# Heart shot: cardiac arrest, death after the timer; CPR can restore a rhythm.
	m = fresh()
	m.add_internal("heart", 1.0)
	check(m.state == GoreMedical.State.CARDIAC_ARREST and m.heart_rate == 0.0, "heart shot: cardiac arrest")
	m.surgery()
	run_for(m, 299)
	check(m.state == GoreMedical.State.CARDIAC_ARREST, "still saveable at 299 s")
	run_for(m, 2)
	check(m.state == GoreMedical.State.DEAD and m.cause_of_death == "cardiac arrest", "dies when the arrest timer runs out")
	m.free()
	var revived := 0
	for i in 20:
		m = fresh()
		m.cardiac_arrest_time = 200.0
		m._enter_arrest("test")
		m.set_cpr(true)
		run_for(m, 150)
		if m.state == GoreMedical.State.UNCONSCIOUS or m.state == GoreMedical.State.OK:
			revived += 1
		m.free()
	check(revived >= 15, "CPR restores a rhythm (%d of 20 within 150 s)" % revived)

	# Brain: dead at once. Lung: oxygen falls.
	m = fresh()
	m.add_internal("brain", 1.0)
	check(m.state == GoreMedical.State.DEAD, "brain hit: dead")
	m.free()
	m = fresh()
	m.add_internal("lung_l", 1.0)
	run_for(m, 60)
	check(m.spo2 < 70.0 and m.heart_rate > 110.0, "collapsed lung: SpO2 %d%%, HR %d" % [m.spo2, m.heart_rate])
	m.free()

	# Internal bleeding isn't stopped by bandages; surgery does it.
	m = fresh()
	m.add_internal("liver", 1.0)
	m.bandage("body", "basic")
	run_for(m, 10)
	check(m.blood_loss_rate > 0.0, "liver: bleeds internally despite dressings")
	m.surgery()
	run_for(m, 2)
	check(m.blood_loss_rate < 0.0005, "surgery controls it")
	m.free()

	# Heavy bleeding knocks you out; blood IV brings volume back; stable patients wake.
	m = fresh()
	m.pain_unconscious_chance = 0.0
	for k in 3:
		m.add_wound("body", "velocity", 1.0, 0.5)
	m.add_wound("body", "avulsion", 1.0, 0.5)
	check(m.state == GoreMedical.State.UNCONSCIOUS, "massive bleeding: unconscious")
	run_for(m, 20)
	m.bandage("body", "basic")
	var v0 := m.blood_volume
	m.iv("blood", 1.0)
	run_for(m, 240)
	check(m.blood_volume > v0 + 0.9, "blood IV restores volume (%.2f -> %.2f L)" % [v0, m.blood_volume])
	run_for(m, 900)
	check(m.state == GoreMedical.State.OK, "wakes up once stable — " + m.summary())
	m.free()

	# Overdose.
	var arrests := 0
	for i in 10:
		m = fresh()
		for k in 8:
			m.give("morphine")
		if m.state == GoreMedical.State.CARDIAC_ARREST:
			arrests += 1
		m.free()
	check(arrests >= 7, "morphine overdose risks cardiac arrest (%d of 10)" % arrests)
	_run_inventory()


func _run_inventory() -> void:
	# Inventory: counts, weight limit, transfer.
	var inv := GoreInventory.new()
	inv.max_weight = 1.0
	check(inv.add("field_dressing", 5) == 5 and inv.count("field_dressing") == 5, "inventory holds 5 field dressings")
	var fit := inv.add("blood_1000", 3)
	check(fit == 0, "weight limit: no room for a litre of blood (%.2f kg carried)" % inv.weight())
	check(inv.take("field_dressing", 2) and inv.count("field_dressing") == 3 and not inv.take("splint"), "take / missing item")
	var other := GoreInventory.new()
	var moved := inv.transfer_to(other, "medical")
	check(moved.get("field_dressing", 0) == 3 and inv.count("field_dressing") == 0, "transfer the medical kit")
	inv.free()
	other.free()

	# Treatments need equipment, take time, and only do what makes sense.
	var mine := GoreInventory.new()
	mine.add("field_dressing", 1)
	mine.add("tourniquet", 1)
	mine.add("surgical_kit", 1)
	var medic := GoreMedic.new()
	medic.inventory = mine
	var m := fresh()
	m.add_wound("left_leg", "velocity", 0.8, 0.4)
	m.add_wound("left_leg", "velocity", 0.6, 0.3)
	check(medic.check(m, null, "left_leg", "splint").contains("fracture"), "can't splint an unbroken leg")
	check(medic.check(m, null, "left_arm", "field_dressing").contains("no open wound"), "can't bandage where there's no wound")
	check(medic.check(m, null, "body", "tourniquet").contains("arm or leg"), "no tourniquet on the torso")
	check(medic.check(m, null, "left_leg", "morphine").begins_with("no "), "no morphine in the kit: " + medic.check(m, null, "left_leg", "morphine"))
	check(medic.begin(m, null, "left_leg", "field_dressing") == "" and medic.busy(), "dressing started")
	check(m.part_bleeding().left_leg > 0.0 and mine.count("field_dressing") == 1, "nothing happens until it's done")
	medic._process(4.5)
	check(not medic.busy() and mine.count("field_dressing") == 0, "4 s later: dressing used")
	var left: float = m.part_bleeding().left_leg
	check(left > 0.0, "one field dressing doesn't close both wounds (%.3f left)" % left)
	check(medic.begin(m, null, "left_leg", "field_dressing").begins_with("no "), "out of field dressings")
	# The patient's own kit is used next.
	var theirs := GoreInventory.new()
	theirs.add("field_dressing", 2)
	check(medic.begin(m, theirs, "left_leg", "field_dressing") == "", "uses the patient's dressing")
	medic.finish_now()
	check(theirs.count("field_dressing") == 1 and m.part_bleeding().left_leg == 0.0, "bleeding stopped with the patient's kit")
	# Tourniquet on and off: it comes back.
	medic.begin(m, null, "left_leg", "tourniquet")
	medic.finish_now()
	check(m.tourniquets.left_leg >= 0.0 and mine.count("tourniquet") == 0, "tourniquet applied from the kit")
	medic.begin(m, null, "left_leg", "tourniquet")
	medic.finish_now()
	check(m.tourniquets.left_leg < 0.0 and mine.count("tourniquet") == 1, "removed and back in the kit")
	# Stitching: dressed wounds can't reopen any more.
	check(medic.begin(m, null, "left_leg", "stitch") == "", "stitching started")
	medic.finish_now()
	check(m.wounds.left_leg.is_empty() and mine.has("surgical_kit"), "wounds stitched; the kit has sutures left")
	# Moving away / cancelling: nothing used.
	mine.add("morphine", 1)
	medic.begin(m, null, "body", "morphine")
	medic.cancel()
	check(not medic.busy() and mine.count("morphine") == 1, "cancelled: the injector isn't used")
	# PAK only on a stable patient.
	var p := fresh()
	p.add_wound("body", "velocity", 0.5, 0.3)
	mine.add("personal_aid_kit", 1)
	check(medic.check(p, null, "body", "pak") != "", "PAK refused while bleeding")
	p.bandage("body", "basic")
	p.fracture("right_arm")
	check(medic.begin(p, null, "body", "pak") == "", "PAK on a stable patient")
	medic.finish_now()
	check(p.fractures.right_arm == 0 and p.wounds.body.is_empty() and mine.count("personal_aid_kit") == 0, "PAK: fully treated")
	m.free()
	p.free()
	medic.free()
	mine.free()
	theirs.free()
