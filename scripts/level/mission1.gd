extends "res://scripts/level/story.gd"
## S9 Mission 1 "Sorrento", v2 slice: cold open (C1-C3 + the sit-down choice) -> take the Thompson -> the storm ->
## small announced waves with quiet beats (dining 2+2, kitchen 3, alley 3 = 10 men) -> alley mouth ->
## C4 safe house -> the choice -> save JSON -> "Mission 2" card -> Game.level_finished(true).
## Every beat sets a clear objective, a checkpoint and at most one hint. Player death -> the current wave restarts.
## `--story=v1` runs the old v1 story.gd flow. `--start=safe` jumps to the safe house (tests).
## Route C: alley clear -> fire escape (sections/hub_exit.gd, hold [F]) -> Level.load_section("roofs") -> street door ->
## "safehouse" section -> sit down at the card table (`sat_down`) -> C4 at marker choice_spot -> choice -> save -> card.

const CutscenePlayer := preload("res://scripts/story/cutscene_player.gd")
const ChoiceMenu := preload("res://scripts/story/choice_menu.gd")
const Cutscenes := preload("res://scripts/story/cutscenes.gd")
const Voice := preload("res://scripts/story/voice.gd")
const Letterbox := preload("res://scripts/story/letterbox.gd")
const SAVE_PATH := "user://outfit94_save.json"

const SITDOWN_OPTIONS := [
	{"id": "no", "title": "\"Tell your father I said no.\"", "sub": "Taylor Street stays ours.", "boss": "vo_boss_sitdown_a", "carlo": "vo_morelli_ans_a", "trust": 1},
	{"id": "who", "title": "\"Who told the Russians where we eat?\"", "sub": "Somebody talked.", "boss": "vo_boss_sitdown_b", "carlo": "vo_morelli_ans_b", "trust": -1},
	{"id": "silent", "title": "[Say nothing]", "sub": "Let him sweat.", "boss": "", "carlo": "vo_morelli_ans_c", "trust": 0},
]
const SAFE_OPTIONS := [
	{"id": "strike", "title": "Strike back tonight", "sub": "They came to my table. We go to theirs.", "boss": "vo_boss_choice_strike", "m2": "COLD BANYA"},
	{"id": "alderman", "title": "Lay low, call Dunleavy", "sub": "Nobody moves. The alderman owes us.", "boss": "vo_boss_choice_alderman", "m2": "FAVOURS"},
	{"id": "morelli", "title": "Call the Morellis", "sub": "Carlo swore on his mother. Let's see what that's worth.", "boss": "vo_boss_choice_morelli", "m2": "THE PRICE"},
]

var v1: bool = false
var busy: bool = false           # cutscene or choice running: the playthrough bot waits
var beat: String = ""            # finer than `stage`: thompson, d1, d2, to_kitchen, kitchen, to_alley, alley, alley_clear
var cs: CutscenePlayer
var choice_ui: ChoiceMenu
var carlo: Node3D                # seated figure in the cold open, a crew holder after the storm
var carlo_actor: Node = null
var carlo_alive: bool = true
var carlo_trust: int = 0
var final_choice: String = ""
var bratva_killed: int = 0
var deaths: int = 0
var cur_wave: String = ""
var wave_spots: Dictionary = {}  # wave name -> spots (for a restart after death)
var _figs: Dictionary = {}       # cold-open figures: "vito", "arkady", "m2", "m3"
var _hints_shown: Dictionary = {}
var _hint_next_t: float = 0.0
var _voice3d: AudioStreamPlayer3D
var _music: AudioStreamPlayer
var _last_respawn_ms: int = -100000
var _d2_pending: bool = false
var _t0_ms: int = 0
var _use_pressed: bool = false
var _sections_loaded: Dictionary = {}


func setup(p_level: Node3D) -> void:
	super.setup(p_level)
	v1 = arg("story") == "v1"
	if v1:
		return
	_bot_route()
	_t0_ms = Time.get_ticks_msec()
	cs = CutscenePlayer.new()
	cs.name = "Cutscenes"
	add_child(cs)
	choice_ui = ChoiceMenu.new()
	choice_ui.name = "ChoiceMenu"
	add_child(choice_ui)
	_voice3d = AudioStreamPlayer3D.new()
	_voice3d.unit_size = 10.0
	_voice3d.max_distance = 60.0
	_voice3d.bus = &"Voice" if AudioServer.get_bus_index("Voice") >= 0 else &"Master"
	add_child(_voice3d)
	var g: Node = game()
	if g:
		g.connect("player_respawned", func(_cp: String) -> void: _on_respawn())
		if g.has_signal("event_logged"):
			g.connect("event_logged", _on_event)
		if g.has_signal("actor_died"):
			g.connect("actor_died", _on_actor_died)
		if g.has_signal("section_loaded"):
			g.connect("section_loaded", func(n: String) -> void: _sections_loaded[n] = true)


# ---------------------------------------------------------------- shared API (calls core / ai, falls back)

## HUD objective + waypoint (Game.objective, core).
func obj(text: String, world_pos: Variant = null) -> void:
	Game.objective(text, world_pos)


## One tutorial prompt at a time (7 s apart), each once per save (Game.hint, core).
func hint(id: String, text: String) -> void:
	if _hints_shown.has(id):
		return
	var now: float = Time.get_ticks_msec() / 1000.0
	if now < _hint_next_t:
		await get_tree().create_timer(_hint_next_t - now, false).timeout
	_hints_shown[id] = true
	_hint_next_t = Time.get_ticks_msec() / 1000.0 + 7.0
	Game.hint(id, text)


