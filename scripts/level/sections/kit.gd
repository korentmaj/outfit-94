extends RefCounted
## Section building helpers (route C roofs, safe house): v2kit PBR materials, walls with openings, glb props with
## their collider/surface contract, cover markers that keep their height, a section-local snowfall.
## Everything goes into the Level builder roots (static_root = nav-parsed, deco, lights, cover), so the loader can
## clear a section by clearing those roots.

const TEX := "res://assets/v2kit/textures/%s/%s.tres"
const GEN := "res://assets/v2kit/gen/%s.glb"
const MODEL := "res://assets/v2kit/models/%s/%s.gltf"
const BLD := "res://assets/v2kit/buildings/%s.glb"
const REST := "res://swarm/restaurant/prop_rest_%s.gltf"

var b: RefCounted          # Level builder
var level: Node3D
var origin: Vector3        # section origin (all build coordinates are relative to it)
var _mats: Dictionary = {}
var _scenes: Dictionary = {}
var props_placed: int = 0
static var record: Dictionary = {}   # every resource path the kit loaded (source of the sections' PRELOAD lists)


func _init(p_level: Node3D, p_origin: Vector3) -> void:
	level = p_level
	b = p_level.get("b")
	origin = p_origin


func P(x: float, y: float, z: float) -> Vector3:
	return origin + Vector3(x, y, z)


# ---------------------------------------------------------------- materials

## v2kit PBR set as a world-triplanar material (BoxMesh UVs are 0..1 per face; the sets assume metres).
## tint multiplies the albedo; uv overrides the set's repeats per metre.
func tex(name: String, tint: Color = Color(1, 1, 1), uv: float = -1.0) -> Material:
	var key: String = "%s|%s|%.2f" % [name, tint.to_html(), uv]
	if _mats.has(key):
		return _mats[key]
	var m: StandardMaterial3D = null
	var path: String = TEX % [name, name]
	record[path] = true
	if ResourceLoader.exists(path):
		var src: Resource = load(path)
		if src is StandardMaterial3D:
			m = (src as StandardMaterial3D).duplicate()
	if m == null:
		m = StandardMaterial3D.new()
		m.albedo_color = Color(0.4, 0.38, 0.36)
		m.roughness = 0.85
	m.uv1_triplanar = true
	m.uv1_world_triplanar = true
	m.uv1_triplanar_sharpness = 4.0
	if uv > 0.0:
		m.uv1_scale = Vector3(uv, uv, uv)
	m.albedo_color = m.albedo_color * tint
	_mats[key] = m
	return m


func flat(c: Color, rough: float = 0.6, metal: float = 0.0) -> Material:
	var key: String = "flat|%s|%.2f|%.2f" % [c.to_html(), rough, metal]
	if not _mats.has(key):
		var m := StandardMaterial3D.new()
		m.albedo_color = c
		m.roughness = rough
		m.metallic = metal
		_mats[key] = m
	return _mats[key]


func glow(c: Color, energy: float) -> Material:
	var key: String = "glow|%s|%.2f" % [c.to_html(), energy]
	if not _mats.has(key):
		var m := StandardMaterial3D.new()
		m.albedo_color = c
		m.emission_enabled = true
		m.emission = c
		m.emission_energy_multiplier = energy
		_mats[key] = m
	return _mats[key]


func glass() -> Material:
	if not _mats.has("glass"):
		var m := StandardMaterial3D.new()
		m.albedo_color = Color(0.55, 0.62, 0.68, 0.28)
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		m.roughness = 0.08
		m.metallic = 0.2
		m.cull_mode = BaseMaterial3D.CULL_DISABLED
		_mats["glass"] = m
	return _mats["glass"]


# ---------------------------------------------------------------- geometry (relative coords)

## Box at relative centre `c`. surface "" = no collider.
func box(c: Vector3, size: Vector3, m: Material, surface: String = "", rot_y: float = 0.0, shadow: bool = true) -> Node3D:
	return b.call("box", origin + c, size, m, surface, rot_y, shadow)


