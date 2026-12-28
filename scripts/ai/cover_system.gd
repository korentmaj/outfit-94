extends RefCounted
## Cover point scoring + reservations + flank squad table (static, shared by every actor).
## Cover markers: group "cover", Marker3D, -basis.z faces the threat, meta cover_height "low"/"high", peek_side.

const Env := preload("res://scripts/ai/ai_env.gd")

const PREF_MIN := 8.0
const PREF_MAX := 25.0
const SEARCH_RADIUS := 32.0
const VALIDATE_TOP := 4

static var _reserved: Dictionary = {}      # marker instance_id -> actor instance_id
static var _flankers: Dictionary = {}      # team -> {actor_id: until_time}
static var _q: PhysicsRayQueryParameters3D = null
static var _scored: Array = []


static func reserve(m: Node3D, actor: Node) -> void:
	release_all(actor)
	if m != null:
		_reserved[m.get_instance_id()] = actor.get_instance_id()


static func release_all(actor: Node) -> void:
	var aid: int = actor.get_instance_id()
	for k in _reserved.keys():
		if _reserved[k] == aid:
			_reserved.erase(k)


static func is_free(m: Node3D, actor: Node) -> bool:
	var id: int = m.get_instance_id()
	if not _reserved.has(id):
		return true
	var owner_id: int = _reserved[id]
	if owner_id == actor.get_instance_id():
		return true
	var o: Object = instance_from_id(owner_id)
	if o == null or not is_instance_valid(o) or not (o as Node).is_inside_tree() or bool(o.get("dead")):
		_reserved.erase(id)
		return true
	return false


static func height(m: Node3D) -> String:
	return str(m.get_meta("cover_height", "low"))


static func peek_side(m: Node3D) -> int:
	return int(m.get_meta("peek_side", 0))


static func forward(m: Node3D) -> Vector3:
	var f: Vector3 = -m.global_basis.z
	f.y = 0.0
	return f.normalized()


## Head position of someone using this cover (crouched for low, standing for high).
static func head_pos(m: Node3D) -> Vector3:
	return m.global_position + Vector3.UP * (1.0 if height(m) == "low" else 1.6)


## How well a cover protects against a threat position: dot of the cover facing and the threat direction.
static func protection(m: Node3D, threat: Vector3) -> float:
	var to: Vector3 = threat - m.global_position
	to.y = 0.0
	if to.length_squared() < 0.01:
		return -1.0
	return forward(m).dot(to.normalized())


## Ray from the threat's eye to the cover head position must hit world geometry (layer 1).
static func validate(space: PhysicsDirectSpaceState3D, m: Node3D, threat_eye: Vector3) -> bool:
	if _q == null:
		_q = PhysicsRayQueryParameters3D.new()
	_q.collision_mask = Env.L_WORLD
	_q.from = threat_eye
	_q.to = head_pos(m)
	var r: Dictionary = space.intersect_ray(_q)
	return not r.is_empty() and r["position"].distance_to(_q.to) < 2.5