## Autosave + respawn point (Game.checkpoint, core). Level.set_checkpoint too: the playthrough bot respawns there.
func checkpoint(id: String, xf: Transform3D) -> void:
	Game.checkpoint(id, xf)
	level.call("set_checkpoint", xf)


## AI attack tokens: at most n enemies shoot at the player at once (Game -> Brain.set_combat_caps).
func combat_caps(n: int) -> void:
	Game.set_combat_caps(n)


## In-game line: subtitle + positional voice at the speaker (ally name) or the player.
func line(speaker: String, voice: String, text: String = "", who: Variant = null) -> float:
	if text == "":
		text = Voice.text(voice)
	var dur: float = Voice.duration(voice) + 0.4 if voice != "" else 2.6
	var g: Node = game()
	if g and g.has_signal("subtitle"):
		g.emit_signal("subtitle", speaker, text, dur)
	var s: AudioStream = Voice.stream(voice) if voice != "" else null
	if s:
		var w: Variant = who if is_instance_valid(who) else null   # the speaker may already be freed (Arkady after the storm)
		var a: Variant = allies.get(speaker)
		var n: Node3D = w as Node3D if w is Node3D else (a as Node3D if is_instance_valid(a) and a is Node3D else null)
		_voice3d.global_position = n.global_position + Vector3(0, 1.6, 0) if n and is_instance_valid(n) else _player_pos() + Vector3(0, 1.6, 0)
		_voice3d.stream = s
		_voice3d.play()
	_log("subtitle", {"speaker": speaker, "text": text, "voice": voice})
	return dur


func prompt(key: String, text: String) -> void:
	var hud: Node = get_tree().root.find_child("HUD", true, false)
	var h94: Variant = hud.get("hud94") if hud else null
	if h94 is Node:
		if text == "":
			(h94 as Node).call("hide_prompt")
		else:
			(h94 as Node).call("show_prompt", key, text)


func music(id: String, vol_db: float = -6.0) -> void:
	if _music and is_instance_valid(_music):
		var old: AudioStreamPlayer = _music
		var tw := create_tween()
		tw.tween_property(old, "volume_db", -40.0, 1.5)
		tw.tween_callback(old.queue_free)
		_music = null
	if id == "":
		return
	var s: AudioStream = Voice.music(id)
	if s == null:
		return
	_music = AudioStreamPlayer.new()
	_music.bus = &"Music" if AudioServer.get_bus_index("Music") >= 0 else &"Master"
	_music.stream = s
	_music.volume_db = vol_db
	add_child(_music)
	_music.play()


# ---------------------------------------------------------------- timeline

func start(quick: bool = false) -> void:
	if v1:
		await super.start(quick)
		return
	var g: Node = game()
	if g and g.get("save") is Dictionary:
		(g.get("save") as Dictionary).merge({"version": 2, "mission": 1, "checkpoint": ""}, false)
	_spawn_cast_v2()
	_route_c_exit(false)
	if arg("start") == "safe":
		await wait(0.3)
		await _safehouse()
		return
	_player_weapon("holster")   # the boss sits at dinner unarmed; Sal brings the Thompson after the cold open
	_prewarm()                  # compile every level material/particle once, behind the cutscene
	await _cold_open()
	await _thompson()
	await _storm()
	await _fight_dining()
	await _fight_kitchen()
	await _fight_alley()
	await _after_alley()
	await _safehouse()


func _cold_open() -> void:
	_set_stage("cold_open")
	busy = true
	music("mus_menu_theme", -8.0)
	cs.begin("c1_taylor")
	await cs.play_shots(Cutscenes.c1_taylor(self))
	cs.chapter("c2_trucks")
	await cs.play_shots(Cutscenes.c2_trucks(self))
	_set_stage("sitdown")
	cs.chapter("c3_table")
	await cs.play_shots(Cutscenes.c3_table(self))
	var opts: Array = []
	for o: Dictionary in SITDOWN_OPTIONS:
		opts.append({"id": o["id"], "title": o["title"], "sub": o["sub"]})
	var pick: String = await choice_ui.ask("m1_sitdown", opts, 8.0, "silent")
	var chosen: Dictionary = SITDOWN_OPTIONS[0]
	for o: Dictionary in SITDOWN_OPTIONS:
		if o["id"] == pick:
			chosen = o
	carlo_trust = int(chosen["trust"])
	_save_flag("carlo_trust", carlo_trust)
	await cs.play_shots(Cutscenes.c3_answer(self, str(chosen["boss"]), str(chosen["carlo"])))
	await cs.play_shots(Cutscenes.c3_trucks_news(self))
	if _figs.has("vito") and is_instance_valid(_figs["vito"]):
		(_figs["vito"] as Node3D).queue_free()
	await cs.end(true)
	busy = false


## Beat 1.6: a clear first goal before any shooting.
func _thompson() -> void:
	beat = "thompson"
	var sal: Node3D = allies.get("Sal") as Node3D
	obj("Take the Thompson from Sal", sal.global_position if sal else null)
	line("Vito", "vo_boss_intro_3")
	prompt("F", "Take the Thompson")
	var waited: float = 0.0
	_use_pressed = false
	while waited < 15.0:
		await wait(0.1)
		waited += 0.1
		var near: bool = sal != null and is_instance_valid(sal) and sal.global_position.distance_to(_player_pos()) < 2.6
		if (near and _use_pressed) or (game() and bool(game().get("test_mode")) and waited >= 1.0):
			break
		_use_pressed = false
	prompt("", "")
	_player_weapon("draw")
	line("Sal", "", "Here, boss. She's loaded.")
	_log("thompson", {"waited": waited})


