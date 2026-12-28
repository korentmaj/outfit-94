class_name FxPack
extends Node3D
## OUTFIT '94 FX pack. One pooled node, static API, nothing allocated per shot.
##
##   FxPack.install(get_tree().current_scene, 2)            # optional; first call of any API also creates it
##   FxPack.impact("wood", hit_pos, hit_normal, shot_dir, collider, is_exit)
##   FxPack.muzzle("tommy", muzzle_marker)                 # muzzle_marker: Node3D at the barrel tip, -Z = shot dir
##   FxPack.eject_shell("tommy", ejection_port_marker, player_velocity)
##   FxPack.gun_smoke(pos, dir, 1.0)                       # muzzle() also does this by itself after a burst
##   FxPack.set_snow(true, 1.0)                            # GPU snow around the active camera, killed under roofs
##   FxPack.breath(mouth_pos, forward) / FxPack.attach_breath(head_node)
##   FxPack.light_shaft(parent, window_pos, floor_pos, 0.7)  # spot + fog volume + dust motes
##   FxPack.setup_fog(world_env.environment, "interior")    # or "exterior"
##   FxPack.set_quality(0 | 1 | 2)                         # low / medium / high, also drives FxPost
## Signal `shell_landed(pos, weapon)` for the casing tinkle sound.

signal shell_landed(pos: Vector3, weapon: String)

const KINDS: Array[String] = ["wood", "concrete", "brick", "drywall", "metal", "glass", "fabric", "snow", "flesh"]
const SLOTS_PER_KIND := 8
const DECAL_CAP := [48, 96, 160]
const AMOUNT_RATIO := [0.5, 0.75, 1.0]
const SHELL_MAX := 64
const SHELL_REST_TIME := 30.0
const SHELL_RADIUS := 0.0058
const SHELL_LEN := 0.0228

## Muzzle rigs per weapon: star size, side flame length/width, light energy/range, visible time, Cutts jets.
const WEAPONS := {
	"tommy": {"star": 0.27, "side_len": 0.30, "side_w": 0.11, "light": 6.0, "range": 7.0, "time": 0.05, "cutts": true},
	"m1911": {"star": 0.17, "side_len": 0.17, "side_w": 0.075, "light": 3.5, "range": 5.0, "time": 0.04, "cutts": false},
	"ak": {"star": 0.24, "side_len": 0.38, "side_w": 0.1, "light": 5.5, "range": 7.0, "time": 0.05, "cutts": false},
	"shotgun": {"star": 0.36, "side_len": 0.42, "side_w": 0.16, "light": 8.0, "range": 8.0, "time": 0.06, "cutts": false},
}

static var _inst: FxPack = null

var quality: int = 2
var _dir: String = ""
var _tex_cache: Dictionary = {}
var _slots: Dictionary = {}       # kind -> Array of Array[GPUParticles3D]
var _slot_aim: Dictionary = {}    # kind -> Array[bool] (true = aim along the ricochet, false = along the normal)
var _slot_i: Dictionary = {}
var _decals: Array[Decal] = []
var _decal_i: int = 0
var _lights: Array[OmniLight3D] = []
var _light_t: PackedFloat32Array = PackedFloat32Array()
var _light_i: int = 0
var _rigs: Dictionary = {}        # "<muzzle node id>:<weapon>" -> rig Dictionary
var _add_mat_star: ShaderMaterial
var _add_mat_side: ShaderMaterial
var _add_mat_spark: ShaderMaterial
# shells
var _shell_mm: MultiMeshInstance3D
var _sh_pos: PackedVector3Array = PackedVector3Array()
var _sh_vel: PackedVector3Array = PackedVector3Array()
var _sh_axis: PackedVector3Array = PackedVector3Array()
var _sh_basis: Array[Basis] = []
var _sh_spin: PackedFloat32Array = PackedFloat32Array()
var _sh_floor: PackedFloat32Array = PackedFloat32Array()
var _sh_age: PackedFloat32Array = PackedFloat32Array()
var _sh_state: PackedInt32Array = PackedInt32Array()   # 0 free, 1 flying, 2 resting
var _sh_bounce: PackedInt32Array = PackedInt32Array()
var _sh_weapon: Array[String] = []
var _sh_i: int = 0
# ambient
var _snow: GPUParticles3D = null
var _snow_col: GPUParticlesCollisionHeightField3D = null
var _snow_on: bool = false
var _breath_pool: Array[GPUParticles3D] = []
var _breath_i: int = 0
var _breathers: Array[Dictionary] = []
var _smoke_pool: Array[GPUParticles3D] = []
var _smoke_i: int = 0
var _shafts: Array[Node3D] = []


# ---------------------------------------------------------------- static API

static func install(root: Node = null, q: int = 2) -> FxPack:
	if _inst != null and is_instance_valid(_inst) and _inst.is_inside_tree():
		return _inst
	if root == null:
		var tree: SceneTree = Engine.get_main_loop() as SceneTree
		if tree == null or tree.current_scene == null:
			return null
		root = tree.current_scene
	var fx := FxPack.new()
	fx.name = "FxPack"
	fx.quality = q
	root.add_child(fx)
	return fx


static func get_pack() -> FxPack:
	return install()


static func impact(surface: String, pos: Vector3, normal: Vector3, dir: Vector3 = Vector3.ZERO,
		collider: Node = null, is_exit: bool = false) -> void:
	var fx: FxPack = install()
	if fx:
		fx._impact(surface, pos, normal, dir, collider, is_exit)


static func muzzle(weapon: String, muzzle_node: Node3D) -> void:
	var fx: FxPack = install()
	if fx and is_instance_valid(muzzle_node):
		fx._muzzle(weapon, muzzle_node)


static func eject_shell(weapon: String, port: Node3D, inherit_velocity: Vector3 = Vector3.ZERO) -> void:
	var fx: FxPack = install()
	if fx and is_instance_valid(port):
		fx._eject(weapon, port.global_transform, inherit_velocity)


static func gun_smoke(pos: Vector3, dir: Vector3, amount: float = 1.0) -> void:
	var fx: FxPack = install()
	if fx:
		fx._smoke(pos, dir, amount)


