extends Node
## Story script for the level: intro card, sit-down chatter, the storm, waves per area,
## ally deaths, objectives, checkpoint, finish condition. Talks to Game only dynamically.

signal stage_changed(stage: String)

var level: Node3D
var stage: String = "none"
var waves: Dictionary = {}          # name -> Array[Node]
var allies: Dictionary = {}         # "Sal"/"Frankie"/"Nicky" -> Node
var morelli: Array[Node3D] = []     # seated figures before the storm
var finished: bool = false
var street_total: int = 0
var _poll: float = 0.0
var _intro_layer: CanvasLayer
var _ally_dead: Dictionary = {}
var _area: String = ""


func setup(p_level: Node3D) -> void:
	level = p_level


func game() -> Node:
	return get_node_or_null("/root/Game")


func arg(key: String, def: String = "") -> String:
	var g: Node = game()
	if g and g.get("args") is Dictionary:
		return String((g.get("args") as Dictionary).get(key, def))
	return def


func say(speaker: String, text: String, dur: float = 3.0, voice: String = "") -> void:
	var g: Node = game()
	if g == null:
		return
	if voice != "" and level.call("manifest_has", voice):
		var vt: String = String(level.call("voice_text", voice))
		if vt != "":
			text = vt
	if g.has_signal("subtitle"):
		g.emit_signal("subtitle", speaker, text, dur)
	if voice != "" and level.call("manifest_has", voice) and g.has_method("play_voice"):
		var who: Node3D = allies.get(speaker) as Node3D
		var pos: Vector3 = who.global_position if who and is_instance_valid(who) else _player_pos()
		g.call("play_voice", voice, pos)
	_log("subtitle", {"speaker": speaker, "text": text})


func objective(text: String) -> void:
	var g: Node = game()
	if g and g.has_signal("objective_changed"):
		g.emit_signal("objective_changed", text)
	_log("objective", {"text": text})


func _log(kind: String, data: Dictionary) -> void:
	var g: Node = game()
	if g and g.has_method("log_event"):
		g.call("log_event", kind, data)


func _set_stage(s: String) -> void:
	stage = s
	_log("stage", {"stage": s})
	stage_changed.emit(s)


func wait(t: float) -> void:
	await get_tree().create_timer(t, false).timeout


func _player() -> Node3D:
	var g: Node = game()
	if g and g.get("player") is Node3D and is_instance_valid(g.get("player")):
		return g.get("player")
	var p: Node = get_tree().get_first_node_in_group("player")
	return p as Node3D


func _player_pos() -> Vector3:
	var p: Node3D = _player()
	return p.global_position if p else level.player_spawn.origin


# ---------------------------------------------------------------- timeline

## Full run: intro card, chatter, storm. `quick` skips the card (tests).
func start(quick: bool = false) -> void:
	_set_stage("intro")
	_spawn_cast()
	var hud: Node = get_tree().root.find_child("HUD", true, false)
	if quick or arg("nointro") != "":
		await wait(0.2)
	elif hud and hud.has_method("show_intro"):
		# main.gd already shows the intro card via the HUD; just give it time and add the boss's voice
		var g: Node = game()
		if g and g.has_method("play_voice") and level.call("manifest_has", "vo_boss_intro"):
			g.call("play_voice", "vo_boss_intro", level.player_spawn.origin + Vector3(0, 1.6, 0))
		await wait(6.0)
	else:
		await _intro_card()
	_set_stage("table")
	objective("Hear Morelli out")
	say("Carlo Morelli", "Vito. My father sends his respects. Taylor Street was always yours.", 3.2, "vo_morelli_1")
	await wait(2.2)
	say("Sal", "Boss... two black trucks just pulled up outside.", 2.4, "vo_sal_trucks")
	await wait(1.8)
	say("Carlo Morelli", "Russians? Here? Vito, I swear on my mother -", 2.0, "vo_morelli_2")
	await wait(1.4)
	trigger_storm()


func _intro_card() -> void:
	_intro_layer = CanvasLayer.new()
	_intro_layer.layer = 95
	add_child(_intro_layer)
	var bg := ColorRect.new()
	bg.color = Color(0, 0, 0, 1)
	bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	_intro_layer.add_child(bg)
	var lab := Label.new()
	lab.set_anchors_preset(Control.PRESET_FULL_RECT)
	lab.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	lab.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	lab.add_theme_font_size_override("font_size", 40)
	lab.add_theme_color_override("font_color", Color(0.9, 0.86, 0.78))
	lab.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_intro_layer.add_child(lab)
	var g: Node = game()
	if g and g.has_method("play_voice") and level.call("manifest_has", "vo_boss_intro"):
		g.call("play_voice", "vo_boss_intro", level.player_spawn.origin + Vector3(0, 1.6, 0))
	for line: String in ["CHICAGO — DECEMBER 1994", "CHICAGO — DECEMBER 1994\nTrattoria Sorrento, Taylor Street"]:
		lab.text = line
		var start_chars: int = 0 if line.find("\n") < 0 else line.find("\n") + 1
		lab.visible_characters = start_chars
		while lab.visible_characters < line.length():
			lab.visible_characters += 1
			await wait(0.055)
		await wait(1.1)
	var tw := create_tween()
	tw.tween_property(bg, "color:a", 0.0, 1.8)
	tw.parallel().tween_property(lab, "modulate:a", 0.0, 1.2)
	await tw.finished
	_intro_layer.queue_free()


