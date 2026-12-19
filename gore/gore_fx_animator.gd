## Plays the internal-damage effects (bone splinters flying, organ wound channels opening and the
## temporary cavity swelling and settling) on *unscaled* time, so they stay watchable while the
## kill cam has Engine.time_scale near zero. One per GoreComponent; created by GoreInternals.
class_name GoreFxAnimator
extends Node

## Effect playback speed (1 = real time).
var speed := 1.0

var _shards: Array[Dictionary] = []
var _holes: Array[Dictionary] = []
var _tweens: Array[Dictionary] = []


func _init() -> void:
	name = "GoreFxAnimator"
	process_mode = Node.PROCESS_MODE_ALWAYS


## node rotates about `pivot` (its centre, in the parent's space) while moving with `vel` (parent
## space units / s), slowing with time constant `tau`.
func add_shard(node: Node3D, pivot: Vector3, vel: Vector3, spin_axis: Vector3, spin: float, tau := 0.3) -> void:
	_shards.append({"id": node.get_instance_id(), "pivot": pivot, "off": Vector3.ZERO, "vel": vel,
			"axis": spin_axis.normalized(), "spin": spin, "angle": 0.0, "tau": tau, "t": 0.0})


## Opens wound channel `index` of `mat` to `radius` over `open_time`, and pulses the swell.
func add_hole(mat: ShaderMaterial, index: int, radius: float, open_time := 0.12, swell_time := 0.7) -> void:
	_holes.append({"mat": mat, "i": index, "r": radius, "open": open_time, "swell": swell_time, "t": 0.0})


## Eases a shader parameter from `from` to `to` over `seconds` (ease-out).
func add_tween(mat: ShaderMaterial, param: String, from: float, to: float, seconds: float) -> void:
	mat.set_shader_parameter(param, from)
	_tweens.append({"mat": mat, "p": param, "a": from, "b": to, "d": maxf(seconds, 1e-3), "t": 0.0})


func busy() -> bool:
	return not _shards.is_empty() or not _holes.is_empty() or not _tweens.is_empty()


func _process(delta: float) -> void:
	var dt := delta / maxf(Engine.time_scale, 1e-4) * speed
	for i in range(_shards.size() - 1, -1, -1):
		var s := _shards[i]
		var node := instance_from_id(s.id) as Node3D
		if node == null:
			_shards.remove_at(i)
			continue
		s.t += dt
		var decay := exp(-dt / float(s.tau))
		s.off += s.vel * float(s.tau) * (1.0 - decay)
		s.vel *= decay
		s.angle += float(s.spin) * dt
		s.spin *= decay
		var pv: Vector3 = s.pivot
		var rot := Basis(s.axis, s.angle)
		node.transform = Transform3D(rot, pv + s.off - rot * pv)
		if float(s.t) > float(s.tau) * 6.0:
			_shards.remove_at(i)
	for i in range(_tweens.size() - 1, -1, -1):
		var tw := _tweens[i]
		tw.t += dt
		var u := clampf(float(tw.t) / float(tw.d), 0.0, 1.0)
		(tw.mat as ShaderMaterial).set_shader_parameter(tw.p, lerpf(tw.a, tw.b, 1.0 - pow(1.0 - u, 3.0)))
		if u >= 1.0:
			_tweens.remove_at(i)
	for i in range(_holes.size() - 1, -1, -1):
		var h := _holes[i]
		h.t += dt
		var mat: ShaderMaterial = h.mat
		var a: Array = mat.get_shader_parameter("hole_a")
		var b: Array = mat.get_shader_parameter("hole_b")
		var ii: int = h.i
		var u := clampf(float(h.t) / float(h.open), 0.0, 1.0)
		var va: Vector4 = a[ii]
		var vb: Vector4 = b[ii]
		va.w = float(h.r) * (1.0 - pow(1.0 - u, 3.0))
		var sw := clampf(float(h.t) / float(h.swell), 0.0, 1.0)
		vb.w = sin(sw * PI) * (1.0 - sw * 0.6)
		a[ii] = va
		b[ii] = vb
		mat.set_shader_parameter("hole_a", a)
		mat.set_shader_parameter("hole_b", b)
		if sw >= 1.0 and u >= 1.0:
			_holes.remove_at(i)