static func breath(pos: Vector3, forward: Vector3) -> void:
	var fx: FxPack = install()
	if fx:
		fx._breath(pos, forward)


static func attach_breath(head: Node3D, offset: Vector3 = Vector3(0, -0.08, -0.18), interval: float = 3.4) -> void:
	var fx: FxPack = install()
	if fx:
		fx._breathers.append({"node": head, "offset": offset, "interval": interval, "next": randf() * interval})


static func set_snow(on: bool, intensity: float = 1.0) -> void:
	var fx: FxPack = install()
	if fx:
		fx._set_snow(on, intensity)


static func light_shaft(parent: Node, from: Vector3, to: Vector3, radius: float = 0.6,
		color: Color = Color(1.0, 0.86, 0.66), energy: float = 4.0) -> Node3D:
	var fx: FxPack = install()
	return fx._light_shaft(parent, from, to, radius, color, energy) if fx else null


static func setup_fog(env: Environment, preset: String = "interior") -> void:
	if env == null:
		return
	env.volumetric_fog_enabled = true
	env.volumetric_fog_temporal_reprojection_enabled = true
	env.volumetric_fog_temporal_reprojection_amount = 0.9
	if preset == "exterior":
		env.volumetric_fog_density = 0.028
		env.volumetric_fog_albedo = Color(0.82, 0.86, 0.95)
		env.volumetric_fog_emission = Color(0.012, 0.014, 0.022)
		env.volumetric_fog_anisotropy = 0.35
		env.volumetric_fog_length = 64.0
		env.volumetric_fog_ambient_inject = 0.35
		env.volumetric_fog_sky_affect = 0.6
	else:
		env.volumetric_fog_density = 0.016
		env.volumetric_fog_albedo = Color(0.86, 0.8, 0.7)
		env.volumetric_fog_emission = Color(0, 0, 0)
		env.volumetric_fog_anisotropy = 0.62
		env.volumetric_fog_length = 28.0
		env.volumetric_fog_ambient_inject = 0.12
		env.volumetric_fog_sky_affect = 1.0
	env.volumetric_fog_detail_spread = 2.0


static func set_quality(q: int) -> void:
	var fx: FxPack = install()
	if fx:
		fx._apply_quality(clampi(q, 0, 2))
	var post: FxPost = FxPost.get_post()
	if post:
		post.set_quality(q)


static func clear() -> void:
	var fx: FxPack = install()
	if fx:
		for d in fx._decals:
			d.visible = false
		for i in SHELL_MAX:
			fx._sh_state[i] = 0
			fx._shell_mm.multimesh.set_instance_transform(i, Transform3D(Basis().scaled(Vector3.ZERO), Vector3.ZERO))


static func surface_kind(surface: String) -> String:
	match surface:
		"metal_thin", "car_body", "metal_thick", "engine", "metal":
			return "metal"
		"wood", "brick", "drywall", "glass", "fabric", "snow", "flesh", "concrete":
			return surface
	return "concrete"


# ---------------------------------------------------------------- setup

func _ready() -> void:
	_inst = self
	_dir = (get_script() as Script).resource_path.get_base_dir()
	var add_shader: Shader = load(_dir + "/shaders/fx_additive.gdshader")
	_add_mat_star = _additive(add_shader, "muzzle_star.png", Vector2(2, 2), true, Color(1.0, 0.82, 0.55))
	_add_mat_side = _additive(add_shader, "muzzle_side.png", Vector2(1, 1), false, Color(1.0, 0.78, 0.5))
	_add_mat_spark = _additive(add_shader, "spark.png", Vector2(1, 1), false, Color(1.0, 0.62, 0.25))
	for kind in KINDS:
		_build_kind(kind)
	for i in DECAL_CAP[2]:
		var d := Decal.new()
		d.visible = false
		d.upper_fade = 0.3
		d.lower_fade = 0.3
		d.normal_fade = 0.45
		d.distance_fade_enabled = true
		d.distance_fade_begin = 22.0
		d.distance_fade_length = 8.0
		d.cull_mask = 1
		add_child(d)
		_decals.append(d)
	for i in 4:
		var l := OmniLight3D.new()
		l.light_color = Color(1.0, 0.7, 0.35)
		l.omni_range = 2.5
		l.light_energy = 0.0
		l.shadow_enabled = false
		l.visible = false
		add_child(l)
		_lights.append(l)
		_light_t.append(0.0)
	_build_shells()
	for i in 4:
		var b: GPUParticles3D = _puff(Color(0.95, 0.96, 0.98), 9, Vector2(0.06, 0.4), Vector2(0.35, 0.8), 1.8,
				Vector3(0, 0.08, 0), 1.2, 14.0, 0.42)
		b.explosiveness = 0.55
		_breath_pool.append(b)
	for i in 6:
		var s: GPUParticles3D = _puff(Color(0.85, 0.84, 0.82), 18, Vector2(0.05, 0.45), Vector2(0.1, 0.3), 2.4,
				Vector3(0, 0.35, 0), 0.6, 10.0, 0.3)
		s.one_shot = false
		s.explosiveness = 0.0
		var pm: ParticleProcessMaterial = s.process_material as ParticleProcessMaterial
		pm.turbulence_enabled = true
		pm.turbulence_noise_strength = 0.6
		pm.turbulence_noise_scale = 1.5
		pm.turbulence_noise_speed = Vector3(0, 0.4, 0)
		_smoke_pool.append(s)
	_apply_quality(quality)


func _apply_quality(q: int) -> void:
	quality = q
	for i in _decals.size():
		if i >= DECAL_CAP[q]:
			_decals[i].visible = false
	_decal_i = _decal_i % DECAL_CAP[q]
	for kind: String in _slots:
		for slot: Array in _slots[kind]:
			for p: GPUParticles3D in slot:
				p.amount_ratio = AMOUNT_RATIO[q]
	if _snow:
		_snow.amount_ratio = AMOUNT_RATIO[q]
		_snow_col.visible = q >= 1
	for s in _shafts:
		if is_instance_valid(s):
			var spot: SpotLight3D = s.get_node("Spot") as SpotLight3D
			spot.shadow_enabled = q >= 1
	var size: int = [32, 48, 64][q]
	RenderingServer.environment_set_volumetric_fog_volume_size(size, size)