func _unhandled_input(event: InputEvent) -> void:
	if beat == "thompson" and event.is_action_pressed("use"):
		_use_pressed = true


## Beat 1.7: radio, windows, slow-mo, "get down". Then the first wave (2 men) walks in the front door.
func _storm() -> void:
	_set_stage("storm")
	music("")
	line("Arkady (radio)", "vo_bratva_radio_go", "", _figs.get("arkady"))
	await wait(1.0)
	level.call("shatter_front_windows")
	_shake_at(Vector3(-9.0, 1.5, -3.5), 0.6, 22.0)
	var g: Node = game()
	if g and g.has_method("slow_mo"):
		g.call("slow_mo", 0.35, 1.8)
	line("Sal", "vo_crew_get_down_1")
	if _figs.has("arkady") and is_instance_valid(_figs["arkady"]):
		(_figs["arkady"] as Node3D).queue_free()
	# Carlo stays and fights (holder); his two men run out the kitchen and are gone
	for k: String in ["m2", "m3"]:
		if _figs.has(k) and is_instance_valid(_figs[k]):
			(_figs[k] as Node3D).queue_free()
	if carlo and is_instance_valid(carlo):
		var pos: Vector3 = carlo.global_position
		carlo.queue_free()
		if level.call("has_actor_class"):
			carlo_actor = level.call("spawn_actor", "crew", pos + Vector3(-0.6, 0, 0.9), "m1911", "holder", "Carlo Morelli")
			_set_look(carlo_actor, "carlo", "crew")
	for n: String in allies:
		_escort(n, Vector3(-12.6, 0, -16.4))
	music("mus_combat_loop", -9.0)
	await wait(1.6)


func _fight_dining() -> void:
	# wave d1: two men, door kick + shout first, max 2 shooters
	beat = "d1"
	combat_caps(2)
	checkpoint("storm", Transform3D(Basis(Vector3.UP, PI * 0.75), Vector3(-15.6, 0.05, -17.0)))
	obj("Stop the men coming through the front door", Vector3(-9.0, 1.0, -3.5))
	_door_kick(Vector3(-9.0, 1.2, -3.0))
	await wait(0.6)
	_wave("d1", [[Vector3(-9.0, 0, -4.2), "ak", "assault"], [Vector3(-11.6, 0, -4.4), "m1911", "assault"]])
	hint("crouch", "Hold CTRL to crouch behind cover. Brick and the bar stop bullets, thin wood does not.")
	await _cleared("d1")
	# quiet beat, then a truck pulls up (announced): wave d2
	_set_stage("dining")
	line("Frankie", "", "Two down. Stay sharp, boss...")
	await wait(3.5)
	beat = "d2"
	checkpoint("d1", _player_xf())
	line("Nicky", "", "Car pullin' up out front!")
	obj("Hold the back room. More are coming from the street", Vector3(-9.0, 1.0, -3.5))
	_d2_pending = true
	level.call("start_driving_suv")
	_d2_fallback()
	hint("lean", "Press Q or E to lean out of cover and shoot.")
	while _d2_pending:
		await wait(0.2)
	await wait(6.0)
	_kill_ally("Sal", "", "", "")
	line("Frankie", "vo_crew_sal_down", "Sal! SAL! ...He's gone, boss.")
	await _cleared("d2")
	carlo_alive = carlo_actor == null or _is_alive(carlo_actor)
	_save_flag("carlo_alive", carlo_alive)
	await wait(2.0)
	beat = "to_kitchen"
	checkpoint("dining", _player_xf())
	line("Frankie", "vo_frankie_kitchen")
	await wait(1.6)
	obj("Follow Nicky to the kitchen", Vector3(-6.0, 1.0, -15.4))
	line("Nicky", "", "This way, boss!")
	hint("reload", "Press R to reload before you move on.")
	for n: String in allies:
		_escort(n, Vector3(-5.5, 0, -17.2))


func _d2_fallback() -> void:
	await wait(14.0)
	if _d2_pending:
		on_suv_arrived(Vector3(-2.0, 0, 3.2))


## Level calls this when the driving truck stops (v1 hook). In v2 it brings wave d2.
func on_suv_arrived(pos: Vector3) -> void:
	if v1:
		super.on_suv_arrived(pos)
		return
	if not _d2_pending:
		return
	_d2_pending = false
	if game() and game().has_method("play_sfx"):
		game().call("play_sfx", "sfx_car_door", pos, 0.0)
	_wave("d2", [[pos + Vector3(0.5, 0, -2.0), "ak", "assault"], [pos + Vector3(-1.2, 0, -2.2), "ak", "flanker"]])


