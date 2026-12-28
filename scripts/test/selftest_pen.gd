extends Node
## --selftest=pen (playtest: "bullets go through ALL walls: wrong"). Boots the real level and proves the
## penetration rules with Tommy rounds (34 dmg, pen 22):
##   - only glass, drywall/plaster partitions and thin wood/car doors let a round through;
##   - brick, concrete, stone, thick wood (bar counter), kitchen range and engine blocks stop it.
## Also audits every collider surface tag in the level (unknown tags fail; wallbang-able surfaces are listed).
## Prints "[pen] PASS|FAIL ..." lines and "[pen] RESULT PASS|FAIL", quits 0/1.

const TOMMY_DMG := 34.0
const TOMMY_PEN := 22.0
const KNOWN := ["wood", "wood_thick", "drywall", "plaster", "glass", "metal_thin", "car_body", "rubber", "fabric",
	"concrete", "brick", "stone", "metal_thick", "engine", "flesh", "snow"]

var fails: int = 0
var level: Node3D


func _ready() -> void:
	_run.call_deferred()


func _check(ok: bool, what: String, info: String = "") -> void:
	if not ok:
		fails += 1
	print("[pen] %s %s%s" % ["PASS" if ok else "FAIL", what, ("  (" + info + ")") if info != "" else ""])


func _run() -> void:
	for i: int in 900:
		var lv: Node = get_tree().get_first_node_in_group("level")
		if lv and lv.get("built"):
			level = lv as Node3D
			break
		await get_tree().process_frame
	if level == null:
		_check(false, "level built")
		_finish()
		return
	for i: int in 3:
		await get_tree().physics_frame
	_rules()
	_probes()
	_found_probes()
	_audit()
	_finish()


func _finish() -> void:
	print("[pen] RESULT %s (%d fails)" % ["PASS" if fails == 0 else "FAIL", fails])
	get_tree().quit(0 if fails == 0 else 1)


# 1. the table itself
func _rules() -> void:
	for s: String in ["brick", "concrete", "stone", "wood_thick", "metal_thick", "engine"]:
		_check(not Ballistics.can_penetrate(s, 0.02), "%s stops a round even 2 cm thick" % s)
	for s: Array in [["glass", 0.02], ["drywall", 0.14], ["plaster", 0.14], ["wood", 0.05], ["car_body", 0.1]]:
		_check(Ballistics.can_penetrate(s[0], s[1]), "%s %.2f m lets a round through" % [s[0], s[1]])
	_check(not Ballistics.can_penetrate("wood", 0.3), "thick wood (0.3 m) stops")


func _fire(from: Vector3, to: Vector3) -> Array[Dictionary]:
	var ex: Array[RID] = []
	var pl: Node = get_tree().get_first_node_in_group("player")
	if pl is CollisionObject3D:
		ex.append((pl as CollisionObject3D).get_rid())
	return Ballistics.fire(level.get_world_3d(), from, (to - from).normalized(), TOMMY_DMG, TOMMY_PEN, from.distance_to(to), null, ex)


func _desc(h: Array[Dictionary]) -> String:
	var parts: PackedStringArray = []
	for d: Dictionary in h:
		parts.append("%s%s@%.1f" % [d["surface"], "(through)" if d["exit_pos"] != null else "", float(d["damage"])])
	return " > ".join(parts)


## expect "stop": the first hit has `surf` and nothing after it. "pass": the first hit has `surf` and the round exits it.
func _probe(name: String, from: Vector3, to: Vector3, surf: String, expect: String) -> void:
	var h: Array[Dictionary] = _fire(from, to)
	if h.is_empty():
		_check(false, name, "no hit")
		return
	var first: Dictionary = h[0]
	var ok: bool = str(first["surface"]) == surf
	if expect == "stop":
		ok = ok and first["exit_pos"] == null and h.size() == 1
	else:
		ok = ok and first["exit_pos"] != null
	_check(ok, "%s: %s %s" % [name, surf, "stops" if expect == "stop" else "is shot through"], _desc(h))


# 2. fixed rays through known spots of the restaurant map
func _probes() -> void:
	_probe("kitchen/dining partition", Vector3(-4.6, 1.5, -13.5), Vector3(-4.6, 1.5, -17.0), "drywall", "pass")
	_probe("back-room partition", Vector3(-14.0, 1.6, -13.8), Vector3(-14.0, 1.6, -16.5), "plaster", "pass")
	_probe("front window", Vector3(-4.0, 2.3, -0.3), Vector3(-4.0, 2.3, -5.0), "glass", "pass")
	_probe("kitchen gas range", Vector3(-4.6, 0.5, -20.5), Vector3(-4.6, 0.5, -24.0), "metal_thick", "stop")
	_probe("old wood range", Vector3(-6.75, 0.5, -20.9), Vector3(-6.75, 0.5, -24.0), "metal_thick", "stop")
	_probe("swing door leaf (thin wood)", Vector3(-7.6, 1.0, -15.76), Vector3(-5.4, 1.0, -15.08), "wood", "pass")
	_probe("front brick facade", Vector3(-12.0, 4.2, 0.5), Vector3(-12.0, 4.2, -6.0), "brick", "stop")
	_probe("east brick wall into the alley", Vector3(6.5, 1.5, -10.0), Vector3(2.0, 1.5, -10.0), "brick", "stop")
	_probe("bar counter", Vector3(-13.6, 0.6, -10.2), Vector3(-17.6, 0.6, -10.2), "wood_thick", "stop")


