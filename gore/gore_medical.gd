## Medical simulation for one character, modelled on ACE3's medical system (Arma 3) and extended with
## internal organs. Written from ACE3's documented mechanics and constants, not its code.
##
## Six body parts: head, body, left/right arm, left/right leg. Each holds open wounds (type, size,
## bleeding) that can be bandaged (and may reopen), a tourniquet (limbs) and a fracture (limbs; can be
## splinted). Vitals are simulated once a second:
##   * cardiac output  = stroke volume (95 mL) x heart rate, scaled down once blood volume drops below
##     half (3 L);
##   * blood loss / s  = wound bleeding (sum over parts, capped per part, limb bleeding stopped by
##     tourniquets) x cardiac output (at least 5% of normal) x 100 / peripheral resistance;
##   * blood pressure  = cardiac output x resistance (systolic / diastolic scaled);
##   * heart rate drifts towards a target that rises with pain, low oxygen and blood loss
##     (compensation), and with medication; it falls away once blood volume is critical;
##   * SpO2 follows breathing (lung or airway injuries reduce it) and circulation;
##   * pain fades slowly; medication suppresses it.
## Blood volume starts at 6 L; class II / III / IV haemorrhage below 5.1 / 4.2 / 3.6 L; death below 3 L.
## Cardiac arrest (class IV haemorrhage, heart rate outside 20-220, collapsed pressure, heart injury,
## oxygen starvation, overdose) kills after `cardiac_arrest_time` unless CPR restores a rhythm.
## Unconsciousness: heavy bleeding, low blood volume, low oxygen, severe pain; a stable patient wakes
## up with a 5% chance every 15 s (more often with epinephrine).
## Organs hit by a shot add internal bleeding a bandage can't stop (only surgery), collapse a lung,
## stop the heart, or (the brain) kill outright.
class_name GoreMedical
extends Node

signal state_changed(state: int)
signal wounded(part: String, wound: Dictionary)
signal fractured(part: String)
signal died(cause: String)

enum State { OK, UNCONSCIOUS, CARDIAC_ARREST, DEAD }

const PARTS := ["head", "body", "left_arm", "right_arm", "left_leg", "right_leg"]
const LIMBS := ["left_arm", "right_arm", "left_leg", "right_leg"]

## Wound types: bleeding and pain at full size, and what they can cause.
const WOUND_TYPES := {
	"abrasion": {"bleeding": 0.001, "pain": 0.4},
	"avulsion": {"bleeding": 0.1, "pain": 1.0, "limp": true},
	"contusion": {"bleeding": 0.0, "pain": 0.3},
	"crush": {"bleeding": 0.05, "pain": 0.8, "limp": true, "fracture": true},
	"cut": {"bleeding": 0.01, "pain": 0.1},
	"laceration": {"bleeding": 0.05, "pain": 0.2},
	"velocity": {"bleeding": 0.2, "pain": 0.9, "limp": true, "fracture": true},
	"puncture": {"bleeding": 0.05, "pain": 0.4, "limp": true},
}

## Internal injuries: bleeding no bandage stops, and other effects.
const ORGANS := {
	"brain": {"bleeding": 0.0, "fatal": 0.3},
	"cerebellum": {"bleeding": 0.0, "fatal": 0.3},
	"heart": {"bleeding": 0.7, "arrest": 0.5},
	"aorta": {"bleeding": 1.2},
	"lung_l": {"bleeding": 0.15, "breathing": 0.55},
	"lung_r": {"bleeding": 0.15, "breathing": 0.55},
	"trachea": {"bleeding": 0.05, "breathing": 0.35},
	"liver": {"bleeding": 0.35},
	"spleen": {"bleeding": 0.25},
	"kidney_l": {"bleeding": 0.15},
	"kidney_r": {"bleeding": 0.15},
	"pancreas": {"bleeding": 0.1},
	"stomach": {"bleeding": 0.05},
	"small_intestine": {"bleeding": 0.05},
	"abdomen": {"bleeding": 0.3},
	"colon": {"bleeding": 0.05},
	"bladder": {"bleeding": 0.03},
	"oesophagus": {"bleeding": 0.05},
	"gallbladder": {"bleeding": 0.03},
	"spine_cervical": {"fatal": 0.5},
	"spine_thoracic": {"paralysis": true},
	"spine_lumbar": {"paralysis": true},
}