func _fight_kitchen() -> void:
	while _area_of_player() != "kitchen":
		await wait(0.2)
	_set_stage("kitchen")
	beat = "kitchen"
	combat_caps(3)
	checkpoint("K", Transform3D(Basis(Vector3.UP, -PI * 0.5), Vector3(-5.6, 0.05, -17.4)))
	await wait(1.5)
	_door_kick(Vector3(4.0, 1.2, -19.0))
	line("Nicky", "vo_nicky_backdoor")
	obj("Clear the kitchen. They're at the back door", Vector3(3.6, 1.0, -19.0))
	_wave("kitchen", [[Vector3(6.0, 0, -19.4), "ak", "assault"], [Vector3(6.8, 0, -18.4), "shotgun", "assault"]])
	await wait(6.0)
	if beat == "kitchen":
		_add_to_wave("kitchen", [Vector3(7.4, 0, -20.4), "ak", "flanker"])
	await _cleared("kitchen")
	await wait(2.0)
	beat = "to_alley"
	checkpoint("kitchen", _player_xf())
	obj("Get to the alley", Vector3(4.6, 1.0, -19.0))
	line("Nicky", "", "Back door, boss! This way!")
	for n: String in allies:
		_escort(n, Vector3(3.0, 0, -19.0))


func _fight_alley() -> void:
	while _area_of_player() != "alley":
		await wait(0.2)
	_set_stage("alley")
	beat = "alley"
	checkpoint("A", Transform3D(Basis(Vector3.UP, PI), Vector3(5.4, 0.05, -20.6)))
	await wait(1.0)
	line("Bratva", "vo_bratva_spotted_1", "Вон он! (There he is!)")
	obj("Fight through the alley", Vector3(6.6, 1.0, -5.0))
	_wave("alley", [[Vector3(6.0, 0, -9.0), "ak", "assault"], [Vector3(7.6, 0, -6.2), "ak", "holder"]])
	for n: String in allies:
		_escort(n, Vector3(5.6, 0, -16.5))
	await wait(7.0)
	if beat == "alley":
		_add_to_wave("alley", [Vector3(8.3, 3.05, -10.0), "ak", "holder"])
		line("Nicky", "", "Up on the fire escape!")
		_kill_ally("Frankie", "Nicky", "", "")
		await wait(0.4)
		line("Nicky", "vo_crew_frankie_gone", "Frankie's down! Keep moving, boss!")
		await wait(3.0)
		line("Nicky", "vo_crew_im_hit_3", "I'm hit! Keep goin', boss!")
	await _cleared("alley")
	beat = "alley_clear"
	checkpoint("A2", _player_xf())
	await wait(1.0)
	line("Nicky", "vo_nicky_im_good")
	await wait(Voice.duration("vo_nicky_im_good") + 0.3)
	line("Nicky", "", "Cops'll be all over the street. Up the fire escape, boss. Over the roofs.")
	for n: String in allies:
		_escort(n, Vector3(7.6, 0, -9.6))


## Route C: the fire escape in the alley (sections/hub_exit.gd) -> roofs section -> street door -> safe house section.
func _after_alley() -> void:
	_set_stage("route_c")
	beat = "route_c"
	_save_flag("route", "C")
	combat_caps(2)
	var ladder := Vector3(8.0, 2.0, -8.8)
	obj("Climb the fire escape", ladder)
	hint("interact", "Hold F to use: pull down the ladder.")
	_route_c_exit(true)
	cur_wave = ""
	while not _sections_loaded.has("roofs"):
		await wait(0.2)
	_set_stage("roofs")
	beat = "roofs"
	while not _sections_loaded.has("safehouse"):
		await wait(0.2)


## The route C trigger (Interactable with meta route_exit "C", added by hub_exit.gd): off until the alley is clear.
func _route_c_exit(on: bool) -> void:
	var root: Node = level.get("triggers_root")
	if root == null:
		return
	for c: Node in root.get_children():
		if c.has_meta("route_exit") and "enabled" in c:
			c.set("enabled", on)


## Player gun for the story beats: "holster" (hands empty) or "draw" (Thompson).
func _player_weapon(what: String) -> void:
	var p: Node = _player()
	var w: Node = p.get("weapon") if p else null
	if w == null or not w.has_method("holster"):
		return
	if what == "holster":
		w.call("holster")
	else:
		w.call("draw", 0)


