extends Node
## Settings store (child "SettingsStore" of the Game autoload). Owns the defaults, presets, user://settings.cfg,
## and applies Game.settings live: display, viewport/upscaling/AA, shadows, environment (SSAO/SSR/fog/glow),
## camera view distance, particles, PostFx filters, audio buses, key bindings, controller deadzone,
## plus two optional screen passes it owns itself (motion blur under the HUD, colour-blind filter on top).
## Only keys whose value changed since the last apply are re-applied. Test runs never read or write the user file.

const PATH := "user://settings.cfg"
const POSTFX_PATH := "res://scripts/fx/post_fx.gd"
const MBLUR_SHADER := "res://scripts/settings/motion_blur.gdshader"
const CBLIND_SHADER := "res://scripts/settings/colorblind.gdshader"

const DEFAULTS := {
	# graphics
	"preset": "high",
	"display_mode": "windowed",
	"resolution": "1920x1080",
	"res_scale": 1.0,
	"upscaler": "fsr1",
	"vsync": true,
	"fps_cap": 0,
	"fov": 80.0,
	"shadows": "high",
	"ssao": "medium",
	"ssr": true,
	"vol_fog": "high",
	"glow": true,
	"aa": "fxaa",
	"textures": "high",
	"aniso": 4,
	"view_distance": "far",
	"particles": "high",
	# filters
	"film_grain": true,
	"vhs": false,          # look: one clean film grade by default; VHS is opt-in
	"chromatic": true,
	"vignette": true,
	"motion_blur": false,
	"grade": 1.0,
	# controls
	"mouse_sens": 0.0022,
	"ads_mult": 1.0,
	"invert_y": false,
	"aim_mode": "hold",
	"crouch_mode": "hold",
	"sprint_mode": "hold",
	"lean_mode": "toggle",   # playtest: Q/E toggles the lean; the same key again, the other key or sprint ends it
	"pad_sens": 2.6,
	"pad_deadzone": 0.2,
	# audio
	"vol_master": 1.0,
	"vol_music": 0.8,
	"vol_sfx": 1.0,
	"vol_voice": 1.0,
	"vol_ambience": 0.8,
	"subtitles": true,
	"subtitle_size": "medium",
	"speaker_names": true,
	# gameplay
	"difficulty": "normal",
	"crosshair": "dynamic",
	"hit_markers": true,
	"minimap": true,
	"hud_scale": 1.0,
	"colorblind": "off",
	# accessibility
	"head_bob": 1.0,
	"reduce_flash": false,
	"crosshair_color": "ink",
	# legacy key read by Game.play_sfx / play_voice (buses do the real work now)
	"volume_db": 0.0,
}

## Graphics presets. Resolution scale / upscaler / FOV / filters are personal and stay out of presets.
const PRESET_KEYS: Array[String] = ["shadows", "ssao", "ssr", "vol_fog", "glow", "aa", "textures", "aniso", "view_distance", "particles"]
const PRESETS := {
	"low": {"shadows": "low", "ssao": "off", "ssr": false, "vol_fog": "off", "glow": false, "aa": "fxaa",
		"textures": "low", "aniso": 0, "view_distance": "near", "particles": "low"},
	"medium": {"shadows": "medium", "ssao": "low", "ssr": false, "vol_fog": "low", "glow": true, "aa": "fxaa",
		"textures": "medium", "aniso": 2, "view_distance": "medium", "particles": "medium"},
	"high": {"shadows": "high", "ssao": "medium", "ssr": true, "vol_fog": "high", "glow": true, "aa": "fxaa",
		"textures": "high", "aniso": 4, "view_distance": "far", "particles": "high"},
	"ultra": {"shadows": "ultra", "ssao": "high", "ssr": true, "vol_fog": "high", "glow": true, "aa": "taa",
		"textures": "high", "aniso": 16, "view_distance": "max", "particles": "high"},
}
## Keys that change the window: applied only through the menu's APPLY with the 15 s keep/revert prompt.
const DISPLAY_KEYS: Array[String] = ["display_mode", "resolution"]
const RESOLUTIONS: Array[String] = ["1280x720", "1366x768", "1600x900", "1920x1080", "2560x1440", "3440x1440", "3840x2160"]

