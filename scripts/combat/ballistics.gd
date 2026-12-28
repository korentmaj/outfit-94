class_name Ballistics
extends RefCounted
## Hitscan with material penetration (ARCHITECTURE.md penetration table).

const BULLET_MASK: int = 1 | 2 | 4 | 64   # layers 1 world, 2 player, 3 actors, 7 bullet-only blockers
const MAX_SEGMENTS := 4
const HEADSHOT_MULT := 2.5
const MAX_PROBE := 2.0     # longest wall we ever try to exit (m)

## pen cost per metre, INF = stops
const PEN_COST := {
	"glass": 5.0, "fabric": 5.0, "drywall": 40.0, "wood": 70.0, "car_body": 120.0, "metal_thin": 160.0,
	"flesh": 60.0, "snow": 300.0, "concrete": INF, "brick": INF, "metal_thick": INF, "engine": INF,
	"rubber": 100.0, "plaster": 40.0,   # v2: tyres/seats (route B), plaster = drywall values
	"wood_thick": INF, "stone": INF,    # v2 (playtest): bar counter, beams, solid furniture; stone sills/steps
}
## v2 (playtest: "bullets go through ALL walls: wrong"): only glass, drywall/plaster partitions and THIN wood (doors,
## crates, booth backs, car doors) let a round through. A penetrable surface thicker than its cap stops the round,
## whatever the weapon: a solid wood block, a fat plaster pier or a stack of glass is not a wallbang.
const MAX_PEN_THICKNESS := {
	"glass": 0.12, "drywall": 0.3, "plaster": 0.3, "wood": 0.15, "car_body": 0.3, "metal_thin": 0.08,
	"fabric": 0.6, "rubber": 0.3, "snow": 0.3,
}
## Surfaces a round may pass through at all (flesh = bodies). Everything else stops it.
const PENETRABLE: Array[String] = ["glass", "drywall", "plaster", "wood", "car_body", "metal_thin", "fabric", "rubber", "snow", "flesh"]
## damage multiplier after exiting
const KEEP := {
	"glass": 0.95, "fabric": 0.95, "drywall": 0.75, "wood": 0.6, "car_body": 0.55, "metal_thin": 0.5,
	"flesh": 0.5, "snow": 0.2, "rubber": 0.6, "plaster": 0.75,
}
## v2 (playtest: "less damage through walls"): extra multiplier on top of KEEP after every penetrated non-flesh
## surface. Two walls = KEEP_a * KEEP_b * 0.6 * 0.6. Bodies (flesh) are not affected.
const WALL_PEN_DAMAGE_MULT := 0.6


static func pen_cost(surface: String) -> float:
	if not PENETRABLE.has(surface):
		return INF
	return float(PEN_COST.get(surface, INF))


## True when a segment of `surface` this thick can be shot through at all (ignores weapon power).
static func can_penetrate(surface: String, thickness: float) -> bool:
	if is_inf(pen_cost(surface)):
		return false
	return thickness <= float(MAX_PEN_THICKNESS.get(surface, INF))