## Bandages: how much wound they close (1 = one full-size wound), and the chance a dressed wound
## reopens later (velocity wounds and avulsions reopen more).
const BANDAGES := {
	"basic": {"effectiveness": 5.0, "reopen": 0.0},
	"field_dressing": {"effectiveness": 1.0, "reopen": 0.1},
	"packing": {"effectiveness": 0.9, "reopen": 0.05},
	"elastic": {"effectiveness": 1.2, "reopen": 0.2},
	"quikclot": {"effectiveness": 0.8, "reopen": 0.07},
}

## Medications: heart-rate change [min, max] by current rate (<55, 55-110, >110), pain suppression,
## seconds to full effect, seconds in the system, safe doses, resistance (viscosity) change.
const MEDICATIONS := {
	"morphine": {"hr": [[-10, -20], [-10, -30], [-10, -35]], "pain": 0.8, "peak": 30.0, "time": 1800.0, "max_dose": 4, "res": -10.0},
	"epinephrine": {"hr": [[10, 20], [10, 50], [10, 40]], "pain": 0.0, "peak": 10.0, "time": 120.0, "max_dose": 9, "res": 0.0},
	"adenosine": {"hr": [[-7, -10], [-15, -30], [-15, -35]], "pain": 0.0, "peak": 15.0, "time": 120.0, "max_dose": 5, "res": 0.0},
	"painkillers": {"hr": [[-5, -10], [-5, -15], [-5, -17]], "pain": 0.35, "peak": 60.0, "time": 420.0, "max_dose": 5, "res": 5.0},
}

const DEFAULT_BLOOD := 6.0
const CLASS_2 := 5.1
const CLASS_3 := 4.2
const CLASS_4 := 3.6
const FATAL_BLOOD := 3.0
const STROKE_VOLUME := 0.095          # L
const DEFAULT_HR := 80.0
const DEFAULT_RES := 100.0
const DEFAULT_SPO2 := 97.0
const IV_RATE := 0.0041667            # L/s
const PART_BLEED_CAP := {"head": 0.9, "body": 1.0, "left_arm": 0.3, "right_arm": 0.3, "left_leg": 0.5, "right_leg": 0.5}
const LIMP_DAMAGE := 0.3
const FRACTURE_DAMAGE := 0.5
const TOURNIQUET_PAIN_AFTER := 120.0
const TOURNIQUET_PAIN_RATE := 0.004
const PAIN_FADE_TIME := 900.0

@export var bleeding_coefficient := 1.0
@export var pain_coefficient := 1.0
@export var fracture_chance := 0.8
## Seconds in cardiac arrest before death.
@export var cardiac_arrest_time := 300.0
@export_range(0.0, 1.0) var cpr_success_chance := 0.4
## Unconscious and stable: chance to wake every `wake_check_interval` seconds.
@export_range(0.0, 1.0) var wake_chance := 0.05
@export var wake_check_interval := 15.0
## A wound that leaves pain above the threshold knocks the patient out with this chance.
@export_range(0.0, 1.0) var pain_unconscious_chance := 0.1
@export_range(0.0, 1.0) var pain_unconscious_threshold := 0.8
## Damage (summed over wounds) that kills: to the head, and to the whole body.
@export var fatal_head_damage := 1.0
@export var fatal_total_damage := 4.0
## Simulation step, seconds of game time.
@export var tick := 1.0

var state := State.OK
var cause_of_death := ""
var blood_volume := DEFAULT_BLOOD
var heart_rate := DEFAULT_HR
var blood_pressure := Vector2(80, 120)      # diastolic, systolic
var spo2 := DEFAULT_SPO2
var pain := 0.0
var pain_suppression := 0.0
var peripheral_resistance := DEFAULT_RES
var breathing := 1.0                        # 1 = normal; lung / airway injuries lower it
var paralysed_legs := false
var wounds := {}                            # part -> [ {type, size, bleeding, damage, bandaged, reopen_at} ]
var internal := {}                          # organ -> severity
var part_damage := {}                       # part -> summed damage
var tourniquets := {}                       # part -> time applied (-1 none)
var fractures := {}                         # part -> 0 none, 1 fractured, 2 splinted
var medications: Array[Dictionary] = []
var ivs: Array[Dictionary] = []             # {type, left (L)}
var cpr_active := false
var arrest_elapsed := 0.0
var wound_bleeding := 0.0                   # current external + internal bleeding rate (ACE units)
var blood_loss_rate := 0.0                  # L/s
var log: Array[String] = []

