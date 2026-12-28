extends RefCounted
## OUTFIT '94 UI palette, fonts and small helpers. No class_name on purpose (no global name clash):
##     const S := preload("res://ui94/scripts/ui94_style.gd")

const ROOT := "res://ui94/"
const THEME_PATH := "res://ui94/theme/outfit94_theme.tres"

const INK := Color(0.93, 0.9, 0.82)              # warm paper white, all main text
const INK_DIM := Color(0.93, 0.9, 0.82, 0.55)
const INK_FAINT := Color(0.93, 0.9, 0.82, 0.22)
const NEON := Color(1.0, 0.17, 0.2)              # neon red accent (selection, speaker, kill marker)
const NEON_GLOW := Color(1.0, 0.1, 0.12, 0.55)
const BLOOD := Color(0.7, 0.05, 0.04)
const NIGHT := Color(0.022, 0.026, 0.04)
const PANEL := Color(0.03, 0.028, 0.026, 0.72)
const PAPER := Color(0.88, 0.85, 0.77)
const PRINT := Color(0.1, 0.09, 0.085)          # newspaper ink
const STAMP := Color(0.72, 0.1, 0.08, 0.85)      # red rubber stamp on paper
const ALLY := Color(0.3, 0.95, 0.42)       # friend green (minimap dots, ally name tag)
const ENEMY := Color(1.0, 0.22, 0.2)

static var _fonts: Dictionary = {}


## name: "display" (Oswald, weight via wght axis), "type" / "type_bold" (Courier Prime),
## "hud" / "hud_bold" (Barlow Condensed Medium / SemiBold). spacing = extra px per glyph (tracking).
static func font(name: String, weight: int = 600, spacing: int = 0) -> Font:
	var key: String = "%s|%d|%d" % [name, weight, spacing]
	if _fonts.has(key):
		return _fonts[key]
	var file: String = "Oswald-Variable.ttf"
	match name:
		"type":
			file = "CourierPrime-Regular.ttf"
		"type_bold":
			file = "CourierPrime-Bold.ttf"
		"hud":
			file = "BarlowCondensed-Medium.ttf"
		"hud_bold":
			file = "BarlowCondensed-SemiBold.ttf"
	var base: Font = load(ROOT + "fonts/" + file)
	var fv := FontVariation.new()
	fv.base_font = base
	if name == "display":
		fv.variation_opentype = {TextServerManager.get_primary_interface().name_to_tag("wght"): weight}
	fv.spacing_glyph = spacing
	_fonts[key] = fv
	return fv


static func label(text: String, font_name: String, size: int, col: Color = INK, weight: int = 600, spacing: int = 0, shadow: bool = true) -> Label:
	var l := Label.new()
	l.text = text
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var ls := LabelSettings.new()
	ls.font = font(font_name, weight, spacing)
	ls.font_size = size
	ls.font_color = col
	if shadow:
		ls.shadow_color = Color(0, 0, 0, 0.55)
		ls.shadow_offset = Vector2(1, 2)
		ls.shadow_size = 3
	l.label_settings = ls
	return l


static func icon(name: String) -> Texture2D:
	return load(ROOT + "icons/" + name + ".svg")


static func shader(name: String) -> Shader:
	return load(ROOT + "shaders/" + name + ".gdshader")


static func full_rect(c: Control) -> Control:
	c.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	c.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return c


## Full-screen VHS overlay (reads the screen texture). Put it as the LAST child of a screen.
static func vhs_overlay(strength: float = 1.0, dim: float = 0.0, desat: float = 0.0) -> ColorRect:
	var r := ColorRect.new()
	full_rect(r)
	var m := ShaderMaterial.new()
	m.shader = shader("vhs_overlay")
	m.set_shader_parameter("strength", strength)
	m.set_shader_parameter("dim", dim)
	m.set_shader_parameter("desat", desat)
	r.material = m
	return r


static func fmt_time(secs: float) -> String:
	var s: int = int(secs)
	return "%d:%02d" % [s / 60, s % 60]
