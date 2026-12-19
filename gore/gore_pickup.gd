## A supply crate (or anything that holds items): look at it and press F (FPSPlayer.interact) to take
## the contents. Builds a small box with a red cross if it has no children of its own.
class_name GorePickup
extends StaticBody3D

signal taken(items: Dictionary)

## item id -> count
@export var items: Dictionary = {}
@export var label := "Medical supplies"
## Remove the crate once it's empty.
@export var free_when_empty := true


func _ready() -> void:
	if get_child_count() == 0:
		var cs := CollisionShape3D.new()
		var box := BoxShape3D.new()
		box.size = Vector3(0.5, 0.3, 0.35)
		cs.shape = box
		cs.position.y = 0.15
		add_child(cs)
		var mi := MeshInstance3D.new()
		var bm := BoxMesh.new()
		bm.size = box.size
		var mat := StandardMaterial3D.new()
		mat.albedo_color = Color(0.32, 0.36, 0.25)
		bm.material = mat
		mi.mesh = bm
		mi.position.y = 0.15
		add_child(mi)
		for k in 2:
			var bar := MeshInstance3D.new()
			var b := BoxMesh.new()
			b.size = Vector3(0.18 if k == 0 else 0.06, 0.06 if k == 0 else 0.18, 0.01)
			var rm := StandardMaterial3D.new()
			rm.albedo_color = Color(0.8, 0.1, 0.08)
			b.material = rm
			bar.mesh = b
			bar.position = Vector3(0, 0.15, 0.176)
			add_child(bar)


## Moves as much as fits into `inv`. Returns {id: count taken}.
func take_into(inv: GoreInventory) -> Dictionary:
	var got := {}
	for id in items.keys().duplicate():
		var n := inv.add(String(id), int(items[id]))
		if n > 0:
			got[id] = n
			items[id] = int(items[id]) - n
			if int(items[id]) <= 0:
				items.erase(id)
	if not got.is_empty():
		taken.emit(got)
	if items.is_empty() and free_when_empty:
		queue_free()
	return got
