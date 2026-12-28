extends Control
## OUTFIT '94 options screen (ui94 look): tabs GRAPHICS / FILTERS / CONTROLS / KEYS / AUDIO / GAMEPLAY / ACCESSIBILITY.
## Every change is applied live through Game.settings, except the window (display mode, resolution): those wait for
## APPLY and then ask "keep?" with a 15 s auto-revert. APPLY writes user://settings.cfg. BACK with unsaved changes asks
## to discard. RESET resets this tab or everything. Keys: click a slot, press a key or mouse button (Esc cancels,
## Delete clears); a key already used elsewhere is swapped and the swap is shown.
## Keyboard/controller: Up/Down rows, Left/Right change, Q/E or LB/RB tabs, Esc/B back. Process ALWAYS (works paused).

signal closed

const S := preload("res://ui94/scripts/ui94_style.gd")
const Store := preload("res://scripts/settings/settings_store.gd")
const TABS: Array[String] = ["GRAPHICS", "FILTERS", "CONTROLS", "KEYS", "AUDIO", "GAMEPLAY", "ACCESSIBILITY"]
const CONFIRM_S := 15.0
const ROW_H := 48.0
const VALUE_W := 400.0

const ON_OFF := [[false, "OFF"], [true, "ON"]]
const HOLD_TOGGLE := [["hold", "HOLD"], ["toggle", "TOGGLE"]]
const QUALITY4 := [["low", "LOW"], ["medium", "MEDIUM"], ["high", "HIGH"], ["ultra", "ULTRA"]]
const QUALITY3 := [["low", "LOW"], ["medium", "MEDIUM"], ["high", "HIGH"]]

## key -> [description, cost line]
const DESC := {
	"display_mode": ["Windowed, borderless (fullscreen window, instant alt-tab) or exclusive fullscreen (lowest latency). Needs APPLY; reverts after 15 s unless you keep it.", ""],
	"resolution": ["Window size in windowed mode. Borderless and fullscreen use the desktop resolution. Needs APPLY.", ""],
	"vsync": ["Syncs frames to the monitor refresh. Removes tearing, adds a little input lag.", ""],
	"fps_cap": ["Upper limit for the frame rate. Lower caps save power and fan noise.", ""],
	"fov": ["Field of view, horizontal degrees at 4:3 (the classic shooter value). Wider sees more, smaller targets.", "GPU: LOW"],
	"res_scale": ["Renders the 3D scene at this share of the window and upscales it. The HUD stays sharp.", "GPU: VERY HIGH"],
	"upscaler": ["How the 3D image is scaled up. FSR 2.2 is temporal and sharpest (it also anti-aliases); FSR 1.0 is spatial; bilinear is plain.", "GPU: LOW"],
	"preset": ["Sets every quality option below at once. Changing one of them makes it CUSTOM.", ""],
	"shadows": ["Shadow map resolution and softness for the moon and the lamps.", "GPU: HIGH   VRAM: MEDIUM"],
	"ssao": ["Screen-space ambient occlusion: contact shadows in corners, under tables and cars.", "GPU: MEDIUM"],
	"ssr": ["Screen-space reflections on wet asphalt, puddles and polished wood.", "GPU: HIGH"],
	"vol_fog": ["Volumetric fog: light shafts from street lamps and neon in the snow haze.", "GPU: HIGH"],
	"glow": ["Bloom around neon signs, lamps and muzzle flashes.", "GPU: LOW"],
	"aa": ["Anti-aliasing. FXAA is cheap and soft; TAA is smooth in motion; MSAA is sharp on geometry edges only.", "GPU: LOW TO HIGH"],
	"textures": ["Texture sharpness at a distance (mipmap bias).", "GPU: LOW"],
	"aniso": ["Anisotropic filtering: keeps floors and streets sharp at grazing angles.", "GPU: LOW"],
	"view_distance": ["How far the camera draws and how long models keep full detail.", "CPU+GPU: MEDIUM"],
	"particles": ["Amount of snow, sparks, dust and debris particles.", "GPU: MEDIUM"],
	"film_grain": ["Moving 16 mm film grain over the image.", ""],
	"vhs": ["VHS look: scanlines, colour bleed, tape wobble and tracking bands.", ""],
	"chromatic": ["Colour fringing towards the screen edges, like a cheap lens.", ""],
	"vignette": ["Darker screen corners.", ""],
	"motion_blur": ["Blur when the camera turns fast. Off by default.", "GPU: LOW"],
	"grade": ["Strength of the cold-shadows / amber-mids 1994 colour grade. 0 % = neutral colours.", ""],
	"mouse_sens": ["Mouse look speed.", ""],
	"ads_mult": ["Extra multiplier for mouse and stick speed while aiming down sights (on top of the zoom-matched speed).", ""],
	"invert_y": ["Push the mouse or stick forward to look down.", ""],
	"aim_mode": ["Hold the aim button, or press once to aim and again to stop.", ""],
	"crouch_mode": ["Hold the crouch key, or press once to stay crouched. C always toggles.", ""],
	"sprint_mode": ["Hold sprint, or press once; it ends when you stop moving forward.", ""],
	"lean_mode": ["Toggle: Q or E leans and stays; the same key again, the other key or sprinting ends it. Hold: lean only while the key is held.", ""],
	"keys_link": ["Open the KEYS tab to change any key or mouse button.", ""],
	"pad_sens": ["Right-stick look speed (turn rate at full deflection).", ""],
	"pad_deadzone": ["Stick dead zone. Raise it if the view drifts on its own.", ""],
	"vol_master": ["Everything.", ""],
	"vol_music": ["Score and radio music.", ""],
	"vol_sfx": ["Guns, impacts, footsteps, doors, cars.", ""],
	"vol_voice": ["Dialogue and shouts.", ""],
	"vol_ambience": ["Room tone, wind, distant city.", ""],
	"subtitles": ["Show dialogue as text at the bottom of the screen.", ""],
	"subtitle_size": ["Subtitle text size.", ""],
	"speaker_names": ["Show who is talking above the subtitle.", ""],
	"difficulty": ["EASY: the bratva aim worse and react slower. HARD: they aim better, react faster and hit harder. New enemies use it at once; a restart applies it to everyone.", ""],
	"crosshair": ["DYNAMIC grows with weapon spread. STATIC, DOT and CIRCLE stay fixed. OFF hides it (iron sights still work).", ""],
	"hit_markers": ["Show the X marker when your bullets hit.", ""],
	"minimap": ["Show the round minimap in the corner.", ""],
	"hud_scale": ["Size of the whole HUD.", ""],
	"colorblind": ["Colour correction filter for the whole screen, HUD and menus included.", "GPU: LOW"],
	"head_bob": ["Camera bob while walking and running. Lower it if motion makes you feel sick.", ""],
	"reduce_flash": ["Removes VHS jitter and tracking flashes.", ""],
	"crosshair_color": ["Crosshair colour. Pick one that stands out for your eyes.", ""],
}