## Rebindable keyboard/mouse actions, in menu order. "pause" (Esc / Start) is fixed.
const REBIND: Array = [
	["move_forward", "MOVE FORWARD"], ["move_back", "MOVE BACK"], ["move_left", "STRAFE LEFT"], ["move_right", "STRAFE RIGHT"],
	["sprint", "SPRINT"], ["crouch", "CROUCH"], ["crouch_toggle", "CROUCH (ALWAYS TOGGLE)"], ["jump", "JUMP"],
	["lean_left", "LEAN LEFT"], ["lean_right", "LEAN RIGHT"], ["fire", "FIRE"], ["aim", "AIM DOWN SIGHTS"],
	["reload", "RELOAD"], ["use", "USE / PICK UP"], ["weapon_1", "THOMPSON"], ["weapon_2", "M1911"],
	["weapon_next", "NEXT WEAPON"], ["weapon_prev", "PREVIOUS WEAPON"], ["flashlight", "FLASHLIGHT"],
	["show_objective", "SHOW OBJECTIVE"],
]

## Controller layout (fixed, shown in the KEYS tab). Stick axes: [axis, sign].
const PAD_BUTTONS := {
	"jump": JOY_BUTTON_A, "crouch_toggle": JOY_BUTTON_B, "reload": JOY_BUTTON_X, "weapon_next": JOY_BUTTON_Y,
	"lean_left": JOY_BUTTON_LEFT_SHOULDER, "lean_right": JOY_BUTTON_RIGHT_SHOULDER, "sprint": JOY_BUTTON_LEFT_STICK,
	"use": JOY_BUTTON_DPAD_UP, "weapon_1": JOY_BUTTON_DPAD_LEFT, "weapon_2": JOY_BUTTON_DPAD_RIGHT, "pause": JOY_BUTTON_START,
}
const PAD_AXES := {
	"move_left": [JOY_AXIS_LEFT_X, -1.0], "move_right": [JOY_AXIS_LEFT_X, 1.0],
	"move_forward": [JOY_AXIS_LEFT_Y, -1.0], "move_back": [JOY_AXIS_LEFT_Y, 1.0],
	"look_left": [JOY_AXIS_RIGHT_X, -1.0], "look_right": [JOY_AXIS_RIGHT_X, 1.0],
	"look_up": [JOY_AXIS_RIGHT_Y, -1.0], "look_down": [JOY_AXIS_RIGHT_Y, 1.0],
	"fire": [JOY_AXIS_TRIGGER_RIGHT, 1.0], "aim": [JOY_AXIS_TRIGGER_LEFT, 1.0],
}
const PAD_NAMES := {
	JOY_BUTTON_A: "A / CROSS", JOY_BUTTON_B: "B / CIRCLE", JOY_BUTTON_X: "X / SQUARE", JOY_BUTTON_Y: "Y / TRIANGLE",
	JOY_BUTTON_LEFT_SHOULDER: "LB / L1", JOY_BUTTON_RIGHT_SHOULDER: "RB / R1", JOY_BUTTON_LEFT_STICK: "L3",
	JOY_BUTTON_DPAD_UP: "D-PAD UP", JOY_BUTTON_DPAD_LEFT: "D-PAD LEFT", JOY_BUTTON_DPAD_RIGHT: "D-PAD RIGHT", JOY_BUTTON_START: "START",
}

## Joypads whose name contains one of these are never used as the game controller (a racing wheel's
## steering/pedal axes would otherwise strafe, look or hold the trigger).
const NOT_A_PAD: Array[String] = ["wheel", "racing", "pedal", "flight", "throttle", "hotas", "rudder", "shifter", "joystick"]

