extends RefCounted
## The map: Trattoria Sorrento (back room, dining room, kitchen), the alley and the street.
## +x east, +z south (toward the street). Street road z 0..14, north sidewalk z -3..0, building fronts at z = -3.

const Props := preload("res://scripts/level/props.gd")

const CEIL := 3.4
const EXT_T := 0.35
const INT_T := 0.14

var b: RefCounted
var rng := RandomNumberGenerator.new()
var front_glass: Array[Node3D] = []
var destructibles: Array[Node3D] = []
var flicker_lights: Array[Light3D] = []
var getaway_lights: Array[Light3D] = []
var fx_parent: Node3D


func _init(builder: RefCounted, p_fx_parent: Node3D) -> void:
	b = builder
	fx_parent = p_fx_parent
	rng.seed = 1994


func build_all() -> void:
	_shell()
	_back_room()
	_dining()
	_kitchen()
	_alley()
	_street()
	_neighbors()
	_wall_dressing()


# ---------------------------------------------------------------- posters + grime (v2 art)

const POSTERS := "res://assets/look/posters/%s.png"


## Fictional 1994 posters (tools/make_posters.py) and soot/grime stains as decals on the outside walls.
func _wall_dressing() -> void:
	var front := Vector3(0, 0, 1)
	var alley_e := Vector3(-1, 0, 0)
	var rest_e := Vector3(1, 0, 0)
	var z_face: float = -3.0 + EXT_T + 0.01
	_wall_decal(Vector3(0.1, 1.55, z_face), front, "poster_fight", 0.55, 0.82, 0.04)
	_wall_decal(Vector3(0.75, 1.5, z_face), front, "poster_band", 0.55, 0.82, -0.05)
	_wall_decal(Vector3(-10.3, 1.45, z_face), front, "poster_alderman", 0.5, 0.75, 0.0)
	_wall_decal(Vector3(1.6, 0.45, z_face), front, "grime_a", 2.4, 1.1, 0.0, 0.9)
	_wall_decal(Vector3(-13.5, 0.4, z_face), front, "grime_b", 3.0, 1.0, 0.0, 0.8)
	_wall_decal(Vector3(8.99, 1.6, -4.7), alley_e, "poster_alderman", 0.5, 0.75, 0.03)
	_wall_decal(Vector3(8.99, 1.55, -5.35), alley_e, "poster_polka", 0.5, 0.75, -0.04)
	_wall_decal(Vector3(8.99, 1.45, -9.3), alley_e, "poster_lost_dog", 0.42, 0.63, 0.06)
	_wall_decal(Vector3(8.99, 0.6, -11.0), alley_e, "grime_a", 3.2, 1.3, 0.0, 1.0)
	_wall_decal(Vector3(8.99, 0.7, -19.5), alley_e, "grime_b", 3.6, 1.5, 0.0, 1.0)
	_wall_decal(Vector3(4 + EXT_T - 0.01, 1.5, -6.6), rest_e, "poster_fight", 0.55, 0.82, -0.03)
	_wall_decal(Vector3(4 + EXT_T - 0.01, 0.6, -16.6), rest_e, "grime_b", 3.0, 1.2, 0.0, 1.0)
	_wall_decal(Vector3(4 + EXT_T - 0.01, 0.6, -21.8), rest_e, "grime_a", 2.2, 1.2, 0.0, 1.0)


## Decal flat on a wall: `n` = the wall's outward normal, w x h metres, `tilt` = roll in radians.
func _wall_decal(pos: Vector3, n: Vector3, tex: String, w: float, h: float, tilt: float, mix: float = 1.0) -> Decal:
	var path: String = POSTERS % tex
	if not ResourceLoader.exists(path):
		return null
	var right: Vector3 = Vector3.UP.cross(n).normalized()
	var bs := Basis(right, n, right.cross(n)).rotated(n, tilt)
	var d := Decal.new()
	d.transform = Transform3D(bs, pos)
	d.size = Vector3(w, 0.3, h)
	d.texture_albedo = load(path)
	d.albedo_mix = mix
	d.normal_fade = 0.5
	d.upper_fade = 0.05
	d.lower_fade = 0.05
	d.distance_fade_enabled = true
	d.distance_fade_begin = 30.0
	d.distance_fade_length = 10.0
	d.cull_mask = 1
	b.deco_root.add_child(d)
	return d


# ---------------------------------------------------------------- wall helpers

## Solid rectangles of a wall [s0, s1, y0, y1] given openings [s0, s1, y0, y1] (s = distance along the wall).
static func segments(length: float, h: float, openings: Array) -> Array:
	var cuts: Array[float] = [0.0, length]
	for o: Array in openings:
		cuts.append(clampf(o[0], 0.0, length))
		cuts.append(clampf(o[1], 0.0, length))
	cuts.sort()
	var out: Array = []
	for i: int in cuts.size() - 1:
		var s0: float = cuts[i]
		var s1: float = cuts[i + 1]
		if s1 - s0 < 0.001:
			continue
		var mid: float = (s0 + s1) * 0.5
		# vertical intervals blocked by openings at this span
		var holes: Array = []
		for o: Array in openings:
			if mid > o[0] and mid < o[1]:
				holes.append([o[2], o[3]])
		holes.sort_custom(func(a: Array, c: Array) -> bool: return a[0] < c[0])
		var y: float = 0.0
		for hole: Array in holes:
			if hole[0] > y + 0.001:
				out.append([s0, s1, y, hole[0]])
			y = max(y, hole[1])
		if h > y + 0.001:
			out.append([s0, s1, y, h])
	return out


## Axis-aligned wall from a to b on the floor. `side` offsets the core: 0 centred, +1/-1 shifts along the normal.
func wall(a: Vector3, c: Vector3, h: float, t: float, m: Variant, surface: String, openings: Array = [], shift: float = 0.0) -> void:
	var along_x: bool = abs(c.x - a.x) > abs(c.z - a.z)
	var length: float = abs(c.x - a.x) if along_x else abs(c.z - a.z)
	var start: Vector3 = a if (c.x - a.x + c.z - a.z) > 0.0 else c
	for sg: Array in segments(length, h, openings):
		var s_mid: float = (sg[0] + sg[1]) * 0.5
		var y_mid: float = (sg[2] + sg[3]) * 0.5 + a.y
		var sl: float = sg[1] - sg[0]
		var hh: float = sg[3] - sg[2]
		if along_x:
			b.box(Vector3(start.x + s_mid, y_mid, start.z + shift), Vector3(sl, hh, t), m, surface)
		else:
			b.box(Vector3(start.x + shift, y_mid, start.z + s_mid), Vector3(t, hh, sl), m, surface)


## Destructible interior wall (S10, DestructiblePanel): same footprint as wall() with INT_T thickness, split
## into panels of <= 64 cells of ~0.3 m. front/back = [[y0, y1, Material]] bands; front faces +z for walls
## along x, -x for walls along z.
func dwall(a: Vector3, c: Vector3, surface: String, openings: Array, front: Array, back: Array, h: float = CEIL) -> Array[DestructiblePanel]:
	var along_x: bool = abs(c.x - a.x) > abs(c.z - a.z)
	var length: float = abs(c.x - a.x) if along_x else abs(c.z - a.z)
	var start: Vector3 = a if (c.x - a.x + c.z - a.z) > 0.0 else c
	var basis: Basis = Basis.IDENTITY if along_x else Basis(Vector3.UP, -PI * 0.5)
	var panels: Array[DestructiblePanel] = DestructiblePanel.build_wall(b.static_root, Transform3D(basis, start), length, h, INT_T, surface,
		{"openings": openings, "front": front, "back": back, "stud_material": b.mat_or("wood_crate"),
		"name": "DWall_%s_%d_%d" % [surface, int(start.x), int(start.z)]})
	destructibles.append_array(panels)
	return panels


func _bands(lower: String, upper: String, wains: float) -> Array:
	return [[0.0, wains, b.mat_or(lower)], [wains, CEIL + 1.0, b.mat_or(upper)]]


## Baseboard, chair rail and crown only (for destructible walls, which draw their own faces).
func trims(a: Vector3, c: Vector3, normal_off: float, openings: Array, wains: float) -> void:
	veneer(a, c, 0.0, 0.14, "wood_dark", normal_off, openings, 0.04)
	veneer(a, c, wains - 0.03, wains + 0.03, "wood_dark", normal_off, openings, 0.05)
	veneer(a, c, CEIL - 0.14, CEIL, "wood_dark", normal_off, [], 0.07)


## Kitchen swing doors: two wooden leaves with a porthole, propped open into the kitchen. Bullet-only layer
## (7), so they never block walking or the nav mesh; they take holes (DestructiblePanel, 0.22 m cells).
func _swing_doors(center: Vector3) -> void:
	var half: float = 0.69
	var open_deg: float = 72.0
	for side: int in [-1, 1]:
		var hinge := Vector3(center.x + float(side) * half, 0.03, center.z - 0.12)
		var yaw: float = deg_to_rad(open_deg) if side < 0 else deg_to_rad(180.0 - open_deg)
		var leaf: Array[DestructiblePanel] = DestructiblePanel.build_wall(b.static_root, Transform3D(Basis(Vector3.UP, yaw), hinge), 0.66, 2.0, 0.045, "wood",
			{"front": b.mat_or("door_green"), "back": b.mat_or("door_green"), "studs": false, "layer": 64, "cell": 0.22, "hp": 70.0,
			"openings": [[0.2, 0.46, 1.32, 1.62]], "name": "SwingDoor%d" % side})
		destructibles.append_array(leaf)


## A chair that splinters (DestructibleProp) instead of a static one.
func _breakable_chair(f: Transform3D) -> void:
	var n_static: int = b.static_root.get_child_count()
	var n_deco: int = b.deco_root.get_child_count()
	Props.chair(b, f)
	var parts: Array = []
	for i: int in range(n_static, b.static_root.get_child_count()):
		parts.append(b.static_root.get_child(i))
	for i: int in range(n_deco, b.deco_root.get_child_count()):
		parts.append(b.deco_root.get_child(i))
	destructibles.append(DestructibleProp.wrap(b.static_root, parts, 70.0, "wood"))


