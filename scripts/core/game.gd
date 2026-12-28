extends Node
## Autoload `Game`: global signals, command-line args, settings, run stats and pooled one-shot audio.

signal shot_fired(shooter: Node, pos: Vector3, loud: bool)
signal bullet_impact(pos: Vector3, surface: String, shooter: Node)
signal actor_died(actor: Node, team: String)
signal player_damaged(amount: float, from_pos: Vector3)
signal objective_changed(text: String)
signal subtitle(speaker: String, text: String, duration: float)
signal level_finished(success: bool)
## Extra (core): fired by the player's weapon when a bullet hits a damageable. HUD hit marker.
signal hit_confirmed(killed: bool, headshot: bool)
## Extra (core): every log_event() also emits this (HUD toasts, tests).
signal event_logged(kind: String, data: Dictionary)
## Extra (settings): emitted after Game.settings was applied (menu change, load, window resize). HUD/PostFx re-read.
signal settings_changed
## v2 contract (ARCHITECTURE.md "v2"). Stubs: declared here so every wave-1 agent compiles against them.
signal cutscene_started(id: String)        # story: cutscene_player.gd, when the first shot starts
signal cutscene_ended(id: String)          # story: after the last shot / skip, before blend_to_player()
signal choice_made(choice_id: String, option: String)   # story: choice_menu.gd, e.g. ("m1_safehouse", "morelli")
signal section_loaded(name: String)        # level: Level.load_section() after build + nav bake + player placed
signal slow_mo_changed(scale: float)       # core: Game.slow_mo(); 1.0 when it ends
## v2 wave B (core): checkpoints, hints, respawn.
signal player_respawned(checkpoint_id: String)   # after a death: player is back at the last checkpoint; story resets its wave
signal checkpoint_reached(id: String)
signal hint_shown(id: String, text: String)       # HUD shows the one-time prompt

const SettingsStore := preload("res://scripts/settings/settings_store.gd")
const SaveGameScript := preload("res://scripts/core/save_game.gd")
const OBJECTIVE_SND := "res://assets/thirdparty/audio/ui_confirm.ogg"
const AI_ENV_PATH := "res://scripts/ai/ai_env.gd"
const BRAIN_PATH := "res://scripts/ai/brain.gd"   # AI owns the attack tokens (Brain.set_combat_caps)

const SFX_POOL := 48   # Tommy 11.7 shots/s + impacts + steps + AI shots recycled 24 players in < 1 s
const VOICE_POOL := 4

var test_mode: bool = false
var args: Dictionary = {}
var player: Node3D = null
var stats: Dictionary = {}
## Every option of the settings menu (keys + defaults: scripts/settings/settings_store.gd DEFAULTS),
## loaded from user://settings.cfg at boot (test runs use the defaults; --settings=<path> picks another file).
var settings: Dictionary = {"mouse_sens": 0.0022, "fov": 80.0, "volume_db": 0.0}
var settings_store: Node = null
var finished: bool = false
## v2: live save dictionary (format in ARCHITECTURE.md "v2"); SaveGame (core, wave 1) loads/writes it.
var save: Dictionary = {}
var _slow_scale: float = 1.0
var _slow_id: int = 0
## Current objective (Game.objective). objective_pos: Vector3 or null (HUD waypoint + minimap diamond read it).
var objective_text: String = ""
var objective_pos: Variant = null
var _objective_node: Node3D = null
## Checkpoint reached in this run ({} = none yet: a death then ends the level as before).
var last_checkpoint: Dictionary = {}
## Max enemies allowed to shoot at the player at once (AI attack tokens). Game.set_combat_caps sets it.
var combat_caps: int = 2
var _respawning: bool = false
var _fade_rect: ColorRect = null
var _ui_snd: AudioStreamPlayer = null

var _sfx: Array[AudioStreamPlayer3D] = []
var _sfx_i: int = 0
var _voice: Array[AudioStreamPlayer3D] = []
var _voice_i: int = 0


func _enter_tree() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_parse_args()
	test_mode = args.has("test") or args.has("shots") or args.has("selftest") or args.has("settingsshots")
	_setup_input_map()
	_load_settings()
	reset_run()
	SaveGameScript.load()


