extends CanvasLayer
## S2 choice menu: 2-3 options (title + one line), keys 1/2/3 or mouse, optional timeout with a default.
## `await ask(choice_id, options, timeout, default_id)` returns the option id; emits Game.choice_made and logs
## Game.log_event("choice", {id, option}). Player input is locked by the caller (cutscene player) while it shows.
## Test mode: picks --choice=<id> when it is one of the options, else the first option, after 0.3 s.

const S := preload("res://ui94/scripts/ui94_style.gd")

signal chosen(option: String)

var _box: VBoxContainer
var _bar: ColorRect
var _timer_bar: ColorRect
var _options: Array = []
var _open: bool = false
var _result: String = ""
var _prev_mouse: Input.MouseMode = Input.MOUSE_MODE_VISIBLE


func _ready() -> void:
	layer = 45
	process_mode = Node.PROCESS_MODE_ALWAYS


func _game() -> Node:
	return get_node_or_null("/root/Game")


func _test_mode() -> bool:
	var g: Node = _game()
	return g != null and bool(g.get("test_mode"))


## options: [{id, title, sub}]. timeout <= 0 = no timer.
func ask(choice_id: String, options: Array, timeout: float = 0.0, default_id: String = "") -> String:
	_options = options
	_result = ""
	_build(options, timeout > 0.0)
	_open = true
	if not _test_mode():
		_prev_mouse = Input.mouse_mode
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	var g: Node = _game()
	var args: Dictionary = g.get("args") if g and g.get("args") is Dictionary else {}
	if _test_mode():
		var want: String = str(args.get("choice", ""))
		var pick: String = str((options[0] as Dictionary).get("id", ""))
		for o: Dictionary in options:
			if str(o.get("id", "")) == want:
				pick = want
		get_tree().create_timer(0.3, true, false, true).timeout.connect(func() -> void: _pick(pick))
	elif timeout > 0.0:
		_run_timer(timeout, default_id if default_id != "" else str((options[options.size() - 1] as Dictionary).get("id", "")))
	var res: String = await chosen
	_open = false
	if not _test_mode():
		Input.mouse_mode = _prev_mouse
	var tw := create_tween()
	tw.tween_property(_box, "modulate:a", 0.0, 0.25)
	tw.tween_callback(_clear)
	if g:
		if g.has_signal("choice_made"):
			g.emit_signal("choice_made", choice_id, res)
		if g.has_method("log_event"):
			g.call("log_event", "choice", {"id": choice_id, "option": res})
	return res


func _run_timer(timeout: float, default_id: String) -> void:
	var el: float = 0.0
	while _open and el < timeout:
		await get_tree().process_frame
		el += get_process_delta_time() / maxf(Engine.time_scale, 0.01)
		if _timer_bar:
			_timer_bar.custom_minimum_size.x = 520.0 * (1.0 - el / timeout)
	if _open:
		_pick(default_id)


func _pick(id: String) -> void:
	if not _open or _result != "":
		return
	_result = id
	chosen.emit(id)


func _clear() -> void:
	for c: Node in get_children():
		c.queue_free()
	_box = null
	_timer_bar = null


func _build(options: Array, timed: bool) -> void:
	_clear()
	var theme_res: Theme = load(S.THEME_PATH) if ResourceLoader.exists(S.THEME_PATH) else null
	var holder := Control.new()
	holder.set_anchors_preset(Control.PRESET_FULL_RECT)
	holder.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if theme_res:
		holder.theme = theme_res
	add_child(holder)
	_box = VBoxContainer.new()
	_box.add_theme_constant_override("separation", 10)
	_box.set_anchors_preset(Control.PRESET_CENTER_LEFT)
	_box.position = Vector2(get_viewport().get_visible_rect().size.x * 0.06, get_viewport().get_visible_rect().size.y * 0.5 - 40.0 * options.size())
	holder.add_child(_box)
	for i: int in options.size():
		var o: Dictionary = options[i]
		var b := Button.new()
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		b.custom_minimum_size = Vector2(560, 64)
		b.text = "%d   %s" % [i + 1, str(o.get("title", ""))]
		if str(o.get("sub", "")) != "":
			b.text += "\n     " + str(o.get("sub", ""))
		b.add_theme_font_size_override("font_size", 22)
		b.focus_mode = Control.FOCUS_ALL
		var oid: String = str(o.get("id", ""))
		b.pressed.connect(func() -> void: _pick(oid))
		_box.add_child(b)
	if timed:
		_timer_bar = ColorRect.new()
		_timer_bar.color = S.NEON
		_timer_bar.custom_minimum_size = Vector2(520, 2)
		_timer_bar.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
		_box.add_child(_timer_bar)
	_box.modulate.a = 0.0
	create_tween().tween_property(_box, "modulate:a", 1.0, 0.3)
	if not _test_mode() and _box.get_child_count() > 0:
		(_box.get_child(0) as Control).grab_focus.call_deferred()


func _input(event: InputEvent) -> void:
	if not _open:
		return
	if event is InputEventKey and event.pressed and not event.echo:
		var k: Key = (event as InputEventKey).physical_keycode
		var idx: int = [KEY_1, KEY_2, KEY_3, KEY_KP_1, KEY_KP_2, KEY_KP_3].find(k) % 3
		if [KEY_1, KEY_2, KEY_3, KEY_KP_1, KEY_KP_2, KEY_KP_3].has(k) and idx < _options.size():
			_pick(str((_options[idx] as Dictionary).get("id", "")))
			get_viewport().set_input_as_handled()
		elif event.is_action("pause"):
			get_viewport().set_input_as_handled()
