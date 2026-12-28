extends RefCounted
## Prop builders. Every function takes the Builder `b` and a frame (origin + yaw).
## Local convention: -z is "forward" (front of a car, front of a counter).

const SwarmCars := preload("res://scripts/level/swarm_cars.gd")


static func frame(pos: Vector3, yaw: float) -> Transform3D:
	return Transform3D(Basis(Vector3.UP, yaw), pos)


## v2 (playtest: "one unified realistic style"): restaurant-props pack (real PBR textures, +Z front) and real
## models replace the primitive visuals; every builder keeps its own primitive colliders + surface tags.
const REST := "res://swarm/restaurant/prop_rest_%s.gltf"


const Lathe := preload("res://scripts/level/lathe_mesh.gd")
const STREET := "res://assets/v2kit/street/prop_street_%s.glb"

## Turned tableware profiles [Vector2(radius, y)], top centre -> out -> down -> back to the axis (metres).
const TURNED := {
	"plate": [Vector2(0, 0.008), Vector2(0.07, 0.008), Vector2(0.086, 0.011), Vector2(0.112, 0.016), Vector2(0.128, 0.019),
		Vector2(0.131, 0.016), Vector2(0.124, 0.012), Vector2(0.09, 0.005), Vector2(0.068, 0.001), Vector2(0, 0.0)],
	"tumbler": [Vector2(0, 0.012), Vector2(0.029, 0.013), Vector2(0.031, 0.088), Vector2(0.034, 0.091), Vector2(0.036, 0.088),
		Vector2(0.034, 0.006), Vector2(0.03, 0.0), Vector2(0, 0.0)],
	"wine_glass": [Vector2(0, 0.112), Vector2(0.022, 0.116), Vector2(0.035, 0.138), Vector2(0.037, 0.174), Vector2(0.039, 0.176),
		Vector2(0.04, 0.17), Vector2(0.039, 0.138), Vector2(0.027, 0.111), Vector2(0.006, 0.1), Vector2(0.004, 0.03),
		Vector2(0.012, 0.012), Vector2(0.034, 0.004), Vector2(0.036, 0.0), Vector2(0, 0.0)],
	"bottle": [Vector2(0, 0.3), Vector2(0.0165, 0.3), Vector2(0.0165, 0.285), Vector2(0.0135, 0.278), Vector2(0.0135, 0.215),
		Vector2(0.02, 0.198), Vector2(0.031, 0.178), Vector2(0.0368, 0.155), Vector2(0.037, 0.02), Vector2(0.035, 0.004),
		Vector2(0.03, 0.0), Vector2(0.012, 0.01), Vector2(0, 0.012)],
	"candlestick": [Vector2(0, 0.092), Vector2(0.015, 0.092), Vector2(0.017, 0.1), Vector2(0.026, 0.103), Vector2(0.025, 0.094),
		Vector2(0.012, 0.082), Vector2(0.008, 0.055), Vector2(0.013, 0.042), Vector2(0.008, 0.028), Vector2(0.03, 0.013),
		Vector2(0.043, 0.005), Vector2(0.043, 0.0), Vector2(0, 0.0)],
	"candle": [Vector2(0, 0.14), Vector2(0.009, 0.141), Vector2(0.012, 0.136), Vector2(0.012, 0.0), Vector2(0, 0.0)],
	"ashtray": [Vector2(0, 0.012), Vector2(0.048, 0.014), Vector2(0.056, 0.028), Vector2(0.07, 0.03), Vector2(0.073, 0.022),
		Vector2(0.069, 0.002), Vector2(0.06, 0.0), Vector2(0, 0.0)],
	"wine_fill": [Vector2(0, 0.045), Vector2(0.03, 0.045), Vector2(0.03, 0.0), Vector2(0, 0.0)],
}


## A turned piece (TURNED key) standing at `base`; `sy` stretches it vertically (bottle heights).
static func turned(b: RefCounted, kind: String, base: Vector3, m: Variant, sy: float = 1.0, yaw: float = 0.0, vis_end: float = 20.0) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = Lathe.make(kind, PackedVector2Array(TURNED[kind]), 12 if kind == "candle" else 20)
	mi.material_override = b.call("mat_or", m)
	mi.transform = Transform3D(Basis(Vector3.UP, yaw).scaled(Vector3(1, sy, 1)), base)
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	if vis_end > 0.0:
		mi.visibility_range_end = vis_end
		mi.visibility_range_end_margin = 2.0
		mi.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF
	(b.get("deco_root") as Node3D).add_child(mi)
	return mi


## Cached plain PBR material on the builder (ceramic, enamel, painted steel ...).
static func pbr(b: RefCounted, key: String, col: Color, rough: float, metal: float = 0.0) -> Material:
	var mats: Dictionary = b.get("_mats")
	if not mats.has("pbr:" + key):
		mats["pbr:" + key] = b.call("std", col, rough, metal)
	return mats["pbr:" + key]


## Real prop by restaurant-pack id or manifest "real" id; xform in the caller's frame. null when missing.
static func rest(b: RefCounted, id: String, xform: Transform3D, yaw_fix: float = 0.0, vis_end: float = 40.0, sx: float = 1.0) -> Node3D:
	var key: String = id if not id.begins_with("rest:") else REST % id.substr(5)
	var n: Node3D = b.call("real", key, xform, vis_end, null, yaw_fix) as Node3D
	if n != null and sx != 1.0:
		n.scale = Vector3(sx, 1.0, 1.0)
	return n


# ---------------------------------------------------------------- dining furniture

static func chair(b: RefCounted, f: Transform3D, with_collision: bool = true) -> void:
	var s: String = "wood" if with_collision else ""
	# bentwood chair: its front (+Z) faces the table = local -z here
	if rest(b, "rest:chair_bentwood", f, PI, 30.0) != null:
		if with_collision:
			b.collider(f * Vector3(0, 0.45, 0), Vector3(0.42, 0.05, 0.42), "wood", f.basis.get_euler().y)
		return
	b.lbox(f, Vector3(0, 0.45, 0), Vector3(0.44, 0.05, 0.44), "wood_dark", s, true, 30.0)
	for x: float in [-0.19, 0.19]:
		for z: float in [-0.19, 0.19]:
			b.lbox(f, Vector3(x, 0.22, z), Vector3(0.04, 0.44, 0.04), "wood_dark", "", false, 25.0)
	b.lbox(f, Vector3(0, 0.75, 0.2), Vector3(0.42, 0.55, 0.04), "wood_dark", "", true, 30.0)
	b.lbox(f, Vector3(0, 0.49, 0), Vector3(0.40, 0.04, 0.40), "leather", "", false, 25.0)


static func table_round(b: RefCounted, f: Transform3D, cloth: String = "cloth_check", chairs: int = 3, rng: RandomNumberGenerator = null) -> void:
	if rest(b, "rest:table_round", f, 0.0, 45.0) != null:
		b.collider(f * Vector3(0, 0.74, 0), Vector3(0.8, 0.04, 0.8), "wood", f.basis.get_euler().y)
	else:
		b.lcyl(f, Vector3(0, 0.74, 0), 0.55, 0.04, cloth, "wood", true, -1.0, 20, 0.0)
		b.lcyl(f, Vector3(0, 0.6, 0), 0.57, 0.26, cloth, "", true, 0.56, 20, 30.0)
		b.lcyl(f, Vector3(0, 0.36, 0), 0.05, 0.7, "iron_black", "", false, -1.0, 8, 25.0)
		b.lcyl(f, Vector3(0, 0.02, 0), 0.25, 0.04, "iron_black", "", false, -1.0, 10, 25.0)
	for i: int in chairs:
		var a: float = TAU * float(i) / float(chairs) + 0.4
		var cf := Transform3D(Basis(Vector3.UP, a + PI), f * Vector3(sin(a) * 0.85, 0, cos(a) * 0.85))
		chair(b, cf)
	table_setting(b, f * Vector3(0, 0.76, 0), rng, 0.3)