static var default_bindings: Dictionary = {}

var _applied: Dictionary = {}
var _envs: Array[Environment] = []
var _env_base: Dictionary = {}       # Environment -> {fog_length}
var _mblur: CanvasLayer
var _mblur_mat: ShaderMaterial
var _cblind: CanvasLayer
var _cblind_mat: ShaderMaterial
var _prev_basis: Basis = Basis.IDENTITY
var _have_prev: bool = false


# ------------------------------------------------------------------ static data helpers
static func defaults() -> Dictionary:
	var d: Dictionary = DEFAULTS.duplicate(true)
	d["bindings"] = default_bindings.duplicate(true)
	return d


## Call once after the default InputMap exists: remembers the KB/M defaults and adds the controller layout.
static func capture_default_bindings() -> void:
	default_bindings.clear()
	for pair: Array in REBIND:
		var action: String = pair[0]
		var codes: Array = []
		if InputMap.has_action(action):
			for e: InputEvent in InputMap.action_get_events(action):
				var c: String = encode(e)
				if c != "":
					codes.append(c)
		while codes.size() < 2:
			codes.append("")
		default_bindings[action] = codes.slice(0, 2)
	for action: String in PAD_BUTTONS:
		_ensure_action(action)
		var jb := InputEventJoypadButton.new()
		jb.button_index = PAD_BUTTONS[action]
		InputMap.action_add_event(action, jb)
	for action: String in PAD_AXES:
		_ensure_action(action)
		var jm := InputEventJoypadMotion.new()
		jm.axis = PAD_AXES[action][0]
		jm.axis_value = PAD_AXES[action][1]
		InputMap.action_add_event(action, jm)


static func _ensure_action(action: String) -> void:
	if not InputMap.has_action(action):
		InputMap.add_action(action)


## "k:<physical keycode>" / "m:<mouse button>" / "" (unbound).
static func encode(e: InputEvent) -> String:
	if e is InputEventKey:
		var k: InputEventKey = e
		var code: int = k.physical_keycode if k.physical_keycode != KEY_NONE else k.keycode
		return "k:%d" % code
	if e is InputEventMouseButton:
		return "m:%d" % (e as InputEventMouseButton).button_index
	return ""


static func decode(code: String) -> InputEvent:
	if code.begins_with("k:"):
		var k := InputEventKey.new()
		k.physical_keycode = int(code.substr(2)) as Key
		return k
	if code.begins_with("m:"):
		var m := InputEventMouseButton.new()
		m.button_index = int(code.substr(2)) as MouseButton
		return m
	return null


static func code_name(code: String) -> String:
	if code == "":
		return "\u2014"
	if code.begins_with("m:"):
		var names := {1: "LMB", 2: "RMB", 3: "MMB", 4: "WHEEL UP", 5: "WHEEL DOWN", 6: "WHEEL LEFT", 7: "WHEEL RIGHT", 8: "MOUSE 4", 9: "MOUSE 5"}
		return str(names.get(int(code.substr(2)), "MOUSE %s" % code.substr(2)))
	var kc: int = int(code.substr(2))
	var s: String = OS.get_keycode_string(kc as Key)
	return (s if s != "" else "KEY %d" % kc).to_upper()


static func pad_name(action: String) -> String:
	if PAD_BUTTONS.has(action):
		return str(PAD_NAMES.get(PAD_BUTTONS[action], "?"))
	match action:
		"move_forward", "move_back", "move_left", "move_right":
			return "LEFT STICK"
		"fire":
			return "RT / R2"
		"aim":
			return "LT / L2"
		"weapon_prev":
			return "Y / TRIANGLE"
	return "\u2014"


