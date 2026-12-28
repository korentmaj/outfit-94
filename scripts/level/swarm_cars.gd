extends RefCounted
## Swarm integration: vehicles pack (outfit-94-swarm/vehicles). Visual swap for Props.sedan / Props.gwagon.
## The procedural colliders (thin car_body doors, engine block, glass) and the spot lights stay in props.gd:
## gameplay and penetration do not change. The pack's col_* hulls are removed so they do not double up.
## Cars face -Z, +Y up, origin on the ground between the axles (same frame as the procedural cars).

const DIR := "res://swarm/vehicles/"
## procedural paint key -> body colour on the luxury sedan
const PAINT := {"car_maroon": Color(0.30, 0.04, 0.06), "car_green": Color(0.07, 0.17, 0.12), "car_cream": Color(0.72, 0.67, 0.55),
	"car_blue": Color(0.09, 0.14, 0.30), "car_brown": Color(0.24, 0.14, 0.07)}


## v2 real cars (Sketchfab, assets/real/cars + assets/private/cars): same frame (-Z forward, origin on the
## ground between the axles), damage nodes door_fl.. / window_fl.. / hood_engine / engine_block / tyre_*.
## Generated swarm cars are only the fallback.
const REAL := {"car_sedan_lux": "car_regent", "car_sedan_lux_black": "car_regent", "car_suv_bratva": "car_truck"}
## paint material per real car (recoloured by the procedural paint key)
const REAL_PAINT := {"car_regent": "regent_carpaint", "car_wagon": "wagon_bsecolor"}


## Returns true when the model was placed (the caller then skips its primitive visuals).
static func place(b: RefCounted, id: String, f: Transform3D, paint: String, lit: bool, open_doors: Array = []) -> bool:
	if REAL.has(id) and place_real(b, str(REAL[id]), f, paint, lit, open_doors):
		return true
	var path: String = DIR + id + ".glb"
	if not ResourceLoader.exists(path):
		return false
	var ps: PackedScene = load(path) as PackedScene
	if ps == null:
		return false
	var n: Node3D = ps.instantiate() as Node3D
	n.transform = f
	for c: Node in n.find_children("col_*", "StaticBody3D", true, false):
		c.get_parent().remove_child(c)
		c.free()
	var snow: Node = n.find_child("snow_cap", true, false)
	if snow:
		snow.set_meta("surface", "snow")
	_materials(n, paint, lit)
	for key: String in open_doors:
		_open_door(n, key)
	(b.get("deco_root") as Node3D).add_child(n)
	return true


## Real Sketchfab car by manifest id ("car_regent", "car_wagon", "car_truck", "car_police"). Visual only: the
## caller keeps its primitive colliders (thin car_body doors, engine block, glass), so penetration stays as tested.
static func place_real(b: RefCounted, id: String, f: Transform3D, paint: String, lit: bool, open_doors: Array = []) -> bool:
	if not b.call("has_real", id):
		return false
	var n: Node3D = b.call("real", id, f, 90.0) as Node3D
	if n == null:
		return false
	var pm: String = str(REAL_PAINT.get(id, ""))
	var col: Variant = PAINT.get(paint, Color(0.012, 0.012, 0.014) if paint == "car_black" else null)
	for c: Node in n.find_children("*", "MeshInstance3D", true, false):
		var mi: MeshInstance3D = c
		for i: int in mi.mesh.get_surface_count():
			var m: BaseMaterial3D = mi.mesh.surface_get_material(i) as BaseMaterial3D
			if m == null:
				continue
			var mn: String = m.resource_name
			if pm != "" and mn == pm and col != null:
				var m2: BaseMaterial3D = m.duplicate()
				m2.albedo_color = col
				m2.albedo_texture = null
				m2.roughness = 0.25
				m2.metallic = 0.45
				m2.clearcoat_enabled = true
				m2.clearcoat = 1.0
				m2.clearcoat_roughness = 0.08
				mi.set_surface_override_material(i, m2)
			elif lit and (mn.contains("headlight") or mn.contains("clearglass")) and mi.name == "body":
				var m3: BaseMaterial3D = m.duplicate()
				m3.emission_enabled = true
				m3.emission = Color(1.0, 0.92, 0.75)
				m3.emission_energy_multiplier = 2.0
				mi.set_surface_override_material(i, m3)
	for key: String in open_doors:
		_open_door(n, key)
	return true


static func _materials(n: Node, paint: String, lit: bool) -> void:
	for c: Node in n.find_children("*", "MeshInstance3D", true, false):
		var mi: MeshInstance3D = c
		for i: int in mi.mesh.get_surface_count():
			var m: BaseMaterial3D = mi.mesh.surface_get_material(i) as BaseMaterial3D
			if m == null:
				continue
			var name: String = m.resource_name
			if name.begins_with("light_head") or name.begins_with("light_tail") or name.begins_with("light_indicator"):
				var m2: BaseMaterial3D = m.duplicate()
				if lit:
					m2.emission_energy_multiplier = 5.0 if name.begins_with("light_head") else 2.5
				else:
					m2.emission_enabled = false
				mi.set_surface_override_material(i, m2)
			elif name.begins_with("paint_") and PAINT.has(paint):
				var m3: BaseMaterial3D = m.duplicate()
				m3.albedo_color = PAINT[paint]
				mi.set_surface_override_material(i, m3)


## Swing door_FL/FR/RL/RR open around its front edge (~63 degrees), like the procedural open doors.
static func _open_door(n: Node, key: String) -> void:
	var door: MeshInstance3D = n.find_child("door_" + key.to_upper(), true, false) as MeshInstance3D
	if door == null:
		door = n.find_child("door_" + key, true, false) as MeshInstance3D   # real cars: lower-case damage nodes
	if door == null:
		return
	var glass: Node3D = n.find_child("glass_" + key.to_upper(), true, false) as Node3D
	if glass == null:
		glass = n.find_child("window_" + key, true, false) as Node3D
	var bb: AABB = door.transform * door.get_aabb()
	var side: float = -1.0 if key.ends_with("l") else 1.0
	var hinge := Vector3(bb.position.x if side < 0.0 else bb.end.x, 0.0, bb.position.z)
	var pivot := Node3D.new()
	pivot.name = "hinge_" + key
	pivot.position = hinge
	door.get_parent().add_child(pivot)
	for part: Node3D in [door, glass]:
		if part:
			var t: Transform3D = part.transform
			part.get_parent().remove_child(part)
			pivot.add_child(part)
			part.transform = Transform3D(t.basis, t.origin - hinge)
	pivot.rotation.y = side * 1.1
