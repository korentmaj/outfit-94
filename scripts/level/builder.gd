extends RefCounted
## Geometry helper for the level: boxes/cylinders with collision + surface meta, materials,
## lights, signs, cover markers. One instance per Level build.

const SURF_SHADER := "res://shaders/proc_surface.gdshader"
const ASSETS_PATH := "res://scripts/core/assets.gd"
const MANIFEST_PATH := "res://assets/manifest.json"

const LAYER_WORLD := 1
const LAYER_GLASS := 64 # layer 7

var static_root: Node3D   # children are parsed by the nav bake (layer 1 colliders)
var deco_root: Node3D     # visual-only
var light_root: Node3D
var cover_root: Node3D
var shadow_budget: int = 8
var shadow_used: int = 0
var lights_made: int = 0

var _mats: Dictionary = {}
var _manifest_ids: Dictionary = {}
var _assets: GDScript = null
var _surf_shader: Shader = null


func _init(p_static: Node3D, p_deco: Node3D, p_lights: Node3D, p_cover: Node3D) -> void:
	static_root = p_static
	deco_root = p_deco
	light_root = p_lights
	cover_root = p_cover
	_surf_shader = load(SURF_SHADER)
	if ResourceLoader.exists(ASSETS_PATH):
		var s: Resource = load(ASSETS_PATH)
		if s is GDScript and (s as GDScript).can_instantiate():
			_assets = s
	_load_manifest()


func _load_manifest() -> void:
	if not FileAccess.file_exists(MANIFEST_PATH):
		return
	var txt: String = FileAccess.get_file_as_string(MANIFEST_PATH)
	var data: Variant = JSON.parse_string(txt)
	if not (data is Dictionary):
		return
	# {"models":{id:path},"materials":{id:{...}},"sounds":{id:path},"voice":{id:{path,text,team}}}
	for sec: Variant in (data as Dictionary).keys():
		var d: Variant = data[sec]
		if d is Dictionary:
			for k: Variant in (d as Dictionary).keys():
				_manifest_ids[String(k)] = {"section": String(sec), "value": d[k]}


func manifest_entry(id: String) -> Dictionary:
	return _manifest_ids.get(id, {})


func has_asset(id: String) -> bool:
	return _assets != null and _manifest_ids.has(id)


func asset_kind(id: String) -> String:
	return String((_manifest_ids.get(id, {}) as Dictionary).get("section", ""))


# ---------------------------------------------------------------- materials