func _tex(file: String) -> Texture2D:
	if not _tex_cache.has(file):
		_tex_cache[file] = load(_dir + "/textures/" + file)
	return _tex_cache[file]


func _additive(sh: Shader, file: String, cells: Vector2, bb: bool, tint: Color) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = sh
	m.set_shader_parameter("tex", _tex(file))
	m.set_shader_parameter("atlas_cells", cells)
	m.set_shader_parameter("billboard", bb)
	m.set_shader_parameter("tint", tint)
	return m


# ---------------------------------------------------------------- particle builders

func _base(amount: int, life: float) -> GPUParticles3D:
	var p := GPUParticles3D.new()
	p.one_shot = true
	p.emitting = false
	p.amount = amount
	p.lifetime = life
	p.explosiveness = 0.92
	p.randomness = 0.3
	p.local_coords = false
	p.fixed_fps = 0
	p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	p.visibility_aabb = AABB(Vector3(-3, -3, -3), Vector3(6, 6, 6))
	add_child(p)
	return p


func _ramp(points: Array) -> GradientTexture1D:
	var g := Gradient.new()
	var offs := PackedFloat32Array()
	var cols := PackedColorArray()
	for pt: Array in points:
		offs.append(pt[0])
		cols.append(pt[1])
	g.offsets = offs
	g.colors = cols
	var t := GradientTexture1D.new()
	t.gradient = g
	return t


func _curve(points: Array) -> CurveTexture:
	var c := Curve.new()
	for pt: Vector2 in points:
		c.add_point(pt)
	var t := CurveTexture.new()
	t.curve = c
	return t


## Soft lit smoke/dust puffs from the 2x2 puff atlas.
func _puff(col: Color, amount: int, size: Vector2, speed: Vector2, life: float, gravity: Vector3,
		damping: float, spread: float, alpha: float, shaded: bool = true) -> GPUParticles3D:
	var p: GPUParticles3D = _base(amount, life)
	var m := ParticleProcessMaterial.new()
	m.direction = Vector3(0, 1, 0)
	m.spread = spread
	m.initial_velocity_min = speed.x
	m.initial_velocity_max = speed.y
	m.gravity = gravity
	m.damping_min = damping
	m.damping_max = damping * 1.6
	m.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
	m.emission_sphere_radius = 0.02
	m.angle_min = -180.0
	m.angle_max = 180.0
	m.angular_velocity_min = -40.0
	m.angular_velocity_max = 40.0
	m.scale_min = maxf(size.x / size.y, 0.45)
	m.scale_max = 1.0
	m.scale_curve = _curve([Vector2(0, 0.35), Vector2(0.25, 0.8), Vector2(1, 1.0)])
	m.anim_offset_max = 1.0
	m.color = col
	m.color_ramp = _ramp([[0.0, Color(1, 1, 1, alpha)], [0.15, Color(1, 1, 1, alpha)], [1.0, Color(1, 1, 1, 0)]])
	p.process_material = m
	var mat := StandardMaterial3D.new()
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_PER_PIXEL if shaded else BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.vertex_color_use_as_albedo = true
	mat.albedo_texture = _tex("puff_atlas.png")
	mat.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	mat.billboard_keep_scale = true
	mat.particles_anim_h_frames = 2
	mat.particles_anim_v_frames = 2
	mat.particles_anim_loop = false
	mat.roughness = 1.0
	mat.disable_receive_shadows = true
	mat.proximity_fade_enabled = true
	mat.proximity_fade_distance = 0.03
	var q := QuadMesh.new()
	q.size = Vector2(size.y, size.y)
	q.material = mat
	p.draw_pass_1 = q
	return p


## Solid debris: chips, splinters, shards, clumps, droplets.
func _chips(col: Color, amount: int, size: Vector3, speed: Vector2, life: float, spread: float,
		rough: float, metal: float, alpha: float = 1.0, prism: bool = false, gravity: float = -9.8) -> GPUParticles3D:
	var p: GPUParticles3D = _base(amount, life)
	var m := ParticleProcessMaterial.new()
	m.direction = Vector3(0, 1, 0)
	m.spread = spread
	m.initial_velocity_min = speed.x
	m.initial_velocity_max = speed.y
	m.gravity = Vector3(0, gravity, 0)
	m.damping_min = 0.4
	m.damping_max = 1.2
	m.particle_flag_rotate_y = true
	m.angle_min = -180.0
	m.angle_max = 180.0
	m.angular_velocity_min = -900.0
	m.angular_velocity_max = 900.0
	m.scale_min = 0.5
	m.scale_max = 1.3
	m.scale_curve = _curve([Vector2(0, 1), Vector2(0.8, 1), Vector2(1, 0)])
	p.process_material = m
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(col.r, col.g, col.b, alpha)
	mat.roughness = rough
	mat.metallic = metal
	if alpha < 1.0:
		mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		mat.metallic_specular = 1.0
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	var mesh: PrimitiveMesh
	if prism:
		var pm := PrismMesh.new()
		pm.size = size
		mesh = pm
	else:
		var bm := BoxMesh.new()
		bm.size = size
		mesh = bm
	mesh.material = mat
	p.draw_pass_1 = mesh
	return p


