extends CanvasLayer
## HUD: health, ammo, crosshair, hit markers, damage arcs + vignette, objective, subtitles, toasts, minimap,
## pause menu, death and win screens. Reads Game.player every frame (cheap), listens to Game signals.

const INK := Color(0.93, 0.9, 0.82)
const INK_DIM := Color(0.93, 0.9, 0.82, 0.55)
const BLOOD := Color(0.75, 0.08, 0.06)
const PANEL := Color(0.04, 0.035, 0.03, 0.62)
const MAP_PX := 256
const MAP_SIZE_M := 40.0

var font: SystemFont
var font_bold: SystemFont
var root: Control
var overlay: Control              # custom drawing: crosshair, markers, arcs
var health_label: Label
var health_fill: ColorRect
var health_back: ColorRect
var ammo_label: Label
var reserve_label: Label
var weapon_label: Label
var objective_label: Label
var subtitle_label: Label
var toast_box: VBoxContainer
var vignette: ColorRect
var vignette_mat: ShaderMaterial
var intro_label: Label
var intro_sub: Label
var pause_panel: Control
var end_panel: Control
var end_title: Label
var end_body: Label
var end_hint: Label
var sens_slider: HSlider
const MAP_INTERVAL := 1.0 / 15.0
var _map_t: float = 0.0
var map_vp: SubViewport
var map_cam: Camera3D
var map_rect: TextureRect
var map_dots: Control

var _hit_t: float = 0.0
var _hit_kill: bool = false
var _arcs: Array[Dictionary] = []          # {pos: Vector3, t: float, amt: float}
var _damage_flash: float = 0.0
var _sub_t: float = 0.0
var _intro_t: float = -1.0
var _frame: int = 0
var _actors: Array[Node] = []
var _actors_t: float = 0.0
var _ended: bool = false
var _ammo_cache: String = ""


func _ready() -> void:
	layer = 10
	process_mode = Node.PROCESS_MODE_ALWAYS
	font = SystemFont.new()
	font.font_names = PackedStringArray(["Bahnschrift", "Arial Narrow", "Roboto Condensed", "DejaVu Sans Condensed", "sans-serif"])
	font.font_stretch = 75
	font.font_weight = 500
	font_bold = SystemFont.new()
	font_bold.font_names = font.font_names
	font_bold.font_stretch = 75
	font_bold.font_weight = 700
	root = Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(root)
	_build_vignette()
	overlay = Control.new()
	overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	overlay.draw.connect(_draw_overlay)
	root.add_child(overlay)
	_build_health()
	_build_ammo()
	_build_texts()
	_build_minimap()
	_build_pause()
	_build_end()
	Game.objective_changed.connect(_on_objective)
	Game.subtitle.connect(_on_subtitle)
	Game.player_damaged.connect(_on_player_damaged)
	Game.level_finished.connect(_on_level_finished)
	Game.hit_confirmed.connect(_on_hit)
	Game.event_logged.connect(_on_event)


# ------------------------------------------------------------------ builders
func _label(text: String, size: int, col: Color = INK, bold: bool = false) -> Label:
	var l := Label.new()
	l.text = text
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var ls := LabelSettings.new()
	ls.font = font_bold if bold else font
	ls.font_size = size
	ls.font_color = col
	ls.shadow_color = Color(0, 0, 0, 0.6)
	ls.shadow_offset = Vector2(1, 2)
	ls.shadow_size = 2
	l.label_settings = ls
	return l


func _build_vignette() -> void:
	vignette = ColorRect.new()
	vignette.set_anchors_preset(Control.PRESET_FULL_RECT)
	vignette.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var sh := Shader.new()
	sh.code = """
shader_type canvas_item;
uniform float hurt = 0.0;
uniform float low = 0.0;
void fragment() {
	vec2 p = UV - 0.5;
	p.x *= 1.6;
	float d = length(p);
	float v = smoothstep(0.35, 0.85, d);
	float pulse = 0.75 + 0.25 * sin(TIME * 6.0);
	float a = v * clamp(hurt * 0.9 + low * 0.55 * pulse, 0.0, 0.95);
	COLOR = vec4(0.45, 0.0, 0.0, a);
}
"""
	vignette_mat = ShaderMaterial.new()
	vignette_mat.shader = sh
	vignette.material = vignette_mat
	root.add_child(vignette)


