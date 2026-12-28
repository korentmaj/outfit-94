extends RefCounted
## Sight, hearing and suppression for one Actor. Ticked at 10 Hz (staggered) by the actor.
## Keeps a memory of every hostile: last known position, when it was seen, whether it is visible now.

const Env := preload("res://scripts/ai/ai_env.gd")

const FOV_DEG := 110.0
const SIGHT_RANGE := 45.0
const CLOSE_SENSE := 3.0          # 360-degree "feel" radius
const HEAR_LOUD := 60.0
const HEAR_QUIET := 20.0
const SUPPRESS_RADIUS := 2.5
const SUPPRESS_DECAY := 0.35      # per second
const SPOT_TIME := 0.25           # seconds of full visibility at 10 m to "spot" a hostile
const MAX_TARGETS_PER_TICK := 4

var actor: CharacterBody3D
var memory: Dictionary = {}       # instance_id -> {node, pos, time, visible, vis, awareness, heard}
var suppression: float = 0.0
var alerted: bool = false
var alert_pos: Vector3 = Vector3.ZERO
var alert_time: float = -100.0
var _cos_half_fov: float = cos(deg_to_rad(FOV_DEG * 0.5))
var _q: PhysicsRayQueryParameters3D
var _exclude: Array[RID] = []
var _hostile_group: String = "bratva"
var _candidates: Array[Node3D] = []
var _points: PackedVector3Array = PackedVector3Array()
var _last_tick: float = 0.0


func setup(a: CharacterBody3D) -> void:
	actor = a
	_hostile_group = "bratva" if String(a.get("team")) == "crew" else "crew"
	_q = PhysicsRayQueryParameters3D.new()
	_q.collision_mask = Env.MASK_SIGHT
	_exclude = [a.get_rid()]
	_q.exclude = _exclude
	_points.resize(4)
	Env.connect_game(&"shot_fired", _on_shot_fired)
	Env.connect_game(&"bullet_impact", _on_bullet_impact)


func shutdown() -> void:
	Env.disconnect_game(&"shot_fired", _on_shot_fired)
	Env.disconnect_game(&"bullet_impact", _on_bullet_impact)


func decay(delta: float) -> void:
	suppression = maxf(0.0, suppression - SUPPRESS_DECAY * delta)


func is_hostile(n: Node) -> bool:
	return n != null and is_instance_valid(n) and n.is_in_group(_hostile_group)


static func is_alive(n: Node) -> bool:
	if n == null or not is_instance_valid(n) or not n.is_inside_tree():
		return false
	var h: Variant = n.get("health")
	if h != null and float(h) <= 0.0:
		return false
	var dead: Variant = n.get("dead")
	return not (dead is bool and dead)


func tick(now: float) -> void:
	var dt: float = clampf(now - _last_tick, 0.0, 0.5) if _last_tick > 0.0 else 0.1
	_last_tick = now
	var eye: Vector3 = actor.call("get_eye_position")
	var fwd: Vector3 = -actor.global_basis.z
	# Nearest few hostiles only.
	_candidates.clear()
	var tree: SceneTree = actor.get_tree()
	for n in tree.get_nodes_in_group(_hostile_group):
		var n3: Node3D = n as Node3D
		if n3 == null or not is_alive(n3):
			continue
		if n3.global_position.distance_squared_to(eye) > SIGHT_RANGE * SIGHT_RANGE:
			_set_unseen(n3)
			continue
		_candidates.append(n3)
	if _candidates.size() > MAX_TARGETS_PER_TICK:
		_candidates.sort_custom(func(a: Node3D, b: Node3D) -> bool:
			return a.global_position.distance_squared_to(eye) < b.global_position.distance_squared_to(eye))
	var space: PhysicsDirectSpaceState3D = actor.get_world_3d().direct_space_state
	for i in mini(_candidates.size(), MAX_TARGETS_PER_TICK):
		var h: Node3D = _candidates[i]
		var to: Vector3 = h.global_position - actor.global_position
		var dist: float = to.length()
		var flat: Vector3 = Vector3(to.x, 0.0, to.z).normalized()
		var in_cone: bool = dist < CLOSE_SENSE or fwd.dot(flat) >= _cos_half_fov
		if not in_cone:
			_set_unseen(h)
			continue
		var vis: float = _visibility(space, eye, h)
		var m: Dictionary = _mem(h)
		if vis <= 0.0:
			m["visible"] = false
			m["vis"] = 0.0
			m["awareness"] = maxf(0.0, float(m["awareness"]) - dt * 0.5)
			continue
		# Awareness builds faster close and when more of the body shows.
		var dist_f: float = clampf(10.0 / maxf(dist, 1.0), 0.25, 3.0)
		var rate: float = vis * dist_f / SPOT_TIME
		if bool(m["spotted"]) or now - float(m["time"]) < 3.0:
			rate *= 4.0
		if alerted:
			rate *= 1.5
		m["awareness"] = minf(1.0, float(m["awareness"]) + rate * dt)
		m["vis"] = vis
		if float(m["awareness"]) >= 1.0:
			if not bool(m["spotted"]):
				m["spotted"] = true
				m["first_seen"] = now
			m["visible"] = true
			m["pos"] = h.global_position
			m["time"] = now
			m["heard"] = false
			alerted = true
		else:
			m["visible"] = false


