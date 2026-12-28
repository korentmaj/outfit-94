extends CanvasLayer
## OUTFIT '94 HUD set. Restyle of scripts/ui/hud.gd with the same Game signals:
##   Game.objective_changed(text)          -> objective block (top left, typed in)
##   Game.subtitle(speaker, text, dur)     -> subtitle bar (bottom centre)
##   Game.player_damaged(amount, from_pos) -> damage direction arc + film-burn flash
##   Game.hit_confirmed(killed, headshot)  -> hit marker (optional signal, used when present)
##   Game.level_finished(success)          -> HUD hides
## With poll_player on it reads Game.player like hud.gd (health, max_health, yaw, weapon.data()/mag()/reserve()).
## Everything is also settable by hand (preview / other games): set_weapon, set_health, set_objective,
## show_prompt, hit, damage_from_angle.

const S := preload("res://ui94/scripts/ui94_style.gd")
const SubtitleBar := preload("res://ui94/scripts/subtitle_bar.gd")
const Minimap := preload("res://ui94/scripts/minimap94.gd")

@export var poll_player: bool = true
@export var draw_crosshair: bool = true
## Build the top-down orthographic minimap camera itself (same setup as scripts/ui/hud.gd: 40 m wide,
## 40 m above the player, cull layer 1, clips ceilings). Off = feed minimap.set_map_texture() yourself.
@export var auto_map: bool = true
@export var map_meters: float = 40.0

var root: Control
var overlay: Control
var minimap: Control
var subtitles: Control
var _hurt: ColorRect
var _hurt_mat: ShaderMaterial
# health
var _hp_box: Control
var _hp_bar: Control
var _hp_label: Label
var _hp: float = 100.0
var _hp_max: float = 100.0
var _hp_shown: float = 100.0      # lagging white "loss" segment
var _hp_recent: float = 0.0
# ammo
var _ammo_box: Control
var _gauge: Control
var _icon: TextureRect
var _mag_label: Label
var _res_label: Label
var _wpn_label: Label
var _kind: String = "tommy"
var _mag: int = 50
var _mag_size: int = 50
var _reloading: bool = false
# objective
var _obj_box: VBoxContainer
var _obj_label: Label
var _obj_full: String = ""
var _obj_t: float = -1.0
# prompt
var _prompt: HBoxContainer
var _prompt_key: Label
var _prompt_text: Label
# fx
var _hit_t: float = 0.0
var _hit_kill: bool = false
var _hit_head: bool = false
var _arcs: Array[Dictionary] = []     # {a: float screen angle (0 = up, + = clockwise), t: float, amt: float}
var _flash: float = 0.0
var _ammo_cache: String = ""
var _map_vp: SubViewport
var _map_cam: Camera3D
var _actors: Array[Node] = []
var _actors_t: float = 0.0
var _frame: int = 0
# v2 wave B: one-time hints, waypoint, big objective (Tab)
var _hints: Array[Array] = []          # queued [key, text]
var _hint_t: float = 0.0
var _big_obj: Label
var _big_obj_a: float = 0.0
var _wp_icon: Texture2D
var _wp_font: Font
const HINT_SECONDS := 6.0