## Visual-only finish on one face of a wall. normal_off = signed distance from the wall line to the face.
func veneer(a: Vector3, c: Vector3, y0: float, y1: float, m: Variant, normal_off: float, openings: Array = [], depth: float = 0.02) -> void:
	var along_x: bool = abs(c.x - a.x) > abs(c.z - a.z)
	var length: float = abs(c.x - a.x) if along_x else abs(c.z - a.z)
	var start: Vector3 = a if (c.x - a.x + c.z - a.z) > 0.0 else c
	for sg: Array in segments(length, 99.0, openings):
		var lo: float = max(sg[2], y0)
		var hi: float = min(sg[3], y1)
		if hi - lo < 0.005:
			continue
		var s_mid: float = (sg[0] + sg[1]) * 0.5
		var sl: float = sg[1] - sg[0]
		var off: float = normal_off + signf(normal_off) * depth * 0.5
		if along_x:
			b.box(Vector3(start.x + s_mid, (lo + hi) * 0.5, start.z + off), Vector3(sl, hi - lo, depth), m, "", 0.0, false)
		else:
			b.box(Vector3(start.x + off, (lo + hi) * 0.5, start.z + s_mid), Vector3(depth, hi - lo, sl), m, "", 0.0, false)


## Room interior finish on one wall: wainscot (lower), rail, upper, baseboard, crown.
func finish(a: Vector3, c: Vector3, normal_off: float, openings: Array, lower: String, upper: String, wains: float) -> void:
	veneer(a, c, 0.0, wains, lower, normal_off, openings)
	veneer(a, c, wains, CEIL, upper, normal_off, openings)
	veneer(a, c, 0.0, 0.14, "wood_dark", normal_off, openings, 0.04)
	veneer(a, c, wains - 0.03, wains + 0.03, "wood_dark", normal_off, openings, 0.05)
	veneer(a, c, CEIL - 0.14, CEIL, "wood_dark", normal_off, [], 0.07)


func door_frame(center: Vector3, along_x: bool, w: float, h: float, depth: float) -> void:
	var m: String = "wood_dark"
	if along_x:
		b.box(center + Vector3(-w * 0.5 - 0.05, h * 0.5, 0), Vector3(0.1, h, depth + 0.06), m, "")
		b.box(center + Vector3(w * 0.5 + 0.05, h * 0.5, 0), Vector3(0.1, h, depth + 0.06), m, "")
		b.box(center + Vector3(0, h + 0.06, 0), Vector3(w + 0.3, 0.12, depth + 0.06), m, "")
	else:
		b.box(center + Vector3(0, h * 0.5, -w * 0.5 - 0.05), Vector3(depth + 0.06, h, 0.1), m, "")
		b.box(center + Vector3(0, h * 0.5, w * 0.5 + 0.05), Vector3(depth + 0.06, h, 0.1), m, "")
		b.box(center + Vector3(0, h + 0.06, 0), Vector3(depth + 0.06, 0.12, w + 0.3), m, "")


func floor_slab(x0: float, x1: float, z0: float, z1: float, m: String, surface: String, top: float = 0.0) -> void:
	b.box(Vector3((x0 + x1) * 0.5, top - 0.15, (z0 + z1) * 0.5), Vector3(x1 - x0, 0.3, z1 - z0), m, surface)


func ceiling(x0: float, x1: float, z0: float, z1: float, m: String) -> void:
	b.box(Vector3((x0 + x1) * 0.5, CEIL + 0.1, (z0 + z1) * 0.5), Vector3(x1 - x0, 0.2, z1 - z0), m, "concrete")


func fog_volume(center: Vector3, size: Vector3, albedo: Color, density: float, emission: Color = Color.BLACK) -> void:
	var fv := FogVolume.new()
	fv.position = center
	fv.size = size
	fv.shape = RenderingServer.FOG_VOLUME_SHAPE_BOX
	var fm := FogMaterial.new()
	fm.density = density
	fm.albedo = albedo
	fm.emission = emission
	fm.edge_fade = 0.3
	fv.material = fm
	b.deco_root.add_child(fv)


# ---------------------------------------------------------------- building shell

func _shell() -> void:
	# exterior walls of the restaurant (two storeys, brick outside)
	var H: float = 8.0
	var front_open: Array = [[0.8, 7.2, 0.9, 2.9], [8.2, 9.8, 0.0, 2.5], [10.8, 17.2, 0.9, 2.9],
		[19.0, 20.4, 4.6, 6.6], [14.0, 15.4, 4.6, 6.6], [5.0, 6.4, 4.6, 6.6], [1.4, 2.8, 4.6, 6.6]]
	# south facade z=-3, from x=-18 to 4 (s measured from x=-18)
	wall(Vector3(-18, 0, -3), Vector3(4, 0, -3), H, EXT_T, "brick", "brick", front_open, EXT_T * 0.5)
	b.box(Vector3(-18 - EXT_T * 0.5, H * 0.5, -3 + EXT_T * 0.5), Vector3(EXT_T, H, EXT_T), "brick", "brick")
	# west x=-18, north z=-23, east x=4 (back door at z -19.6..-18.4 => s from z=-23: 3.4..4.6)
	wall(Vector3(-18, 0, -23 - EXT_T), Vector3(-18, 0, -3), H, EXT_T, "brick", "brick", [], -EXT_T * 0.5)
	wall(Vector3(-18 - EXT_T, 0, -23), Vector3(4 + EXT_T, 0, -23), H, EXT_T, "brick", "brick", [], -EXT_T * 0.5)
	var east_open: Array = [[3.75, 4.95, 0.0, 2.2], [2.0, 3.0, 4.6, 6.4], [12.0, 13.0, 4.6, 6.4], [16.5, 17.5, 4.6, 6.4]]
	wall(Vector3(4, 0, -23 - EXT_T), Vector3(4, 0, -3 + EXT_T), H, EXT_T, "brick", "brick", east_open, EXT_T * 0.5)
	# roof + parapet
	b.box(Vector3(-7, H + 0.1, -13), Vector3(22.8, 0.2, 20.8), "tar_roof", "")
	b.box(Vector3(-7, H + 0.45, -3 + EXT_T * 0.5), Vector3(22.8, 0.5, EXT_T + 0.1), "facade_stone", "")
	b.box(Vector3(4 + EXT_T * 0.5, H + 0.45, -13), Vector3(EXT_T + 0.1, 0.5, 20.8), "facade_stone", "")
	# upper floor slab (the apartment floor) and dark upper-floor windows
	b.box(Vector3(-7, CEIL + 0.35, -13), Vector3(22, 0.3, 20), "concrete", "")
	for x: float in [-16.6, -12.0, -3.6, -1.0]:
		_upper_window(Vector3(x - 0.7 + 0.7, 5.6, -3 + EXT_T + 0.01), true, rng.randf() < 0.5)
	for z: float in [-20.5, -10.5, -6.0]:
		_upper_window(Vector3(4 + EXT_T + 0.01, 5.5, z), false, rng.randf() < 0.4)
	# floors and ceilings
	floor_slab(-18, -8, -23, -15, "carpet", "concrete")
	floor_slab(-18, 0, -15, -3, "parquet", "concrete")
	floor_slab(-8, 4, -23, -15, "tile_floor", "concrete")
	floor_slab(0, 4, -15, -3, "concrete", "concrete")
	ceiling(-18, -8, -23, -15, "ceiling")
	ceiling(-18, 0, -15, -3, "ceiling_tin")
	ceiling(-8, 4, -23, -15, "ceiling")
	ceiling(0, 4, -15, -3, "ceiling")
	# interior walls
	var br_dn: Array = [[5.3, 6.7, 0.0, 2.25]]             # back room -> dining door (x -12.6..-11.4)
	# destructible (Rainbow Six style): front = dining side (+z), back = back room / kitchen side
	dwall(Vector3(-18, 0, -15), Vector3(-8, 0, -15), "plaster", br_dn, _bands("wood_panel", "plaster_green", 1.1), _bands("wood_panel", "plaster_red", 2.2))
	var kt_dn: Array = [[1.3, 2.7, 0.0, 2.25], [4.4, 6.8, 1.0, 1.9]] # kitchen door (x -6.6..-5.4), pass-through (-3.6..-1.2)
	dwall(Vector3(-8, 0, -15), Vector3(0, 0, -15), "drywall", kt_dn, _bands("wood_panel", "plaster_green", 1.1), _bands("tile_wall", "plaster", 2.0))
	wall(Vector3(0, 0, -15), Vector3(4, 0, -15), CEIL, INT_T, "tile_wall", "drywall")
	var br_kt: Array = [[1.3, 2.7, 0.0, 2.25]]            # back room -> kitchen door (z -21.6..-20.4)
	dwall(Vector3(-8, 0, -23), Vector3(-8, 0, -15), "plaster", br_kt, _bands("wood_panel", "plaster_red", 2.2), _bands("tile_wall", "plaster", 2.0))
	dwall(Vector3(0, 0, -15), Vector3(0, 0, -3), "drywall", [], _bands("wood_panel", "plaster_green", 1.1), _bands("plaster_green", "plaster_green", 1.1))
	_swing_doors(Vector3(-6, 0, -15))
	door_frame(Vector3(-12, 0, -15), true, 1.4, 2.25, INT_T)
	door_frame(Vector3(-6, 0, -15), true, 1.4, 2.25, INT_T)
	door_frame(Vector3(-8, 0, -21), false, 1.4, 2.25, INT_T)
	door_frame(Vector3(4, 0, -19), false, 1.2, 2.2, EXT_T)
	door_frame(Vector3(-9, 0, -3 + EXT_T * 0.5), true, 1.6, 2.5, EXT_T)
	# pass-through sill + heat lamp
	b.box(Vector3(-2.4, 1.0, -15), Vector3(2.5, 0.06, 0.5), "steel", "metal_thin")
	b.box(Vector3(-2.4, 1.85, -15), Vector3(2.4, 0.08, 0.3), "steel", "", 0.0, false)
	b.omni(Vector3(-2.4, 1.7, -15), Color(1.0, 0.55, 0.25), 0.6, 2.5, false, 0.5)


