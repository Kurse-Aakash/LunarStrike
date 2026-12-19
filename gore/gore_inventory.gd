## A carried inventory: item id -> count, with a weight limit. The item table covers the ACE3-style
## medical equipment (bandages, tourniquets, splints, autoinjectors, IV bags, surgical kit, personal
## aid kit); add your own entries to ITEMS (or register_item at runtime) for anything else.
##
##   var inv := GoreInventory.new()
##   inv.add("field_dressing", 6)
##   if inv.take("morphine"): ...
class_name GoreInventory
extends Node

signal changed(item: String, count: int)

## id -> {name, weight (kg), stack (max per slot, for display), category, desc, reusable}
static var ITEMS := {
	"bandage": {"name": "Bandage (basic)", "weight": 0.02, "category": "medical", "desc": "Closes several wounds; doesn't reopen."},
	"field_dressing": {"name": "Field dressing", "weight": 0.03, "category": "medical", "desc": "Closes one wound. Can reopen."},
	"packing_bandage": {"name": "Packing bandage", "weight": 0.03, "category": "medical", "desc": "Packs deep wounds. Rarely reopens."},
	"elastic_bandage": {"name": "Elastic bandage", "weight": 0.03, "category": "medical", "desc": "Closes more per bandage; often reopens."},
	"quikclot": {"name": "QuikClot", "weight": 0.03, "category": "medical", "desc": "Haemostatic gauze for heavy bleeding."},
	"tourniquet": {"name": "Tourniquet (CAT)", "weight": 0.08, "category": "medical", "desc": "Stops a limb bleeding. Hurts after 2 min. Returned when removed.", "reusable": true},
	"splint": {"name": "Splint", "weight": 0.15, "category": "medical", "desc": "Immobilises a fractured limb."},
	"morphine": {"name": "Morphine autoinjector", "weight": 0.02, "category": "medical", "desc": "Strong painkiller; slows the heart. Max 4."},
	"epinephrine": {"name": "Epinephrine autoinjector", "weight": 0.02, "category": "medical", "desc": "Raises the heart rate; helps wake the unconscious."},
	"adenosine": {"name": "Adenosine autoinjector", "weight": 0.02, "category": "medical", "desc": "Slows a racing heart."},
	"painkillers": {"name": "Painkillers", "weight": 0.01, "category": "medical", "desc": "Mild pain relief."},
	"blood_250": {"name": "Blood 250 mL", "weight": 0.27, "category": "medical", "desc": "IV blood."},
	"blood_500": {"name": "Blood 500 mL", "weight": 0.53, "category": "medical", "desc": "IV blood."},
	"blood_1000": {"name": "Blood 1000 mL", "weight": 1.05, "category": "medical", "desc": "IV blood."},
	"plasma_500": {"name": "Plasma 500 mL", "weight": 0.52, "category": "medical", "desc": "IV plasma."},
	"saline_500": {"name": "Saline 500 mL", "weight": 0.51, "category": "medical", "desc": "IV saline."},
	"surgical_kit": {"name": "Surgical kit", "weight": 0.4, "category": "medical", "desc": "Stitches dressed wounds shut; controls internal bleeding.", "reusable": true, "uses": 30},
	"personal_aid_kit": {"name": "Personal aid kit", "weight": 0.6, "category": "medical", "desc": "Fully treats a stable patient."},
}

@export var max_weight := 30.0
## Starting contents, id -> count.
@export var loadout: Dictionary = {}

var items := {}            # id -> count
var uses := {}             # id -> uses left of the current one (items with "uses")


static func register_item(id: String, def: Dictionary) -> void:
	ITEMS[id] = def


static func item_name(id: String) -> String:
	return String(ITEMS.get(id, {}).get("name", id))


func _ready() -> void:
	for id in loadout.keys():
		add(String(id), int(loadout[id]))
	loadout = {}


func count(id: String) -> int:
	return int(items.get(id, 0))


func has(id: String, n := 1) -> bool:
	return count(id) >= n


func weight() -> float:
	var w := 0.0
	for id in items.keys():
		w += float(ITEMS.get(id, {}).get("weight", 0.1)) * int(items[id])
	return w


## Adds up to n; returns how many fit (by weight).
func add(id: String, n := 1) -> int:
	var w := float(ITEMS.get(id, {}).get("weight", 0.1))
	var fit := n if w <= 0.0 else mini(n, int(floor((max_weight - weight()) / w + 1e-6)))
	if fit <= 0:
		return 0
	items[id] = count(id) + fit
	changed.emit(id, items[id])
	return fit


## Removes n if there are that many; returns whether it did.
func take(id: String, n := 1) -> bool:
	if not has(id, n):
		return false
	items[id] = count(id) - n
	if items[id] <= 0:
		items.erase(id)
		uses.erase(id)
	changed.emit(id, count(id))
	return true


## Uses one charge of a multi-use item (e.g. a surgical kit's sutures); the item goes when it's empty.
func use_charge(id: String) -> bool:
	if not has(id):
		return false
	var total := int(ITEMS.get(id, {}).get("uses", 0))
	if total <= 0:
		return true
	var left := int(uses.get(id, total)) - 1
	if left <= 0:
		take(id)
	else:
		uses[id] = left
	return true


## Moves everything (or only one category) into another inventory. Returns {id: moved}.
func transfer_to(other: GoreInventory, category := "") -> Dictionary:
	var moved := {}
	for id in items.keys().duplicate():
		if category != "" and String(ITEMS.get(id, {}).get("category", "")) != category:
			continue
		var n := other.add(id, count(id))
		if n > 0:
			take(id, n)
			moved[id] = n
	return moved


## Sorted [[id, count], ...] for display.
func listing() -> Array:
	var out := []
	for id in ITEMS.keys():
		if count(id) > 0:
			out.append([id, count(id)])
	for id in items.keys():
		if not ITEMS.has(id):
			out.append([id, count(id)])
	return out