func _ready() -> void:
	SettingsStore.ensure_buses()
	for i in SFX_POOL:
		var p := AudioStreamPlayer3D.new()
		p.unit_size = 6.0
		p.max_distance = 90.0
		p.attenuation_filter_cutoff_hz = 9000.0
		p.max_polyphony = 1
		p.bus = &"SFX"
		add_child(p)
		_sfx.append(p)
	for i in VOICE_POOL:
		var v := AudioStreamPlayer3D.new()
		v.unit_size = 10.0
		v.max_distance = 60.0
		v.bus = &"Voice"
		add_child(v)
		_voice.append(v)
	_preload_sfx()
	if test_mode:
		AudioServer.set_bus_mute(0, true)
	actor_died.connect(_on_actor_died)
	level_finished.connect(_on_level_finished)
	settings_store = SettingsStore.new()
	settings_store.name = "SettingsStore"
	add_child(settings_store)
	settings_store.call("apply", settings, true)


## Defaults (+ the default key map), then user://settings.cfg unless this is a test run.
func _load_settings() -> void:
	SettingsStore.capture_default_bindings()
	var d: Dictionary = SettingsStore.defaults()
	settings.clear()
	settings.merge(d)
	var path: String = str(args.get("settings", SettingsStore.PATH if not test_mode else ""))
	if path != "" and path != "1":
		SettingsStore.load_file(settings, path)


## Writes Game.settings to user://settings.cfg (never in test runs unless --settings=<path> was given).
func save_settings() -> void:
	var path: String = str(args.get("settings", SettingsStore.PATH if not test_mode else ""))
	if path != "" and path != "1":
		SettingsStore.save_file(settings, path)


## Re-applies Game.settings (only what changed) and emits settings_changed.
func apply_settings(force: bool = false) -> void:
	if settings_store != null:
		settings_store.call("apply", settings, force)


func _parse_args() -> void:
	args.clear()
	for a in OS.get_cmdline_user_args():
		var kv: PackedStringArray = a.trim_prefix("--").split("=", true, 1)
		args[kv[0]] = kv[1] if kv.size() > 1 else "1"


## Called by main.gd at boot (also after a restart reloads the scene).
func reset_run() -> void:
	finished = false
	last_checkpoint = {}
	objective_text = ""
	objective_pos = null
	_objective_node = null
	_respawning = false
	stats = {
		"start_ms": Time.get_ticks_msec(),
		"end_ms": 0,
		"kills": 0,
		"headshots": 0,
		"wallbang_kills": 0,
		"shots": 0,
		"hits": 0,
		"damage_taken": 0.0,
		"events": [],
	}


func elapsed_s() -> float:
	var end_ms: int = int(stats.get("end_ms", 0))
	if end_ms <= 0:
		end_ms = Time.get_ticks_msec()
	return float(end_ms - int(stats.get("start_ms", 0))) / 1000.0


func log_event(kind: String, data: Dictionary = {}) -> void:
	var e: Dictionary = data.duplicate()
	e["kind"] = kind
	e["t"] = elapsed_s()
	(stats["events"] as Array).append(e)
	if args.has("verbose"):
		print("[event] ", e)
	event_logged.emit(kind, data)


func play_sfx(name: String, pos: Vector3, volume_db: float = 0.0) -> void:
	if _sfx.is_empty():
		return
	var s: AudioStream = Assets.sound(name)
	if s == null:
		return
	var p: AudioStreamPlayer3D = _sfx[_sfx_i]
	_sfx_i = (_sfx_i + 1) % _sfx.size()
	p.stream = s
	p.volume_db = volume_db + float(settings.get("volume_db", 0.0))
	p.pitch_scale = randf_range(0.95, 1.05)
	p.global_position = pos
	p.play()


## Load every sfx_* sound once at boot, so the first shot/impact of a kind does not hitch mid-firefight.
func _preload_sfx() -> void:
	var snd: Variant = Assets.manifest().get("sounds", {})
	if not (snd is Dictionary):
		return
	for id in (snd as Dictionary).keys():
		if str(id).begins_with("sfx_"):
			Assets.sound(str(id))