## First-entry hitches (25-60 ms shader/pipeline compiles when a material or particle is first drawn): while the cold
## open plays, one tiny copy of every unique mesh+material and particle system of the level (and the loaded section)
## (sub-pixel) sits 0.4 m in front of the active camera for a few frames, so the GPU compiles them behind the cutscene.
func _prewarm(root: Node = null, frames: int = 8) -> void:
	var src: Node = root if root != null else level
	var warm := Node3D.new()
	warm.name = "ShaderPrewarm"
	warm.top_level = true
	add_child(warm)
	var seen: Dictionary = {}
	var i: int = 0
	var nodes: Array = src.find_children("*", "GeometryInstance3D", true, false)
	var warm_s: Script = load("res://scripts/level/perf_warm.gd") if root == null else null   # perf: fx pack + looks
	if warm_s:
		for ex: Node in await warm_s.call("extra_sources", self):
			nodes.append_array(ex.find_children("*", "GeometryInstance3D", true, false))
	for gi: Node in nodes:
		var g3: GeometryInstance3D = gi
		var copy: GeometryInstance3D = null
		var key: String = ""
		if g3 is MeshInstance3D and (g3 as MeshInstance3D).mesh != null:
			var mi: MeshInstance3D = g3
			var mats: Array = []
			for si: int in mi.mesh.get_surface_count():
				var mt: Material = mi.get_active_material(si)
				mats.append(mt.get_rid().get_id() if mt else 0)
			var fmt: int = (mi.mesh as ArrayMesh).surface_get_format(0) if mi.mesh is ArrayMesh and mi.mesh.get_surface_count() > 0 else 0
			key = "m%s/%s/%d" % [str(mats), mi.mesh.get_class(), fmt]
			if seen.has(key):
				continue
			var c := MeshInstance3D.new()
			c.mesh = mi.mesh
			c.material_override = mi.material_override
			for si: int in mi.get_surface_override_material_count():
				c.set_surface_override_material(si, mi.get_surface_override_material(si))
			c.skeleton = NodePath()
			var ab: AABB = mi.mesh.get_aabb()
			var big: float = maxf(ab.size.x, maxf(ab.size.y, ab.size.z))
			c.scale = Vector3.ONE * (0.0004 / maxf(big, 0.001))   # sub-pixel: drawn (compiled), never seen
			c.position = -ab.get_center() * c.scale.x
			copy = c
		elif g3 is GPUParticles3D:
			var gp: GPUParticles3D = g3
			key = "p%d/%d" % [gp.process_material.get_rid().get_id() if gp.process_material else 0, gp.draw_pass_1.get_rid().get_id() if gp.draw_pass_1 else 0]
			if seen.has(key):
				continue
			var cp := GPUParticles3D.new()
			cp.process_material = gp.process_material
			cp.draw_pass_1 = gp.draw_pass_1
			cp.material_override = gp.material_override
			cp.amount = 1
			cp.scale = Vector3.ONE * 0.0004
			cp.emitting = true
			copy = cp
		if copy == null:
			continue
		seen[key] = true
		var holder := Node3D.new()
		holder.position = Vector3(float(i % 16) * 0.0005, float(i / 16 % 12) * 0.0005, -0.4)
		holder.add_child(copy)
		warm.add_child(holder)
		i += 1
	var t0: int = Time.get_ticks_usec()
	for f: int in frames:
		var cam: Camera3D = get_viewport().get_camera_3d()
		if cam:
			warm.global_transform = cam.global_transform
		await get_tree().process_frame
	warm.queue_free()
	if warm_s:
		warm_s.call("release")
	_log("prewarm", {"variants": seen.size(), "ms": (Time.get_ticks_usec() - t0) / 1000})
	print("[m1] shader prewarm: %d mesh/material/particle variants in %d ms" % [seen.size(), (Time.get_ticks_usec() - t0) / 1000])


# ---------------------------------------------------------------- Act 5: safe house + choice

func _safehouse() -> void:
	_set_stage("safehouse")
	beat = "safehouse"
	combat_caps(3)
	music("")   # the safehouse section plays mus_safehouse itself
	_clear_all_bratva()
	cur_wave = ""
	if String(level.get_meta("section", "")) != "safehouse":   # --start=safe (the normal flow arrives via the street door)
		await level.call("load_section", "safehouse")
	var waited: float = 0.0
	while not _sections_loaded.has("safehouse") and String(level.get_meta("section", "")) != "safehouse" and waited < 30.0:
		await wait(0.1)
		waited += 0.1
	_save_flag("checkpoint", "SAFE")
	var sec: Node = level.get_node_or_null("Section")
	# the player walks in and sits down at the card table (hold [F]); the section emits sat_down
	if sec and sec.has_signal("sat_down"):
		var sat: Array = [false]
		sec.connect("sat_down", func() -> void: sat[0] = true, CONNECT_ONE_SHOT)
		while not sat[0]:
			await wait(0.1)
	busy = true
	var nicky: Node3D = _revive_nicky()
	var anchor: Transform3D = _player_xf()
	var spot: Node3D = sec.get_node_or_null("choice_spot") as Node3D if sec else null
	if spot:
		anchor = Transform3D(spot.global_basis.orthonormalized(), spot.global_position)
		var pl: Node3D = _player()
		if pl and pl.has_method("place"):
			pl.call("place", anchor)
	cs.begin("c4_safe")
	var lb: Letterbox = cs.letterbox
	lb.show_caption("VESUVIO SOCIAL CLUB", "Grand Avenue, 2:40 a.m. Closed since '91. The outfit still keeps the key.", 5.0, cs.speed)
	var route: String = arg("route", str(_m1().get("route", "C")))
	var lines: Array = []
	var at: float = 0.6
	for id: String in ["vo_nicky_safe_1", "vo_nicky_safe_2", "vo_nicky_safe_3"]:   # the route opener played on arrival
		lines.append({"at": at, "voice": id, "speaker": "Nicky"})
		at += Voice.duration(id) + 0.7
	# the camera looks at Nicky: the safe house's own Nicky, else the mission's if he is in the room, else his window
	# marker (the mission's Nicky can be left far away by the section load: the shot then framed a bare wall)
	var sn: Variant = sec.get("nicky") if sec else null
	var look_n: Node3D = sn as Node3D if sn is Node3D and is_instance_valid(sn) else nicky
	var np: Vector3 = anchor.origin + (-anchor.basis.z) * 2.0
	var nwin: Node3D = sec.get_node_or_null("nicky_window") as Node3D if sec else null
	if look_n and look_n.global_position.distance_to(anchor.origin) < 9.0:
		np = look_n.global_position
	elif nwin:
		np = nwin.global_position
	await cs.play_shots(Cutscenes.c4_safe(self, anchor, np, lines, at + 0.3))
	_set_stage("choice")
	var opts: Array = []
	for o: Dictionary in SAFE_OPTIONS:
		opts.append({"id": o["id"], "title": o["title"], "sub": o["sub"]})
	final_choice = await choice_ui.ask("m1_safehouse", opts, 0.0, "")
	var chosen: Dictionary = SAFE_OPTIONS[0]
	for o: Dictionary in SAFE_OPTIONS:
		if o["id"] == final_choice:
			chosen = o
	var reply: String = {"strike": "vo_nicky_reply_strike", "alderman": "vo_nicky_reply_alderman"}.get(final_choice,
		"vo_nicky_reply_morelli_alive" if carlo_alive else "vo_nicky_reply_morelli_dead")
	var t_boss: float = Voice.duration(str(chosen["boss"])) + 0.5
	await cs.play_shots(Cutscenes.c4_safe(self, anchor, np, [
		{"at": 0.2, "voice": chosen["boss"], "speaker": "Vito"},
		{"at": t_boss, "voice": reply, "speaker": "Nicky"}], t_boss + Voice.duration(reply) + 0.8))
	write_save(final_choice, route, nicky != null)
	await lb.fade_to(1.0, cs.t(1.2)).finished
	lb.show_title("MISSION 2 — %s" % str(chosen["m2"]), 4.5, cs.speed)
	cs.say_line({"voice": "vo_boss_end_2", "speaker": "Vito"})
	await wait(cs.t(5.5))
	_set_stage("done")
	cs.finish_no_blend()
	busy = false
	finished = true
	_log("level_finished", {"success": true, "choice": final_choice})
	var g: Node = game()
	if g and g.has_signal("level_finished"):
		g.emit_signal("level_finished", true)