func _ready() -> void:
	layer = 10
	process_mode = Node.PROCESS_MODE_ALWAYS
	root = Control.new()
	S.full_rect(root)
	root.theme = load(S.THEME_PATH)
	add_child(root)
	_hurt = ColorRect.new()
	S.full_rect(_hurt)
	_hurt_mat = ShaderMaterial.new()
	_hurt_mat.shader = S.shader("hurt_vignette")
	_hurt.material = _hurt_mat
	root.add_child(_hurt)
	overlay = Control.new()
	S.full_rect(overlay)
	overlay.draw.connect(_draw_overlay)
	root.add_child(overlay)
	_build_objective()
	_build_health()
	_build_ammo()
	_build_prompt()
	subtitles = SubtitleBar.new()
	root.add_child(subtitles)
	minimap = Minimap.new()
	root.add_child(minimap)
	_anchor(minimap, Control.PRESET_TOP_RIGHT, Vector2(-236 - 40, 36), Vector2(236, 236))
	if auto_map:
		_build_map_camera()
	set_weapon("tommy", "THOMPSON M1928", 50, 50, 100, false)
	var g: Node = get_node_or_null("/root/Game")
	if g != null:
		if g.has_signal("objective_changed"):
			g.connect("objective_changed", set_objective)
		if g.has_signal("player_damaged"):
			g.connect("player_damaged", _on_player_damaged)
		if g.has_signal("hit_confirmed"):
			g.connect("hit_confirmed", hit)
		if g.has_signal("level_finished"):
			g.connect("level_finished", func(_s: bool) -> void: root.visible = false)
		if g.has_signal("hint_shown"):
			g.connect("hint_shown", _on_hint)
		if g.has_signal("player_respawned"):
			g.connect("player_respawned", func(_id: String) -> void: root.visible = true)
	_big_obj = S.label("", "hud_bold", 40, S.INK, 600, 3, true)
	_big_obj.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_big_obj.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_big_obj.set_anchors_preset(Control.PRESET_CENTER_TOP)
	_anchor(_big_obj, Control.PRESET_CENTER_TOP, Vector2(-420, 150), Vector2(840, 120))
	_big_obj.modulate.a = 0.0
	_big_obj.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(_big_obj)
	_wp_icon = S.icon("objective")
	_wp_font = S.font("hud_bold", 600, 1)


# ------------------------------------------------------------------ builders
## Anchor a control to a preset and place it by offsets (works before and after the parent has a size).
func _anchor(c: Control, preset: int, off: Vector2, sz: Vector2) -> void:
	c.set_anchors_preset(preset)
	c.offset_left = off.x
	c.offset_top = off.y
	c.offset_right = off.x + sz.x
	c.offset_bottom = off.y + sz.y

func _build_map_camera() -> void:
	_map_vp = SubViewport.new()
	_map_vp.size = Vector2i(256, 256)
	_map_vp.render_target_update_mode = SubViewport.UPDATE_ONCE
	_map_vp.msaa_3d = Viewport.MSAA_DISABLED
	_map_vp.positional_shadow_atlas_size = 0
	add_child(_map_vp)
	_map_cam = Camera3D.new()
	_map_cam.projection = Camera3D.PROJECTION_ORTHOGONAL
	_map_cam.size = map_meters
	_map_cam.cull_mask = 1
	_map_cam.near = 37.4
	_map_cam.far = 60.0
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.05, 0.05, 0.06)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.8, 0.78, 0.72)
	env.ambient_light_energy = 1.2
	env.tonemap_mode = Environment.TONE_MAPPER_LINEAR
	_map_cam.environment = env
	_map_vp.add_child(_map_cam)
	minimap.set("meters", map_meters)
	minimap.call("set_map_texture", _map_vp.get_texture())


func _update_map(p: Node3D, delta: float) -> void:
	_actors_t -= delta
	if _actors_t <= 0.0:
		_actors_t = 0.25
		_actors.clear()
		for n in get_tree().get_nodes_in_group("crew"):
			if n != p:
				_actors.append(n)
		for n in get_tree().get_nodes_in_group("bratva"):
			_actors.append(n)
	_frame += 1
	if _frame % 2 != 0:
		return
	var yaw: float = float(p.get("yaw"))
	var fwd := Vector3(-sin(yaw), 0.0, -cos(yaw))
	if _map_cam != null:
		_map_cam.global_transform = Transform3D(Basis.looking_at(Vector3.DOWN, fwd), p.global_position + Vector3(0, 40.0, 0))
		_map_vp.render_target_update_mode = SubViewport.UPDATE_ONCE
	var now: float = Time.get_ticks_msec() / 1000.0
	var items: Array = []
	for a in _actors:
		if not is_instance_valid(a) or not (a is Node3D):
			continue
		var h: Variant = a.get("health")
		if h != null and float(h) <= 0.0:
			continue
		var enemy: bool = a.is_in_group("bratva")
		if enemy:     # enemies only while recently seen (same rule as hud.gd)
			var seen: Variant = a.get("last_seen_by_player_time")
			if seen != null and now - float(seen) > 3.0:
				continue
		items.append({"pos": (a as Node3D).global_position, "enemy": enemy})
	var g: Node = get_node_or_null("/root/Game")
	var obj: Variant = g.get("objective_pos") if g != null else null
	minimap.call("set_player", yaw)
	minimap.call("set_blips", p.global_position, items, obj if obj is Vector3 else null)


