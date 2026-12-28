class_name Look
extends Node
## OUTFIT '94 v2 global look: ONE realistic style + ONE film grade over everything.
## Owns: Environment (AgX tonemap, 3D LUT "1994 night stock", bloom + lens dirt, GI, SSAO, SSR, volumetric fog),
## moon light, graphics quality presets, cutscene DOF and the wet-street / snow-ledge decal dressing.
## The film pass on top (grain, vignette, edge aberration, optional VHS) is PostFx (scripts/fx/post_fx.gd).
##
##   Look.make_environment() -> Environment          # level._environment() uses it
##   Look.setup_moon(moon: DirectionalLight3D)
##   Look.attach(level)                              # one call in level.gd; adds the Look node (dressing + live settings)
##   Look.apply_quality(preset: String, opts: Dictionary)   # "low" | "medium" | "high" | "ultra" | "custom"; opts = Game.settings
##   Look.dof(focus_m: float, amount := 0.12, near := true) # cutscene depth of field (story); Look.dof_off()
##   Look.lut_texture(strength := 1.0) -> Texture3D  # the film LUT (PostFx blends it by the "grade" setting)

const LUT_PATH := "res://assets/look/lut_1994.png"
const DIRT_PATH := "res://assets/look/lens_dirt.png"
const PUDDLE_ALB := "res://assets/look/puddle_albedo.png"
const PUDDLE_ORM := "res://assets/look/puddle_orm.png"
const SNOW_ALB := "res://assets/look/snow_albedo.png"
const SNOW_NRM := "res://assets/look/snow_normal.png"
const LUT_N := 32

## Quality presets. Keys a settings dict can override one by one: gi, ssr, ssao, vol_fog, glow, lens_dirt, dof, decals.
## gi: "off" | "ssil" | "sdfgi" (sdfgi measured 20 ms GPU on the RTX 2060 at 1080p: opt-in only, no preset uses it). SSAO / fog / shadows / AA are applied by the settings store; Look only adds the
## quality knobs the store does not know (GI, SSR quality, SSIL quality, decals, lens dirt, light shafts).
const QUALITY := {
	"low": {"gi": "off", "ssr": false, "lens_dirt": true, "dof": false, "decals": false, "shafts": 0.6},
	"medium": {"gi": "ssil", "ssr": false, "lens_dirt": true, "dof": true, "decals": true, "shafts": 1.0},
	"high": {"gi": "ssil", "ssr": true, "lens_dirt": true, "dof": true, "decals": true, "shafts": 1.4},
	"ultra": {"gi": "ssil", "ssr": true, "lens_dirt": true, "dof": true, "decals": true, "shafts": 1.6},
}

static var _lut_cache: Dictionary = {}
static var _inst: Look = null

var level: Node3D
var _dressed: bool = false
var _decals: Array[Decal] = []


# ---------------------------------------------------------------- environment