## The save JSON (ARCHITECTURE "Save format"). SaveGame (core) writes it when present; this writes the same
## file itself as well, atomically (.tmp + rename), so the hook works before the core save lands.
func write_save(choice: String, route: String, nicky_alive: bool) -> Dictionary:
	var m1: Dictionary = _m1()
	var data: Dictionary = {
		"version": 2, "mission": 2, "checkpoint": "",
		"m1": {
			"done": true, "route": route, "choice": choice,
			"carlo_trust": carlo_trust, "carlo_alive": carlo_alive, "nicky_alive": nicky_alive,
			"bratva_killed": bratva_killed, "police_heat": int(m1.get("police_heat", 0)), "heat": str(m1.get("heat", "low")),
			"saw_leader": bool(m1.get("saw_leader", false)), "has_walkie": bool(m1.get("has_walkie", false)),
			"civilians_ok": bool(m1.get("civilians_ok", true)),
			"time_s": snappedf(float(Time.get_ticks_msec() - _t0_ms) / 1000.0, 0.1), "deaths": deaths,
		},
	}
	var g: Node = game()
	if g and g.get("save") is Dictionary:
		var live: Dictionary = g.get("save")
		live.clear()
		live.merge(data, true)
	if ResourceLoader.exists("res://scripts/core/save_game.gd"):
		var sg: Script = load("res://scripts/core/save_game.gd")
		if sg and sg.has_method("save"):
			sg.call("save")
	var path: String = save_path()
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	var tmp: String = path + ".tmp"
	var f := FileAccess.open(tmp, FileAccess.WRITE)
	if f:
		f.store_string(JSON.stringify(data, "  "))
		f.close()
		if FileAccess.file_exists(path):
			DirAccess.remove_absolute(path)
		DirAccess.rename_absolute(tmp, path)
	_log("save", {"path": path, "choice": choice})
	return data


func save_path() -> String:
	var p: String = arg("save", "")
	return p if p != "" and p != "1" else ProjectSettings.globalize_path(SAVE_PATH)


func _m1() -> Dictionary:
	var g: Node = game()
	if g and g.get("save") is Dictionary:
		var s: Dictionary = g.get("save")
		if s.get("m1") is Dictionary:
			return s["m1"]
	return {}


func _save_flag(key: String, v: Variant) -> void:
	var g: Node = game()
	if g == null or not (g.get("save") is Dictionary):
		return
	var s: Dictionary = g.get("save")
	if key == "checkpoint":
		s["checkpoint"] = v
		return
	if not (s.get("m1") is Dictionary):
		s["m1"] = {}
	(s["m1"] as Dictionary)[key] = v


# ---------------------------------------------------------------- cast + cutscene actions

func _spawn_cast_v2() -> void:
	var spots := {"Sal": [Vector3(-13.4, 0, -16.4), "tommy"], "Frankie": [Vector3(-8.9, 0, -22.2), "shotgun"],
		"Nicky": [Vector3(-16.4, 0, -22.2), "m1911"]}
	for n: String in spots:
		var a: Node = level.call("spawn_actor", "crew", spots[n][0], spots[n][1], "guard", n)
		allies[n] = a
		_set_look(a, n.to_lower(), "crew")
	var nicky: Node = allies.get("Nicky")
	if nicky and is_instance_valid(nicky):
		if "kill_protected" in nicky:
			nicky.set("kill_protected", true)
		if "damage_taken_mult" in nicky:
			nicky.set("damage_taken_mult", 0.35)   # the buddy survives the slice (DESIGN: wounded, not dead)
	# the sit-down: real people (ai looks, seated clip), box figures only when the character assets are missing
	carlo = _person("carlo", Vector3(-9.0, 0, -19.0), PI * 0.5, true, Color(0.16, 0.13, 0.1))
	_figs["m2"] = _person("crew_grunt_6", Vector3(-10.2, 0, -19.95), PI, true, Color(0.09, 0.09, 0.1))
	_figs["m3"] = _person("crew_grunt_7", Vector3(-10.2, 0, -18.05), 0.0, true, Color(0.09, 0.09, 0.1))
	_figs["vito"] = _person("vito", Vector3(-16.45, 0, -19.0), -PI * 0.5, true, Color(0.06, 0.06, 0.07))


