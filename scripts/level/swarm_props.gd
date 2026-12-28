extends RefCounted
## Swarm integration: restaurant-props pack (outfit-94-swarm/restaurant-props) dressed into the map.
## Additive only: every prop sits in a spot the procedural map leaves free, so map.gd stays as it is.
## Props: glTF +Y up, meters, front = +Z (yaw rotates +Z to (sin yaw, 0, cos yaw)).
## Origins: floor = bottom centre, wall = bottom centre of the back face, top = top centre.
## Colliders are boxes with `surface` meta from the pack MANIFEST; good-cover pieces get cover markers.
## Missing glb -> the prop is skipped (no crash), as ARCHITECTURE asks.

const DIR := "res://swarm/restaurant/"
## MANIFEST surface per prop (fallback when a collider carries no extras)
const SURF := {"jukebox": "wood", "ceiling_fan": "metal_thin", "neon_sorrento": "glass", "walkin_door": "metal_thin",
	"wall_clock": "glass", "mop_bucket": "fabric", "leather_chair": "fabric", "cash_papers": "fabric",
	"ashtray_cigar": "glass", "whiskey_decanter": "glass", "whiskey_glass": "glass", "coat_rack": "wood",
	"shelf_cans": "metal_thin", "frame_photo_a": "wood", "frame_photo_b": "wood"}
const CEIL := 3.4
const INT_T := 0.14

var b: RefCounted
var fans: Array[Node3D] = []


func _init(builder: RefCounted) -> void:
	b = builder


var placed: int = 0
var bodies_total: int = 0


func build() -> void:
	_dining()
	_back_room()
	_kitchen()
	print("[swarm_props] placed %d props, %d colliders" % [placed, bodies_total])


## Places prop `id` (file prop_rest_<id>.glb) and returns its root, or null.
func put(id: String, pos: Vector3, yaw: float) -> Node3D:
	var path: String = DIR + "prop_rest_" + id + ".gltf"
	if not ResourceLoader.exists(path):
		return null
	var ps: PackedScene = load(path) as PackedScene
	if ps == null:
		return null
	var n: Node3D = ps.instantiate() as Node3D
	n.transform = Transform3D(Basis(Vector3.UP, yaw), pos)
	(b.get("static_root") as Node3D).add_child(n)   # static_root: the nav bake sees the props' colliders
	var bodies: int = _fix_bodies(n, SURF.get(id, "wood"))
	n.set_meta("swarm_bodies", bodies)
	placed += 1
	bodies_total += bodies
	return n


## The pack ships COL_*-convcolonly meshes -> StaticBody3D. Put them on the world layer (glass on layer 7)
## and give each the `surface` meta (glTF extras when the importer kept them, else the MANIFEST surface).
func _fix_bodies(n: Node, fallback: String) -> int:
	var count: int = 0
	for c: Node in n.find_children("*", "StaticBody3D", true, false):
		var body: StaticBody3D = c
		var surf: String = fallback
		if body.has_meta("extras"):
			var ex: Variant = body.get_meta("extras")
			if ex is Dictionary and (ex as Dictionary).has("surface"):
				surf = str(ex["surface"])
		elif body.get_parent() and body.get_parent().has_meta("extras"):
			var ex2: Variant = body.get_parent().get_meta("extras")
			if ex2 is Dictionary and (ex2 as Dictionary).has("surface"):
				surf = str(ex2["surface"])
		body.set_meta("surface", surf)
		body.collision_layer = 64 if surf == "glass" else 1
		body.collision_mask = 0
		count += 1
	return count


## Box collider in the prop's frame: local centre + size, rotated with the prop.
func box(pos: Vector3, yaw: float, local_center: Vector3, size: Vector3, surface: String, prop: Node3D = null) -> void:
	if prop != null and int(prop.get_meta("swarm_bodies", 0)) > 0:
		return
	b.call("collider", pos + Basis(Vector3.UP, yaw) * local_center, size, surface, yaw)