func play_voice(id: String, pos: Vector3) -> void:
	if _voice.is_empty():
		return
	var s: AudioStream = Assets.sound(id)
	if s == null and ResourceLoader.exists("res://assets/audio/voice_v2/vo/%s.ogg" % id):   # story v2 lines (vo_nicky_im_good)
		s = load("res://assets/audio/voice_v2/vo/%s.ogg" % id)
	if s == null:
		return
	var p: AudioStreamPlayer3D = _voice[_voice_i]
	_voice_i = (_voice_i + 1) % _voice.size()
	p.stream = s
	p.volume_db = float(settings.get("volume_db", 0.0))
	p.global_position = pos
	p.play()


## A blast at `pos` (grenade, car, gas): only a very close one (< 4 m) gives a short, quiet ear ring (1.3 s, -30 dB
## at worst) with a brief muffle. No other code path plays a ringing tone (playtest: the constant ringing is gone).
func near_blast(pos: Vector3, power: float = 1.0) -> void:
	if player == null or not is_instance_valid(player):
		return
	var d: float = player.global_position.distance_to(pos)
	if d > 4.0 * power:
		return
	var k: float = clampf(1.0 - d / (4.0 * power), 0.0, 1.0)
	log_event("ear_ring", {"dist": snappedf(d, 0.1)})
	if _ring == null:
		_ring = AudioStreamPlayer.new()
		_ring.bus = &"SFX"
		_ring.stream = _ring_stream()
		add_child(_ring)
	_ring.volume_db = lerpf(-40.0, -30.0, k)
	_ring.play()
	_muffle(lerpf(4000.0, 900.0, k), 0.9)


var _ring: AudioStreamPlayer = null


## 1.3 s sine at 3.6 kHz with a fast exponential fade, built once in memory.
func _ring_stream() -> AudioStreamWAV:
	var rate: int = 22050
	var n: int = int(rate * 1.3)
	var data := PackedByteArray()
	data.resize(n * 2)
	for i: int in n:
		var t: float = float(i) / float(rate)
		var v: float = sin(TAU * 3600.0 * t) * exp(-t * 3.2) * minf(1.0, t * 40.0) * 0.5
		data.encode_s16(i * 2, int(v * 32767.0))
	var w := AudioStreamWAV.new()
	w.format = AudioStreamWAV.FORMAT_16_BITS
	w.mix_rate = rate
	w.stereo = false
	w.data = data
	return w


## Low-pass on the Master bus at `hz`, eased back open over `dur` real seconds.
var _muffle_fx: AudioEffectLowPassFilter = null
var _muffle_id: int = 0


func _ensure_muffle() -> void:
	if _muffle_fx == null:
		_muffle_fx = AudioEffectLowPassFilter.new()
		_muffle_fx.cutoff_hz = 20000.0
		AudioServer.add_bus_effect(0, _muffle_fx)


func _muffle(hz: float, dur: float) -> void:
	_ensure_muffle()
	_muffle_id += 1
	var my: int = _muffle_id
	var steps: int = 12
	for i: int in steps + 1:
		if my != _muffle_id:
			return
		_muffle_fx.cutoff_hz = lerpf(hz, 20000.0, pow(float(i) / float(steps), 2.0))
		await get_tree().create_timer(dur / float(steps), true, false, true).timeout


# ---------------------------------------------------------------- v2 wave B API (core)

## New objective: HUD line (top left, typed in), waypoint diamond on the HUD + minimap at world_pos (Vector3, a Node3D
## that is followed, or null), a short "new objective" sound. Tab shows it big. Same text again = no repeat.
func objective(text: String, world_pos: Variant = null) -> void:
	_objective_node = world_pos if world_pos is Node3D else null
	objective_pos = world_pos if world_pos is Vector3 else (_objective_node.global_position if _objective_node != null else null)
	if text == objective_text:
		return
	objective_text = text
	objective_changed.emit(text)
	log_event("objective", {"text": text, "pos": objective_pos})
	_play_ui(OBJECTIVE_SND, -9.0)


