extends "res://scripts/test/playthrough_bot.gd"
## --test=section --section=roofs|safehouse: builds the level, Level.load_section(<section>), then the playthrough bot
## walks the section's bot_route (nav-pathed), fights, holds at the section's waves, presses [F] at interactables
## (bot_actions {"interact": id}) and follows into the next section (roofs -> safehouse). PASS when the player sits
## down at the safe house card table. Report: --report (default res://screens/section_<name>.json).
## Run: Godot --path . --test=section --section=roofs --nostory --audio-driver Dummy --headless

const KitS := preload("res://scripts/level/sections/kit.gd")

var director: Node = null
var section_name: String = "roofs"
var interact_t: float = -1.0
var alive_samples: int = 0
var max_active: int = 0
var max_shooting: int = 0
var section_times: Dictionary = {}
var _section_ready: bool = false


func _ready() -> void:
	var g: Node = get_node_or_null("/root/Game")
	var args: Dictionary = g.get("args") if g and g.get("args") is Dictionary else {}
	section_name = String(args.get("section", "roofs"))
	if not args.has("report"):
		args["report"] = ProjectSettings.globalize_path("res://screens/section_%s.json" % section_name)
	if not args.has("max_minutes"):
		args["max_minutes"] = "8"
	super._ready()
	g.connect("section_loaded", _on_section_loaded)
	g.connect("event_logged", _on_step_event)


func _wait_start() -> void:
	for i: int in 900:
		var lv: Node = get_tree().get_first_node_in_group("level")
		var p: Node = get_tree().get_first_node_in_group("player")
		if lv and p and lv.get("built") and lv.get("nav_baked"):
			level = lv
			player = p
			break
		await get_tree().physics_frame
	if level == null or player == null:
		print("[section] FAIL: no level/player")
		_write_report(false, "no level/player")
		get_tree().quit(1)
		return
	await get_tree().create_timer(0.5).timeout
	print("[section] loading ", section_name)
	await level.call("load_section", section_name)
	for i: int in 300:
		if _section_ready:
			break
		await get_tree().physics_frame
	progress_pos = player.global_position
	if game.get("args").has("navdebug"):
		_nav_debug()
		return
	started = true


## --navdebug: prints nav paths between consecutive bot route points and quits.
func _nav_debug() -> void:
	await get_tree().physics_frame
	var map_rid: RID = player.get_world_3d().navigation_map
	var route: Array = level.get("bot_route")
	for i: int in route.size() - 1:
		var a: Vector3 = route[i]
		var c: Vector3 = route[i + 1]
		var p: PackedVector3Array = NavigationServer3D.map_get_path(map_rid, a, c, true)
		var end: Vector3 = p[p.size() - 1] if p.size() > 0 else Vector3.INF
		print("[nav] %d->%d pts %d end %s goal %s closest(goal) %s gap %.2f" % [i, i + 1, p.size(), end, c,
			NavigationServer3D.map_get_closest_point(map_rid, c), end.distance_to(c)])
	var O := Vector3(200, 0, 0)
	for pr: Array in [[Vector3(4.7, -1.2, -77.0), Vector3(5.25, -2.8, -80.2)], [Vector3(5.25, -2.8, -80.2), Vector3(4.7, -4.4, -77.0)],
			[Vector3(4.7, -4.4, -77.0), Vector3(5.25, -6.0, -80.2)], [Vector3(5.25, -6.0, -80.2), Vector3(4.7, -7.6, -77.0)],
			[Vector3(4.7, -7.6, -77.0), Vector3(4.7, -10.8, -79.0)]]:
		var p2: PackedVector3Array = NavigationServer3D.map_get_path(map_rid, O + pr[0], O + pr[1], true)
		print("[nav] stair %s -> %s : %d pts, end %s, closest(from) %s" % [pr[0], pr[1], p2.size(), (p2[p2.size() - 1] - O) if p2.size() > 0 else Vector3.INF, NavigationServer3D.map_get_closest_point(map_rid, O + pr[0]) - O])
	var nm: NavigationMesh = (level.get("nav_region") as NavigationRegion3D).navigation_mesh
	var hist: Dictionary = {}
	for v: Vector3 in nm.get_vertices():
		var r: Vector3 = v - O
		if r.x > 3.0 and r.x < 6.5 and r.z < -75.5 and r.z > -83.0:
			var key: float = snappedf(r.y, 0.4)
			hist[key] = int(hist.get(key, 0)) + 1
	print("[nav] stairwell vertex heights: ", hist)
	print("[preload] ", JSON.stringify(KitS.record.keys()).left(200))
	for sp: Vector3 in [Vector3(5.1, -10.75, -78.7), Vector3(4.3, -10.75, -77.4)]:
		var pp: PackedVector3Array = NavigationServer3D.map_get_path(map_rid, O + sp, O + Vector3(4.7, -1.2, -77.0), true)
		print("[nav] g3 from %s closest %s -> pts %d end %s" % [sp, NavigationServer3D.map_get_closest_point(map_rid, O + sp) - O, pp.size(), (pp[pp.size() - 1] - O) if pp.size() > 0 else Vector3.INF])
	var space := player.get_world_3d().direct_space_state
	for y0: float in [-1.0, -2.0, -3.0, -4.0, -5.0]:
		var q := PhysicsRayQueryParameters3D.create(O + Vector3(4.7, y0 + 0.9, -77.0), O + Vector3(4.7, y0 - 0.9, -77.0), 1)
		var h: Dictionary = space.intersect_ray(q)
		print("[nav] ray at y %.1f: %s" % [y0, [h.get("position", Vector3.INF) - O, (h.get("collider") as Node).get_path() if h.has("collider") else ""]])
	get_tree().quit(0)


