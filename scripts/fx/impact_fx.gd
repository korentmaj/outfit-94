class_name ImpactFx
extends Node3D
## Pooled bullet holes (Decal ring buffer) and per-surface particle bursts.
## ImpactFx.spawn(pos, normal, surface, dir, is_exit) creates the singleton node on first use.

const MAX_DECALS := 64
const BURSTS_PER_KIND := 5

static var _inst: ImpactFx = null
static var _hole_tex: ImageTexture = null
static var _crack_tex: ImageTexture = null

var _decals: Array[Decal] = []
var _decal_i: int = 0
var _bursts: Dictionary = {}     # kind -> Array[GPUParticles3D]
var _burst_i: Dictionary = {}    # kind -> int


static func spawn(pos: Vector3, normal: Vector3, surface: String, dir: Vector3 = Vector3.ZERO, is_exit: bool = false) -> void:
	var fx: ImpactFx = instance()
	if fx == null:
		return
	fx._spawn(pos, normal, surface, dir, is_exit)


static func instance() -> ImpactFx:
	if _inst != null and is_instance_valid(_inst) and _inst.is_inside_tree():
		return _inst
	var tree: SceneTree = Engine.get_main_loop() as SceneTree
	if tree == null or tree.current_scene == null:
		return null
	var fx := ImpactFx.new()
	fx.name = "ImpactFx"
	tree.current_scene.add_child(fx)
	_inst = fx
	return fx


static func kind_of(surface: String) -> String:
	match surface:
		"wood", "wood_thick", "fabric":
			return "fabric" if surface == "fabric" else "wood"
		"drywall", "plaster":
			return "drywall"
		"glass":
			return "glass"
		"metal_thin", "car_body", "metal_thick", "engine":
			return "metal"
		"flesh":
			return "flesh"
		"snow":
			return "snow"
		"brick":
			return "brick"
	return "concrete"


func _ready() -> void:
	_inst = self
	_build_textures()
	for i in MAX_DECALS:
		var d := Decal.new()
		d.texture_albedo = _hole_tex
		d.size = Vector3(0.1, 0.12, 0.1)
		d.upper_fade = 0.2
		d.lower_fade = 0.2
		d.normal_fade = 0.3
		d.cull_mask = 1 | (1 << 11)   # + static_merge INTERIOR_LAYER
		d.visible = false
		add_child(d)
		_decals.append(d)
	for kind in ["wood", "fabric", "drywall", "glass", "metal", "flesh", "snow", "brick", "concrete"]:
		var arr: Array[GPUParticles3D] = []
		for i in BURSTS_PER_KIND:
			var p: GPUParticles3D = _make_burst(kind)
			add_child(p)
			arr.append(p)
		_bursts[kind] = arr
		_burst_i[kind] = 0


func _spawn(pos: Vector3, normal: Vector3, surface: String, dir: Vector3, is_exit: bool) -> void:
	var kind: String = kind_of(surface)
	var n: Vector3 = normal.normalized() if normal.length_squared() > 0.001 else -dir.normalized()
	if n.length_squared() < 0.001:
		n = Vector3.UP
	# particles: emit along the normal (blood also sprays along the bullet on exit)
	var arr: Array[GPUParticles3D] = _bursts[kind]
	var bi: int = _burst_i[kind]
	_burst_i[kind] = (bi + 1) % arr.size()
	var p: GPUParticles3D = arr[bi]
	p.global_transform = Transform3D(_basis_from_y(n), pos + n * 0.02)
	p.restart()
	p.emitting = true
	# decal (not on bodies or snow)
	if kind == "flesh" or kind == "snow":
		return
	var d: Decal = _decals[_decal_i]
	_decal_i = (_decal_i + 1) % _decals.size()
	var s: float = 0.09 if kind != "glass" else 0.22
	if is_exit:
		s *= 1.4
	if kind == "wood" or kind == "drywall":
		s *= 1.15
	d.texture_albedo = _crack_tex if kind == "glass" else _hole_tex
	d.size = Vector3(s, 0.08, s)
	d.modulate = Color(1, 1, 1, 1) if kind != "drywall" else Color(0.85, 0.82, 0.78)
	var b: Basis = _basis_from_y(n)
	b = b.rotated(n, randf() * TAU)
	d.global_transform = Transform3D(b, pos)
	d.visible = true


static func _basis_from_y(y: Vector3) -> Basis:
	var ref: Vector3 = Vector3.FORWARD if absf(y.dot(Vector3.FORWARD)) < 0.95 else Vector3.RIGHT
	var x: Vector3 = ref.cross(y).normalized()
	var z: Vector3 = x.cross(y).normalized()
	return Basis(x, y, z)


