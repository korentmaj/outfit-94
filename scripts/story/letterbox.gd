extends CanvasLayer
## S1 letterbox: 2.35:1 bars (tween 0.4 s), a lower-left caption (who / where), a centred title card,
## a full-screen fade and the "hold ESC to skip" hint with its fill bar. Layer 40: above the HUD, below menus.

const S := preload("res://ui94/scripts/ui94_style.gd")
const ASPECT := 2.35

var top: ColorRect
var bottom: ColorRect
var fade: ColorRect
var caption: Label
var caption_sub: Label
var title: Label
var skip_hint: Label
var skip_bar: ColorRect
var shown: bool = false
var _tw: Tween
var _cap_tw: Tween


func _ready() -> void:
	layer = 40
	process_mode = Node.PROCESS_MODE_ALWAYS
	fade = _rect(Color(0, 0, 0, 0))
	fade.set_anchors_preset(Control.PRESET_FULL_RECT)
	top = _rect(Color.BLACK)
	bottom = _rect(Color.BLACK)
	caption = _label(30, S.INK)
	caption_sub = _label(20, S.INK_DIM)
	title = _label(44, S.INK)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	title.modulate.a = 0.0
	skip_hint = _label(16, S.INK_FAINT)
	skip_hint.text = "HOLD ESC TO SKIP"
	skip_hint.modulate.a = 0.0
	skip_bar = _rect(S.NEON)
	skip_bar.size = Vector2(0, 2)
	caption.modulate.a = 0.0
	caption_sub.modulate.a = 0.0
	get_viewport().size_changed.connect(_layout)
	_layout()
	_set_bars(0.0)


func _rect(c: Color) -> ColorRect:
	var r := ColorRect.new()
	r.color = c
	r.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(r)
	return r


func _label(size: int, c: Color) -> Label:
	var l := Label.new()
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var f: Font = load(S.ROOT + "fonts/CourierPrime-Regular.ttf") if ResourceLoader.exists(S.ROOT + "fonts/CourierPrime-Regular.ttf") else null
	if f:
		l.add_theme_font_override("font", f)
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", c)
	l.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.8))
	l.add_theme_constant_override("shadow_offset_x", 2)
	l.add_theme_constant_override("shadow_offset_y", 2)
	add_child(l)
	return l


func _vs() -> Vector2:
	return get_viewport().get_visible_rect().size


func bar_height() -> float:
	var v: Vector2 = _vs()
	return maxf(0.0, (v.y - v.x / ASPECT) * 0.5)


func _layout() -> void:
	var v: Vector2 = _vs()
	var h: float = bar_height()
	top.size = Vector2(v.x, h)
	bottom.size = Vector2(v.x, h)
	caption.position = Vector2(v.x * 0.06, v.y - h - 96.0)
	caption_sub.position = Vector2(v.x * 0.06, v.y - h - 56.0)
	title.position = Vector2.ZERO
	title.size = v
	skip_hint.position = Vector2(v.x - 230.0, v.y - h * 0.5 - 12.0)
	skip_bar.position = Vector2(v.x - 230.0, v.y - h * 0.5 + 12.0)
	_set_bars(1.0 if shown else 0.0)


func _set_bars(k: float) -> void:
	var v: Vector2 = _vs()
	var h: float = bar_height()
	top.position = Vector2(0, -h + h * k)
	bottom.position = Vector2(0, v.y - h * k)


func show_bars(on: bool, dur: float = 0.4) -> void:
	shown = on
	if _tw:
		_tw.kill()
	_tw = create_tween()
	_tw.tween_method(_set_bars, 0.0 if on else 1.0, 1.0 if on else 0.0, dur)
	if not on:
		_tw.parallel().tween_property(caption, "modulate:a", 0.0, dur)
		_tw.parallel().tween_property(caption_sub, "modulate:a", 0.0, dur)
		_tw.parallel().tween_property(skip_hint, "modulate:a", 0.0, dur)
	else:
		_tw.parallel().tween_property(skip_hint, "modulate:a", 1.0, 1.0)


## Lower-left caption ("DON VITTORIO RUSSO" / "boss of the Taylor Street outfit"), fades out after `hold` s.
func show_caption(text: String, sub: String = "", hold: float = 4.0, speed: float = 1.0) -> void:
	caption.text = text
	caption_sub.text = sub
	if _cap_tw:
		_cap_tw.kill()
	_cap_tw = create_tween()
	_cap_tw.tween_property(caption, "modulate:a", 1.0, 0.5 / speed)
	_cap_tw.parallel().tween_property(caption_sub, "modulate:a", 1.0, 0.8 / speed)
	_cap_tw.tween_interval(hold / speed)
	_cap_tw.tween_property(caption, "modulate:a", 0.0, 0.6 / speed)
	_cap_tw.parallel().tween_property(caption_sub, "modulate:a", 0.0, 0.6 / speed)


## Centred title card (over the picture or over black). `hold` <= 0 keeps it until hide_title().
func show_title(text: String, hold: float = 3.0, speed: float = 1.0) -> void:
	title.text = text
	var tw := create_tween()
	tw.tween_property(title, "modulate:a", 1.0, 0.6 / speed)
	if hold > 0.0:
		tw.tween_interval(hold / speed)
		tw.tween_property(title, "modulate:a", 0.0, 0.8 / speed)


func hide_title(dur: float = 0.6) -> void:
	create_tween().tween_property(title, "modulate:a", 0.0, dur)


## Fade the whole screen to `alpha` (1 = black). Await the returned tween's `finished` to wait.
func fade_to(alpha: float, dur: float = 0.5) -> Tween:
	var tw := create_tween()
	tw.tween_property(fade, "color:a", alpha, maxf(0.01, dur))
	return tw


func set_skip_progress(k: float) -> void:
	skip_bar.size = Vector2(200.0 * clampf(k, 0.0, 1.0), 2)
	skip_hint.modulate.a = 1.0 if k > 0.0 or shown else 0.0