var store: Node
var _work: Dictionary = {}
var _saved: Dictionary = {}
var _tab: int = 0
var _tab_buttons: Array[Button] = []
var _tab_lines: Array[ColorRect] = []
var _tab_keys: Array[String] = []
var _scroll: ScrollContainer
var _list: VBoxContainer
var _refresh: Array[Callable] = []
var _desc_title: Label
var _desc_body: Label
var _desc_cost: Label
var _desc_default: Label
var _status: Label
var _notice: Label
var _notice_t: float = 0.0
var _capture: Dictionary = {}
var _modal: Control = null
var _modal_buttons: Array[Button] = []
var _modal_count: Label
var _modal_t: float = -1.0
var _modal_timeout: Callable
var _osd: Label
var _clock: float = 0.0


func _ready() -> void:
	store = Game.settings_store
	_saved = Game.settings.duplicate(true)
	_work = Game.settings.duplicate(true)
	theme = load(S.THEME_PATH)
	process_mode = Node.PROCESS_MODE_ALWAYS
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(S.vhs_overlay(0.7, 0.45, 0.8))
	var shade := ColorRect.new()
	shade.color = Color(0.0, 0.0, 0.0, 0.78)
	shade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	shade.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(shade)

	var head := S.label("OPTIONS", "display", 84, S.INK, 700, 8)
	head.position = Vector2(96, 30)
	add_child(head)
	var sub := S.label("OUTFIT '94  \u2014  SETUP", "type_bold", 20, S.INK_DIM, 700, 3)
	sub.position = Vector2(104, 140)
	add_child(sub)
	_osd = S.label("SETUP \u25B6", "type_bold", 30, Color(0.95, 0.97, 1.0), 700, 2)
	_osd.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	_osd.position = Vector2(-260, 48)
	add_child(_osd)

	var tabs := HBoxContainer.new()
	tabs.position = Vector2(96, 186)
	tabs.add_theme_constant_override("separation", 34)
	add_child(tabs)
	for i in TABS.size():
		var tb := Button.new()
		tb.flat = true
		tb.focus_mode = Control.FOCUS_NONE
		tb.text = TABS[i]
		tb.add_theme_font_override("font", S.font("display", 600, 3))
		tb.add_theme_font_size_override("font_size", 28)
		tb.pressed.connect(select_tab.bind(i))
		var line := ColorRect.new()
		line.color = S.NEON
		line.mouse_filter = Control.MOUSE_FILTER_IGNORE
		line.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
		line.offset_top = -3
		tb.add_child(line)
		tabs.add_child(tb)
		_tab_buttons.append(tb)
		_tab_lines.append(line)
	var qe := S.label("Q \u25C0   \u25B6 E", "hud_bold", 18, S.INK_DIM, 600, 3)
	qe.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	qe.position = Vector2(-240, 200)
	add_child(qe)
	var rule := ColorRect.new()
	rule.color = S.INK_FAINT
	rule.mouse_filter = Control.MOUSE_FILTER_IGNORE
	rule.set_anchors_preset(Control.PRESET_TOP_WIDE)
	rule.offset_left = 96
	rule.offset_right = -96
	rule.offset_top = 240
	rule.offset_bottom = 241
	add_child(rule)

	_scroll = ScrollContainer.new()
	_scroll.anchor_bottom = 1.0
	_scroll.offset_left = 96
	_scroll.offset_top = 262
	_scroll.offset_right = 1176
	_scroll.offset_bottom = -176
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_scroll.follow_focus = true
	add_child(_scroll)
	_list = VBoxContainer.new()
	_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_list.add_theme_constant_override("separation", 2)
	_scroll.add_child(_list)

	# description column
	var desc := VBoxContainer.new()
	desc.anchor_left = 1.0
	desc.anchor_right = 1.0
	desc.offset_left = -660
	desc.offset_right = -96
	desc.offset_top = 268
	desc.add_theme_constant_override("separation", 14)
	add_child(desc)
	var bar := ColorRect.new()
	bar.color = S.NEON
	bar.custom_minimum_size = Vector2(64, 4)
	bar.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	desc.add_child(bar)
	_desc_title = S.label("", "display", 38, S.INK, 600, 3)
	_desc_title.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	desc.add_child(_desc_title)
	_desc_body = S.label("", "type", 22, S.INK, 400, 0)
	_desc_body.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_desc_body.custom_minimum_size = Vector2(560, 0)
	desc.add_child(_desc_body)
	_desc_cost = S.label("", "hud_bold", 22, S.NEON, 600, 4)
	desc.add_child(_desc_cost)
	_desc_default = S.label("", "hud_bold", 18, S.INK_DIM, 600, 4)
	desc.add_child(_desc_default)

	# footer
	_status = S.label("", "hud_bold", 20, S.NEON, 600, 4)
	_status.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
	_status.position = Vector2(104, -168)
	add_child(_status)
	_notice = S.label("", "hud_bold", 20, S.INK, 600, 3)
	_notice.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
	_notice.position = Vector2(560, -168)
	add_child(_notice)
	var foot := HBoxContainer.new()
	foot.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
	foot.position = Vector2(96, -132)
	foot.add_theme_constant_override("separation", 18)
	add_child(foot)
	for pair: Array in [["APPLY", _on_apply], ["RESET TO DEFAULTS", _on_reset], ["BACK", _on_back]]:
		var b := Button.new()
		b.text = pair[0]
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		b.custom_minimum_size = Vector2(0, 56)
		b.add_theme_font_size_override("font_size", 30)
		b.pressed.connect(pair[1])
		b.mouse_entered.connect(b.grab_focus)
		b.focus_entered.connect(_describe_footer.bind(str(pair[0])))
		foot.add_child(b)
	var hints := S.label("ENTER  SELECT      \u25C0 \u25B6  CHANGE      Q / E  TAB      ESC  BACK", "hud_bold", 18, S.INK_DIM, 600, 3)
	hints.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	hints.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	hints.position = Vector2(-900, -112)
	hints.size = Vector2(804, 30)
	add_child(hints)
	select_tab(0)