## Procedural material spec table. Each key may list manifest ids to prefer when they exist.
const SPECS := {
	"brick": {"p": 1, "a": Color(0.36, 0.15, 0.10), "b": Color(0.24, 0.10, 0.07), "c": Color(0.30, 0.28, 0.26), "ra": 0.85, "bump": 0.3, "assets": ["tex_brick_red"], "tint": Color(0.8, 0.72, 0.68)},
	"brick_dark": {"p": 1, "a": Color(0.24, 0.12, 0.09), "b": Color(0.15, 0.09, 0.08), "c": Color(0.2, 0.19, 0.19), "ra": 0.9, "grime": 0.6, "bump": 0.3, "assets": ["tex_brick_old"], "tres": "brick_old_dirty", "tint": Color(0.62, 0.55, 0.52)},
	"brick_yellow": {"p": 1, "a": Color(0.50, 0.40, 0.28), "b": Color(0.38, 0.30, 0.21), "c": Color(0.30, 0.29, 0.27), "ra": 0.85, "bump": 0.3, "assets": ["yellow_brick"]},
	"wood_panel": {"p": 3, "a": Color(0.25, 0.12, 0.055), "b": Color(0.15, 0.07, 0.03), "c": Color(0.05, 0.025, 0.012), "ra": 0.5, "rb": 0.32, "assets": ["tex_wood_panel"], "ts": 0.6, "tint": Color(0.9, 0.8, 0.7)},
	"wood_dark": {"p": 3, "a": Color(0.14, 0.065, 0.03), "b": Color(0.09, 0.04, 0.02), "c": Color(0.05, 0.025, 0.012), "ra": 0.35, "rb": 0.25, "s": 3.0, "bump": 0.2, "grime": 0.0, "assets": ["tex_wood_panel"], "tint": Color(0.45, 0.33, 0.25), "ts": 0.8},
	"wood_bar": {"p": 3, "a": Color(0.22, 0.10, 0.045), "b": Color(0.13, 0.055, 0.025), "c": Color(0.08, 0.04, 0.02), "ra": 0.22, "rb": 0.15, "s": 2.0, "bump": 0.15, "grime": 0.0, "assets": ["tex_wood_panel"], "tint": Color(0.6, 0.42, 0.3), "ts": 0.8},
	"wood_crate": {"p": 3, "a": Color(0.38, 0.28, 0.17), "b": Color(0.28, 0.20, 0.12), "c": Color(0.12, 0.09, 0.06), "ra": 0.85, "s": 1.6, "assets": ["wood_crate", "crate"], "tres": "planks_old", "ts": 1.0},
	"parquet": {"p": 10, "a": Color(0.24, 0.12, 0.05), "b": Color(0.16, 0.08, 0.035), "c": Color(0.06, 0.03, 0.015), "ra": 0.4, "rb": 0.25, "assets": ["tex_parquet"], "ts": 0.8},
	"carpet": {"p": 11, "a": Color(0.20, 0.025, 0.03), "b": Color(0.09, 0.012, 0.016), "ra": 1.0, "grime": 0.0, "assets": ["tex_carpet_dirty", "floral_jacquard"], "tint": Color(0.75, 0.3, 0.3), "ts": 0.8},
	"cloth_check": {"p": 2, "a": Color(0.80, 0.77, 0.70), "b": Color(0.50, 0.03, 0.03), "ra": 0.9, "bump": 0.2, "grime": 0.0, "assets": ["tex_tablecloth"], "ts": 1.5},
	"cloth_white": {"p": 7, "a": Color(0.78, 0.75, 0.68), "b": Color(0.72, 0.70, 0.64), "ra": 0.9, "grime": 0.0},
	"plaster": {"p": 7, "a": Color(0.55, 0.45, 0.32), "b": Color(0.46, 0.37, 0.26), "ra": 0.9, "assets": ["tex_plaster_painted"], "tres": "plaster_painted_peeling", "tint": Color(0.95, 0.82, 0.62)},
	"plaster_green": {"p": 7, "a": Color(0.10, 0.17, 0.12), "b": Color(0.07, 0.12, 0.09), "ra": 0.85, "tres": "plaster_painted_peeling", "tint": Color(0.42, 0.55, 0.44)},
	"plaster_red": {"p": 7, "a": Color(0.30, 0.07, 0.05), "b": Color(0.22, 0.05, 0.04), "ra": 0.85, "tres": "wallpaper_damask", "tint": Color(0.85, 0.7, 0.66)},
	"ceiling": {"p": 7, "a": Color(0.40, 0.35, 0.28), "b": Color(0.30, 0.26, 0.21), "ra": 0.95, "grime": 0.0, "tres": "plaster_painted_peeling", "tint": Color(0.7, 0.62, 0.5), "ts": 0.3},
	"ceiling_tin": {"p": 6, "a": Color(0.42, 0.38, 0.30), "b": Color(0.36, 0.32, 0.25), "c": Color(0.3, 0.27, 0.21), "ra": 0.5, "rb": 0.5, "s": 0.5, "grime": 0.0, "bump": 0.15},
	"tile_floor": {"p": 6, "a": Color(0.62, 0.60, 0.55), "b": Color(0.05, 0.05, 0.05), "c": Color(0.26, 0.25, 0.23), "ra": 0.3, "rb": 0.25, "bump": 0.15, "assets": ["tex_tile_checker"], "ts": 1.0},
	"tile_wall": {"p": 6, "a": Color(0.72, 0.73, 0.68), "b": Color(0.66, 0.68, 0.64), "c": Color(0.42, 0.41, 0.38), "ra": 0.2, "rb": 0.25, "s": 1.6, "bump": 0.12, "assets": ["tex_tile_kitchen"], "ts": 0.8},
	"steel": {"p": 9, "a": Color(0.7, 0.7, 0.72), "ra": 0.32, "rb": 0.5, "m": 0.75, "grime": 0.0, "assets": ["tex_steel"], "ts": 1.0},
	"steel_dark": {"p": 9, "a": Color(0.22, 0.22, 0.23), "ra": 0.4, "rb": 0.55, "m": 0.9, "grime": 0.2, "assets": ["tex_steel"], "tint": Color(0.35, 0.35, 0.37)},
	"iron_black": {"p": 0, "a": Color(0.035, 0.035, 0.035), "ra": 0.55, "assets": ["painted_metal", "metal_black"], "tres": "metal_painted_chipped", "tint": Color(0.12, 0.12, 0.13), "m": 0.6},
	"iron_rust": {"p": 7, "a": Color(0.16, 0.08, 0.05), "b": Color(0.08, 0.06, 0.05), "ra": 0.8, "m": 0.4, "assets": ["tex_metal_rusty"], "ts": 0.8, "tres": "metal_rusty"},
	"asphalt": {"p": 4, "a": Color(0.03, 0.03, 0.034), "b": Color(0.055, 0.055, 0.06), "c": Color(0.015, 0.015, 0.017), "ra": 0.75, "wet": 0.25, "s": 1.0, "bump": 0.3, "assets": ["tex_asphalt_wet"], "ts": 0.25},
	"sidewalk": {"p": 8, "a": Color(0.28, 0.28, 0.28), "b": Color(0.21, 0.21, 0.22), "c": Color(0.1, 0.1, 0.1), "ra": 0.8, "wet": 0.5, "assets": ["tex_sidewalk"], "ts": 0.4},
	"concrete": {"p": 7, "a": Color(0.30, 0.30, 0.30), "b": Color(0.22, 0.22, 0.23), "ra": 0.9, "assets": ["tex_concrete_wall"]},
	"concrete_dark": {"p": 8, "a": Color(0.14, 0.14, 0.15), "b": Color(0.10, 0.10, 0.11), "c": Color(0.06, 0.06, 0.06), "ra": 0.8, "wet": 0.6, "tres": "concrete_wet", "tint": Color(0.55, 0.55, 0.58), "rough": 0.55},
	"snow": {"p": 5, "a": Color(0.66, 0.70, 0.78), "b": Color(0.52, 0.56, 0.64), "ra": 0.8, "rb": 0.1, "grime": 0.0, "assets": ["tex_snow"], "ts": 0.5, "tint": Color(0.85, 0.9, 1.0)},
	"slush": {"p": 5, "a": Color(0.36, 0.37, 0.40), "b": Color(0.22, 0.23, 0.25), "ra": 0.35, "rb": 0.1, "grime": 0.0},
	"leather": {"p": 7, "a": Color(0.24, 0.035, 0.03), "b": Color(0.17, 0.025, 0.02), "ra": 0.42, "grime": 0.0, "assets": ["tex_leather_red"], "ts": 1.5},
	"fabric_dark": {"p": 7, "a": Color(0.07, 0.06, 0.06), "b": Color(0.05, 0.045, 0.045), "ra": 0.95, "grime": 0.0, "assets": ["Fabric045", "fabric_045"], "ts": 1.5},
	"dumpster": {"p": 7, "a": Color(0.08, 0.17, 0.10), "b": Color(0.05, 0.10, 0.06), "ra": 0.6, "grime": 0.8, "tres": "metal_painted_chipped", "m": 0.5, "tint": Color(0.25, 0.48, 0.32)},
	"door_green": {"p": 7, "a": Color(0.06, 0.13, 0.09), "b": Color(0.04, 0.09, 0.06), "ra": 0.45, "grime": 0.3, "tres": "metal_painted_chipped", "tint": Color(0.22, 0.42, 0.3)},
	"frame_dark": {"p": 0, "a": Color(0.05, 0.035, 0.025), "ra": 0.4, "grime": 0.0, "assets": ["tex_wood_panel"], "tint": Color(0.3, 0.22, 0.17)},
	"trashbag": {"p": 0, "a": Color(0.012, 0.012, 0.014), "ra": 0.2, "grime": 0.0},
	"facade_stone": {"p": 8, "a": Color(0.40, 0.37, 0.32), "b": Color(0.32, 0.30, 0.26), "c": Color(0.2, 0.19, 0.17), "ra": 0.9, "assets": ["tex_concrete_dirty"], "tint": Color(0.8, 0.75, 0.68)},
	"window_warm": {"p": 12, "a": Color(0.3, 0.2, 0.1), "e": Color(1.0, 0.62, 0.3), "ee": 1.6, "grime": 0.0, "noise": 0.0},
	"window_tv": {"p": 12, "a": Color(0.1, 0.1, 0.2), "e": Color(0.4, 0.5, 1.0), "ee": 1.3, "grime": 0.0, "noise": 0.0},
	"window_cold": {"p": 12, "a": Color(0.1, 0.1, 0.1), "e": Color(0.55, 0.65, 0.8), "ee": 0.9, "grime": 0.0, "noise": 0.0},
	"shop_warm": {"p": 13, "a": Color(0.3, 0.2, 0.1), "e": Color(1.0, 0.7, 0.4), "ee": 0.9, "grime": 0.0, "noise": 0.0},
	"shop_cold": {"p": 13, "a": Color(0.1, 0.1, 0.1), "e": Color(0.7, 0.85, 1.0), "ee": 1.0, "grime": 0.0, "noise": 0.0},
	"tar_roof": {"p": 7, "a": Color(0.06, 0.06, 0.065), "b": Color(0.04, 0.04, 0.045), "ra": 0.9, "tres": "roof_tar"},
}