## Velocity-aligned additive HDR streaks.
func _sparks(amount: int, speed: Vector2, life: float, length: float, spread: float) -> GPUParticles3D:
	var p: GPUParticles3D = _base(amount, life)
	p.explosiveness = 1.0
	p.transform_align = GPUParticles3D.TRANSFORM_ALIGN_Z_BILLBOARD_Y_TO_VELOCITY
	var m := ParticleProcessMaterial.new()
	m.direction = Vector3(0, 1, 0)
	m.spread = spread
	m.initial_velocity_min = speed.x
	m.initial_velocity_max = speed.y
	m.gravity = Vector3(0, -9.8, 0)
	m.damping_min = 1.0
	m.damping_max = 3.0
	m.scale_min = 0.5
	m.scale_max = 1.2
	m.scale_curve = _curve([Vector2(0, 1), Vector2(1, 0.2)])
	m.color_ramp = _ramp([[0.0, Color(1, 1, 0.9, 1)], [0.4, Color(1, 0.7, 0.35, 1)], [1.0, Color(0.8, 0.25, 0.05, 0)]])
	p.process_material = m
	var q := QuadMesh.new()
	q.size = Vector2(length * 0.12, length)
	q.material = _add_mat_spark
	p.draw_pass_1 = q
	p.set_instance_shader_parameter("energy", 7.0)
	return p


# ---------------------------------------------------------------- impact profiles

func _build_kind(kind: String) -> void:
	var slots: Array = []
	var aims: Array[bool] = []
	for s in SLOTS_PER_KIND:
		var layers: Array[GPUParticles3D] = []
		aims = []
		match kind:
			"wood":
				layers.append(_puff(Color(0.6, 0.48, 0.34), 8, Vector2(0.06, 0.28), Vector2(0.4, 1.6), 1.5, Vector3(0, -0.4, 0), 2.5, 30.0, 0.75))
				layers.append(_chips(Color(0.72, 0.55, 0.36), 10, Vector3(0.004, 0.004, 0.035), Vector2(2.0, 5.0), 1.3, 40.0, 0.8, 0.0))
				layers.append(_chips(Color(0.45, 0.32, 0.2), 6, Vector3(0.008, 0.003, 0.012), Vector2(1.5, 3.5), 1.1, 55.0, 0.9, 0.0))
				aims = [false, true, false]
			"concrete", "brick", "drywall":
				var dust: Color = {"concrete": Color(0.66, 0.65, 0.62), "brick": Color(0.66, 0.46, 0.36), "drywall": Color(0.9, 0.89, 0.86)}[kind]
				var chip: Color = {"concrete": Color(0.5, 0.5, 0.48), "brick": Color(0.55, 0.28, 0.2), "drywall": Color(0.88, 0.87, 0.84)}[kind]
				layers.append(_puff(dust, 12, Vector2(0.08, 0.44), Vector2(0.6, 2.4), 2.0, Vector3(0, -0.35, 0), 3.0, 28.0, 0.85))
				layers.append(_puff(dust * 0.9, 5, Vector2(0.03, 0.12), Vector2(2.5, 5.0), 0.6, Vector3(0, -1.0, 0), 5.0, 12.0, 0.7))
				layers.append(_chips(chip, 10, Vector3(0.008, 0.006, 0.01), Vector2(2.0, 5.5), 1.2, 45.0, 0.95, 0.0))
				aims = [false, true, false]
			"metal":
				layers.append(_sparks(22, Vector2(3.0, 10.0), 0.35, 0.09, 38.0))
				layers.append(_sparks(8, Vector2(1.0, 3.5), 0.6, 0.05, 80.0))
				layers.append(_puff(Color(0.4, 0.39, 0.38), 3, Vector2(0.04, 0.16), Vector2(0.3, 0.8), 1.0, Vector3(0, 0.2, 0), 2.0, 25.0, 0.35))
				aims = [true, false, false]
			"glass":
				layers.append(_chips(Color(0.82, 0.92, 0.95), 16, Vector3(0.022, 0.002, 0.03), Vector2(1.2, 4.0), 1.4, 50.0, 0.03, 0.3, 0.55, true))
				layers.append(_chips(Color(0.9, 0.96, 1.0), 14, Vector3(0.006, 0.002, 0.008), Vector2(2.0, 5.0), 0.9, 35.0, 0.02, 0.6, 0.7))
				layers.append(_puff(Color(0.9, 0.93, 0.95), 3, Vector2(0.03, 0.12), Vector2(0.5, 1.2), 0.7, Vector3(0, -0.5, 0), 3.0, 25.0, 0.25))
				aims = [true, false, false]
			"fabric":
				var fl: GPUParticles3D = _chips(Color(0.86, 0.83, 0.76), 14, Vector3(0.012, 0.012, 0.001), Vector2(0.4, 1.4), 2.4, 50.0, 1.0, 0.0, 0.95, false, -0.5)
				var flm: ParticleProcessMaterial = fl.process_material as ParticleProcessMaterial
				flm.damping_min = 2.0
				flm.damping_max = 3.0
				flm.turbulence_enabled = true
				flm.turbulence_noise_strength = 0.4
				flm.turbulence_noise_scale = 0.8
				flm.angular_velocity_min = -200.0
				flm.angular_velocity_max = 200.0
				layers.append(fl)
				layers.append(_puff(Color(0.75, 0.72, 0.66), 4, Vector2(0.03, 0.12), Vector2(0.3, 0.9), 0.9, Vector3(0, -0.2, 0), 3.0, 30.0, 0.35))
				aims = [false, false]
			"snow":
				layers.append(_puff(Color(0.95, 0.97, 1.0), 14, Vector2(0.08, 0.4), Vector2(1.0, 3.2), 1.4, Vector3(0, -2.0, 0), 2.5, 32.0, 0.95))
				layers.append(_chips(Color(0.93, 0.95, 0.98), 10, Vector3(0.018, 0.014, 0.018), Vector2(1.5, 3.5), 1.0, 30.0, 0.7, 0.0))
				aims = [false, false]
			"flesh":
				# a quick dark-red mist, no chunks, no decal: readable hit feedback without gore
				layers.append(_puff(Color(0.42, 0.03, 0.03), 10, Vector2(0.06, 0.24), Vector2(0.5, 1.8), 0.5, Vector3(0, -1.5, 0), 3.5, 40.0, 0.8))
				layers.append(_chips(Color(0.25, 0.01, 0.01), 8, Vector3(0.006, 0.006, 0.006), Vector2(1.0, 3.0), 0.5, 35.0, 0.35, 0.0))
				aims = [true, true]
		slots.append(layers)
	_slots[kind] = slots
	_slot_aim[kind] = aims
	_slot_i[kind] = 0