static func table_square(b: RefCounted, f: Transform3D, cloth: String = "cloth_check", rng: RandomNumberGenerator = null) -> void:
	if rest(b, "rest:table_square", f, 0.0, 45.0) != null:
		b.collider(f * Vector3(0, 0.75, 0), Vector3(0.9, 0.04, 0.9), "wood", f.basis.get_euler().y)
	else:
		b.lbox(f, Vector3(0, 0.74, 0), Vector3(0.9, 0.04, 0.9), cloth, "wood")
		b.lbox(f, Vector3(0, 0.6, 0), Vector3(0.94, 0.26, 0.94), cloth, "", true, 30.0)
		b.lbox(f, Vector3(0, 0.33, 0), Vector3(0.08, 0.66, 0.08), "wood_dark", "", false, 25.0)
	for i: int in 2:
		var side: float = -1.0 if i == 0 else 1.0
		var cf := Transform3D(Basis(Vector3.UP, f.basis.get_euler().y + (0.0 if side > 0 else PI)), f * Vector3(0, 0, side * 0.7))
		chair(b, cf)
	table_setting(b, f * Vector3(0, 0.76, 0), rng, 0.25)


## Glasses, a candle in a wine flask, plates, maybe a bottle.
static func table_setting(b: RefCounted, top: Vector3, rng: RandomNumberGenerator, spread: float) -> void:
	var r := rng if rng else RandomNumberGenerator.new()
	# chianti flask candle (real prop; primitive fallback)
	if rest(b, "rest:chianti_candle", Transform3D(Basis(Vector3.UP, r.randf() * TAU), top), 0.0, 20.0) == null:
		b.sphere(top + Vector3(0, 0.07, 0), 0.07, "bottle_green", Vector3(1, 1, 1))
		b.cyl(top + Vector3(0, 0.17, 0), 0.015, 0.1, "bottle_green", "", false, -1.0, 6, 20.0)
		b.cyl(top + Vector3(0, 0.25, 0), 0.012, 0.07, "wax", "", false, -1.0, 6, 20.0)
		b.sphere(top + Vector3(0, 0.3, 0), 0.008, "candle_flame", Vector3(1, 2, 1))
	for i: int in 2:
		var a: float = r.randf() * TAU
		var p: Vector3 = top + Vector3(cos(a), 0, sin(a)) * spread
		turned(b, "plate", p, pbr(b, "china", Color(0.8, 0.78, 0.72), 0.16), 0.92)
		turned(b, "wine_glass", p + Vector3(0.12, 0.0, 0.05), "glass")


static func long_table(b: RefCounted, f: Transform3D, length: float, rng: RandomNumberGenerator) -> void:
	if b.call("has_real", REST % "meeting_table"):
		# three dark double-pedestal tables pushed end to end (top 6 cm wood: bullets pass), raised 3 cm to the
		# setting height of the primitive table
		var n: int = maxi(1, roundi(length / 2.4))
		var sx: float = length / (2.4 * float(n))
		for i: int in n:
			var z: float = -length * 0.5 + (float(i) + 0.5) * 2.4 * sx
			rest(b, "rest:meeting_table", f * Transform3D(Basis.IDENTITY, Vector3(0, 0.03, z)), PI * 0.5, 40.0, sx)
		b.collider(f * Vector3(0, 0.76, 0), Vector3(1.1, 0.05, length), "wood", f.basis.get_euler().y)
	else:
		b.lbox(f, Vector3(0, 0.76, 0), Vector3(1.2, 0.05, length), "cloth_white", "wood")
		b.lbox(f, Vector3(0, 0.62, 0), Vector3(1.24, 0.26, length + 0.04), "cloth_white", "", true)
		for z: float in [-length * 0.5 + 0.2, length * 0.5 - 0.2]:
			for x: float in [-0.5, 0.5]:
				b.lbox(f, Vector3(x, 0.37, z), Vector3(0.09, 0.74, 0.09), "wood_dark", "", false)
	# runner + the sit-down set
	b.lbox(f, Vector3(0, 0.79, 0), Vector3(0.35, 0.005, length - 0.6), "plaster_red", "", false)
	var n_seats: int = int(length / 0.85)
	for i: int in n_seats:
		var z: float = -length * 0.5 + 0.6 + float(i) * (length - 1.2) / float(max(n_seats - 1, 1))
		for side: float in [-1.0, 1.0]:
			var p: Vector3 = f * Vector3(side * 0.38, 0.79, z)
			turned(b, "plate", p, pbr(b, "china", Color(0.8, 0.78, 0.72), 0.16))
			var gp: Vector3 = f * Vector3(side * 0.22, 0.79, z + 0.12)
			turned(b, "wine_glass", gp, "glass")
			if r_chance(rng, 0.6):
				var wf: MeshInstance3D = turned(b, "wine_fill", gp + Vector3(0, 0.118, 0), "wine")
				wf.scale = Vector3(1.0, 0.6, 1.0)
	# bottles, ashtray, candles, bread
	for i: int in 4:
		var z2: float = -length * 0.35 + float(i) * length * 0.23
		bottle(b, f * Vector3(rng.randf_range(-0.08, 0.08), 0.79, z2), "bottle_green" if i % 2 == 0 else "bottle_amber", 0.3)
		var cz: float = z2 + 0.45
		turned(b, "candlestick", f * Vector3(0, 0.79, cz), "brass")
		turned(b, "candle", f * Vector3(0, 0.885, cz), "wax")
		b.sphere(f * Vector3(0, 1.035, cz), 0.009, "candle_flame", Vector3(1, 2.2, 1))
	turned(b, "ashtray", f * Vector3(0.2, 0.79, length * 0.5 - 0.9), "ashtray")
	b.box(f * Vector3(0.18, 0.825, length * 0.5 - 0.86), Vector3(0.08, 0.012, 0.012), "paper", "", 0.4, false, 10.0)
	b.box(f * Vector3(-0.1, 0.83, -0.3), Vector3(0.25, 0.08, 0.1), "wood_crate", "", 0.2, false, 12.0)


static func r_chance(rng: RandomNumberGenerator, p: float) -> bool:
	return rng.randf() < p


static func bottle(b: RefCounted, base: Vector3, m: String, h: float = 0.3) -> void:
	turned(b, "bottle", base, m, h / 0.3, 0.0, 22.0)


static func booth(b: RefCounted, f: Transform3D, rng: RandomNumberGenerator) -> void:
	# two benches facing each other across a table; bench backs are fabric (shoot-through), benches thin wood
	if b.call("has_real", REST % "booth_red"):
		for side: float in [-1.0, 1.0]:
			rest(b, "rest:booth_red", f * Transform3D(Basis(Vector3.UP, 0.0 if side < 0.0 else PI), Vector3(0, 0, side * 0.8)), 0.0, 45.0)
			b.collider(f * Vector3(0, 0.23, side * 0.85), Vector3(1.55, 0.46, 0.55), "wood", f.basis.get_euler().y)
			b.collider(f * Vector3(0, 0.85, side * 1.07), Vector3(1.55, 0.8, 0.12), "fabric", f.basis.get_euler().y)
		if rest(b, "rest:table_square", f * Transform3D(Basis.IDENTITY, Vector3.ZERO), 0.0, 45.0) != null:
			b.collider(f * Vector3(0, 0.75, 0), Vector3(0.9, 0.04, 0.9), "wood", f.basis.get_euler().y)
		table_setting(b, f * Vector3(0, 0.78, 0), rng, 0.22)
		return
	for side: float in [-1.0, 1.0]:
		b.lbox(f, Vector3(0, 0.23, side * 0.85), Vector3(1.6, 0.46, 0.55), "wood_dark", "wood")
		b.lbox(f, Vector3(0, 0.5, side * 0.85), Vector3(1.55, 0.1, 0.5), "leather", "", true)
		b.lbox(f, Vector3(0, 0.85, side * 1.07), Vector3(1.6, 0.8, 0.18), "leather", "fabric")
		b.lbox(f, Vector3(0, 1.28, side * 1.07), Vector3(1.64, 0.08, 0.22), "wood_dark", "")
	b.lbox(f, Vector3(0, 0.74, 0), Vector3(1.3, 0.05, 0.8), "cloth_check", "wood")
	b.lbox(f, Vector3(0, 0.37, 0), Vector3(0.1, 0.72, 0.1), "iron_black", "", false)
	table_setting(b, f * Vector3(0, 0.77, 0), rng, 0.25)


