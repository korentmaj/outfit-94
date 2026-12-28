extends Node
## Swarm integration: audio-design pack (outfit-94-swarm/audio-design, 139 ogg in res://swarm/audio/).
## 1. Static `stream(id)`: Assets.sound() falls back to it when the MANIFEST has no entry. Game sfx ids map
##    to the pack files; variation sets become an AudioStreamRandomizer.
## 2. As a node (added by main.gd): bullet impacts per `surface` on bus "SFX_Impact" (+3 dB), ricochets,
##    near-miss cracks/whiz near the player, and zone ambience beds with a 1.5 s crossfade.

const DIR := "res://swarm/audio/"
const IMPACT_BUS := "SFX_Impact"
const IMPACT_BUS_DB := -1.0
## playtest (playtest): "constant ringing". These variations carry a long pure tone (2-9 kHz, 0.5-0.9 s; measured with an
## FFT: peak/median > 250 in every frame), so a firefight against brick/concrete turned into a steady whine.
## They are left out of their sets; the impact bus also gets a gentle low-pass (5.5 kHz).
const TONAL_SKIP: Array[String] = ["sfx_impact_concrete_01", "sfx_impact_concrete_03", "sfx_casing_tile_01",
	"sfx_casing_tile_02", "sfx_casing_tile_03"]
const IMPACT_LOWPASS_HZ := 5500.0
const RICOCHET_CHANCE := 0.07

## game id -> [pack base name, variation count (0 = single file)]
const ALIAS := {
	"sfx_tommy_shot": ["sfx_tommy_auto", 4], "sfx_m1911_shot": ["sfx_m1911_shot", 3],
	"sfx_ak_shot": ["sfx_ak_shot", 4], "sfx_shotgun_shot": ["sfx_shotgun_shot", 3],
	"sfx_reload_tommy": ["sfx_tommy_reload_drum_in", 0], "sfx_reload_tommy_empty": ["sfx_tommy_reload_drum_in", 0],
	"sfx_reload_m1911": ["sfx_m1911_mag_in", 0], "sfx_reload_m1911_empty": ["sfx_m1911_slide", 0],
	"sfx_reload_ak": ["sfx_ak_reload", 0], "sfx_reload_shotgun": ["sfx_shotgun_shell_in", 0],
	"sfx_reload_magout": ["sfx_m1911_mag_out", 0], "sfx_reload_magin": ["sfx_m1911_mag_in", 0],
	"sfx_reload_bolt": ["sfx_tommy_reload_bolt", 0], "sfx_dry_fire": ["sfx_m1911_dryfire", 0],
	"sfx_shell_drop": ["sfx_casing_wood", 3], "sfx_player_hit": ["sfx_impact_flesh", 3],
	"sfx_land": ["sfx_step_concrete_crouch", 4], "sfx_step": ["sfx_step_concrete", 5],
	"sfx_step_wood": ["sfx_step_wood", 5], "sfx_step_drywall": ["sfx_step_wood", 5], "sfx_step_fabric": ["sfx_step_wood", 5],
	"sfx_step_concrete": ["sfx_step_concrete", 5], "sfx_step_brick": ["sfx_step_concrete", 5],
	"sfx_step_tile": ["sfx_step_tile", 5], "sfx_step_snow": ["sfx_step_snow", 6],
	"sfx_step_metal_thin": ["sfx_step_tile", 5], "sfx_step_metal_thick": ["sfx_step_tile", 5],
	"sfx_body_fall": ["sfx_body_fall", 3], "sfx_glass_break": ["sfx_glass_break", 3], "sfx_door_bang": ["sfx_door_bang", 3],
	"sfx_car_door": ["sfx_car_door_slam", 2], "sfx_car_start": ["sfx_car_start", 0], "sfx_car_idle": ["sfx_car_idle_loop", 0],
}
## ARCHITECTURE surface -> impact set (README of the pack)
const IMPACT := {"wood": "wood", "drywall": "wood", "glass": "glass", "fabric": "fabric", "flesh": "flesh", "snow": "snow",
	"car_body": "car_body", "metal_thin": "car_body", "concrete": "concrete", "brick": "concrete",
	"metal_thick": "metal", "engine": "metal"}

