extends Control
## OUTFIT '94 title screen. Procedural snowy Chicago night (shader), neon-red flickering title,
## VHS OSD in the corner, a text menu and a VHS overlay on top. Builds itself in _ready().
## Signals only; the game decides what happens.

signal start_pressed
signal options_pressed
signal quit_pressed

const S := preload("res://ui94/scripts/ui94_style.gd")

var backdrop: ColorRect
var title: Label
var title_glow: Label
var tagline: Label
var menu: VBoxContainer
var osd: Label
var osd_time: Label
var _t: float = 0.0
var _flicker: float = 1.0


func _ready() -> void:
	theme = load(S.THEME_PATH)
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	backdrop = ColorRect.new()
	S.full_rect(backdrop)
	var m := ShaderMaterial.new()
	m.shader = S.shader("title_backdrop")
	backdrop.material = m
	add_child(backdrop)
	resized.connect(_on_resized)

	# title block, left third, low: lets the skyline breathe
	var block := VBoxContainer.new()
	block.set_anchors_preset(Control.PRESET_CENTER_LEFT)
	block.position = Vector2(150, -300)
	block.add_theme_constant_override("separation", -6)
	block.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(block)
	var pre := S.label("A CHICAGO STORY", "hud_bold", 24, S.INK_DIM, 600, 10)
	block.add_child(pre)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 34)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	block.add_child(row)
	row.add_child(S.label("OUTFIT", "display", 168, S.INK, 700, 8))
	# '94 as a red neon tube: wide soft halo + mid glow + hot core with a red rim
	var neon := Control.new()
	neon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var f: Font = S.font("display", 700, 8)
	neon.custom_minimum_size = f.get_string_size("'94", HORIZONTAL_ALIGNMENT_LEFT, -1, 168) + Vector2(0, 20)
	row.add_child(neon)
	title_glow = S.label("'94", "display", 168, Color(1.0, 0.1, 0.12, 0.0), 700, 8, false)
	title_glow.label_settings.outline_size = 44
	title_glow.label_settings.outline_color = Color(1.0, 0.08, 0.1, 0.13)
	var halo := ColorRect.new()
	halo.mouse_filter = Control.MOUSE_FILTER_IGNORE
	halo.position = Vector2(-120, -60)
	halo.size = neon.custom_minimum_size + Vector2(240, 120)
	var hm := ShaderMaterial.new()
	var hs := Shader.new()
	hs.code = "shader_type canvas_item;\nuniform vec4 c : source_color = vec4(1.0, 0.1, 0.12, 0.42);\nvoid fragment(){ vec2 p = (UV - 0.5) * vec2(1.0, 1.25); float a = exp(-dot(p, p) * 9.0); COLOR = vec4(c.rgb, c.a * a); }"
	hm.shader = hs
	halo.material = hm
	title_glow.add_child(halo)
	neon.add_child(title_glow)
	var mid := S.label("'94", "display", 168, Color(1.0, 0.1, 0.12, 0.0), 700, 8, false)
	mid.label_settings.outline_size = 16
	mid.label_settings.outline_color = Color(1.0, 0.12, 0.14, 0.35)
	title_glow.add_child(mid)
	title = S.label("'94", "display", 168, Color(1.0, 0.86, 0.84), 700, 8, false)
	title.label_settings.outline_size = 5
	title.label_settings.outline_color = S.NEON
	neon.add_child(title)
	var rule := ColorRect.new()
	rule.color = S.NEON
	rule.custom_minimum_size = Vector2(520, 4)
	rule.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	block.add_child(rule)
	var gap := Control.new()
	gap.custom_minimum_size = Vector2(0, 18)
	block.add_child(gap)
	tagline = S.label("CHICAGO, DECEMBER 1994.   ONE NIGHT.   ONE WAY OUT.", "type_bold", 24, S.INK, 700, 1)
	block.add_child(tagline)

	menu = VBoxContainer.new()
	menu.set_anchors_preset(Control.PRESET_CENTER_LEFT)
	menu.position = Vector2(128, 40)
	menu.add_theme_constant_override("separation", 6)
	add_child(menu)
	_add_item("NEW GAME", start_pressed)
	_add_item("OPTIONS", options_pressed)
	_add_item("QUIT", quit_pressed)

	# VHS on-screen display
	osd = S.label("PLAY \u25B6", "type_bold", 34, Color(0.95, 0.97, 1.0), 700, 2)
	osd.position = Vector2(64, 48)
	add_child(osd)
	osd_time = S.label("DEC.23 1994\n11:47 PM", "type_bold", 30, Color(0.95, 0.97, 1.0), 700, 2)
	osd_time.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	osd_time.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	osd_time.position = Vector2(-330, -140)
	osd_time.size = Vector2(270, 90)
	add_child(osd_time)
	var sp := S.label("SP", "type_bold", 30, Color(0.95, 0.97, 1.0), 700, 2)
	sp.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	sp.position = Vector2(-120, 48)
	add_child(sp)
	var foot := S.label("A FICTIONAL STORY. ANY RESEMBLANCE TO REAL PERSONS IS COINCIDENTAL.", "hud", 16, S.INK_FAINT, 500, 3)
	foot.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	foot.position = Vector2(-330, -54)
	add_child(foot)

	add_child(S.vhs_overlay(0.85))
	_on_resized()
	if menu.get_child_count() > 0:
		(menu.get_child(0) as Button).grab_focus.call_deferred()


func _add_item(text: String, sig: Signal) -> void:
	var b := Button.new()
	b.text = text
	b.alignment = HORIZONTAL_ALIGNMENT_LEFT
	b.custom_minimum_size = Vector2(380, 58)
	b.pressed.connect(func() -> void: sig.emit())
	b.mouse_entered.connect(b.grab_focus)
	menu.add_child(b)


func _on_resized() -> void:
	if backdrop and backdrop.material:
		(backdrop.material as ShaderMaterial).set_shader_parameter("aspect", maxf(size.x, 1.0) / maxf(size.y, 1.0))


func _process(delta: float) -> void:
	_t += delta
	# neon flicker: mostly steady, short irregular drop-outs
	var n: float = sin(_t * 31.0) * sin(_t * 7.3) * sin(_t * 1.7)
	_flicker = 1.0 if n < 0.55 else 0.35
	title_glow.modulate.a = (0.8 + 0.2 * sin(_t * 2.1)) * _flicker
	title.label_settings.outline_color = Color(S.NEON, 0.35 + 0.65 * _flicker)
	title.label_settings.font_color = Color(1.0, 0.86, 0.84).lerp(Color(0.55, 0.3, 0.3), 1.0 - _flicker)
	osd.visible = fmod(_t, 4.0) < 3.0