static func bar_counter(b: RefCounted, f: Transform3D, length: float, rng: RandomNumberGenerator) -> void:
	# counter body: solid wood (playtest: the bar counter STOPS rounds -> wood_thick), polished top, brass foot rail;
	# customer side = local -z
	if b.call("has_real", REST % "bar_counter_2m"):
		var n: int = maxi(1, roundi(length / 2.0))
		var sx: float = length / (2.0 * float(n))
		for i: int in n:
			var x: float = -length * 0.5 + (float(i) + 0.5) * 2.0 * sx
			rest(b, "rest:bar_counter_2m", f * Transform3D(Basis.IDENTITY, Vector3(x, 0, 0)), PI, 45.0, sx)
		b.collider(f * Vector3(0, 0.53, 0), Vector3(length, 1.06, 0.62), "wood_thick", f.basis.get_euler().y)
		for i: int in int(length / 0.62):
			var xs: float = -length * 0.5 + 0.35 + float(i) * 0.62
			if b.fit_model(["prop_bar_stool"], f * Transform3D(Basis.IDENTITY, Vector3(xs, 0, -0.8)), 0.42) == null:
				b.lcyl(f, Vector3(xs, 0.38, -0.8), 0.025, 0.76, "chrome", "", false, -1.0, 6, 25.0)
				b.lcyl(f, Vector3(xs, 0.78, -0.8), 0.19, 0.08, "leather", "", true, -1.0, 12, 30.0)
		for i: int in 5:
			var x2: float = rng.randf_range(-length * 0.45, length * 0.45)
			turned(b, "tumbler", f * Vector3(x2, 1.09, rng.randf_range(-0.2, 0.1)), "glass")
		return
	b.lbox(f, Vector3(0, 0.52, 0), Vector3(length, 1.04, 0.6), "wood_panel", "wood_thick")
	b.lbox(f, Vector3(0, 1.08, -0.05), Vector3(length + 0.1, 0.06, 0.78), "wood_bar", "", true)
	b.lbox(f, Vector3(0, 0.06, -0.34), Vector3(length, 0.12, 0.1), "wood_dark", "", false)
	b.lbox(f, Vector3(0, 0.2, -0.48), Vector3(length, 0.05, 0.05), "brass", "", false)
	for i: int in int(length / 0.62):
		var x: float = -length * 0.5 + 0.35 + float(i) * 0.62
		b.lcyl(f, Vector3(x, 0.38, -0.8), 0.025, 0.76, "chrome", "", false, -1.0, 6, 25.0)
		b.lcyl(f, Vector3(x, 0.78, -0.8), 0.19, 0.08, "leather", "", true, -1.0, 12, 30.0)
	# glasses and a bottle on top
	for i: int in 5:
		var x2: float = rng.randf_range(-length * 0.45, length * 0.45)
		turned(b, "tumbler", f * Vector3(x2, 1.11, rng.randf_range(-0.2, 0.1)), "glass")
	b.lcyl(f, Vector3(-length * 0.3, 1.2, 0.05), 0.12, 0.18, "chrome", "", true, 0.1, 10, 20.0) # ice bucket / tap


static func bar_backwall(b: RefCounted, f: Transform3D, length: float, rng: RandomNumberGenerator) -> void:
	# lower cabinet, mirror, 3 bottle shelves; wall is at local +z
	if b.call("has_real", REST % "back_bar_2m"):
		var n: int = maxi(1, roundi(length / 2.08))
		var sx: float = length / (2.08 * float(n))
		for i: int in n:
			var x: float = -length * 0.5 + (float(i) + 0.5) * 2.08 * sx
			rest(b, "rest:back_bar_2m", f * Transform3D(Basis.IDENTITY, Vector3(x, 0, 0)), PI, 45.0, sx)
		b.collider(f * Vector3(0, 0.5, 0), Vector3(length, 1.0, 0.5), "wood_thick", f.basis.get_euler().y)
		b.lbox(f, Vector3(0, 2.6, 0.2), Vector3(length, 0.12, 0.12), "wood_dark", "", false)
		return
	b.lbox(f, Vector3(0, 0.5, 0), Vector3(length, 1.0, 0.5), "wood_panel", "wood_thick")
	b.lbox(f, Vector3(0, 1.03, 0), Vector3(length, 0.05, 0.55), "wood_bar", "", true)
	b.lbox(f, Vector3(0, 1.85, 0.22), Vector3(length - 0.6, 1.4, 0.02), "mirror", "", false)
	b.lbox(f, Vector3(0, 2.6, 0.12), Vector3(length, 0.12, 0.25), "wood_dark", "", false)
	var mats: Array[String] = ["bottle_green", "bottle_amber", "bottle_clear", "bottle_amber", "wine"]
	for row: int in 3:
		var y: float = 1.25 + float(row) * 0.48
		b.lbox(f, Vector3(0, y, 0.12), Vector3(length - 0.5, 0.03, 0.22), "glass", "", false)
		var n: int = int((length - 0.8) / 0.11)
		for i: int in n:
			if rng.randf() < 0.18:
				continue
			var x: float = -length * 0.5 + 0.4 + float(i) * 0.11
			bottle(b, f * Vector3(x, y + 0.015, 0.12), mats[rng.randi() % mats.size()], rng.randf_range(0.26, 0.34))


# ---------------------------------------------------------------- kitchen

static func steel_counter(b: RefCounted, f: Transform3D, length: float, depth: float = 0.7) -> void:
	if b.call("has_real", REST % "prep_table"):
		var n: int = maxi(1, roundi(length / 1.8))
		var sx: float = length / (1.8 * float(n))
		for i: int in n:
			var x: float = -length * 0.5 + (float(i) + 0.5) * 1.8 * sx
			var t: Node3D = rest(b, "rest:prep_table", f * Transform3D(Basis.IDENTITY, Vector3(x, 0, 0)), PI, 40.0, sx)
			if t:
				t.scale = Vector3(sx, 1.0, depth / 0.76)
		b.collider(f * Vector3(0, 0.45, 0), Vector3(length, 0.9, depth), "metal_thin", f.basis.get_euler().y)
		return
	b.lbox(f, Vector3(0, 0.45, 0), Vector3(length, 0.9, depth), "steel", "metal_thin")
	b.lbox(f, Vector3(0, 0.915, 0), Vector3(length + 0.04, 0.03, depth + 0.04), "steel", "", true)
	b.lbox(f, Vector3(0, 0.25, -depth * 0.5 - 0.005), Vector3(length - 0.1, 0.02, 0.01), "steel_dark", "", false)


