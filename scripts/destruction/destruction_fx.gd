class_name DestructionFx
extends Node3D
## Shared, pooled debris for the destruction module: loose chunks (MultiMesh, cheap integrator that bounces
## on the floor found by one ray), glass shards, dust puffs, and chips for hard surfaces (concrete/brick)
## driven by Game.bullet_impact. One instance per scene (DestructionFx.instance()).

const CHUNKS := 640
const SHARDS := 256
const DUST := 10
const GRAVITY := 9.8
const SETTLED_LIFE := 30.0   # rubble stays on the floor this long

const COLOR := {
	"drywall": Color(0.86, 0.85, 0.8), "plaster": Color(0.82, 0.76, 0.64), "wood": Color(0.42, 0.27, 0.15),
	"wood_light": Color(0.62, 0.47, 0.3), "concrete": Color(0.55, 0.54, 0.52), "brick": Color(0.52, 0.24, 0.17),
	"glass": Color(0.8, 0.9, 0.95, 0.55), "fabric": Color(0.7, 0.68, 0.62),
}
const DUST_COLOR := {
	"drywall": Color(0.9, 0.89, 0.85, 0.35), "plaster": Color(0.88, 0.82, 0.7, 0.32), "wood": Color(0.55, 0.42, 0.3, 0.25),
	"concrete": Color(0.7, 0.7, 0.68, 0.3), "brick": Color(0.6, 0.38, 0.3, 0.28),
}

static var _inst: DestructionFx = null

var stats: Dictionary = {"chunks_spawned": 0, "shards_spawned": 0, "dust": 0, "chips": 0}

var _pools: Array[Dictionary] = []
var _dust: Array[GPUParticles3D] = []
var _dust_i: int = 0
var _rng := RandomNumberGenerator.new()


static func instance() -> DestructionFx:
	if _inst != null and is_instance_valid(_inst) and _inst.is_inside_tree():
		return _inst
	var tree: SceneTree = Engine.get_main_loop() as SceneTree
	if tree == null or tree.current_scene == null:
		return null
	var fx := DestructionFx.new()
	fx.name = "DestructionFx"
	tree.current_scene.add_child(fx)
	_inst = fx
	return fx


func _ready() -> void:
	_rng.seed = 94
	_pools.append(_make_pool(CHUNKS, false))
	_pools.append(_make_pool(SHARDS, true))
	for i: int in DUST:
		_dust.append(_make_dust())
	var game: Node = get_node_or_null("/root/Game")
	if game != null and game.has_signal("bullet_impact"):
		game.connect("bullet_impact", _on_bullet_impact)


# ---------------------------------------------------------------- public API

## Loose chunks flying from `pos` mostly along `dir`. size_m = typical edge length.
func debris(pos: Vector3, dir: Vector3, surface: String, count: int, size_m: float = 0.05, speed: float = 2.5,
		spread: float = 0.9) -> void:
	var glass: bool = surface == "glass"
	var pool: Dictionary = _pools[1 if glass else 0]
	var floor_y: float = _floor_below(pos)
	var col: Color = COLOR.get(surface, COLOR["drywall"])
	var d: Vector3 = dir.normalized() if dir.length() > 0.01 else Vector3.UP
	for i: int in count:
		var idx: int = pool["next"]
		pool["next"] = (idx + 1) % int(pool["n"])
		var v: Vector3 = (d + Vector3(_rng.randf_range(-1, 1), _rng.randf_range(-0.4, 1.0), _rng.randf_range(-1, 1)) * spread).normalized()
		(pool["pos"] as PackedVector3Array)[idx] = pos + Vector3(_rng.randf_range(-1, 1), _rng.randf_range(-1, 1), _rng.randf_range(-1, 1)) * size_m
		(pool["vel"] as PackedVector3Array)[idx] = v * speed * _rng.randf_range(0.4, 1.3)
		(pool["axis"] as PackedVector3Array)[idx] = Vector3(_rng.randf_range(-1, 1), _rng.randf_range(-1, 1), _rng.randf_range(-1, 1)).normalized()
		(pool["spin"] as PackedFloat32Array)[idx] = _rng.randf_range(4.0, 14.0)
		(pool["angle"] as PackedFloat32Array)[idx] = _rng.randf() * TAU
		var s: Vector3
		if glass:
			s = Vector3(_rng.randf_range(0.6, 1.6), 0.08, _rng.randf_range(0.6, 1.6)) * size_m
		elif surface == "wood":
			s = Vector3(_rng.randf_range(0.25, 0.5), _rng.randf_range(0.25, 0.5), _rng.randf_range(1.2, 3.0)) * size_m  # splinters
		else:
			s = Vector3(_rng.randf_range(0.5, 1.3), _rng.randf_range(0.4, 1.0), _rng.randf_range(0.5, 1.3)) * size_m
		(pool["size"] as PackedVector3Array)[idx] = s
		(pool["floor"] as PackedFloat32Array)[idx] = floor_y + s.y * 0.5
		(pool["life"] as PackedFloat32Array)[idx] = SETTLED_LIFE + _rng.randf() * 5.0
		(pool["state"] as PackedByteArray)[idx] = 1
		var c: Color = col
		if not glass:
			var k: float = _rng.randf_range(0.8, 1.1)
			c = Color(col.r * k, col.g * k, col.b * k, 1.0)
		(pool["mm"] as MultiMesh).set_instance_color(idx, c)
	pool["moving"] = int(pool["moving"]) + count
	stats["shards_spawned" if glass else "chunks_spawned"] = int(stats["shards_spawned" if glass else "chunks_spawned"]) + count
	set_process(true)