## Moves the waypoint without changing the text (null hides it).
func set_objective_pos(world_pos: Variant) -> void:
	_objective_node = world_pos if world_pos is Node3D else null
	objective_pos = world_pos if world_pos is Vector3 else (_objective_node.global_position if _objective_node != null else null)


## One-time tutorial prompt: shown once per save ("hints" in Game.save). "[C] Crouch behind cover" shows C as the key.
func hint(id: String, text: String) -> void:
	var shown: Array = save.get("hints", [])
	if shown.has(id):
		return
	shown.append(id)
	save["hints"] = shown
	hint_shown.emit(id, text)
	log_event("hint", {"id": id, "text": text})


## Autosave + respawn point. On death the player comes back here with the health and ammo they had now.
func checkpoint(id: String, xform: Transform3D) -> void:
	SaveGameScript.checkpoint(id, xform)
	last_checkpoint = (save.get("cp", {}) as Dictionary).duplicate(true)
	checkpoint_reached.emit(id)
	log_event("checkpoint", {"id": id})


func has_checkpoint() -> bool:
	return not last_checkpoint.is_empty()


## Forwarder (AI owns the attack-token logic): only `max_shooters` enemies fire at the player at once.
func set_combat_caps(max_shooters: int) -> void:
	combat_caps = maxi(1, max_shooters)
	log_event("combat_caps", {"max": combat_caps})
	(load(BRAIN_PATH) as GDScript).set_combat_caps(combat_caps)


## Player died with a checkpoint: short fade to black, respawn there, Game.player_respawned (story resets the wave).
func respawn_at_checkpoint() -> void:
	if _respawning or last_checkpoint.is_empty():
		return
	_respawning = true
	var p: Node = player
	var real: bool = not test_mode
	await get_tree().create_timer(1.1 if real else 0.2, true, false, true).timeout
	await _fade(1.0, 0.45 if real else 0.05)
	if p != null and is_instance_valid(p) and bool(p.get("is_dead")):
		var cp: Dictionary = last_checkpoint
		var hp: float = float(cp.get("health", -1.0))
		p.call("respawn", SaveGameScript.array_to_xform(cp.get("xform", [])), hp, cp.get("weapon", {}))
		finished = false
		stats["end_ms"] = 0
		var m1: Dictionary = save.get("m1", {})
		m1["deaths"] = int(m1.get("deaths", 0)) + 1
		save["m1"] = m1
		player_respawned.emit(str(cp.get("id", "")))
		log_event("respawn", {"checkpoint": str(cp.get("id", ""))})
	await get_tree().create_timer(0.25 if real else 0.02, true, false, true).timeout
	await _fade(0.0, 0.6 if real else 0.05)
	_respawning = false


func _fade(to: float, dur: float) -> void:
	if _fade_rect == null:
		var cl := CanvasLayer.new()
		cl.layer = 85
		add_child(cl)
		_fade_rect = ColorRect.new()
		_fade_rect.color = Color(0, 0, 0, 0)
		_fade_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_fade_rect.set_anchors_preset(Control.PRESET_FULL_RECT)
		cl.add_child(_fade_rect)
	var tw := _fade_rect.create_tween()
	tw.set_ignore_time_scale(true)
	tw.tween_property(_fade_rect, "color:a", to, maxf(dur, 0.01))
	await tw.finished


func _play_ui(path: String, db: float) -> void:
	if not ResourceLoader.exists(path):
		return
	if _ui_snd == null:
		_ui_snd = AudioStreamPlayer.new()
		_ui_snd.bus = &"SFX"
		add_child(_ui_snd)
	_ui_snd.stream = load(path)
	_ui_snd.volume_db = db
	_ui_snd.play()


func _process(_delta: float) -> void:
	if _objective_node != null:
		if is_instance_valid(_objective_node) and _objective_node.is_inside_tree():
			objective_pos = _objective_node.global_position
		else:
			_objective_node = null


func _on_actor_died(actor: Node, team: String) -> void:
	log_event("actor_died", {"name": str(actor.name), "team": team})