## Wall along X at z (relative), from x0..x1, floor y0, height h, thickness t.
## openings: [[xa, xb, ya, yb]] in relative coords (ya/yb measured from y0). Returns the wall pieces.
func wall_x(z: float, x0: float, x1: float, y0: float, h: float, t: float, m: Material, surface: String = "", openings: Array = []) -> void:
	_wall(true, z, x0, x1, y0, h, t, m, surface, openings)


## Wall along Z at x (relative), from z0..z1 (any order).
func wall_z(x: float, z0: float, z1: float, y0: float, h: float, t: float, m: Material, surface: String = "", openings: Array = []) -> void:
	_wall(false, x, z0, z1, y0, h, t, m, surface, openings)


func _wall(along_x: bool, fixed: float, a0: float, a1: float, y0: float, h: float, t: float, m: Material, surface: String, openings: Array) -> void:
	var lo: float = minf(a0, a1)
	var hi: float = maxf(a0, a1)
	var ops: Array = openings.duplicate()
	ops.sort_custom(func(p: Array, q: Array) -> bool: return minf(p[0], p[1]) < minf(q[0], q[1]))
	var cur: float = lo
	for o: Array in ops:
		var oa: float = minf(o[0], o[1])
		var ob: float = maxf(o[0], o[1])
		if oa > cur + 0.01:
			_wseg(along_x, fixed, cur, oa, y0, y0 + h, t, m, surface)
		if float(o[2]) > 0.01:
			_wseg(along_x, fixed, oa, ob, y0, y0 + float(o[2]), t, m, surface)
		if float(o[3]) < h - 0.01:
			_wseg(along_x, fixed, oa, ob, y0 + float(o[3]), y0 + h, t, m, surface)
		cur = ob
	if hi > cur + 0.01:
		_wseg(along_x, fixed, cur, hi, y0, y0 + h, t, m, surface)


func _wseg(along_x: bool, fixed: float, a: float, c: float, ya: float, yb: float, t: float, m: Material, surface: String) -> void:
	var mid: float = (a + c) * 0.5
	var len: float = c - a
	if along_x:
		box(Vector3(mid, (ya + yb) * 0.5, fixed), Vector3(len, yb - ya, t), m, surface)
	else:
		box(Vector3(fixed, (ya + yb) * 0.5, mid), Vector3(t, yb - ya, len), m, surface)


# ---------------------------------------------------------------- props

func _scene(path: String) -> PackedScene:
	if _scenes.has(path):
		return _scenes[path]
	var ps: PackedScene = null
	record[path] = true
	if ResourceLoader.exists(path):
		ps = load(path) as PackedScene
	_scenes[path] = ps
	return ps


## Instance a scene at relative position `p`, yaw (radians), scale. Colliders (StaticBody3D from -colonly
## meshes) get world/glass layers + `surface` meta. Prop goes under static_root when it has colliders
## (nav sees it) unless `nav` is false.
func prop(path: String, p: Vector3, yaw: float = 0.0, sc: float = 1.0, fallback_surface: String = "wood", nav: bool = true, collide: bool = true) -> Node3D:
	var ps: PackedScene = _scene(path)
	if ps == null:
		push_warning("[sections] missing prop " + path)
		return null
	var n: Node3D = ps.instantiate() as Node3D
	n.transform = Transform3D(Basis(Vector3.UP, yaw).scaled(Vector3(sc, sc, sc)), origin + p)
	if not collide:
		for c: Node in n.find_children("*", "StaticBody3D", true, false):
			c.get_parent().remove_child(c)
			c.free()
	var bodies: int = fix_bodies(n, fallback_surface)
	var parent: Node3D = b.get("static_root") if (bodies > 0 and nav) else b.get("deco_root")
	parent.add_child(n)
	props_placed += 1
	return n


func gen(id: String, p: Vector3, yaw: float = 0.0, sc: float = 1.0, nav: bool = true, collide: bool = true) -> Node3D:
	return prop(GEN % ("prop_v2_" + id), p, yaw, sc, "wood", nav, collide)