## voice-music pack: game callout ids (brain.gd CALLOUTS) -> pack event ids (3 speakers each, _1.._3)
const VOICE := {
	"vo_bratva_flank": "vo_bratva_flank", "vo_bratva_reload": "vo_bratva_reload", "vo_bratva_hit": "vo_bratva_man_down",
	"vo_bratva_find_him": "vo_bratva_spotted", "vo_bratva_cover_me": "vo_bratva_cover_me", "vo_bratva_kitchen": "vo_bratva_position_2",
	"vo_crew_get_down": "vo_crew_get_down", "vo_crew_reload": "vo_crew_reload", "vo_crew_down": "vo_crew_frankie_down",
	"vo_crew_kitchen": "vo_crew_back_door", "vo_crew_car": "vo_crew_car_out_back",
}
const VOICE_DIR := "res://swarm/voice/"
const MUSIC_DIR := "res://swarm/music/"
const MUSIC_BUS := "Music"
const MUSIC_BUS_DB := -10.0
## loop offsets from the voice-music README (intro plays once, then the body loops)
const LOOP_OFFSET := {"mus_menu_theme": 26.667, "mus_combat_loop": 16.0}

static var _cache: Dictionary = {}

var _imp: Array[AudioStreamPlayer3D] = []
var _imp_i: int = 0
var _imp_t: float = 0.0
var _amb: Array[AudioStreamPlayer] = []
var _amb_cur: int = 0
var _amb_zone: String = ""
var _amb_t: float = 0.0


static func stream(id: String) -> AudioStream:
	if _cache.has(id):
		return _cache[id]
	var s: AudioStream = null
	if ALIAS.has(id):
		s = _make_set(str(ALIAS[id][0]), int(ALIAS[id][1]))
	elif id.begins_with("vo_"):
		s = _voice(str(VOICE.get(id, id)))
	elif ResourceLoader.exists(DIR + id + ".ogg"):
		s = load(DIR + id + ".ogg") as AudioStream
	elif ResourceLoader.exists(DIR + id + "_01.ogg"):
		s = _make_set(id, 6)
	_cache[id] = s
	return s


## vo_* id: a single file (vo_bratva_position_2, vo_boss_end_1) or the 3 variations of an event
static func _voice(id: String) -> AudioStream:
	for sub: String in ["bratva", "crew", "boss"]:
		var one: String = VOICE_DIR + sub + "/" + id + ".ogg"
		if ResourceLoader.exists(one):
			return load(one) as AudioStream
		if ResourceLoader.exists(VOICE_DIR + sub + "/" + id + "_1.ogg"):
			var r := AudioStreamRandomizer.new()
			r.playback_mode = AudioStreamRandomizer.PLAYBACK_RANDOM_NO_REPEATS
			for i: int in 3:
				var p: String = VOICE_DIR + sub + "/%s_%d.ogg" % [id, i + 1]
				if ResourceLoader.exists(p):
					r.add_stream(-1, load(p) as AudioStream)
			return r
	return null


## Music stream with the README loop offset. Used by main.gd (title) and the node below.
static func music(id: String) -> AudioStream:
	var s: AudioStreamOggVorbis = load(MUSIC_DIR + id + ".ogg") as AudioStreamOggVorbis if ResourceLoader.exists(MUSIC_DIR + id + ".ogg") else null
	if s and LOOP_OFFSET.has(id):
		s.loop = true
		s.loop_offset = float(LOOP_OFFSET[id])
	return s


static func music_player(parent: Node, id: String) -> AudioStreamPlayer:
	if AudioServer.get_bus_index(MUSIC_BUS) < 0:
		AudioServer.add_bus()
		var i: int = AudioServer.bus_count - 1
		AudioServer.set_bus_name(i, MUSIC_BUS)
		AudioServer.set_bus_send(i, "Master")
		AudioServer.set_bus_volume_db(i, MUSIC_BUS_DB)
	var p := AudioStreamPlayer.new()
	p.bus = MUSIC_BUS
	p.process_mode = Node.PROCESS_MODE_ALWAYS
	p.stream = music(id)
	parent.add_child(p)
	if p.stream:
		p.play()
	return p


static func _make_set(base: String, n: int) -> AudioStream:
	if n == 0:
		return load(DIR + base + ".ogg") as AudioStream if ResourceLoader.exists(DIR + base + ".ogg") else null
	var r := AudioStreamRandomizer.new()
	r.random_pitch = 1.06
	r.random_volume_offset_db = 1.5
	for i: int in n:
		if TONAL_SKIP.has("%s_%02d" % [base, i + 1]):
			continue
		var p: String = DIR + "%s_%02d.ogg" % [base, i + 1]
		if ResourceLoader.exists(p):
			r.add_stream(-1, load(p) as AudioStream)
	return r if r.streams_count > 0 else null


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_PAUSABLE
	if AudioServer.get_bus_index(IMPACT_BUS) < 0:
		AudioServer.add_bus()
		var i: int = AudioServer.bus_count - 1
		AudioServer.set_bus_name(i, IMPACT_BUS)
		AudioServer.set_bus_send(i, "Master")
		AudioServer.set_bus_volume_db(i, IMPACT_BUS_DB)
		var lp := AudioEffectLowPassFilter.new()
		lp.cutoff_hz = IMPACT_LOWPASS_HZ
		AudioServer.add_bus_effect(i, lp)
	for i: int in 12:
		var p := AudioStreamPlayer3D.new()
		p.bus = IMPACT_BUS
		p.unit_size = 3.0
		p.max_distance = 40.0
		add_child(p)
		_imp.append(p)
	for i: int in 2:
		var a := AudioStreamPlayer.new()
		a.volume_db = -60.0
		add_child(a)
		_amb.append(a)
	Game.bullet_impact.connect(_on_impact)
	Game.event_logged.connect(_on_event)
	Game.level_finished.connect(func(ok: bool) -> void: _boss("vo_boss_end_1" if ok else ""))
	_boss.call_deferred("vo_boss_intro_1")