func _impact(surface: String, pos: Vector3, normal: Vector3, dir: Vector3, collider: Node, is_exit: bool) -> void:
	var kind: String = surface_kind(surface)
	var n: Vector3 = normal.normalized() if normal.length_squared() > 0.0001 else -dir.normalized()
	if n.length_squared() < 0.0001:
		n = Vector3.UP
	var d: Vector3 = dir.normalized() if dir.length_squared() > 0.0001 else -n
	var ricochet: Vector3 = (d - 2.0 * d.dot(n) * n).normalized()
	var aim_r: Vector3 = (ricochet + n * 0.6).normalized()
	if is_exit or kind == "flesh":
		aim_r = (d + n * 0.3).normalized() if is_exit else (n * 0.7 - d * 0.3).normalized()
	var slots: Array = _slots[kind]
	var si: int = _slot_i[kind]
	_slot_i[kind] = (si + 1) % slots.size()
	var layers: Array = slots[si]
	var aims: Array = _slot_aim[kind]
	for i in layers.size():
		var p: GPUParticles3D = layers[i]
		var up: Vector3 = aim_r if aims[i] else n
		p.global_transform = Transform3D(_basis_y(up), pos + n * 0.015)
		p.restart()
	if kind == "metal":
		_flash_light(pos + n * 0.08, 1.6)
	if kind != "flesh":
		_place_decal(kind, pos, n, collider, is_exit)


func _place_decal(kind: String, pos: Vector3, n: Vector3, collider: Node, is_exit: bool) -> void:
	var cap: int = DECAL_CAP[quality]
	var di: int = _decal_i
	_decal_i = (_decal_i + 1) % cap
	var dec: Decal = _decals[di]
	if not is_instance_valid(dec):
		# its old host (a car door, a body) was freed together with it
		dec = Decal.new()
		dec.upper_fade = 0.3
		dec.lower_fade = 0.3
		dec.normal_fade = 0.45
		dec.distance_fade_enabled = true
		dec.distance_fade_begin = 22.0
		dec.distance_fade_length = 8.0
		add_child(dec)
		_decals[di] = dec
	var v: int = randi() % 2
	dec.texture_albedo = _tex("decal_%s_%d.png" % [kind, v])
	dec.texture_normal = _tex("decal_%s_%d_n.png" % [kind, v])
	var s: float = {"wood": 0.11, "concrete": 0.13, "brick": 0.14, "drywall": 0.12, "metal": 0.07,
			"glass": 0.26, "fabric": 0.06, "snow": 0.16}[kind]
	s *= randf_range(0.85, 1.15) * (1.35 if is_exit else 1.0)
	dec.size = Vector3(s, 0.1, s)
	dec.albedo_mix = 1.0
	dec.modulate = Color(1, 1, 1, 1)
	var b: Basis = _basis_y(n).rotated(n, randf() * TAU)
	# moving or dynamic colliders (car doors, bodies): stick to them
	var host: Node = self
	if collider is Node3D and not (collider is StaticBody3D) and not (collider is CSGShape3D):
		host = collider
	if dec.get_parent() != host:
		dec.get_parent().remove_child(dec)
		host.add_child(dec)
	dec.global_transform = Transform3D(b, pos)
	dec.visible = true


func _flash_light(pos: Vector3, energy: float) -> void:
	var l: OmniLight3D = _lights[_light_i]
	_light_t[_light_i] = 0.07
	_light_i = (_light_i + 1) % _lights.size()
	l.global_position = pos
	l.light_energy = energy
	l.visible = true


static func _basis_y(y: Vector3) -> Basis:
	var ref: Vector3 = Vector3.FORWARD if absf(y.dot(Vector3.FORWARD)) < 0.95 else Vector3.RIGHT
	var x: Vector3 = ref.cross(y).normalized()
	var z: Vector3 = x.cross(y).normalized()
	return Basis(x, y, z)


# ---------------------------------------------------------------- muzzle flash

func _muzzle(weapon: String, node: Node3D) -> void:
	var id: String = "%d:%s" % [node.get_instance_id(), weapon]
	var rig: Dictionary = _rigs.get(id, {})
	if rig.is_empty() or not is_instance_valid(rig["root"]):
		rig = _build_rig(weapon, node)
		_rigs[id] = rig
	var cfg: Dictionary = WEAPONS.get(weapon, WEAPONS["tommy"])
	var root: Node3D = rig["root"]
	root.visible = true
	rig["t"] = cfg["time"] * randf_range(0.8, 1.2)
	rig["t0"] = rig["t"]
	rig["heat"] = float(rig["heat"]) + 1.0
	rig["idle"] = 0.0
	var star: MeshInstance3D = rig["star"]
	var sc: float = randf_range(0.75, 1.2)
	star.transform = Transform3D(Basis(Vector3.FORWARD, randf() * TAU).scaled(Vector3(sc, sc, sc)), Vector3(0, 0, -0.02))
	star.set_instance_shader_parameter("cell", float(randi() % 4))
	star.set_instance_shader_parameter("energy", randf_range(3.0, 5.0))
	for side: MeshInstance3D in rig["sides"]:
		var ls: float = randf_range(0.6, 1.15)
		side.scale = Vector3(randf_range(0.8, 1.2), ls, 1.0)
		side.set_instance_shader_parameter("energy", randf_range(4.0, 6.5))
	for jet: MeshInstance3D in rig["jets"]:
		jet.scale = Vector3(1.0, randf_range(0.6, 1.2), 1.0)
	var light: OmniLight3D = rig["light"]
	light.light_energy = cfg["light"] * randf_range(0.85, 1.15)
	light.visible = true