## opts: {min_flank_angle: float (deg), flank_from: Vector3, anchor: Vector3, anchor_radius: float,
##        pref_min, pref_max, exclude: Node3D, retreat: bool, max_dist: float}
static func find(actor: CharacterBody3D, threat: Vector3, threat_eye: Vector3, opts: Dictionary = {}) -> Node3D:
	var tree: SceneTree = actor.get_tree()
	var pos: Vector3 = actor.global_position
	var pmin: float = float(opts.get("pref_min", PREF_MIN))
	var pmax: float = float(opts.get("pref_max", PREF_MAX))
	var max_dist: float = float(opts.get("max_dist", SEARCH_RADIUS))
	var retreat: bool = bool(opts.get("retreat", false))
	var has_anchor: bool = opts.has("anchor")
	var anchor: Vector3 = opts.get("anchor", Vector3.ZERO)
	var anchor_r: float = float(opts.get("anchor_radius", 10.0))
	var flank_ang: float = float(opts.get("min_flank_angle", 0.0))
	var flank_from: Vector3 = opts.get("flank_from", pos)
	var exclude: Node3D = opts.get("exclude", null)
	var player: Node3D = Env.player()
	var player_fwd: Vector3 = Vector3.ZERO
	if player != null:
		player_fwd = -player.global_basis.z
		player_fwd.y = 0.0
		player_fwd = player_fwd.normalized()
	var cur_dir: Vector3 = (flank_from - threat)
	cur_dir.y = 0.0
	cur_dir = cur_dir.normalized()
	var cos_flank: float = cos(deg_to_rad(flank_ang))
	_scored.clear()
	for n in tree.get_nodes_in_group("cover"):
		var m: Node3D = n as Node3D
		if m == null or m == exclude or not is_free(m, actor):
			continue
		var mp: Vector3 = m.global_position
		var d_self: float = pos.distance_to(mp)
		if d_self > max_dist:
			continue
		if has_anchor and mp.distance_to(anchor) > anchor_r:
			continue
		var prot: float = protection(m, threat)
		if prot < 0.35:
			continue
		var d_threat: float = mp.distance_to(threat)
		if d_threat < 3.0:
			continue
		var score: float = prot * 10.0
		if retreat:
			score += clampf(d_threat - d_self * 0.3, 0.0, 40.0) * 0.6
		else:
			if d_threat < pmin:
				score -= (pmin - d_threat) * 1.5
			elif d_threat > pmax:
				score -= (d_threat - pmax) * 0.8
		score -= d_self * 0.35
		if height(m) == "high":
			score += 0.5
		# Don't pick a spot the player is staring at.
		if player != null and player_fwd != Vector3.ZERO:
			var tp: Vector3 = mp - player.global_position
			tp.y = 0.0
			var dl: float = tp.length()
			if dl > 0.1 and player_fwd.dot(tp / dl) > 0.95:
				score -= 4.0
		# Getting there must not mean running straight past the threat.
		var to_m: Vector3 = mp - pos
		var to_t: Vector3 = threat - pos
		if d_self > 2.0 and to_m.normalized().dot(to_t.normalized()) > 0.7 and d_threat < pos.distance_to(threat) - 4.0:
			score -= 3.0
		if flank_ang > 0.0:
			var nd: Vector3 = mp - threat
			nd.y = 0.0
			nd = nd.normalized()
			if nd.dot(cur_dir) > cos_flank:
				continue
			score += 2.0
		_scored.append([score, m])
	if _scored.is_empty():
		return null
	_scored.sort_custom(func(a: Array, b: Array) -> bool: return a[0] > b[0])
	var space: PhysicsDirectSpaceState3D = actor.get_world_3d().direct_space_state
	var map: RID = actor.get_world_3d().navigation_map
	var best: Node3D = null
	var best_s: float = -INF
	for i in mini(_scored.size(), VALIDATE_TOP):
		var m: Node3D = _scored[i][1]
		var s: float = _scored[i][0]
		if not validate(space, m, threat_eye):
			s -= 6.0
		# Path length on the navmesh vs straight line.
		var path: PackedVector3Array = NavigationServer3D.map_get_path(map, pos, m.global_position, true)
		if path.size() >= 2:
			var plen: float = 0.0
			for j in range(1, path.size()):
				plen += path[j - 1].distance_to(path[j])
			s -= maxf(0.0, plen - pos.distance_to(m.global_position)) * 0.3
			if path[path.size() - 1].distance_to(m.global_position) > 1.0:
				continue   # unreachable marker (review M3)
		if s > best_s:
			best_s = s
			best = m
	return best


# ---------------------------------------------------------------- flank squad table

static func flank_slot_free(team: String, actor: Node, max_flankers: int, now: float) -> bool:
	var t: Dictionary = _flankers.get(team, {})
	for k in t.keys():
		var o: Object = instance_from_id(k)
		if float(t[k]) < now or o == null or not is_instance_valid(o) or bool(o.get("dead")):
			t.erase(k)
	_flankers[team] = t
	return t.has(actor.get_instance_id()) or t.size() < max_flankers


static func claim_flank(team: String, actor: Node, until: float) -> void:
	var t: Dictionary = _flankers.get(team, {})
	t[actor.get_instance_id()] = until
	_flankers[team] = t


static func release_flank(team: String, actor: Node) -> void:
	var t: Dictionary = _flankers.get(team, {})
	t.erase(actor.get_instance_id())


static func reset() -> void:
	_reserved.clear()
	_flankers.clear()