var _time := 0.0
var _accum := 0.0
var _wake_accum := 0.0
var _cpr_accum := 0.0
var _arrest_check := 0.0


func _init() -> void:
	name = "GoreMedical"
	for p in PARTS:
		wounds[p] = []
		part_damage[p] = 0.0
		tourniquets[p] = -1.0
		fractures[p] = 0


func _process(delta: float) -> void:
	_accum += delta
	while _accum >= tick:
		_accum -= tick
		step(tick)


# ----------------------------------------------------------------------------------- injuries

## Adds a wound. size 0..1 (0.15 small, 0.5 medium, 1 large); damage: how much trauma it is (about
## 0.1 for a graze, 1 for a rifle round through a limb). Returns the wound.
func add_wound(part: String, type: String, size: float, damage := -1.0) -> Dictionary:
	if state == State.DEAD or not wounds.has(part):
		return {}
	var t: Dictionary = WOUND_TYPES.get(type, WOUND_TYPES.velocity)
	size = clampf(size, 0.02, 1.0)
	if damage < 0.0:
		damage = size * 1.5
	var w := {"type": type, "size": size, "bleeding": size * float(t.bleeding), "damage": damage,
			"bandaged": false, "reopen_at": -1.0, "time": _time}
	(wounds[part] as Array).append(w)
	part_damage[part] = float(part_damage[part]) + damage
	pain = clampf(pain + size * float(t.pain) * pain_coefficient, 0.0, 1.0)
	if t.get("fracture", false) and LIMBS.has(part) and damage > FRACTURE_DAMAGE and randf() < fracture_chance:
		fracture(part)
	_note("%s: %s wound (%s)" % [part, type, _size_name(size)])
	wounded.emit(part, w)
	if state == State.OK and perceived_pain() > pain_unconscious_threshold and randf() < pain_unconscious_chance:
		_note("passed out from pain")
		_set_state(State.UNCONSCIOUS)
	_check_fatal_damage()
	_compute_bleeding()
	_update_state()
	return w


## A bone in `part` is broken (by a bullet striking it, a fall...).
func fracture(part: String) -> void:
	if not fractures.has(part) or fractures[part] == 1:
		return
	fractures[part] = 1
	pain = clampf(pain + 0.3 * pain_coefficient, 0.0, 1.0)
	_note("%s: fractured" % part)
	fractured.emit(part)


## An organ injured by a shot: severity 0..1 (1 = struck directly, less for the cavity's reach).
func add_internal(organ: String, severity: float) -> void:
	if state == State.DEAD:
		return
	var o: Dictionary = ORGANS.get(organ, {"bleeding": 0.05})
	var prev: float = internal.get(organ, 0.0)
	internal[organ] = clampf(prev + severity, 0.0, 1.0)
	pain = clampf(pain + 0.25 * severity * pain_coefficient, 0.0, 1.0)
	if o.has("breathing"):
		breathing = minf(breathing, lerpf(1.0, float(o.breathing), clampf(severity, 0.0, 1.0)))
	if o.get("paralysis", false) and severity >= 0.5:
		paralysed_legs = true
	_note("internal: %s (%d%%)" % [organ, int(severity * 100)])
	if o.has("fatal") and internal[organ] >= float(o.fatal):
		die("%s destroyed" % organ)
		return
	if o.has("arrest") and internal[organ] >= float(o.arrest):
		_enter_arrest("%s injury" % organ)
	_compute_bleeding()
	_update_state()


func die(cause: String) -> void:
	if state == State.DEAD:
		return
	cause_of_death = cause
	heart_rate = 0.0
	blood_pressure = Vector2.ZERO
	_note("DEAD: " + cause)
	_set_state(State.DEAD)
	died.emit(cause)