# 3. rays through colliders found by surface (cars, range)
func _found_probes() -> void:
	var bodies: Array[Node] = level.find_children("*", "CollisionObject3D", true, false)
	var engine: CollisionObject3D = _first_box(bodies, "engine", Vector3(-30, -5, -30), Vector3(60, 10, 60))
	if engine:
		_through_box(engine, "engine block", "engine", "stop", 0)
	else:
		_check(false, "engine block found")
	var door: CollisionObject3D = _thin_box(bodies, "car_body", 0.15)
	if door:
		_through_box(door, "car door", "car_body", "pass", -1)
	else:
		_check(false, "car door found")


## First collider with a BoxShape3D and this surface whose origin is inside the AABB (pos, size).
func _first_box(bodies: Array[Node], surf: String, p: Vector3, s: Vector3) -> CollisionObject3D:
	var box := AABB(p, s)
	for n: Node in bodies:
		var co: CollisionObject3D = n
		if Ballistics.surface_of(co, 0) != surf or _box(co) == null:
			continue
		if box.has_point(co.global_position):
			return co
	return null


func _thin_box(bodies: Array[Node], surf: String, max_t: float) -> CollisionObject3D:
	for n: Node in bodies:
		var co: CollisionObject3D = n
		var bs: BoxShape3D = _box(co)
		if bs == null or Ballistics.surface_of(co, 0) != surf:
			continue
		var t: float = minf(bs.size.x, minf(bs.size.y, bs.size.z))
		if t <= max_t and bs.size.y > 0.5:
			return co
	return null


func _box(co: CollisionObject3D) -> BoxShape3D:
	for c: Node in co.get_children():
		if c is CollisionShape3D and (c as CollisionShape3D).shape is BoxShape3D and not (c as CollisionShape3D).disabled:
			return (c as CollisionShape3D).shape as BoxShape3D
	return null


## Shoot horizontally through the box centre along its thinnest horizontal axis (axis -1) or the given axis (0 x, 2 z).
func _through_box(co: CollisionObject3D, name: String, surf: String, expect: String, axis: int) -> void:
	var bs: BoxShape3D = _box(co)
	var xf: Transform3D = co.global_transform
	var ax: int = axis
	if ax < 0:
		ax = 0 if bs.size.x < bs.size.z else 2
	var local_dir := Vector3.RIGHT if ax == 0 else Vector3.BACK
	var dir: Vector3 = (xf.basis * local_dir).normalized()
	var c: Vector3 = xf.origin
	var reach: float = (bs.size.x if ax == 0 else bs.size.z) * 0.5 + 0.6
	_probe(name, c - dir * reach, c + dir * reach, surf, expect)


# 4. audit of every collider surface tag in the level
func _audit() -> void:
	var counts: Dictionary = {}
	var unknown: PackedStringArray = []
	var wallbang: PackedStringArray = []
	var thick_soft: int = 0
	for n: Node in level.find_children("*", "CollisionObject3D", true, false):
		var co: CollisionObject3D = n
		if co is CharacterBody3D or co is Area3D:
			continue
		var s: String = Ballistics.surface_of(co, 0)
		counts[s] = int(counts.get(s, 0)) + 1
		if not KNOWN.has(s):
			unknown.append("%s=%s" % [co.name, s])
		var bs: BoxShape3D = _box(co)
		if bs == null or is_inf(Ballistics.pen_cost(s)):
			continue
		var dims: Array = [bs.size.x, bs.size.y, bs.size.z]
		dims.sort()
		var t: float = dims[0]
		if not Ballistics.can_penetrate(s, t) or t * Ballistics.pen_cost(s) >= TOMMY_PEN:
			thick_soft += 1
		elif dims[1] * dims[2] >= 2.0:
			wallbang.append("%s %s %.2fm" % [co.name, s, t])
	print("[pen] surfaces: ", counts)
	print("[pen] wallbang-able surfaces >= 2 m2 (%d): %s" % [wallbang.size(), ", ".join(wallbang.slice(0, 40))])
	print("[pen] soft-tagged but too thick to shoot through (stop): %d" % thick_soft)
	_check(unknown.is_empty(), "every collider has a known surface tag", ", ".join(unknown.slice(0, 20)))
	var bad: PackedStringArray = []
	for w: String in wallbang:
		var parts: PackedStringArray = w.split(" ")
		# metal_thin here = fire-escape gratings (open mesh, <= 8 cm), not walls
		if not ["drywall", "plaster", "glass", "wood", "car_body", "fabric", "metal_thin"].has(parts[parts.size() - 2]):
			bad.append(w)
	_check(bad.is_empty(), "big wallbang-able colliders are only glass / drywall / plaster / thin wood / car body / fabric / gratings", ", ".join(bad))