## Puts `code` into bindings[action][slot]. If another action already uses it, the two swap.
## Returns the action that lost the key ("" when there was no conflict).
static func bind(bindings: Dictionary, action: String, slot: int, code: String) -> String:
	var mine: Array = bindings.get(action, ["", ""])
	var old: String = str(mine[slot])
	var loser: String = ""
	if code != "":
		for other: String in bindings:
			var arr: Array = bindings[other]
			for i in arr.size():
				if str(arr[i]) == code and not (other == action and i == slot):
					if other == action:
						arr[i] = old      # same action, other slot: just swap the two slots
					else:
						arr[i] = old
						loser = other
	mine[slot] = code
	bindings[action] = mine
	return loser


## Every code bound to more than one action -> [actions]. Empty when clean.
static func conflicts(bindings: Dictionary) -> Dictionary:
	var by_code: Dictionary = {}
	for action: String in bindings:
		for c: Variant in bindings[action]:
			var code: String = str(c)
			if code == "":
				continue
			if not by_code.has(code):
				by_code[code] = []
			if not (by_code[code] as Array).has(action):
				(by_code[code] as Array).append(action)
	var out: Dictionary = {}
	for code: String in by_code:
		if (by_code[code] as Array).size() > 1:
			out[code] = by_code[code]
	return out


static func preset_matches(s: Dictionary) -> String:
	for p: String in PRESETS:
		var ok: bool = true
		for k: String in PRESET_KEYS:
			if str(PRESETS[p][k]) != str(s.get(k)):
				ok = false
				break
		if ok:
			return p
	return "custom"


static func load_file(s: Dictionary, path: String = PATH) -> bool:
	var cf := ConfigFile.new()
	if cf.load(path) != OK:
		return false
	for k: String in DEFAULTS:
		if cf.has_section_key("settings", k):
			var v: Variant = cf.get_value("settings", k)
			if typeof(v) == typeof(DEFAULTS[k]) or (DEFAULTS[k] is float and v is int):
				s[k] = float(v) if DEFAULTS[k] is float else v
	var b: Dictionary = s.get("bindings", {})
	if cf.has_section("bindings"):
		for action: String in cf.get_section_keys("bindings"):
			var v: Variant = cf.get_value("bindings", action)
			if b.has(action) and v is Array and (v as Array).size() == 2:
				b[action] = [str(v[0]), str(v[1])]
	s["bindings"] = b
	return true


static func save_file(s: Dictionary, path: String = PATH) -> int:
	var cf := ConfigFile.new()
	for k: String in DEFAULTS:
		cf.set_value("settings", k, s.get(k, DEFAULTS[k]))
	var b: Dictionary = s.get("bindings", {})
	for action: String in b:
		cf.set_value("bindings", action, b[action])
	return cf.save(path)


# ------------------------------------------------------------------ node
func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	ensure_buses()
	get_tree().node_added.connect(_on_node_added)
	Input.joy_connection_changed.connect(func(_id: int, _c: bool) -> void: assign_pad())
	assign_pad()
	get_tree().root.size_changed.connect(func() -> void: _emit_changed())


## First connected joypad that is a gamepad (wheels, flight sticks skipped), or -1.
static func pick_pad() -> int:
	for id: int in Input.get_connected_joypads():
		var n: String = Input.get_joy_name(id).to_lower()
		var skip: bool = false
		for w: String in NOT_A_PAD:
			if n.contains(w):
				skip = true
		if not skip:
			return id
	return -1


## Binds the controller layout to the picked gamepad only (device 9999 = nothing when there is none).
static func assign_pad() -> void:
	var id: int = pick_pad()
	var dev: int = id if id >= 0 else 9999
	for action: String in PAD_BUTTONS.keys() + PAD_AXES.keys():
		if not InputMap.has_action(action):
			continue
		for e: InputEvent in InputMap.action_get_events(action):
			if (e is InputEventJoypadButton or e is InputEventJoypadMotion) and e.device != dev:
				var c: InputEvent = e.duplicate()
				c.device = dev
				InputMap.action_erase_event(action, e)
				InputMap.action_add_event(action, c)