## Fraction (0..1) of sample points on the hostile that a ray from our eye reaches. Crouch and lean
## shrink the exposed set: a leaning player shows mostly the head offset.
func _visibility(space: PhysicsDirectSpaceState3D, eye: Vector3, h: Node3D) -> float:
	var base: Vector3 = h.global_position
	var head: Vector3 = h.call("get_eye_position") if h.has_method("get_eye_position") else base + Vector3.UP * 1.6
	var crouch_v: Variant = h.get("is_crouching")
	var crouched: bool = crouch_v is bool and crouch_v
	var lean_v: Variant = h.get("lean")
	var lean: float = float(lean_v) if lean_v != null else 0.0
	var right: Vector3 = h.global_basis.x
	var n: int = 0
	_points[n] = head; n += 1
	var chest_h: float = 0.75 if crouched else 1.25
	_points[n] = base + Vector3.UP * chest_h; n += 1
	if not crouched:
		_points[n] = base + Vector3.UP * 0.6; n += 1
	if absf(lean) > 0.2:
		_points[n] = head - Vector3.UP * 0.25; n += 1   # shoulder under the leaned head (head already has the lean)
	var seen: int = 0
	var weight: float = 0.0
	for i in n:
		_q.from = eye
		_q.to = _points[i]
		var r: Dictionary = space.intersect_ray(_q)
		if r.is_empty() or r["collider"] == h or _owned_by(r["collider"], h):
			seen += 1
			weight += 1.0 if i < 2 else 0.6
	if seen == 0:
		return 0.0
	var v: float = weight / float(n)
	if crouched:
		v *= 0.7
	if absf(lean) > 0.2:
		v *= 0.75
	return clampf(v, 0.05, 1.0)


func _owned_by(c: Object, h: Node) -> bool:
	var n: Node = c as Node
	return n != null and h.is_ancestor_of(n)


func _mem(h: Node3D) -> Dictionary:
	var id: int = h.get_instance_id()
	if not memory.has(id):
		memory[id] = {"node": h, "pos": h.global_position, "time": -100.0, "visible": false, "vis": 0.0,
			"awareness": 0.0, "spotted": false, "first_seen": -100.0, "heard": false}
	return memory[id]


func _set_unseen(h: Node3D) -> void:
	var id: int = h.get_instance_id()
	if memory.has(id):
		var m: Dictionary = memory[id]
		m["visible"] = false
		m["vis"] = 0.0


## Called when something tells us where a hostile is (heard a shot, got hit, a teammate called it out).
func remember(h: Node3D, pos: Vector3, now: float, heard: bool = true) -> void:
	if not is_hostile(h):
		return
	var m: Dictionary = _mem(h)
	if bool(m["visible"]):
		return
	m["pos"] = pos
	m["time"] = now
	m["heard"] = heard
	if not bool(m["spotted"]):
		m["spotted"] = true
		m["first_seen"] = now
	alerted = true


func forget_dead() -> void:
	for id in memory.keys():
		var m: Dictionary = memory[id]
		if not is_instance_valid(m["node"]) or not is_alive(m["node"]):   # freed (wave cleared, section unloaded)
			memory.erase(id)


## Best target: visible ones first (nearest), else the most recent memory. Returns {} when none.
func best_target(now: float, max_age: float = 20.0) -> Dictionary:
	var best: Dictionary = {}
	var best_score: float = -INF
	for id in memory:
		var m: Dictionary = memory[id]
		if not is_instance_valid(m["node"]):
			continue
		var n: Node = m["node"]
		if not is_alive(n):
			continue
		var age: float = now - float(m["time"])
		if age > max_age:
			continue
		var d: float = actor.global_position.distance_to(m["pos"])
		var s: float = -d - age * 4.0
		if bool(m["visible"]):
			s += 100.0
		if n.is_in_group("player"):
			s += 8.0
		if s > best_score:
			best_score = s
			best = m
	return best


func _on_shot_fired(shooter: Node, pos: Vector3, loud: bool) -> void:
	if actor == null or not is_instance_valid(actor) or shooter == actor:
		return
	var d: float = actor.global_position.distance_to(pos)
	var r: float = HEAR_LOUD if loud else HEAR_QUIET
	if d > r:
		return
	var now: float = Env.now()
	if is_hostile(shooter):
		# Hearing gives a rough position: error grows with distance.
		var err: float = d * 0.06
		var p: Vector3 = (shooter as Node3D).global_position + Vector3(randf_range(-err, err), 0.0, randf_range(-err, err))
		remember(shooter as Node3D, p, now, true)
		alert_pos = pos
		alert_time = now
	elif d < r * 0.5 and not alerted:
		alerted = true
		alert_pos = pos
		alert_time = now


func _on_bullet_impact(pos: Vector3, _surface: String, shooter: Node) -> void:
	if actor == null or not is_instance_valid(actor) or not is_hostile(shooter):
		return
	var c: Vector3 = actor.global_position + Vector3.UP * 1.0
	var d: float = c.distance_to(pos)
	if d > SUPPRESS_RADIUS:
		return
	suppression = minf(1.0, suppression + 0.18 + 0.22 * (1.0 - d / SUPPRESS_RADIUS))
	var now: float = Env.now()
	var m: Dictionary = _mem(shooter as Node3D)
	if not bool(m["visible"]) and now - float(m["time"]) > 1.0:
		remember(shooter as Node3D, (shooter as Node3D).global_position, now, true)