# ----------------------------------------------------------------------------------- treatment

## Dresses the worst open wound on `part`. Returns true if anything was dressed.
func bandage(part: String, kind := "field_dressing") -> bool:
	var b: Dictionary = BANDAGES.get(kind, BANDAGES.field_dressing)
	var budget := float(b.effectiveness)
	var did := false
	while budget > 0.0:
		var worst: Dictionary = {}
		for w in wounds.get(part, []):
			if not w.bandaged and float(w.bleeding) > 0.0 and (worst.is_empty() or float(w.bleeding) > float(worst.bleeding)):
				worst = w
		if worst.is_empty():
			break
		if float(worst.size) > budget:
			# Not enough to close it: it bleeds less.
			worst.bleeding = float(worst.bleeding) * (1.0 - budget / float(worst.size))
			worst.size = float(worst.size) - budget
			budget = 0.0
		else:
			budget -= float(worst.size)
			worst.bandaged = true
			var reopen := float(b.reopen) * (2.0 if worst.type in ["velocity", "avulsion"] else 1.0)
			if randf() < reopen:
				worst.reopen_at = _time + randf_range(120.0, 200.0)
		did = true
	if did:
		_note("%s: bandaged (%s)" % [part, kind])
	return did


func apply_tourniquet(part: String) -> bool:
	if not LIMBS.has(part) or tourniquets[part] >= 0.0:
		return false
	tourniquets[part] = _time
	_note("%s: tourniquet on" % part)
	return true


func remove_tourniquet(part: String) -> bool:
	if tourniquets.get(part, -1.0) < 0.0:
		return false
	tourniquets[part] = -1.0
	_note("%s: tourniquet off" % part)
	return true


func splint(part: String) -> bool:
	if fractures.get(part, 0) != 1:
		return false
	fractures[part] = 2
	_note("%s: splinted" % part)
	return true


## Gives a medication (see MEDICATIONS). Over the safe dose there's a growing risk of cardiac arrest.
func give(medication: String) -> void:
	if not MEDICATIONS.has(medication) or state == State.DEAD:
		return
	var m: Dictionary = MEDICATIONS[medication]
	var band := 0 if heart_rate < 55.0 else (1 if heart_rate <= 110.0 else 2)
	var hr_range: Array = m.hr[band]
	medications.append({"name": medication, "t0": _time, "peak": m.peak, "time": m.time,
			"hr": randf_range(float(hr_range[0]), float(hr_range[1])), "pain": m.pain, "res": m.res})
	var doses := medications.filter(func(x): return x.name == medication).size()
	_note("%s given (dose %d)" % [medication, doses])
	if doses > int(m.max_dose) and randf() < 0.3 * (doses - int(m.max_dose)):
		_enter_arrest("%s overdose" % medication)


## Starts an IV: "blood", "plasma" or "saline", in litres.
func iv(type := "blood", litres := 1.0) -> void:
	ivs.append({"type": type, "left": litres})
	_note("IV %s %.1f L" % [type, litres])


## Back to healthy: no wounds, full blood, normal vitals (a respawn).
func reset() -> void:
	for p in PARTS:
		wounds[p] = []
		part_damage[p] = 0.0
		tourniquets[p] = -1.0
		fractures[p] = 0
	internal.clear()
	medications.clear()
	ivs.clear()
	blood_volume = DEFAULT_BLOOD
	heart_rate = DEFAULT_HR
	blood_pressure = Vector2(80, 120)
	spo2 = DEFAULT_SPO2
	pain = 0.0
	breathing = 1.0
	paralysed_legs = false
	cpr_active = false
	cause_of_death = ""
	wound_bleeding = 0.0
	blood_loss_rate = 0.0
	_set_state(State.OK)


## Stitches the dressed wounds of a part shut (surgical kit): they can no longer reopen. Returns how
## many were stitched.
func stitch(part: String) -> int:
	var ws: Array = wounds.get(part, [])
	var n := 0
	for i in range(ws.size() - 1, -1, -1):
		if ws[i].bandaged:
			ws.remove_at(i)
			n += 1
	if n > 0:
		_note("%s: %d wound(s) stitched" % [part, n])
	return n