static func ensure_buses() -> void:
	for n: String in ["Music", "SFX", "Voice", "Ambience"]:
		if AudioServer.get_bus_index(n) < 0:
			AudioServer.add_bus()
			var i: int = AudioServer.bus_count - 1
			AudioServer.set_bus_name(i, n)
			AudioServer.set_bus_send(i, "Master")


func window_allowed() -> bool:
	var g: Node = get_parent()
	var tm: bool = bool(g.get("test_mode")) if g != null else false
	if tm or DisplayServer.get_name() == "headless":
		return false
	# an offscreen/scripted run (--position / --resolution on the command line) keeps its window as given
	for a: String in OS.get_cmdline_args():
		if a.begins_with("--position") or a.begins_with("--resolution"):
			return false
	return true


## Re-apply everything that changed since the last call (force = everything).
func apply(s: Dictionary, force: bool = false) -> void:
	var groups: Dictionary = {}
	for k: String in s:
		if force or not _applied.has(k) or str(_applied[k]) != str(s[k]):
			groups[_group(k)] = true
	if groups.has("display"):
		apply_display(s)
	if groups.has("sync"):
		_apply_sync(s)
	if groups.has("viewport") or groups.has("shadows"):
		_apply_viewport(s)
		_apply_shadows(s)
	if groups.has("env") or groups.has("camera"):
		for e: Environment in _envs:
			_apply_env(e, s)
		_apply_camera(get_viewport().get_camera_3d(), s)
	if groups.has("particles"):
		_apply_particles(get_tree().root, s)
	if groups.has("postfx"):
		_apply_postfx(s)
	if groups.has("audio"):
		_apply_audio(s)
	if groups.has("bindings") or groups.has("pad"):
		_apply_bindings(s)
	for k: String in s:
		_applied[k] = (s[k] as Dictionary).duplicate(true) if s[k] is Dictionary else s[k]
	_emit_changed()


func _emit_changed() -> void:
	var g: Node = get_parent()
	if g != null and g.has_signal("settings_changed"):
		g.emit_signal("settings_changed")


func _group(k: String) -> String:
	match k:
		"display_mode", "resolution":
			return "display"
		"vsync", "fps_cap":
			return "sync"
		"res_scale", "upscaler", "aa", "aniso", "textures":
			return "viewport"
		"shadows":
			return "shadows"
		"ssao", "ssr", "vol_fog", "glow":
			return "env"
		"view_distance":
			return "camera"
		"particles":
			return "particles"
		"film_grain", "vhs", "chromatic", "vignette", "motion_blur", "grade", "reduce_flash", "colorblind":
			return "postfx"
		"vol_master", "vol_music", "vol_sfx", "vol_voice", "vol_ambience":
			return "audio"
		"bindings":
			return "bindings"
		"pad_deadzone":
			return "pad"
	return "hud"


# ------------------------------------------------------------------ appliers
func apply_display(s: Dictionary) -> void:
	_applied["display_mode"] = s.get("display_mode")
	_applied["resolution"] = s.get("resolution")
	if not window_allowed():
		return
	match str(s.get("display_mode", "windowed")):
		"fullscreen":
			DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_EXCLUSIVE_FULLSCREEN)
		"borderless":
			DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_FULLSCREEN)
		_:
			DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED)
			var sz: Vector2i = parse_res(str(s.get("resolution", "1920x1080")))
			var scr: int = DisplayServer.window_get_current_screen()
			var ss: Vector2i = DisplayServer.screen_get_size(scr)
			sz = Vector2i(mini(sz.x, ss.x), mini(sz.y, ss.y))
			DisplayServer.window_set_size(sz)
			DisplayServer.window_set_position(DisplayServer.screen_get_position(scr) + (ss - sz) / 2)


static func parse_res(r: String) -> Vector2i:
	var p: PackedStringArray = r.split("x")
	if p.size() != 2:
		return Vector2i(1920, 1080)
	return Vector2i(maxi(640, int(p[0])), maxi(360, int(p[1])))