static func stove(b: RefCounted, f: Transform3D) -> void:
	# commercial gas range (cast iron + steel): STOPS rounds (metal_thick)
	if rest(b, "rest:gas_range", f, PI, 40.0) != null:
		b.collider(f * Vector3(0, 0.45, 0), Vector3(0.95, 0.9, 0.85), "metal_thick", f.basis.get_euler().y)
		return
	b.lbox(f, Vector3(0, 0.45, 0), Vector3(1.2, 0.9, 0.8), "iron_black", "metal_thick")
	b.lbox(f, Vector3(0, 0.92, 0), Vector3(1.22, 0.04, 0.82), "steel_dark", "", true)
	for x: float in [-0.3, 0.3]:
		for z: float in [-0.2, 0.2]:
			b.lcyl(f, Vector3(x, 0.95, z), 0.12, 0.02, "iron_black", "", false, -1.0, 10, 15.0)
	b.lbox(f, Vector3(0, 0.55, -0.41), Vector3(0.9, 0.45, 0.02), "steel", "", false)
	b.lbox(f, Vector3(0, 0.83, -0.42), Vector3(1.1, 0.08, 0.03), "steel_dark", "", false)
	# a pot
	b.lcyl(f, Vector3(-0.3, 1.06, -0.2), 0.15, 0.2, "steel", "", true, -1.0, 12, 18.0)


static func fridge(b: RefCounted, f: Transform3D) -> void:
	# two-door stainless reach-in (True / Traulsen style): bevelled cabinet, proud doors with dark gaskets,
	# full-height bar handles on stand-offs, louvred top grille, black kick plate, adjustable feet
	b.collider(f * Vector3(0, 1.0, 0), Vector3(1.0, 2.0, 0.8), "metal_thin", f.basis.get_euler().y)
	b.lbox(f, Vector3(0, 1.06, 0.02), Vector3(1.0, 1.92, 0.76), "steel", "", true)
	b.lbox(f, Vector3(0, 1.06, -0.358), Vector3(0.97, 1.52, 0.012), "rubber", "", false)
	for side: float in [-1.0, 1.0]:
		var x: float = side * 0.243
		b.lbox(f, Vector3(x, 1.06, -0.378), Vector3(0.476, 1.5, 0.04), "steel", "", false)
		for y: float in [0.5, 1.62]:
			b.lbox(f, Vector3(side * 0.47, y, -0.37), Vector3(0.03, 0.09, 0.03), "chrome", "", false)  # hinges
		var hx: float = side * 0.045
		b.lcyl(f, Vector3(hx, 1.25, -0.432), 0.011, 0.62, "chrome", "", false, -1.0, 10, 20.0)
		for y2: float in [0.95, 1.55]:
			b.lbox(f, Vector3(hx, y2, -0.41), Vector3(0.018, 0.018, 0.05), "chrome", "", false, 20.0)
	b.lbox(f, Vector3(0, 1.91, -0.37), Vector3(0.96, 0.2, 0.02), "steel_dark", "", false)
	for i: int in 6:
		b.lbox(f, Vector3(0, 1.835 + float(i) * 0.03, -0.385), Vector3(0.9, 0.008, 0.025), "steel", "", false, 15.0)
	b.lbox(f, Vector3(0, 0.2, -0.37), Vector3(0.97, 0.1, 0.02), "black", "", false)
	b.lbox(f, Vector3(0.32, 1.86, -0.396), Vector3(0.12, 0.05, 0.006), pbr(b, "thermo", Color(0.75, 0.72, 0.62), 0.4), "", false, 10.0)
	for x2: float in [-0.44, 0.44]:
		for z2: float in [-0.3, 0.34]:
			b.lcyl(f, Vector3(x2, 0.075, z2), 0.022, 0.15, "steel_dark", "", false, -1.0, 8, 20.0)


static func hood(b: RefCounted, f: Transform3D, length: float) -> void:
	# commercial canopy hood: flat top on the wall, sloped stainless front, rolled drip lip, dark baffle
	# filters under the slope, square duct to the ceiling
	var hl: float = length * 0.5
	b.lbox(f, Vector3(0, 2.86, 0.2), Vector3(length, 0.05, 0.62), "steel", "", true)
	b.lbox(f, Vector3(0, 2.55, 0.49), Vector3(length, 0.66, 0.03), "steel", "", false)
	var slope: Node3D = b.lbox(f, Vector3(0, 2.6, -0.22), Vector3(length, 0.58, 0.03), "steel", "", true)
	slope.rotation.x = -0.62
	b.lbox(f, Vector3(0, 2.33, -0.39), Vector3(length + 0.02, 0.1, 0.05), "steel", "", true)
	b.lbox(f, Vector3(0, 2.28, -0.36), Vector3(length - 0.04, 0.025, 0.1), "steel_dark", "", false)
	for side: float in [-1.0, 1.0]:
		b.lbox(f, Vector3(side * (hl - 0.015), 2.58, 0.05), Vector3(0.03, 0.6, 0.9), "steel", "", true)
	var n: int = maxi(2, int(length / 0.5))
	for i: int in n:
		var x: float = -hl + 0.25 + float(i) * (length - 0.5) / float(n - 1)
		var flt: Node3D = b.lbox(f, Vector3(x, 2.55, 0.08), Vector3(0.46, 0.4, 0.02), "steel_dark", "", false, 20.0)
		flt.rotation.x = 0.55
		for k: int in 4:
			var bar: Node3D = b.lbox(f, Vector3(x - 0.15 + float(k) * 0.1, 2.55, 0.065), Vector3(0.012, 0.4, 0.025), "steel", "", false, 15.0)
			bar.rotation.x = 0.55
	b.lbox(f, Vector3(0, 3.1, 0.25), Vector3(0.5, 0.5, 0.45), "steel", "", false)


static func shelf(b: RefCounted, f: Transform3D, length: float, rng: RandomNumberGenerator) -> void:
	if b.call("has_real", "rack_worn_metal"):
		var n: int = maxi(1, int(length / 0.95))
		for i: int in n:
			var x: float = -length * 0.5 + (float(i) + 0.5) * length / float(n)
			rest(b, "rack_worn_metal", f * Transform3D(Basis.IDENTITY, Vector3(x, 0, 0)), 0.0, 30.0)
			for y: float in [0.62, 1.22]:
				if rng.randf() < 0.7:
					rest(b, "crate_plastic", f * Transform3D(Basis(Vector3.UP, rng.randf_range(-0.2, 0.2)), Vector3(x, y, 0)), 0.0, 20.0)
		b.lbox(f, Vector3(0, 1.0, 0), Vector3(length, 2.0, 0.42), "steel", "metal_thin", false, 0.0).visible = false
		return
	for y: float in [0.3, 0.9, 1.5, 2.0]:
		b.lbox(f, Vector3(0, y, 0), Vector3(length, 0.03, 0.45), "steel", "", y < 0.5)
		if y > 0.5:
			var n: int = int(length / 0.3)
			for i: int in n:
				if rng.randf() < 0.3:
					continue
				var x: float = -length * 0.5 + 0.2 + float(i) * 0.3
				if rng.randf() < 0.5:
					b.lcyl(f, Vector3(x, y + 0.12, 0), 0.08, 0.22, "steel" if rng.randf() < 0.5 else "paper", "", false, -1.0, 10, 18.0)
				else:
					b.lbox(f, Vector3(x, y + 0.12, 0), Vector3(0.22, 0.22, 0.3), "wood_crate", "", false, 18.0)
	for x: float in [-length * 0.5, length * 0.5]:
		for z: float in [-0.2, 0.2]:
			b.lbox(f, Vector3(x, 1.05, z), Vector3(0.03, 2.1, 0.03), "steel", "", false)
	b.lbox(f, Vector3(0, 1.0, 0), Vector3(length, 2.0, 0.42), "steel", "metal_thin", false, 0.0).visible = false


# ---------------------------------------------------------------- alley + street