static func make_environment() -> Environment:
	var env := Environment.new()
	var sky_mat := ProceduralSkyMaterial.new()
	sky_mat.sky_top_color = Color(0.004, 0.006, 0.014)
	sky_mat.sky_horizon_color = Color(0.05, 0.045, 0.05)   # sodium city glow, low and dim
	sky_mat.sky_curve = 0.1
	sky_mat.ground_bottom_color = Color(0.008, 0.008, 0.01)
	sky_mat.ground_horizon_color = Color(0.045, 0.04, 0.04)
	sky_mat.sun_angle_max = 0.0
	var sky := Sky.new()
	sky.sky_material = sky_mat
	sky.radiance_size = Sky.RADIANCE_SIZE_64
	env.background_mode = Environment.BG_SKY
	env.sky = sky
	# ambient: low and cool, the lamps do the work; GI (SSIL/SDFGI) adds the bounce
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.17, 0.23, 0.4)
	env.ambient_light_energy = 0.38
	env.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
	# filmic: AgX, a little contrast back
	env.tonemap_mode = Environment.TONE_MAPPER_AGX
	env.tonemap_exposure = 1.7
	env.set("tonemap_agx_contrast", 1.25)
	env.set("tonemap_agx_white", 12.0)
	# SSAO: tight radius = contact darkening under props/feet (Godot has no contact shadows)
	env.ssao_enabled = true
	env.ssao_radius = 0.9
	env.ssao_intensity = 2.4
	env.ssao_power = 1.5
	env.ssao_detail = 0.6
	env.ssao_light_affect = 0.15
	env.ssao_ao_channel_affect = 0.5
	# SSIL (bounce of the lamps off walls / floors)
	env.ssil_enabled = true
	env.ssil_radius = 4.0
	env.ssil_intensity = 1.2
	env.ssil_sharpness = 0.98
	env.ssil_normal_rejection = 1.0
	# SDFGI (ultra only, set by apply_quality)
	env.sdfgi_enabled = false
	env.sdfgi_use_occlusion = true
	env.sdfgi_read_sky_light = false
	env.sdfgi_bounce_feedback = 0.4
	env.sdfgi_cascades = 4
	env.sdfgi_min_cell_size = 0.15
	env.sdfgi_energy = 1.0
	# SSR: wet asphalt, puddles, polished floors
	env.ssr_enabled = true
	env.ssr_max_steps = 56
	env.ssr_fade_in = 0.12
	env.ssr_fade_out = 2.5
	env.ssr_depth_tolerance = 0.25
	# bloom on practical lights + lens dirt (glow map multiplies the glow per screen position)
	env.glow_enabled = true
	env.glow_normalized = false
	env.glow_intensity = 1.0
	env.glow_strength = 1.0
	env.glow_bloom = 0.0
	env.glow_hdr_threshold = 1.1
	env.glow_hdr_scale = 2.0
	env.glow_blend_mode = Environment.GLOW_BLEND_MODE_SCREEN
	env.set_glow_level(0, 0.0)
	env.set_glow_level(1, 0.0)
	env.set_glow_level(2, 0.7)
	env.set_glow_level(3, 1.0)
	env.set_glow_level(4, 0.8)
	env.set_glow_level(5, 0.6)
	env.set_glow_level(6, 0.4)
	env.glow_map = load(DIRT_PATH) if ResourceLoader.exists(DIRT_PATH) else null
	env.glow_map_strength = 0.8
	# volumetric fog: cold winter haze, light shafts from the street lamps
	env.fog_enabled = false
	env.volumetric_fog_enabled = true
	env.volumetric_fog_density = 0.016
	env.volumetric_fog_albedo = Color(0.62, 0.68, 0.8)
	env.volumetric_fog_emission = Color(0.008, 0.012, 0.024)
	env.volumetric_fog_emission_energy = 1.0
	env.volumetric_fog_anisotropy = 0.6
	env.volumetric_fog_length = 70.0
	env.volumetric_fog_detail_spread = 2.0
	env.volumetric_fog_gi_inject = 0.15
	env.volumetric_fog_ambient_inject = 0.05
	env.volumetric_fog_sky_affect = 0.2
	env.volumetric_fog_temporal_reprojection_enabled = true
	env.volumetric_fog_temporal_reprojection_amount = 0.9
	# the film LUT (PostFx re-applies it with the "grade" strength)
	env.adjustment_enabled = true
	env.adjustment_color_correction = lut_texture(1.0)
	return env


static func setup_moon(moon: DirectionalLight3D) -> void:
	moon.rotation_degrees = Vector3(-52.0, 28.0, 0.0)
	moon.light_color = Color(0.5, 0.62, 0.95)
	moon.light_energy = 0.5
	moon.light_volumetric_fog_energy = 0.35
	moon.light_angular_distance = 0.6
	moon.shadow_enabled = true
	moon.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS
	moon.directional_shadow_max_distance = 55.0
	moon.directional_shadow_blend_splits = true
	moon.shadow_bias = 0.04
	moon.shadow_normal_bias = 1.2
	moon.shadow_blur = 1.2


## 32^3 LUT from the 1024x32 strip (x = b*32 + r, y = g), blended toward identity by strength.
static func lut_texture(strength: float = 1.0) -> Texture3D:
	var key: int = roundi(clampf(strength, 0.0, 1.0) * 20.0)
	if _lut_cache.has(key):
		return _lut_cache[key]
	var src: Image = null
	if ResourceLoader.exists(LUT_PATH):
		var t: Texture2D = load(LUT_PATH)
		src = t.get_image()
	var s: float = float(key) / 20.0
	var slices: Array[Image] = []
	for b: int in LUT_N:
		var img: Image
		if src != null:
			img = src.get_region(Rect2i(b * LUT_N, 0, LUT_N, LUT_N))
			img.convert(Image.FORMAT_RGB8)
		else:
			img = Image.create(LUT_N, LUT_N, false, Image.FORMAT_RGB8)
			s = 0.0
		if s < 0.999:
			for g: int in LUT_N:
				for r: int in LUT_N:
					var id := Color(r / 31.0, g / 31.0, b / 31.0)
					img.set_pixel(r, g, id.lerp(img.get_pixel(r, g), s))
		slices.append(img)
	var tex := ImageTexture3D.new()
	tex.create(Image.FORMAT_RGB8, LUT_N, LUT_N, LUT_N, false, slices)
	_lut_cache[key] = tex
	return tex


# ---------------------------------------------------------------- quality