## Whether a personal aid kit can be used: no open bleeding, enough blood, a steady heart.
func pak_allowed() -> bool:
	_compute_bleeding()
	return state != State.DEAD and state != State.CARDIAC_ARREST and wound_bleeding < 0.001 \
			and blood_volume >= CLASS_2 and heart_rate > 40.0 and heart_rate < 160.0


## Personal aid kit: treats a stable patient fully (wounds, fractures, pain, organs, medication).
func full_heal() -> bool:
	if not pak_allowed():
		return false
	for p in PARTS:
		wounds[p] = []
		part_damage[p] = 0.0
		fractures[p] = 0
		tourniquets[p] = -1.0
	internal.clear()
	medications.clear()
	breathing = 1.0
	paralysed_legs = false
	pain = 0.0
	blood_volume = maxf(blood_volume, CLASS_2)
	_note("treated with a personal aid kit")
	_compute_bleeding()
	return true


## Surgery: closes internal bleeding (and reopened wounds) over time. Here: at once.
func surgery() -> void:
	for organ in internal.keys():
		if float(ORGANS.get(organ, {}).get("bleeding", 0.0)) > 0.0:
			internal[organ] = 0.0
	_note("surgery: internal bleeding controlled")


func set_cpr(active: bool) -> void:
	cpr_active = active and state == State.CARDIAC_ARREST
	_cpr_accum = 0.0


# ----------------------------------------------------------------------------------- queries

func is_conscious() -> bool:
	return state == State.OK


## Limping: a leg with an open limp-causing wound over the damage threshold, a fracture that isn't
## splinted, or paralysis.
func limping() -> bool:
	if paralysed_legs:
		return true
	for p in ["left_leg", "right_leg"]:
		if fractures[p] == 1:
			return true
		for w in wounds[p]:
			if not w.bandaged and WOUND_TYPES.get(w.type, {}).get("limp", false) and float(w.damage) > LIMP_DAMAGE:
				return true
	return false


func can_sprint() -> bool:
	return not limping() and fractures.left_leg == 0 and fractures.right_leg == 0


## Extra weapon sway from arm fractures and pain (0 = none).
func aim_sway() -> float:
	var s := perceived_pain() * 0.5
	for p in ["left_arm", "right_arm"]:
		s += 1.0 if fractures[p] == 1 else (0.3 if fractures[p] == 2 else 0.0)
	return s


func perceived_pain() -> float:
	return clampf(pain - pain_suppression, 0.0, 1.0)


func hemorrhage_class() -> int:
	if blood_volume < CLASS_4:
		return 4
	if blood_volume < CLASS_3:
		return 3
	if blood_volume < CLASS_2:
		return 2
	return 1 if blood_volume < DEFAULT_BLOOD else 0


func cardiac_output() -> float:
	var entering := clampf((blood_volume / DEFAULT_BLOOD - 0.5) / 0.5, 0.0, 1.0)
	return entering * STROKE_VOLUME * heart_rate / 60.0


## Bleeding rate of each part (external wounds not dressed, limbs with tourniquets stopped).
func part_bleeding() -> Dictionary:
	var out := {}
	for p in PARTS:
		var s := 0.0
		if tourniquets[p] < 0.0:
			for w in wounds[p]:
				if not w.bandaged:
					s += float(w.bleeding)
		out[p] = s
	return out


func internal_bleeding() -> float:
	var s := 0.0
	for organ in internal.keys():
		s += float(ORGANS.get(organ, {}).get("bleeding", 0.05)) * float(internal[organ])
	return s


func summary() -> String:
	var st: String = ["OK", "UNCONSCIOUS", "CARDIAC ARREST", "DEAD"][state]
	return "%s  HR %d  BP %d/%d  SpO2 %d%%  blood %.2f L  loss %.0f mL/min  pain %d%%" % [st, heart_rate,
			blood_pressure.y, blood_pressure.x, spo2, blood_volume, blood_loss_rate * 60000.0, perceived_pain() * 100.0]


# ----------------------------------------------------------------------------------- simulation