func _dining() -> void:
	# jukebox in the free south-west corner (front windows / bar end), facing east into the room
	var jp := Vector3(-17.25, 0, -4.1)
	var jb: Node3D = put("jukebox", jp, PI * 0.5)
	if jb:
		box(jp, PI * 0.5, Vector3(0, 0.69, 0.0), Vector3(0.86, 1.38, 0.6), "wood", jb)   # 0.6 m wood = 42 > Tommy 22
		b.call("cover", jp + Vector3(0.75, 0, 0.0), Vector3(1, 0, 0), "low", 0, "dining")
		b.call("omni", jp + Vector3(0.5, 1.0, 0), Color(1.0, 0.45, 0.2), 0.5, 2.5, false, 0.3)
	# neon sign inside the left front pane, facing the street (+z); the painted lettering sits in the middle pane
	var neon: Node3D = put("neon_sorrento", Vector3(-16.2, 1.62, -3.12), 0.0)
	if neon:
		_set_emission(neon, 3.5)   # pack note: keep neon at ~3-4 or it blows out under glow
	b.call("omni", Vector3(-16.2, 2.1, -3.3), Color(1.0, 0.2, 0.25), 0.6, 3.0, false, 0.4)
	# two ceiling fans between the pendants (blades spin in Level via swarm_spin)
	for p: Vector3 in [Vector3(-9.2, CEIL, -12.4), Vector3(-9.6, CEIL, -5.4)]:
		var f: Node3D = put("ceiling_fan", p, 0.0)
		if f:
			fans.append(f)
			for gi: Node in f.find_children("*", "GeometryInstance3D", true, false):
				(gi as GeometryInstance3D).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF   # no blade wedges in the fog
	# photos on the east wall between the existing paintings
	put("frame_photo_a", Vector3(-0.07, 1.55, -10.0), -PI * 0.5)
	put("frame_photo_b", Vector3(-0.07, 1.55, -6.8), -PI * 0.5)


func _back_room() -> void:
	# leather armchair in the south-west corner, angled into the room
	var cp := Vector3(-17.1, 0, -15.95)
	var n_leather_chair: Node3D = put("leather_chair", cp, PI * 0.75)
	if n_leather_chair:
		box(cp, PI * 0.75, Vector3(0, 0.45, 0), Vector3(0.8, 0.9, 0.82), "fabric", n_leather_chair)
	# the sit-down on the table: cash, ashtray, decanter, glasses (table top + runner = 0.795 m)
	var top: float = 0.795
	put("cash_papers", Vector3(-12.35, top, -19.0), 0.2)
	put("ashtray_cigar", Vector3(-15.35, top, -18.85), 0.6)
	put("ashtray_cigar", Vector3(-9.85, top, -19.15), -0.4)
	put("whiskey_decanter", Vector3(-10.95, top, -18.8), 0.0)
	put("whiskey_glass", Vector3(-14.3, top, -19.35), 0.0)
	put("whiskey_glass", Vector3(-11.6, top, -18.6), 0.0)
	put("whiskey_glass", Vector3(-9.6, top, -18.75), 0.0)
	# coat rack by the dining door
	var rp := Vector3(-10.9, 0, -15.45)
	var n_coat_rack: Node3D = put("coat_rack", rp, PI)
	if n_coat_rack:
		box(rp, PI, Vector3(0, 0.98, 0), Vector3(0.3, 1.96, 0.3), "wood", n_coat_rack)


func _kitchen() -> void:
	var wall_z: float = -15.0 - INT_T * 0.5
	# walk-in cooler door on the south wall east of the pass (faces north into the kitchen)
	var dp := Vector3(1.6, 0, wall_z)
	var n_walkin_door: Node3D = put("walkin_door", dp, PI)
	if n_walkin_door:
		box(dp, PI, Vector3(0, 1.1, 0.12), Vector3(1.1, 2.2, 0.2), "metal_thin", n_walkin_door)
	put("wall_clock", Vector3(1.6, 2.45, wall_z), PI)
	# mop bucket by the back door
	var mp := Vector3(3.35, 0, -20.7)
	var n_mop_bucket: Node3D = put("mop_bucket", mp, -PI * 0.5)
	if n_mop_bucket:
		box(mp, -PI * 0.5, Vector3(0, 0.2, 0), Vector3(0.6, 0.4, 0.34), "metal_thin", n_mop_bucket)
	# can shelf against the west wall, north of the back-room door
	var sp := Vector3(-7.75, 0, -22.3)
	var n_shelf_cans: Node3D = put("shelf_cans", sp, PI * 0.5)
	if n_shelf_cans:
		box(sp, PI * 0.5, Vector3(0, 0.9, 0), Vector3(1.2, 1.8, 0.46), "metal_thin", n_shelf_cans)


func _set_emission(n: Node, energy: float) -> void:
	for c: Node in n.find_children("*", "MeshInstance3D", true, false):
		var mi: MeshInstance3D = c
		if mi.mesh == null:
			continue
		for i: int in mi.mesh.get_surface_count():
			var m: StandardMaterial3D = mi.mesh.surface_get_material(i) as StandardMaterial3D
			if m and m.emission_enabled:
				var m2: StandardMaterial3D = m.duplicate()
				m2.emission_energy_multiplier = energy
				mi.set_surface_override_material(i, m2)


## Called every frame by the level (optional): spins the fan blades.
func spin(delta: float) -> void:
	for f: Node3D in fans:
		var blades: Node3D = f.find_child("ceiling_fan_blades", true, false) as Node3D
		if blades:
			blades.rotate_y(delta * 3.0)