static func _env() -> Environment:
	var tree: SceneTree = Engine.get_main_loop() as SceneTree
	if tree == null:
		return null
	var lv: Node = tree.get_first_node_in_group("level")
	if lv and lv.get("world_env") is WorldEnvironment:
		return (lv.get("world_env") as WorldEnvironment).environment
	return null


## Maps a graphics preset (plus per-key overrides from the settings dict) onto the look.
## Safe to call any time; the settings store's own keys (ssao, vol_fog, shadows, aa) stay its job.
static func apply_quality(preset: String, opts: Dictionary = {}) -> void:
	var q: Dictionary = (QUALITY.get(preset, QUALITY["high"]) as Dictionary).duplicate()
	for k: String in ["gi", "ssr", "lens_dirt", "dof", "decals"]:
		if opts.has(k):
			q[k] = opts[k]
	var env: Environment = _env()
	if env != null:
		var gi: String = str(q["gi"])
		var args: Dictionary = _args()
		if str(args.get("perfoff", "")).contains("gi"):
			gi = "off"
		if args.has("gi"):
			gi = str(args["gi"])
		env.ssil_enabled = gi == "ssil" or gi == "sdfgi"
		env.sdfgi_enabled = gi == "sdfgi"
		var hi: bool = preset == "ultra"
		RenderingServer.environment_set_ssil_quality(
			RenderingServer.ENV_SSIL_QUALITY_HIGH if hi else RenderingServer.ENV_SSIL_QUALITY_LOW,
			not hi, 0.5, 2 if hi else 1, 50.0, 300.0)
		if env.sdfgi_enabled:
			RenderingServer.environment_set_sdfgi_ray_count(RenderingServer.ENV_SDFGI_RAY_COUNT_32)
			RenderingServer.environment_set_sdfgi_frames_to_converge(RenderingServer.ENV_SDFGI_CONVERGE_IN_15_FRAMES)
			RenderingServer.environment_set_sdfgi_frames_to_update_light(RenderingServer.ENV_SDFGI_UPDATE_LIGHT_IN_8_FRAMES)
		env.ssr_enabled = bool(q["ssr"]) and not str(args.get("perfoff", "")).contains("ssr")
		env.ssr_max_steps = 64 if hi else 48
		env.glow_map_strength = 0.8 if bool(q["lens_dirt"]) else 0.0
	if _inst != null and is_instance_valid(_inst):
		_inst._dof_allowed = bool(q["dof"])
		_inst._set_decals(bool(q["decals"]))
		_inst._shafts(float(q.get("shafts", 1.0)))


static func _args() -> Dictionary:
	var tree: SceneTree = Engine.get_main_loop() as SceneTree
	var g: Node = tree.root.get_node_or_null("Game") if tree else null
	if g and g.get("args") is Dictionary:
		return g.get("args")
	return {}


static func _settings() -> Dictionary:
	var tree: SceneTree = Engine.get_main_loop() as SceneTree
	var g: Node = tree.root.get_node_or_null("Game") if tree else null
	if g and g.get("settings") is Dictionary:
		return g.get("settings")
	return {}


# ---------------------------------------------------------------- cutscene DOF

var _dof_allowed: bool = true


## Cutscene depth of field: sharp at focus_m, far blur behind, optional near blur. amount ~0.05 (subtle) .. 0.2 (strong).
static func dof(focus_m: float, amount: float = 0.12, near: bool = true) -> void:
	var tree: SceneTree = Engine.get_main_loop() as SceneTree
	var lv: Node = tree.get_first_node_in_group("level") if tree else null
	if lv == null or not (lv.get("world_env") is WorldEnvironment):
		return
	if _inst != null and is_instance_valid(_inst) and not _inst._dof_allowed:
		return
	var we: WorldEnvironment = lv.get("world_env")
	var ca: CameraAttributesPractical = we.camera_attributes as CameraAttributesPractical
	if ca == null:
		ca = CameraAttributesPractical.new()
		we.camera_attributes = ca
	ca.dof_blur_far_enabled = true
	ca.dof_blur_far_distance = focus_m + maxf(0.6, focus_m * 0.35)
	ca.dof_blur_far_transition = maxf(2.0, focus_m * 1.5)
	ca.dof_blur_near_enabled = near and focus_m > 1.2
	ca.dof_blur_near_distance = maxf(0.3, focus_m * 0.5)
	ca.dof_blur_near_transition = maxf(0.3, focus_m * 0.4)
	ca.dof_blur_amount = clampf(amount, 0.0, 1.0)


static func dof_off() -> void:
	var tree: SceneTree = Engine.get_main_loop() as SceneTree
	var lv: Node = tree.get_first_node_in_group("level") if tree else null
	if lv and lv.get("world_env") is WorldEnvironment:
		var ca: CameraAttributesPractical = (lv.get("world_env") as WorldEnvironment).camera_attributes as CameraAttributesPractical
		if ca:
			ca.dof_blur_far_enabled = false
			ca.dof_blur_near_enabled = false


