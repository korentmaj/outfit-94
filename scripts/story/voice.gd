extends RefCounted
## Voice lines for the story: v2 lines (assets/audio/voice_v2, lines.json), then the v1 swarm pack
## (swarm/voice/<boss|crew|bratva>/<id>.ogg), then Assets.sound(id) (manifest). Static helpers only.

const V2_DIR := "res://assets/audio/voice_v2/"
const V1_DIR := "res://swarm/voice/"

## Subtitle text for v1 swarm lines that have no lines.json entry.
const V1_TEXT := {
	"vo_boss_intro_1": "Thirty years at this table. Nobody ever brought a gun to it. Until tonight.",
	"vo_boss_intro_2": "Moscow sends boys in boxy cars to a man's dinner. That's the insult. Not the guns.",
	"vo_boss_intro_3": "Finish your wine, Sal. Then get me the Thompson.",
	"vo_boss_end_1": "Drive. Don't look back. The snow will cover the rest.",
	"vo_boss_end_2": "Tell Moscow the sit-down is over. And so are they.",
	"vo_crew_get_down_1": "Get down! Get down!",
	"vo_crew_get_down_2": "Down, boss, get down!",
	"vo_crew_get_down_3": "Hit the floor! Now!",
	"vo_crew_im_hit_3": "I'm hit! Keep goin', boss!",
	"vo_crew_frankie_down_1": "Frankie's down!",
	"vo_crew_moving_1": "Moving!",
	"vo_crew_back_door_1": "Out the back!",
}

static var _lines: Dictionary = {}
static var _loaded: bool = false
static var _cache: Dictionary = {}


static func _load_lines() -> void:
	if _loaded:
		return
	_loaded = true
	var txt: String = FileAccess.get_file_as_string(V2_DIR + "lines.json")
	var data: Variant = JSON.parse_string(txt) if txt != "" else null
	if data is Array:
		for e: Variant in data:
			if e is Dictionary:
				_lines[str((e as Dictionary).get("id", ""))] = e


static func text(id: String) -> String:
	_load_lines()
	if _lines.has(id):
		return str((_lines[id] as Dictionary).get("subtitle", ""))
	return str(V1_TEXT.get(id, ""))


## Length in seconds (lines.json duration, else the stream length, else 2.5).
static func duration(id: String) -> float:
	_load_lines()
	if _lines.has(id):
		return float((_lines[id] as Dictionary).get("duration_s", 2.5))
	var s: AudioStream = stream(id)
	if s != null and s.get_length() > 0.0:
		return s.get_length()
	return 2.5


static func stream(id: String) -> AudioStream:
	if id == "":
		return null
	if _cache.has(id):
		return _cache[id]
	var s: AudioStream = null
	for p: String in [V2_DIR + "vo/" + id + ".ogg", V1_DIR + "boss/" + id + ".ogg", V1_DIR + "crew/" + id + ".ogg",
			V1_DIR + "bratva/" + id + ".ogg", V1_DIR + "bratva_radio/" + id + ".ogg"]:
		if ResourceLoader.exists(p):
			s = load(p) as AudioStream
			break
		if FileAccess.file_exists(p):
			s = AudioStreamOggVorbis.load_from_file(ProjectSettings.globalize_path(p))
			break
	if s == null:
		s = Assets.sound(id)
	_cache[id] = s
	return s


static func music(id: String) -> AudioStream:
	var p: String = V2_DIR + "music/" + id + ".ogg"
	if ResourceLoader.exists(p):
		var s: AudioStream = load(p) as AudioStream
		if s is AudioStreamOggVorbis:
			(s as AudioStreamOggVorbis).loop = true
		return s
	if ResourceLoader.exists("res://scripts/core/swarm_audio.gd"):
		return (load("res://scripts/core/swarm_audio.gd") as Script).call("music", id)
	return null