static func dumpster(b: RefCounted, f: Transform3D) -> void:
	b.lbox(f, Vector3(0, 0.65, 0), Vector3(1.9, 1.1, 1.2), "dumpster", "metal_thick")
	b.lbox(f, Vector3(0, 1.24, 0.08), Vector3(1.95, 0.06, 1.25), "dumpster", "", true)
	b.lbox(f, Vector3(0, 1.3, 0.45), Vector3(1.9, 0.12, 0.6), "dumpster", "", false, 0.0).rotation.x = -0.35
	for x: float in [-0.8, 0.8]:
		for z: float in [-0.45, 0.45]:
			b.lcyl(f, Vector3(x, 0.07, z), 0.07, 0.1, "rubber", "", false, -1.0, 8, 20.0)
	b.lbox(f, Vector3(0, 0.8, -0.61), Vector3(1.7, 0.08, 0.02), "iron_rust", "", false)


static func crate(b: RefCounted, f: Transform3D, s: float = 0.8) -> void:
	var m: Node3D = b.fit_model(["prop_crate_a", "prop_crate_b"] if int(f.origin.z) % 2 == 0 else ["prop_crate_b", "prop_crate_a"], f, s)
	if m != null:
		b.collider(f * Vector3(0, s * 0.5, 0), Vector3(s, s, s), "wood", f.basis.get_euler().y)
		return
	b.lbox(f, Vector3(0, s * 0.5, 0), Vector3(s, s, s), "wood_crate", "wood")


static func trash_bags(b: RefCounted, pos: Vector3, rng: RandomNumberGenerator, n: int = 4) -> void:
	for i: int in n:
		var p: Vector3 = pos + Vector3(rng.randf_range(-0.6, 0.6), 0.25, rng.randf_range(-0.5, 0.5))
		if b.fit_model(["prop_trashbag_ph"], frame(p - Vector3(0, 0.25, 0), rng.randf() * TAU), rng.randf_range(0.55, 0.75)) == null:
			b.sphere(p, 0.33, "trashbag", Vector3(1.0, rng.randf_range(0.7, 0.95), rng.randf_range(0.85, 1.15)), true)
	b.collider(pos + Vector3(0, 0.3, 0), Vector3(1.3, 0.6, 1.1), "fabric")


static func street_lamp(b: RefCounted, base: Vector3, arm_dir: Vector3, shadow: bool, energy: float = 9.0) -> void:
	var yaw: float = atan2(arm_dir.x, arm_dir.z)
	var lamp: Node3D = b.call("real", STREET % "lamp", Transform3D(Basis(Vector3.UP, yaw), base), 0.0)
	if lamp != null:
		# cast-iron fluted post with a cobra head (street-kit, CC0 textures); the post is the collider
		b.cyl(base + Vector3(0, 2.0, 0), 0.12, 4.0, "iron_black", "metal_thick", true, 0.1, 8).visible = false
		var ls: Node3D = lamp.find_child("light_sodium", true, false) as Node3D
		var head: Vector3 = ls.global_position if ls != null and ls.is_inside_tree() else base + arm_dir * 2.1 + Vector3(0, 5.2, 0)
		if ls != null and not ls.is_inside_tree():
			head = lamp.transform * (_xform_in(ls, lamp).origin)
		b.spot(head - Vector3(0, 0.1, 0), head + Vector3(0, -5.4, 0) + arm_dir * 0.4, Color(1.0, 0.58, 0.24), energy * 2.1, 15.0, 70.0, shadow, 2.0)
		# warm halo on the wall / snow around the post so every lamp makes a readable pool
		b.omni(head - Vector3(0, 0.6, 0), Color(1.0, 0.6, 0.28), 0.9, 6.5, false, 0.6)
		return
	b.cyl(base + Vector3(0, 0.3, 0), 0.16, 0.6, "iron_black", "metal_thick", true, 0.1, 10)
	b.cyl(base + Vector3(0, 3.5, 0), 0.08, 6.4, "iron_black", "metal_thick", true, 0.06, 8)
	var head2: Vector3 = base + arm_dir * 1.6 + Vector3(0, 6.5, 0)
	b.box(base + arm_dir * 0.8 + Vector3(0, 6.6, 0), Vector3(0.08, 0.08, 1.7), "iron_black", "", yaw, true)
	b.box(head2 + Vector3(0, 0.05, 0), Vector3(0.5, 0.16, 0.8), "iron_black", "", yaw, true)
	b.box(head2 - Vector3(0, 0.05, 0), Vector3(0.38, 0.04, 0.6), "sodium_bulb", "", yaw, false)
	b.spot(head2 - Vector3(0, 0.15, 0), head2 + Vector3(0, -6.5, 0) + arm_dir * 0.6, Color(1.0, 0.56, 0.22), energy * 1.8, 17.0, 64.0, shadow, 2.0)
	b.box(head2 + Vector3(0, 0.15, 0), Vector3(0.5, 0.05, 0.8), "snow", "", yaw, false)


## Transform of `n` relative to `top` (works before the nodes are in the tree).
static func _xform_in(n: Node, top: Node) -> Transform3D:
	var t := Transform3D.IDENTITY
	var c: Node = n
	while c != null and c != top:
		if c is Node3D:
			t = (c as Node3D).transform * t
		c = c.get_parent()
	return t


static func phone_booth(b: RefCounted, f: Transform3D) -> void:
	if b.call("real", STREET % "phone_booth", f, 60.0) != null:
		# aluminium + glass booth (street-kit): glass panes stop nothing, the phone box does
		b.lbox(f, Vector3(0, 1.2, 0), Vector3(0.94, 2.4, 0.94), "glass_dirty", "glass").visible = false
		b.lbox(f, Vector3(0, 1.3, 0.35), Vector3(0.3, 0.5, 0.15), "iron_black", "metal_thick").visible = false
		b.omni(f * Vector3(0, 2.2, 0), Color(0.8, 0.9, 1.0), 0.7, 3.5, false, 0.5)
		return
	b.lbox(f, Vector3(0, 1.1, 0), Vector3(0.95, 2.2, 0.95), "glass_dirty", "glass")
	for x: float in [-0.46, 0.46]:
		for z: float in [-0.46, 0.46]:
			b.lbox(f, Vector3(x, 1.1, z), Vector3(0.06, 2.2, 0.06), "steel", "", true)
	b.lbox(f, Vector3(0, 2.25, 0), Vector3(1.0, 0.1, 1.0), "steel", "", true)
	b.lbox(f, Vector3(0, 2.4, 0), Vector3(0.9, 0.22, 0.9), b.emissive(Color(0.75, 0.85, 1.0), 2.0), "", false)
	b.lbox(f, Vector3(0, 1.3, 0.35), Vector3(0.3, 0.5, 0.15), "iron_black", "metal_thick", true)
	b.lbox(f, Vector3(0, 0.03, 0), Vector3(0.95, 0.06, 0.95), "steel_dark", "", false)


static func news_box(b: RefCounted, f: Transform3D, color: Color) -> void:
	# street-kit vending boxes (fictional papers): yellow "Lakeshore Gazette", blue "Daily Ledger"
	var id: String = "newsbox_gazette" if color.r > color.b else "newsbox_ledger"
	if b.call("real", STREET % id, f, 50.0) != null:
		b.collider(f * Vector3(0, 0.56, 0), Vector3(0.44, 1.12, 0.42), "metal_thin", f.basis.get_euler().y)
		return
	b.lbox(f, Vector3(0, 0.55, 0), Vector3(0.5, 0.75, 0.45), b.std(color, 0.5, 0.3), "metal_thin")
	b.lbox(f, Vector3(0, 0.7, -0.23), Vector3(0.38, 0.3, 0.02), "glass_dirty", "", false)
	b.lbox(f, Vector3(0, 0.08, 0), Vector3(0.06, 0.16, 0.06), "iron_black", "", false)