func _build_health() -> void:
	var box := Control.new()
	box.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
	box.position = Vector2(36, -96)
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(box)
	var bg := ColorRect.new()
	bg.color = PANEL
	bg.size = Vector2(300, 64)
	bg.position = Vector2(-12, -8)
	box.add_child(bg)
	var t := _label("HEALTH", 16, INK_DIM, true)
	t.position = Vector2(0, -4)
	box.add_child(t)
	health_label = _label("100", 30, INK, true)
	health_label.position = Vector2(222, -10)
	box.add_child(health_label)
	health_back = ColorRect.new()
	health_back.color = Color(0.2, 0.18, 0.16, 0.8)
	health_back.position = Vector2(0, 24)
	health_back.size = Vector2(212, 12)
	box.add_child(health_back)
	health_fill = ColorRect.new()
	health_fill.color = INK
	health_fill.position = Vector2(0, 24)
	health_fill.size = Vector2(212, 12)
	box.add_child(health_fill)


func _build_ammo() -> void:
	var box := Control.new()
	box.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	box.position = Vector2(-300, -110)
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(box)
	var bg := ColorRect.new()
	bg.color = PANEL
	bg.size = Vector2(276, 84)
	bg.position = Vector2(-12, -6)
	box.add_child(bg)
	weapon_label = _label("THOMPSON M1928", 16, INK_DIM, true)
	weapon_label.position = Vector2(0, -2)
	box.add_child(weapon_label)
	ammo_label = _label("50", 50, INK, true)
	ammo_label.position = Vector2(0, 12)
	ammo_label.size = Vector2(110, 60)
	ammo_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	box.add_child(ammo_label)
	reserve_label = _label("/ 100", 28, INK_DIM, false)
	reserve_label.position = Vector2(120, 30)
	box.add_child(reserve_label)


func _build_texts() -> void:
	objective_label = _label("", 22, INK, true)
	objective_label.position = Vector2(36, 30)
	root.add_child(objective_label)
	subtitle_label = _label("", 26, INK)
	subtitle_label.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	subtitle_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	subtitle_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	subtitle_label.size = Vector2(1100, 80)
	subtitle_label.position = Vector2(-550, -210)
	subtitle_label.visible = false
	root.add_child(subtitle_label)
	toast_box = VBoxContainer.new()
	toast_box.set_anchors_preset(Control.PRESET_CENTER_RIGHT)
	toast_box.position = Vector2(-340, 40)
	toast_box.size = Vector2(300, 200)
	toast_box.alignment = BoxContainer.ALIGNMENT_END
	toast_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(toast_box)
	intro_label = _label("", 64, INK, true)
	intro_label.set_anchors_preset(Control.PRESET_CENTER)
	intro_label.size = Vector2(1400, 90)
	intro_label.position = Vector2(-700, -120)
	intro_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	intro_label.modulate.a = 0.0
	root.add_child(intro_label)
	intro_sub = _label("", 26, INK_DIM, false)
	intro_sub.set_anchors_preset(Control.PRESET_CENTER)
	intro_sub.size = Vector2(1400, 40)
	intro_sub.position = Vector2(-700, -30)
	intro_sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	intro_sub.modulate.a = 0.0
	root.add_child(intro_sub)