func mat(key: String) -> Material:
	if _mats.has(key):
		return _mats[key]
	var m: Material = null
	if SPECS.has(key):
		var spec: Dictionary = SPECS[key]
		if spec.has("tres"):
			m = _tres_material(str(spec["tres"]), spec)
		for aid: String in ([] if m != null else spec.get("assets", [])):
			if has_asset(aid):
				m = _asset_material(aid, spec)
				if m:
					break
		if m == null:
			m = _proc(spec)
	else:
		m = _special(key)
	_mats[key] = m
	return m


## v2 real PBR set (assets/real/v2kit/textures/<name>/<name>.tres, CC0): world triplanar, the set's own
## repeats-per-metre unless the spec gives "ts", optional "tint".
func _tres_material(name: String, spec: Dictionary) -> Material:
	var path: String = "res://assets/real/v2kit/textures/%s/%s.tres" % [name, name]
	if not ResourceLoader.exists(path):
		return null
	var src: BaseMaterial3D = load(path) as BaseMaterial3D
	if src == null:
		return null
	var bm: BaseMaterial3D = src.duplicate()
	bm.uv1_triplanar = true
	bm.uv1_world_triplanar = true
	if spec.has("ts"):
		var s: float = float(spec["ts"])
		bm.uv1_scale = Vector3(s, s, s)
	if spec.has("tint"):
		bm.albedo_color = spec["tint"]
	if spec.has("rough"):
		bm.roughness = float(spec["rough"])
	if spec.has("m"):
		bm.metallic = float(spec["m"])
	return bm