func _upper_window(c: Vector3, along_x: bool, lit: bool) -> void:
	var size: Vector3 = Vector3(1.4, 2.0, 0.06) if along_x else Vector3(0.06, 2.0, 1.0)
	var out: Vector3 = Vector3(0, 0, 1) if along_x else Vector3(1, 0, 0)
	var kind: int = ((1 if rng.randf() < 0.6 else 2 + rng.randi() % 2) if lit else 0)
	Props.window_dummy(b, c, out, size.x if along_x else size.z, size.y, kind, rng)
	var fr: Vector3 = size + (Vector3(0.16, 0.16, 0.04) if along_x else Vector3(0.04, 0.16, 0.16))
	b.box(c + Vector3(0, size.y * 0.5 + 0.08, 0) + (Vector3(0, 0, 0.02) if along_x else Vector3(0.02, 0, 0)), Vector3(fr.x, 0.16, fr.z), "facade_stone", "", 0.0, false)
	b.box(c - Vector3(0, size.y * 0.5 + 0.06, 0) + (Vector3(0, 0, 0.06) if along_x else Vector3(0.06, 0, 0)), Vector3(fr.x, 0.1, fr.z + 0.1), "facade_stone", "", 0.0, false)
	# snow on the sill (soft-edged box)
	b.box(c - Vector3(0, size.y * 0.5 - 0.02, 0) + (Vector3(0, 0, 0.08) if along_x else Vector3(0.08, 0, 0)), Vector3(fr.x * 0.95, 0.06, 0.13) if along_x else Vector3(0.13, 0.06, fr.z * 0.95), "snow", "", 0.0, false)


# ---------------------------------------------------------------- back room

func _back_room() -> void:
	var br_dn: Array = [[5.3, 6.7, 0.0, 2.25]]
	var br_kt: Array = [[1.3, 2.7, 0.0, 2.25]]
	finish(Vector3(-18, 0, -23), Vector3(-8, 0, -23), 0.001, [], "wood_panel", "plaster_red", 2.2)
	# north wall inner face is at z=-23 (wall core sits outside); west inner face x=-18
	finish(Vector3(-18, 0, -23), Vector3(-18, 0, -15), 0.001, [], "wood_panel", "plaster_red", 2.2)
	trims(Vector3(-18, 0, -15), Vector3(-8, 0, -15), -INT_T * 0.5, br_dn, 2.2)
	trims(Vector3(-8, 0, -23), Vector3(-8, 0, -15), -INT_T * 0.5, br_kt, 2.2)
	# the table, player sits at the west end (x -16.8)
	Props.long_table(b, Props.frame(Vector3(-12.6, 0, -19), PI * 0.5), 6.4, rng)
	for i: int in 7:
		var x: float = -15.3 + float(i) * 0.9
		_breakable_chair(Props.frame(Vector3(x, 0, -19.95), 0.0))
		if i != 3:
			_breakable_chair(Props.frame(Vector3(x, 0, -18.05), PI))
	_breakable_chair(Props.frame(Vector3(-9.0, 0, -19), PI * 0.5)) # head chair at the east end (Carlo Morelli)
	# sideboard with a radio, a painting, coat rack
	if b.real("kit_cabinet", Props.frame(Vector3(-17.58, 0, -21.5), PI * 0.5), 35.0) != null:
		b.collider(Vector3(-17.58, 1.0, -21.5), Vector3(0.79, 2.0, 1.57), "wood")   # 0.79 m dresser: stops
	else:
		b.box(Vector3(-17.7, 0.45, -21.5), Vector3(0.5, 0.9, 2.2), "wood_dark", "wood")
		b.box(Vector3(-17.7, 0.92, -21.5), Vector3(0.55, 0.04, 2.25), "wood_bar", "")
		Props.bottle(b, Vector3(-17.7, 0.94, -21.9), "bottle_amber", 0.32)
		Props.bottle(b, Vector3(-17.65, 0.94, -21.7), "bottle_clear", 0.3)
		b.box(Vector3(-17.7, 1.05, -21.0), Vector3(0.3, 0.22, 0.45), "wood_crate", "")
	_painting(Vector3(-13, 1.9, -22.98), 0.0, Vector2(1.6, 1.0), Color(0.25, 0.18, 0.1))
	_painting(Vector3(-17.98, 1.7, -18.0), PI * 0.5, Vector2(0.8, 1.0), Color(0.15, 0.2, 0.12))
	# pendant lamps + sconces + candle glow
	for x: float in [-14.4, -10.8]:
		_pendant(Vector3(x, CEIL, -19), x < -12.0)
	b.omni(Vector3(-12.6, 1.1, -19), Color(1.0, 0.6, 0.3), 0.35, 2.4, false, 0.2)
	_sconce(Vector3(-17.9, 1.9, -20.5), Vector3(1, 0, 0))
	_sconce(Vector3(-8.1, 1.9, -17.5), Vector3(-1, 0, 0))
	# v2 art: cigar haze only, the global winter fog is cut back indoors (was +0.025 on top: milky)
	fog_volume(Vector3(-13, 1.7, -19), Vector3(10, 3.4, 8), Color(1.0, 0.8, 0.6), -0.006, Color(0.0, 0.0, 0.0))
	# cover: table both ways, door frames
	b.cover(Vector3(-12.0, 0, -15.7), Vector3(0, 0, 1), "high", 1, "backroom")
	b.cover(Vector3(-13.2, 0, -15.7), Vector3(0, 0, 1), "high", -1, "backroom")
	b.cover(Vector3(-8.7, 0, -20.0), Vector3(1, 0, 0), "high", -1, "backroom")


func _painting(c: Vector3, yaw: float, size: Vector2, tone: Color) -> void:
	var f := Props.frame(c, yaw)
	b.lbox(f, Vector3(0, 0, 0.02), Vector3(size.x + 0.14, size.y + 0.14, 0.04), "brass", "", false)
	b.lbox(f, Vector3(0, 0, 0.045), Vector3(size.x, size.y, 0.02), b.std(tone, 0.8), "", false)


func _pendant(top: Vector3, shadow: bool) -> void:
	b.cyl(top - Vector3(0, 0.4, 0), 0.008, 0.8, "black", "", false, -1.0, 4)
	b.cyl(top - Vector3(0, 0.88, 0), 0.08, 0.2, "brass", "", false, 0.28, 12)
	b.sphere(top - Vector3(0, 0.98, 0), 0.06, "pendant")
	# the shadowed pendant keeps a weak fog share: its shadow volumes (chairs, fans, figures) read as big grey wedges in the fog
	b.omni(top - Vector3(0, 1.05, 0), Color(1.0, 0.66, 0.36), 3.2, 7.0, shadow, 0.61 if shadow else 1.2, 1.2)


func _sconce(p: Vector3, out: Vector3) -> void:
	b.box(p, Vector3(0.12, 0.25, 0.12), "brass", "", 0.0, false)
	b.sphere(p + out * 0.08 + Vector3(0, 0.12, 0), 0.06, "pendant")
	b.omni(p + out * 0.25 + Vector3(0, 0.1, 0), Color(1.0, 0.6, 0.3), 0.5, 3.0, false, 0.6)


# ---------------------------------------------------------------- dining room