func _on_section_loaded(name: String) -> void:
	director = level.get_node_or_null("Section") if level else get_tree().get_first_node_in_group("level").get_node_or_null("Section")
	section_times[name] = snappedf(game_t, 0.1)
	print("[section] t=%.0fs section %s loaded" % [game_t, name])
	wp = 0
	path = PackedVector3Array()
	hold_active = false
	interact_t = -1.0
	detour = Vector3.INF
	last_known.clear()
	if player:
		progress_pos = player.global_position
	if director and director.has_signal("sat_down"):
		director.connect("sat_down", func() -> void:
			finished_ok = true
			_end("sat down at the safe house table"))
	_section_ready = true


func _on_step_event(kind: String, data: Dictionary) -> void:
	if kind == "section_step":
		(m["stage_times"] as Dictionary)[String(data.get("step", ""))] = snappedf(game_t, 0.1)
		print("[section] t=%.0fs step %s" % [game_t, data.get("step", "")])


func _physics_process(delta: float) -> void:
	if not started or done:
		return
	if director == null or not is_instance_valid(director) or bool(level.get_meta("section_loading", false)):
		player.set("bot_input", {"move": Vector2.ZERO, "look_at": null, "fire": false})
		game_t += delta
		return
	if director.has_method("bot_busy") and bool(director.call("bot_busy")):
		game_t += delta
		var bi: Dictionary = {"move": Vector2.ZERO, "look_at": null, "fire": false}
		# airborne in the window jump: keep shooting what we see (the bot still aims)
		var eye: Vector3 = player.global_position + Vector3(0, EYE, 0)
		_pick_target(eye)
		if target:
			_combat(delta, eye, bi, target, true)
		player.set("bot_input", bi)
		return
	var alive_list: Array = director.call("all_alive_bratva")
	var alive: int = alive_list.size()
	max_active = maxi(max_active, alive)
	if int(game_t * 60.0) % 600 == 0 and alive > 0:
		var where: Array = []
		for a: Variant in alive_list:
			if a is Node3D:
				var st: Variant = (a as Node).get("state")
				where.append("%s %s" % [((a as Node3D).global_position - Vector3(200, 0, 0)).snapped(Vector3.ONE * 0.1), st])
		print("[section] t=%ds enemies: %s" % [int(game_t), where])
	super._physics_process(delta)