# ------------------------------------------------------------------ tabs
func select_tab(i: int) -> void:
	_tab = wrapi(i, 0, TABS.size())
	for j in _tab_buttons.size():
		var on: bool = j == _tab
		_tab_buttons[j].add_theme_color_override("font_color", S.INK if on else S.INK_DIM)
		_tab_buttons[j].add_theme_color_override("font_hover_color", S.INK)
		_tab_lines[j].visible = on
	for c: Node in _list.get_children():
		_list.remove_child(c)
		c.queue_free()
	_refresh.clear()
	_tab_keys.clear()
	match TABS[_tab]:
		"GRAPHICS":
			_build_graphics()
		"FILTERS":
			_build_filters()
		"CONTROLS":
			_build_controls()
		"KEYS":
			_build_keys()
		"AUDIO":
			_build_audio()
		"GAMEPLAY":
			_build_gameplay()
		"ACCESSIBILITY":
			_build_access()
	_scroll.scroll_vertical = 0
	_update_status()
	_focus_first.call_deferred()


func _focus_first() -> void:
	for c: Node in _list.get_children():
		var f: Control = _first_focusable(c)
		if f != null:
			f.grab_focus()
			return


func _first_focusable(n: Node) -> Control:
	if n is Control and (n as Control).focus_mode == Control.FOCUS_ALL and (n as Control).visible:
		return n as Control
	for c: Node in n.get_children():
		var r: Control = _first_focusable(c)
		if r != null:
			return r
	return null


func _build_graphics() -> void:
	_section("DISPLAY")
	_cycle("display_mode", "DISPLAY MODE", [["windowed", "WINDOWED"], ["borderless", "BORDERLESS"], ["fullscreen", "FULLSCREEN"]])
	var res: Array = []
	var scr: Vector2i = DisplayServer.screen_get_size()
	for r: String in Store.RESOLUTIONS:
		var v: Vector2i = Store.parse_res(r)
		if scr.x < 1280 or (v.x <= scr.x and v.y <= scr.y) or r == str(_work.get("resolution")):
			res.append([r, r.replace("x", " \u00D7 ")])
	_cycle("resolution", "RESOLUTION", res)
	_cycle("vsync", "VSYNC", ON_OFF)
	_cycle("fps_cap", "FRAME RATE LIMIT", [[30, "30"], [60, "60"], [120, "120"], [144, "144"], [0, "UNLIMITED"]])
	_slider("fov", "FIELD OF VIEW", 70.0, 110.0, 1.0, func(v: float) -> String: return "%d\u00B0" % roundi(v))
	_slider("res_scale", "RESOLUTION SCALE", 0.5, 1.0, 0.05, _pct)
	_cycle("upscaler", "UPSCALING", [["bilinear", "BILINEAR"], ["fsr1", "AMD FSR 1.0"], ["fsr2", "AMD FSR 2.2"]])
	_section("QUALITY")
	_cycle("preset", "QUALITY PRESET", [["low", "LOW"], ["medium", "MEDIUM"], ["high", "HIGH"], ["ultra", "ULTRA"]])
	_cycle("shadows", "SHADOW QUALITY", QUALITY4)
	_cycle("ssao", "AMBIENT OCCLUSION (SSAO)", [["off", "OFF"], ["low", "LOW"], ["medium", "MEDIUM"], ["high", "HIGH"]])
	_cycle("ssr", "SCREEN-SPACE REFLECTIONS", ON_OFF)
	_cycle("vol_fog", "VOLUMETRIC FOG", [["off", "OFF"], ["low", "LOW"], ["high", "HIGH"]])
	_cycle("glow", "GLOW / BLOOM", ON_OFF)
	_cycle("aa", "ANTI-ALIASING", [["off", "OFF"], ["fxaa", "FXAA"], ["taa", "TAA"], ["msaa2", "MSAA 2\u00D7"], ["msaa4", "MSAA 4\u00D7"], ["msaa8", "MSAA 8\u00D7"]])
	_cycle("textures", "TEXTURE QUALITY", QUALITY3)
	_cycle("aniso", "ANISOTROPIC FILTERING", [[0, "OFF"], [2, "2\u00D7"], [4, "4\u00D7"], [8, "8\u00D7"], [16, "16\u00D7"]])
	_cycle("view_distance", "VIEW DISTANCE", [["near", "NEAR"], ["medium", "MEDIUM"], ["far", "FAR"], ["max", "MAXIMUM"]])
	_cycle("particles", "PARTICLES", QUALITY3)