func _on_level_finished(success: bool) -> void:
	if finished:
		return
	finished = true
	stats["end_ms"] = Time.get_ticks_msec()
	log_event("level_finished", {"success": success})


## v2 S4 (stub, core agent extends it: audio pitch/low-pass, post pulse, fire rate). Never nests: the strongest
## (lowest) scale wins while it runs. dur and ease_out are real seconds (not scaled by the slow-mo itself).
func slow_mo(scale: float, dur: float, ease_out: float = 0.3) -> void:
	scale = clampf(scale, 0.05, 1.0)
	if _slow_scale < 1.0 and scale > _slow_scale:
		return
	_slow_id += 1
	var my_id: int = _slow_id
	_slow_scale = scale
	Engine.time_scale = scale
	_slow_audio(scale)
	slow_mo_changed.emit(scale)
	log_event("slow_mo", {"scale": scale, "dur": dur})
	await get_tree().create_timer(dur, true, false, true).timeout
	if my_id != _slow_id:
		return
	var steps: int = maxi(1, int(ease_out / 0.05))
	for i: int in steps:
		if my_id != _slow_id:
			return
		Engine.time_scale = lerpf(scale, 1.0, float(i + 1) / float(steps))
		_slow_audio(Engine.time_scale)
		await get_tree().create_timer(ease_out / float(steps), true, false, true).timeout
	if my_id != _slow_id:
		return
	_slow_scale = 1.0
	Engine.time_scale = 1.0
	_slow_audio(1.0)
	slow_mo_changed.emit(1.0)


## Slow-mo sound: everything pitches down (not as far as time: 0.25x time = 0.55x pitch) and goes muffled.
## Mouse look is in pixels, never in delta, so aiming speed is not slowed.
func _slow_audio(scale: float) -> void:
	AudioServer.playback_speed_scale = lerpf(0.4, 1.0, scale) if scale < 0.999 else 1.0
	_ensure_muffle()
	_muffle_fx.cutoff_hz = lerpf(1800.0, 20000.0, scale * scale) if scale < 0.999 else 20000.0


func _setup_input_map() -> void:
	_key("move_forward", [KEY_W, KEY_UP])
	_key("move_back", [KEY_S, KEY_DOWN])
	_key("move_left", [KEY_A, KEY_LEFT])
	_key("move_right", [KEY_D, KEY_RIGHT])
	_key("sprint", [KEY_SHIFT])
	_key("crouch", [KEY_CTRL])
	_key("crouch_toggle", [KEY_C])
	_key("lean_left", [KEY_Q])
	_key("lean_right", [KEY_E])
	_key("reload", [KEY_R])
	_key("weapon_1", [KEY_1])
	_key("weapon_2", [KEY_2])
	_key("use", [KEY_F])
	_key("jump", [KEY_SPACE])
	# v2: T flashlight; F held = interact_hold (same key as use: tap = use, hold = interact_hold);
	# Space in a car = swap_seat (same key as jump; the player only reads it while mounted).
	_key("flashlight", [KEY_T])
	_key("interact_hold", [KEY_F])
	_key("swap_seat", [KEY_SPACE])
	_key("pause", [KEY_ESCAPE])
	_key("show_objective", [KEY_TAB])
	_mouse("fire", MOUSE_BUTTON_LEFT)
	_mouse("aim", MOUSE_BUTTON_RIGHT)
	_mouse("weapon_next", MOUSE_BUTTON_WHEEL_UP)
	_mouse("weapon_prev", MOUSE_BUTTON_WHEEL_DOWN)


func _key(action: String, keys: Array) -> void:
	if not InputMap.has_action(action):
		InputMap.add_action(action)
	for k in keys:
		var e := InputEventKey.new()
		e.physical_keycode = k
		InputMap.action_add_event(action, e)


func _mouse(action: String, button: MouseButton) -> void:
	if not InputMap.has_action(action):
		InputMap.add_action(action)
	var e := InputEventMouseButton.new()
	e.button_index = button
	InputMap.action_add_event(action, e)