## One simulation step of `dt` seconds (called by _process; call directly to fast-forward).
func step(dt: float) -> void:
	if state == State.DEAD:
		return
	_time += dt
	# Dressed wounds that reopen.
	for p in PARTS:
		for w in wounds[p]:
			if w.bandaged and float(w.reopen_at) > 0.0 and _time >= float(w.reopen_at):
				w.bandaged = false
				w.reopen_at = -1.0
				_note("%s: wound reopened" % p)
	# Medications.
	var hr_adjust := 0.0
	var supp := 0.0
	var res_adjust := 0.0
	for i in range(medications.size() - 1, -1, -1):
		var m := medications[i]
		var t := _time - float(m.t0)
		if t >= float(m.time):
			medications.remove_at(i)
			continue
		var k := minf(pow(t / float(m.peak), 2.0), 1.0) * (float(m.time) - t) / float(m.time)
		hr_adjust += float(m.hr) * k
		supp += float(m.pain) * k
		res_adjust += float(m.res) * k
	pain_suppression = clampf(supp, 0.0, 1.0)
	peripheral_resistance = DEFAULT_RES + res_adjust
	# Bleeding: per-part caps (limbs bleed into a body that may itself be bleeding).
	_compute_bleeding()
	var co := cardiac_output()
	blood_loss_rate = wound_bleeding * maxf(co, 0.05 * STROKE_VOLUME * DEFAULT_HR / 60.0) \
			* (DEFAULT_RES / maxf(peripheral_resistance, 1.0)) * bleeding_coefficient
	# A body can't bleed faster than its heart pumps.
	blood_loss_rate = minf(blood_loss_rate, maxf(co, 0.02))
	if state == State.CARDIAC_ARREST and not cpr_active:
		blood_loss_rate *= 0.25   # no pressure behind it
	blood_volume -= blood_loss_rate * dt
	# IV fluids.
	for i in range(ivs.size() - 1, -1, -1):
		var v := ivs[i]
		var add := minf(IV_RATE * dt, float(v.left))
		v.left = float(v.left) - add
		blood_volume = minf(blood_volume + add, DEFAULT_BLOOD)
		if float(v.left) <= 0.0:
			ivs.remove_at(i)
	# Pain: fades slowly; tourniquets left on start to hurt.
	pain = maxf(pain - dt / PAIN_FADE_TIME, 0.0)
	for p in LIMBS:
		if tourniquets[p] >= 0.0 and _time - float(tourniquets[p]) > TOURNIQUET_PAIN_AFTER:
			pain = minf(pain + TOURNIQUET_PAIN_RATE * dt, 1.0)
	# Oxygen: breathing and circulation.
	var circulating := clampf(co / (STROKE_VOLUME * DEFAULT_HR / 60.0), 0.0, 1.0)
	var target_spo2 := DEFAULT_SPO2 * breathing * (0.4 + 0.6 * circulating) if state != State.CARDIAC_ARREST else 20.0
	if cpr_active:
		target_spo2 = 60.0
	spo2 = clampf(spo2 + (target_spo2 - spo2) * minf(0.08 * dt, 1.0), 0.0, 100.0)
	# Heart.
	_update_heart(dt, hr_adjust)
	blood_pressure = Vector2(roundf(cardiac_output() * peripheral_resistance * 6.3157894),
			roundf(cardiac_output() * peripheral_resistance * 9.4736842))
	if state == State.CARDIAC_ARREST:
		arrest_elapsed += dt
		if cpr_active:
			_cpr_accum += dt
			if _cpr_accum >= 15.0:   # one round of CPR
				_cpr_accum = 0.0
				if blood_volume > CLASS_4 and randf() < cpr_success_chance:
					heart_rate = 40.0
					arrest_elapsed = 0.0
					cpr_active = false
					_note("CPR: rhythm restored")
					_set_state(State.UNCONSCIOUS)
		if state == State.CARDIAC_ARREST and arrest_elapsed >= cardiac_arrest_time:
			die("cardiac arrest")
			return
	if blood_volume < FATAL_BLOOD:
		die("blood loss")
		return
	_update_state()
	# Waking up.
	if state == State.UNCONSCIOUS:
		_wake_accum += dt
		var interval := wake_check_interval * (0.33 if medications.any(func(m): return m.name == "epinephrine") else 1.0)
		if _wake_accum >= interval:
			_wake_accum = 0.0
			if _stable() and randf() < wake_chance:
				_note("woke up")
				_set_state(State.OK)