func _asset_material(aid: String, spec: Dictionary) -> Material:
	if asset_kind(aid) != "materials":
		return null
	var m: Variant = _assets.call("material", aid, true)
	if not (m is Material):
		return null
	if m is BaseMaterial3D:
		var bm: BaseMaterial3D = (m as BaseMaterial3D).duplicate()
		bm.uv1_triplanar = true
		bm.uv1_world_triplanar = true
		var s: float = float(spec.get("ts", 0.5))
		bm.uv1_scale = Vector3(s, s, s)
		if spec.has("tint"):
			bm.albedo_color = spec["tint"]
		return bm
	return m


func _proc(spec: Dictionary) -> ShaderMaterial:
	var sm := ShaderMaterial.new()
	sm.shader = _surf_shader
	sm.set_shader_parameter("pattern", int(spec.get("p", 0)))
	sm.set_shader_parameter("color_a", spec.get("a", Color(0.5, 0.5, 0.5)))
	sm.set_shader_parameter("color_b", spec.get("b", spec.get("a", Color(0.4, 0.4, 0.4))))
	sm.set_shader_parameter("color_c", spec.get("c", Color(0.2, 0.2, 0.2)))
	sm.set_shader_parameter("scale", float(spec.get("s", 1.0)))
	sm.set_shader_parameter("rough_a", float(spec.get("ra", 0.8)))
	sm.set_shader_parameter("rough_b", float(spec.get("rb", spec.get("ra", 0.8))))
	sm.set_shader_parameter("metal", float(spec.get("m", 0.0)))
	sm.set_shader_parameter("wetness", float(spec.get("wet", 0.0)))
	sm.set_shader_parameter("bump", float(spec.get("bump", 0.6)))
	sm.set_shader_parameter("grime", float(spec.get("grime", 0.35)))
	sm.set_shader_parameter("noise_amt", float(spec.get("noise", 0.12)))
	if spec.has("e"):
		sm.set_shader_parameter("emission_color", spec["e"])
		sm.set_shader_parameter("emission_energy", float(spec.get("ee", 1.0)))
	return sm


func std(color: Color, rough: float = 0.6, metal: float = 0.0) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = color
	m.roughness = rough
	m.metallic = metal
	return m


func emissive(color: Color, energy: float) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = color.darkened(0.3)
	m.emission_enabled = true
	m.emission = color
	m.emission_energy_multiplier = energy
	m.roughness = 0.5
	return m


func glassm(tint: Color, alpha: float, rough: float = 0.05) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.albedo_color = Color(tint.r, tint.g, tint.b, alpha)
	m.roughness = rough
	m.metallic = 0.2
	m.specular_mode = BaseMaterial3D.SPECULAR_SCHLICK_GGX
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	return m


func _special(key: String) -> Material:
	match key:
		"glass": return glassm(Color(0.55, 0.65, 0.7), 0.16)
		"glass_dirty": return glassm(Color(0.35, 0.38, 0.36), 0.35, 0.3)
		"car_glass": return glassm(Color(0.08, 0.1, 0.12), 0.55, 0.03)
		"bottle_green": return glassm(Color(0.06, 0.28, 0.08), 0.75, 0.08)
		"bottle_amber": return glassm(Color(0.45, 0.2, 0.03), 0.7, 0.08)
		"bottle_clear": return glassm(Color(0.8, 0.85, 0.8), 0.35, 0.05)
		"wine": return glassm(Color(0.3, 0.0, 0.03), 0.9, 0.1)
		"mirror": return std(Color(0.75, 0.72, 0.66), 0.03, 1.0)
		"chrome": return std(Color(0.8, 0.8, 0.82), 0.12, 1.0)
		"brass": return std(Color(0.7, 0.5, 0.22), 0.3, 1.0)
		"rubber": return std(Color(0.02, 0.02, 0.02), 0.85)
		"black": return std(Color(0.02, 0.02, 0.02), 0.7)
		"paper": return std(Color(0.75, 0.72, 0.62), 0.95)
		"wax": return std(Color(0.85, 0.8, 0.65), 0.6)
		"ashtray": return glassm(Color(0.4, 0.5, 0.45), 0.6, 0.1)
		"car_black": return _paint(Color(0.012, 0.012, 0.014))
		"car_maroon": return _paint(Color(0.16, 0.025, 0.03))
		"car_green": return _paint(Color(0.04, 0.10, 0.07))
		"car_cream": return _paint(Color(0.55, 0.50, 0.40))
		"car_blue": return _paint(Color(0.05, 0.08, 0.16))
		"car_brown": return _paint(Color(0.18, 0.11, 0.06))
		"headlight": return emissive(Color(1.0, 0.92, 0.75), 6.0)
		"headlight_off": return std(Color(0.7, 0.7, 0.65), 0.1, 0.5)
		"taillight": return emissive(Color(1.0, 0.05, 0.03), 4.0)
		"taillight_off": return std(Color(0.35, 0.02, 0.02), 0.2)
		"sodium_bulb": return emissive(Color(1.0, 0.55, 0.18), 12.0)
		"fluoro": return emissive(Color(0.85, 0.95, 1.0), 6.0)
		"pendant": return emissive(Color(1.0, 0.7, 0.4), 5.0)
		"candle_flame": return emissive(Color(1.0, 0.6, 0.2), 10.0)
		"window_warm": return emissive(Color(1.0, 0.62, 0.32), 1.4)
		"window_cold": return emissive(Color(0.45, 0.55, 0.75), 0.8)
		"window_tv": return emissive(Color(0.35, 0.45, 0.9), 1.2)
		"window_dark": return std(Color(0.02, 0.025, 0.03), 0.08, 0.3)
		"steam": return _steam()
	return std(Color(1, 0, 1))