## Returns hits in order: {pos, normal, collider, surface, damage, penetrated, exit_pos, exit_normal}
## (extra keys: damageable (Node or null), headshot, killed).
static func fire(world: World3D, from: Vector3, dir: Vector3, damage: float, penetration: float,
		range_m: float, attacker: Node, exclude: Array[RID]) -> Array[Dictionary]:
	var hits: Array[Dictionary] = []
	if world == null:
		return hits
	var space: PhysicsDirectSpaceState3D = world.direct_space_state
	dir = dir.normalized()
	var origin: Vector3 = from
	var remaining: float = range_m
	var power: float = penetration
	var dmg: float = damage
	var penetrated: bool = false
	var hit_actors: Array[Node] = []
	var q := PhysicsRayQueryParameters3D.new()
	q.collision_mask = BULLET_MASK
	q.exclude = exclude
	q.hit_back_faces = false
	q.hit_from_inside = false
	for seg in MAX_SEGMENTS:
		if remaining <= 0.01:
			break
		q.from = origin
		q.to = origin + dir * remaining
		# after an exit, catch a collider the next ray starts inside (flush/overlapping neighbour, e.g. a wood panel
		# against brick); otherwise the ray ignores it and the round passes through the brick for free
		q.hit_from_inside = seg > 0
		var r: Dictionary = space.intersect_ray(q)
		if r.is_empty():
			break
		var collider: Object = r["collider"]
		var pos: Vector3 = r["position"]
		var normal: Vector3 = r["normal"]
		if normal == Vector3.ZERO:   # started inside a shape: treat it as an entry at the origin
			normal = -dir
		var surface: String = surface_of(collider, int(r.get("shape", 0)))
		var hit: Dictionary = {
			"pos": pos, "normal": normal, "collider": collider, "surface": surface, "damage": dmg,
			"penetrated": penetrated, "exit_pos": null, "exit_normal": null, "damageable": null, "headshot": false, "killed": false,
		}
		var target: Node = damageable_of(collider)
		var cost: float = pen_cost(surface)
		# exit search (reverse ray from far inside back to the entry point) BEFORE the damage: a pane that
		# shatters or a body that dies on this hit drops its collider, and the round must still get through
		var exit_d: Variant = null
		if not is_inf(cost) and power > 0.0:
			var probe: float = minf(power / cost, MAX_PROBE) + 0.02
			exit_d = _find_exit(space, pos, dir, probe, collider)
		if target != null and not hit_actors.has(target):
			hit_actors.append(target)
			_apply_damage(target, hit, dir, attacker)
		_impact_fx(pos, normal, surface, dir, collider, false)
		Game.bullet_impact.emit(pos, surface, attacker)
		remaining -= origin.distance_to(pos)
		if is_inf(cost) or power <= 0.0:
			hits.append(hit)
			break
		if exit_d == null:
			hits.append(hit)
			break
		var ex: Vector3 = (exit_d as Dictionary)["pos"]
		var ex_n: Vector3 = (exit_d as Dictionary)["normal"]
		var thickness: float = pos.distance_to(ex)
		power -= cost * thickness
		if power <= 0.0 or not can_penetrate(surface, thickness):
			hits.append(hit)
			break
		dmg *= float(KEEP.get(surface, 0.0))
		if surface != "flesh":
			dmg *= WALL_PEN_DAMAGE_MULT
		penetrated = true
		hit["exit_pos"] = ex
		hit["exit_normal"] = ex_n
		hits.append(hit)
		if surface != "flesh":
			_impact_fx(ex, ex_n, surface, dir, collider, true)   # outward normal of the exit face, not -dir
		remaining -= thickness
		origin = ex + dir * 0.002   # just past the exit face; a neighbour within this gap is caught from inside
	return hits


static func _find_exit(space: PhysicsDirectSpaceState3D, entry: Vector3, dir: Vector3, probe: float,
		collider: Object) -> Variant:
	var rq := PhysicsRayQueryParameters3D.new()
	rq.collision_mask = BULLET_MASK
	rq.hit_back_faces = false
	rq.hit_from_inside = false
	rq.from = entry + dir * probe
	rq.to = entry + dir * 0.001
	var excl: Array[RID] = []
	for i in 4:
		rq.exclude = excl
		var r: Dictionary = space.intersect_ray(rq)
		if r.is_empty():
			return null   # still inside at the probe end: too thick
		if r["collider"] == collider:
			return {"pos": r["position"], "normal": _exit_normal(r, dir)}
		# something else sits inside the probe span (another object behind a thin wall): skip it
		var other: Object = r["collider"]
		if other is CollisionObject3D:
			excl.append((other as CollisionObject3D).get_rid())
		else:
			return {"pos": r["position"], "normal": _exit_normal(r, dir)}
	return null


## Reverse-ray normal = outward normal of the exit face (about +dir). Fallback when the ray reports none.
static func _exit_normal(r: Dictionary, dir: Vector3) -> Vector3:
	var n: Vector3 = r["normal"]
	return n if n != Vector3.ZERO else dir


