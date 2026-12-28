extends Control
## OUTFIT '94 subtitles: speaker name in neon-red small caps above the line, soft black box, bottom centre.
## Listens to Game.subtitle(speaker, text, duration) when auto_connect is on. Call show_line() directly too.

const S := preload("res://ui94/scripts/ui94_style.gd")

@export var auto_connect: bool = true
@export var max_width: float = 1100.0
@export var bottom_margin: float = 150.0

var _panel: PanelContainer
var _speaker: Label
var _line: Label
var _t: float = 0.0


func _ready() -> void:
	if theme == null:
		theme = load(S.THEME_PATH)
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_panel = PanelContainer.new()
	_panel.theme_type_variation = "SubtitlePanel"
	_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_panel)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 0)
	_panel.add_child(v)
	_speaker = Label.new()
	_speaker.theme_type_variation = "SpeakerLabel"
	_speaker.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(_speaker)
	_line = Label.new()
	_line.theme_type_variation = "SubtitleLabel"
	_line.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_line.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	v.add_child(_line)
	_panel.modulate.a = 0.0
	var g: Node = get_node_or_null("/root/Game")
	if auto_connect and g != null and g.has_signal("subtitle"):
		g.connect("subtitle", show_line)


func show_line(speaker: String, text: String, duration: float = 3.0) -> void:
	# settings (AUDIO tab): subtitles on/off, size, speaker names
	var st: Dictionary = {}
	var g: Node = get_node_or_null("/root/Game")
	if g != null and g.get("settings") is Dictionary:
		st = g.get("settings")
	if not bool(st.get("subtitles", true)):
		return
	var k: float = float({"small": 0.82, "medium": 1.0, "large": 1.25, "huge": 1.55}.get(str(st.get("subtitle_size", "medium")), 1.0))
	_line.remove_theme_font_size_override("font_size")
	_speaker.remove_theme_font_size_override("font_size")
	_line.add_theme_font_size_override("font_size", int(round(_line.get_theme_font_size("font_size") * k)))
	_speaker.add_theme_font_size_override("font_size", int(round(_speaker.get_theme_font_size("font_size") * k)))
	_speaker.text = speaker.to_upper()
	_speaker.visible = speaker != "" and bool(st.get("speaker_names", true))
	_line.text = text
	# width: fit short lines, wrap long ones at max_width
	var f: Font = _line.get_theme_font("font")
	var fs: int = _line.get_theme_font_size("font_size")
	max_width = 1100.0 * maxf(k, 1.0)
	var w: float = minf(f.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x + 4.0, max_width)
	_line.custom_minimum_size = Vector2(w, 0)
	_panel.reset_size()
	_t = maxf(duration, 1.0)
	_layout.call_deferred()


func _layout() -> void:
	_panel.reset_size()
	_panel.position = Vector2((size.x - _panel.size.x) * 0.5, size.y - bottom_margin - _panel.size.y)


func _process(delta: float) -> void:
	_layout()
	if _t > 0.0:
		_t -= delta
		_panel.modulate.a = minf(1.0, _panel.modulate.a + delta * 8.0)
	else:
		_panel.modulate.a = maxf(0.0, _panel.modulate.a - delta * 3.0)