func _build_rig(weapon: String, node: Node3D) -> Dictionary:
	var cfg: Dictionary = WEAPONS.get(weapon, WEAPONS["tommy"])
	var root := Node3D.new()
	root.name = "FxMuzzle"
	node.add_child(root)
	var star := MeshInstance3D.new()
	var q := QuadMesh.new()
	q.size = Vector2(cfg["star"], cfg["star"])
	q.material = _add_mat_star
	star.mesh = q
	star.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(star)
	var sides: Array[MeshInstance3D] = []
	for i in 2:
		# a pivot lies the flame quad along -Z (shot direction); two crossed planes read from any side
		var pivot := Node3D.new()
		pivot.basis = Basis(Vector3.RIGHT, -PI * 0.5) * Basis(Vector3.UP, PI * 0.5 * i)
		root.add_child(pivot)
		var side := MeshInstance3D.new()
		var sq := QuadMesh.new()
		sq.size = Vector2(cfg["side_w"], cfg["side_len"])
		sq.center_offset = Vector3(0, cfg["side_len"] * 0.5, 0)
		sq.material = _add_mat_side
		side.mesh = sq
		side.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		pivot.add_child(side)
		sides.append(side)
	var jets: Array[MeshInstance3D] = []
	if cfg["cutts"]:
		# Cutts compensator vents gas straight up through slots on top of the Thompson's muzzle
		for i in 2:
			var jp := Node3D.new()
			jp.position = Vector3(0, 0.01, 0.012 + 0.014 * i)
			jp.rotation = Vector3(0, PI * 0.5 * i, 0)
			root.add_child(jp)
			var jet := MeshInstance3D.new()
			var jq := QuadMesh.new()
			jq.size = Vector2(0.035, 0.09)
			jq.center_offset = Vector3(0, 0.045, 0)
			jq.material = _add_mat_side
			jet.mesh = jq
			jet.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			jet.set_instance_shader_parameter("energy", 2.0)
			jp.add_child(jet)
			jets.append(jet)
	var light := OmniLight3D.new()
	light.light_color = Color(1.0, 0.72, 0.42)
	light.omni_range = cfg["range"]
	light.omni_attenuation = 1.4
	light.shadow_enabled = false
	light.light_volumetric_fog_energy = 2.5
	light.position = Vector3(0, 0, -0.08)
	root.add_child(light)
	var smoke: GPUParticles3D = _puff(Color(0.85, 0.84, 0.82), 24, Vector2(0.04, 0.32), Vector2(0.05, 0.25), 2.2,
			Vector3(0, 0.3, 0), 0.6, 12.0, 0.32)
	remove_child(smoke)
	smoke.one_shot = false
	smoke.explosiveness = 0.0
	var pm: ParticleProcessMaterial = smoke.process_material as ParticleProcessMaterial
	pm.turbulence_enabled = true
	pm.turbulence_noise_strength = 0.5
	pm.turbulence_noise_scale = 1.2
	pm.turbulence_noise_speed = Vector3(0, 0.5, 0)
	root.add_child(smoke)
	root.visible = false
	return {"root": root, "star": star, "sides": sides, "jets": jets, "light": light, "smoke": smoke,
			"t": 0.0, "t0": 0.05, "heat": 0.0, "idle": 0.0, "smoke_t": 0.0}


func _update_rigs(delta: float) -> void:
	for id: String in _rigs.keys():
		var rig: Dictionary = _rigs[id]
		if not is_instance_valid(rig["root"]):
			_rigs.erase(id)
			continue
		var root: Node3D = rig["root"]
		var smoke: GPUParticles3D = rig["smoke"]
		rig["t"] = float(rig["t"]) - delta
		var k: float = clampf(float(rig["t"]) / float(rig["t0"]), 0.0, 1.0)
		var light: OmniLight3D = rig["light"]
		var star: MeshInstance3D = rig["star"]
		var flash_on: bool = float(rig["t"]) > 0.0
		star.visible = flash_on
		for s: MeshInstance3D in rig["sides"]:
			s.visible = flash_on
		for j: MeshInstance3D in rig["jets"]:
			j.visible = flash_on
		light.light_energy *= k
		light.visible = flash_on
		rig["idle"] = float(rig["idle"]) + delta
		# after a burst (>= 4 shots, then 0.12 s of quiet) the barrel smokes for a moment
		if float(rig["heat"]) >= 4.0 and float(rig["idle"]) > 0.12:
			rig["smoke_t"] = clampf(float(rig["heat"]) * 0.08, 0.5, 2.0)
			rig["heat"] = 0.0
			smoke.emitting = true
		elif float(rig["idle"]) > 0.4:
			rig["heat"] = 0.0
		if float(rig["smoke_t"]) > 0.0:
			rig["smoke_t"] = float(rig["smoke_t"]) - delta
			if float(rig["smoke_t"]) <= 0.0:
				smoke.emitting = false
		root.visible = flash_on or smoke.emitting or float(rig["idle"]) < 2.5


# ---------------------------------------------------------------- shell casings (one MultiMesh, CPU-integrated)

func _build_shells() -> void:
	var mesh := CylinderMesh.new()
	mesh.top_radius = SHELL_RADIUS
	mesh.bottom_radius = SHELL_RADIUS
	mesh.height = SHELL_LEN
	mesh.radial_segments = 10
	mesh.rings = 1
	var brass := StandardMaterial3D.new()
	brass.albedo_color = Color(0.83, 0.6, 0.27)
	brass.metallic = 1.0
	brass.roughness = 0.26
	brass.metallic_specular = 0.6
	mesh.material = brass
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = mesh
	mm.instance_count = SHELL_MAX
	_shell_mm = MultiMeshInstance3D.new()
	_shell_mm.name = "Shells"
	_shell_mm.multimesh = mm
	_shell_mm.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_shell_mm)
	for i in SHELL_MAX:
		_sh_pos.append(Vector3.ZERO)
		_sh_vel.append(Vector3.ZERO)
		_sh_axis.append(Vector3.UP)
		_sh_basis.append(Basis())
		_sh_spin.append(0.0)
		_sh_floor.append(0.0)
		_sh_age.append(0.0)
		_sh_state.append(0)
		_sh_bounce.append(0)
		_sh_weapon.append("")
		mm.set_instance_transform(i, Transform3D(Basis().scaled(Vector3.ZERO), Vector3.ZERO))
	_shell_mm.custom_aabb = AABB(Vector3(-5000, -5000, -5000), Vector3(10000, 10000, 10000))


