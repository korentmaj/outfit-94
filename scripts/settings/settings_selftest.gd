extends Node
## --selftest=settings (offscreen, real level): defaults, cfg round trip, key swap, live apply of graphics/audio/
## post fx/bindings/difficulty, presets, every menu tab, the 15 s display revert, keep, discard. Exit 0 = pass.

const Store := preload("res://scripts/settings/settings_store.gd")
const Menu := preload("res://scripts/settings/settings_menu.gd")
const AiEnv := preload("res://scripts/ai/ai_env.gd")

var _fails: Array[String] = []
var _n: int = 0


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_run.call_deferred()


func _ok(c: bool, what: String) -> void:
	_n += 1
	print("[settings-selftest] ", "ok    " if c else "FAIL  ", what)
	if not c:
		_fails.append(what)


func _frames(n: int) -> void:
	for i in n:
		await get_tree().process_frame


func _run() -> void:
	await _frames(5)
	var s: Dictionary = Game.settings
	# 1. defaults + input map
	var missing: Array[String] = []
	for k: String in Store.DEFAULTS:
		if not s.has(k):
			missing.append(k)
	_ok(missing.is_empty(), "Game.settings has every default key %s" % [missing])
	_ok(Store.default_bindings.size() == Store.REBIND.size(), "default bindings captured for %d actions" % Store.REBIND.size())
	_ok(InputMap.has_action("look_left") and InputMap.has_action("look_down"), "controller look actions exist")
	_ok(Store.conflicts(Store.defaults()["bindings"]).is_empty(), "default key map has no conflicts")
	var pad: int = Store.pick_pad()
	for id: int in Input.get_connected_joypads():
		if Input.get_joy_name(id).to_lower().contains("wheel"):
			_ok(pad != id, "racing wheel '%s' is not used as the controller" % Input.get_joy_name(id))
	var dev_ok: bool = true
	for e: InputEvent in InputMap.action_get_events("fire"):
		if e is InputEventJoypadMotion and e.device != (pad if pad >= 0 else 9999):
			dev_ok = false
	_ok(dev_ok, "controller layout bound to the picked pad only (%d)" % pad)
	# 2. cfg round trip + bad values ignored
	var path := "user://settings_selftest.cfg"
	var a: Dictionary = Store.defaults()
	a["fov"] = 97.0
	a["aa"] = "msaa4"
	a["subtitles"] = false
	a["fps_cap"] = 144
	Store.bind(a["bindings"], "reload", 0, "k:%d" % KEY_T)
	_ok(Store.save_file(a, path) == OK, "save_file")
	var b: Dictionary = Store.defaults()
	_ok(Store.load_file(b, path), "load_file")
	_ok(var_to_str(a) == var_to_str(b), "cfg round trip is lossless")
	var cf := ConfigFile.new()
	cf.load(path)
	cf.set_value("settings", "fov", "wide")
	cf.save(path)
	var c: Dictionary = Store.defaults()
	Store.load_file(c, path)
	_ok(float(c["fov"]) == 80.0, "wrong-typed value in cfg is ignored")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	# 3. conflict detection: reload onto F (use) swaps
	var bb: Dictionary = Store.defaults()["bindings"]
	var f_code: String = str(bb["use"][0])
	var loser: String = Store.bind(bb, "reload", 0, f_code)
	_ok(loser == "use", "binding F to reload reports USE as the conflict (%s)" % loser)
	_ok(str(bb["use"][0]) == "k:%d" % KEY_R and str(bb["reload"][0]) == f_code, "USE got R (swap)")
	_ok(Store.conflicts(bb).is_empty(), "no conflicts left after the swap")
	var dup: Dictionary = Store.defaults()["bindings"]
	dup["jump"] = [f_code, ""]
	_ok(Store.conflicts(dup).has(f_code), "conflicts() finds a hand-edited duplicate")
	# 4. live apply
	s["aa"] = "msaa4"
	s["res_scale"] = 0.75
	s["upscaler"] = "fsr2"
	s["ssao"] = "off"
	s["glow"] = false
	s["vol_sfx"] = 0.5
	s["particles"] = "low"
	s["film_grain"] = false
	s["vhs"] = true
	s["colorblind"] = "deuteranopia"
	s["difficulty"] = "hard"
	s["view_distance"] = "near"
	s["shadows"] = "low"
	s["aniso"] = 16
	s["bindings"] = bb
	Game.apply_settings()
	await _frames(2)
	var vp: Viewport = get_tree().root
	_ok(vp.msaa_3d == Viewport.MSAA_4X and not vp.use_taa and vp.screen_space_aa == Viewport.SCREEN_SPACE_AA_DISABLED, "AA MSAA 4x applied")
	_ok(vp.scaling_3d_mode == Viewport.SCALING_3D_MODE_FSR2 and is_equal_approx(vp.scaling_3d_scale, 0.75), "FSR 2 at 75 % applied")
	_ok(vp.anisotropic_filtering_level == Viewport.ANISOTROPY_16X, "anisotropic 16x applied")
	_ok(vp.positional_shadow_atlas_size == 1024, "shadow atlas low = 1024")
	var we: WorldEnvironment = _find_env(get_tree().current_scene)
	if we != null:
		_ok(not we.environment.ssao_enabled and not we.environment.glow_enabled, "SSAO + glow off in the level environment")
	else:
		_ok(false, "level has a WorldEnvironment")
	var sfx: int = AudioServer.get_bus_index("SFX")
	_ok(sfx > 0 and absf(AudioServer.get_bus_volume_db(sfx) - linear_to_db(0.5)) < 0.01, "SFX bus at 50 %% (%.2f dB)" % AudioServer.get_bus_volume_db(sfx))
	_ok(AudioServer.get_bus_index("Music") > 0 and AudioServer.get_bus_index("Voice") > 0 and AudioServer.get_bus_index("Ambience") > 0, "Music/Voice/Ambience buses exist")
	_ok(AudioServer.is_bus_mute(0), "master stays muted in test mode")
	_ok(AiEnv.difficulty() == "hard", "AI reads difficulty from Game.settings")
	var store: Node = Game.settings_store
	var cb: CanvasLayer = store.get_node_or_null("ColorBlindLayer")
	_ok(cb != null and cb.visible, "colour-blind pass on")
	var film: ColorRect = get_tree().current_scene.get_node_or_null("PostFxLayer/Film")
	if film != null:
		_ok(float((film.material as ShaderMaterial).get_shader_parameter("grain_amount")) == 0.0, "PostFx film grain off")
		_ok(float((film.material as ShaderMaterial).get_shader_parameter("scanline_amount")) > 0.0, "PostFx VHS still on")
	var cam: Camera3D = vp.get_camera_3d()
	if cam != null:
		_ok(is_equal_approx(cam.far, 150.0), "view distance near -> camera far 150")
	var has_f: bool = false
	for e: InputEvent in InputMap.action_get_events("reload"):
		if Store.encode(e) == f_code:
			has_f = true
	_ok(has_f, "InputMap reload now has F")
	var parts: Array[Node] = get_tree().root.find_children("*", "GPUParticles3D", true, false)
	var ok_parts: bool = true
	for p: Node in parts:
		if not is_equal_approx((p as GPUParticles3D).amount_ratio, 0.35):
			ok_parts = false
	_ok(ok_parts, "particles low -> amount_ratio 0.35 on %d emitters" % parts.size())
	# 5. presets
	for p: String in Store.PRESETS:
		_ok(Store.preset_matches(Store.PRESETS[p]) == p, "preset %s recognised" % p)
	# 6. menu
	var mode_before: DisplayServer.WindowMode = DisplayServer.window_get_mode()
	Game.settings.merge(Store.defaults(), true)
	Game.apply_settings()
	var layer := CanvasLayer.new()
	add_child(layer)
	var m: Control = Menu.new()
	layer.add_child(m)
	await _frames(2)
	for i in Menu.TABS.size():
		m.call("select_tab", i)
		await _frames(1)
		var list: VBoxContainer = m.get("_list")
		_ok(list.get_child_count() > 3, "tab %s builds (%d rows)" % [Menu.TABS[i], list.get_child_count()])
	# 6b. Controls tab (playtest 21:00): every basic is on it, and hold/toggle really works in the player
	m.call("select_tab", Menu.TABS.find("CONTROLS"))
	await _frames(1)
	var ck: Array[String] = m.get("_tab_keys")
	for k: String in ["mouse_sens", "ads_mult", "invert_y", "fov", "aim_mode", "crouch_mode", "sprint_mode", "lean_mode", "keys_link"]:
		_ok(ck.has(k), "CONTROLS tab shows %s" % k)
	_ok(str(Store.DEFAULTS["lean_mode"]) == "toggle", "lean_mode defaults to toggle")
	var pl: Node = Game.player
	if pl != null and pl.has_method("lean_input"):
		var gs: Dictionary = Game.settings
		gs["lean_mode"] = "toggle"
		_ok(float(pl.call("lean_input", true, false, true, false, false)) == -1.0, "lean toggle: Q starts a left lean")
		_ok(float(pl.call("lean_input", false, false, false, false, false)) == -1.0, "lean toggle: stays after Q is released")
		_ok(float(pl.call("lean_input", true, false, true, false, false)) == 0.0, "lean toggle: Q again ends it")
		pl.call("lean_input", false, true, false, true, false)
		_ok(float(pl.call("lean_input", true, false, true, false, false)) == 0.0, "lean toggle: the other key ends it")
		pl.call("lean_input", false, true, false, true, false)
		_ok(float(pl.call("lean_input", false, false, false, false, true)) == 0.0, "lean toggle: sprint ends it")
		gs["lean_mode"] = "hold"
		_ok(float(pl.call("lean_input", false, false, false, true, false)) == 1.0, "lean hold: E held leans right")
		_ok(float(pl.call("lean_input", false, false, false, false, false)) == 0.0, "lean hold: release ends it")
		for kind: String in ["aim", "crouch", "sprint"]:
			gs[kind + "_mode"] = "hold"
			var h1: bool = bool(pl.call("mode_input", kind, true, true))
			var h2: bool = bool(pl.call("mode_input", kind, false, false))
			_ok(h1 and not h2, "%s hold: follows the key" % kind)
			gs[kind + "_mode"] = "toggle"
			var t1: bool = bool(pl.call("mode_input", kind, true, true))
			var t2: bool = bool(pl.call("mode_input", kind, false, false))
			var t3: bool = bool(pl.call("mode_input", kind, true, true))
			_ok(t1 and t2 and not t3, "%s toggle: press on, stays, press off" % kind)
			gs[kind + "_mode"] = "hold"
		gs["lean_mode"] = "toggle"
		var ivb: bool = bool(gs["invert_y"])
		gs["invert_y"] = true
		var p0: float = float(pl.get("pitch"))
		pl.call("mouse_look", Vector2(0, 20))
		var inverted_up: bool = float(pl.get("pitch")) > p0
		gs["invert_y"] = false
		var p1: float = float(pl.get("pitch"))
		pl.call("mouse_look", Vector2(0, 20))
		var normal_down: bool = float(pl.get("pitch")) < p1
		gs["invert_y"] = ivb
		_ok(inverted_up and normal_down, "invert Y flips mouse pitch")
	else:
		_ok(false, "player has lean_input/mode_input")
	m.call("_set_value", "preset", "low")
	_ok(str(Game.settings["shadows"]) == "low" and str(Game.settings["ssao"]) == "off", "menu preset LOW applies live")
	m.call("_set_value", "ssao", "high")
	_ok(str(Game.settings["preset"]) == "custom", "editing one option makes the preset CUSTOM")
	m.call("_set_value", "display_mode", "fullscreen")
	_ok(str(Game.settings["display_mode"]) == "windowed", "display mode waits for APPLY")
	m.call("_on_apply")
	_ok(m.get("_modal") != null and str(Game.settings["display_mode"]) == "fullscreen", "APPLY applies display + opens keep/revert")
	m.call("_tick_modal", 10.0)
	_ok(m.get("_modal") != null, "still asking after 10 s")
	m.call("_tick_modal", 6.0)
	_ok(m.get("_modal") == null and str(Game.settings["display_mode"]) == "windowed", "auto-revert after 15 s")
	m.call("_set_value", "resolution", "1280x720")
	m.call("_on_apply")
	m.call("_keep_display")
	_ok(str(Game.settings["resolution"]) == "1280x720" and not bool(m.call("_dirty")), "KEEP keeps and saves")
	_ok(DisplayServer.window_get_mode() == mode_before, "test run never touched the real window")
	m.call("_set_value", "fov", 105.0)
	_ok(is_equal_approx(float(Game.settings["fov"]), 105.0), "FOV applies live")
	m.call("_discard")
	_ok(is_equal_approx(float(Game.settings["fov"]), 80.0), "discard restores the saved FOV")
	m.call("select_tab", 3)
	m.call("debug_bind", "fire", 0, "k:%d" % KEY_W)
	var gb: Dictionary = Game.settings["bindings"]
	_ok(str(gb["fire"][0]) == "k:%d" % KEY_W and str(gb["move_forward"][0]) == "m:%d" % MOUSE_BUTTON_LEFT, "menu rebind W -> FIRE swaps LMB onto FORWARD")
	m.call("_reset_all")
	_ok(var_to_str(Game.settings["bindings"]) == var_to_str(Store.defaults()["bindings"]), "reset all restores the key map")
	m.call("close_now")
	print("[settings-selftest] RESULT %s  %d/%d" % ["PASS" if _fails.is_empty() else "FAIL", _n - _fails.size(), _n])
	for f: String in _fails:
		print("[settings-selftest] failed: ", f)
	get_tree().quit(0 if _fails.is_empty() else 1)


func _find_env(n: Node) -> WorldEnvironment:
	if n == null:
		return null
	if n is WorldEnvironment:
		return n
	for ch: Node in n.get_children():
		var r: WorldEnvironment = _find_env(ch)
		if r != null:
			return r
	return null