## A soft dust puff at pos facing `normal`.
func dust(pos: Vector3, normal: Vector3, surface: String, amount: float = 1.0) -> void:
	var p: GPUParticles3D = _dust[_dust_i]
	_dust_i = (_dust_i + 1) % _dust.size()
	p.global_position = pos
	var pm: ParticleProcessMaterial = p.process_material
	pm.direction = normal.normalized() if normal.length() > 0.01 else Vector3.UP
	pm.color = DUST_COLOR.get(surface, DUST_COLOR["drywall"])
	p.amount_ratio = clampf(amount, 0.2, 1.0)
	p.restart()
	p.emitting = true
	stats["dust"] = int(stats["dust"]) + 1


## Concrete/brick: no hole, only chips + a small puff (the bullet decal comes from ImpactFx).
func chip(pos: Vector3, normal: Vector3, surface: String) -> void:
	debris(pos + normal * 0.02, normal, surface, 4, 0.018, 3.0, 0.7)
	dust(pos, normal, surface, 0.3)
	stats["chips"] = int(stats["chips"]) + 1


func active_count() -> int:
	return int(_pools[0]["moving"]) + int(_pools[1]["moving"])


# ---------------------------------------------------------------- internals

func _on_bullet_impact(pos: Vector3, surface: String, shooter: Node) -> void:
	if surface != "concrete" and surface != "brick":
		return
	var n: Vector3 = Vector3.UP
	if shooter is Node3D:
		n = ((shooter as Node3D).global_position + Vector3(0, 1.4, 0) - pos).normalized()
	chip(pos, n, surface)


func _floor_below(pos: Vector3) -> float:
	var w: World3D = get_world_3d()
	if w == null:
		return pos.y - 1.0
	var q := PhysicsRayQueryParameters3D.create(pos + Vector3(0, 0.05, 0), pos - Vector3(0, 6, 0), 1)
	var r: Dictionary = w.direct_space_state.intersect_ray(q)
	return float((r["position"] as Vector3).y) if not r.is_empty() else pos.y - 1.0


func _make_pool(n: int, glass: bool) -> Dictionary:
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	var bm := BoxMesh.new()
	bm.size = Vector3.ONE
	mm.mesh = bm
	mm.instance_count = n
	for i: int in n:
		mm.set_instance_transform(i, Transform3D(Basis.from_scale(Vector3.ZERO), Vector3(0, -1000, 0)))
	var mmi := MultiMeshInstance3D.new()
	mmi.multimesh = mm
	mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var m := StandardMaterial3D.new()
	m.vertex_color_use_as_albedo = true
	if glass:
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		m.roughness = 0.05
		m.metallic_specular = 0.9
	else:
		m.roughness = 0.95
	mmi.material_override = m
	mmi.custom_aabb = AABB(Vector3(-500, -100, -500), Vector3(1000, 200, 1000))
	add_child(mmi)
	var st := PackedByteArray()
	st.resize(n)
	var fl := PackedFloat32Array()
	fl.resize(n)
	var v3 := PackedVector3Array()
	v3.resize(n)
	return {"mm": mm, "n": n, "next": 0, "moving": 0, "pos": v3.duplicate(), "vel": v3.duplicate(), "axis": v3.duplicate(),
		"size": v3.duplicate(), "spin": fl.duplicate(), "angle": fl.duplicate(), "floor": fl.duplicate(), "life": fl.duplicate(),
		"state": st}