func _paint(c: Color) -> StandardMaterial3D:
	var m := std(c, 0.22, 0.45)
	m.clearcoat_enabled = true
	m.clearcoat = 1.0
	m.clearcoat_roughness = 0.08
	return m


func _steam() -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	m.albedo_color = Color(0.75, 0.78, 0.82, 0.10)
	m.vertex_color_use_as_albedo = true
	m.proximity_fade_enabled = true
	m.proximity_fade_distance = 0.5
	var g := GradientTexture2D.new()
	g.fill = GradientTexture2D.FILL_RADIAL
	g.fill_from = Vector2(0.5, 0.5)
	g.fill_to = Vector2(0.5, 0.0)
	var gr := Gradient.new()
	gr.colors = PackedColorArray([Color(1, 1, 1, 1), Color(1, 1, 1, 0)])
	g.gradient = gr
	m.albedo_texture = g
	return m


func mat_or(key: Variant) -> Material:
	if key is Material:
		return key
	return mat(String(key))


# ---------------------------------------------------------------- geometry

## Shared primitive meshes (perf): identical size + material -> one Mesh resource, so Forward+ auto-instances
## repeated props (chair legs, bottles, bricks) into one draw call per pass instead of one per node.
static var _mesh_cache: Dictionary = {}


## v2 art: every box gets rounded edges (BevelBoxMesh, still a PrimitiveMesh so static_merge bakes it).
## Edge radius: 1.5 cm on trim and furniture, up to 2.5 cm on walls; `soft` (snow) rounds to ~45 % of the
## thinnest side so drifts and ledge snow read as soft lumps, not slabs.
const BevelBox := preload("res://scripts/level/bevel_box_mesh.gd")


static func box_mesh(size: Vector3, soft: bool = false) -> PrimitiveMesh:
	var k: String = "b%.3f,%.3f,%.3f%s" % [size.x, size.y, size.z, "s" if soft else ""]
	if not _mesh_cache.has(k):
		var mn: float = minf(size.x, minf(size.y, size.z))
		var r: float = mn * 0.45 if soft else clampf(mn * 0.2, 0.002, 0.025 if mn > 0.15 else 0.015)
		_mesh_cache[k] = BevelBox.make(size, r)
	return _mesh_cache[k]


static func cyl_mesh(r0: float, r1: float, h: float, segs: int) -> CylinderMesh:
	var k: String = "c%.3f,%.3f,%.3f,%d" % [r0, r1, h, segs]
	if not _mesh_cache.has(k):
		var cm := CylinderMesh.new()
		cm.bottom_radius = r0
		cm.top_radius = r1
		cm.height = h
		cm.radial_segments = segs
		cm.rings = 1
		_mesh_cache[k] = cm
	return _mesh_cache[k]


## Box with optional collision. `surface` "" = visual only. Returns the top node.
func box(center: Vector3, size: Vector3, m: Variant, surface: String = "", rot_y: float = 0.0,
		shadow: bool = true, vis_end: float = 0.0) -> Node3D:
	var mi := MeshInstance3D.new()
	mi.mesh = box_mesh(size, m is String and (m == "snow" or m == "slush"))
	mi.material_override = mat_or(m)
	if not shadow:
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	if vis_end > 0.0:
		mi.visibility_range_end = vis_end
		mi.visibility_range_end_margin = 2.0
		mi.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF
	_maybe_occluder(mi, size, surface)
	return _place(mi, center, rot_y, surface, BoxShape3D.new(), size)


## Perf: big opaque wall/floor slabs also occlude (needs rendering/occlusion_culling/use_occlusion_culling).
## Street view then skips the restaurant interior and vice versa.
const OCCLUDER_SURFACES: Array[String] = ["brick", "concrete", "drywall", "metal_thick"]


