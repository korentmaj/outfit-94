extends Control
## OUTFIT '94 minimap (CS-style radar). Round (default) or square frame, dark map look from a top-down
## orthographic render texture (minimap_dark.gdshader), compass ticks + rotating N, player arrow in the
## centre (map rotates with the player, forward = up), ally / enemy dots clamped to the rim, objective diamond.
##
## Feed it:  set_map_texture(sub_viewport.get_texture())   (camera: orthographic, size = meters, looking down,
##           -basis.z of the camera's "up" = player forward, like hud.gd does)
##           set_player(yaw)  and  set_blips(player_pos, [{pos: Vector3, enemy: bool}], objective_pos or null)

const S := preload("res://ui94/scripts/ui94_style.gd")

@export var diameter: float = 236.0
@export var round_frame: bool = true
@export var meters: float = 40.0       # world meters across the map (match the ortho camera size)

var _map: TextureRect
var _yaw: float = 0.0
var _blips: Array[Dictionary] = []      # {v: Vector2 (px from centre), enemy: bool}
var _objective: Variant = null          # Vector2 px from centre, or null
var _arrow: Texture2D
var _obj_icon: Texture2D
var _font: Font
var _ov: Control


func _ready() -> void:
	custom_minimum_size = Vector2(diameter, diameter)
	size = custom_minimum_size
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_map = TextureRect.new()
	_map.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_map.stretch_mode = TextureRect.STRETCH_SCALE
	_map.position = Vector2(6, 6)
	_map.size = Vector2(diameter - 12, diameter - 12)
	_map.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var m := ShaderMaterial.new()
	m.shader = S.shader("minimap_dark")
	m.set_shader_parameter("round_mask", round_frame)
	m.set_shader_parameter("grid_cells", meters / 2.0)
	_map.material = m
	add_child(_map)
	_ov = Control.new()
	_ov.size = size
	_ov.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_ov.draw.connect(_draw_frame)
	add_child(_ov)
	_arrow = S.icon("map_arrow")
	_obj_icon = S.icon("objective")
	_font = S.font("hud_bold", 600, 1)


func set_map_texture(tex: Texture2D) -> void:
	_map.texture = tex


func set_player(yaw: float) -> void:
	_yaw = yaw
	_ov.queue_redraw()


## items: [{pos: Vector3, enemy: bool}] in world space. objective: Vector3 or null.
func set_blips(player_pos: Vector3, items: Array, objective: Variant = null) -> void:
	_blips.clear()
	for it in items:
		var d: Dictionary = it
		_blips.append({"v": _to_map(d["pos"] - player_pos), "enemy": bool(d.get("enemy", false))})
	_objective = null if objective == null else _to_map((objective as Vector3) - player_pos)
	_ov.queue_redraw()


func _to_map(d: Vector3) -> Vector2:
	# same convention as hud.gd: rotate into player space, forward = up
	var lx: float = d.x * cos(_yaw) - d.z * sin(_yaw)
	var lz: float = d.x * sin(_yaw) + d.z * cos(_yaw)
	return Vector2(lx, lz) * (diameter - 12.0) / meters


func _clamp_rim(v: Vector2, inset: float) -> Vector2:
	var r: float = diameter * 0.5 - inset
	if round_frame:
		return v if v.length() <= r else v.normalized() * r
	return Vector2(clampf(v.x, -r, r), clampf(v.y, -r, r))


func _draw_frame() -> void:
	var c: Vector2 = Vector2(diameter, diameter) * 0.5
	var r: float = diameter * 0.5
	# frame
	if round_frame:
		_ov.draw_arc(c, r - 3.0, 0.0, TAU, 96, Color(0, 0, 0, 0.75), 6.0, true)
		_ov.draw_arc(c, r - 6.0, 0.0, TAU, 96, Color(S.INK, 0.85), 1.5, true)
		for i in 36:
			var a: float = float(i) / 36.0 * TAU - _yaw
			var dv: Vector2 = Vector2(sin(a), -cos(a))
			var long: bool = i % 9 == 0
			var l0: float = r - (14.0 if long else 10.0)
			_ov.draw_line(c + dv * l0, c + dv * (r - 6.0), Color(S.INK, 0.8 if long else 0.35), 2.0 if long else 1.0, true)
		# N marker on the rim (map rotates, so N moves)
		var na: float = -_yaw
		var np: Vector2 = c + Vector2(sin(na), -cos(na)) * (r - 24.0)
		_ov.draw_circle(np, 10.0, Color(0, 0, 0, 0.7))
		_ov.draw_string(_font, np + Vector2(-5.5, 7.0), "N", HORIZONTAL_ALIGNMENT_LEFT, -1, 19, S.NEON)
	else:
		var rect := Rect2(Vector2(3, 3), Vector2(diameter - 6, diameter - 6))
		_ov.draw_rect(rect, Color(0, 0, 0, 0.75), false, 6.0)
		_ov.draw_rect(rect.grow(-3.0), Color(S.INK, 0.85), false, 1.5)
		for k in 4:   # corner brackets
			var cx: float = 3.0 if k % 2 == 0 else diameter - 3.0
			var cy: float = 3.0 if k < 2 else diameter - 3.0
			var sx: float = 1.0 if k % 2 == 0 else -1.0
			var sy: float = 1.0 if k < 2 else -1.0
			_ov.draw_line(Vector2(cx, cy), Vector2(cx + 22.0 * sx, cy), S.INK, 3.0)
			_ov.draw_line(Vector2(cx, cy), Vector2(cx, cy + 22.0 * sy), S.INK, 3.0)
	# view cone
	var cone := PackedVector2Array([c, c + Vector2(-60, -86), c + Vector2(60, -86)])
	_ov.draw_colored_polygon(cone, Color(S.INK, 0.05))
	# blips
	for b in _blips:
		var v: Vector2 = _clamp_rim(b["v"], 12.0)
		var col: Color = S.ENEMY if b["enemy"] else S.ALLY
		if b["enemy"]:
			_ov.draw_circle(c + v, 6.0, Color(0, 0, 0, 0.75))
			_ov.draw_circle(c + v, 4.5, col)
		else:
			var dia := PackedVector2Array([c + v + Vector2(0, -6), c + v + Vector2(6, 0), c + v + Vector2(0, 6), c + v + Vector2(-6, 0)])
			_ov.draw_colored_polygon(dia, Color(0, 0, 0, 0.75))
			var dia2 := PackedVector2Array([c + v + Vector2(0, -4.5), c + v + Vector2(4.5, 0), c + v + Vector2(0, 4.5), c + v + Vector2(-4.5, 0)])
			_ov.draw_colored_polygon(dia2, col)
	if _objective != null:
		var ov: Vector2 = _clamp_rim(_objective as Vector2, 14.0)
		_ov.draw_texture_rect(_obj_icon, Rect2(c + ov - Vector2(10, 10), Vector2(20, 20)), false)
	# player arrow
	_ov.draw_texture_rect(_arrow, Rect2(c - Vector2(12, 13), Vector2(24, 24)), false)