func _eject(weapon: String, port: Transform3D, inherit: Vector3) -> void:
	var i: int = _sh_i
	_sh_i = (_sh_i + 1) % SHELL_MAX
	var b: Basis = port.basis.orthonormalized()
	var right: Vector3 = b.x
	var up: Vector3 = b.y
	var back: Vector3 = b.z
	var v: Vector3 = right * randf_range(1.6, 2.6) + up * randf_range(1.0, 1.9) + back * randf_range(0.0, 0.5)
	_sh_pos[i] = port.origin
	_sh_vel[i] = v + inherit
	_sh_axis[i] = (up + Vector3(randf() - 0.5, randf() - 0.5, randf() - 0.5) * 0.6).normalized()
	_sh_spin[i] = randf_range(18.0, 34.0)
	_sh_basis[i] = Basis(b.z, b.x, b.y)  # cylinder axis (Y) along the barrel
	_sh_state[i] = 1
	_sh_age[i] = 0.0
	_sh_bounce[i] = 0
	_sh_weapon[i] = weapon
	var floor_y: float = port.origin.y - 1.6
	var space: PhysicsDirectSpaceState3D = get_world_3d().direct_space_state
	var q := PhysicsRayQueryParameters3D.create(port.origin, port.origin + Vector3.DOWN * 4.0, 1)
	var hit: Dictionary = space.intersect_ray(q)
	if not hit.is_empty():
		floor_y = (hit["position"] as Vector3).y
	_sh_floor[i] = floor_y


func _update_shells(delta: float) -> void:
	var mm: MultiMesh = _shell_mm.multimesh
	for i in SHELL_MAX:
		var st: int = _sh_state[i]
		if st == 0:
			continue
		_sh_age[i] += delta
		if st == 2:
			if _sh_age[i] > SHELL_REST_TIME:
				_sh_state[i] = 0
				mm.set_instance_transform(i, Transform3D(Basis().scaled(Vector3.ZERO), Vector3.ZERO))
			continue
		var v: Vector3 = _sh_vel[i]
		v.y -= 9.8 * delta
		var p: Vector3 = _sh_pos[i] + v * delta
		var bs: Basis = _sh_basis[i].rotated(_sh_axis[i], _sh_spin[i] * delta)
		var ground: float = _sh_floor[i] + SHELL_RADIUS
		if p.y <= ground and v.y < 0.0:
			p.y = ground
			if _sh_bounce[i] == 0:
				shell_landed.emit(p, _sh_weapon[i])
			if absf(v.y) < 0.7 or _sh_bounce[i] >= 2:
				# settle on its side, random heading; the case rolls a few cm
				_sh_state[i] = 2
				_sh_age[i] = 0.0
				bs = Basis.from_euler(Vector3(PI * 0.5, randf() * TAU, 0.0))
				p += Vector3(v.x, 0.0, v.z) * 0.04
			else:
				v.y = -v.y * 0.32
				v.x *= 0.55
				v.z *= 0.55
				_sh_spin[i] *= 0.6
				_sh_axis[i] = Vector3(randf() - 0.5, randf() - 0.5, randf() - 0.5).normalized()
				_sh_bounce[i] += 1
		_sh_vel[i] = v
		_sh_pos[i] = p
		_sh_basis[i] = bs
		mm.set_instance_transform(i, Transform3D(bs, p))


# ---------------------------------------------------------------- snow, breath, smoke, light shafts

func _set_snow(on: bool, intensity: float) -> void:
	_snow_on = on
	if _snow == null:
		_snow = GPUParticles3D.new()
		_snow.name = "Snow"
		_snow.amount = 7000
		_snow.lifetime = 9.0
		_snow.preprocess = 9.0
		_snow.local_coords = false
		_snow.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_snow.visibility_aabb = AABB(Vector3(-20, -24, -20), Vector3(40, 30, 40))
		var m := ParticleProcessMaterial.new()
		m.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
		m.emission_box_extents = Vector3(11, 0.5, 11)
		m.direction = Vector3(0.3, -1, 0.1)
		m.spread = 15.0
		m.initial_velocity_min = 0.6
		m.initial_velocity_max = 1.2
		m.gravity = Vector3(0.15, -0.9, 0.05)
		m.damping_min = 0.2
		m.damping_max = 0.4
		m.turbulence_enabled = true
		m.turbulence_noise_strength = 0.35
		m.turbulence_noise_scale = 6.0
		m.turbulence_noise_speed = Vector3(0.2, 0, 0.1)
		m.turbulence_influence_min = 0.05
		m.turbulence_influence_max = 0.15
		m.scale_min = 0.5
		m.scale_max = 1.4
		m.collision_mode = ParticleProcessMaterial.COLLISION_HIDE_ON_CONTACT
		m.collision_use_scale = true
		_snow.process_material = m
		var mat := StandardMaterial3D.new()
		mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		mat.albedo_texture = _tex("flake.png")
		mat.albedo_color = Color(0.95, 0.97, 1.0, 0.9)
		mat.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
		mat.billboard_keep_scale = true
		mat.roughness = 1.0
		mat.disable_receive_shadows = true
		# a touch of emission so flakes read against the night sky away from lamps
		mat.emission_enabled = true
		mat.emission = Color(0.3, 0.32, 0.36)
		var q := QuadMesh.new()
		q.size = Vector2(0.055, 0.055)
		q.material = mat
		_snow.draw_pass_1 = q
		add_child(_snow)
		_snow_col = GPUParticlesCollisionHeightField3D.new()
		_snow_col.name = "SnowRoofs"
		_snow_col.size = Vector3(44, 40, 44)
		_snow_col.resolution = GPUParticlesCollisionHeightField3D.RESOLUTION_256
		_snow_col.update_mode = GPUParticlesCollisionHeightField3D.UPDATE_MODE_WHEN_MOVED
		_snow_col.follow_camera_enabled = true
		add_child(_snow_col)
		_apply_quality(quality)
	_snow.emitting = on
	_snow.visible = on
	_snow.speed_scale = 1.0
	_snow.amount_ratio = clampf(intensity, 0.05, 1.0) * AMOUNT_RATIO[quality]