func _apply_sync(s: Dictionary) -> void:
	if not window_allowed():
		return
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_ENABLED if bool(s.get("vsync", true)) else DisplayServer.VSYNC_DISABLED)
	Engine.max_fps = int(s.get("fps_cap", 0))


func _apply_viewport(s: Dictionary) -> void:
	var vp: Viewport = get_tree().root
	var scale: float = clampf(float(s.get("res_scale", 1.0)), 0.5, 1.0)
	match str(s.get("upscaler", "fsr1")):
		"fsr2":
			vp.scaling_3d_mode = Viewport.SCALING_3D_MODE_FSR2
		"fsr1":
			vp.scaling_3d_mode = Viewport.SCALING_3D_MODE_FSR if scale < 0.999 else Viewport.SCALING_3D_MODE_BILINEAR
		_:
			vp.scaling_3d_mode = Viewport.SCALING_3D_MODE_BILINEAR
	vp.scaling_3d_scale = scale
	vp.fsr_sharpness = 0.2
	var aa: String = str(s.get("aa", "fxaa"))
	vp.screen_space_aa = Viewport.SCREEN_SPACE_AA_FXAA if aa == "fxaa" else Viewport.SCREEN_SPACE_AA_DISABLED
	vp.use_taa = aa == "taa"
	match aa:
		"msaa2":
			vp.msaa_3d = Viewport.MSAA_2X
		"msaa4":
			vp.msaa_3d = Viewport.MSAA_4X
		"msaa8":
			vp.msaa_3d = Viewport.MSAA_8X
		_:
			vp.msaa_3d = Viewport.MSAA_DISABLED
	var an: int = int(s.get("aniso", 4))
	vp.anisotropic_filtering_level = {0: Viewport.ANISOTROPY_DISABLED, 2: Viewport.ANISOTROPY_2X, 4: Viewport.ANISOTROPY_4X,
		8: Viewport.ANISOTROPY_8X, 16: Viewport.ANISOTROPY_16X}.get(an, Viewport.ANISOTROPY_4X)
	vp.texture_mipmap_bias = {"low": 1.0, "medium": 0.5, "high": 0.0}.get(str(s.get("textures", "high")), 0.0)
	vp.mesh_lod_threshold = {"near": 4.0, "medium": 2.0, "far": 1.0, "max": 0.5}.get(str(s.get("view_distance", "far")), 1.0)


func _apply_shadows(s: Dictionary) -> void:
	var q: String = str(s.get("shadows", "high"))
	var size: int = {"low": 1024, "medium": 2048, "high": 4096, "ultra": 8192}.get(q, 4096)
	var soft: int = {"low": RenderingServer.SHADOW_QUALITY_HARD, "medium": RenderingServer.SHADOW_QUALITY_SOFT_VERY_LOW,
		"high": RenderingServer.SHADOW_QUALITY_SOFT_LOW, "ultra": RenderingServer.SHADOW_QUALITY_SOFT_MEDIUM}.get(q, RenderingServer.SHADOW_QUALITY_SOFT_LOW)
	RenderingServer.directional_shadow_atlas_set_size(size, true)
	RenderingServer.directional_soft_shadow_filter_set_quality(soft as RenderingServer.ShadowQuality)
	RenderingServer.positional_soft_shadow_filter_set_quality(soft as RenderingServer.ShadowQuality)
	get_tree().root.positional_shadow_atlas_size = size


