extends RefCounted
## Shot data for the Mission 1 cutscenes (S1). Positions are in the restaurant world (+x east, +z south,
## Sorrento front at z -3, back room x -18..-8 / z -23..-15, table along x at z -19).
## Each func returns an Array of shot dictionaries for cutscene_player.gd. `m` = mission1 node (callables).

const Voice := preload("res://scripts/story/voice.gd")
const SORRENTO_DOOR := Vector3(-9.0, 1.4, -3.0)
const ARKADY := Vector3(15.0, 0.0, 6.6)
const CARLO_HEAD := Vector3(-9.0, 1.3, -19.0)


## C1 "Taylor Street": who you are. ~24 s.
static func c1_taylor(_m: Object) -> Array:
	return [
		{"from": Vector3(-34, 11, 16), "to": Vector3(-22, 5.2, 9), "look_from": Vector3(-13, 2.4, -3), "look_to": SORRENTO_DOOR,
			"fov": 46.0, "fov_to": 40.0, "dur": 9.0, "focus": 22.0,
			"title": "CHICAGO — DECEMBER 1994\nTaylor Street", "title_hold": 4.0,
			"lines": [{"at": 1.6, "voice": "vo_boss_intro_1", "speaker": "Vito"}]},
		{"from": Vector3(-18, 1.5, 0.6), "to": Vector3(-7, 1.45, 0.9), "look_from": Vector3(-15, 1.4, -6), "look_to": Vector3(-10, 1.4, -8),
			"fov": 42.0, "dur": 8.0, "ease": "linear",
			"caption": ["DON VITTORIO \"VITO\" RUSSO", "Boss of the Taylor Street outfit. Thirty years without a war.", 5.0]},
		{"from": Vector3(-12.0, 1.9, -15.6), "to": Vector3(-11.2, 1.75, -16.1), "look_from": Vector3(-14.5, 1.0, -19.3),
			"look_to": Vector3(-12.0, 1.0, -19.2), "fov": 48.0, "dur": 7.0,
			"caption": ["THE SIT-DOWN", "Trattoria Sorrento. The Morellis asked for it. No guns at the table.", 4.5]},
	]


## C2 "The trucks": who storms and why. ~17 s.
static func c2_trucks(m: Object) -> Array:
	var d: Vector3 = (SORRENTO_DOOR - ARKADY)
	d.y = 0.0
	d = d.normalized()
	return [
		{"from": Vector3(10.5, 0.7, 13.0), "to": Vector3(11.8, 0.9, 11.6), "look_from": Vector3(16.5, 1.2, 5.6),
			"look_to": Vector3(15.6, 1.5, 6.2), "fov": 40.0, "dur": 7.5,
			"caption": ["ARKADY VOLKOV", "Moscow bratva. They want the trucking on Grand Avenue.", 5.0],
			"lines": [{"at": 1.2, "voice": "vo_bratva_radio_inside", "speaker": "Arkady (radio)"}],
			"actions": [{"at": 0.0, "fn": Callable(m, "_cs_show_arkady")}]},
		{"from": ARKADY + d * 3.0 + Vector3(0, 1.8, 0), "to": ARKADY + d * 1.1 + Vector3(0, 1.82, 0),
			"look_from": ARKADY + Vector3(0, 1.82, 0), "fov": 38.0, "fov_to": 30.0, "dur": 9.5,
			"lines": [{"at": 0.6, "voice": "vo_boss_intro_2", "speaker": "Vito"}]},
	]


## C3 "The table", part 1: Carlo's greeting and the ask (the choice follows). ~14 s.
static func c3_table(m: Object) -> Array:
	return [
		{"from": Vector3(-15.2, 1.5, -17.6), "to": Vector3(-10.9, 1.45, -17.7), "look_from": Vector3(-12.0, 1.0, -19.6),
			"look_to": CARLO_HEAD, "fov": 44.0, "dur": 7.5, "ease": "linear",
			"actions": [{"at": 0.0, "fn": Callable(m, "_cs_hide_arkady")}],
			"lines": [{"at": 0.8, "voice": "vo_morelli_1", "speaker": "Carlo Morelli"}]},
		{"from": Vector3(-17.4, 1.48, -18.5), "to": Vector3(-17.1, 1.46, -18.55), "look_from": CARLO_HEAD, "fov": 36.0, "dur": 6.2,
			"lines": [{"at": 0.3, "voice": "vo_morelli_ask", "speaker": "Carlo Morelli"}]},
	]


## C3 part 2: Vito's answer and Carlo's reply (by option). Duration fits the two lines.
static func c3_answer(_m: Object, boss_voice: String, carlo_voice: String) -> Array:
	var t_boss: float = Voice.duration(boss_voice) + 0.4 if boss_voice != "" else 1.6
	var lines: Array = []
	if boss_voice != "":
		lines.append({"at": 0.2, "voice": boss_voice, "speaker": "Vito"})
	lines.append({"at": t_boss, "voice": carlo_voice, "speaker": "Carlo Morelli"})
	return [{"from": Vector3(-10.7, 1.4, -18.3), "to": Vector3(-10.5, 1.38, -18.4), "look_from": CARLO_HEAD, "fov": 34.0,
		"dur": t_boss + Voice.duration(carlo_voice) + 0.6, "lines": lines}]


## C3 part 3: Sal brings the news; Carlo swears. ~9 s, then the blend into the player.
static func c3_trucks_news(m: Object) -> Array:
	return [
		{"from": Vector3(-14.6, 1.55, -17.6), "to": Vector3(-14.2, 1.55, -17.3), "look_from": Vector3(-12.4, 1.55, -15.9), "fov": 42.0, "dur": 4.0,
			"actions": [{"at": 0.0, "fn": Callable(m, "_cs_sal_at_door")}],
			"lines": [{"at": 0.2, "voice": "vo_sal_trucks", "speaker": "Sal"}]},
		{"from": Vector3(-10.6, 1.4, -18.3), "look_from": CARLO_HEAD, "fov": 36.0, "dur": 4.8,
			"lines": [{"at": 0.1, "voice": "vo_morelli_2", "speaker": "Carlo Morelli"}]},
	]


## C4 "Safe": a slow push-in on Nicky in the safe house. `anchor` = player transform after the section loaded
## (or the alley when there is no safe-house section; then the picture is under a black fade anyway).
static func c4_safe(_m: Object, anchor: Transform3D, nicky_pos: Vector3, lines: Array, dur: float) -> Array:
	var f: Vector3 = -anchor.basis.z
	f.y = 0.0
	f = f.normalized() if f.length() > 0.01 else Vector3.FORWARD
	var p: Vector3 = anchor.origin
	var look: Vector3 = nicky_pos + Vector3(0, 1.3, 0)
	return [{"from": p - f * 0.6 + Vector3(0, 1.9, 0), "to": p + f * 0.4 + Vector3(0, 1.65, 0), "look_from": look,
		"fov": 40.0, "fov_to": 32.0, "dur": dur, "ease": "linear", "lines": lines}]