func _make_dust() -> GPUParticles3D:
	var p := GPUParticles3D.new()
	p.one_shot = true
	p.emitting = false
	p.amount = 18
	p.lifetime = 1.6
	p.explosiveness = 0.9
	p.local_coords = false
	p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	p.visibility_aabb = AABB(Vector3(-3, -3, -3), Vector3(6, 6, 6))
	var pm := ParticleProcessMaterial.new()
	pm.spread = 45.0
	pm.initial_velocity_min = 0.3
	pm.initial_velocity_max = 1.4
	pm.gravity = Vector3(0, -0.25, 0)
	pm.damping_min = 1.0
	pm.damping_max = 2.0
	pm.scale_min = 0.6
	pm.scale_max = 1.4
	var curve := Curve.new()
	curve.add_point(Vector2(0, 0.3))
	curve.add_point(Vector2(1, 1.0))
	var ct := CurveTexture.new()
	ct.curve = curve
	pm.scale_curve = ct
	var grad := Gradient.new()
	grad.set_color(0, Color(1, 1, 1, 1))
	grad.set_color(1, Color(1, 1, 1, 0))
	var gt := GradientTexture1D.new()
	gt.gradient = grad
	pm.color_ramp = gt
	p.process_material = pm
	var q := QuadMesh.new()
	q.size = Vector2(0.35, 0.35)
	var m := StandardMaterial3D.new()
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	m.vertex_color_use_as_albedo = true
	var g2 := Gradient.new()
	g2.set_color(0, Color(1, 1, 1, 0.9))
	g2.set_color(1, Color(1, 1, 1, 0))
	var tex := GradientTexture2D.new()
	tex.gradient = g2
	tex.fill = GradientTexture2D.FILL_RADIAL
	tex.fill_from = Vector2(0.5, 0.5)
	tex.fill_to = Vector2(1.0, 0.5)
	tex.width = 64
	tex.height = 64
	m.albedo_texture = tex
	q.material = m
	p.draw_pass_1 = q
	add_child(p)
	return p


func _process(delta: float) -> void:
	var any: bool = false
	for pool: Dictionary in _pools:
		if _step_pool(pool, minf(delta, 0.05)):
			any = true
	if not any:
		set_process(false)


func _step_pool(pool: Dictionary, dt: float) -> bool:
	var n: int = pool["n"]
	var st: PackedByteArray = pool["state"]
	var pos: PackedVector3Array = pool["pos"]
	var vel: PackedVector3Array = pool["vel"]
	var life: PackedFloat32Array = pool["life"]
	var ang: PackedFloat32Array = pool["angle"]
	var spin: PackedFloat32Array = pool["spin"]
	var axis: PackedVector3Array = pool["axis"]
	var size: PackedVector3Array = pool["size"]
	var fl: PackedFloat32Array = pool["floor"]
	var mm: MultiMesh = pool["mm"]
	var alive: bool = false
	var moving: int = 0
	for i: int in n:
		var s: int = st[i]
		if s == 0:
			continue
		alive = true
		life[i] -= dt
		if life[i] <= 0.0:
			st[i] = 0
			mm.set_instance_transform(i, Transform3D(Basis.from_scale(Vector3.ZERO), Vector3(0, -1000, 0)))
			continue
		if s == 2:
			continue   # settled: transform already written
		moving += 1
		var v: Vector3 = vel[i]
		v.y -= GRAVITY * dt
		var p: Vector3 = pos[i] + v * dt
		ang[i] += spin[i] * dt
		if p.y < fl[i]:
			p.y = fl[i]
			if absf(v.y) < 1.2:
				st[i] = 2   # settle flat-ish on the floor
				ang[i] = 0.0
				v = Vector3.ZERO
			else:
				v = Vector3(v.x * 0.45, -v.y * 0.3, v.z * 0.45)
				spin[i] *= 0.5
		pos[i] = p
		vel[i] = v
		var b := Basis(axis[i], ang[i]) if st[i] == 1 else Basis(Vector3.UP, axis[i].x * PI)
		mm.set_instance_transform(i, Transform3D(b * Basis.from_scale(size[i]), p))
	pool["moving"] = moving
	return alive