func _dining() -> void:
	var front_open: Array = [[0.8, 7.2, 0.9, 2.9], [8.2, 9.8, 0.0, 2.5], [10.8, 17.2, 0.9, 2.9]]
	var br_dn: Array = [[5.3, 6.7, 0.0, 2.25]]
	var kt_dn: Array = [[1.3, 2.7, 0.0, 2.25], [4.4, 6.8, 1.0, 1.9]]
	finish(Vector3(-18, 0, -3), Vector3(0, 0, -3), -0.001, front_open, "wood_panel", "plaster_green", 1.1)
	finish(Vector3(-18, 0, -15), Vector3(-18, 0, -3), 0.001, [], "wood_panel", "plaster_green", 1.1)
	trims(Vector3(-18, 0, -15), Vector3(-8, 0, -15), INT_T * 0.5, br_dn, 1.1)
	trims(Vector3(-8, 0, -15), Vector3(0, 0, -15), INT_T * 0.5, kt_dn, 1.1)
	trims(Vector3(0, 0, -15), Vector3(0, 0, -3), -INT_T * 0.5, [], 1.1)
	# front windows: glass panes (bullet-only layer 7), mullions, lettering, café curtains
	for span: Array in [[-17.2, -10.8], [-7.2, -0.8]]:
		var x0: float = span[0]
		var x1: float = span[1]
		var n: int = 3
		var w: float = (x1 - x0) / float(n)
		for i: int in n:
			var cx: float = x0 + w * (float(i) + 0.5)
			var pane: Node3D = DestructibleGlass.create(b.static_root, Transform3D(Basis.IDENTITY, Vector3(cx, 1.9, -3 + EXT_T * 0.5)),
				Vector3(w - 0.08, 2.0, 0.02), b.mat_or("glass"))
			front_glass.append(pane)
		for i: int in n + 1:
			b.box(Vector3(x0 + w * float(i), 1.9, -3 + EXT_T * 0.5), Vector3(0.08, 2.0, 0.12), "frame_dark", "")
		b.box(Vector3((x0 + x1) * 0.5, 0.9, -3 + EXT_T * 0.5), Vector3(x1 - x0 + 0.1, 0.06, EXT_T + 0.15), "wood_dark", "")
		b.box(Vector3((x0 + x1) * 0.5, 2.92, -3 + EXT_T * 0.5), Vector3(x1 - x0 + 0.1, 0.08, EXT_T + 0.05), "wood_dark", "")
		# brass rod + half curtains
		b.box(Vector3((x0 + x1) * 0.5, 1.55, -3.12), Vector3(x1 - x0, 0.02, 0.02), "brass", "", 0.0, false)
		b.box(Vector3((x0 + x1) * 0.5, 1.22, -3.13), Vector3(x1 - x0 - 0.1, 0.62, 0.015), b.std(Color(0.55, 0.47, 0.32), 0.95), "", 0.0, false)
		b.label("Trattoria Sorrento", Vector3((x0 + x1) * 0.5, 2.35, -2.8), 0.0, 0.006, Color(0.85, 0.65, 0.3), 1.2, 64)
	# front door (double, with glass)
	b.box(Vector3(-9.4, 1.25, -2.85), Vector3(0.75, 2.45, 0.06), "door_green", "wood").rotation.y = 0.0
	b.box(Vector3(-8.6, 1.25, -3.2), Vector3(0.06, 2.45, 0.75), "door_green", "wood") # open leaf, swung in
	# bar along the west wall: counter faces east (customers on the east side)
	var bar_f := Props.frame(Vector3(-15.6, 0, -9.0), -PI * 0.5)
	Props.bar_counter(b, bar_f, 7.0, rng)
	Props.bar_backwall(b, Props.frame(Vector3(-17.7, 0, -9.0), -PI * 0.5), 7.0, rng)
	b.omni(Vector3(-17.0, 2.4, -9.0), Color(1.0, 0.62, 0.3), 1.2, 4.5, false, 0.6)
	b.omni(Vector3(-16.4, 0.9, -9.0), Color(1.0, 0.5, 0.2), 0.4, 2.5, false, 0.2)
	_coat_room()
	# booths along the east wall, tables in the middle
	for z: float in [-13.2, -10.0, -6.8]:
		Props.booth(b, Props.frame(Vector3(-1.4, 0, z), PI * 0.5), rng)
	var tables: Array[Vector3] = [Vector3(-12.6, 0, -11.8), Vector3(-9.0, 0, -12.2), Vector3(-12.2, 0, -7.6),
		Vector3(-8.6, 0, -8.4), Vector3(-5.2, 0, -10.4), Vector3(-5.0, 0, -5.8), Vector3(-12.8, 0, -4.6)]
	for i: int in tables.size():
		if i % 2 == 0:
			Props.table_round(b, Props.frame(tables[i], rng.randf() * TAU), "cloth_check", 3, rng)
		else:
			Props.table_square(b, Props.frame(tables[i], rng.randf_range(-0.2, 0.2)), "cloth_check", rng)
	# two wood-clad pillars
	for p: Vector3 in [Vector3(-10.6, 0, -10.0), Vector3(-6.8, 0, -7.0)]:
		b.box(p + Vector3(0, CEIL * 0.5, 0), Vector3(0.5, CEIL, 0.5), "plaster_green", "concrete")
		b.box(p + Vector3(0, 0.55, 0), Vector3(0.56, 1.1, 0.56), "wood_panel", "")
		b.box(p + Vector3(0, CEIL - 0.1, 0), Vector3(0.62, 0.2, 0.62), "wood_dark", "")
	# coat rack, framed photos, a jukebox glow
	_painting(Vector3(-17.98, 1.9, -13.6), PI * 0.5, Vector2(0.6, 0.8), Color(0.3, 0.28, 0.24))
	_painting(Vector3(-0.08, 1.9, -11.6), -PI * 0.5, Vector2(0.7, 0.5), Color(0.28, 0.24, 0.2))
	_painting(Vector3(-0.08, 1.9, -8.4), -PI * 0.5, Vector2(0.7, 0.5), Color(0.22, 0.24, 0.26))
	_painting(Vector3(-0.08, 1.9, -5.2), -PI * 0.5, Vector2(0.7, 0.5), Color(0.3, 0.22, 0.2))
	b.box(Vector3(-17.5, 0.8, -13.9), Vector3(0.6, 1.6, 0.5), "wood_dark", "wood")
	b.box(Vector3(-17.18, 1.1, -13.9), Vector3(0.02, 0.6, 0.38), b.emissive(Color(1.0, 0.45, 0.15), 1.5), "", 0.0, false)
	b.omni(Vector3(-16.8, 1.1, -13.9), Color(1.0, 0.45, 0.15), 0.5, 2.5, false, 0.3)
	# lights
	_pendant(Vector3(-12.4, CEIL, -9.8), true)
	_pendant(Vector3(-7.2, CEIL, -9.6), false)
	_pendant(Vector3(-4.0, CEIL, -6.2), false)
	_pendant(Vector3(-12.4, CEIL, -5.6), false)
	_sconce(Vector3(-0.1, 1.95, -9.9), Vector3(-1, 0, 0))
	_sconce(Vector3(-0.1, 1.95, -6.6), Vector3(-1, 0, 0))
	_sconce(Vector3(-0.1, 1.95, -13.2), Vector3(-1, 0, 0))
	fog_volume(Vector3(-9, 1.7, -9), Vector3(18, 3.4, 12), Color(1.0, 0.82, 0.62), -0.004)   # v2 art: was +0.02 (milky dining room)
	# cover: crew faces the street (+z), bratva faces the back (-z)
	for p: Vector3 in [Vector3(-10.6, 0, -10.0), Vector3(-6.8, 0, -7.0)]:
		b.cover(p + Vector3(0, 0, -0.75), Vector3(0, 0, 1), "high", 1, "dining")
		b.cover(p + Vector3(0, 0, 0.75), Vector3(0, 0, -1), "high", -1, "dining")
	b.cover_pair(Vector3(-15.6, 0, -11.5), Vector3(1, 0, 0), 0.3, "low", 0, "dining")
	b.cover_pair(Vector3(-15.6, 0, -7.0), Vector3(1, 0, 0), 0.3, "low", 0, "dining")
	for z: float in [-13.2, -10.0, -6.8]:
		b.cover(Vector3(-2.7, 0, z - 1.4), Vector3(0, 0, 1), "low", 0, "dining")
		b.cover(Vector3(-2.7, 0, z + 1.4), Vector3(0, 0, -1), "low", 0, "dining")
	for i: int in tables.size():
		if i % 2 == 1:
			continue
		b.cover(tables[i] + Vector3(0, 0, -0.9), Vector3(0, 0, 1), "low", 0, "dining")
		b.cover(tables[i] + Vector3(0, 0, 0.9), Vector3(0, 0, -1), "low", 0, "dining")
	b.cover(Vector3(-6.6, 0, -14.2), Vector3(0, 0, 1), "high", -1, "dining")
	b.cover(Vector3(-11.0, 0, -14.3), Vector3(0, 0, 1), "high", 1, "dining")
	b.cover(Vector3(-10.4, 0, -3.8), Vector3(0, 0, -1), "high", 1, "dining")
	b.cover(Vector3(-7.6, 0, -3.8), Vector3(0, 0, -1), "high", -1, "dining")


## Coat-check nook in the south-west corner of the dining room (S10): two 2.4 m drywall partitions that
## break under fire, so the corner is no safe hiding place. Door on the east side, aligned with a mullion.
func _coat_room() -> void:
	var x_e: float = -15.07
	var wains: Array = _bands("wood_panel", "plaster_green", 1.1)
	dwall(Vector3(-18, 0, -5.0), Vector3(x_e, 0, -5.0), "drywall", [], wains, wains, 2.4)
	dwall(Vector3(x_e, 0, -5.0), Vector3(x_e, 0, -3.0), "drywall", [[0.15, 1.05, 0.0, 2.1]], wains, wains, 2.4)
	b.box(Vector3((-18.0 + x_e) * 0.5, 2.42, -5.0), Vector3(x_e + 18.0 + 0.1, 0.04, 0.2), "wood_dark", "")
	b.box(Vector3(x_e, 2.42, -4.0), Vector3(0.2, 0.04, 2.0), "wood_dark", "")
	b.box(Vector3(x_e, 2.17, -4.4), Vector3(0.2, 0.06, 0.96), "wood_dark", "")
	b.label("Coats", Vector3(x_e + 0.11, 2.27, -4.4), PI * 0.5, 0.004, Color(0.85, 0.65, 0.3), 1.0, 48)
	# hooks rail + coats on the inside of the north partition, a hat stand
	b.box(Vector3(-16.5, 1.75, -4.9), Vector3(2.4, 0.06, 0.04), "wood_dark", "", 0.0, false)
	var tones: Array[Color] = [Color(0.12, 0.11, 0.1), Color(0.25, 0.2, 0.15), Color(0.16, 0.16, 0.2), Color(0.3, 0.26, 0.2)]
	for i: int in 4:
		b.box(Vector3(-17.4 + float(i) * 0.58, 1.3, -4.84), Vector3(0.42, 0.9, 0.08), b.std(tones[i], 0.9), "", 0.0, false)
	b.cyl(Vector3(-17.55, 0.9, -3.5), 0.025, 1.8, "wood_dark", "wood")
	b.omni(Vector3(-16.5, 2.2, -4.0), Color(1.0, 0.62, 0.32), 0.35, 3.0, false, 0.3)


# ---------------------------------------------------------------- kitchen

