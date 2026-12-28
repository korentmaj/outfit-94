extends RefCounted
## Minimal stand-in for scripts/combat/ballistics.gd (core agent) so the AI testbed runs before the real
## class exists. Same signature and return format as the contract. ai_env.gd prefers the real file.

const PEN := {
	"glass": [5.0, 0.95], "fabric": [5.0, 0.95], "drywall": [40.0, 0.75], "wood": [70.0, 0.6],
	"car_body": [120.0, 0.55], "metal_thin": [160.0, 0.5], "flesh": [60.0, 0.5], "snow": [300.0, 0.2],
}
const MASK := 1 | 2 | 4 | 64
const DamageInfoScript := preload("res://scripts/combat/damage_info.gd")

static var _q: PhysicsRayQueryParameters3D = null


static func _surface_of(c: Object) -> String:
	if c == null:
		return "concrete"
	if c is Node and (c as Node).is_in_group("damageable"):
		return "flesh"
	var s: Variant = c.get_meta("surface", "") if c.has_meta("surface") else ""
	return str(s) if str(s) != "" else "concrete"


static func _damageable(c: Object) -> Node:
	var n: Node = c as Node
	while n != null:
		if n.is_in_group("damageable") and n.has_method("take_damage"):
			return n
		n = n.get_parent()
	return null


static func fire(world: World3D, from: Vector3, dir: Vector3, damage: float, penetration: float,
		range_m: float, attacker: Node, exclude: Array[RID]) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var g: Node = (Engine.get_main_loop() as SceneTree).root.get_node_or_null("Game")
	if world == null:
		return out
	var space: PhysicsDirectSpaceState3D = world.direct_space_state
	if _q == null:
		_q = PhysicsRayQueryParameters3D.new()
		_q.collision_mask = MASK
	var ex: Array[RID] = exclude.duplicate()
	var origin: Vector3 = from
	var power: float = penetration
	var dmg: float = damage
	var remaining: float = range_m
	var penetrated: bool = false
	for seg in 4:
		_q.from = origin
		_q.to = origin + dir * remaining
		_q.exclude = ex
		var h: Dictionary = space.intersect_ray(_q)
		if h.is_empty():
			break
		var col: Object = h["collider"]
		var surf: String = _surface_of(col)
		var pos: Vector3 = h["position"]
		var hit := {"pos": pos, "normal": h["normal"], "collider": col, "surface": surf, "damage": dmg,
			"penetrated": penetrated, "exit_pos": pos}
		var d: Node = _damageable(col)
		if d != null:
			var info: DamageInfoScript = DamageInfoScript.new()
			info.amount = dmg
			info.point = pos
			info.dir = dir
			info.normal = h["normal"]
			info.attacker = attacker
			info.surface = surf
			info.penetrated = penetrated
			d.call("take_damage", info)
		if g != null and g.has_signal("bullet_impact"):
			g.emit_signal("bullet_impact", pos, surf, attacker)
		remaining -= origin.distance_to(pos)
		if not PEN.has(surf) or d != null:
			out.append(hit)
			break
		# Exit point: reverse ray from far inside.
		var far: Vector3 = pos + dir * 1.2
		_q.from = far
		_q.to = pos - dir * 0.01
		_q.exclude = []
		var back: Dictionary = space.intersect_ray(_q)
		var exit_pos: Vector3 = pos + dir * 0.1
		if not back.is_empty() and back["collider"] == col:
			exit_pos = back["position"]
		var thick: float = maxf(pos.distance_to(exit_pos), 0.02)
		var cost: float = float(PEN[surf][0]) * thick
		hit["exit_pos"] = exit_pos
		out.append(hit)
		if cost > power:
			break
		power -= cost
		dmg *= float(PEN[surf][1])
		penetrated = true
		ex.append((col as CollisionObject3D).get_rid())
		origin = exit_pos + dir * 0.005
	return out