## A non-AI character for cutscenes: CharLooks.make(look) playing a sit/idle clip; level.figure() boxes as fallback.
func _person(look: String, pos: Vector3, yaw: float, seated: bool, coat: Color) -> Node3D:
	var Looks: Script = load("res://scripts/ai/char_looks.gd") if ResourceLoader.exists("res://scripts/ai/char_looks.gd") else null
	var n: Node3D = Looks.call("make", look) as Node3D if Looks else null
	if n == null:
		return level.call("figure", pos, yaw, seated, coat)
	var holder := Node3D.new()
	holder.name = "Cast_" + look
	(level.get("actors_root") as Node).add_child(holder)
	holder.global_position = pos
	holder.rotation.y = yaw
	holder.add_child(n)
	var ap: AnimationPlayer = n.find_child("AnimationPlayer", true, false) as AnimationPlayer
	if ap:
		var want: Array = ["sit_idle", "sitting_idle", "sit", "sit_talk"] if seated else ["idle", "idle_1", "stand_idle"]
		var clip: String = ""
		for w: String in want:
			if ap.has_animation(w):
				clip = w
				break
		if clip == "":
			for a: StringName in ap.get_animation_list():
				if (seated and String(a).contains("sit")) or (not seated and String(a).contains("idle")):
					clip = a
					break
		if clip != "":
			ap.get_animation(clip).loop_mode = Animation.LOOP_LINEAR
			ap.play(clip)
			ap.seek(randf() * 2.0, true)
	return holder


func _set_look(a: Variant, look: String, faction: String) -> void:
	if not (a is Node) or not is_instance_valid(a):
		return
	var n: Node = a
	if "faction" in n:
		n.set("faction", faction)
	if "look_id" in n:
		n.set("look_id", look)


func _cs_show_arkady() -> void:
	if _figs.has("arkady"):
		return
	var d: Vector3 = Cutscenes.SORRENTO_DOOR - Cutscenes.ARKADY
	_figs["arkady"] = _person("arkady", Cutscenes.ARKADY, atan2(-d.x, -d.z), false, Color(0.03, 0.03, 0.035))


func _cs_hide_arkady() -> void:
	pass   # Arkady stays by the trucks until the storm (the radio line comes from him)


func _cs_sal_at_door() -> void:
	var sal: Node3D = allies.get("Sal") as Node3D
	if sal and is_instance_valid(sal):
		sal.global_position = Vector3(-12.3, 0.05, -15.9)


func _revive_nicky() -> Node3D:
	var n: Node3D = allies.get("Nicky") as Node3D
	if n and is_instance_valid(n) and _is_alive(n):
		return n
	if level.call("has_actor_class"):
		var p: Transform3D = _player_xf()
		n = level.call("spawn_actor", "crew", p.origin + (-p.basis.z) * 2.0 + p.basis.x * 0.6, "m1911", "guard", "Nicky")
		allies["Nicky"] = n
		_set_look(n, "nicky", "crew")
		return n
	return null


# ---------------------------------------------------------------- waves

func _wave(name: String, spots: Array) -> void:
	cur_wave = name
	wave_spots[name] = spots.duplicate()
	waves[name] = []
	_spawn_wave(name, spots)
	for a: Node in waves[name]:
		_set_look(a, "", "bratva")


func _add_to_wave(name: String, spot: Array) -> void:
	(wave_spots[name] as Array).append(spot)
	_spawn_wave(name, [spot])


func _cleared(name: String) -> void:
	var quiet: float = 0.0
	var last_alive: int = -1
	while true:
		await wait(0.25)
		if waves.has(name) and alive_in(name).is_empty():
			return
		# fail-safe: a straggler stuck out of reach must never block the mission (no dead time: playtest "too slow, vague").
		# The last man, 8 s without a loss: he stops holding his spot and comes for the player, the waypoint follows
		# him and Nicky calls it. 20 s: everyone left hunts the player. 32 s: he has run off (removed, Nicky says so).
		var alive: Array = alive_in(name) if waves.has(name) else []
		quiet = 0.0 if alive.size() != last_alive else quiet + 0.25
		last_alive = alive.size()
		if alive.size() == 1 and is_equal_approx(quiet, 8.0):
			_last_man(alive[0] as Node)
		if is_equal_approx(quiet, 20.0):
			var now: float = float(Time.get_ticks_msec()) / 1000.0
			var env: Script = load("res://scripts/ai/ai_env.gd") if ResourceLoader.exists("res://scripts/ai/ai_env.gd") else null
			if env and env.has_method("now"):
				now = float(env.call("now"))
			for a: Variant in alive:
				var per: Variant = (a as Node).get("perception") if is_instance_valid(a) else null
				if per is Object and (per as Object).has_method("remember") and _player():
					(per as Object).call("remember", _player(), _player_pos(), now, true)
			_log("wave_straggler_hunt", {"name": name, "alive": alive.size()})
		elif quiet >= 32.0 and not alive.is_empty():
			for a: Variant in alive:
				if is_instance_valid(a):
					(a as Node).queue_free()
			_log("wave_straggler_gone", {"name": name, "alive": alive.size()})
			line("Nicky", "", "The last one ran off, boss!")