func _kitchen() -> void:
	var kt_dn: Array = [[1.3, 2.7, 0.0, 2.25], [4.4, 6.8, 1.0, 1.9]]
	var br_kt: Array = [[1.3, 2.7, 0.0, 2.25]]
	var east_open: Array = [[3.4, 4.6, 0.0, 2.2]]
	veneer(Vector3(-8, 0, -23), Vector3(4, 0, -23), 0.0, 2.0, "tile_wall", 0.001)
	veneer(Vector3(-8, 0, -23), Vector3(4, 0, -23), 2.0, CEIL, "plaster", 0.001)
	veneer(Vector3(0, 0, -15), Vector3(4, 0, -15), 0.0, 2.0, "tile_wall", -INT_T * 0.5)
	veneer(Vector3(4, 0, -23), Vector3(4, 0, -15), 0.0, 2.0, "tile_wall", -0.001, east_open)
	veneer(Vector3(4, 0, -23), Vector3(4, 0, -15), 2.0, CEIL, "plaster", -0.001, east_open)
	# stoves + hood along the north wall
	Props.stove(b, Props.frame(Vector3(-4.6, 0, -22.5), 0.0))
	Props.stove(b, Props.frame(Vector3(-3.3, 0, -22.5), 0.0))
	Props.stove(b, Props.frame(Vector3(-2.0, 0, -22.5), 0.0))
	Props.hood(b, Props.frame(Vector3(-3.3, 0, -22.4), PI), 4.0)   # PI: local +z = the north wall
	if b.real("kit_sink", Props.frame(Vector3(0.6, 0, -22.62), 0.0), 35.0) != null:
		b.collider(Vector3(0.6, 0.7, -22.62), Vector3(2.56, 0.76, 0.76), "concrete")   # stone wall counter: stops
		b.real("kit_shelf_jars", Props.frame(Vector3(0.6, 0.55, -22.89), 0.0), 30.0)
	else:
		Props.steel_counter(b, Props.frame(Vector3(0.6, 0, -22.6), 0.0), 2.6)
	# old cast-iron wood range against a stone splash wall in the north-west corner (stops rounds)
	if b.real("kit_shelf_stove_wall", Props.frame(Vector3(-6.75, 0, -22.73), 0.0), 35.0) != null:
		b.collider(Vector3(-6.75, 1.0, -22.8), Vector3(1.79, 2.0, 0.4), "stone")
	if b.real("kit_range_wood", Props.frame(Vector3(-6.75, 0, -22.15), 0.0), 35.0) != null:
		b.collider(Vector3(-6.75, 0.45, -22.15), Vector3(0.92, 0.9, 0.62), "metal_thick")
		b.omni(Vector3(-6.75, 0.5, -21.7), Color(1.0, 0.45, 0.15), 0.35, 1.8, false, 0.2)   # firebox glow
	if b.real("kit_wood_bin", Props.frame(Vector3(-5.65, 0, -22.25), 0.3), 25.0) != null:
		b.collider(Vector3(-5.65, 0.2, -22.25), Vector3(0.5, 0.4, 0.52), "metal_thin")
	if b.real("kit_lamp", Props.frame(Vector3(-6.75, CEIL, -21.6), 0.0), 30.0) != null:
		b.omni(Vector3(-6.75, CEIL - 0.45, -21.6), Color(1.0, 0.72, 0.42), 0.9, 4.5, false, 0.5)
	Props.fridge(b, Props.frame(Vector3(3.4, 0, -22.4), PI))   # doors face the room
	# center island + prep line under the pass-through
	Props.steel_counter(b, Props.frame(Vector3(-2.2, 0, -19.0), 0.0), 4.4, 1.0)
	Props.steel_counter(b, Props.frame(Vector3(-2.0, 0, -15.5), PI), 5.0, 0.7)
	var pots: Array = ["prop_enamel_pot", "prop_brass_pot", "prop_enamel_pot"]
	for i: int in 3:
		var x: float = [-3.8, -2.4, -0.8][i]
		if b.fit_model([pots[i]], Props.frame(Vector3(x, 1.04, -19.0), rng.randf() * TAU), 0.3) == null:
			b.cyl(Vector3(x, 1.05, -19.0), 0.16, 0.24, "steel", "", true, -1.0, 12, 20.0)
	b.box(Vector3(-1.6, 0.95, -19.1), Vector3(0.6, 0.04, 0.4), "wood_crate", "", 0.0, false)
	# shelves on the west wall (between doors)
	if b.real("kit_cabinet", Props.frame(Vector3(-7.53, 0, -17.6), PI * 0.5), 35.0) != null:
		b.collider(Vector3(-7.53, 1.0, -17.6), Vector3(0.79, 2.0, 1.57), "wood")   # 0.79 m of dresser: too thick, stops
	else:
		Props.shelf(b, Props.frame(Vector3(-7.6, 0, -17.6), PI * 0.5), 2.2, rng)
	Props.shelf(b, Props.frame(Vector3(3.7, 0, -16.6), -PI * 0.5), 2.0, rng)
	# hanging pots rail
	if b.real(Props.REST % "pan_rack", Props.frame(Vector3(-3.0, CEIL, -19.0), 0.0), 30.0) != null:
		b.real(Props.REST % "pan_rack", Props.frame(Vector3(-1.4, CEIL, -19.0), PI), 30.0)
	else:
		b.box(Vector3(-2.2, 2.4, -19.0), Vector3(3.6, 0.04, 0.04), "steel", "", 0.0, false)
		for i: int in 6:
			b.cyl(Vector3(-3.8 + float(i) * 0.6, 2.2, -19.0), 0.12, 0.18, "steel_dark", "", false, -1.0, 10, 15.0)
	# fluorescent tubes (one flickers)
	for p: Vector3 in [Vector3(-4.5, CEIL - 0.08, -19.0), Vector3(0.5, CEIL - 0.08, -19.0), Vector3(-2.0, CEIL - 0.08, -16.4)]:
		b.box(p, Vector3(1.3, 0.06, 0.16), "steel", "", 0.0, false)
		b.box(p - Vector3(0, 0.05, 0), Vector3(1.2, 0.04, 0.06), "fluoro", "", 0.0, false)
	b.omni(Vector3(-4.5, CEIL - 0.3, -19.0), Color(0.82, 0.92, 1.0), 1.6, 7.5, true, 0.8)
	var fl: OmniLight3D = b.omni(Vector3(0.5, CEIL - 0.3, -19.0), Color(0.8, 0.92, 1.0), 1.5, 7.0, false, 0.8)
	flicker_lights.append(fl)
	b.omni(Vector3(-2.0, CEIL - 0.3, -16.4), Color(0.82, 0.92, 1.0), 0.9, 5.0, false, 0.6)
	fog_volume(Vector3(-2, 1.7, -19), Vector3(12, 3.4, 8), Color(0.85, 0.9, 0.95), -0.011)   # was +0.03: a milky kitchen
	# cover: crew faces the back door (+x), bratva faces the dining door (-x)
	b.cover_pair(Vector3(-2.2, 0, -19.0), Vector3(1, 0, 0), 2.2, "low", 0, "kitchen")
	b.cover(Vector3(-2.2, 0, -18.1), Vector3(1, 0, 0), "low", 1, "kitchen")
	b.cover(Vector3(-2.2, 0, -19.9), Vector3(-1, 0, 0), "low", -1, "kitchen")
	b.cover(Vector3(2.6, 0, -21.6), Vector3(-1, 0, 0), "high", 1, "kitchen")
	b.cover(Vector3(-5.6, 0, -21.6), Vector3(1, 0, 0), "low", 0, "kitchen")
	b.cover(Vector3(-6.5, 0, -16.0), Vector3(1, 0, 0), "high", 1, "kitchen")
	b.cover(Vector3(3.4, 0, -17.8), Vector3(-1, 0, 0), "high", -1, "kitchen")
	b.cover(Vector3(-0.2, 0, -16.5), Vector3(1, 0, 0), "low", 0, "kitchen")


# ---------------------------------------------------------------- alley

func _alley() -> void:
	floor_slab(4 + EXT_T, 9, -28, -3, "concrete_dark", "concrete")
	# east wall of the alley = the liquor building (x 9..), north dead end
	wall(Vector3(9, 0, -28), Vector3(9, 0, -3 + EXT_T), 9.0, 0.4, "brick_dark", "brick", [[6.0, 7.2, 0.0, 2.2]], 0.2)
	b.box(Vector3(9.01, 1.1, -21.4), Vector3(0.06, 2.2, 1.1), "door_green", "", 0.0, true)
	wall(Vector3(-18, 0, -28), Vector3(9.4, 0, -28), 12.0, 0.4, "brick_dark", "brick", [], -0.2)
	b.box(Vector3(-7, 6.0, -25.6), Vector3(22.8, 12.0, 4.6), "brick_dark", "brick")
	# upper windows on the alley walls (some lit)
	for z: float in [-25.0, -18.5, -12.0, -6.0]:
		_upper_window(Vector3(8.98, 5.0, z), false, rng.randf() < 0.5)
		_upper_window(Vector3(8.98, 8.0, z + 1.2), false, rng.randf() < 0.3)
	# dumpsters, crates, bags, pallets
	Props.dumpster(b, Props.frame(Vector3(7.9, 0, -24.4), PI * 0.5))
	Props.dumpster(b, Props.frame(Vector3(7.9, 0, -13.6), PI * 0.5))
	Props.crate(b, Props.frame(Vector3(5.0, 0, -24.0), 0.3), 0.8)
	Props.crate(b, Props.frame(Vector3(5.1, 0, -23.1), -0.1), 0.7)
	b.box(Vector3(5.05, 1.15, -23.6), Vector3(0.6, 0.5, 0.6), "wood_crate", "wood", 0.2)
	Props.crate(b, Props.frame(Vector3(5.0, 0, -9.0), 0.1), 0.9)
	Props.crate(b, Props.frame(Vector3(8.4, 0, -6.4), 0.5), 0.8)
	Props.trash_bags(b, Vector3(8.2, 0, -16.0), rng, 5)
	Props.trash_bags(b, Vector3(4.9, 0, -12.6), rng, 3)
	b.box(Vector3(4.7, 0.6, -15.5), Vector3(0.12, 1.2, 1.0), "wood_crate", "", 0.0) # leaning pallet
	var drum_a: Node3D = b.cyl(Vector3(5.0, 0.45, -6.0), 0.3, 0.9, "iron_rust", "metal_thick", true, 0.3, 12) # oil drum
	var drum_b: Node3D = b.cyl(Vector3(5.55, 0.45, -5.6), 0.3, 0.9, "steel_dark", "metal_thick", true, 0.3, 12)
	if b.real("barrel_rusty", Props.frame(Vector3(5.0, 0, -6.0), 0.4), 45.0) != null:
		_hide_mesh(drum_a)
	if b.real("barrel_stove", Props.frame(Vector3(5.55, 0, -5.6), 1.2), 45.0) != null:
		_hide_mesh(drum_b)
	_alley_dressing()
	# fire escape on the east wall, a holder stands on the first platform (y 3.0)
	Props.fire_escape(b, Props.frame(Vector3(8.45, -0.5, -10.0), -PI * 0.5), 2)
	# drainpipe + back-door bulb + steam vent
	b.cyl(Vector3(4.5, 4.0, -21.0), 0.06, 8.0, "iron_rust", "", true, -1.0, 6)
	b.box(Vector3(4.42, 2.5, -19.0), Vector3(0.2, 0.15, 0.2), "iron_black", "", 0.0, false)
	b.sphere(Vector3(4.5, 2.38, -19.0), 0.06, "pendant")
	b.omni(Vector3(4.8, 2.3, -19.0), Color(1.0, 0.7, 0.4), 2.2, 7.0, false, 1.0)
	Props.steam_vent(b, Vector3(7.4, 0.0, -21.4), fx_parent)
	# the sodium lamp
	b.box(Vector3(8.75, 4.4, -12.0), Vector3(0.5, 0.1, 0.1), "iron_black", "", 0.0, false)
	b.box(Vector3(8.4, 4.3, -12.0), Vector3(0.4, 0.14, 0.3), "iron_black", "", 0.0, false)
	b.box(Vector3(8.4, 4.21, -12.0), Vector3(0.3, 0.03, 0.2), "sodium_bulb", "", 0.0, false)
	b.spot(Vector3(8.3, 4.1, -12.0), Vector3(6.2, 0.0, -11.0), Color(1.0, 0.55, 0.2), 20.0, 16.0, 72.0, true, 2.0)
	b.omni(Vector3(6.5, 3.0, -4.0), Color(1.0, 0.6, 0.3), 1.2, 8.0, false, 1.0)
	# puddles + snow
	_snow_strip(Vector3(4.65, 0, -15.5), Vector3(0.5, 0.12, 24.0))
	_snow_strip(Vector3(8.7, 0, -15.5), Vector3(0.6, 0.15, 24.0))
	b.box(Vector3(7.9, 1.32, -24.4), Vector3(1.1, 0.06, 1.8), "snow", "", 0.0, false)
	b.box(Vector3(7.9, 1.32, -13.6), Vector3(1.1, 0.06, 1.8), "snow", "", 0.0, false)
	fog_volume(Vector3(6.5, 3.0, -15.5), Vector3(5, 6, 25), Color(0.7, 0.75, 0.85), 0.03)
	# cover, crew going south (+z) and bratva holding the mouth facing north (-z)
	b.cover(Vector3(7.9, 0, -22.8), Vector3(0, 0, 1), "low", -1, "alley")
	b.cover(Vector3(5.0, 0, -22.2), Vector3(0, 0, 1), "low", 1, "alley")
	b.cover(Vector3(7.9, 0, -15.2), Vector3(0, 0, -1), "low", 0, "alley")
	b.cover(Vector3(7.9, 0, -12.0), Vector3(0, 0, 1), "low", -1, "alley")
	b.cover(Vector3(4.9, 0, -14.0), Vector3(0, 0, 1), "low", 1, "alley")
	b.cover(Vector3(5.0, 0, -10.0), Vector3(0, 0, 1), "low", 1, "alley")
	b.cover(Vector3(5.0, 0, -8.0), Vector3(0, 0, -1), "low", 1, "alley")
	b.cover(Vector3(8.4, 0, -7.2), Vector3(0, 0, -1), "low", -1, "alley")
	b.cover(Vector3(5.2, 0, -4.8), Vector3(0, 0, -1), "low", 1, "alley")