func _build_filters() -> void:
	_section("FILM & TAPE")
	_cycle("film_grain", "FILM GRAIN", ON_OFF)
	_cycle("vhs", "VHS EFFECT", ON_OFF)
	_cycle("chromatic", "CHROMATIC ABERRATION", ON_OFF)
	_cycle("vignette", "VIGNETTE", ON_OFF)
	_cycle("motion_blur", "MOTION BLUR", ON_OFF)
	_slider("grade", "COLOUR GRADE STRENGTH", 0.0, 1.0, 0.05, _pct)


func _build_controls() -> void:
	_section("MOUSE")
	_slider("mouse_sens", "MOUSE SENSITIVITY", 0.0005, 0.006, 0.0001, func(v: float) -> String: return "%.1f" % (v * 1000.0))
	_slider("ads_mult", "AIM (ADS) SENSITIVITY", 0.3, 1.5, 0.05, func(v: float) -> String: return "\u00D7%.2f" % v)
	_cycle("invert_y", "INVERT Y AXIS", ON_OFF)
	_slider("fov", "FIELD OF VIEW", 70.0, 110.0, 1.0, func(v: float) -> String: return "%d\u00B0" % roundi(v))
	_section("BEHAVIOUR")
	_cycle("aim_mode", "AIM DOWN SIGHTS", HOLD_TOGGLE)
	_cycle("crouch_mode", "CROUCH", HOLD_TOGGLE)
	_cycle("sprint_mode", "SPRINT", HOLD_TOGGLE)
	_cycle("lean_mode", "LEAN (Q / E)", HOLD_TOGGLE)
	_section("KEYS")
	var kr: Array = _row("keys_link", "KEY BINDINGS")
	(kr[1] as HBoxContainer).add_child(S.label("REBIND  \u25B6", "hud_bold", 22, S.INK, 600, 3, false))
	(kr[0] as Button).pressed.connect(func() -> void: select_tab(TABS.find("KEYS")))
	_section("CONTROLLER")
	var pad: int = Store.pick_pad()
	_info("CONTROLLER", Input.get_joy_name(pad).to_upper() if pad >= 0 else ("NONE (WHEEL IGNORED)" if Input.get_connected_joypads().size() > 0 else "NONE CONNECTED"))
	_slider("pad_sens", "STICK SENSITIVITY", 1.0, 6.0, 0.1, func(v: float) -> String: return "%.1f" % v)
	_slider("pad_deadzone", "STICK DEAD ZONE", 0.05, 0.5, 0.01, _pct)


func _build_audio() -> void:
	_section("VOLUME")
	_slider("vol_master", "MASTER", 0.0, 1.0, 0.01, _pct)
	_slider("vol_music", "MUSIC", 0.0, 1.0, 0.01, _pct)
	_slider("vol_sfx", "EFFECTS", 0.0, 1.0, 0.01, _pct)
	_slider("vol_voice", "VOICE", 0.0, 1.0, 0.01, _pct)
	_slider("vol_ambience", "AMBIENCE", 0.0, 1.0, 0.01, _pct)
	_section("SUBTITLES")
	_cycle("subtitles", "SUBTITLES", ON_OFF)
	_cycle("subtitle_size", "SUBTITLE SIZE", [["small", "SMALL"], ["medium", "MEDIUM"], ["large", "LARGE"], ["huge", "HUGE"]])
	_cycle("speaker_names", "SPEAKER NAMES", ON_OFF)


func _build_gameplay() -> void:
	_section("GAME")
	_cycle("difficulty", "DIFFICULTY", [["easy", "EASY"], ["normal", "NORMAL"], ["hard", "HARD"]])
	_section("HUD")
	_cycle("crosshair", "CROSSHAIR", [["dynamic", "DYNAMIC"], ["static", "STATIC"], ["dot", "DOT"], ["circle", "CIRCLE"], ["off", "OFF"]])
	_cycle("hit_markers", "HIT MARKERS", ON_OFF)
	_cycle("minimap", "MINIMAP", ON_OFF)
	_slider("hud_scale", "HUD SCALE", 0.7, 1.3, 0.05, _pct)
	_cycle("colorblind", "COLOUR-BLIND MODE", _cb_opts())


func _build_access() -> void:
	_section("VISION")
	_cycle("colorblind", "COLOUR-BLIND MODE", _cb_opts())
	_cycle("crosshair_color", "CROSSHAIR COLOUR", [["ink", "PAPER WHITE"], ["green", "GREEN"], ["yellow", "YELLOW"], ["cyan", "CYAN"], ["magenta", "MAGENTA"]])
	_cycle("subtitles", "SUBTITLES", ON_OFF)
	_cycle("subtitle_size", "SUBTITLE SIZE", [["small", "SMALL"], ["medium", "MEDIUM"], ["large", "LARGE"], ["huge", "HUGE"]])
	_section("COMFORT")
	_slider("head_bob", "HEAD BOB", 0.0, 1.0, 0.05, _pct)
	_cycle("reduce_flash", "REDUCE FLASHING", ON_OFF)
	_cycle("motion_blur", "MOTION BLUR", ON_OFF)
	_section("INPUT")
	_cycle("aim_mode", "AIM DOWN SIGHTS", HOLD_TOGGLE)
	_cycle("crouch_mode", "CROUCH", HOLD_TOGGLE)
	_cycle("sprint_mode", "SPRINT", HOLD_TOGGLE)
	_cycle("lean_mode", "LEAN (Q / E)", HOLD_TOGGLE)


func _cb_opts() -> Array:
	return [["off", "OFF"], ["protanopia", "PROTANOPIA"], ["deuteranopia", "DEUTERANOPIA"], ["tritanopia", "TRITANOPIA"]]