func _build_objective() -> void:
	_obj_box = VBoxContainer.new()
	_obj_box.position = Vector2(44, 40)
	_obj_box.add_theme_constant_override("separation", 2)
	_obj_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(_obj_box)
	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 10)
	var bar := ColorRect.new()
	bar.color = S.NEON
	bar.custom_minimum_size = Vector2(4, 18)
	bar.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	head.add_child(bar)
	var t := Label.new()
	t.text = "OBJECTIVE"
	t.theme_type_variation = "HudSmallLabel"
	head.add_child(t)
	_obj_box.add_child(head)
	_obj_label = Label.new()
	_obj_label.theme_type_variation = "ObjectiveLabel"
	_obj_box.add_child(_obj_label)
	_obj_box.modulate.a = 0.0


func _build_health() -> void:
	_hp_box = Control.new()
	_anchor(_hp_box, Control.PRESET_BOTTOM_LEFT, Vector2(48, -86), Vector2(300, 40))
	_hp_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(_hp_box)
	var t := Label.new()
	t.text = "HEALTH"
	t.theme_type_variation = "HudSmallLabel"
	t.position = Vector2(0, -6)
	_hp_box.add_child(t)
	_hp_label = Label.new()
	_hp_label.theme_type_variation = "HudSmallLabel"
	_hp_label.position = Vector2(232, -6)
	_hp_label.size = Vector2(60, 24)
	_hp_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_hp_box.add_child(_hp_label)
	_hp_bar = Control.new()
	_hp_bar.position = Vector2(0, 24)
	_hp_bar.size = Vector2(292, 10)
	_hp_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hp_bar.draw.connect(_draw_health)
	_hp_box.add_child(_hp_bar)


func _build_ammo() -> void:
	_ammo_box = Control.new()
	_anchor(_ammo_box, Control.PRESET_BOTTOM_RIGHT, Vector2(-430, -170), Vector2(390, 130))
	_ammo_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(_ammo_box)
	_gauge = Control.new()
	_gauge.position = Vector2(0, 8)
	_gauge.size = Vector2(120, 120)
	_gauge.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_gauge.draw.connect(_draw_gauge)
	_ammo_box.add_child(_gauge)
	_icon = TextureRect.new()
	_icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_ammo_box.add_child(_icon)
	_mag_label = Label.new()
	_mag_label.theme_type_variation = "HudBigLabel"
	_mag_label.add_theme_font_size_override("font_size", 78)
	_mag_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_mag_label.position = Vector2(132, 6)
	_mag_label.size = Vector2(120, 100)
	_ammo_box.add_child(_mag_label)
	_res_label = Label.new()
	_res_label.theme_type_variation = "HudBigLabel"
	_res_label.add_theme_font_size_override("font_size", 34)
	_res_label.add_theme_color_override("font_color", S.INK_DIM)
	_res_label.position = Vector2(262, 46)
	_ammo_box.add_child(_res_label)
	_wpn_label = Label.new()
	_wpn_label.theme_type_variation = "HudSmallLabel"
	_wpn_label.position = Vector2(140, 104)
	_wpn_label.size = Vector2(250, 24)
	_ammo_box.add_child(_wpn_label)


