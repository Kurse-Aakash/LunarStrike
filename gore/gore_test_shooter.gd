## Quick test tool: attach to a Camera3D. Click the character to hit it.
##   Left click   = bullet
##   Right click  = slash (cut angle follows your mouse drag direction / camera right)
##   Middle click = blunt
##   1-9 keys     = sever a region on the last character you hit (for testing)
extends Camera3D

@export var damage := 25.0
## Must include GoreComponent.hitbox_layer (layer 6 by default).
@export_flags_3d_physics var hit_mask: int = 0xFFFFFFFF

var _last: GoreComponent
var _last_mouse := Vector2.ZERO
var _mouse_vel := Vector2.ZERO


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseMotion:
		_mouse_vel = event.relative
	elif event is InputEventMouseButton and event.pressed:
		var t := -1
		match event.button_index:
			MOUSE_BUTTON_LEFT:
				t = GoreComponent.WoundType.BULLET
			MOUSE_BUTTON_RIGHT:
				t = GoreComponent.WoundType.SLASH
			MOUSE_BUTTON_MIDDLE:
				t = GoreComponent.WoundType.BLUNT
		if t >= 0:
			_shoot(event.position, t)
	elif event is InputEventKey and event.pressed and _last:
		var idx: int = event.keycode - KEY_1
		var regions := _severable_regions(_last)
		if idx >= 0 and idx < regions.size():
			print("Severing ", regions[idx])
			_last.sever_region(StringName(regions[idx]), -global_basis.z * 2.0)


func _shoot(screen_pos: Vector2, wound_type: int) -> void:
	var from := project_ray_origin(screen_pos)
	var dir := project_ray_normal(screen_pos)
	var q := PhysicsRayQueryParameters3D.create(from, from + dir * 200.0, hit_mask)
	var hit := get_world_3d().direct_space_state.intersect_ray(q)
	if hit.is_empty():
		return
	var gore := GoreComponent.from_collider(hit.collider)
	if gore == null:
		return
	if _last != gore:
		_last = gore
		var regions := _severable_regions(gore)
		for i in mini(regions.size(), 9):
			print("  key %d = sever %s" % [i + 1, regions[i]])
	var swing := global_basis.x
	if _mouse_vel.length() > 2.0:
		swing = (global_basis.x * _mouse_vel.x - global_basis.y * _mouse_vel.y).normalized()
	gore.apply_hit(hit.position, hit.normal, damage, wound_type, hit.collider, swing)
	print("Hit %s (%s) — health %.0f" % [hit.collider.get_meta("gore_region"), GoreComponent.WoundType.keys()[wound_type], gore.health])


func _severable_regions(gore: GoreComponent) -> Array[String]:
	var out: Array[String] = []
	for r in gore.get_regions():
		if gore.get_region_health(r) > 0.0:
			out.append(String(r))
	out.sort()
	return out