func _pct(v: float) -> String:
	return "%d%%" % roundi(v * 100.0)


# ------------------------------------------------------------------ row builders
func _section(text: String) -> void:
	var h := HBoxContainer.new()
	h.custom_minimum_size = Vector2(0, 46)
	h.add_theme_constant_override("separation", 16)
	var l := S.label(text, "hud_bold", 18, S.NEON, 600, 5, false)
	l.size_flags_vertical = Control.SIZE_SHRINK_END
	h.add_child(l)
	var line := ColorRect.new()
	line.color = S.INK_FAINT
	line.custom_minimum_size = Vector2(0, 1)
	line.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	line.size_flags_vertical = Control.SIZE_SHRINK_END
	h.add_child(line)
	_list.add_child(h)


func _row(key: String, title: String) -> Array:
	_tab_keys.append(key)
	var b := Button.new()
	b.custom_minimum_size = Vector2(0, ROW_H)
	b.focus_mode = Control.FOCUS_ALL
	b.mouse_entered.connect(b.grab_focus)
	b.focus_entered.connect(_describe.bind(key, title))
	var h := HBoxContainer.new()
	h.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	h.offset_left = 26
	h.offset_right = -8
	h.mouse_filter = Control.MOUSE_FILTER_IGNORE
	h.add_theme_constant_override("separation", 12)
	b.add_child(h)
	var l := S.label(title, "hud_bold", 24, S.INK, 600, 3, false)
	l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	h.add_child(l)
	var val := HBoxContainer.new()
	val.custom_minimum_size = Vector2(VALUE_W, 0)
	val.mouse_filter = Control.MOUSE_FILTER_IGNORE
	val.add_theme_constant_override("separation", 10)
	h.add_child(val)
	_list.add_child(b)
	return [b, val, l]


func _cycle(key: String, title: String, opts: Array) -> void:
	var r: Array = _row(key, title)
	var b: Button = r[0]
	var val: HBoxContainer = r[1]
	var left := S.label("\u25C0", "hud_bold", 22, S.INK_DIM, 600, 0, false)
	var mid := S.label("", "hud_bold", 26, S.INK, 600, 4, false)
	var right := S.label("\u25B6", "hud_bold", 22, S.INK_DIM, 600, 0, false)
	mid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	mid.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	for x: Label in [left, mid, right]:
		x.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		x.mouse_filter = Control.MOUSE_FILTER_IGNORE
		val.add_child(x)
	var show_v := func() -> void:
		var i: int = _index(opts, _work.get(key))
		mid.text = str(opts[i][1]) if i >= 0 else "CUSTOM"
		var dim: Color = S.NEON if b.has_focus() else S.INK_DIM
		left.add_theme_color_override("font_color", dim)
		right.add_theme_color_override("font_color", dim)
		mid.add_theme_color_override("font_color", S.NEON if _differs(key) else S.INK)
	var step := func(d: int) -> void:
		var i: int = _index(opts, _work.get(key))
		var n: int = (0 if d > 0 else opts.size() - 1) if i < 0 else wrapi(i + d, 0, opts.size())
		_set_value(key, opts[n][0])
	b.focus_entered.connect(show_v)
	b.focus_exited.connect(show_v)
	b.gui_input.connect(func(e: InputEvent) -> void:
		if e is InputEventMouseButton and (e as InputEventMouseButton).pressed:
			var mb: InputEventMouseButton = e
			if mb.button_index == MOUSE_BUTTON_LEFT:
				var x: float = mb.position.x - (b.size.x - 8.0 - VALUE_W)
				step.call(-1 if (x >= 0.0 and x < VALUE_W * 0.5) else 1)
				b.accept_event()
			elif mb.button_index == MOUSE_BUTTON_RIGHT:
				step.call(-1)
				b.accept_event()
		elif e.is_action_pressed("ui_left", true):
			step.call(-1)
			b.accept_event()
		elif e.is_action_pressed("ui_right", true) or e.is_action_pressed("ui_accept"):
			step.call(1)
			b.accept_event())
	_refresh.append(show_v)
	show_v.call()


func _slider(key: String, title: String, lo: float, hi: float, st: float, fmt: Callable) -> void:
	var r: Array = _row(key, title)
	var b: Button = r[0]
	var val: HBoxContainer = r[1]
	var sl := HSlider.new()
	sl.min_value = lo
	sl.max_value = hi
	sl.step = st
	sl.focus_mode = Control.FOCUS_NONE
	sl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sl.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	sl.custom_minimum_size = Vector2(0, 30)
	val.add_child(sl)
	var num := S.label("", "hud_bold", 26, S.INK, 600, 2, false)
	num.custom_minimum_size = Vector2(92, 0)
	num.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	num.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	num.mouse_filter = Control.MOUSE_FILTER_IGNORE
	val.add_child(num)
	var busy: Array[bool] = [false]
	var show_v := func() -> void:
		busy[0] = true
		sl.value = float(_work.get(key, lo))
		busy[0] = false
		num.text = fmt.call(float(_work.get(key, lo)))
		num.add_theme_color_override("font_color", S.NEON if _differs(key) else S.INK)
	sl.value_changed.connect(func(v: float) -> void:
		if not busy[0]:
			_set_value(key, v))
	sl.mouse_entered.connect(b.grab_focus)
	b.gui_input.connect(func(e: InputEvent) -> void:
		var big: float = st * maxf(1.0, roundf((hi - lo) / st / 40.0))
		if e.is_action_pressed("ui_left", true):
			_set_value(key, clampf(snappedf(float(_work.get(key, lo)) - big, st), lo, hi))
			b.accept_event()
		elif e.is_action_pressed("ui_right", true):
			_set_value(key, clampf(snappedf(float(_work.get(key, lo)) + big, st), lo, hi))
			b.accept_event()
		elif e.is_action_pressed("ui_accept"):
			b.accept_event())
	_refresh.append(show_v)
	show_v.call()