## The last enemy of a wave: no more holding a corner (he comes to the player), the objective waypoint sits on him.
func _last_man(a: Node) -> void:
	if a == null or not is_instance_valid(a):
		return
	if "role" in a and String(a.get("role")) in ["holder", "driver"]:
		a.set("role", "assault")
	var per: Variant = a.get("perception")
	if per is Object and (per as Object).has_method("remember") and _player():
		var env: Script = load("res://scripts/ai/ai_env.gd") if ResourceLoader.exists("res://scripts/ai/ai_env.gd") else null
		var now: float = float(env.call("now")) if env and env.has_method("now") else Time.get_ticks_msec() / 1000.0
		(per as Object).call("remember", _player(), _player_pos(), now, true)
		var br: Variant = a.get("brain")
		if br is Object and (br as Object).has_method("_start_search"):
			(br as Object).set("target", _player())
			(br as Object).set("tpos", _player_pos())
			(br as Object).call("_start_search", now)   # walk to where the boss is, engage on sight
	if Game.has_method("set_objective_pos") and a is Node3D:
		Game.set_objective_pos(a)
	line("Nicky", "", "One left, boss! He's comin' to you.")
	_log("wave_last_man", {"name": cur_wave})


func _clear_all_bratva() -> void:
	for k: String in waves:
		for a: Variant in waves[k]:
			if is_instance_valid(a):
				(a as Node).queue_free()
		waves[k] = []


func _door_kick(pos: Vector3) -> void:
	var g: Node = game()
	if g and g.has_method("play_sfx"):
		g.call("play_sfx", "sfx_door_bang", pos, 3.0)
	_shake_at(pos, 0.3, 14.0)
	_log("announce", {"kind": "door_kick", "pos": [pos.x, pos.y, pos.z]})


## Player died and came back at the last checkpoint: restart the running wave (fresh men at their spots).
func _on_respawn() -> void:
	var now: int = Time.get_ticks_msec()
	if now - _last_respawn_ms < 500:
		return
	_last_respawn_ms = now
	deaths += 1
	if cur_wave == "" or not wave_spots.has(cur_wave) or busy:
		return
	if alive_in(cur_wave).is_empty():
		return   # wave already beaten: the story is between beats
	for a: Variant in waves.get(cur_wave, []):
		if is_instance_valid(a):
			(a as Node).queue_free()
	waves[cur_wave] = []
	_spawn_wave(cur_wave, wave_spots[cur_wave])
	for n: String in allies:
		var a: Node3D = allies[n] as Node3D
		if a and is_instance_valid(a) and _is_alive(a) and a.global_position.distance_to(_player_pos()) > 12.0:
			a.global_position = _player_pos() + Vector3(randf_range(-1.5, 1.5), 0.05, randf_range(-1.5, 1.5))
	_log("wave_reset", {"name": cur_wave})


func _on_event(kind: String, _data: Dictionary) -> void:
	if kind == "respawn":
		_on_respawn()


func _on_actor_died(_actor: Node, team: String) -> void:
	if team == "bratva":
		bratva_killed += 1


# ---------------------------------------------------------------- helpers

func _player_xf() -> Transform3D:
	var p: Node3D = _player()
	if p == null:
		return level.player_spawn
	var y: Variant = p.get("yaw")
	var yaw: float = float(y) if y != null else p.global_rotation.y
	return Transform3D(Basis(Vector3.UP, yaw), p.global_position + Vector3(0, 0.05, 0))


## Camera shake scaled by distance to the source (Player.shake_at).
func _shake_at(pos: Vector3, strength: float, radius: float) -> void:
	var p: Node = _player()
	if p and p.has_method("shake_at"):
		p.call("shake_at", pos, strength, radius)


func _area_of_player() -> String:
	return String(level.call("area_at", _player_pos()))


func _process(delta: float) -> void:
	if v1:
		super._process(delta)


func _set_stage(s: String) -> void:
	stage = s
	_log("stage", {"name": s, "stage": s})
	stage_changed.emit(s)


## Playthrough bot route for the v2 slice (Level.bot_route / bot_actions, read by scripts/test/playthrough_bot.gd).
func _bot_route() -> void:
	var r: Array[Vector3] = [
		Vector3(-16.6, 0, -19.0), Vector3(-16.3, 0, -16.8), Vector3(-14.6, 0, -16.2), Vector3(-12.6, 0, -16.1),
		Vector3(-12.0, 0, -13.4), Vector3(-8.0, 0, -13.6), Vector3(-6.0, 0, -14.3), Vector3(-6.0, 0, -16.3),
		Vector3(-5.0, 0, -18.9), Vector3(-0.5, 0, -21.2), Vector3(2.4, 0, -17.2), Vector3(3.3, 0, -19.0),
		Vector3(5.4, 0, -19.4), Vector3(5.6, 0, -21.0), Vector3(5.3, 0, -17.0), Vector3(5.2, 0, -10.2),
		Vector3(7.9, 0, -8.8),   # route C: the fire escape ladder (hold [F]) -> roofs section (its own bot_route)
	]
	level.set("bot_route", r)
	level.set("bot_actions", {
		2: {"hold": "d1", "timeout": 80.0, "crouch": true, "min_kill": 1.0},
		3: {"hold": "d2", "timeout": 80.0, "crouch": true, "min_kill": 1.0},
		8: {"hold": "kitchen", "timeout": 80.0, "crouch": true, "min_kill": 1.0},
		13: {"hold": "alley", "timeout": 80.0, "crouch": false, "min_kill": 1.0},
		16: {"interact": "route_c", "timeout": 60.0},
	})