var _music: AudioStreamPlayer = null


## Story stages (story.gd logs "stage"): storm -> combat loop, street -> escape cue.
func _on_event(kind: String, data: Dictionary) -> void:
	if kind != "stage":
		return
	var st: String = str(data.get("stage", ""))
	if st == "storm":
		_switch_music("mus_combat_loop")
		_boss("vo_boss_intro_3")
	elif st == "street":
		_switch_music("mus_escape_cue")


func _switch_music(id: String) -> void:
	if _music and is_instance_valid(_music):
		var old: AudioStreamPlayer = _music
		var tw := old.create_tween()
		tw.tween_property(old, "volume_db", -40.0, 1.5)
		tw.tween_callback(old.queue_free)
	_music = music_player(self, id)


func _boss(id: String) -> void:
	if id == "" or Game.player == null or not is_instance_valid(Game.player):
		return
	Game.play_voice(id, (Game.player as Node3D).global_position)


func _on_impact(pos: Vector3, surface: String, shooter: Node) -> void:
	if _imp_t > 0.0:
		return
	_imp_t = 0.03
	var set_name: String = str(IMPACT.get(surface, "concrete"))
	_play3d(stream("sfx_impact_" + set_name), pos)
	if (set_name == "metal" or set_name == "concrete") and randf() < RICOCHET_CHANCE:
		_play3d(stream("sfx_ricochet"), pos)
	# near miss: an enemy round lands within 2.5 m of the player's head
	var pl: Node3D = Game.player
	if pl and is_instance_valid(pl) and shooter != pl and shooter != null and pl.has_method("get_eye_position"):
		var eye: Vector3 = pl.call("get_eye_position")
		if eye.distance_to(pos) < 2.5:
			var crack: bool = shooter.is_in_group("bratva")
			_play3d(stream("sfx_nearmiss_crack" if crack else "sfx_nearmiss_whiz"), eye.lerp(pos, 0.5))


func _play3d(s: AudioStream, pos: Vector3) -> void:
	if s == null:
		return
	var p: AudioStreamPlayer3D = _imp[_imp_i]
	_imp_i = (_imp_i + 1) % _imp.size()
	p.stream = s
	p.global_position = pos
	p.play()


func _process(delta: float) -> void:
	_imp_t -= delta
	_amb_t -= delta
	if _amb_t <= 0.0:
		_amb_t = 0.5
		var pl: Node3D = Game.player
		if pl and is_instance_valid(pl):
			_set_zone(_zone_of(pl.global_position))
	# crossfade: current up to 0 dB-ish, the other one down
	for i: int in _amb.size():
		var target: float = -4.0 if i == _amb_cur else -60.0
		_amb[i].volume_db = move_toward(_amb[i].volume_db, target, delta * 56.0 / 1.5)
		if i != _amb_cur and _amb[i].volume_db <= -59.0 and _amb[i].playing:
			_amb[i].stop()


static func _zone_of(p: Vector3) -> String:
	if p.z < -3.0 and p.x < 4.0:
		return "kitchen" if (p.x > -8.0 and p.z < -15.0) else "restaurant"
	if p.z < -3.0 and p.x < 9.0:
		return "alley"
	return "street"


func _set_zone(zone: String) -> void:
	if zone == _amb_zone:
		return
	_amb_zone = zone
	var file: String = {"restaurant": "amb_restaurant_room", "kitchen": "amb_kitchen_hum", "alley": "amb_alley_drip",
		"street": "amb_street_winter"}[zone]
	var s: AudioStreamOggVorbis = load(DIR + file + ".ogg") as AudioStreamOggVorbis
	if s == null:
		return
	s.loop = true
	_amb_cur = 1 - _amb_cur
	_amb[_amb_cur].stream = s
	_amb[_amb_cur].play()
