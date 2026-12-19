## The FPS range with motion-captured targets: one idles, one patrols, one stands alert. The patrolling
## one is shot in the thigh (flinch, stagger, then a limp on that leg); the idle one takes a round to the
## chest and goes down (ragdoll).
##   godot --path . --rendering-driver opengl3 --rendering-method gl_compatibility \
##       --write-movie out/f.png --fixed-fps 30 res://showcase/range_anim_demo.tscn
extends "res://fps/fps_demo.gd"

var frame := 0
var still_frames: PackedInt32Array = []


func _ready() -> void:
	super._ready()
	for s in OS.get_environment("STILLS").split(",", false):
		still_frames.append(int(s))


func _process(_delta: float) -> void:
	var g1: GoreComponent = targets[1]
	var g0: GoreComponent = targets[0]
	if not g1._ready_done or g1.get_parent().get_node_or_null("CharacterAnimator") == null and frame < 2:
		pass
	if frame == 1:
		player.killcam_enabled = false
		player.global_position = Vector3(3.0, 0.05, -10.0)
		player.camera.fov = 40.0
		player._base_fov = 40.0
	if frame >= 2 and frame < 170:
		_aim(_bone(g1, "spine_02"))
	if frame == 90:
		var a1 = g1.get_parent().get_node_or_null("CharacterAnimator")
		if a1:
			a1.stumble_chance = 1.0   # (always stagger, for the film)
	if frame == 95:
		_aim(_bone(g1, "thigh_l", Vector3(0, 0.18, 0)), 1.0)
		player._cooldown = 0.0
		player.fire()
	if frame >= 170 and frame < 290:
		_aim(_bone(g0, "spine_03"))
	if frame == 230:
		GoreInternals.ensure(g0)
		_aim(_heart(g0), 1.0)
		player._cooldown = 0.0
		player.fire()
	if frame >= 290:
		_aim(_bone(g1, "spine_02"))
	if still_frames.has(frame):
		_save.call_deferred(frame)
	frame += 1
	if still_frames.size() > 0 and frame > still_frames[still_frames.size() - 1] + 2:
		get_tree().quit()
	if frame > 400:
		get_tree().quit()


func _bone(g: GoreComponent, bone: String, off := Vector3.ZERO) -> Vector3:
	var sk := g.skeleton
	return sk.global_transform * (sk.get_bone_global_pose(sk.find_bone(bone)) * off)


func _heart(g: GoreComponent) -> Vector3:
	var c := Vector3.ZERO
	var n := 0
	for mi in GoreInternals.organ_nodes(g):
		if mi.get_meta("organ") == "heart":
			c += mi.global_transform * mi.mesh.get_aabb().get_center()
			n += 1
	return c / maxf(n, 1)


func _aim(at: Vector3, k := 0.2) -> void:
	var d := (at - player.camera.global_position).normalized()
	player.rotation.y = lerp_angle(player.rotation.y, atan2(-d.x, -d.z), k)
	player._pitch = lerpf(player._pitch, asin(clampf(d.y, -1.0, 1.0)), k)
	player._head.rotation.x = player._pitch
	player._recoil_kick = 0.0


func _save(f: int) -> void:
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(OS.get_environment("STILL_DIR").path_join("range_%04d.png" % f))