func _build_minimap() -> void:
	map_vp = SubViewport.new()
	map_vp.size = Vector2i(MAP_PX, MAP_PX)
	map_vp.render_target_update_mode = SubViewport.UPDATE_ONCE
	map_vp.msaa_3d = Viewport.MSAA_DISABLED
	map_vp.screen_space_aa = Viewport.SCREEN_SPACE_AA_DISABLED
	map_vp.positional_shadow_atlas_size = 0
	map_vp.use_occlusion_culling = false
	map_vp.transparent_bg = false
	add_child(map_vp)
	map_cam = Camera3D.new()
	map_cam.projection = Camera3D.PROJECTION_ORTHOGONAL
	map_cam.size = MAP_SIZE_M
	map_cam.cull_mask = 1 | (1 << 11)   # + static_merge INTERIOR_LAYER
	map_cam.near = 37.4    # camera 40 m above the player: clips ceilings above ~2.6 m
	map_cam.far = 60.0
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.05, 0.05, 0.06)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.8, 0.78, 0.72)
	env.ambient_light_energy = 1.2
	env.tonemap_mode = Environment.TONE_MAPPER_LINEAR
	map_cam.environment = env
	map_vp.add_child(map_cam)
	var holder := Control.new()
	holder.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	holder.position = Vector2(-236, 24)
	holder.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(holder)
	map_rect = TextureRect.new()
	map_rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	map_rect.stretch_mode = TextureRect.STRETCH_SCALE
	map_rect.texture = map_vp.get_texture()
	map_rect.custom_minimum_size = Vector2(210, 210)
	map_rect.size = Vector2(210, 210)
	map_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var sh := Shader.new()
	sh.code = """
shader_type canvas_item;
void fragment() {
	vec2 p = UV - 0.5;
	float d = length(p);
	vec4 c = texture(TEXTURE, UV);
	float g = dot(c.rgb, vec3(0.3, 0.59, 0.11));
	vec3 tint = mix(vec3(0.06, 0.055, 0.05), vec3(0.93, 0.9, 0.82), g);
	float ring = smoothstep(0.47, 0.475, d) * (1.0 - smoothstep(0.495, 0.5, d));
	COLOR.rgb = mix(tint * 0.85, vec3(0.93, 0.9, 0.82), ring);
	COLOR.a = (1.0 - smoothstep(0.495, 0.5, d)) * mix(0.82, 1.0, ring);
}
"""
	var m := ShaderMaterial.new()
	m.shader = sh
	map_rect.material = m
	holder.add_child(map_rect)
	map_dots = Control.new()
	map_dots.size = Vector2(210, 210)
	map_dots.mouse_filter = Control.MOUSE_FILTER_IGNORE
	map_dots.draw.connect(_draw_map_dots)
	holder.add_child(map_dots)


func _button(text: String) -> Button:
	var b := Button.new()
	b.text = text
	b.add_theme_font_override("font", font_bold)
	b.add_theme_font_size_override("font_size", 26)
	b.custom_minimum_size = Vector2(320, 52)
	return b


func _build_pause() -> void:
	pause_panel = Control.new()
	pause_panel.set_anchors_preset(Control.PRESET_FULL_RECT)
	pause_panel.visible = false
	root.add_child(pause_panel)
	var dim := ColorRect.new()
	dim.color = Color(0, 0, 0, 0.6)
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	pause_panel.add_child(dim)
	var v := VBoxContainer.new()
	v.set_anchors_preset(Control.PRESET_CENTER)
	v.position = Vector2(-160, -170)
	v.add_theme_constant_override("separation", 14)
	pause_panel.add_child(v)
	v.add_child(_label("PAUSED", 54, INK, true))
	var resume := _button("RESUME")
	resume.pressed.connect(set_paused.bind(false))
	v.add_child(resume)
	v.add_child(_label("MOUSE SENSITIVITY", 18, INK_DIM, true))
	sens_slider = HSlider.new()
	sens_slider.min_value = 0.0005
	sens_slider.max_value = 0.006
	sens_slider.step = 0.0001
	sens_slider.value = float(Game.settings.get("mouse_sens", 0.0022))
	sens_slider.custom_minimum_size = Vector2(320, 28)
	sens_slider.value_changed.connect(func(x: float) -> void: Game.settings["mouse_sens"] = x)
	v.add_child(sens_slider)
	var restart := _button("RESTART")
	restart.pressed.connect(_restart)
	v.add_child(restart)
	var quit := _button("QUIT")
	quit.pressed.connect(func() -> void: get_tree().quit())
	v.add_child(quit)


func _build_end() -> void:
	end_panel = Control.new()
	end_panel.set_anchors_preset(Control.PRESET_FULL_RECT)
	end_panel.visible = false
	end_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(end_panel)
	var dim := ColorRect.new()
	dim.color = Color(0, 0, 0, 0.55)
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	dim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	end_panel.add_child(dim)
	end_title = _label("", 72, INK, true)
	end_title.set_anchors_preset(Control.PRESET_CENTER)
	end_title.size = Vector2(1400, 100)
	end_title.position = Vector2(-700, -200)
	end_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	end_panel.add_child(end_title)
	end_body = _label("", 28, INK, false)
	end_body.set_anchors_preset(Control.PRESET_CENTER)
	end_body.size = Vector2(1400, 220)
	end_body.position = Vector2(-700, -80)
	end_body.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	end_panel.add_child(end_body)
	end_hint = _label("PRESS R TO RESTART", 22, INK_DIM, true)
	end_hint.set_anchors_preset(Control.PRESET_CENTER)
	end_hint.size = Vector2(1400, 40)
	end_hint.position = Vector2(-700, 160)
	end_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	end_panel.add_child(end_hint)