func _info(title: String, value: String) -> void:
	var h := HBoxContainer.new()
	h.custom_minimum_size = Vector2(0, ROW_H)
	var l := S.label(title, "hud_bold", 24, S.INK_DIM, 600, 3, false)
	l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	var sp := Control.new()
	sp.custom_minimum_size = Vector2(26, 0)
	h.add_child(sp)
	h.add_child(l)
	var v := S.label(value, "hud_bold", 22, S.INK_DIM, 600, 3, false)
	v.custom_minimum_size = Vector2(VALUE_W, 0)
	v.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	v.clip_text = true
	h.add_child(v)
	_list.add_child(h)


func _build_keys() -> void:
	_tab_keys.append("bindings")
	var head := HBoxContainer.new()
	head.custom_minimum_size = Vector2(0, 40)
	var cols: Array = [["ACTION", 0.0], ["PRIMARY", 230.0], ["SECONDARY", 230.0], ["CONTROLLER", 200.0]]
	for c: Array in cols:
		var l := S.label(c[0], "hud_bold", 18, S.NEON, 600, 5, false)
		l.vertical_alignment = VERTICAL_ALIGNMENT_BOTTOM
		if float(c[1]) > 0.0:
			l.custom_minimum_size = Vector2(float(c[1]), 0)
			l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		else:
			l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			l.text = "   ACTION"
		head.add_child(l)
	_list.add_child(head)
	var conf: Dictionary = Store.conflicts(_work.get("bindings", {}))
	var bad: Dictionary = {}
	for code: String in conf:
		for a: String in conf[code]:
			bad[a] = true
	for pair: Array in Store.REBIND:
		var action: String = pair[0]
		var h := HBoxContainer.new()
		h.custom_minimum_size = Vector2(0, 44)
		h.add_theme_constant_override("separation", 0)
		var l := S.label("   " + str(pair[1]), "hud_bold", 22, S.NEON if bad.has(action) else S.INK, 600, 3, false)
		l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		h.add_child(l)
		for slot in 2:
			var sb := Button.new()
			sb.custom_minimum_size = Vector2(230, 44)
			sb.alignment = HORIZONTAL_ALIGNMENT_CENTER
			sb.add_theme_font_override("font", S.font("hud_bold", 600, 2))
			sb.add_theme_font_size_override("font_size", 22)
			var codes: Array = (_work["bindings"] as Dictionary).get(action, ["", ""])
			sb.text = Store.code_name(str(codes[slot]))
			if bad.has(action) and str(codes[slot]) != "" and conf.has(str(codes[slot])):
				sb.add_theme_color_override("font_color", S.NEON)
			sb.mouse_entered.connect(sb.grab_focus)
			sb.focus_entered.connect(_describe_key.bind(action, str(pair[1])))
			sb.pressed.connect(_start_capture.bind(action, slot, sb))
			h.add_child(sb)
		var pl := S.label(Store.pad_name(action), "hud", 20, S.INK_DIM, 500, 2, false)
		pl.custom_minimum_size = Vector2(200, 0)
		pl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		pl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		h.add_child(pl)
		_list.add_child(h)
	if not conf.is_empty():
		_flash_notice("\u26A0  %d KEY CONFLICT%s \u2014 SHOWN IN RED" % [conf.size(), "S" if conf.size() > 1 else ""])
	var foot := S.label("   ESC / START  \u2014  PAUSE (FIXED)      RIGHT STICK  \u2014  LOOK", "hud", 18, S.INK_FAINT, 500, 3, false)
	foot.custom_minimum_size = Vector2(0, 44)
	foot.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_list.add_child(foot)


func _index(opts: Array, v: Variant) -> int:
	for i in opts.size():
		if str(opts[i][0]) == str(v):
			return i
	return -1


func _differs(key: String) -> bool:
	return str(_work.get(key)) != str(_saved.get(key))


# ------------------------------------------------------------------ values
func _set_value(key: String, v: Variant) -> void:
	if Store.DEFAULTS.has(key) and Store.DEFAULTS[key] is float:
		v = float(v)
	elif Store.DEFAULTS.has(key) and Store.DEFAULTS[key] is int:
		v = int(v)
	_work[key] = v
	if key == "preset" and Store.PRESETS.has(str(v)):
		_work.merge(Store.PRESETS[str(v)], true)
	elif Store.PRESET_KEYS.has(key):
		_work["preset"] = Store.preset_matches(_work)
	_push_live()
	for f: Callable in _refresh:
		f.call()
	_update_status()


## Everything except the window keys goes live at once.
func _push_live() -> void:
	for k: String in _work:
		if Store.DISPLAY_KEYS.has(k):
			continue
		Game.settings[k] = (_work[k] as Dictionary).duplicate(true) if _work[k] is Dictionary else _work[k]
	Game.apply_settings()


func _dirty() -> bool:
	for k: String in _work:
		if var_to_str(_work[k]) != var_to_str(_saved.get(k)):
			return true
	return false


func _display_pending() -> bool:
	for k: String in Store.DISPLAY_KEYS:
		if str(_work.get(k)) != str(Game.settings.get(k)):
			return true
	return false


func _update_status() -> void:
	if _display_pending():
		_status.text = "\u25CF  DISPLAY CHANGES \u2014 PRESS APPLY"
	elif _dirty():
		_status.text = "\u25CF  UNSAVED CHANGES"
	else:
		_status.text = ""


func _flash_notice(t: String) -> void:
	_notice.text = t
	_notice_t = 4.0


func _describe(key: String, title: String) -> void:
	var d: Array = DESC.get(key, ["", ""])
	_desc_title.text = title
	_desc_body.text = str(d[0])
	_desc_cost.text = str(d[1])
	_desc_default.text = "DEFAULT  " + _value_text(key, Store.DEFAULTS.get(key))