static func _apply_damage(target: Node, hit: Dictionary, dir: Vector3, attacker: Node) -> void:
	# playtest: firing on allies does no damage (the round still stops / penetrates as flesh)
	if attacker != null and attacker != target and is_instance_valid(attacker) and attacker.is_in_group("player") \
			and target.is_in_group("crew"):
		return
	var pos: Vector3 = hit["pos"]
	var info := DamageInfo.new()
	info.amount = float(hit["damage"])
	info.point = pos
	info.dir = dir
	info.normal = hit["normal"]
	info.attacker = attacker
	info.surface = hit["surface"]
	info.penetrated = bool(hit["penetrated"])
	if target.has_method("get_head_height"):
		var hh: float = float(target.call("get_head_height"))
		if pos.y >= hh:
			info.headshot = true
			info.amount *= HEADSHOT_MULT
	var before: float = _health_of(target)
	target.call("take_damage", info)
	var after: float = _health_of(target)
	var killed: bool = before > 0.0 and after <= 0.0
	hit["damageable"] = target
	hit["headshot"] = info.headshot
	hit["killed"] = killed
	if attacker != null and attacker == Game.player:
		if info.penetrated:
			Game.log_event("wallbang", {"target": str(target.name), "damage": info.amount, "killed": killed})
		if killed:
			Game.stats["kills"] = int(Game.stats.get("kills", 0)) + 1
			if info.headshot:
				Game.stats["headshots"] = int(Game.stats.get("headshots", 0)) + 1
			if info.penetrated:
				Game.stats["wallbang_kills"] = int(Game.stats.get("wallbang_kills", 0)) + 1
			Game.log_event("kill", {"target": str(target.name), "headshot": info.headshot, "wallbang": info.penetrated})


static func _health_of(n: Node) -> float:
	var h: Variant = n.get("health")
	if h == null:
		return 1.0
	return float(h)


## Surface name: meta "surface" on the shape node, the collider, or its parent. Bodies default to flesh.
static func surface_of(collider: Object, shape_idx: int = 0) -> String:
	if collider == null:
		return "concrete"
	if collider is CollisionObject3D:
		var co: CollisionObject3D = collider
		var owner_id: int = co.shape_find_owner(shape_idx)
		if owner_id >= 0:
			var sh: Object = co.shape_owner_get_owner(owner_id)
			if sh != null and sh.has_meta("surface"):
				return str(sh.get_meta("surface"))
		if co.has_meta("surface"):
			return str(co.get_meta("surface"))
		var p: Node = co.get_parent()
		if p != null and p.has_meta("surface"):
			return str(p.get_meta("surface"))
		if co is CharacterBody3D or co.is_in_group("damageable"):
			return "flesh"
	return "concrete"


static func damageable_of(collider: Object) -> Node:
	if not (collider is Node):
		return null
	var n: Node = collider
	for i in 3:
		if n == null:
			return null
		if n.is_in_group("damageable") and n.has_method("take_damage"):
			return n
		n = n.get_parent()
	return null


## Swarm fx pack (res://scripts/fx/pack/fx_pack.gd): particles + decals per surface; falls back to ImpactFx.
const FX_PACK_PATH := "res://scripts/fx/pack/fx_pack.gd"
static var _fx_pack: Script = null
static var _fx_checked: bool = false


static func fx_pack() -> Script:
	if not _fx_checked:
		_fx_checked = true
		if ResourceLoader.exists(FX_PACK_PATH):
			_fx_pack = load(FX_PACK_PATH) as Script
	return _fx_pack


static func _impact_fx(pos: Vector3, normal: Vector3, surface: String, dir: Vector3, collider: Object, is_exit: bool) -> void:
	var fx: Script = fx_pack()
	if fx != null:
		fx.call("impact", surface, pos, normal, dir, collider as Node, is_exit)
	else:
		ImpactFx.spawn(pos, normal, surface, dir, is_exit)