## Hide the primitive visual of a body made by b.box/b.cyl (its collider stays).
func _hide_mesh(n: Node3D) -> void:
	for c: Node in n.get_children():
		if c is MeshInstance3D:
			(c as MeshInstance3D).visible = false


## v2 set dressing (real CC0 models from assets/real/v2kit): aircon units on the walls, crates by the back
## door, a military crate, puddles. Kept to the walls so the walking line in the middle stays free.
func _alley_dressing() -> void:
	for a: Array in [[Vector3(8.78, 3.4, -17.5), -PI * 0.5], [Vector3(8.78, 6.6, -8.0), -PI * 0.5], [Vector3(4.57, 3.6, -11.0), PI * 0.5],
			[Vector3(4.57, 5.9, -6.5), PI * 0.5]]:
		var u: Node3D = b.real("aircon_unit", Props.frame(a[0], a[1]), 45.0)
		if u:
			b.box(a[0] + Basis(Vector3.UP, a[1]) * Vector3(0, 0.5, 0.0), Vector3(1.6, 0.06, 0.3), "snow", "", a[1], false)
	for i: int in 3:
		b.real("crate_plastic", Props.frame(Vector3(4.75, 0.25 * float(i), -20.35), 0.1 * float(i)), 30.0)
	b.collider(Vector3(4.75, 0.4, -20.35), Vector3(0.5, 0.8, 0.45), "metal_thin")
	if b.real("crate_military", Props.frame(Vector3(8.45, 0, -18.6), PI * 0.5), 35.0) != null:
		b.collider(Vector3(8.45, 0.15, -18.6), Vector3(0.98, 0.3, 1.82), "wood")
	for p: Array in [[Vector3(6.6, 0, -17.0), Vector2(1.1, 0.6)], [Vector3(6.2, 0, -9.5), Vector2(0.8, 1.0)], [Vector3(7.0, 0, -4.6), Vector2(1.2, 0.6)],
			[Vector3(-6.0, -0.15, 0.9), Vector2(2.2, 0.6)], [Vector3(10.0, -0.15, 13.1), Vector2(2.6, 0.6)], [Vector3(25.0, -0.15, 0.9), Vector2(1.8, 0.5)]]:
		_puddle(p[0], p[1])


func _puddle(c: Vector3, size: Vector2) -> void:
	var mi := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = 0.5
	cm.bottom_radius = 0.5
	cm.height = 0.004
	cm.radial_segments = 20
	cm.rings = 1
	mi.mesh = cm
	var m := StandardMaterial3D.new()
	m.albedo_color = Color(0.06, 0.062, 0.066)
	m.roughness = 0.12
	m.metallic = 0.0
	mi.material_override = m
	mi.position = c + Vector3(0, 0.004, 0)
	mi.scale = Vector3(size.x, 1.0, size.y)
	mi.rotation.y = rng.randf() * TAU
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	b.deco_root.add_child(mi)


func _snow_strip(c: Vector3, size: Vector3) -> void:
	# lumpy bank made of squashed spheres along the strip's long axis
	var along_x: bool = size.x > size.z
	var length: float = size.x if along_x else size.z
	var n: int = int(length / 1.0)
	for i: int in n:
		var t: float = -length * 0.5 + (float(i) + 0.5) * length / float(n)
		var p: Vector3 = c + (Vector3(t, 0, 0) if along_x else Vector3(0, 0, t))
		var w: float = (size.z if along_x else size.x) * rng.randf_range(0.8, 1.3)
		var s := Vector3(rng.randf_range(1.4, 2.0), size.y * rng.randf_range(1.0, 1.6), w) if along_x else Vector3(w, size.y * rng.randf_range(1.0, 1.6), rng.randf_range(1.4, 2.0))
		b.sphere(p + Vector3(0, -size.y * 0.25, 0), 0.5, "snow", s, false)


# ---------------------------------------------------------------- street