func _apply_env(e: Environment, s: Dictionary) -> void:
	if e == null:
		return
	if not _env_base.has(e):
		_env_base[e] = {"fog_length": e.volumetric_fog_length, "fog": e.volumetric_fog_enabled, "ssao": e.ssao_enabled, "glow": e.glow_enabled}
	var base: Dictionary = _env_base[e]
	var ssao: String = str(s.get("ssao", "medium"))
	e.ssao_enabled = ssao != "off" and bool(base["ssao"])
	match ssao:
		"low":
			RenderingServer.environment_set_ssao_quality(RenderingServer.ENV_SSAO_QUALITY_LOW, true, 0.5, 2, 50.0, 300.0)
		"high":
			RenderingServer.environment_set_ssao_quality(RenderingServer.ENV_SSAO_QUALITY_HIGH, false, 0.5, 2, 50.0, 300.0)
		_:
			RenderingServer.environment_set_ssao_quality(RenderingServer.ENV_SSAO_QUALITY_MEDIUM, true, 0.5, 2, 50.0, 300.0)
	e.ssr_enabled = bool(s.get("ssr", false))
	e.ssr_max_steps = 48
	var fog: String = str(s.get("vol_fog", "high"))
	e.volumetric_fog_enabled = fog != "off" and bool(base["fog"])
	if fog == "low":
		RenderingServer.environment_set_volumetric_fog_volume_size(48, 48)
		RenderingServer.environment_set_volumetric_fog_filter_active(false)
	else:
		RenderingServer.environment_set_volumetric_fog_volume_size(64, 64)
		RenderingServer.environment_set_volumetric_fog_filter_active(true)
	var vd: float = {"near": 0.55, "medium": 0.8, "far": 1.0, "max": 1.2}.get(str(s.get("view_distance", "far")), 1.0)
	e.volumetric_fog_length = float(base["fog_length"]) * vd
	e.glow_enabled = bool(s.get("glow", true)) and bool(base["glow"])


func _apply_camera(cam: Camera3D, s: Dictionary) -> void:
	if cam == null or cam.get_viewport() != get_tree().root:
		return
	cam.far = {"near": 150.0, "medium": 300.0, "far": 600.0, "max": 900.0}.get(str(s.get("view_distance", "far")), 600.0)


func _particle_ratio(s: Dictionary) -> float:
	return {"low": 0.35, "medium": 0.7, "high": 1.0}.get(str(s.get("particles", "high")), 1.0)


func _apply_particles(n: Node, s: Dictionary) -> void:
	if n is GPUParticles3D:
		(n as GPUParticles3D).amount_ratio = _particle_ratio(s)
	for c: Node in n.get_children():
		_apply_particles(c, s)


func _apply_postfx(s: Dictionary) -> void:
	var scene: Node = get_tree().current_scene
	if scene != null and ResourceLoader.exists(POSTFX_PATH):
		var pfx: Script = load(POSTFX_PATH)
		if pfx.has_method("apply_settings"):
			pfx.call("apply_settings", scene)
	_ensure_screen_passes()
	_mblur.visible = bool(s.get("motion_blur", false))
	_have_prev = false
	var cb: String = str(s.get("colorblind", "off"))
	_cblind.visible = cb != "off"
	_cblind_mat.set_shader_parameter("mode", {"protanopia": 1, "deuteranopia": 2, "tritanopia": 3}.get(cb, 0))


func _ensure_screen_passes() -> void:
	if _mblur != null:
		return
	_mblur = CanvasLayer.new()
	_mblur.name = "MotionBlurLayer"
	_mblur.layer = 5          # over the 3D frame, under the HUD (10)
	_mblur_mat = ShaderMaterial.new()
	_mblur_mat.shader = load(MBLUR_SHADER)
	_mblur.add_child(_full_rect(_mblur_mat))
	add_child(_mblur)
	_cblind = CanvasLayer.new()
	_cblind.name = "ColorBlindLayer"
	_cblind.layer = 120       # over everything, HUD and menus included
	_cblind_mat = ShaderMaterial.new()
	_cblind_mat.shader = load(CBLIND_SHADER)
	_cblind.add_child(_full_rect(_cblind_mat))
	add_child(_cblind)