func model(id: String, p: Vector3, yaw: float = 0.0, sc: float = 1.0) -> Node3D:
	return prop(MODEL % [id, id], p, yaw, sc, "wood", false)


func rest(id: String, p: Vector3, yaw: float = 0.0) -> Node3D:
	return prop(REST % id, p, yaw, 1.0, "wood")


## Manifest model (Poly Haven etc.) via the builder, visual only.
func manifest(id: String, p: Vector3, yaw: float = 0.0, sc: float = 1.0) -> Node3D:
	record["manifest:" + id] = true
	return b.call("model", id, Transform3D(Basis(Vector3.UP, yaw).scaled(Vector3(sc, sc, sc)), origin + p))


static func fix_bodies(n: Node, fallback: String) -> int:
	var count: int = 0
	for c: Node in n.find_children("*", "StaticBody3D", true, false):
		var body: StaticBody3D = c
		var surf: String = fallback
		for src: Node in [body, body.get_parent()]:
			if src and src.has_meta("extras"):
				var ex: Variant = src.get_meta("extras")
				if ex is Dictionary and (ex as Dictionary).has("surface"):
					surf = str(ex["surface"])
					break
		if surf == fallback:
			var nm: String = String(body.name).to_lower()
			if nm.contains("glass"):
				surf = "glass"
		body.set_meta("surface", surf)
		body.collision_layer = 64 if surf == "glass" else 1
		body.collision_mask = 0
		count += 1
	return count


## Visual-only collider-free copy: hides the visual of mesh `n` beyond `dist` m (perf for backdrop).
static func vis_range(n: Node, dist: float) -> void:
	for c: Node in n.find_children("*", "GeometryInstance3D", true, false):
		var gi: GeometryInstance3D = c
		gi.visibility_range_end = dist
		gi.visibility_range_end_margin = 4.0


static func no_shadow(n: Node) -> void:
	for c: Node in n.find_children("*", "GeometryInstance3D", true, false):
		(c as GeometryInstance3D).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF


static func aabb_of(n: Node) -> AABB:
	var out := AABB()
	var first: bool = true
	for c: Node in n.find_children("*", "MeshInstance3D", true, false):
		var mi: MeshInstance3D = c
		if mi.mesh == null:
			continue
		var xf: Transform3D = (n as Node3D).global_transform.affine_inverse() * mi.global_transform if mi.is_inside_tree() else _rel(n, mi)
		var a: AABB = xf * mi.mesh.get_aabb()
		out = a if first else out.merge(a)
		first = false
	return out


static func _rel(root: Node, n: Node3D) -> Transform3D:
	var xf: Transform3D = n.transform
	var p: Node = n.get_parent()
	while p and p != root:
		if p is Node3D:
			xf = (p as Node3D).transform * xf
		p = p.get_parent()
	return xf


## Emission boost for glb emissive materials (Blender exporter caps them at 1.0).
static func emission(n: Node, energy: float) -> void:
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


# ---------------------------------------------------------------- lights, cover

func omni(p: Vector3, c: Color, e: float, r: float, shadow: bool = false, vol: float = 1.0) -> OmniLight3D:
	return b.call("omni", origin + p, c, e, r, shadow, vol)


func spot(p: Vector3, target: Vector3, c: Color, e: float, r: float, ang: float, shadow: bool = false) -> SpotLight3D:
	return b.call("spot", origin + p, origin + target, c, e, r, ang, shadow)


## Cover marker at relative `p` (keeps its height, unlike Builder.cover).
func cover(p: Vector3, threat_dir: Vector3, height: String = "low", peek: int = 0, area: String = "") -> Marker3D:
	var m := Marker3D.new()
	var d := Vector3(threat_dir.x, 0.0, threat_dir.z).normalized()
	m.transform = Transform3D(Basis.looking_at(d, Vector3.UP), origin + p)
	m.set_meta("cover_height", height)
	m.set_meta("peek_side", peek)
	m.set_meta("area", area)
	m.add_to_group("cover")
	(b.get("cover_root") as Node3D).add_child(m)
	return m