func _street() -> void:
	# road, sidewalks, curbs
	b.box(Vector3(2, -0.3, 7), Vector3(88, 0.3, 14), "asphalt", "concrete")
	floor_slab(-44, 4 + EXT_T, -3, 0, "sidewalk", "concrete")
	floor_slab(9, 46, -3, 0, "sidewalk", "concrete")
	floor_slab(4 + EXT_T, 9, -3, 0, "sidewalk", "concrete")
	floor_slab(-44, 46, 14, 17, "sidewalk", "concrete")
	b.box(Vector3(1, -0.075, 0.06), Vector3(90, 0.15, 0.12), "concrete", "")
	b.box(Vector3(1, -0.075, 13.94), Vector3(90, 0.15, 0.12), "concrete", "")
	# invisible curb ramps so bodies (player, actors) can step up the 15 cm curb
	var r1: StaticBody3D = b.collider(Vector3(1, -0.095, 0.15), Vector3(90, 0.04, 0.34), "concrete")
	r1.rotation.x = 0.4636
	var r2: StaticBody3D = b.collider(Vector3(1, -0.095, 13.85), Vector3(90, 0.04, 0.34), "concrete")
	r2.rotation.x = -0.4636
	# lane markings: double yellow + dashed parking lines
	var yellow: Material = b.std(Color(0.55, 0.42, 0.08), 0.6)
	b.box(Vector3(1, -0.148, 6.92), Vector3(88, 0.005, 0.1), yellow, "", 0.0, false)
	b.box(Vector3(1, -0.148, 7.08), Vector3(88, 0.005, 0.1), yellow, "", 0.0, false)
	var white: Material = b.std(Color(0.45, 0.45, 0.43), 0.7)
	for i: int in 22:
		b.box(Vector3(-40 + i * 4.0, -0.148, 3.5), Vector3(2.0, 0.005, 0.1), white, "", 0.0, false)
		b.box(Vector3(-40 + i * 4.0, -0.148, 10.5), Vector3(2.0, 0.005, 0.1), white, "", 0.0, false)
	# slush tracks + snow banks at the curbs + snowy sidewalk edges
	_snow_strip(Vector3(-6, -0.15, 0.4), Vector3(76, 0.28, 0.8))
	_snow_strip(Vector3(-6, -0.15, 13.6), Vector3(76, 0.28, 0.8))
	for z: float in [-2.6, 16.6]:
		_snow_strip(Vector3(-4, 0.0, z), Vector3(80, 0.12, 0.6))
	# manhole steam in the road
	if b.real("manhole_cover", Props.frame(Vector3(-4.0, -0.15, 9.2), 0.3), 40.0) == null:
		b.cyl(Vector3(-4.0, -0.148, 9.2), 0.4, 0.01, "iron_black", "", false, -1.0, 16)
	if b.real("bench_painted", Props.frame(Vector3(-17.0, 0, 15.75), PI), 40.0) != null:
		b.collider(Vector3(-17.0, 0.25, 15.75), Vector3(1.16, 0.5, 0.5), "wood")
		b.box(Vector3(-17.0, 0.47, 15.72), Vector3(1.05, 0.04, 0.32), "snow", "", 0.0, false)
	Props.steam_vent(b, Vector3(-4.0, -0.2, 9.2), fx_parent)
	# street lamps (sodium) north + south side; 3 cast shadows
	var shadow_x: Array[float] = [7.0, 21.0, 35.0]
	for x: float in [-28.0, -14.0, 0.0, 14.0, 28.0]:
		Props.street_lamp(b, Vector3(x, 0, -0.6), Vector3(0, 0, 1), false)
	for x: float in [-21.0, -7.0, 7.0, 21.0, 35.0]:
		Props.street_lamp(b, Vector3(x, 0, 14.6), Vector3(0, 0, -1), x in shadow_x)
	# phone booth, newspaper boxes, hydrant, mailbox, bus-stop bench
	Props.phone_booth(b, Props.frame(Vector3(2.2, 0, -1.4), 0.0))
	Props.news_box(b, Props.frame(Vector3(-2.0, 0, -0.6), PI), Color(0.12, 0.2, 0.45))
	Props.news_box(b, Props.frame(Vector3(-2.6, 0, -0.6), PI), Color(0.55, 0.1, 0.06))
	Props.news_box(b, Props.frame(Vector3(11.4, 0, -0.6), PI), Color(0.6, 0.5, 0.1))
	Props.hydrant(b, Vector3(11.0, 0, -0.5))
	Props.hydrant(b, Vector3(-20.0, 0, 14.6))
	if b.real(Props.STREET % "mailbox", Props.frame(Vector3(24.0, 0, 15.2), PI), 50.0) != null:
		b.collider(Vector3(24.0, 0.65, 15.2), Vector3(0.55, 1.3, 0.55), "metal_thin")
	else:
		b.box(Vector3(24.0, 0.6, 15.2), Vector3(0.6, 1.2, 0.5), b.std(Color(0.08, 0.12, 0.3), 0.5, 0.3), "metal_thin")
	for tp: Array in [[Vector3(-6.4, 0, -0.5), 0.3], [Vector3(18.6, 0, 15.6), 2.0]]:
		if b.real(Props.STREET % "trash_can", Props.frame(tp[0], tp[1]), 40.0) != null:
			b.collider((tp[0] as Vector3) + Vector3(0, 0.47, 0), Vector3(0.55, 0.95, 0.55), "metal_thin")
	# parked sedans (north curb + south curb)
	Props.sedan(b, Props.frame(Vector3(-14.0, -0.15, 1.3), PI * 0.5), "car_maroon")
	Props.sedan(b, Props.frame(Vector3(-25.0, -0.15, 1.3), PI * 0.5), "car_green")
	Props.sedan(b, Props.frame(Vector3(-4.0, -0.15, 1.3), PI * 0.5), "car_cream")
	Props.sedan(b, Props.frame(Vector3(13.0, -0.15, 12.7), -PI * 0.5), "car_blue")
	Props.sedan(b, Props.frame(Vector3(-10.0, -0.15, 12.7), -PI * 0.5), "car_brown")
	Props.sedan(b, Props.frame(Vector3(26.5, -0.15, 1.3), PI * 0.5), "car_green")
	var roof_snow: Array = [] if b.has_asset("car_sedan_a") else [Vector3(-14.0, 0, 1.3), Vector3(-25.0, 0, 1.3), Vector3(-4.0, 0, 1.3), Vector3(13.0, 0, 12.7), Vector3(-10.0, 0, 12.7), Vector3(26.5, 0, 1.3)]
	for p: Vector3 in roof_snow:
		var sx: float = -1.0 if p.z > 7.0 else 1.0
		b.box(p + Vector3(-0.2 * sx, 1.33, 0), Vector3(1.9, 0.06, 1.62), "snow", "", 0.0, false)
		b.box(p + Vector3(-1.85 * sx, 0.79, 0), Vector3(1.4, 0.05, 1.8), "snow", "", 0.0, false)
		b.box(p + Vector3(2.1 * sx, 0.79, 0), Vector3(1.0, 0.05, 1.8), "snow", "", 0.0, false)
	# the bratva G-Wagons parked across the road, doors open
	Props.gwagon(b, Props.frame(Vector3(17.0, -0.15, 5.0), PI * 0.5 + 0.35), ["fl", "rl"], true)
	Props.gwagon(b, Props.frame(Vector3(22.5, -0.15, 9.6), PI * 0.5 - 0.3), ["fl", "fr"], false)
	# the getaway Lincoln, engine running, at the far east end (facing east)
	getaway_lights = Props.sedan(b, Props.frame(Vector3(34.5, -0.15, 11.6), -PI * 0.5), "car_black", true, 5.7)
	_exhaust(Vector3(37.4, 0.25, 12.1))
	# cover around the street: crew faces east (+x), bratva faces west (-x)
	for c: Array in [[Vector3(-4.0, 0, 1.3), 2.8], [Vector3(-14.0, 0, 1.3), 2.8], [Vector3(26.5, 0, 1.3), 2.8], [Vector3(13.0, 0, 12.7), 2.8], [Vector3(-10.0, 0, 12.7), 2.8]]:
		var cp: Vector3 = c[0]
		b.cover(cp + Vector3(-c[1] - 0.4, 0, 0), Vector3(1, 0, 0), "low", 1, "street")
		b.cover(cp + Vector3(c[1] + 0.4, 0, 0), Vector3(-1, 0, 0), "low", -1, "street")
	# G-Wagon covers, both faces
	b.cover(Vector3(15.2, 0, 4.0), Vector3(1, 0, 0), "low", 1, "street")
	b.cover(Vector3(18.8, 0, 6.0), Vector3(-1, 0, 0), "low", -1, "street")
	b.cover(Vector3(14.8, 0, 6.4), Vector3(1, 0, 0), "high", -1, "street")
	b.cover(Vector3(19.4, 0, 3.6), Vector3(-1, 0, 0), "high", 1, "street")
	b.cover(Vector3(20.6, 0, 9.0), Vector3(1, 0, 0), "low", 1, "street")
	b.cover(Vector3(24.4, 0, 10.2), Vector3(-1, 0, 0), "low", -1, "street")
	b.cover(Vector3(21.4, 0, 11.4), Vector3(1, 0, 0), "high", -1, "street")
	b.cover(Vector3(23.8, 0, 7.8), Vector3(-1, 0, 0), "high", 1, "street")
	b.cover(Vector3(2.2, 0, -0.5), Vector3(1, 0, 0), "high", 1, "street")
	b.cover(Vector3(10.6, 0, -1.2), Vector3(1, 0, 0), "low", 1, "street")
	b.cover(Vector3(32.0, 0, 11.6), Vector3(-1, 0, 0), "low", 0, "street")
	b.cover(Vector3(9.6, 0, -2.4), Vector3(1, 0, 0), "high", 1, "street")
	b.cover(Vector3(3.6, 0, -2.4), Vector3(1, 0, 0), "high", -1, "street")


func _exhaust(pos: Vector3) -> void:
	var p := GPUParticles3D.new()
	p.position = pos
	p.amount = 40
	p.lifetime = 3.0
	p.visibility_aabb = AABB(Vector3(-4, -1, -4), Vector3(8, 6, 8))
	var pm := ParticleProcessMaterial.new()
	pm.direction = Vector3(1, 0.3, 0)
	pm.spread = 15.0
	pm.initial_velocity_min = 0.5
	pm.initial_velocity_max = 1.0
	pm.gravity = Vector3(0, 0.35, 0)
	pm.damping_min = 0.3
	pm.damping_max = 0.6
	pm.scale_min = 0.4
	pm.scale_max = 0.8
	var sc := Curve.new()
	sc.add_point(Vector2(0, 0.3))
	sc.add_point(Vector2(1, 2.2))
	var sct := CurveTexture.new()
	sct.curve = sc
	pm.scale_curve = sct
	var ac := Gradient.new()
	ac.colors = PackedColorArray([Color(1, 1, 1, 0), Color(1, 1, 1, 0.8), Color(1, 1, 1, 0)])
	ac.offsets = PackedFloat32Array([0.0, 0.15, 1.0])
	var act := GradientTexture1D.new()
	act.gradient = ac
	pm.color_ramp = act
	p.process_material = pm
	var q := QuadMesh.new()
	q.size = Vector2(0.8, 0.8)
	q.material = b.mat("steam")
	p.draw_pass_1 = q
	p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	fx_parent.add_child(p)


# ---------------------------------------------------------------- neighbouring buildings + signs

## v2 street (playtest: "real assets everywhere"): photo-textured Chicago + brownstone/tenement pieces
## (assets/real/buildings, Sketchfab CC-BY, facade +Z, origin = front-left corner at street level). Only
## pre-war pieces, never modern towers. The old block boxes stay as invisible colliders + occluders, so
## movement, cover and nav are unchanged. [id, origin, yaw]: yaw 0 = facade on +z (north side of the street),
## PI = facade on -z (south side), -PI/2 = facade on -x (east end).
const STREET_BUILDINGS := [
	["bld_chi_italianate_b", Vector3(-50.47, 0, -3), 0.0], ["bld_brown_flatfacade_4", Vector3(-28.35, 0, -3), 0.0],
	["bld_chi_corner_hotel", Vector3(9.4, 0, -3), 0.0], ["bld_brown_flatfacade_7", Vector3(28.85, 0, -3), 0.0],
	["bld_brown_commercial_1", Vector3(48.0, 0, 17), PI], ["bld_chi_italianate_a", Vector3(26.27, 0, 17), PI],
	["bld_brown_flatfacade_9", Vector3(3.84, 0, 17), PI], ["bld_brown_classiccomplex_2", Vector3(-26.16, 0, 17), PI],
	["bld_brown_flatfacade_6", Vector3(46.0, 0, -7), -PI * 0.5],
]