func _full_rect(mat: ShaderMaterial) -> ColorRect:
	var r := ColorRect.new()
	r.mouse_filter = Control.MOUSE_FILTER_IGNORE
	r.set_anchors_preset(Control.PRESET_FULL_RECT)
	r.material = mat
	return r


func _apply_audio(s: Dictionary) -> void:
	ensure_buses()
	var g: Node = get_parent()
	var tm: bool = bool(g.get("test_mode")) if g != null else false
	for pair: Array in [["Master", "vol_master"], ["Music", "vol_music"], ["SFX", "vol_sfx"], ["Voice", "vol_voice"], ["Ambience", "vol_ambience"]]:
		var i: int = AudioServer.get_bus_index(pair[0])
		var v: float = clampf(float(s.get(pair[1], 1.0)), 0.0, 1.0)
		AudioServer.set_bus_volume_db(i, linear_to_db(maxf(v, 0.0001)))
		AudioServer.set_bus_mute(i, v <= 0.001 or (i == 0 and tm))


func _apply_bindings(s: Dictionary) -> void:
	var b: Dictionary = s.get("bindings", {})
	for action: String in b:
		if not InputMap.has_action(action):
			continue
		for e: InputEvent in InputMap.action_get_events(action):
			if e is InputEventKey or e is InputEventMouseButton:
				InputMap.action_erase_event(action, e)
		for c: Variant in b[action]:
			var ev: InputEvent = decode(str(c))
			if ev != null:
				InputMap.action_add_event(action, ev)
	var dz: float = clampf(float(s.get("pad_deadzone", 0.2)), 0.05, 0.6)
	for action: String in PAD_AXES:
		if InputMap.has_action(action):
			InputMap.action_set_deadzone(action, dz)


# ------------------------------------------------------------------ live hooks
func _on_node_added(n: Node) -> void:
	var g: Node = get_parent()
	if g == null:
		return
	var s: Dictionary = g.get("settings")
	if n is WorldEnvironment:
		_track_env.call_deferred(n as WorldEnvironment)
	elif n is GPUParticles3D:
		(n as GPUParticles3D).amount_ratio = _particle_ratio(s)
	elif n is Camera3D:
		_apply_camera_deferred.call_deferred(n as Camera3D)
	elif n.name == "PostFxLayer":
		_apply_postfx.call_deferred(s)


func _track_env(we: WorldEnvironment) -> void:
	if not is_instance_valid(we) or we.environment == null:
		return
	var e: Environment = we.environment
	for old: Environment in _envs.duplicate():
		if not is_instance_valid(old):
			_envs.erase(old)
	if not _envs.has(e):
		_envs.append(e)
	_apply_env(e, get_parent().get("settings"))


func _apply_camera_deferred(cam: Camera3D) -> void:
	if is_instance_valid(cam) and cam.is_inside_tree():
		_apply_camera(cam, get_parent().get("settings"))


func _process(_delta: float) -> void:
	if _mblur == null or not _mblur.visible:
		return
	var cam: Camera3D = get_viewport().get_camera_3d()
	if cam == null or get_tree().paused:
		_mblur_mat.set_shader_parameter("velocity", Vector2.ZERO)
		_have_prev = false
		return
	var b: Basis = cam.global_transform.basis.orthonormalized()
	var v := Vector2.ZERO
	if _have_prev:
		# angular change projected to screen: yaw -> x, pitch -> y (fraction of the view per frame)
		var fwd_prev: Vector3 = -_prev_basis.z
		var local: Vector3 = b.inverse() * fwd_prev
		var tan_half: float = tan(deg_to_rad(cam.fov) * 0.5)
		if local.z < -0.01:
			var aspect: float = get_viewport().get_visible_rect().size.aspect()
			v = Vector2(local.x / -local.z / (tan_half * aspect), -local.y / -local.z / tan_half) * 0.5
	_prev_basis = b
	_have_prev = true
	_mblur_mat.set_shader_parameter("velocity", v.limit_length(0.06))