# ------------------------------------------------------------------ public
func show_intro(title: String, sub: String) -> void:
	intro_label.text = title
	intro_sub.text = sub
	_intro_t = 0.0


func toast(text: String) -> void:
	var l := _label(text, 20, INK, true)
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	l.custom_minimum_size = Vector2(300, 26)
	toast_box.add_child(l)
	var tw := l.create_tween()
	tw.tween_interval(1.8)
	tw.tween_property(l, "modulate:a", 0.0, 0.6)
	tw.tween_callback(l.queue_free)
	while toast_box.get_child_count() > 4:
		toast_box.get_child(0).queue_free()
		toast_box.remove_child(toast_box.get_child(0))


func set_paused(p: bool) -> void:
	if _ended and p:
		return
	get_tree().paused = p
	pause_panel.visible = p
	if not Game.test_mode:
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE if p else Input.MOUSE_MODE_CAPTURED


# ------------------------------------------------------------------ signals
func _on_objective(text: String) -> void:
	objective_label.text = text.to_upper()
	objective_label.modulate = Color(1.6, 1.4, 1.0)
	var tw := objective_label.create_tween()
	tw.tween_property(objective_label, "modulate", Color.WHITE, 1.2)


func _on_subtitle(speaker: String, text: String, duration: float) -> void:
	subtitle_label.text = (speaker.to_upper() + ":  " if speaker != "" else "") + text
	subtitle_label.visible = true
	_sub_t = maxf(duration, 1.0)


func _on_player_damaged(amount: float, from_pos: Vector3) -> void:
	_damage_flash = minf(1.0, _damage_flash + amount / 40.0)
	_arcs.append({"pos": from_pos, "t": 1.6, "amt": amount})
	if _arcs.size() > 8:
		_arcs.remove_at(0)


func _on_hit(killed: bool, _headshot: bool) -> void:
	_hit_t = 0.22 if not killed else 0.4
	_hit_kill = killed
	Game.play_sfx("sfx_hitmarker" if not killed else "sfx_hitmarker_kill", _player_pos(), -6.0)


func _on_event(kind: String, data: Dictionary) -> void:
	if kind == "pickup":
		var k: String = str(data.get("kind", ""))
		var names := {"ammo_primary": ".45 ACP DRUM", "ammo_secondary": ".45 ACP MAGS", "health": "FIRST AID"}
		toast("+%d  %s" % [int(data.get("amount", 0)), str(names.get(k, k.to_upper()))])
	elif kind == "kill" and bool(data.get("wallbang", false)):
		toast("WALLBANG")


func _on_level_finished(success: bool) -> void:
	_ended = true
	get_tree().paused = false
	pause_panel.visible = false
	end_panel.visible = true
	if not Game.test_mode:
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	var st: Dictionary = Game.stats
	var shots: int = int(st.get("shots", 0))
	var acc: float = 100.0 * float(st.get("hits", 0)) / float(maxi(shots, 1))
	var secs: int = int(Game.elapsed_s())
	var lines: String = "TIME  %d:%02d      KILLS  %d      ACCURACY  %d%%      WALLBANG KILLS  %d      HEADSHOTS  %d" % [
		secs / 60, secs % 60, int(st.get("kills", 0)), int(round(acc)), int(st.get("wallbang_kills", 0)), int(st.get("headshots", 0))]
	if success:
		end_title.text = "YOU MADE IT OUT, DON VITO"
		end_title.label_settings.font_color = INK
		end_body.text = "The Lincoln pulls away into the snow.\n\n" + lines
	else:
		end_title.text = "YOU'RE DONE, DON VITO"
		end_title.label_settings.font_color = BLOOD
		end_body.text = "Chicago, 1994. The outfit buries its boss.\n\n" + lines