func _maybe_occluder(mi: MeshInstance3D, size: Vector3, surface: String) -> void:
	if not OCCLUDER_SURFACES.has(surface):
		return
	var dims: Array = [size.x, size.y, size.z]
	dims.sort()
	if dims[1] < 2.0 or dims[2] < 2.5:
		return
	var occ := OccluderInstance3D.new()
	var bo := BoxOccluder3D.new()
	bo.size = size * 0.98
	occ.occluder = bo
	mi.add_child(occ)


func cyl(center: Vector3, radius: float, height: float, m: Variant, surface: String = "",
		shadow: bool = true, top_radius: float = -1.0, segs: int = 16, vis_end: float = 0.0) -> Node3D:
	var mi := MeshInstance3D.new()
	var cm: CylinderMesh = cyl_mesh(radius, radius if top_radius < 0.0 else top_radius, height, segs)
	mi.mesh = cm
	mi.material_override = mat_or(m)
	if not shadow:
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	if vis_end > 0.0:
		mi.visibility_range_end = vis_end
	var shape: Shape3D = null
	if surface != "":
		var cs := CylinderShape3D.new()
		cs.radius = max(radius, cm.top_radius)
		cs.height = height
		shape = cs
	return _place(mi, center, 0.0, surface, shape, Vector3.ZERO)


func sphere(center: Vector3, radius: float, m: Variant, scale_v: Vector3 = Vector3.ONE, shadow: bool = false) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var sm := SphereMesh.new()
	sm.radius = radius
	sm.height = radius * 2.0
	sm.radial_segments = 12
	sm.rings = 6
	mi.mesh = sm
	mi.material_override = mat_or(m)
	mi.position = center
	mi.scale = scale_v
	if not shadow:
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	deco_root.add_child(mi)
	return mi


func _place(mi: MeshInstance3D, center: Vector3, rot_y: float, surface: String, shape: Shape3D, size: Vector3) -> Node3D:
	if surface == "":
		mi.position = center
		mi.rotation.y = rot_y
		deco_root.add_child(mi)
		return mi
	var body := StaticBody3D.new()
	body.position = center
	body.rotation.y = rot_y
	body.collision_layer = LAYER_GLASS if surface == "glass" else LAYER_WORLD
	body.collision_mask = 0
	body.set_meta("surface", surface)
	var cs := CollisionShape3D.new()
	if shape is BoxShape3D:
		(shape as BoxShape3D).size = size
	cs.shape = shape
	body.add_child(cs)
	body.add_child(mi)
	static_root.add_child(body)
	return body


## Collision-only box (invisible), e.g. simplified car hull.
func collider(center: Vector3, size: Vector3, surface: String, rot_y: float = 0.0, parent: Node3D = null) -> StaticBody3D:
	var body := StaticBody3D.new()
	body.position = center
	body.rotation.y = rot_y
	body.collision_layer = LAYER_GLASS if surface == "glass" else LAYER_WORLD
	body.collision_mask = 0
	body.set_meta("surface", surface)
	var cs := CollisionShape3D.new()
	var bs := BoxShape3D.new()
	bs.size = size
	cs.shape = bs
	body.add_child(cs)
	(parent if parent else static_root).add_child(body)
	return body


## Box placed in a local frame (origin + yaw), used by prop builders. Returns node.
func lbox(frame: Transform3D, local_center: Vector3, size: Vector3, m: Variant, surface: String = "",
		shadow: bool = true, vis_end: float = 0.0) -> Node3D:
	var p: Vector3 = frame * local_center
	var yaw: float = frame.basis.get_euler().y
	return box(p, size, m, surface, yaw, shadow, vis_end)


func lcyl(frame: Transform3D, local_center: Vector3, radius: float, height: float, m: Variant,
		surface: String = "", shadow: bool = true, top_radius: float = -1.0, segs: int = 12, vis_end: float = 0.0) -> Node3D:
	return cyl(frame * local_center, radius, height, m, surface, shadow, top_radius, segs, vis_end)


## Rotated wheel/cylinder lying on its side along the frame's x axis.
func wheel(frame: Transform3D, local_center: Vector3, radius: float, width: float) -> void:
	var mi := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = radius
	cm.bottom_radius = radius
	cm.height = width
	cm.radial_segments = 14
	cm.rings = 1
	mi.mesh = cm
	mi.material_override = mat("rubber")
	var t := Transform3D(frame.basis * Basis(Vector3(0, 0, 1), PI * 0.5), frame * local_center)
	mi.transform = t
	deco_root.add_child(mi)
	var hub := MeshInstance3D.new()
	var hm := CylinderMesh.new()
	hm.top_radius = radius * 0.55
	hm.bottom_radius = radius * 0.55
	hm.height = width + 0.02
	hm.radial_segments = 10
	hm.rings = 1
	hub.mesh = hm
	hub.material_override = mat("chrome")
	hub.transform = t
	hub.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	deco_root.add_child(hub)


# ---------------------------------------------------------------- signs, lights, markers

