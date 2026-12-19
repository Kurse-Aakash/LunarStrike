## Carries out medical treatments (ACE3-style): each takes time, needs the right equipment from the
## medic's inventory (or the patient's), and only applies when it makes sense (a fracture to splint, an
## open wound to bandage...). Attach to whoever treats: the player, or an AI medic.
##
##   medic.inventory = player_inventory
##   var why := medic.begin(target.medical, target_inventory, "left_leg", "tourniquet")
##   if why != "": print("can't: ", why)
##   # ...medic.progress() goes 0 -> 1, then the treatment applies (treatment_finished).
class_name GoreMedic
extends Node

signal treatment_started(id: String, part: String, seconds: float)
signal treatment_finished(id: String, part: String, result: String)
signal treatment_cancelled(id: String, part: String)

## id -> {label, items (alternatives, one used), time (s), part (needs a body part), limb, kind}
const TREATMENTS := {
	"bandage": {"label": "Bandage", "items": ["bandage"], "time": 4.0, "kind": "bandage", "bandage": "basic"},
	"field_dressing": {"label": "Field dressing", "items": ["field_dressing"], "time": 4.0, "kind": "bandage", "bandage": "field_dressing"},
	"packing_bandage": {"label": "Packing bandage", "items": ["packing_bandage"], "time": 5.0, "kind": "bandage", "bandage": "packing"},
	"elastic_bandage": {"label": "Elastic bandage", "items": ["elastic_bandage"], "time": 4.0, "kind": "bandage", "bandage": "elastic"},
	"quikclot": {"label": "QuikClot", "items": ["quikclot"], "time": 4.0, "kind": "bandage", "bandage": "quikclot"},
	"tourniquet": {"label": "Tourniquet on/off", "items": ["tourniquet"], "time": 6.0, "kind": "tourniquet", "limb": true},
	"splint": {"label": "Splint", "items": ["splint"], "time": 7.0, "kind": "splint", "limb": true},
	"morphine": {"label": "Morphine", "items": ["morphine"], "time": 4.0, "kind": "drug"},
	"epinephrine": {"label": "Epinephrine", "items": ["epinephrine"], "time": 4.0, "kind": "drug"},
	"adenosine": {"label": "Adenosine", "items": ["adenosine"], "time": 4.0, "kind": "drug"},
	"painkillers": {"label": "Painkillers", "items": ["painkillers"], "time": 3.0, "kind": "drug"},
	"iv": {"label": "IV (blood/plasma/saline)", "items": ["blood_1000", "blood_500", "blood_250", "plasma_500", "saline_500"], "time": 8.0, "kind": "iv"},
	"cpr": {"label": "CPR on/off", "items": [], "time": 1.0, "kind": "cpr"},
	"stitch": {"label": "Stitch wounds", "items": ["surgical_kit"], "time": 8.0, "kind": "stitch"},
	"surgery": {"label": "Field surgery", "items": ["surgical_kit"], "time": 20.0, "kind": "surgery"},
	"pak": {"label": "Personal aid kit", "items": ["personal_aid_kit"], "time": 15.0, "kind": "pak"},
}
const ORDER := ["field_dressing", "packing_bandage", "elastic_bandage", "quikclot", "bandage", "tourniquet", "splint",
		"morphine", "epinephrine", "adenosine", "painkillers", "iv", "cpr", "stitch", "surgery", "pak"]

## The medic's own equipment.
@export var inventory: GoreInventory
## Use the patient's equipment before the medic's (ACE3's "consume from patient first").
@export var patient_items_first := false
## Treatment times are divided by this (a trained medic works faster).
@export var speed := 1.0

var active := ""                 # treatment in progress
var _part := ""
var _patient: GoreMedical
var _patient_inv: GoreInventory
var _t := 0.0
var _total := 0.0


func _process(delta: float) -> void:
	if active == "":
		return
	if not is_instance_valid(_patient) or _patient.state == GoreMedical.State.DEAD and TREATMENTS[active].kind != "cpr":
		cancel()
		return
	_t += delta
	if _t >= _total:
		_finish()


func busy() -> bool:
	return active != ""


func progress() -> float:
	return clampf(_t / maxf(_total, 1e-3), 0.0, 1.0) if busy() else 0.0