func _describe_key(action: String, title: String) -> void:
	_desc_title.text = title
	_desc_body.text = "Click or press Enter, then press the new key or mouse button. Esc cancels, Delete clears the slot. A key that another action already uses is swapped over."
	_desc_cost.text = ""
	var d: Array = Store.default_bindings.get(action, ["", ""])
	_desc_default.text = "DEFAULT  " + Store.code_name(str(d[0])) + ("  /  " + Store.code_name(str(d[1])) if str(d[1]) != "" else "")


func _describe_footer(what: String) -> void:
	_desc_title.text = what
	_desc_cost.text = ""
	_desc_default.text = ""
	match what:
		"APPLY":
			_desc_body.text = "Saves all settings. Display mode and resolution change now and revert after 15 seconds unless you keep them."
		"RESET TO DEFAULTS":
			_desc_body.text = "Resets this tab, or every setting, to the defaults."
		_:
			_desc_body.text = "Leave the options. Unsaved changes ask first."


func _value_text(key: String, v: Variant) -> String:
	if v is bool:
		return "ON" if v else "OFF"
	if v is float:
		match key:
			"fov":
				return "%d\u00B0" % roundi(v)
			"mouse_sens":
				return "%.1f" % (float(v) * 1000.0)
			"pad_sens":
				return "%.1f" % v
			"ads_mult":
				return "\u00D7%.2f" % v
		return _pct(v)
	if key == "fps_cap" and int(v) == 0:
		return "UNLIMITED"
	return str(v).to_upper().replace("FSR1", "FSR 1.0").replace("FSR2", "FSR 2.2")


# ------------------------------------------------------------------ key capture
func _start_capture(action: String, slot: int, b: Button) -> void:
	_capture = {"action": action, "slot": slot, "button": b}
	b.text = "PRESS A KEY\u2026"
	b.add_theme_color_override("font_color", S.NEON)
	b.add_theme_color_override("font_focus_color", S.NEON)


func _finish_capture(code: String, clear: bool = false) -> void:
	var action: String = _capture["action"]
	var slot: int = _capture["slot"]
	_capture = {}
	if code != "" or clear:
		var b: Dictionary = (_work["bindings"] as Dictionary).duplicate(true)
		var loser: String = Store.bind(b, action, slot, code)
		_work["bindings"] = b
		if loser != "":
			_flash_notice("%s WAS ON %s \u2014 SWAPPED" % [Store.code_name(code), _action_label(loser)])
		_push_live()
	select_tab(_tab)
	_refocus_key.call_deferred(action, slot)


## Binds as if the player pressed `code` on (action, slot). Used by the tests and the screenshot run.
func debug_bind(action: String, slot: int, code: String) -> void:
	_capture = {"action": action, "slot": slot, "button": null}
	_finish_capture(code)


func _refocus_key(action: String, slot: int) -> void:
	var row: int = 0
	for i in Store.REBIND.size():
		if Store.REBIND[i][0] == action:
			row = i
	var h: Node = _list.get_child(row + 1)
	if h != null and h.get_child_count() > slot + 1:
		(h.get_child(slot + 1) as Control).grab_focus()


func _action_label(action: String) -> String:
	for pair: Array in Store.REBIND:
		if pair[0] == action:
			return str(pair[1])
	return action.to_upper()


# ------------------------------------------------------------------ footer actions
func _on_apply() -> void:
	var display_changed: bool = _display_pending()
	_push_live()
	if display_changed:
		for k: String in Store.DISPLAY_KEYS:
			Game.settings[k] = _work[k]
		store.call("apply_display", Game.settings)
		_open_modal("KEEP THESE DISPLAY SETTINGS?", "%s  \u2014  %s" % [_value_text("display_mode", _work["display_mode"]), str(_work["resolution"]).replace("x", " \u00D7 ")],
			[["KEEP", _keep_display], ["REVERT", _revert_display]], CONFIRM_S, _revert_display)
	else:
		_save()
		_flash_notice("SETTINGS SAVED")


func _keep_display() -> void:
	_close_modal()
	_save()
	_flash_notice("DISPLAY SETTINGS KEPT")


func _revert_display() -> void:
	_close_modal()
	for k: String in Store.DISPLAY_KEYS:
		Game.settings[k] = _saved[k]
		_work[k] = _saved[k]
	store.call("apply_display", Game.settings)
	_save()
	select_tab(_tab)
	_flash_notice("DISPLAY SETTINGS REVERTED")


func _save() -> void:
	Game.save_settings()
	_saved = Game.settings.duplicate(true)
	_work = Game.settings.duplicate(true)
	for f: Callable in _refresh:
		f.call()
	_update_status()


func _on_reset() -> void:
	_open_modal("RESET TO DEFAULTS?", "Reset the %s tab, or every setting? Display changes still need APPLY." % TABS[_tab],
		[[TABS[_tab], _reset_tab], ["ALL SETTINGS", _reset_all], ["CANCEL", _close_modal]], -1.0, Callable())


func _reset_tab() -> void:
	_close_modal()
	var d: Dictionary = Store.defaults()
	for k: String in _tab_keys:
		_work[k] = (d[k] as Dictionary).duplicate(true) if d[k] is Dictionary else d[k]
	if _tab_keys.has("preset") or _tab_keys.has("shadows"):
		_work["preset"] = Store.preset_matches(_work)
	_after_reset()


func _reset_all() -> void:
	_close_modal()
	_work = Store.defaults()
	_after_reset()


func _after_reset() -> void:
	_push_live()
	select_tab(_tab)
	_flash_notice("DEFAULTS RESTORED \u2014 APPLY TO SAVE")