func _build_prompt() -> void:
	_prompt = HBoxContainer.new()
	_prompt.set_anchors_preset(Control.PRESET_CENTER)
	_prompt.add_theme_constant_override("separation", 14)
	_prompt.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(_prompt)
	var key := PanelContainer.new()
	key.theme_type_variation = "PromptKey"
	key.custom_minimum_size = Vector2(38, 38)
	_prompt_key = Label.new()
	_prompt_key.theme_type_variation = "PromptLabel"
	_prompt_key.add_theme_color_override("font_color", S.PRINT)
	_prompt_key.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0))
	_prompt_key.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_prompt_key.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	key.add_child(_prompt_key)
	_prompt.add_child(key)
	_prompt_text = Label.new()
	_prompt_text.theme_type_variation = "PromptLabel"
	_prompt.add_child(_prompt_text)
	_prompt.visible = false


# ------------------------------------------------------------------ public API
## kind: "tommy" (drum icon + 50-tick ring) or "m1911" / "pistol" (pistol icon + row of rounds)
func set_weapon(kind: String, display_name: String, mag: int, mag_size: int, reserve: int, reloading: bool) -> void:
	_kind = "tommy" if kind == "tommy" else "pistol"
	_mag = mag
	_mag_size = maxi(mag_size, 1)
	_reloading = reloading
	_mag_label.text = str(mag)
	_res_label.text = "/ %d" % reserve
	_wpn_label.text = display_name.to_upper() + ("   \u00B7   RELOADING" if reloading else "")
	var low: bool = mag <= int(ceil(_mag_size * 0.2))
	_mag_label.add_theme_color_override("font_color", S.NEON if low else S.INK)
	if _kind == "tommy":
		_icon.texture = S.icon("drum")
		_icon.position = Vector2(26, 34)
		_icon.size = Vector2(68, 68)
	else:
		_icon.texture = S.icon("pistol")
		_icon.position = Vector2(14, 30)
		_icon.size = Vector2(96, 64)
	_gauge.queue_redraw()


func set_health(hp: float, max_hp: float = 100.0) -> void:
	if hp < _hp:
		_hp_recent = 2.5
	_hp = hp
	_hp_max = maxf(max_hp, 1.0)
	_hp_label.text = str(int(ceil(hp)))
	# low-health warning from 45 % down (fraction, so it follows max_health), full at 10 %
	_hurt_mat.set_shader_parameter("low", clampf((0.45 - hp / maxf(max_hp, 1.0)) / 0.35, 0.0, 1.0))


func set_objective(text: String) -> void:
	_obj_full = text.to_upper()
	_obj_label.text = ""
	_obj_t = 0.0
	_obj_box.modulate = Color(1, 1, 1, 1)


func show_prompt(key: String, text: String) -> void:
	_prompt_key.text = key
	_prompt_text.text = text.to_upper()
	_prompt.visible = true
	_prompt.reset_size()
	var w: float = _prompt.get_combined_minimum_size().x
	_anchor(_prompt, Control.PRESET_CENTER, Vector2(-w * 0.5, 96), Vector2(w, 40))


func hide_prompt() -> void:
	_prompt.visible = false


## Game.hint(id, text): "[C] Crouch behind cover" -> key C + text; queued, one at a time, HINT_SECONDS each.
func _on_hint(_id: String, text: String) -> void:
	var key: String = "!"
	var t: String = text
	if text.begins_with("[") and text.find("]") > 0:
		key = text.substr(1, text.find("]") - 1)
		t = text.substr(text.find("]") + 1).strip_edges()
	_hints.append([key, t])
	if _hint_t <= 0.0:
		_next_hint()


func _next_hint() -> void:
	if _hints.is_empty():
		hide_prompt()
		_hint_t = 0.0
		return
	var h: Array = _hints.pop_front()
	show_prompt(str(h[0]), str(h[1]))
	_hint_t = HINT_SECONDS


func hit(killed: bool, headshot: bool = false) -> void:
	var g: Node = get_node_or_null("/root/Game")
	if g != null and g.get("settings") is Dictionary and not bool((g.get("settings") as Dictionary).get("hit_markers", true)):
		return
	_hit_t = 0.4 if killed else 0.22
	_hit_kill = killed
	_hit_head = headshot