func label(text: String, pos: Vector3, rot_y: float, px: float, color: Color, energy: float = 3.0,
		font_size: int = 96, outline: Color = Color(0, 0, 0, 0)) -> Label3D:
	var l := Label3D.new()
	l.text = text
	l.position = pos
	l.rotation.y = rot_y
	l.pixel_size = px
	l.font_size = font_size
	l.modulate = Color(color.r * energy, color.g * energy, color.b * energy, 1.0)
	l.shaded = false
	l.double_sided = false
	l.outline_size = 0 if outline.a == 0.0 else 12
	l.outline_modulate = outline
	l.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	l.alpha_cut = Label3D.ALPHA_CUT_DISABLED
	deco_root.add_child(l)
	return l


func omni(pos: Vector3, color: Color, energy: float, range_m: float, shadow: bool = false,
		volumetric: float = 1.0, attenuation: float = 1.0) -> OmniLight3D:
	var l := OmniLight3D.new()
	l.position = pos
	l.light_color = color
	l.light_energy = energy
	l.omni_range = range_m
	l.omni_attenuation = attenuation
	l.light_volumetric_fog_energy = volumetric
	l.light_specular = 0.6
	if volumetric <= 0.6:
		l.light_volumetric_fog_energy = 0.0   # minor lights stay out of the fog pass
	if shadow and shadow_used < shadow_budget:
		l.shadow_enabled = true
		l.omni_shadow_mode = OmniLight3D.SHADOW_DUAL_PARABOLOID
		l.shadow_bias = 0.04
		l.shadow_normal_bias = 1.5
		shadow_used += 1
	l.distance_fade_enabled = true
	l.distance_fade_begin = 45.0
	l.distance_fade_length = 10.0
	l.distance_fade_shadow = 20.0   # perf: a lamp in another room keeps its light, drops its shadow pass (20-30 m)
	light_root.add_child(l)
	lights_made += 1
	return l


func spot(pos: Vector3, target: Vector3, color: Color, energy: float, range_m: float, angle_deg: float,
		shadow: bool = false, volumetric: float = 1.0) -> SpotLight3D:
	var l := SpotLight3D.new()
	l.position = pos
	var dir: Vector3 = (target - pos).normalized()
	var up: Vector3 = Vector3.UP if abs(dir.y) < 0.95 else Vector3.FORWARD
	l.basis = Basis.looking_at(dir, up)
	l.light_color = color
	l.light_energy = energy
	l.spot_range = range_m
	l.spot_angle = angle_deg
	l.spot_angle_attenuation = 0.8
	l.light_volumetric_fog_energy = volumetric
	if shadow and shadow_used < shadow_budget:
		l.shadow_enabled = true
		l.shadow_bias = 0.03
		l.shadow_normal_bias = 1.2
		shadow_used += 1
	l.distance_fade_enabled = true
	l.distance_fade_begin = 50.0
	l.distance_fade_length = 10.0
	# perf: a shadowed spot redraws its casters every frame something moves in its cone (~1100 draw calls,
	# 1.5-2 ms render CPU for the 3 street lamps while you are inside Sorrento, 30 m away): shadow fades 18-28 m
	l.distance_fade_shadow = 18.0
	light_root.add_child(l)
	lights_made += 1
	return l


## Cover marker. `threat_dir` = direction toward the threat (-basis.z). height "low"/"high", peek -1/0/+1.
func cover(pos: Vector3, threat_dir: Vector3, height: String = "low", peek: int = 0, area: String = "") -> Marker3D:
	var m := Marker3D.new()
	var d := Vector3(threat_dir.x, 0.0, threat_dir.z).normalized()
	m.transform = Transform3D(Basis.looking_at(d, Vector3.UP), Vector3(pos.x, 0.0, pos.z))
	m.set_meta("cover_height", height)
	m.set_meta("peek_side", peek)
	m.set_meta("area", area)
	m.add_to_group("cover")
	cover_root.add_child(m)
	return m


## Two markers, one on each side of an obstacle centred at `c`, protecting against `threat_dir` and its opposite.
func cover_pair(c: Vector3, threat_dir: Vector3, half_depth: float, height: String, peek: int, area: String) -> void:
	var d := Vector3(threat_dir.x, 0.0, threat_dir.z).normalized()
	cover(c - d * (half_depth + 0.45), d, height, peek, area)
	cover(c + d * (half_depth + 0.45), -d, height, -peek, area)


func model(id: String, xform: Transform3D, parent: Node3D = null) -> Node3D:
	if not has_asset(id) or asset_kind(id) != "models":
		return null
	var n: Variant = _assets.call("model", id)
	if not (n is Node3D):
		return null
	var nd: Node3D = n
	nd.transform = xform
	(parent if parent else deco_root).add_child(nd)
	return nd