## Why a treatment can't be done right now ("" if it can).
func check(patient: GoreMedical, patient_inv: GoreInventory, part: String, id: String) -> String:
	if not TREATMENTS.has(id):
		return "unknown treatment"
	if patient == null or patient.state == GoreMedical.State.DEAD:
		return "patient is dead"
	var t: Dictionary = TREATMENTS[id]
	if t.get("limb", false) and not GoreMedical.LIMBS.has(part):
		return "only on an arm or leg"
	match String(t.kind):
		"bandage":
			if not patient.wounds[part].any(func(w): return not w.bandaged and float(w.bleeding) > 0.0):
				return "no open wound on the " + part.replace("_", " ")
		"tourniquet":
			if patient.tourniquets[part] >= 0.0:
				return ""   # removing it needs no item
		"splint":
			if patient.fractures[part] != 1:
				return "no unsplinted fracture there"
		"cpr":
			if patient.state != GoreMedical.State.CARDIAC_ARREST:
				return "the heart is beating"
			return ""
		"stitch":
			if not patient.wounds[part].any(func(w): return w.bandaged):
				return "no dressed wound to stitch"
		"surgery":
			if patient.internal_bleeding() <= 0.0:
				return "no internal bleeding"
		"pak":
			if not patient.pak_allowed():
				return "stop the bleeding and stabilise first"
	if _find_item(t.items, patient_inv) == []:
		return "no " + " / ".join(PackedStringArray((t.items as Array).map(func(i): return GoreInventory.item_name(i))))
	return ""


## Starts a treatment. Returns "" if started, else why not.
func begin(patient: GoreMedical, patient_inv: GoreInventory, part: String, id: String) -> String:
	if busy():
		return "busy"
	var why := check(patient, patient_inv, part, id)
	if why != "":
		return why
	active = id
	_part = part
	_patient = patient
	_patient_inv = patient_inv
	_t = 0.0
	_total = float(TREATMENTS[id].time) / maxf(speed, 0.05)
	if TREATMENTS[id].kind == "tourniquet" and patient.tourniquets[part] >= 0.0:
		_total *= 0.6
	treatment_started.emit(id, part, _total)
	return ""


func cancel() -> void:
	if not busy():
		return
	var id := active
	active = ""
	treatment_cancelled.emit(id, _part)


## Finishes the current treatment at once (tests, cheats).
func finish_now() -> void:
	if busy():
		_finish()


func _find_item(alts: Array, patient_inv: GoreInventory) -> Array:
	var invs: Array = [patient_inv, inventory] if patient_items_first else [inventory, patient_inv]
	for id in alts:
		for inv in invs:
			if inv != null and (inv as GoreInventory).has(id):
				return [inv, id]
	return []


func _finish() -> void:
	var id := active
	var part := _part
	var m := _patient
	var t: Dictionary = TREATMENTS[id]
	active = ""
	# Re-check: things may have changed while working.
	if check(m, _patient_inv, part, id) != "":
		treatment_finished.emit(id, part, "")
		return
	var src := _find_item(t.items, _patient_inv)
	var inv: GoreInventory = src[0] if not src.is_empty() else null
	var item: String = src[1] if not src.is_empty() else ""
	var result := ""
	match String(t.kind):
		"bandage":
			inv.take(item)
			m.bandage(part, t.bandage)
			result = "%s on the %s" % [GoreInventory.item_name(item), part.replace("_", " ")]
		"tourniquet":
			if m.tourniquets[part] >= 0.0:
				m.remove_tourniquet(part)
				if inventory:
					inventory.add("tourniquet")   # back in the medic's pouch
				result = "tourniquet removed"
			else:
				inv.take(item)
				m.apply_tourniquet(part)
				result = "tourniquet on the " + part.replace("_", " ")
		"splint":
			inv.take(item)
			m.splint(part)
			result = "splinted the " + part.replace("_", " ")
		"drug":
			inv.take(item)
			m.give(id)
			result = id
		"iv":
			inv.take(item)
			var parts := item.split("_")
			m.iv(parts[0], float(parts[1]) / 1000.0)
			result = GoreInventory.item_name(item)
		"cpr":
			m.set_cpr(not m.cpr_active)
			result = "CPR" if m.cpr_active else "CPR stopped"
		"stitch":
			var n := m.stitch(part)
			for i in n:
				inv.use_charge(item)
			result = "%d wound(s) stitched" % n
		"surgery":
			inv.use_charge(item)
			m.surgery()
			result = "internal bleeding controlled"
		"pak":
			inv.take(item)
			result = "fully treated" if m.full_heal() else ""
	treatment_finished.emit(id, part, result)