## screen angle: 0 = attacker straight ahead, +PI/2 = to the right, PI = behind.
func damage_from_angle(screen_angle: float, amount: float) -> void:
	_flash = minf(1.0, _flash + 0.35 + amount / 40.0)   # every hit reads, big hits read more
	_arcs.append({"a": screen_angle, "t": 1.6, "amt": amount})
	if _arcs.size() > 8:
		_arcs.remove_at(0)


func _on_player_damaged(amount: float, from_pos: Vector3) -> void:
	var p: Node = _player()
	var a: float = 0.0
	if p != null:
		var d: Vector3 = from_pos - (p as Node3D).global_position
		var world_ang: float = atan2(-d.x, -d.z)
		a = -wrapf(world_ang - float(p.get("yaw")), -PI, PI)
	damage_from_angle(a, amount)


# ------------------------------------------------------------------ frame
func _player() -> Node:
	var g: Node = get_node_or_null("/root/Game")
	if g == null:
		return null
	var p: Variant = g.get("player")
	if p is Node and is_instance_valid(p):
		return p
	return null


func _process(delta: float) -> void:
	if poll_player:
		_poll(_player())
	_hp_shown = maxf(_hp, _hp_shown - delta * 30.0) if _hp_shown > _hp else _hp
	_hp_recent = maxf(0.0, _hp_recent - delta)
	# health block is quiet when healthy and untouched (film-like), comes up on damage / low hp
	var want: float = 1.0 if (_hp_recent > 0.0 or _hp < _hp_max * 0.5) else 0.45
	_hp_box.modulate.a = move_toward(_hp_box.modulate.a, want, delta * 2.0)
	_hp_bar.queue_redraw()
	_flash = maxf(0.0, _flash - delta * 1.4)
	_hurt_mat.set_shader_parameter("hurt", _flash)
	_hit_t = maxf(0.0, _hit_t - delta)
	var i: int = _arcs.size() - 1
	while i >= 0:
		_arcs[i]["t"] = float(_arcs[i]["t"]) - delta
		if float(_arcs[i]["t"]) <= 0.0:
			_arcs.remove_at(i)
		i -= 1
	if _obj_t >= 0.0:     # typewriter reveal, then settle
		_obj_t += delta
		var n: int = mini(_obj_full.length(), int(_obj_t * 40.0))
		_obj_label.text = _obj_full.substr(0, n) + ("_" if n < _obj_full.length() else "")
		_obj_label.add_theme_color_override("font_color", S.NEON.lerp(S.INK, clampf(_obj_t / 1.5, 0.0, 1.0)))
	if _hint_t > 0.0:
		_hint_t -= delta
		if _hint_t <= 0.0:
			_next_hint()
	# Tab: current objective big in the middle (plus distance to the waypoint)
	var g: Node = get_node_or_null("/root/Game")
	var want_big: bool = InputMap.has_action("show_objective") and Input.is_action_pressed("show_objective") \
			and g != null and str(g.get("objective_text")) != ""
	if want_big:
		_big_obj.text = str(g.get("objective_text")).to_upper() + _wp_dist_text(g)
	_big_obj_a = move_toward(_big_obj_a, 1.0 if want_big else 0.0, delta * 6.0)
	_big_obj.modulate.a = _big_obj_a
	overlay.queue_redraw()


func _wp_dist_text(g: Node) -> String:
	var p: Node = _player()
	var pos: Variant = g.get("objective_pos")
	if p is Node3D and pos is Vector3:
		return "\n%d M" % roundi((p as Node3D).global_position.distance_to(pos as Vector3))
	return ""