func _compute_bleeding() -> void:
	var pb := part_bleeding()
	var core_bleed := minf(minf(pb.head, PART_BLEED_CAP.head) + minf(pb.body, PART_BLEED_CAP.body), 1.0)
	var limb_bleed := 0.0
	for p in LIMBS:
		limb_bleed += minf(pb[p], PART_BLEED_CAP[p])
	limb_bleed = minf(limb_bleed, 1.0) * (1.0 - core_bleed)
	wound_bleeding = core_bleed + limb_bleed + internal_bleeding()


func _update_heart(dt: float, hr_adjust: float) -> void:
	if state == State.CARDIAC_ARREST:
		heart_rate = randf_range(25.0, 35.0) if cpr_active else 0.0
		return
	var target := 0.0
	var change := 0.0
	if blood_volume > CLASS_4:
		var mean_bp := (2.0 / 3.0) * blood_pressure.y + (1.0 / 3.0) * blood_pressure.x
		target = DEFAULT_HR
		if blood_volume < CLASS_3:
			var target_bp := 107.0 * blood_volume / DEFAULT_BLOOD
			target = heart_rate * target_bp / maxf(mean_bp, 45.0)
		var p := perceived_pain()
		if p > 0.2:
			target = maxf(target, 80.0 + 50.0 * p)
		target += (DEFAULT_SPO2 - spo2) * 2.0
		target = maxf(target + hr_adjust, 0.0)
		change = roundf(target - heart_rate) / 2.0
	else:
		change = -roundf(heart_rate / 10.0)
	if change < 0.0:
		heart_rate = maxf(heart_rate + dt * change, target)
	else:
		heart_rate = minf(heart_rate + dt * change, target)


func _stable() -> bool:
	return blood_volume >= CLASS_2 and wound_bleeding < 0.05 and heart_rate > 40.0 and heart_rate < 160.0 \
			and spo2 > 85.0 and perceived_pain() < 0.8


func _update_state() -> void:
	if state == State.DEAD or state == State.CARDIAC_ARREST:
		return
	# Fatal vitals -> cardiac arrest.
	if blood_volume < CLASS_4:
		_enter_arrest("class IV haemorrhage")
		return
	if heart_rate < 20.0 or heart_rate > 220.0:
		_enter_arrest("heart rate %d" % heart_rate)
		return
	if blood_pressure.y < 50.0 and blood_pressure.x < 40.0 and heart_rate < 40.0:
		_enter_arrest("circulatory collapse")
		return
	if spo2 < 50.0:
		_enter_arrest("hypoxia")
		return
	if heart_rate < 30.0 and _time >= _arrest_check:
		_arrest_check = _time + 5.0
		if randf() < 0.4 + 0.6 * (30.0 - heart_rate) / 10.0:
			_enter_arrest("bradycardia")
			return
	# Unconscious.
	if state == State.OK and (wound_bleeding > 0.5 or blood_volume < CLASS_3 or spo2 < 75.0):
		_note("lost consciousness")
		_set_state(State.UNCONSCIOUS)


func _enter_arrest(reason: String) -> void:
	if state == State.DEAD or state == State.CARDIAC_ARREST:
		return
	arrest_elapsed = 0.0
	heart_rate = 0.0
	blood_pressure = Vector2.ZERO
	cpr_active = false
	_note("CARDIAC ARREST: " + reason)
	_set_state(State.CARDIAC_ARREST)


func _check_fatal_damage() -> void:
	if float(part_damage.head) >= fatal_head_damage:
		die("head trauma")
		return
	var total := 0.0
	for p in PARTS:
		total += float(part_damage[p])
	if total >= fatal_total_damage:
		die("trauma")


func _set_state(s: int) -> void:
	if s == state:
		return
	state = s
	state_changed.emit(s)


func _note(text: String) -> void:
	log.append("[%5.1f] %s" % [_time, text])
	if log.size() > 40:
		log.remove_at(0)


static func _size_name(size: float) -> String:
	return "small" if size < 0.25 else ("medium" if size < 0.6 else "large")