# ------------------------------------------------------------------ frame
func _unhandled_input(event: InputEvent) -> void:
	if Game.test_mode:
		return
	if event.is_action_pressed("pause"):
		if _ended:
			return
		set_paused(not get_tree().paused)
		get_viewport().set_input_as_handled()
	elif _ended and event.is_action_pressed("reload"):
		_restart()


func _restart() -> void:
	get_tree().paused = false
	get_tree().reload_current_scene()


func _player_pos() -> Vector3:
	if Game.player != null and is_instance_valid(Game.player):
		return Game.player.global_position
	return Vector3.ZERO


func _process(delta: float) -> void:
	_frame += 1
	var p: Node = Game.player
	if p != null and is_instance_valid(p):
		var hp: float = float(p.get("health"))
		var mh: float = maxf(float(p.get("max_health")), 1.0)
		health_label.text = str(int(ceil(hp)))
		health_fill.size.x = 212.0 * clampf(hp / mh, 0.0, 1.0)
		health_fill.color = INK if hp > 35.0 else BLOOD
		var w: Node = p.get("weapon")
		if w != null:
			var d: WeaponData = w.call("data")
			var m: int = int(w.call("mag"))
			var r: int = int(w.call("reserve"))
			var key: String = "%s|%d|%d|%s" % [d.id, m, r, str(w.get("reloading"))]
			if key != _ammo_cache:
				_ammo_cache = key
				ammo_label.text = str(m)
				reserve_label.text = "/ %d" % r
				weapon_label.text = d.display_name + ("   RELOADING" if bool(w.get("reloading")) else "")
				var low: bool = m <= int(d.mag_size * 0.2)
				ammo_label.label_settings.font_color = BLOOD if low else INK
		vignette_mat.set_shader_parameter("low", clampf((40.0 - hp) / 40.0, 0.0, 1.0))
		_update_minimap(p)
	_damage_flash = maxf(0.0, _damage_flash - delta * 1.4)
	vignette_mat.set_shader_parameter("hurt", _damage_flash)
	if _hit_t > 0.0:
		_hit_t -= delta
	var i: int = _arcs.size() - 1
	while i >= 0:
		_arcs[i]["t"] = float(_arcs[i]["t"]) - delta
		if float(_arcs[i]["t"]) <= 0.0:
			_arcs.remove_at(i)
		i -= 1
	if _sub_t > 0.0:
		_sub_t -= delta
		if _sub_t <= 0.0:
			subtitle_label.visible = false
	if _intro_t >= 0.0:
		_intro_t += delta
		var a: float = clampf(_intro_t / 1.0, 0.0, 1.0) * clampf((5.0 - _intro_t) / 1.2, 0.0, 1.0)
		intro_label.modulate.a = a
		intro_sub.modulate.a = a
		if _intro_t > 5.0:
			_intro_t = -1.0
	overlay.queue_redraw()


func _update_minimap(p: Node) -> void:
	_actors_t -= get_process_delta_time()
	if _actors_t <= 0.0:
		_actors_t = 0.25
		_actors.clear()
		for n in get_tree().get_nodes_in_group("crew"):
			if n != p:
				_actors.append(n)
		for n in get_tree().get_nodes_in_group("bratva"):
			_actors.append(n)
	# Perf: the minimap is a second 3D render of the level; 15 Hz is enough for a 40 m top-down map
	# (every 2nd frame cost ~1.5-2.5 ms/frame at 1080p on the street and dining spots).
	_map_t -= get_process_delta_time()
	if _map_t <= 0.0:
		_map_t = MAP_INTERVAL
		var pp: Vector3 = (p as Node3D).global_position
		var yaw: float = float(p.get("yaw"))
		var fwd := Vector3(-sin(yaw), 0.0, -cos(yaw))
		map_cam.global_transform = Transform3D(Basis.looking_at(Vector3.DOWN, fwd), pp + Vector3(0, 40.0, 0))
		map_vp.render_target_update_mode = SubViewport.UPDATE_ONCE
		map_dots.queue_redraw()


