extends Control
## OUTFIT '94 end-of-level card: mission complete ("YOU MADE IT OUT") or death ("YOU'RE DONE, DON VITO").
## Movie end-card layout: typed dateline, big title, one line of story, four stats that count up
## (KILLS, ACCURACY, HEADSHOTS, TIME), a rubber stamp, key hints. Sits on top of the frozen game frame.
## API: show_result(success, stats, elapsed_s). With auto_connect it listens to Game.level_finished itself.

signal restart_pressed
signal quit_pressed

const S := preload("res://ui94/scripts/ui94_style.gd")

@export var auto_connect: bool = true

var _overlay: ColorRect
var _black: ColorRect
var _dateline: Label
var _title: Label
var _line: Label
var _stamp: PanelContainer
var _stamp_label: Label
var _stat_values: Array[Label] = []
var _stat_targets: Array[float] = []
var _stat_fmt: Array[String] = []
var _t: float = -1.0
var _success: bool = true


func _ready() -> void:
	theme = load(S.THEME_PATH)
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	process_mode = Node.PROCESS_MODE_ALWAYS
	visible = false
	_overlay = S.vhs_overlay(1.0, 0.6, 1.0)
	add_child(_overlay)
	_black = ColorRect.new()
	S.full_rect(_black)
	_black.color = Color(0, 0, 0, 0.35)
	add_child(_black)

	var v := VBoxContainer.new()
	v.set_anchors_preset(Control.PRESET_CENTER_LEFT)
	v.position = Vector2(180, -290)
	v.add_theme_constant_override("separation", 10)
	add_child(v)
	_dateline = S.label("", "type_bold", 24, S.INK_DIM, 700, 1)
	v.add_child(_dateline)
	_title = S.label("", "display", 132, S.INK, 700, 6)
	v.add_child(_title)
	_line = S.label("", "type", 28, S.INK, 400)
	v.add_child(_line)
	var gap := Control.new()
	gap.custom_minimum_size = Vector2(0, 50)
	v.add_child(gap)
	var stats := HBoxContainer.new()
	stats.add_theme_constant_override("separation", 0)
	v.add_child(stats)
	for name in ["KILLS", "ACCURACY", "HEADSHOTS", "TIME"]:
		var col := VBoxContainer.new()
		col.custom_minimum_size = Vector2(300, 0)
		col.add_theme_constant_override("separation", -4)
		var top := ColorRect.new()
		top.color = S.INK_FAINT
		top.custom_minimum_size = Vector2(260, 2)
		top.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
		col.add_child(top)
		var gap2 := Control.new()
		gap2.custom_minimum_size = Vector2(0, 10)
		col.add_child(gap2)
		col.add_child(S.label(name, "hud_bold", 20, S.INK_DIM, 600, 5))
		var val := S.label("0", "display", 84, S.INK, 600, 2)
		col.add_child(val)
		_stat_values.append(val)
		stats.add_child(col)

	_stamp = PanelContainer.new()
	var sb := StyleBoxFlat.new()
	sb.draw_center = false
	sb.border_color = S.NEON
	sb.set_border_width_all(6)
	sb.set_corner_radius_all(4)
	sb.content_margin_left = 26
	sb.content_margin_right = 26
	sb.content_margin_top = 4
	sb.content_margin_bottom = 4
	_stamp.add_theme_stylebox_override("panel", sb)
	_stamp.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	_stamp.position = Vector2(-560, 600)
	_stamp.rotation = deg_to_rad(-9.0)
	_stamp.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_stamp.resized.connect(func() -> void: _stamp.pivot_offset = _stamp.size * 0.5)
	_stamp_label = S.label("", "display", 72, S.NEON, 700, 10, false)
	_stamp.add_child(_stamp_label)
	add_child(_stamp)

	var hint := S.label("R   RESTART            ESC   QUIT", "hud_bold", 22, S.INK_DIM, 600, 6)
	hint.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
	hint.position = Vector2(184, -110)
	add_child(hint)

	var g: Node = get_node_or_null("/root/Game")
	if auto_connect and g != null and g.has_signal("level_finished"):
		g.connect("level_finished", _on_level_finished)


func _on_level_finished(success: bool) -> void:
	var g: Node = get_node_or_null("/root/Game")
	var st: Dictionary = {}
	var secs: float = 0.0
	if g != null:
		st = g.get("stats")
		secs = float(g.call("elapsed_s"))
	show_result(success, st, secs)


## stats uses Game.stats keys: kills, headshots, shots, hits (wallbang_kills optional).
func show_result(success: bool, stats: Dictionary, elapsed_s: float) -> void:
	_success = success
	var shots: int = int(stats.get("shots", 0))
	var acc: float = 100.0 * float(stats.get("hits", 0)) / float(maxi(shots, 1))
	_stat_targets = [float(stats.get("kills", 0)), acc, float(stats.get("headshots", 0)), elapsed_s]
	_stat_fmt = ["%d", "%d%%", "%d", "time"]
	if success:
		_dateline.text = "SATURDAY, DECEMBER 24, 1994  \u00B7  12:31 AM  \u00B7  WEST TAYLOR STREET"
		_title.text = "YOU MADE IT OUT"
		_title.label_settings.font_color = S.INK
		_line.text = "The car pulls away into the snow. Behind it, sirens."
		_stamp_label.text = "SURVIVED"
		_overlay.material.set("shader_parameter/desat", 0.6)
		_overlay.material.set("shader_parameter/dim", 0.55)
	else:
		_dateline.text = "FRIDAY, DECEMBER 23, 1994  \u00B7  TRATTORIA SORRENTO"
		_title.text = "YOU'RE DONE, DON VITO"
		_title.label_settings.font_color = S.NEON
		_line.text = "Chicago, 1994. The outfit buries its boss."
		_stamp_label.text = "DECEASED"
		_overlay.material.set("shader_parameter/desat", 1.0)
		_overlay.material.set("shader_parameter/dim", 0.65)
	visible = true
	_t = 0.0
	_update_stats(0.0)


## Jump to the end of the count-up (used by screenshots).
func finish_now() -> void:
	_t = 10.0
	_update_stats(1.0)


func _update_stats(k: float) -> void:
	for i in _stat_values.size():
		if i >= _stat_targets.size():
			break
		var x: float = _stat_targets[i] * k
		if _stat_fmt[i] == "time":
			_stat_values[i].text = S.fmt_time(x)
		else:
			_stat_values[i].text = _stat_fmt[i] % int(round(x))


func _process(delta: float) -> void:
	if _t < 0.0:
		return
	_t += delta
	var k: float = clampf((_t - 0.6) / 1.4, 0.0, 1.0)
	_update_stats(1.0 - pow(1.0 - k, 3.0))
	_title.modulate.a = clampf(_t / 0.5, 0.0, 1.0)
	_stamp.modulate.a = 1.0 if _t > 2.1 else 0.0
	_stamp.scale = Vector2.ONE * (1.0 + 0.4 * clampf(1.0 - (_t - 2.1) / 0.12, 0.0, 1.0))


func _unhandled_input(event: InputEvent) -> void:
	if not visible:
		return
	if event is InputEventKey and (event as InputEventKey).pressed:
		var k: Key = (event as InputEventKey).keycode
		if k == KEY_R:
			restart_pressed.emit()
		elif k == KEY_ESCAPE:
			quit_pressed.emit()