## Objective waypoint: diamond + distance over the target; at the screen edge with an arrow when off screen.
func _draw_waypoint() -> void:
	var g: Node = get_node_or_null("/root/Game")
	var p: Node = _player()
	if g == null or p == null or not (g.get("objective_pos") is Vector3):
		return
	var cam: Camera3D = p.get("camera") as Camera3D
	if cam == null or not cam.is_inside_tree():
		return
	var wp: Vector3 = g.get("objective_pos")
	var dist: float = (p as Node3D).global_position.distance_to(wp)
	if dist < 1.5:
		return
	var k: float = root.scale.x if root.scale.x > 0.0 else 1.0
	var size: Vector2 = overlay.size
	var c: Vector2 = size * 0.5
	var target: Vector3 = wp + Vector3(0, 1.2, 0)
	var behind: bool = cam.is_position_behind(target)
	var sp: Vector2 = cam.unproject_position(target) / k
	if behind:
		sp = c + (c - sp).normalized() * size.length()
	var m: float = 70.0
	var inside: bool = not behind and sp.x > m and sp.x < size.x - m and sp.y > m and sp.y < size.y - m
	var a: float = clampf(remap(dist, 1.5, 4.0, 0.0, 1.0), 0.0, 1.0) * 0.9
	if not inside:
		var dv: Vector2 = (sp - c)
		if dv.length() < 1.0:
			dv = Vector2.UP
		var sx: float = (size.x * 0.5 - m) / maxf(absf(dv.x), 0.001)
		var sy: float = (size.y * 0.5 - m) / maxf(absf(dv.y), 0.001)
		sp = c + dv * minf(sx, sy)
		var nv: Vector2 = dv.normalized()
		var tv: Vector2 = nv.orthogonal()
		var tip: Vector2 = sp + nv * 26.0
		overlay.draw_colored_polygon(PackedVector2Array([tip, sp + nv * 14.0 + tv * 8.0, sp + nv * 14.0 - tv * 8.0]), Color(S.INK, a))
	overlay.draw_texture_rect(_wp_icon, Rect2(sp - Vector2(13, 13) + Vector2(1, 1), Vector2(26, 26)), false, Color(0, 0, 0, a * 0.6))
	overlay.draw_texture_rect(_wp_icon, Rect2(sp - Vector2(13, 13), Vector2(26, 26)), false, Color(1, 1, 1, a))
	var txt: String = "%d M" % roundi(dist)
	overlay.draw_string(_wp_font, sp + Vector2(-20, 32) + Vector2(1, 1), txt, HORIZONTAL_ALIGNMENT_CENTER, 40, 17, Color(0, 0, 0, a * 0.7))
	overlay.draw_string(_wp_font, sp + Vector2(-20, 32), txt, HORIZONTAL_ALIGNMENT_CENTER, 40, 17, Color(S.INK, a))


func _poll(p: Node) -> void:
	if p == null:
		return
	set_health(float(p.get("health")), float(p.get("max_health")))
	if p is Node3D:
		_update_map(p as Node3D, get_process_delta_time())
	var w: Variant = p.get("weapon")
	if w is Node:
		var wn: Node = w
		var d: Resource = wn.call("data")
		var m: int = int(wn.call("mag"))
		var r: int = int(wn.call("reserve"))
		var rl: bool = bool(wn.get("reloading"))
		var key: String = "%s|%d|%d|%s" % [str(d.get("id")), m, r, str(rl)]
		if key != _ammo_cache:
			_ammo_cache = key
			set_weapon(str(d.get("id")), str(d.get("display_name")), m, int(d.get("mag_size")), r, rl)


func _draw_health() -> void:
	var w: float = _hp_bar.size.x
	var k: float = clampf(_hp / _hp_max, 0.0, 1.0)
	var ks: float = clampf(_hp_shown / _hp_max, 0.0, 1.0)
	_hp_bar.draw_rect(Rect2(0, 3, w, 4), Color(0, 0, 0, 0.5))
	_hp_bar.draw_rect(Rect2(0, 4, w, 2), S.INK_FAINT)
	_hp_bar.draw_rect(Rect2(w * k, 2, w * (ks - k), 6), Color(1, 1, 1, 0.8))
	var col: Color = S.INK if _hp > _hp_max * 0.35 else S.NEON
	_hp_bar.draw_rect(Rect2(0, 2, w * k, 6), col)
	for s in range(1, 4):    # quarter notches
		_hp_bar.draw_rect(Rect2(w * s / 4.0 - 1.0, 0, 2, 10), Color(0, 0, 0, 0.6))