func _make_burst(kind: String) -> GPUParticles3D:
	var p := GPUParticles3D.new()
	p.one_shot = true
	p.emitting = false
	p.explosiveness = 0.95
	p.local_coords = false
	p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	p.visibility_aabb = AABB(Vector3(-2, -2, -2), Vector3(4, 4, 4))
	var m := ParticleProcessMaterial.new()
	m.direction = Vector3(0, 1, 0)
	m.gravity = Vector3(0, -9.8, 0)
	var col: Color = Color(0.6, 0.6, 0.58)
	var amount: int = 14
	var life: float = 0.7
	var speed: Vector2 = Vector2(1.5, 4.0)
	var spread: float = 35.0
	var size: Vector2 = Vector2(0.02, 0.05)
	var mesh_kind: String = "quad"
	var damping: float = 1.0
	match kind:
		"wood":
			col = Color(0.55, 0.38, 0.2)
			amount = 12
			speed = Vector2(2.0, 5.0)
			size = Vector2(0.012, 0.03)
			mesh_kind = "chip"
		"fabric":
			col = Color(0.7, 0.66, 0.6)
			amount = 10
			speed = Vector2(0.5, 1.5)
			m.gravity = Vector3(0, -1.0, 0)
			life = 1.2
		"drywall":
			col = Color(0.88, 0.86, 0.82)
			amount = 18
			speed = Vector2(1.0, 3.0)
			size = Vector2(0.05, 0.12)
			m.gravity = Vector3(0, -1.5, 0)
			damping = 3.0
			life = 1.1
		"glass":
			col = Color(0.8, 0.9, 0.95)
			amount = 16
			speed = Vector2(1.5, 4.0)
			size = Vector2(0.01, 0.03)
			mesh_kind = "chip"
			spread = 60.0
		"metal":
			col = Color(4.0, 2.4, 0.9)
			amount = 16
			speed = Vector2(4.0, 9.0)
			size = Vector2(0.006, 0.012)
			life = 0.35
			mesh_kind = "spark"
			spread = 50.0
		"flesh":
			col = Color(0.35, 0.02, 0.02)
			amount = 20
			speed = Vector2(0.8, 2.5)
			size = Vector2(0.04, 0.1)
			m.gravity = Vector3(0, -4.0, 0)
			life = 0.6
			spread = 55.0
			damping = 2.0
		"snow":
			col = Color(0.95, 0.97, 1.0)
			amount = 18
			speed = Vector2(1.0, 3.0)
			size = Vector2(0.05, 0.14)
			m.gravity = Vector3(0, -2.0, 0)
			life = 1.0
			damping = 2.0
		"brick":
			col = Color(0.55, 0.3, 0.22)
			amount = 16
			size = Vector2(0.04, 0.1)
			damping = 2.5
			life = 1.0
		_:
			col = Color(0.62, 0.62, 0.6)
			amount = 16
			size = Vector2(0.04, 0.11)
			damping = 2.5
			life = 1.0
	p.amount = amount
	p.lifetime = life
	m.spread = spread
	m.initial_velocity_min = speed.x
	m.initial_velocity_max = speed.y
	m.damping_min = damping
	m.damping_max = damping * 1.5
	m.scale_min = 1.0
	m.scale_max = 2.0
	var curve := Curve.new()
	curve.add_point(Vector2(0, 0.6))
	curve.add_point(Vector2(0.2, 1.0))
	curve.add_point(Vector2(1, 0.0 if mesh_kind == "quad" else 0.6))
	var ct := CurveTexture.new()
	ct.curve = curve
	m.scale_curve = ct
	m.angle_min = -180.0
	m.angle_max = 180.0
	if mesh_kind == "chip":
		m.angular_velocity_min = -720.0
		m.angular_velocity_max = 720.0
	p.process_material = m
	var mat := StandardMaterial3D.new()
	mat.vertex_color_use_as_albedo = true
	mat.albedo_color = Color(col.r, col.g, col.b, 1.0)
	if mesh_kind == "spark":
		mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		mat.albedo_color = Color(1.0, 0.7, 0.3)
		mat.emission_enabled = true
		mat.emission = Color(1.0, 0.6, 0.2)
		mat.emission_energy_multiplier = 6.0
		mat.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
		var sm := QuadMesh.new()
		sm.size = Vector2(size.x, size.x * 8.0)
		sm.material = mat
		p.draw_pass_1 = sm
		p.transform_align = GPUParticles3D.TRANSFORM_ALIGN_Z_BILLBOARD_Y_TO_VELOCITY
		mat.billboard_mode = BaseMaterial3D.BILLBOARD_DISABLED
	elif mesh_kind == "chip":
		mat.roughness = 0.6 if kind == "wood" else 0.05
		if kind == "glass":
			mat.metallic = 0.4
		var bm := BoxMesh.new()
		bm.size = Vector3(size.x, size.x * 0.35, size.y)
		bm.material = mat
		p.draw_pass_1 = bm
	else:
		mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED if kind == "flesh" else BaseMaterial3D.SHADING_MODE_PER_PIXEL
		mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		mat.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
		mat.billboard_keep_scale = true
		mat.albedo_texture = _puff_tex()
		mat.albedo_color = Color(col.r, col.g, col.b, 0.85)
		mat.roughness = 1.0
		var qm := QuadMesh.new()
		qm.size = Vector2(size.y, size.y)
		qm.material = mat
		p.draw_pass_1 = qm
		m.color = Color(1, 1, 1, 1)
		var grad := Gradient.new()
		grad.set_color(0, Color(1, 1, 1, 0.9))
		grad.set_color(1, Color(1, 1, 1, 0.0))
		var gt := GradientTexture1D.new()
		gt.gradient = grad
		m.color_ramp = gt
	return p