func _spawn_cast() -> void:
	# bodyguards stand in the back room; the Morelli men sit at the table (figures until the storm)
	var ally_spawns := {"Sal": [Vector3(-12.6, 0, -16.2), "tommy"], "Frankie": [Vector3(-9.0, 0, -21.4), "shotgun"], "Nicky": [Vector3(-17.2, 0, -20.6), "m1911"]}
	for n: String in ally_spawns:
		var a: Node = level.call("spawn_actor", "crew", ally_spawns[n][0], ally_spawns[n][1], "guard", n)
		allies[n] = a
	for p: Array in [[Vector3(-9.0, 0, -19.0), -PI * 0.5], [Vector3(-10.8, 0, -19.95), 0.0], [Vector3(-10.8, 0, -18.05), PI]]:
		morelli.append(level.call("figure", p[0], p[1], true, Color(0.09, 0.09, 0.1)))


func trigger_storm() -> void:
	if stage in ["storm", "dining", "kitchen", "alley", "street", "exit"]:
		return
	_set_stage("storm")
	level.call("shatter_front_windows")
	say("Sal", "DOWN! GET DOWN!", 2.0, "vo_crew_get_down")
	# Morelli men turn into fighters (crew holders) when the AI exists
	for f: Node3D in morelli:
		if is_instance_valid(f):
			var pos: Vector3 = f.global_position
			f.queue_free()
			if level.call("has_actor_class"):
				level.call("spawn_actor", "crew", pos + Vector3(0, 0, 0.6 if pos.z > -19.0 else -0.6), "m1911", "holder", "Morelli")
	morelli.clear()
	var spots: Array = [[Vector3(-15.0, 0, -4.2), "ak", "assault"], [Vector3(-12.0, 0, -4.0), "ak", "assault"],
		[Vector3(-9.0, 0, -3.6), "shotgun", "assault"], [Vector3(-5.0, 0, -4.2), "ak", "flanker"], [Vector3(-2.2, 0, -4.4), "ak", "holder"]]
	_spawn_wave("dining", spots)
	for n: String in allies:
		_escort(n, Vector3(-11.0, 0, -12.2))
	await wait(1.2)
	_set_stage("dining")
	objective("Get out through the kitchen")
	say("Frankie", "Boss! The kitchen - we go out the back!", 2.6, "vo_crew_kitchen")
	_sal_timer()


func _sal_timer() -> void:
	await wait(22.0)
	_kill_ally("Sal", "Frankie", "Sal! SAL! ...He's gone, boss.", "vo_crew_sal_down")


func _spawn_wave(name: String, spots: Array) -> void:
	var list: Array = waves.get(name, [])
	for s: Array in spots:
		var a: Node = level.call("spawn_actor", "bratva", s[0], s[1], s[2], "")
		if a:
			list.append(a)
	waves[name] = list
	_log("wave", {"name": name, "count": list.size()})


func _escort(n: String, pos: Vector3) -> void:
	var a: Node = allies.get(n)
	if a == null or not is_instance_valid(a):
		return
	var p: Node3D = _player()
	if p and a.has_method("set_escort_target"):
		a.call("set_escort_target", p)
	if a.has_method("escort_to"):
		a.call("escort_to", pos)


func _kill_ally(n: String, speaker: String, line: String, voice: String = "") -> void:
	if _ally_dead.get(n, false):
		return
	var a: Node = allies.get(n)
	_ally_dead[n] = true
	if a and is_instance_valid(a) and _is_alive(a):
		if a.has_method("kill_scripted"):
			a.call("kill_scripted")
		elif a.has_method("take_damage") and ResourceLoader.exists("res://scripts/combat/damage_info.gd"):
			var di: RefCounted = load("res://scripts/combat/damage_info.gd").new()
			di.set("amount", 9999.0)
			di.set("point", (a as Node3D).global_position + Vector3(0, 1.4, 0))
			a.call("take_damage", di)
	_log("ally_death", {"name": n})
	if line != "":
		say(speaker, line, 3.0, voice)


func _is_alive(a: Node) -> bool:
	if a == null or not is_instance_valid(a) or a.is_queued_for_deletion():
		return false
	if a.has_meta("placeholder"):
		return false
	var h: Variant = a.get("health")
	if h != null and float(h) <= 0.0:
		return false
	var st: Variant = a.get("state")
	if st != null and String(st) == "dead":
		return false
	return true


func alive_in(name: String) -> Array:
	var out: Array = []
	for a: Variant in waves.get(name, []):
		if is_instance_valid(a) and _is_alive(a as Node):
			out.append(a)
	return out


func all_alive_bratva() -> Array:
	var out: Array = []
	for k: String in waves:
		out.append_array(alive_in(k))
	return out