func _draw_gauge() -> void:
	var c := Vector2(60, 60)
	if _kind == "tommy":
		# 50 ticks around the drum, spent ones dim, counts down clockwise from the top
		var n: int = _mag_size
		for i in n:
			var a: float = float(i) / float(n) * TAU
			var dv: Vector2 = Vector2(sin(a), -cos(a))
			var live: bool = i < _mag
			var col: Color = (S.NEON if _mag <= int(ceil(n * 0.2)) else S.INK) if live else Color(S.INK, 0.14)
			_gauge.draw_line(c + dv * 46.0, c + dv * 56.0, col, 2.2, true)
	else:
		# row of rounds under the pistol
		var rt: Texture2D = S.icon("round")
		for i in _mag_size:
			var col := Color(1, 1, 1, 1) if i < _mag else Color(1, 1, 1, 0.15)
			if i < _mag and _mag <= 2:
				col = S.NEON
			_gauge.draw_texture_rect(rt, Rect2(Vector2(10 + i * 13, 96), Vector2(9, 24)), false, col)


func _draw_overlay() -> void:
	var size: Vector2 = overlay.size
	var c: Vector2 = size * 0.5
	_draw_waypoint()
	# minimal crosshair, off in the game: scripts/ui/hud_ui94.gd keeps the game's dynamic spread crosshair
	if draw_crosshair:
		var col := Color(S.INK, 0.85)
		for dv in [Vector2.RIGHT, Vector2.LEFT, Vector2.DOWN, Vector2.UP]:
			var d: Vector2 = dv
			overlay.draw_line(c + d * 8.0 + Vector2(1, 1), c + d * 17.0 + Vector2(1, 1), Color(0, 0, 0, 0.5), 2.0)
			overlay.draw_line(c + d * 8.0, c + d * 17.0, col, 2.0)
	# hit marker: white X, kill = neon red + longer, headshot = extra outer ticks
	if _hit_t > 0.0:
		var hc: Color = S.NEON if _hit_kill else Color(1, 1, 1)
		hc.a = clampf(_hit_t / 0.15, 0.0, 1.0)
		var r0: float = 9.0
		var r1: float = 22.0 if _hit_kill else 17.0
		for k in 4:
			var dv: Vector2 = Vector2.from_angle(PI * 0.25 + k * PI * 0.5)
			overlay.draw_line(c + dv * r0 + Vector2(1, 1), c + dv * r1 + Vector2(1, 1), Color(0, 0, 0, hc.a * 0.6), 3.0)
			overlay.draw_line(c + dv * r0, c + dv * r1, hc, 3.0 if _hit_kill else 2.0)
			if _hit_head:
				overlay.draw_line(c + dv * (r1 + 5.0), c + dv * (r1 + 9.0), hc, 3.0)
	# damage direction: a soft red crescent at r = 190 px, wider for bigger hits
	for a in _arcs:
		var sa: float = float(a["a"]) - PI * 0.5
		var alpha: float = clampf(float(a["t"]) / 0.8, 0.0, 1.0)
		var w: float = clampf(float(a["amt"]) / 30.0, 0.22, 0.6)
		for k in 5:
			var rr: float = 182.0 + k * 5.0
			var aa: float = (0.06 + 0.07 * (4 - k)) * alpha
			overlay.draw_arc(c, rr, sa - w * (1.0 - k * 0.1), sa + w * (1.0 - k * 0.1), 32, Color(0.85, 0.04, 0.03, aa), 5.0, true)
		overlay.draw_arc(c, 180.0, sa - w, sa + w, 32, Color(1.0, 0.25, 0.2, 0.9 * alpha), 2.0, true)
		var nv: Vector2 = Vector2.from_angle(sa)
		var tv: Vector2 = nv.orthogonal()
		var base: Vector2 = c + nv * 162.0
		overlay.draw_colored_polygon(PackedVector2Array([base + nv * 13.0, base + tv * 9.0, base - tv * 9.0]), Color(1.0, 0.25, 0.2, 0.9 * alpha))