static var _puff: ImageTexture = null


static func _puff_tex() -> ImageTexture:
	if _puff != null:
		return _puff
	var n := 32
	var img := Image.create(n, n, false, Image.FORMAT_RGBA8)
	for y in n:
		for x in n:
			var d: float = Vector2(x - n * 0.5 + 0.5, y - n * 0.5 + 0.5).length() / (n * 0.5)
			var a: float = clampf(1.0 - d, 0.0, 1.0)
			img.set_pixel(x, y, Color(1, 1, 1, a * a))
	_puff = ImageTexture.create_from_image(img)
	return _puff


static func _build_textures() -> void:
	if _hole_tex != null:
		return
	var rng := RandomNumberGenerator.new()
	rng.seed = 1994
	var n := 64
	var img := Image.create(n, n, false, Image.FORMAT_RGBA8)
	img.fill(Color(0, 0, 0, 0))
	var c := Vector2(n * 0.5, n * 0.5)
	# scorched ring + dark core
	for y in n:
		for x in n:
			var d: float = Vector2(x + 0.5, y + 0.5).distance_to(c)
			var a: float = 0.0
			var col := Color(0.02, 0.018, 0.016)
			if d < 4.5:
				a = 1.0
			elif d < 11.0:
				a = 0.75 * (1.0 - (d - 4.5) / 6.5)
				col = Color(0.1, 0.09, 0.08)
			if a > 0.0:
				img.set_pixel(x, y, Color(col.r, col.g, col.b, a))
	# radial cracks
	for k in 9:
		var ang: float = rng.randf() * TAU
		var length: float = rng.randf_range(10.0, 27.0)
		var p := c
		var step := Vector2.from_angle(ang)
		var t: float = 0.0
		while t < length:
			step = step.rotated(rng.randf_range(-0.35, 0.35)).normalized()
			p += step
			t += 1.0
			var ix: int = int(p.x)
			var iy: int = int(p.y)
			if ix < 0 or iy < 0 or ix >= n or iy >= n:
				break
			var a2: float = 0.85 * (1.0 - t / length)
			var old: Color = img.get_pixel(ix, iy)
			img.set_pixel(ix, iy, Color(0.04, 0.035, 0.03, maxf(old.a, a2)))
	img.generate_mipmaps()
	_hole_tex = ImageTexture.create_from_image(img)
	# glass: white star cracks
	var g := Image.create(n, n, false, Image.FORMAT_RGBA8)
	g.fill(Color(0, 0, 0, 0))
	for k in 14:
		var ang2: float = TAU * k / 14.0 + rng.randf_range(-0.2, 0.2)
		var len2: float = rng.randf_range(16.0, 31.0)
		var p2 := c
		var dirv := Vector2.from_angle(ang2)
		var t2: float = 0.0
		while t2 < len2:
			dirv = dirv.rotated(rng.randf_range(-0.12, 0.12)).normalized()
			p2 += dirv
			t2 += 1.0
			var gx: int = int(p2.x)
			var gy: int = int(p2.y)
			if gx < 0 or gy < 0 or gx >= n or gy >= n:
				break
			g.set_pixel(gx, gy, Color(0.95, 0.97, 1.0, 0.9 * (1.0 - t2 / len2)))
	for y in n:
		for x in n:
			if Vector2(x + 0.5, y + 0.5).distance_to(c) < 3.0:
				g.set_pixel(x, y, Color(0.1, 0.1, 0.1, 0.9))
	g.generate_mipmaps()
	_crack_tex = ImageTexture.create_from_image(g)