## Facade window that is not a flat rectangle: recessed pane 12 cm into the wall, stone reveals, painted
## sash frame with a meeting rail and centre mullion; lit ones glow through a half-drawn shade or curtain
## (kind: 0 dark, 1 warm lamp, 2 TV blue, 3 amber curtain). `c` = centre on the wall face, `out` = the
## facade normal (unit x or z), w x h = opening.
static func window_dummy(b: RefCounted, c: Vector3, out: Vector3, w: float, h: float, kind: int, rng: RandomNumberGenerator) -> void:
	var along_x: bool = absf(out.z) > 0.5
	var yaw: float = 0.0 if along_x else PI * 0.5
	var frame: Material = pbr(b, "sash", Color(0.09, 0.075, 0.06), 0.55)
	var reveal: Material = pbr(b, "reveal", Color(0.16, 0.14, 0.12), 0.9)
	var depth: float = 0.12
	var back: Vector3 = c - out * depth
	var pane: Material
	match kind:
		1:
			pane = b.call("emissive", Color(1.0, 0.6, 0.3).lerp(Color(1.0, 0.75, 0.45), rng.randf()), rng.randf_range(0.5, 0.8))
		2:
			pane = b.call("emissive", Color(0.38, 0.48, 0.95), rng.randf_range(0.35, 0.55))
		3:
			pane = b.call("emissive", Color(0.85, 0.42, 0.16), rng.randf_range(0.35, 0.55))
		_:
			pane = pbr(b, "pane_dark", Color(0.02, 0.025, 0.03), 0.06, 0.5)
	b.box(back, Vector3(w, h, 0.02) if along_x else Vector3(0.02, h, w), pane, "", 0.0, false)
	if kind > 0:
		# shade pulled part way down (or a curtain on one side): darker, dimmer glow in front of the pane
		var drop: float = h * rng.randf_range(0.25, 0.6)
		var sh: Material = b.call("emissive", Color(0.55, 0.3, 0.14) if kind != 2 else Color(0.2, 0.22, 0.4), 0.25)
		var sc: Vector3 = back + out * 0.015 + Vector3(0, h * 0.5 - drop * 0.5, 0)
		b.box(sc, Vector3(w, drop, 0.01) if along_x else Vector3(0.01, drop, w), sh, "", 0.0, false)
	for sgn: float in [-1.0, 1.0]:
		var side: Vector3 = (Vector3(1, 0, 0) if along_x else Vector3(0, 0, 1)) * sgn * (w * 0.5 + 0.03)
		b.box(c - out * depth * 0.5 + side, Vector3(0.06, h, depth) if along_x else Vector3(depth, h, 0.06), reveal, "", 0.0, false)
	var f: Vector3 = c - out * (depth - 0.03)
	var hz: Vector3 = Vector3(w, 0.05, 0.05) if along_x else Vector3(0.05, 0.05, w)
	b.box(f + Vector3(0, h * 0.5 - 0.025, 0), hz, frame, "", 0.0, false)
	b.box(f - Vector3(0, h * 0.5 - 0.025, 0), hz, frame, "", 0.0, false)
	b.box(f + Vector3(0, rng.randf_range(-0.02, 0.06) * h, 0), hz, frame, "", 0.0, false)   # meeting rail
	var vt: Vector3 = Vector3(0.04, h, 0.04)
	b.box(f, vt, frame, "", 0.0, false)
	for sgn2: float in [-1.0, 1.0]:
		b.box(f + (Vector3(1, 0, 0) if along_x else Vector3(0, 0, 1)) * sgn2 * (w * 0.5 - 0.025), Vector3(0.05, h, 0.05), frame, "", 0.0, false)


static func hydrant(b: RefCounted, pos: Vector3) -> void:
	if b.fit_model(["prop_hydrant"], frame(pos, 0.0), 0.45) != null:
		b.cyl(pos + Vector3(0, 0.35, 0), 0.13, 0.7, "iron_black", "metal_thick", true, 0.12, 10).visible = false
		return
	var red: Material = b.std(Color(0.45, 0.06, 0.03), 0.5, 0.2)
	b.cyl(pos + Vector3(0, 0.35, 0), 0.13, 0.7, red, "metal_thick", true, 0.12, 10)
	b.sphere(pos + Vector3(0, 0.72, 0), 0.13, red, Vector3(1, 0.7, 1), true)
	b.box(pos + Vector3(0, 0.45, 0), Vector3(0.42, 0.1, 0.1), red, "", 0.0, false)


static func fire_escape(b: RefCounted, f: Transform3D, levels: int) -> void:
	# platform levels against a wall; local +z = wall side
	for i: int in levels:
		var y: float = 3.5 + float(i) * 3.0
		b.lbox(f, Vector3(0, y, 0), Vector3(3.2, 0.06, 1.1), "iron_black", "metal_thin")
		b.lbox(f, Vector3(0, y + 0.5, -0.55), Vector3(3.2, 0.04, 0.04), "iron_black", "", false)
		b.lbox(f, Vector3(0, y + 1.0, -0.55), Vector3(3.2, 0.04, 0.04), "iron_black", "", false)
		for x: float in [-1.6, -0.8, 0.0, 0.8, 1.6]:
			b.lbox(f, Vector3(x, y + 0.5, -0.55), Vector3(0.03, 1.0, 0.03), "iron_black", "", false)
		# diagonal stair (visual) to the next level
		if i < levels - 1:
			var st: Node3D = b.lbox(f, Vector3(0.4, y + 1.5, -0.1), Vector3(2.8, 0.05, 0.6), "iron_black", "", false)
			st.rotation.z = 0.85
	# drop ladder
	b.lbox(f, Vector3(1.4, 2.2, -0.5), Vector3(0.05, 2.5, 0.05), "iron_black", "", false)
	b.lbox(f, Vector3(1.0, 2.2, -0.5), Vector3(0.05, 2.5, 0.05), "iron_black", "", false)
	for k: int in 8:
		b.lbox(f, Vector3(1.2, 1.1 + k * 0.3, -0.5), Vector3(0.4, 0.03, 0.03), "iron_black", "", false)


static func steam_vent(b: RefCounted, pos: Vector3, parent: Node3D) -> GPUParticles3D:
	b.box(pos + Vector3(0, 0.03, 0), Vector3(0.8, 0.06, 0.8), "iron_rust", "", 0.0, false)
	var p := GPUParticles3D.new()
	p.position = pos + Vector3(0, 0.1, 0)
	p.amount = 64
	p.lifetime = 4.5
	p.visibility_aabb = AABB(Vector3(-3, -1, -3), Vector3(6, 8, 6))
	var pm := ParticleProcessMaterial.new()
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	pm.emission_box_extents = Vector3(0.3, 0.05, 0.3)
	pm.direction = Vector3(0, 1, 0)
	pm.spread = 12.0
	pm.initial_velocity_min = 0.6
	pm.initial_velocity_max = 1.1
	pm.gravity = Vector3(0.15, 0.2, 0)
	pm.damping_min = 0.1
	pm.damping_max = 0.3
	pm.scale_min = 0.5
	pm.scale_max = 0.9
	var sc := Curve.new()
	sc.add_point(Vector2(0, 0.3))
	sc.add_point(Vector2(1, 1.8))
	var sct := CurveTexture.new()
	sct.curve = sc
	pm.scale_curve = sct
	var ac := Gradient.new()
	ac.colors = PackedColorArray([Color(1, 1, 1, 0), Color(1, 1, 1, 0.45), Color(1, 1, 1, 0)])
	ac.offsets = PackedFloat32Array([0.0, 0.25, 1.0])
	var act := GradientTexture1D.new()
	act.gradient = ac
	pm.color_ramp = act
	p.process_material = pm
	var q := QuadMesh.new()
	q.size = Vector2(1.0, 1.0)
	q.material = b.mat("steam")
	p.draw_pass_1 = q
	p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(p)
	return p


# ---------------------------------------------------------------- cars

