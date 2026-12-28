class_name PostFx
extends CanvasLayer
## Film pass over the graded frame: 35 mm grain, soft vignette, edge chromatic aberration (CanvasLayer 90).
## The grade itself (AgX tonemap + 3D LUT + bloom + lens dirt) lives in the Environment: scripts/fx/look.gd.
## VHS scanlines / bleed / tape wobble are OFF unless the player turns "VHS effect" on in FILTERS.
## PostFx.apply(root) is called once after the level is built. `--fx=off` disables everything here.

const SHADER_PATH := "res://shaders/film_grade.gdshader"
const LOOK_PATH := "res://scripts/fx/look.gd"
const LAYER_NAME := "PostFxLayer"

## Defaults, all subtle. Change at runtime with PostFx.set_param(root, name, value).
## The VHS group is only used when settings "vhs" is on.
const PARAMS := {
	"grain_amount": 0.05,
	"grain_size": 1.35,
	"vignette_amount": 0.42,
	"vignette_softness": 0.7,
	"aberration": 0.0014,
	"scanline_amount": 0.03,
	"scanline_count": 540.0,
	"jitter_amount": 0.002,
	"jitter_chance": 0.04,
	"band_amount": 0.04,
	"band_speed": 0.03,
	"bleed_amount": 0.0009,
}


static func apply(root: Node) -> void:
	var args: Dictionary = _args(root)
	var we: WorldEnvironment = _find_env(root)
	if String(args.get("fx", "on")) == "off":
		if we and we.environment:
			we.environment.adjustment_enabled = false
		return
	if we and we.environment:
		_grade(we.environment, 1.0)
	if root.get_node_or_null(LAYER_NAME) != null:
		return
	var layer := CanvasLayer.new()
	layer.name = LAYER_NAME
	layer.layer = 90
	var rect := ColorRect.new()
	rect.name = "Film"
	rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	rect.set_anchors_preset(Control.PRESET_FULL_RECT)
	var mat := ShaderMaterial.new()
	mat.shader = load(SHADER_PATH)
	for k: String in PARAMS:
		mat.set_shader_parameter(k, PARAMS[k])
	rect.material = mat
	layer.add_child(rect)
	root.add_child(layer)
	apply_settings(root)


## Reads the FILTERS options from Game.settings (film_grain, vhs, chromatic, vignette, grade 0..1, reduce_flash)
## and sets the film shader + environment grade. Called by apply() and live by the settings store.
static func apply_settings(root: Node) -> void:
	var s: Dictionary = {}
	var g: Node = root.get_tree().root.get_node_or_null("Game") if root.is_inside_tree() else null
	if g and g.get("settings") is Dictionary:
		s = g.get("settings")
	var on := func(k: String) -> float: return 1.0 if bool(s.get(k, true)) else 0.0
	var vhs: float = 1.0 if bool(s.get("vhs", false)) else 0.0
	var calm: float = 0.0 if bool(s.get("reduce_flash", false)) else 1.0
	set_param(root, "grain_amount", PARAMS["grain_amount"] * on.call("film_grain"))
	set_param(root, "aberration", PARAMS["aberration"] * on.call("chromatic"))
	set_param(root, "vignette_amount", PARAMS["vignette_amount"] * on.call("vignette"))
	set_param(root, "scanline_amount", PARAMS["scanline_amount"] * vhs)
	set_param(root, "bleed_amount", PARAMS["bleed_amount"] * vhs)
	set_param(root, "jitter_amount", PARAMS["jitter_amount"] * vhs * calm)
	set_param(root, "jitter_chance", PARAMS["jitter_chance"] * vhs * calm)
	set_param(root, "band_amount", PARAMS["band_amount"] * vhs * calm)
	var we: WorldEnvironment = _find_env(root)
	if we and we.environment and String(_args(root).get("fx", "on")) != "off":
		_grade(we.environment, clampf(float(s.get("grade", 1.0)), 0.0, 1.0))


static func set_param(root: Node, param: String, value: Variant) -> void:
	var rect: ColorRect = root.get_node_or_null(LAYER_NAME + "/Film") as ColorRect
	if rect and rect.material is ShaderMaterial:
		(rect.material as ShaderMaterial).set_shader_parameter(param, value)


static func set_enabled(root: Node, on: bool) -> void:
	var layer: CanvasLayer = root.get_node_or_null(LAYER_NAME) as CanvasLayer
	if layer:
		layer.visible = on


## The one film grade: the 1994 night-stock 3D LUT from Look, blended toward neutral by strength
## (settings: FILTERS > COLOUR GRADE). Contrast/saturation live in the LUT, so the adjustments stay neutral.
static func _grade(env: Environment, strength: float) -> void:
	env.adjustment_enabled = true
	env.adjustment_brightness = 1.0
	env.adjustment_contrast = 1.0
	env.adjustment_saturation = 1.0
	if ResourceLoader.exists(LOOK_PATH):
		env.adjustment_color_correction = (load(LOOK_PATH) as Script).call("lut_texture", strength)


static func _find_env(n: Node) -> WorldEnvironment:
	if n is WorldEnvironment:
		return n as WorldEnvironment
	for c in n.get_children():
		var r: WorldEnvironment = _find_env(c)
		if r:
			return r
	return null


static func _args(root: Node) -> Dictionary:
	var g: Node = root.get_tree().root.get_node_or_null("Game") if root.is_inside_tree() else null
	if g and g.get("args") is Dictionary:
		return g.get("args")
	var d := {}
	for a in OS.get_cmdline_user_args():
		var kv := a.trim_prefix("--").split("=", true, 1)
		d[kv[0]] = kv[1] if kv.size() > 1 else "1"
	return d