func _neighbors() -> void:
	var real_street: bool = b.has_real("bld_chi_corner_hotel")
	if real_street:
		for e: Array in STREET_BUILDINGS:
			b.real(e[0], Props.frame(e[1], e[2]), 0.0)
		_block_shell(Vector3(-44, 0, -23), Vector3(-18 - EXT_T, 0, -3), 10.0)
		_block_shell(Vector3(9.4, 0, -28), Vector3(46, 0, -3), 9.0)
		_block_shell(Vector3(-44, 0, 17), Vector3(46, 0, 30), 11.0)
		_block_shell(Vector3(46, 0, -7), Vector3(52, 0, 21), 12.0)
	else:
		_block(Vector3(-44, 0, -23), Vector3(-18 - EXT_T, 0, -3), 10.0, "brick_yellow", "z")
		_block(Vector3(9.4, 0, -28), Vector3(46, 0, -3), 9.0, "brick", "z")
		_block(Vector3(-44, 0, 17), Vector3(46, 0, 30), 11.0, "brick_dark", "-z")
		b.box(Vector3(49, 6, 7), Vector3(6, 12, 28), "brick_dark", "brick")
		for z: float in [-1.0, 7.0, 15.0]:
			_upper_window(Vector3(45.98, 4.0, z), false, rng.randf() < 0.6)
			_upper_window(Vector3(45.98, 7.5, z + 2.0), false, rng.randf() < 0.4)
	# shop signs (the real facades bring their own shop windows; the primitive windows only without them)
	_storefront(Vector3(-27.0, 0, -3), 8.0, "PAWN", Color(1.0, 0.75, 0.15), "LOANS  -  GOLD  -  GUNS", true, real_street)
	_storefront(Vector3(15.5, 0, -3), 7.0, "LIQUORS", Color(0.3, 1.0, 0.55), "BEER  WINE  SPIRITS", true, real_street)
	_storefront(Vector3(27.0, 0, -3), 7.0, "TAILOR", Color(0.9, 0.9, 1.0), "", false, real_street)
	_storefront(Vector3(38.0, 0, -3), 6.0, "", Color(1, 1, 1), "", false, real_street)
	_storefront_south(Vector3(-26.0, 0, 17), 9.0, "DINER", Color(0.2, 0.85, 1.0), true, real_street)
	_storefront_south(Vector3(-10.0, 0, 17), 8.0, "CHECKS CASHED", Color(1.0, 0.25, 0.2), true, real_street)
	_storefront_south(Vector3(8.0, 0, 17), 8.0, "", Color(1, 1, 1), false, real_street)
	_storefront_south(Vector3(24.0, 0, 17), 9.0, "HOTEL", Color(1.0, 0.3, 0.6), true, real_street)
	_el_track(-36.0)
	# the restaurant facade dressing: sign, awning, lit door transom
	b.box(Vector3(-9.0, 3.85, -2.55), Vector3(7.5, 1.0, 0.25), "black", "")
	b.label("SORRENTO", Vector3(-9.0, 3.85, -2.41), 0.0, 0.009, Color(1.0, 0.1, 0.06), 2.2, 112)
	b.label("TRATTORIA  ·  CUCINA ITALIANA", Vector3(-9.0, 3.3, -2.41), 0.0, 0.004, Color(1.0, 0.75, 0.4), 2.5, 64)
	b.omni(Vector3(-9.0, 3.6, -1.2), Color(1.0, 0.15, 0.1), 2.5, 9.0, false, 2.0)
	var awning: Material = b.std(Color(0.12, 0.25, 0.12), 0.85)
	for span: Array in [[-17.2, -10.8], [-7.2, -0.8]]:
		var a: Node3D = b.box(Vector3((span[0] + span[1]) * 0.5, 3.1, -2.3), Vector3(span[1] - span[0] + 0.2, 0.06, 1.5), awning, "", 0.0, true)
		a.rotation.x = 0.25
		b.box(Vector3((span[0] + span[1]) * 0.5, 3.33, -2.65), Vector3(span[1] - span[0] + 0.1, 0.04, 0.8), "snow", "", 0.0, false).rotation.x = 0.25
	b.box(Vector3(-9.0, 2.7, -2.78), Vector3(1.6, 0.3, 0.02), "window_warm", "", 0.0, false)


## Invisible collider + occluder of a block whose visuals come from real building models.
func _block_shell(a: Vector3, c: Vector3, h: float) -> void:
	var center := Vector3((a.x + c.x) * 0.5, h * 0.5, (a.z + c.z) * 0.5)
	var size := Vector3(abs(c.x - a.x), h, abs(c.z - a.z))
	var body: StaticBody3D = b.collider(center, size, "brick")
	var occ := OccluderInstance3D.new()
	var bo := BoxOccluder3D.new()
	bo.size = size * 0.96
	occ.occluder = bo
	body.add_child(occ)


func _block(a: Vector3, c: Vector3, h: float, m: String, face: String) -> void:
	var center := Vector3((a.x + c.x) * 0.5, h * 0.5, (a.z + c.z) * 0.5)
	var size := Vector3(abs(c.x - a.x), h, abs(c.z - a.z))
	b.box(center, size, m, "brick")
	b.box(center + Vector3(0, h * 0.5 + 0.3, 0), size + Vector3(0.2, 0.6, 0.2), "facade_stone", "", 0.0, true)
	# rows of upper windows on the street face
	var zf: float = c.z + 0.01 if face == "z" else a.z - 0.01
	var x: float = a.x + 1.5
	while x < c.x - 1.0:
		for y: float in [5.0, 8.0]:
			if y + 1.2 < h:
				_upper_window(Vector3(x, y, zf), true, rng.randf() < 0.35)
		x += 2.8


func _storefront(c: Vector3, w: float, sign: String, col: Color, sub: String, lit: bool, sign_only: bool = false) -> void:
	var z: float = c.z + 0.02
	if sign_only:
		_sign_board(Vector3(c.x, 3.9, z + 0.35), 0.0, w, sign, col, lit)
		if lit:   # v2 art: warm spill from the shop window onto the snow (the street was too dark)
			b.omni(Vector3(c.x, 1.5, z + 1.4), Color(1.0, 0.72, 0.42), 1.3, 6.5, false, 0.6)
		return
	b.box(Vector3(c.x, 1.6, z), Vector3(w - 1.0, 2.6, 0.05), "shop_warm" if lit else "window_dark", "", 0.0, false)
	b.box(Vector3(c.x, 1.6, z + 0.05), Vector3(w - 1.0, 2.6, 0.04), "glass", "", 0.0, false)
	b.box(Vector3(c.x, 0.15, z + 0.1), Vector3(w - 0.8, 0.3, 0.2), "facade_stone", "", 0.0, false)
	b.box(Vector3(c.x, 3.05, z + 0.1), Vector3(w - 0.6, 0.3, 0.25), "frame_dark", "", 0.0, true)
	for i: int in 4:
		b.box(Vector3(c.x - (w - 1.0) * 0.5 + (w - 1.0) * float(i) / 3.0, 1.6, z + 0.08), Vector3(0.08, 2.6, 0.08), "frame_dark", "", 0.0, false)
	if lit:
		b.omni(Vector3(c.x, 1.8, z + 1.0), Color(1.0, 0.7, 0.4), 0.8, 5.0, false, 0.6)
	if sign != "":
		b.box(Vector3(c.x, 3.9, z + 0.15), Vector3(min(w - 0.5, float(sign.length()) * 0.9 + 0.8), 0.9, 0.2), "black", "", 0.0, false)
		b.label(sign, Vector3(c.x, 3.9, z + 0.27), 0.0, 0.008, col, 2.0 if lit else 0.5, 112)
		if sub != "":
			b.label(sub, Vector3(c.x, 2.4, z + 0.12), 0.0, 0.003, col, 2.0, 64)
		if lit:
			b.omni(Vector3(c.x, 3.9, z + 1.2), col, 1.6, 7.0, false, 1.5)


## Hanging sign board in front of a real facade (sticks out from the shop line, lit from the front).
func _sign_board(p: Vector3, yaw: float, w: float, sign: String, col: Color, lit: bool) -> void:
	if sign == "":
		return
	var out := Basis(Vector3.UP, yaw) * Vector3(0, 0, 1)
	b.box(p, Vector3(min(w - 0.5, float(sign.length()) * 0.75 + 0.8), 0.8, 0.12), "frame_dark", "", yaw, false)
	b.label(sign, p + out * 0.07, yaw, 0.0065, col, 2.0 if lit else 0.5, 112)
	if lit:
		b.omni(p + out * 1.2, col, 1.4, 7.0, false, 1.5)


func _storefront_south(c: Vector3, w: float, sign: String, col: Color, lit: bool, sign_only: bool = false) -> void:
	var z: float = c.z - 0.02
	if sign_only and sign != "HOTEL":
		_sign_board(Vector3(c.x, 3.9, z - 0.35), PI, w, sign, col, lit)
		if lit:
			b.omni(Vector3(c.x, 1.5, z - 1.4), Color(0.75, 0.85, 1.0) if sign == "DINER" else Color(1.0, 0.72, 0.42), 1.3, 6.5, false, 0.6)
		return
	if not sign_only:
		b.box(Vector3(c.x, 1.6, z), Vector3(w - 1.0, 2.6, 0.05), ("shop_cold" if sign == "DINER" else "shop_warm") if lit else "window_dark", "", 0.0, false)
		b.box(Vector3(c.x, 1.6, z - 0.05), Vector3(w - 1.0, 2.6, 0.04), "glass", "", 0.0, false)
		b.box(Vector3(c.x, 3.05, z - 0.1), Vector3(w - 0.6, 0.3, 0.25), "frame_dark", "", 0.0, true)
	if sign != "":
		if sign == "HOTEL":
			# vertical blade sign
			b.box(Vector3(c.x + w * 0.5, 6.0, z - 0.7), Vector3(0.25, 4.6, 1.0), "black", "", 0.0, true)
			for i: int in sign.length():
				b.label(sign[i], Vector3(c.x + w * 0.5 - 0.14, 7.8 - float(i) * 0.9, z - 0.7), -PI * 0.5, 0.008, col, 2.0, 112)
				b.label(sign[i], Vector3(c.x + w * 0.5 + 0.14, 7.8 - float(i) * 0.9, z - 0.7), PI * 0.5, 0.008, col, 2.0, 112)
			b.omni(Vector3(c.x + w * 0.5, 6.0, z - 1.6), col, 2.0, 8.0, false, 1.5)
		else:
			b.box(Vector3(c.x, 3.9, z - 0.15), Vector3(min(w - 0.5, float(sign.length()) * 0.7 + 0.8), 0.9, 0.2), "black", "", 0.0, false)
			b.label(sign, Vector3(c.x, 3.9, z - 0.27), PI, 0.0065, col, 2.0, 112)
			b.omni(Vector3(c.x, 3.9, z - 1.2), col, 1.4, 7.0, false, 1.5)
	if lit and not sign_only:
		b.omni(Vector3(c.x, 1.8, z - 1.0), Color(1.0, 0.7, 0.4), 0.8, 5.0, false, 0.6)


func _el_track(x: float) -> void:
	# Chicago "L": riveted steel columns + a girder deck across the street at y 6.5
	for z: float in [-2.2, 16.2]:
		for dx: float in [-1.6, 1.6]:
			b.box(Vector3(x + dx, 3.25, z), Vector3(0.45, 6.5, 0.45), "iron_rust", "metal_thick")
	b.box(Vector3(x, 6.8, 7.0), Vector3(4.6, 0.7, 24.0), "iron_rust", "")
	for dx: float in [-2.0, 2.0]:
		b.box(Vector3(x + dx, 7.6, 7.0), Vector3(0.2, 1.0, 24.0), "iron_rust", "")
	for i: int in 12:
		b.box(Vector3(x, 7.2, -4.0 + float(i) * 2.0), Vector3(4.4, 0.12, 0.2), "wood_dark", "")
	b.box(Vector3(x, 7.35, 7.0), Vector3(4.0, 0.06, 24.0), "snow", "", 0.0, false)