func _on_back() -> void:
	if _dirty():
		_open_modal("DISCARD CHANGES?", "You have changes that are not saved.",
			[["SAVE & EXIT", _save_and_exit], ["DISCARD", _discard_and_exit], ["KEEP EDITING", _close_modal]], -1.0, Callable())
	else:
		_close()


func _save_and_exit() -> void:
	_close_modal()
	if _display_pending():
		_on_apply()       # the keep/revert prompt runs first; BACK again leaves
		return
	_save()
	_close()


func _discard_and_exit() -> void:
	_close_modal()
	_discard()
	_close()


func _discard() -> void:
	Game.settings.clear()
	Game.settings.merge(_saved.duplicate(true))
	Game.apply_settings()
	_work = _saved.duplicate(true)


## Pause closed underneath us: drop unsaved edits and go.
func close_now() -> void:
	if _modal != null:
		_close_modal()
	if _dirty():
		_discard()
	_close()


func _close() -> void:
	closed.emit()
	queue_free()


# ------------------------------------------------------------------ modal
func _open_modal(title: String, body: String, buttons: Array, timeout: float, on_timeout: Callable) -> void:
	_close_modal()
	_modal = Control.new()
	_modal.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_modal.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(_modal)
	var dim := ColorRect.new()
	dim.color = Color(0, 0, 0, 0.72)
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	_modal.add_child(dim)
	var panel := PanelContainer.new()
	panel.set_anchors_preset(Control.PRESET_CENTER)
	panel.custom_minimum_size = Vector2(880, 0)
	panel.position = Vector2(-440, -170)
	_modal.add_child(panel)
	var m := MarginContainer.new()
	for side: String in ["left", "right", "top", "bottom"]:
		m.add_theme_constant_override("margin_" + side, 44)
	panel.add_child(m)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 18)
	m.add_child(v)
	var bar := ColorRect.new()
	bar.color = S.NEON
	bar.custom_minimum_size = Vector2(64, 4)
	bar.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	v.add_child(bar)
	v.add_child(S.label(title, "display", 46, S.INK, 700, 4))
	var bl := S.label(body, "type", 24, S.INK, 400, 0)
	bl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	v.add_child(bl)
	_modal_count = S.label("", "hud_bold", 26, S.NEON, 600, 4)
	_modal_count.visible = timeout > 0.0
	v.add_child(_modal_count)
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 30)
	v.add_child(h)
	_modal_buttons.clear()
	for pair: Array in buttons:
		var b := Button.new()
		b.text = pair[0]
		b.custom_minimum_size = Vector2(0, 56)
		b.add_theme_font_size_override("font_size", 30)
		b.pressed.connect(pair[1])
		b.mouse_entered.connect(b.grab_focus)
		h.add_child(b)
		_modal_buttons.append(b)
	_modal_t = timeout
	_modal_timeout = on_timeout
	_tick_modal(0.0)
	_modal_buttons[0].grab_focus.call_deferred()


func _close_modal() -> void:
	if _modal != null:
		_modal.queue_free()
	_modal = null
	_modal_buttons.clear()
	_modal_t = -1.0


## Advances the keep/revert countdown. Public for the tests (they skip time with it).
func _tick_modal(dt: float) -> void:
	if _modal == null or _modal_t < 0.0:
		return
	_modal_t -= dt
	if _modal_t <= 0.0:
		var f: Callable = _modal_timeout
		_modal_t = -1.0
		if f.is_valid():
			f.call()
		return
	_modal_count.text = "REVERTING IN %d" % ceili(_modal_t)


# ------------------------------------------------------------------ input
func _input(event: InputEvent) -> void:
	if not is_visible_in_tree():
		return
	if not _capture.is_empty():
		if event is InputEventKey and (event as InputEventKey).pressed and not (event as InputEventKey).echo:
			var k: InputEventKey = event
			if k.keycode == KEY_ESCAPE:
				_capture = {}
				select_tab(_tab)
			elif k.keycode == KEY_DELETE:
				_finish_capture("", true)
			else:
				_finish_capture(Store.encode(k))
			get_viewport().set_input_as_handled()
		elif event is InputEventMouseButton and (event as InputEventMouseButton).pressed:
			_finish_capture(Store.encode(event))
			get_viewport().set_input_as_handled()
		return
	var back: bool = event.is_action_pressed("ui_cancel") or event.is_action_pressed("pause") \
			or (event is InputEventJoypadButton and (event as InputEventJoypadButton).pressed and (event as InputEventJoypadButton).button_index == JOY_BUTTON_B)
	if back:
		get_viewport().set_input_as_handled()
		if _modal != null:
			if not _modal_buttons.is_empty():
				_modal_buttons[_modal_buttons.size() - 1].pressed.emit()
		else:
			_on_back()
		return
	if _modal != null:
		return
	var prev: bool = (event is InputEventKey and (event as InputEventKey).pressed and (event as InputEventKey).physical_keycode == KEY_Q) \
			or (event is InputEventJoypadButton and (event as InputEventJoypadButton).pressed and (event as InputEventJoypadButton).button_index == JOY_BUTTON_LEFT_SHOULDER)
	var next: bool = (event is InputEventKey and (event as InputEventKey).pressed and (event as InputEventKey).physical_keycode == KEY_E) \
			or (event is InputEventJoypadButton and (event as InputEventJoypadButton).pressed and (event as InputEventJoypadButton).button_index == JOY_BUTTON_RIGHT_SHOULDER)
	if prev or next:
		select_tab(_tab + (1 if next else -1))
		get_viewport().set_input_as_handled()


func _process(delta: float) -> void:
	_clock += delta
	_osd.visible = fmod(_clock, 1.6) < 1.1
	if _notice_t > 0.0:
		_notice_t -= delta
		_notice.modulate.a = clampf(_notice_t, 0.0, 1.0)
	_tick_modal(delta)