func _breath(pos: Vector3, forward: Vector3) -> void:
	var p: GPUParticles3D = _breath_pool[_breath_i]
	_breath_i = (_breath_i + 1) % _breath_pool.size()
	var f: Vector3 = forward.normalized() if forward.length_squared() > 0.0001 else Vector3.FORWARD
	p.global_transform = Transform3D(_basis_y((f + Vector3.DOWN * 0.25).normalized()), pos)
	p.restart()


func _smoke(pos: Vector3, dir: Vector3, amount: float) -> void:
	var p: GPUParticles3D = _smoke_pool[_smoke_i]
	_smoke_i = (_smoke_i + 1) % _smoke_pool.size()
	var d: Vector3 = dir.normalized() if dir.length_squared() > 0.0001 else Vector3.UP
	p.global_transform = Transform3D(_basis_y((d * 0.3 + Vector3.UP).normalized()), pos)
	p.amount_ratio = clampf(amount, 0.1, 1.0)
	p.emitting = true
	p.set_meta("stop_at", Time.get_ticks_msec() + int(900.0 * clampf(amount, 0.3, 2.0)))


func _light_shaft(parent: Node, from: Vector3, to: Vector3, radius: float, color: Color, energy: float) -> Node3D:
	var root := Node3D.new()
	root.name = "LightShaft"
	parent.add_child(root)
	var axis: Vector3 = to - from
	var length: float = maxf(axis.length(), 0.5)
	root.global_transform = Transform3D(Basis.looking_at(axis.normalized(), Vector3.UP if absf(axis.normalized().y) < 0.98 else Vector3.FORWARD), from)
	var spot := SpotLight3D.new()
	spot.name = "Spot"
	spot.light_color = color
	spot.light_energy = energy
	spot.spot_range = length * 1.4
	spot.spot_angle = clampf(rad_to_deg(atan(radius / length)) * 1.5, 4.0, 60.0)
	spot.spot_angle_attenuation = 0.6
	spot.light_volumetric_fog_energy = 14.0
	spot.shadow_enabled = quality >= 1
	spot.shadow_blur = 0.6
	root.add_child(spot)
	var fog := FogVolume.new()
	fog.shape = RenderingServer.FOG_VOLUME_SHAPE_CYLINDER
	fog.size = Vector3(radius * 2.2, length, radius * 2.2)
	fog.rotation = Vector3(PI * 0.5, 0, 0)  # cylinder axis (Y) along the shaft (-Z)
	fog.position = Vector3(0, 0, -length * 0.5)
	var fm := FogMaterial.new()
	fm.density = 0.35
	fm.albedo = Color(0.9, 0.84, 0.74)
	fm.edge_fade = 0.7
	fog.material = fm
	root.add_child(fog)
	var motes := GPUParticles3D.new()
	motes.name = "Motes"
	motes.amount = [40, 90, 160][quality]
	motes.lifetime = 12.0
	motes.preprocess = 12.0
	motes.local_coords = true
	motes.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	motes.position = Vector3(0, 0, -length * 0.5)
	motes.visibility_aabb = AABB(Vector3(-radius * 2, -radius * 2, -length), Vector3(radius * 4, radius * 4, length * 2))
	var mm := ParticleProcessMaterial.new()
	mm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	mm.emission_box_extents = Vector3(radius, radius, length * 0.5)
	mm.gravity = Vector3(0, -0.004, 0)
	mm.initial_velocity_min = 0.0
	mm.initial_velocity_max = 0.02
	mm.spread = 180.0
	mm.turbulence_enabled = true
	mm.turbulence_noise_strength = 0.08
	mm.turbulence_noise_scale = 2.0
	mm.turbulence_noise_speed = Vector3(0.02, 0.01, 0.02)
	mm.scale_min = 0.4
	mm.scale_max = 1.0
	mm.color_ramp = _ramp([[0.0, Color(1, 1, 1, 0)], [0.2, Color(1, 1, 1, 1)], [0.8, Color(1, 1, 1, 1)], [1.0, Color(1, 1, 1, 0)]])
	motes.process_material = mm
	var mat := StandardMaterial3D.new()
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.vertex_color_use_as_albedo = true
	mat.albedo_texture = _tex("dot.png")
	mat.albedo_color = Color(1.0, 0.95, 0.85, 0.9)
	mat.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	mat.roughness = 1.0
	mat.backlight_enabled = true
	mat.backlight = Color(0.8, 0.75, 0.65)
	var q := QuadMesh.new()
	q.size = Vector2(0.006, 0.006)
	q.material = mat
	motes.draw_pass_1 = q
	root.add_child(motes)
	_shafts.append(root)
	return root


# ---------------------------------------------------------------- per frame

func _process(delta: float) -> void:
	_update_rigs(delta)
	_update_shells(delta)
	for i in _lights.size():
		if _light_t[i] > 0.0:
			_light_t[i] -= delta
			_lights[i].light_energy *= 0.6
			if _light_t[i] <= 0.0:
				_lights[i].visible = false
	var now: int = Time.get_ticks_msec()
	for s in _smoke_pool:
		if s.emitting and now > int(s.get_meta("stop_at", 0)):
			s.emitting = false
	if _snow_on and _snow:
		var cam: Camera3D = get_viewport().get_camera_3d()
		if cam:
			var fwd: Vector3 = -cam.global_transform.basis.z
			fwd.y = 0.0
			_snow.global_position = cam.global_position + Vector3(0, 7.0, 0) + fwd.normalized() * 6.0
	var t: float = float(now) / 1000.0
	for i in range(_breathers.size() - 1, -1, -1):
		var b: Dictionary = _breathers[i]
		var n: Node3D = b["node"] as Node3D
		if not is_instance_valid(n):
			_breathers.remove_at(i)
			continue
		if t >= float(b["next"]):
			b["next"] = t + float(b["interval"]) * randf_range(0.8, 1.2)
			var xf: Transform3D = n.global_transform
			_breath(xf * (b["offset"] as Vector3), -xf.basis.z)


func _exit_tree() -> void:
	if _inst == self:
		_inst = null