## Old boxy American sedan (Town Car / Caprice). Forward = local -z. Returns headlight spot lights if lit.
static func sedan(b: RefCounted, f: Transform3D, paint: String, lit: bool = false, length: float = 5.4, model_ids: Array = []) -> Array[Light3D]:
	var hl: float = length * 0.5
	var w: float = 1.96
	var cz: float = 0.15
	var pool: Array = ["car_sedan_a", "car_wagon_80s", "car_sedan_b", "car_charger"]
	var pick: int = absi(int(f.origin.x * 7.0 + f.origin.z * 3.0)) % pool.size()
	var ids: Array = model_ids if not model_ids.is_empty() else (["car_lincoln"] if length > 5.55 else [pool[pick]] + pool)
	# v2 real cars (Sketchfab): the Regent for the getaway and the big sedans, the wagon for some parked cars.
	# The swarm/generated and manifest low-poly cars are only fallbacks now.
	var real_id: String = "car_regent" if (lit or length > 5.55 or paint == "car_maroon" or pick % 2 == 0) else "car_wagon"
	var swarm: bool = model_ids.is_empty() and SwarmCars.place_real(b, real_id, f, paint, lit)
	if swarm and not lit:
		_car_snow(b, f, real_id == "car_wagon")
	if not swarm:
		swarm = model_ids.is_empty() and (lit or paint == "car_maroon") and SwarmCars.place(b, "car_sedan_lux", f, paint, lit)
	var mdl: Node3D = null if swarm else b.fit_model(ids, f, length)
	if swarm:
		pass
	elif mdl == null:
		if not SwarmCars.place(b, "car_sedan_lux_black", f, paint, lit):
			_sedan_visual(b, f, paint, lit, length)
	elif lit:
		for x: float in [-0.7, 0.7]:
			b.lbox(f, Vector3(x, 0.68, -hl - 0.02), Vector3(0.3, 0.14, 0.02), "headlight", "", false)
			b.lbox(f, Vector3(x * 1.08, 0.72, hl + 0.02), Vector3(0.2, 0.12, 0.02), "taillight", "", false)
	# colliders: thin door panels (car_body), engine block, trunk, roof, floor, side glass
	b.collider(f * Vector3(-(w * 0.5 - 0.05), 0.82, cz), Vector3(0.1, 1.0, 2.5), "car_body", f.basis.get_euler().y)
	b.collider(f * Vector3(w * 0.5 - 0.05, 0.82, cz), Vector3(0.1, 1.0, 2.5), "car_body", f.basis.get_euler().y)
	b.collider(f * Vector3(0, 0.62, -hl + 0.8), Vector3(w, 0.72, 1.5), "engine", f.basis.get_euler().y)
	b.collider(f * Vector3(0, 0.62, hl - 0.6), Vector3(w, 0.62, 1.1), "car_body", f.basis.get_euler().y)
	b.collider(f * Vector3(0, 0.42, cz), Vector3(w - 0.2, 0.2, 2.5), "car_body", f.basis.get_euler().y)
	b.collider(f * Vector3(0, 1.43, cz), Vector3(w - 0.24, 0.07, 2.2), "car_body", f.basis.get_euler().y)
	for x: float in [-(w * 0.5 - 0.15), w * 0.5 - 0.15]:
		b.collider(f * Vector3(x, 1.17, cz), Vector3(0.05, 0.46, 2.3), "glass", f.basis.get_euler().y)
	b.collider(f * Vector3(0, 1.17, cz - 1.3), Vector3(w - 0.3, 0.46, 0.1), "glass", f.basis.get_euler().y)
	b.collider(f * Vector3(0, 1.17, cz + 1.3), Vector3(w - 0.3, 0.46, 0.1), "glass", f.basis.get_euler().y)
	var out: Array[Light3D] = []
	if lit:
		for x: float in [-0.7, 0.7]:
			var p: Vector3 = f * Vector3(x, 0.68, -hl - 0.1)
			var t: Vector3 = f * Vector3(x * 1.5, -0.6, -hl - 14.0)
			out.append(b.spot(p, t, Color(1.0, 0.9, 0.72), 6.0, 22.0, 32.0, false, 2.0))
		out.append(b.omni(f * Vector3(0, 0.7, hl + 0.4), Color(1.0, 0.05, 0.02), 1.2, 3.5, false, 0.5))
	return out


## Snow lying on a parked car: roof, hood and trunk (squashed lumps in the car's frame).
static func _car_snow(b: RefCounted, f: Transform3D, wagon: bool) -> void:
	var lumps: Array = [[Vector3(0, 1.41, 0.35 if wagon else 0.15), Vector3(1.55, 0.07, 2.6 if wagon else 1.9)],
		[Vector3(0, 0.98, -1.85), Vector3(1.5, 0.05, 1.2)]]
	if not wagon:
		lumps.append([Vector3(0, 0.99, 2.15), Vector3(1.5, 0.05, 0.9)])
	for l: Array in lumps:
		var mi: MeshInstance3D = b.sphere(f * (l[0] as Vector3), 0.5, "snow")
		mi.transform = Transform3D(f.basis * Basis.from_scale(l[1]), f * (l[0] as Vector3))


static func _sedan_visual(b: RefCounted, f: Transform3D, paint: String, lit: bool, length: float) -> void:
	var hl: float = length * 0.5
	var w: float = 1.96
	# lower body
	b.lbox(f, Vector3(0, 0.6, 0), Vector3(w, 0.56, length - 0.1), paint, "", true)
	b.lbox(f, Vector3(0, 0.9, -hl + 0.85), Vector3(w - 0.04, 0.06, 1.65), paint, "", true) # hood
	b.lbox(f, Vector3(0, 0.9, hl - 0.65), Vector3(w - 0.04, 0.06, 1.2), paint, "", true)  # trunk lid
	# greenhouse
	var cz: float = 0.15
	b.lbox(f, Vector3(0, 1.43, cz + 0.05), Vector3(w - 0.24, 0.07, 2.0), paint, "", true) # roof
	b.lbox(f, Vector3(0, 1.17, cz), Vector3(w - 0.3, 0.46, 2.4), "car_glass", "", false)
	for x: float in [-(w * 0.5 - 0.15), (w * 0.5 - 0.15)]:
		for z: float in [cz - 1.18, cz - 0.05, cz + 1.12]:
			b.lbox(f, Vector3(x, 1.17, z), Vector3(0.07, 0.5, 0.09), paint, "", false)
	# windshield + rear window, raked
	var ws: Node3D = b.lbox(f, Vector3(0, 1.18, cz - 1.38), Vector3(w - 0.3, 0.6, 0.05), "car_glass", "", false)
	ws.rotation.x = 0.0
	ws.basis = Basis(Vector3.UP, f.basis.get_euler().y) * Basis(Vector3.RIGHT, -0.75)
	var rw: Node3D = b.lbox(f, Vector3(0, 1.18, cz + 1.38), Vector3(w - 0.3, 0.6, 0.05), "car_glass", "", false)
	rw.basis = Basis(Vector3.UP, f.basis.get_euler().y) * Basis(Vector3.RIGHT, 0.75)
	# chrome
	b.lbox(f, Vector3(0, 0.42, -hl - 0.02), Vector3(w + 0.04, 0.16, 0.14), "chrome", "", false)
	b.lbox(f, Vector3(0, 0.42, hl + 0.02), Vector3(w + 0.04, 0.16, 0.14), "chrome", "", false)
	b.lbox(f, Vector3(0, 0.68, -hl + 0.03), Vector3(0.9, 0.26, 0.04), "chrome", "", false)
	for x: float in [-(w * 0.5 + 0.005), w * 0.5 + 0.005]:
		b.lbox(f, Vector3(x, 0.72, 0), Vector3(0.01, 0.03, length - 0.4), "chrome", "", false)
		b.lbox(f, Vector3(x, 0.85, cz - 0.55), Vector3(0.012, 0.02, 0.14), "chrome", "", false) # handles
		b.lbox(f, Vector3(x, 0.85, cz + 0.55), Vector3(0.012, 0.02, 0.14), "chrome", "", false)
	# lights
	for x: float in [-0.7, 0.7]:
		b.lbox(f, Vector3(x, 0.68, -hl + 0.01), Vector3(0.36, 0.17, 0.04), "headlight" if lit else "headlight_off", "", false)
		b.lbox(f, Vector3(x * 1.08, 0.7, hl - 0.01), Vector3(0.22, 0.2, 0.04), "taillight" if lit else "taillight_off", "", false)
	# wheels
	for x: float in [-(w * 0.5 - 0.12), w * 0.5 - 0.12]:
		for z: float in [-hl + 0.95, hl - 1.05]:
			b.wheel(f, Vector3(x, 0.36, z), 0.36, 0.24)