# ---------------------------------------------------------------- area progression

func _process(delta: float) -> void:
	_poll -= delta
	if _poll > 0.0 or finished:
		return
	_poll = 0.2
	var p: Node3D = _player()
	if p == null:
		return
	var pos: Vector3 = p.global_position
	var area: String = String(level.call("area_at", pos))
	if area != _area:
		_area = area
		_on_area(area, pos)
	if stage in ["alley", "kitchen"] and pos.x > 4.2 and pos.z > -9.0 and not waves.has("street"):
		_start_street()
	# Sal dies early if he is badly hurt
	var sal: Node = allies.get("Sal")
	if stage == "dining" and sal and _is_alive(sal) and sal.get("health") != null and float(sal.get("health")) < 35.0:
		_kill_ally("Sal", "Frankie", "Sal's hit! Sal!", "vo_crew_sal_down")
	if stage == "street" or stage == "exit":
		_check_finish(pos)


func _on_area(area: String, _pos: Vector3) -> void:
	match area:
		"kitchen":
			if not waves.has("kitchen") and stage in ["dining", "storm"]:
				_set_stage("kitchen")
				objective("Clear the kitchen")
				_spawn_wave("kitchen", [[Vector3(6.0, 0, -19.4), "ak", "assault"], [Vector3(6.8, 0, -18.4), "shotgun", "assault"], [Vector3(7.4, 0, -20.4), "ak", "flanker"]])
				say("Nicky", "They're coming in the back door!", 2.5, "vo_nicky_backdoor")
				for n: String in allies:
					_escort(n, Vector3(-1.5, 0, -20.8))
		"alley":
			if not waves.has("alley"):
				_set_stage("alley")
				level.call("set_checkpoint", Transform3D(Basis(Vector3.UP, PI), Vector3(5.4, 0.05, -20.6)))
				objective("Fight through the alley to the street")
				_spawn_wave("alley", [[Vector3(6.0, 0, -9.0), "ak", "assault"], [Vector3(7.6, 0, -6.2), "ak", "holder"],
					[Vector3(5.2, 0, -5.0), "shotgun", "assault"], [Vector3(8.0, 0, -11.8), "ak", "flanker"],
					[Vector3(8.3, 3.05, -10.0), "ak", "holder"]])
				for n: String in allies:
					_escort(n, Vector3(7.6, 0, -17.5))
				_frankie_timer()
		"street":
			if not waves.has("street"):
				_start_street()
			if stage != "street" and stage != "exit":
				_set_stage("street")
				objective("Get to the car at the end of the street")


func _frankie_timer() -> void:
	await wait(7.0)
	_kill_ally("Sal", "", "")
	_kill_ally("Frankie", "Nicky", "Frankie's down! Keep moving, boss!", "vo_crew_frankie_gone")


func _start_street() -> void:
	if waves.has("street"):
		return
	_spawn_wave("street", [[Vector3(15.0, 0, 4.0), "ak", "holder"], [Vector3(15.0, 0, 6.6), "ak", "assault"],
		[Vector3(20.6, 0, 9.0), "ak", "holder"], [Vector3(21.4, 0, 11.4), "shotgun", "assault"],
		[Vector3(24.6, 0, 2.2), "ak", "flanker"], [Vector3(12.2, 0, 11.4), "ak", "assault"]])
	street_total = waves["street"].size()
	for n: String in allies:
		_escort(n, Vector3(4.9, 0, -6.0))
	_street_events()


func _street_events() -> void:
	await wait(4.0)
	say("Nicky", "Trucks across the road - stay low, boss!", 2.4, "vo_nicky_trucks")
	await wait(6.0)
	level.call("start_driving_suv")
	await wait(8.0)
	_kill_ally("Frankie", "", "")
	_kill_ally("Nicky", "Nicky", "It's just you now, boss...")


func on_suv_arrived(pos: Vector3) -> void:
	_spawn_wave("street", [[pos + Vector3(0.5, 0, -2.0), "ak", "assault"], [pos + Vector3(-1.0, 0, -2.2), "ak", "flanker"]])
	street_total = waves["street"].size()
	say("Driver", "Boss! Over here! Move it!", 2.5, "vo_crew_car_back")


func _check_finish(pos: Vector3) -> void:
	var car: Vector3 = level.call("getaway_position")
	if Vector2(pos.x - car.x, pos.z - car.z).length() > 4.5:
		return
	var alive: Array = alive_in("street")
	var near: int = 0
	for a: Node in alive:
		if (a as Node3D).global_position.distance_to(car) < 14.0:
			near += 1
	var killed_frac: float = 1.0 - float(alive.size()) / float(max(1, street_total))
	if near == 0 or killed_frac >= 0.75:
		finished = true
		_set_stage("done")
		objective("Get in the car")
		say("Driver", "Go, go, go!", 2.0, "vo_driver_go")
		_log("level_finished", {"success": true})
		var g: Node = game()
		if g and g.has_signal("level_finished"):
			g.emit_signal("level_finished", true)
	elif stage != "exit":
		_set_stage("exit")
		objective("Clear the shooters near the car")