## Instance a manifest model, rotate its longest horizontal axis onto local z, scale it uniformly to
## `length` along that axis, sit it on y=0 centred, place it at `xform`. `flip` turns it 180 degrees.
## Returns null when the id is not in the manifest (callers then build primitives).
func fit_model(ids: Array, xform: Transform3D, length: float, flip: bool = false, parent: Node3D = null) -> Node3D:
	for id: String in ids:
		if not has_asset(id) or asset_kind(id) != "models":
			continue
		var n: Variant = _assets.call("model", id)
		if not (n is Node3D):
			continue
		var inst: Node3D = n
		var holder := Node3D.new()
		holder.name = id
		holder.add_child(inst)
		var aabb: AABB = _mesh_aabb(inst, Transform3D.IDENTITY)
		if aabb.size == Vector3.ZERO:
			inst.queue_free()
			holder.free()
			continue
		var rot := Basis.IDENTITY
		var horiz_len: float = aabb.size.z
		if aabb.size.x > aabb.size.z:
			rot = Basis(Vector3.UP, PI * 0.5)
			horiz_len = aabb.size.x
		if flip:
			rot = Basis(Vector3.UP, PI) * rot
		# manifest models are real size: only nudge them toward the slot length
		var sc: float = clampf(length / max(horiz_len, 0.001), 0.92, 1.08)
		var c: Vector3 = aabb.get_center()
		inst.transform = Transform3D(rot.scaled(Vector3(sc, sc, sc)), Vector3.ZERO) * Transform3D(Basis.IDENTITY, -Vector3(c.x, aabb.position.y, c.z))
		holder.transform = xform
		(parent if parent else deco_root).add_child(holder)
		return holder
	return null


func _mesh_aabb(n: Node, xf: Transform3D) -> AABB:
	var out := AABB()
	var first: bool = true
	var t: Transform3D = xf
	if n is Node3D:
		t = xf * (n as Node3D).transform
	if n is MeshInstance3D and (n as MeshInstance3D).mesh:
		var a: AABB = t * (n as MeshInstance3D).mesh.get_aabb()
		out = a
		first = false
	for c in n.get_children():
		var ca: AABB = _mesh_aabb(c, t)
		if ca.size == Vector3.ZERO:
			continue
		if first:
			out = ca
			first = false
		else:
			out = out.merge(ca)
	return out


## Start loading every texture the level's materials will use on worker threads, so the
## sequential load() calls inside Assets.material() only wait for already-running loads.
func prefetch_textures() -> void:
	var seen := {}
	for key: String in SPECS:
		for aid: String in (SPECS[key] as Dictionary).get("assets", []):
			if not has_asset(aid) or asset_kind(aid) != "materials":
				continue
			var def: Variant = manifest_entry(aid).get("value", {})
			if def is Dictionary:
				for slot: String in ["albedo", "normal", "roughness", "ao", "metallic"]:
					var path: String = str((def as Dictionary).get(slot, ""))
					if path != "" and not seen.has(path) and ResourceLoader.exists(path):
						seen[path] = true
						ResourceLoader.load_threaded_request(path, "", true)
			break


# ---------------------------------------------------------------- real assets (v2)

static var _real_cache: Dictionary = {}


## Path of a real asset by its manifest "real" id (or a res:// path as is). "" when missing.
func real_path(id: String) -> String:
	var path: String = id
	if not id.begins_with("res://"):
		var e: Dictionary = manifest_entry(id)
		if String(e.get("section", "")) != "real":
			return ""
		var v: Variant = e.get("value", {})
		path = str((v as Dictionary).get("path", "")) if v is Dictionary else str(v)
	return path if path != "" and ResourceLoader.exists(path) else ""


func has_real(id: String) -> bool:
	return real_path(id) != ""


## Instance a real asset (Sketchfab / Poly Haven / v2kit / restaurant pack) at `xform`, visual only:
## its own colliders are removed (the level keeps its primitive colliders with surface tags, so
## gameplay and penetration stay under the level's control). `yaw_fix` turns the model about Y first
## (sketchfab cars + v2kit gen face -Z, buildings/kitchen/restaurant props face +Z).
## `vis_end` > 0 adds a visibility range (perf). Returns null when the asset is missing.
func real(id: String, xform: Transform3D, vis_end: float = 0.0, parent: Node3D = null, yaw_fix: float = 0.0,
		shadow: bool = true, keep_bodies: bool = false) -> Node3D:
	var path: String = real_path(id)
	if path == "":
		return null
	var ps: PackedScene = _real_cache.get(path) as PackedScene
	if ps == null:
		ps = load(path) as PackedScene
		if ps == null:
			return null
		_real_cache[path] = ps
	var n: Node3D = ps.instantiate() as Node3D
	if n == null:
		return null
	if not keep_bodies:
		for c: Node in n.find_children("*", "CollisionObject3D", true, false):
			c.get_parent().remove_child(c)
			c.free()
	for c: Node in n.find_children("*", "GeometryInstance3D", true, false):
		var gi: GeometryInstance3D = c
		if vis_end > 0.0:
			gi.visibility_range_end = vis_end
			gi.visibility_range_end_margin = 2.0
			gi.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF
		if not shadow:
			gi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	n.transform = xform * Transform3D(Basis(Vector3.UP, yaw_fix), Vector3.ZERO)
	(parent if parent else deco_root).add_child(n)
	return n


## Local AABB of a node's meshes (in the node's own frame).
func local_aabb(n: Node3D) -> AABB:
	return _mesh_aabb(n, n.transform.affine_inverse())
