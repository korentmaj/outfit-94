extends Control
## OUTFIT '94 pause menu: the game behind turns into a paused VHS tape (dim, desaturated, scanlines,
## "PAUSE" OSD), a text menu on the left, sensitivity slider. Process mode ALWAYS so it works while paused.
## API: open() / close(). Signals for the game. Reads/writes Game.settings["mouse_sens"] if Game exists.

signal resume_pressed
signal restart_pressed
signal quit_pressed
signal options_pressed

const S := preload("res://ui94/scripts/ui94_style.gd")

var menu: VBoxContainer
var sens_slider: HSlider
var objective_line: Label
var _t: float = 0.0
var _osd: Label


func _ready() -> void:
	theme = load(S.THEME_PATH)
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	process_mode = Node.PROCESS_MODE_ALWAYS
	# the VHS overlay first: it dims and desaturates the frozen game frame under the menu
	add_child(S.vhs_overlay(1.0, 0.55, 0.85))

	var band := ColorRect.new()
	band.color = Color(0, 0, 0, 0.45)
	band.set_anchors_preset(Control.PRESET_LEFT_WIDE)
	band.offset_right = 720
	band.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(band)
	var edge := ColorRect.new()
	edge.color = Color(S.NEON, 0.8)
	edge.set_anchors_preset(Control.PRESET_LEFT_WIDE)
	edge.offset_left = 720
	edge.offset_right = 722
	edge.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(edge)

	_osd = S.label("\u2759\u2759 PAUSE", "type_bold", 40, Color(0.95, 0.97, 1.0), 700, 2)
	_osd.position = Vector2(64, 48)
	add_child(_osd)

	var v := VBoxContainer.new()
	v.set_anchors_preset(Control.PRESET_CENTER_LEFT)
	v.position = Vector2(120, -250)
	v.add_theme_constant_override("separation", 8)
	add_child(v)
	var h := S.label("PAUSED", "display", 96, S.INK, 700, 8)
	v.add_child(h)
	objective_line = S.label("OBJECTIVE  \u2014  GET TO THE CAR", "hud_bold", 20, S.INK_DIM, 600, 3)
	v.add_child(objective_line)
	var gap := Control.new()
	gap.custom_minimum_size = Vector2(0, 26)
	v.add_child(gap)
	menu = VBoxContainer.new()
	menu.add_theme_constant_override("separation", 4)
	v.add_child(menu)
	_item("RESUME", resume_pressed)
	_item("RESTART", restart_pressed)
	_item("OPTIONS", options_pressed)
	_item("QUIT TO DESKTOP", quit_pressed)
	var gap2 := Control.new()
	gap2.custom_minimum_size = Vector2(0, 28)
	v.add_child(gap2)
	v.add_child(S.label("MOUSE SENSITIVITY", "hud_bold", 18, S.INK_DIM, 600, 4))
	sens_slider = HSlider.new()
	sens_slider.min_value = 0.0005
	sens_slider.max_value = 0.006
	sens_slider.step = 0.0001
	sens_slider.custom_minimum_size = Vector2(420, 30)
	sens_slider.value = _get_sens()
	sens_slider.value_changed.connect(_set_sens)
	v.add_child(sens_slider)
	var hint := S.label("ESC  RESUME", "hud_bold", 18, S.INK_FAINT, 600, 4)
	hint.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
	hint.position = Vector2(124, -80)
	add_child(hint)


func _item(text: String, sig: Signal) -> void:
	var b := Button.new()
	b.text = text
	b.alignment = HORIZONTAL_ALIGNMENT_LEFT
	b.custom_minimum_size = Vector2(440, 56)
	b.pressed.connect(func() -> void: sig.emit())
	b.mouse_entered.connect(b.grab_focus)
	menu.add_child(b)


func open(objective: String = "") -> void:
	if objective != "":
		objective_line.text = "OBJECTIVE  \u2014  " + objective.to_upper()
	visible = true
	sens_slider.value = _get_sens()
	(menu.get_child(0) as Button).grab_focus()


## Focus back on the menu (after the options screen closes).
func refocus() -> void:
	sens_slider.value = _get_sens()
	(menu.get_child(2) as Button).grab_focus()


func close() -> void:
	visible = false


func _get_sens() -> float:
	var g: Node = get_node_or_null("/root/Game")
	if g != null:
		var st: Variant = g.get("settings")
		if st is Dictionary:
			return float((st as Dictionary).get("mouse_sens", 0.0022))
	return 0.0022


func _set_sens(x: float) -> void:
	var g: Node = get_node_or_null("/root/Game")
	if g != null:
		var st: Variant = g.get("settings")
		if st is Dictionary:
			(st as Dictionary)["mouse_sens"] = x


func _process(delta: float) -> void:
	_t += delta
	_osd.visible = fmod(_t, 1.6) < 1.1