## Section actions: {"interact": id} presses [F] there; holds read the director's waves.
func _movement(delta: float, fighting: bool, bi: Dictionary) -> Vector3:
	var route: Array = level.get("bot_route")
	var actions: Dictionary = level.get("bot_actions")
	if wp < route.size() and actions.has(wp) and (actions[wp] as Dictionary).has("interact"):
		var goal: Vector3 = route[wp]
		var pos: Vector3 = player.global_position
		if Vector2(pos.x - goal.x, pos.z - goal.z).length() < 0.8 or interact_t >= 0.0:
			if fighting:
				return Vector3.INF
			if interact_t < 0.0:
				interact_t = 0.0
				var id: String = String((actions[wp] as Dictionary)["interact"])
				var ok: bool = bool(director.call("bot_interact", id))
				print("[section] t=%.0fs interact %s -> %s" % [game_t, id, ok])
			interact_t += delta
			if interact_t > float((actions[wp] as Dictionary).get("timeout", 5.0)) or not _interact_pending():
				interact_t = -1.0
				wp += 1
				path = PackedVector3Array()
			return Vector3.INF
	if wp >= route.size():
		return Vector3.INF
	return super._movement(delta, fighting, bi)


func _interact_pending() -> bool:
	var actions: Dictionary = level.get("bot_actions")
	if not actions.has(wp):
		return false
	var id: String = String((actions[wp] as Dictionary).get("interact", ""))
	var its: Dictionary = director.get("interacts") if director.get("interacts") is Dictionary else {}
	var it: Node = its.get(id)
	# pending while the interactable is still enabled (could not fire yet) and short of 1.5 s
	return it != null and bool(it.get("enabled")) and interact_t < 1.5


func _hold_done(act: Dictionary, _story: Node) -> bool:
	if director == null:
		return true
	var wn: String = String(act.get("hold", ""))
	var waves: Dictionary = director.get("waves")
	if not waves.has(wn):
		return false
	var total: int = (waves[wn] as Array).size()
	var alive: int = (director.call("alive_in", wn) as Array).size()
	return total == 0 or 1.0 - float(alive) / float(total) >= float(act.get("min_kill", 1.0)) - 0.001


func _near_pickup(_pos: Vector3, _goal: Vector3) -> Node3D:
	return null


func _write_report(fin: bool, reason: String) -> bool:
	var st: Dictionary = game.get("stats") if game and game.get("stats") is Dictionary else {}
	var flags: Dictionary = {}
	var sv: Variant = game.get("save") if game else null
	if sv is Dictionary and (sv as Dictionary).get("m1") is Dictionary:
		flags = (sv as Dictionary)["m1"]
	var res := {
		"section": section_name, "finished": fin, "reason": reason, "game_time_s": snappedf(game_t, 0.1),
		"kills": int(st.get("kills", 0)), "deaths": m["deaths"], "shots": int(st.get("shots", 0)), "hits": int(st.get("hits", 0)),
		"enemy_shots_at_player": m["enemy_shots_at_player"], "wallbang_hits": m["wallbang_hits"],
		"damage_taken": snappedf(float(st.get("damage_taken", 0.0)), 0.1), "max_active_enemies": max_active,
		"waypoints_skipped": m["waypoints_skipped"], "steps": m["stage_times"], "sections": section_times, "flags": flags,
	}
	var checks := {
		"reached_safehouse_and_sat": fin,
		"max_3_active_enemies": max_active <= 3,
		"no_waypoint_skipped": int(m["waypoints_skipped"]) == 0,
	}
	if section_name == "roofs":
		checks["window_jump"] = (m["stage_times"] as Dictionary).has("C4_apartment")
		checks["enemies_fought"] = int(st.get("kills", 0)) >= 6
		checks["civilians_ok"] = bool(flags.get("civilians_ok", true))
	res["checks"] = checks
	var all_ok: bool = true
	for k2: String in checks:
		print("[section] %s %s" % ["PASS" if checks[k2] else "FAIL", k2])
		all_ok = all_ok and bool(checks[k2])
	res["pass"] = all_ok
	DirAccess.make_dir_recursive_absolute(report_path.get_base_dir())
	var f := FileAccess.open(report_path, FileAccess.WRITE)
	if f:
		f.store_string(JSON.stringify(res, "  "))
		f.close()
	print("[section] report ", JSON.stringify(res))
	print("[section] RESULT %s" % ("PASS" if all_ok else "FAIL"))
	return all_ok