## Falling snow that follows the camera at `top` m above it; hidden while `inside.call(cam_pos)` is true.
static func snowfall(parent: Node3D) -> GPUParticles3D:
	var p := GPUParticles3D.new()
	p.name = "SectionSnow"
	p.amount = 2600
	p.lifetime = 7.0
	p.preprocess = 7.0
	p.local_coords = false
	p.fixed_fps = 30
	p.visibility_aabb = AABB(Vector3(-26, -24, -26), Vector3(52, 30, 52))
	p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var pm := ParticleProcessMaterial.new()
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	pm.emission_box_extents = Vector3(20, 0.5, 20)
	pm.direction = Vector3(0.2, -1, 0.05)
	pm.spread = 10.0
	pm.initial_velocity_min = 1.0
	pm.initial_velocity_max = 1.8
	pm.gravity = Vector3(0.35, -0.4, 0.1)
	pm.scale_min = 0.6
	pm.scale_max = 1.3
	p.process_material = pm
	var q := QuadMesh.new()
	q.size = Vector2(0.035, 0.035)
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.albedo_color = Color(0.85, 0.88, 0.95, 0.8)
	var g := GradientTexture2D.new()
	g.fill = GradientTexture2D.FILL_RADIAL
	g.fill_from = Vector2(0.5, 0.5)
	g.fill_to = Vector2(0.5, 0.0)
	var gr := Gradient.new()
	gr.colors = PackedColorArray([Color(1, 1, 1, 1), Color(1, 1, 1, 0)])
	g.gradient = gr
	g.width = 32
	g.height = 32
	m.albedo_texture = g
	q.material = m
	p.draw_pass_1 = q
	parent.add_child(p)
	p.emitting = true
	return p


# ---------------------------------------------------------------- audio / text

## Subtitle + optional voice (v2kit/vo first, then the Assets manifest through Game.play_voice).
static func say(node: Node, speaker: String, text: String, dur: float = 3.0, voice: String = "", pos: Variant = null) -> void:
	var g: Node = node.get_node_or_null("/root/Game")
	if g == null:
		return
	g.emit_signal("subtitle", speaker, text, dur)
	g.call("log_event", "say", {"speaker": speaker, "text": text})
	if voice == "":
		return
	var at: Vector3 = pos if pos is Vector3 else Vector3.ZERO
	if not (pos is Vector3):
		var pl: Variant = g.get("player")
		if pl is Node3D and is_instance_valid(pl):
			at = (pl as Node3D).global_position + Vector3(0, 1.6, 0)
	var vp: String = "res://assets/v2kit/vo/%s.ogg" % voice
	if ResourceLoader.exists(vp):
		var a := AudioStreamPlayer3D.new()
		a.stream = load(vp)
		a.unit_size = 6.0
		a.max_db = 3.0
		node.get_tree().current_scene.add_child(a)
		a.global_position = at
		a.play()
		a.finished.connect(a.queue_free)
	else:
		g.call("play_voice", voice, at)


## Invisible collider (relative centre) for visual-only models.
func col(c: Vector3, size: Vector3, surface: String, rot_y: float = 0.0) -> StaticBody3D:
	return b.call("collider", origin + c, size, surface, rot_y)


## Distance fade on every light under `root`: lights out of sight range stop costing (shadowed ones drop their
## shadow pass first). Interior lights get the short range, so the flat's lamps cost nothing seen from the roofs.
static func fade_lights(root: Node, interiors: Array, near_m: float = 22.0, far_m: float = 48.0) -> void:
	for l: Node in root.find_children("*", "Light3D", true, false):
		if l is DirectionalLight3D:
			continue
		var lt: Light3D = l as Light3D
		var inside: bool = false
		for a: AABB in interiors:
			if a.has_point(lt.global_position):
				inside = true
		lt.distance_fade_enabled = true
		lt.distance_fade_begin = near_m if inside else far_m
		lt.distance_fade_length = 4.0
		lt.distance_fade_shadow = minf(14.0, lt.distance_fade_begin)