## Boxy black G-Wagon. Forward = local -z. open_doors: list of "fl","fr","rl","rr".
static func gwagon(b: RefCounted, f: Transform3D, open_doors: Array, lit: bool = false) -> Array[Light3D]:
	var l: float = 4.7
	var hl: float = l * 0.5
	var w: float = 1.86
	var yaw: float = f.basis.get_euler().y
	var paint: String = "car_black"
	# v2: "the trucks" = swarm car_suv_bratva (doors swing on the model); manifest G-models, then primitives, as fallbacks.
	if SwarmCars.place(b, "car_suv_bratva", f, paint, lit, open_doors):
		_gwagon_body(b, f, open_doors, lit, false)
		var lights: Array[Light3D] = []
		if lit:
			for x: float in [-0.68, 0.68]:
				lights.append(b.spot(f * Vector3(x, 0.85, -hl - 0.1), f * Vector3(x * 1.4, -0.5, -hl - 15.0), Color(1.0, 0.92, 0.8), 6.0, 24.0, 30.0, false, 2.0))
		return lights
	var mdl: Node3D = b.fit_model(["car_gwagon_b", "car_gwagon_a"] if open_doors.size() > 1 else ["car_gwagon_a", "car_gwagon_b"], f, l)
	if mdl != null:
		open_doors = []
		if lit:
			for x: float in [-0.68, 0.68]:
				b.lcyl(f, Vector3(x, 0.85, -hl - 0.01), 0.11, 0.05, "headlight", "", false, -1.0, 10)
	else:
		_gwagon_visual(b, f, lit)
	_gwagon_body(b, f, open_doors, lit)
	var out: Array[Light3D] = []
	if lit:
		for x: float in [-0.68, 0.68]:
			out.append(b.spot(f * Vector3(x, 0.85, -hl - 0.1), f * Vector3(x * 1.4, -0.5, -hl - 15.0), Color(1.0, 0.92, 0.8), 6.0, 24.0, 30.0, false, 2.0))
	return out


static func _gwagon_visual(b: RefCounted, f: Transform3D, lit: bool) -> void:
	var l: float = 4.7
	var hl: float = l * 0.5
	var w: float = 1.86
	var paint: String = "car_black"
	b.lbox(f, Vector3(0, 0.95, 0), Vector3(w, 0.9, l - 0.2), paint, "", true)
	b.lbox(f, Vector3(0, 1.75, 0.3), Vector3(w - 0.06, 0.72, 3.0), "car_glass", "", true)
	b.lbox(f, Vector3(0, 2.13, 0.3), Vector3(w - 0.02, 0.06, 3.05), paint, "", true)
	for x: float in [-(w * 0.5 - 0.04), w * 0.5 - 0.04]:
		for z: float in [-1.2, -0.05, 0.85, 1.75]:
			b.lbox(f, Vector3(x, 1.75, z), Vector3(0.06, 0.72, 0.1), paint, "", false)
		b.lbox(f, Vector3(x * 1.01, 1.38, 0), Vector3(0.02, 0.04, l - 0.6), "chrome", "", false)
	b.lbox(f, Vector3(0, 1.75, -1.2), Vector3(w - 0.1, 0.66, 0.05), "car_glass", "", false)
	b.lbox(f, Vector3(0, 0.75, -hl + 0.06), Vector3(1.1, 0.4, 0.05), "black", "", false) # grille
	b.lbox(f, Vector3(0, 0.45, -hl - 0.05), Vector3(w + 0.06, 0.2, 0.18), "black", "", false)
	b.lbox(f, Vector3(0, 0.45, hl + 0.05), Vector3(w + 0.06, 0.2, 0.18), "black", "", false)
	b.lcyl(f, Vector3(0, 1.05, hl + 0.2), 0.38, 0.25, "rubber", "", true, -1.0, 14) # spare wheel visual
	for x: float in [-0.68, 0.68]:
		b.lcyl(f, Vector3(x, 0.85, -hl - 0.01), 0.11, 0.05, "headlight" if lit else "headlight_off", "", false, -1.0, 10)
		b.lbox(f, Vector3(x * 1.2, 0.8, hl + 0.01), Vector3(0.14, 0.3, 0.04), "taillight" if lit else "taillight_off", "", false)
	for x: float in [-(w * 0.5 - 0.1), w * 0.5 - 0.1]:
		for z: float in [-hl + 0.85, hl - 0.85]:
			b.wheel(f, Vector3(x, 0.4, z), 0.4, 0.28)


## door_visuals = false: the model draws the swung doors, only their colliders are added here.
static func _gwagon_body(b: RefCounted, f: Transform3D, open_doors: Array, _lit: bool, door_visuals: bool = true) -> void:
	var l: float = 4.7
	var hl: float = l * 0.5
	var w: float = 1.86
	var yaw: float = f.basis.get_euler().y
	var paint: String = "car_black"
	# colliders
	b.collider(f * Vector3(0, 0.75, -hl + 0.65), Vector3(w, 0.8, 1.2), "engine", yaw)
	b.collider(f * Vector3(0, 0.55, 0.6), Vector3(w - 0.2, 0.3, 3.2), "car_body", yaw)
	b.collider(f * Vector3(0, 1.2, hl - 0.15), Vector3(w, 1.5, 0.12), "car_body", yaw)
	b.collider(f * Vector3(0, 2.13, 0.3), Vector3(w, 0.06, 3.0), "car_body", yaw)
	b.collider(f * Vector3(0, 1.75, -1.2), Vector3(w - 0.1, 0.66, 0.1), "glass", yaw)
	var doors := {"fl": [-1.0, -0.6], "fr": [1.0, -0.6], "rl": [-1.0, 0.8], "rr": [1.0, 0.8]}
	for key: String in doors:
		var side: float = doors[key][0]
		var dz: float = doors[key][1]
		if key in open_doors:
			# hinge at the door's front edge, swung out ~65 degrees
			var hinge: Vector3 = Vector3(side * w * 0.5, 0, dz - 0.6)
			var ang: float = side * 1.1
			var df := Transform3D(Basis(Vector3.UP, yaw + ang), f * hinge)
			if door_visuals:
				b.lbox(df, Vector3(0, 0.98, 0.6), Vector3(0.09, 0.95, 1.15), paint, "car_body")
				b.lbox(df, Vector3(0, 1.75, 0.6), Vector3(0.05, 0.6, 1.0), "car_glass", "", false)
			else:
				b.collider(df * Vector3(0, 0.98, 0.6), Vector3(0.09, 0.95, 1.15), "car_body", yaw + ang)
			b.collider(df * Vector3(0, 1.75, 0.6), Vector3(0.05, 0.6, 1.0), "glass", yaw + ang)
		else:
			b.collider(f * Vector3(side * (w * 0.5 - 0.05), 0.98, dz), Vector3(0.1, 0.95, 1.25), "car_body", yaw)
			b.collider(f * Vector3(side * (w * 0.5 - 0.05), 1.75, dz), Vector3(0.05, 0.66, 1.2), "glass", yaw)