func _draw_map_dots() -> void:
	var p: Node = Game.player
	if p == null or not is_instance_valid(p):
		return
	var c: Vector2 = map_dots.size * 0.5
	var scale: float = map_dots.size.x / MAP_SIZE_M
	var pp: Vector3 = (p as Node3D).global_position
	var yaw: float = float(p.get("yaw"))
	var now: float = Time.get_ticks_msec() / 1000.0
	for a in _actors:
		if not is_instance_valid(a) or not (a is Node3D):
			continue
		var h: Variant = a.get("health")
		if h != null and float(h) <= 0.0:
			continue
		var enemy: bool = a.is_in_group("bratva")
		if enemy:
			var seen: Variant = a.get("last_seen_by_player_time")
			if seen != null and now - float(seen) > 3.0:
				continue
		var d: Vector3 = (a as Node3D).global_position - pp
		# rotate into player space: forward = up on the map
		var lx: float = d.x * cos(yaw) - d.z * sin(yaw)
		var lz: float = d.x * sin(yaw) + d.z * cos(yaw)
		var v: Vector2 = Vector2(lx, lz) * scale
		if v.length() > c.x - 8.0:
			v = v.normalized() * (c.x - 8.0)
		var col: Color = Color(0.85, 0.12, 0.08) if enemy else Color(0.35, 0.85, 0.35)
		map_dots.draw_circle(c + v, 4.5, Color(0, 0, 0, 0.7))
		map_dots.draw_circle(c + v, 3.5, col)
	var arrow := PackedVector2Array([c + Vector2(0, -9), c + Vector2(6, 7), c + Vector2(0, 3), c + Vector2(-6, 7)])
	map_dots.draw_colored_polygon(arrow, INK)


func _draw_overlay() -> void:
	var size: Vector2 = overlay.size
	var c: Vector2 = size * 0.5
	var p: Node = Game.player
	if p == null or not is_instance_valid(p) or _ended:
		return
	var w: Node = p.get("weapon")
	var ads: bool = bool(p.get("is_ads"))
	var sprint: bool = bool(p.get("is_sprinting"))
	# dynamic crosshair (gap = projected spread)
	if w != null and not ads and not sprint and not bool(w.get("switching")):
		var cam: Camera3D = p.get("camera")
		var spread: float = float(w.call("current_spread_deg"))
		var gap: float = tan(deg_to_rad(spread)) / tan(deg_to_rad(cam.fov * 0.5)) * size.y * 0.5
		gap = clampf(gap, 4.0, 120.0)
		var col := Color(0.95, 0.92, 0.85, 0.85)
		var sh := Color(0, 0, 0, 0.5)
		var ln: float = 9.0
		for dvec in [Vector2.RIGHT, Vector2.LEFT, Vector2.DOWN, Vector2.UP]:
			var dv: Vector2 = dvec
			overlay.draw_line(c + dv * gap + Vector2(1, 1), c + dv * (gap + ln) + Vector2(1, 1), sh, 2.0)
			overlay.draw_line(c + dv * gap, c + dv * (gap + ln), col, 2.0)
		overlay.draw_rect(Rect2(c - Vector2(1, 1), Vector2(2, 2)), col)
	# hit marker
	if _hit_t > 0.0:
		var hc: Color = Color(0.9, 0.1, 0.05, 1.0) if _hit_kill else Color(1, 1, 1, 0.95)
		hc.a = clampf(_hit_t / 0.15, 0.0, 1.0)
		var r0: float = 7.0
		var r1: float = 16.0 if _hit_kill else 13.0
		for k in 4:
			var dv: Vector2 = Vector2.from_angle(PI * 0.25 + k * PI * 0.5)
			overlay.draw_line(c + dv * r0, c + dv * r1, hc, 3.0 if _hit_kill else 2.0)
	# damage direction arcs
	if not _arcs.is_empty():
		var pp: Vector3 = (p as Node3D).global_position
		var yaw: float = float(p.get("yaw"))
		for a in _arcs:
			var from: Vector3 = a["pos"]
			var d: Vector3 = from - pp
			var world_ang: float = atan2(-d.x, -d.z)    # same convention as player yaw
			var rel: float = wrapf(world_ang - yaw, -PI, PI)
			# screen angle: 0 = up, positive = clockwise (right)
			var sa: float = -rel - PI * 0.5
			var alpha: float = clampf(float(a["t"]) / 0.8, 0.0, 1.0)
			var width: float = clampf(float(a["amt"]) / 30.0, 0.2, 0.6)
			overlay.draw_arc(c, 150.0, sa - width, sa + width, 24, Color(0.85, 0.05, 0.02, 0.75 * alpha), 9.0, true)