# ---------------------------------------------------------------- node: live settings + dressing

static func attach(lv: Node3D) -> Look:
	var n := Look.new()
	n.name = "Look"
	n.level = lv
	lv.add_child(n)
	return n


func _ready() -> void:
	_inst = self
	var g: Node = get_node_or_null("/root/Game")
	if g and g.has_signal("settings_changed"):
		g.connect("settings_changed", _on_settings)
	if level and level.has_signal("level_built"):
		level.connect("level_built", _on_built)
	_on_settings.call_deferred()


func _exit_tree() -> void:
	if _inst == self:
		_inst = null


func _on_settings() -> void:
	var s: Dictionary = _settings()
	apply_quality(str(s.get("preset", "high")), s)


func _on_built() -> void:
	# physics needs the static bodies in the space: dress after two physics frames
	await get_tree().physics_frame
	await get_tree().physics_frame
	_dress()
	_on_settings()


## Light shafts: street lamps and practicals push more light into the volumetric fog.
func _shafts(mult: float) -> void:
	if level == null:
		return
	var lights: Node = level.get_node_or_null("Lights")
	if lights == null:
		return
	for l: Node in lights.get_children():
		if l is SpotLight3D:
			(l as Light3D).light_volumetric_fog_energy = 1.0 * mult
		elif l is OmniLight3D:
			(l as Light3D).light_volumetric_fog_energy = 0.3 * mult


## Wet street puddles (mirror roughness -> SSR) and snow crust on ledges, roofs and sills, by raycasts down.
func _dress() -> void:
	if _dressed or level == null or str(_args().get("perfoff", "")).contains("decals"):
		return
	_dressed = true
	var space: PhysicsDirectSpaceState3D = level.get_world_3d().direct_space_state
	var rng := RandomNumberGenerator.new()
	rng.seed = 1994
	var puddle_alb: Texture2D = load(PUDDLE_ALB)
	var puddle_orm: Texture2D = load(PUDDLE_ORM)
	var snow_alb: Texture2D = load(SNOW_ALB)
	var snow_nrm: Texture2D = load(SNOW_NRM)
	var root := Node3D.new()
	root.name = "LookDecals"
	level.add_child(root)
	var n_p: int = 0
	var n_s: int = 0
	var x: float = -42.0
	while x <= 48.0:
		var z: float = -32.0
		while z <= 30.0:
			var p := Vector3(x + rng.randf_range(-1.2, 1.2), 30.0, z + rng.randf_range(-1.2, 1.2))
			var q := PhysicsRayQueryParameters3D.create(p, p + Vector3.DOWN * 40.0)
			var hit: Dictionary = space.intersect_ray(q)
			z += 3.2
			if hit.is_empty() or (hit["normal"] as Vector3).y < 0.85:
				continue
			var hp: Vector3 = hit["position"]
			if level.has_method("is_interior") and level.call("is_interior", hp):
				continue
			if hp.y < 0.35:
				if rng.randf() < 0.2:
					var w: float = rng.randf_range(1.2, 3.4)
					root.add_child(_decal(hp, Vector3(w, 0.5, w * rng.randf_range(0.6, 1.0)), rng.randf() * TAU,
						puddle_alb, null, puddle_orm, 0.55))
					n_p += 1
			elif rng.randf() < 0.55:
				var w2: float = rng.randf_range(1.4, 3.0)
				var d: Decal = _decal(hp, Vector3(w2, 0.4, w2), rng.randf() * TAU, snow_alb, snow_nrm, null, 1.0)
				d.normal_fade = 0.6
				root.add_child(d)
				n_s += 1
		x += 3.2
	print("[look] dressing: %d puddles, %d snow decals" % [n_p, n_s])


func _decal(pos: Vector3, size: Vector3, yaw: float, alb: Texture2D, nrm: Texture2D, orm: Texture2D, mix_a: float) -> Decal:
	var d := Decal.new()
	d.size = size
	d.position = pos
	d.rotation.y = yaw
	d.texture_albedo = alb
	if nrm:
		d.texture_normal = nrm
	if orm:
		d.texture_orm = orm
	d.albedo_mix = mix_a
	d.upper_fade = 0.2
	d.lower_fade = 0.2
	d.normal_fade = 0.4
	d.distance_fade_enabled = true
	d.distance_fade_begin = 45.0
	d.distance_fade_length = 15.0
	d.cull_mask = 0xFFFFF & ~(1 << 11)   # not on merged interior props
	_decals.append(d)
	return d


func _set_decals(on: bool) -> void:
	for d: Decal in _decals:
		if is_instance_valid(d):
			d.visible = on
