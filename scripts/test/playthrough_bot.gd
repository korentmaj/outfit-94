extends Node
## --test=playthrough: drives Player.bot_input along Level.bot_route (nav-pathed between waypoints),
## fights like a slow human (reaction delay, aim error, bursts), uses cover markers, reloads, picks up
## pickups, shoots through thin walls at known enemies. Writes a JSON report and prints PASS/FAIL.
## Args: --report=<abs path> (default res://screens/playthrough.json), --timescale=<1..3> (default 1),
##       --bot_damage_mult=<f> (default 0.5), --max_minutes=<f> (default 12),
##       --bot_mode=careful|careless (careless: never crouches or takes cover, stands in the open, slower to react),
##       --skip_cutscenes (holds the cutscene skip: tests that ESC skips a whole sequence), --force_death=<beat>
##       (comma list; kills the player once 4 s after each of those beats starts: tests checkpoint respawn + wave reset).
## Every beat (stage, beat, section step, objective, cutscene, checkpoint, death, respawn) goes into report["beats"]
## with its game time; gaps > 8 s with no objective change, kill, line or cutscene go into report["dead_time"].

const EYE := 1.6
const SIGHT_RANGE := 55.0
const PENETRABLE := ["glass", "fabric", "drywall", "wood", "car_body", "metal_thin"]
const COVER_STATES := ["in_cover", "peek_shoot", "suppress"]

var level: Node3D
var player: Node3D
var game: Node
var report_path: String = ""
var max_game_s: float = 720.0
var damage_mult: float = 0.5
var game_t: float = 0.0
var started: bool = false
var done: bool = false
var finished_ok: bool = false

# route following
var wp: int = 0
var path: PackedVector3Array = PackedVector3Array()
var path_i: int = 0
var repath_t: float = 0.0
var hold_t: float = -1.0
var hold_active: bool = false
var progress_pos: Vector3 = Vector3.ZERO
var stuck_t: float = 0.0
var unstick_t: float = 0.0
var unstick_dir: Vector3 = Vector3.ZERO
var detour: Vector3 = Vector3.INF
var cover_goal: Node3D = null
var cover_until: float = 0.0
var advance_until: float = 0.0

# combat
var target: Node3D = null
var target_seen_at: float = -1.0
var aim_err: Vector3 = Vector3.ZERO
var burst_on: bool = false
var burst_t: float = 0.0
var last_known: Dictionary = {}     # actor -> [pos, time]
var wallbang_target: Node3D = null
var wallbang_t: float = 0.0
var reload_pulse: bool = false
var no_enemy_t: float = 0.0
var dmg_from: Vector3 = Vector3.ZERO
var dmg_t: float = -100.0
var hold_dmg: float = 0.0

# metrics
var m := {
	"deaths": 0, "wallbang_hits": 0, "pickups": 0, "ammo_pickups": 0, "enemy_shots": 0, "enemy_shots_at_player": 0,
	"enemy_cover_samples": 0, "enemy_samples": 0, "ally_deaths": 0, "bot_shots_wallbang_attempts": 0,
	"waypoints_skipped": 0, "stage_times": {},
}
var sample_t: float = 0.0
var _heal_back: bool = false
# v2 sections (route C): Level/Section is the sec_dir of holds + interactables after Level.load_section
var sec_dir: Node = null
var sec_interact_t: float = -1.0
var sec_times: Dictionary = {}
var careless: bool = false
var _dead_since: float = -1.0
var skip_cs: bool = false
var force_death: String = ""
var _forced_beats: Dictionary = {}
var beats: Array = []
var _last_activity_t: float = 0.0
var _last_activity: String = "start"
var dead_time: Array = []
var _last_beat: String = ""


func _ready() -> void:
	game = get_node_or_null("/root/Game")
	var args: Dictionary = game.get("args") if game and game.get("args") is Dictionary else {}
	report_path = String(args.get("report", ProjectSettings.globalize_path("res://screens/playthrough.json")))
	max_game_s = float(args.get("max_minutes", "12")) * 60.0
	damage_mult = float(args.get("bot_damage_mult", "0.5"))
	careless = str(args.get("bot_mode", "careful")) == "careless"
	skip_cs = args.has("skip_cutscenes")
	force_death = str(args.get("force_death", ""))
	Engine.time_scale = clampf(float(args.get("timescale", "1")), 0.1, 3.0)
	if game and game.get("settings") is Dictionary:
		(game.get("settings") as Dictionary)["bot_damage_mult"] = damage_mult
	if game:
		if game.has_signal("event_logged"):
			game.connect("event_logged", _on_event)
		game.connect("shot_fired", _on_shot)
		game.connect("level_finished", _on_finished)
		game.connect("player_damaged", _on_player_damaged)
		game.connect("actor_died", _on_actor_died)
		if game.has_signal("section_loaded") and get_script().resource_path.ends_with("playthrough_bot.gd"):
			game.connect("section_loaded", _on_section)
	# heal back damage if the Player does not apply bot_damage_mult itself
	var src: String = FileAccess.get_file_as_string("res://scripts/player/player.gd")
	_heal_back = not src.contains("bot_damage_mult") and damage_mult < 1.0
	_wait_start.call_deferred()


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
		print("[bot] FAIL: no level or player (level=%s player=%s)" % [level, player])
		_write_report(false, "no level/player")
		get_tree().quit(1)
		return
	var story: Node = level.get("story")
	if story:
		story.connect("stage_changed", _on_stage)
	progress_pos = player.global_position
	started = true
	print("[bot] start, timescale %.1f, damage mult %.2f (heal-back %s)" % [Engine.time_scale, damage_mult, _heal_back])


# ---------------------------------------------------------------- events

## Beat log: what happened when. Activity = something the player sees or does (objective, line, kill, cutscene).
func _beat(kind: String, what: String) -> void:
	var idle: float = game_t - _last_activity_t
	if idle > 8.0 and started:
		dead_time.append({"from": snappedf(_last_activity_t, 0.1), "to": snappedf(game_t, 0.1), "s": snappedf(idle, 0.1),
			"after": _last_activity, "before": kind + ":" + what})
	_last_activity_t = game_t
	_last_activity = kind + ":" + what
	beats.append([snappedf(game_t, 0.1), kind, what])


func _on_event(kind: String, data: Dictionary) -> void:
	match kind:
		"objective":
			_beat("objective", str(data.get("text", "")))
		"subtitle", "say":
			_beat("line", "%s: %s" % [data.get("speaker", ""), str(data.get("text", "")).left(48)])
		"cutscene_start", "cutscene_skip", "checkpoint_id":
			_beat(kind, str(data.get("id", "")))
		"checkpoint":
			if data.has("id"):
				_beat("checkpoint", str(data["id"]))
		"respawn":
			_beat("respawn", str(data.get("checkpoint", "")))
		"wave_reset", "wave", "section_step", "hint", "wave_straggler_hunt", "wave_straggler_gone", "wave_last_man":
			_beat(kind, str(data.get("name", data.get("step", data.get("id", "")))))
		"wallbang":
			m["wallbang_hits"] += 1
		"pickup":
			m["pickups"] += 1
			if String(data.get("kind", "")).begins_with("ammo"):
				m["ammo_pickups"] += 1
		"ally_death":
			pass


func _on_shot(shooter: Node, _pos: Vector3, _loud: bool) -> void:
	if shooter == null or not is_instance_valid(shooter) or not shooter.is_in_group("bratva"):
		return
	m["enemy_shots"] += 1
	if player and shooter.has_method("yaw_error"):
		var err: float = abs(float(shooter.call("yaw_error", player.global_position)))
		if err < deg_to_rad(20.0):
			m["enemy_shots_at_player"] += 1
	elif player and (shooter as Node3D).global_position.distance_to(player.global_position) < 40.0:
		m["enemy_shots_at_player"] += 1


func _on_actor_died(actor: Node, team: String) -> void:
	if team == "crew" and actor != player:
		m["ally_deaths"] += 1
	if team == "bratva":
		_beat("kill", str(actor.name) if is_instance_valid(actor) else "")
	last_known.erase(actor)


func _on_player_damaged(amount: float, from: Vector3) -> void:
	dmg_from = from
	dmg_t = game_t
	if hold_active:
		hold_dmg += amount
	if _heal_back and player and not bool(player.get("is_dead")):
		var hb: float = amount * (1.0 - damage_mult)
		player.set("health", min(float(player.get("max_health")), float(player.get("health")) + hb))


func _on_finished(success: bool) -> void:
	if success and not done:
		finished_ok = true
		_end("level finished")


## A new section (roofs, safehouse): follow its bot_route from the start, its sec_dir owns holds + interacts.
func _on_section(name: String) -> void:
	sec_dir = level.get_node_or_null("Section") if level else null
	sec_times[name] = snappedf(game_t, 0.1)
	(m["stage_times"] as Dictionary)["section_" + name] = snappedf(game_t, 0.1)
	print("[bot] t=%.0fs section %s loaded" % [game_t, name])
	wp = 0
	path = PackedVector3Array()
	hold_active = false
	sec_interact_t = -1.0
	detour = Vector3.INF
	last_known.clear()
	if player:
		progress_pos = player.global_position
	stuck_t = 0.0


func _on_stage(s: String) -> void:
	(m["stage_times"] as Dictionary)[s] = snappedf(game_t, 0.1)
	_beat("stage", s)
	print("[bot] t=%.0fs stage %s" % [game_t, s])


# ---------------------------------------------------------------- main loop

func _physics_process(delta: float) -> void:
	if not started or done:
		return
	game_t += delta
	if game_t > max_game_s:
		_end("timeout")
		return
	var story_b: Node = level.get("story")
	var bt: String = str(story_b.get("beat")) if story_b and story_b.get("beat") != null else ""
	if bt != _last_beat:
		_last_beat = bt
		_beat("beat", bt)
		if bt != "" and bt in force_death.split(",") and not _forced_beats.has(bt):
			_forced_beats[bt] = true
			_force_kill.call_deferred()
	if skip_cs and story_b and story_b.get("cs") is Node:
		var csn: Node = story_b.get("cs")
		if bool(csn.get("active")) and csn.has_method("skip") and not bool(csn.call("is_skipped")):
			csn.call("skip")
	# v2 story: cutscenes and choice menus lock the player; wait (no stuck/skip counting meanwhile)
	var story_node: Node = level.get("story")
	var dir_busy: bool = sec_dir != null and is_instance_valid(sec_dir) and sec_dir.has_method("bot_busy") and bool(sec_dir.call("bot_busy"))
	if (story_node and bool(story_node.get("busy"))) or bool(level.get_meta("section_loading", false)) \
			or not player.is_physics_processing() or dir_busy:
		progress_pos = player.global_position
		stuck_t = 0.0
		var bw: Dictionary = {"move": Vector2.ZERO, "look_at": null, "fire": false}
		if dir_busy:   # window jump: keep shooting what we see
			var e2: Vector3 = player.global_position + Vector3(0, EYE, 0)
			_pick_target(e2)
			if target:
				_combat(delta, e2, bw, target, true)
		player.set("bot_input", bw)
		return
	if bool(player.get("is_dead")):
		# the real path: Player._die -> Game.respawn_at_checkpoint (fade, checkpoint, player_respawned -> wave reset).
		# Only if that never comes (no checkpoint yet) the bot uses Level.respawn_player.
		if _dead_since < 0.0:
			_dead_since = game_t
			m["deaths"] += 1
			_beat("death", _last_beat)
			print("[bot] t=%.0fs died (beat %s), waiting for the checkpoint respawn" % [game_t, _last_beat])
		if game_t - _dead_since > 4.0:
			print("[bot] t=%.0fs no checkpoint respawn after 4 s: Level.respawn_player" % game_t)
			m["fallback_respawns"] = int(m.get("fallback_respawns", 0)) + 1
			level.call("respawn_player", player)
		return
	if _dead_since >= 0.0:
		print("[bot] t=%.0fs back at %s after %.1f s" % [game_t, player.global_position, game_t - _dead_since])
		_dead_since = -1.0
		path = PackedVector3Array()
		hold_active = false
		cover_goal = null
		# resume from the route point nearest the respawn position
		wp = _nearest_wp(player.global_position)
		return
	_sample_enemies(delta)
	if fmod(game_t, 10.0) < delta:
		var pp: Vector3 = player.global_position
		print("[bot] t=%.0f pos=(%.1f,%.1f,%.1f) wp=%d hold=%s(%.0f) target=%s wb=%s cover=%s detour=%s hp=%.0f path=%d/%d alive=%d" % [game_t, pp.x, pp.y, pp.z, wp, hold_active, hold_t,
			target.name if target else "-", wallbang_target.name if wallbang_target else "-", cover_goal.global_position if cover_goal else "-",
			detour if detour != Vector3.INF else "-", float(player.get("health")), path_i, path.size(), (_holds().call("all_alive_bratva") as Array).size()])
		for e: Variant in (_holds().call("all_alive_bratva") as Array):
			if is_instance_valid(e) and e is Node3D:
				var ep: Vector3 = (e as Node3D).global_position
				print("[bot]    enemy %s role=%s state=%s pos=(%.1f,%.1f,%.1f) d=%.1f" % [(e as Node).name, e.get("role"), e.get("state"), ep.x, ep.y, ep.z, ep.distance_to(pp)])
	var bi: Dictionary = {"move": Vector2.ZERO, "look_at": null, "fire": false, "ads": false, "crouch": false,
		"lean": 0.0, "reload": false, "switch": 0, "sprint": false}
	var eye: Vector3 = player.global_position + Vector3(0, EYE, 0)
	_pick_target(eye)
	var fighting: bool = target != null
	if fighting:
		no_enemy_t = 0.0
	else:
		no_enemy_t += delta
	# ---- aim + fire
	if fighting:
		_combat(delta, eye, bi, target, true)
	elif wallbang_target != null:
		_combat(delta, eye, bi, wallbang_target, false)
	else:
		burst_on = false
		# under fire from somewhere unseen: turn toward it like a human would
		if game_t - dmg_t < 1.5:
			bi["look_at"] = dmg_from + Vector3(0, 1.2, 0)
	# ---- reload
	var w: Node = player.get("weapon")
	if w:
		var mag: int = int(w.call("mag"))
		var cap: int = 30
		var d: Variant = w.call("data")
		if d is Object and d.get("mag_size") != null:
			cap = int(d.get("mag_size"))
		if mag == 0 or (not fighting and mag < int(cap * 0.4) and int(w.call("reserve")) > 0):
			reload_pulse = not reload_pulse
			bi["reload"] = reload_pulse
			if mag == 0:
				bi["fire"] = false
		if mag == 0 and int(w.call("reserve")) == 0 and int(w.get("current")) == 0:
			bi["switch"] = 2
	# ---- movement
	var move_to: Vector3 = _movement(delta, fighting, bi)
	if move_to != Vector3.INF:
		var d3: Vector3 = move_to - player.global_position
		d3.y = 0.0
		if d3.length() > 0.15:
			var dir: Vector3 = d3.normalized()
			if unstick_t > 0.0:
				unstick_t -= delta
				dir = (dir + unstick_dir).normalized()
			var yaw: float = float(player.get("yaw"))
			var fwd := Vector3(-sin(yaw), 0, -cos(yaw))
			var right := Vector3(cos(yaw), 0, -sin(yaw))
			bi["move"] = Vector2(dir.dot(right), -dir.dot(fwd)).limit_length(1.0)
			bi["sprint"] = not fighting and not bool(bi["crouch"]) and d3.length() > 4.0
			if bi["look_at"] == null:
				bi["look_at"] = player.global_position + Vector3(dir.x, 0, dir.z) * 5.0 + Vector3(0, EYE - 0.1, 0)
		_check_stuck(delta, move_to)
	player.set("bot_input", bi)


func _nearest_wp(p: Vector3) -> int:
	var route: Array = level.get("bot_route")
	var best: int = 0
	var bd: float = INF
	for i: int in route.size():
		var d: float = (route[i] as Vector3).distance_to(p)
		if d < bd:
			bd = d
			best = i
	return best


# ---------------------------------------------------------------- targeting

func _alive(a: Node) -> bool:
	if a == null or not is_instance_valid(a) or a.is_queued_for_deletion():
		return false
	if a.has_meta("placeholder"):
		return false
	if bool(a.get("dead")) if a.get("dead") != null else false:
		return false
	var h: Variant = a.get("health")
	return h == null or float(h) > 0.0


func _chest(a: Node3D) -> Vector3:
	if a.has_method("get_eye_position"):
		return (a.call("get_eye_position") as Vector3) - Vector3(0, 0.3, 0)
	return a.global_position + Vector3(0, 1.3, 0)


func _ray(from: Vector3, to: Vector3, mask: int) -> Dictionary:
	var q := PhysicsRayQueryParameters3D.create(from, to, mask)
	q.exclude = [(player as CollisionObject3D).get_rid()]
	q.collide_with_areas = false
	return player.get_world_3d().direct_space_state.intersect_ray(q)


## Chest in view, or only the head (a man peeking over a parapet): a human shoots what he sees.
var _aim_head: Dictionary = {}

func _visible(eye: Vector3, a: Node3D) -> bool:
	var to: Vector3 = _chest(a)
	if eye.distance_to(to) > SIGHT_RANGE:
		return false
	for k: int in 2:
		var p: Vector3 = to if k == 0 else to + Vector3(0, 0.42, 0)
		var hit: Dictionary = _ray(eye, p, 1 | 4)   # world + actors
		if hit.is_empty() or hit["collider"] == a:
			_aim_head[a] = k == 1
			return true
	return false


func _pick_target(eye: Vector3) -> void:
	var best: Node3D = null
	var bd: float = INF
	for n: Node in get_tree().get_nodes_in_group("bratva"):
		if not (n is Node3D) or not _alive(n):
			continue
		var a: Node3D = n
		var d: float = eye.distance_to(a.global_position)
		if d > SIGHT_RANGE:
			continue
		if _visible(eye, a):
			last_known[a] = [a.global_position, game_t]
			var score: float = d * (0.7 if a == target else 1.0)
			if score < bd:
				bd = score
				best = a
	if best != target:
		target = best
		target_seen_at = game_t
		aim_err = Vector3(randf_range(-0.5, 0.5), randf_range(-0.25, 0.4), randf_range(-0.5, 0.5))
	# wallbang candidate: a known, unseen enemy behind something thin and close
	wallbang_target = null
	if target == null and game_t - dmg_t < 2.0:
		# whoever is shooting at us from behind thin cover becomes "known"
		for n: Node in get_tree().get_nodes_in_group("bratva"):
			if n is Node3D and _alive(n) and (n as Node3D).global_position.distance_to(dmg_from) < 2.5:
				last_known[n] = [(n as Node3D).global_position, game_t]
	if target == null:
		for a: Variant in last_known.keys():
			if not is_instance_valid(a) or not (a is Node3D) or not _alive(a):
				continue
			var an: Node3D = a
			var age: float = game_t - float(last_known[a][1])
			var dist: float = eye.distance_to(an.global_position)
			if age > 12.0 or dist > 28.0:
				continue
			var hit: Dictionary = _ray(eye, _chest(an), 1 | 64)
			if hit.is_empty():
				continue
			var c: Object = hit["collider"]
			var surf: String = String(c.get_meta("surface", "")) if c is Node else ""
			if surf in PENETRABLE:
				wallbang_target = an
				break


func _combat(delta: float, eye: Vector3, bi: Dictionary, t: Node3D, seen: bool) -> void:
	var aim: Vector3 = _chest(t) + (Vector3(0, 0.42, 0) if seen and bool(_aim_head.get(t, false)) else Vector3.ZERO)
	# aim error decays while tracking (human settles the crosshair)
	var track: float = game_t - target_seen_at
	aim_err = aim_err.lerp(Vector3(randf_range(-0.12, 0.12), randf_range(-0.1, 0.15), randf_range(-0.12, 0.12)), clampf(delta * 1.5, 0.0, 1.0))
	bi["look_at"] = aim + aim_err * (1.0 if track < 1.2 else 0.6) * (2.2 if careless else 1.0)   # careless: sloppy aim
	var dist: float = eye.distance_to(aim)
	bi["ads"] = dist > 7.0 and seen
	var reaction: float = 0.35 + 0.15 * sin(float(t.get_instance_id() % 97)) + (0.35 if careless else 0.0)
	if seen and track < reaction:
		return
	if not seen:
		wallbang_t += delta
		# a short burst every ~2 s into the wall where he was last seen
		if fmod(wallbang_t, 2.0) > 0.45:
			return
		if fmod(wallbang_t, 2.0) < delta:
			m["bot_shots_wallbang_attempts"] += 1
	burst_t -= delta
	if burst_t <= 0.0:
		burst_on = not burst_on
		burst_t = randf_range(0.22, 0.42) if burst_on else randf_range(0.15, 0.35)
	bi["fire"] = burst_on


func _sample_enemies(delta: float) -> void:
	sample_t -= delta
	if sample_t > 0.0:
		return
	sample_t = 0.5
	for n: Node in get_tree().get_nodes_in_group("bratva"):
		if not _alive(n) or n.has_meta("placeholder"):
			continue
		var st: String = String(n.get("state"))
		if st == "idle" or st == "dead":
			continue
		m["enemy_samples"] += 1
		if st in COVER_STATES:
			m["enemy_cover_samples"] += 1


# ---------------------------------------------------------------- movement

## Who owns the waves the bot holds for: the loaded section's sec_dir, else the mission story.
func _holds() -> Node:
	if sec_dir != null and is_instance_valid(sec_dir):
		return sec_dir
	return level.get("story")


## [F] on an interactable by id: the section sec_dir's bot_interact, else a Level/Triggers Interactable (route C ladder).
func _interact(id: String) -> bool:
	if sec_dir != null and is_instance_valid(sec_dir) and sec_dir.has_method("bot_interact"):
		return bool(sec_dir.call("bot_interact", id))
	var root: Node = level.get("triggers_root")
	for c: Node in (root.get_children() if root else []):
		if c.has_method("activate") and str(c.get("id")) == id and bool(c.get("enabled")):
			c.call("activate", player)
			return true
	return false


func _movement(delta: float, fighting: bool, bi: Dictionary) -> Vector3:
	var route: Array = level.get("bot_route")
	var actions: Dictionary = level.get("bot_actions")
	var story: Node = _holds()
	# interact actions ({"interact": id}): walk there, press [F] (retry until it fires or the timeout passes)
	if wp < route.size() and actions.has(wp) and (actions[wp] as Dictionary).has("interact"):
		var ig: Vector3 = route[wp]
		var ip: Vector3 = player.global_position
		if Vector2(ip.x - ig.x, ip.z - ig.z).length() < 0.8 or sec_interact_t >= 0.0:
			if fighting:
				return Vector3.INF
			if sec_interact_t < 0.0:
				sec_interact_t = 0.0
			var act_i: Dictionary = actions[wp]
			var fired: bool = _interact(String(act_i["interact"]))
			if fired:
				print("[bot] t=%.0fs interact %s" % [game_t, act_i["interact"]])
			sec_interact_t += delta
			if fired or sec_interact_t > float(act_i.get("timeout", 5.0)):
				sec_interact_t = -1.0
				wp += 1
				path = PackedVector3Array()
			return Vector3.INF
	if wp >= route.size():
		if sec_dir != null:
			return Vector3.INF
		return level.call("getaway_position")
	var pos: Vector3 = player.global_position
	# hold at an action point until its wave is (mostly) dead or the timeout passes
	if hold_active:
		var act: Dictionary = actions.get(wp, {})
		hold_t -= delta
		bi["crouch"] = bool(act.get("crouch", false)) and fighting and not careless
		var pinned: bool = hold_dmg > 35.0 and target == null
		if _hold_done(act, story) or hold_t <= 0.0 or pinned:
			hold_active = false
			hold_dmg = 0.0
			wp += 1
			path = PackedVector3Array()
		else:
			# step to a nearby cover marker facing the threat while holding (careless: walks at him in the open)
			if careless:
				return _rush(pos)
			var cv: Vector3 = _cover_spot(pos, fighting)
			return cv if cv != Vector3.INF else Vector3.INF
		return Vector3.INF
	# while fighting outside a hold: bound from cover to cover (4 s in cover, then 3.5 s advancing)
	var close_threat: bool = fighting and target.global_position.distance_to(pos) < 18.0
	var hurt: bool = float(player.get("health")) < 60.0
	if fighting and (close_threat or hurt) and game_t > advance_until and not careless:
		var cv2: Vector3 = _cover_spot(pos, true)
		if cv2 != Vector3.INF and cv2.distance_to(pos) < 4.5:
			cover_until = game_t + 4.0
			advance_until = cover_until + 3.5
	if careless and fighting:
		return _rush(pos)
	if fighting and cover_goal != null and game_t < cover_until:
		bi["crouch"] = String(cover_goal.get_meta("cover_height", "low")) == "low" and pos.distance_to(cover_goal.global_position) < 0.8
		return cover_goal.global_position
	# pickups close by when the coast is clear
	if not fighting and detour == Vector3.INF:
		var pk: Node3D = _near_pickup(pos, route[wp])
		if pk:
			detour = pk.global_position
	if detour != Vector3.INF:
		if pos.distance_to(Vector3(detour.x, pos.y, detour.z)) < 0.6 or fighting:
			detour = Vector3.INF
			path = PackedVector3Array()
		else:
			return _follow(detour, delta)
	var goal: Vector3 = route[wp]
	if Vector2(pos.x - goal.x, pos.z - goal.z).length() < 0.7:
		if actions.has(wp):
			hold_active = true
			hold_t = float((actions[wp] as Dictionary).get("timeout", 30.0))
			return Vector3.INF
		wp += 1
		path = PackedVector3Array()
		if wp >= route.size():
			return level.call("getaway_position")
		goal = route[wp]
	return _follow(goal, delta)


## Careless player: walks straight at the enemy he sees (no cover), stops 5 m short.
func _rush(pos: Vector3) -> Vector3:
	if target == null or not is_instance_valid(target):
		return Vector3.INF
	var tp: Vector3 = target.global_position
	if Vector2(tp.x - pos.x, tp.z - pos.z).length() < 5.0:
		return Vector3.INF
	return _follow(tp, get_physics_process_delta_time())


func _hold_done(act: Dictionary, story: Node) -> bool:
	if story == null:
		return true
	var waves: Dictionary = story.get("waves") if story.get("waves") is Dictionary else {}
	var names: Array = [String(act.get("hold", ""))]
	if act.has("also"):
		names.append(String(act["also"]))
	var min_kill: float = float(act.get("min_kill", 1.0))
	for wn: String in names:
		if not waves.has(wn):
			if min_kill <= 0.0:
				continue
			return false   # wave not spawned yet: keep holding until timeout
		var total: int = (waves[wn] as Array).size()
		var alive: int = (story.call("alive_in", wn) as Array).size()
		if total > 0 and 1.0 - float(alive) / float(total) < min_kill - 0.001:
			return false
	return true


func _cover_spot(pos: Vector3, fighting: bool) -> Vector3:
	if not fighting or target == null:
		cover_goal = null
		return Vector3.INF
	var threat: Vector3 = target.global_position
	var best: Node3D = null
	var bd: float = INF
	for n: Node in get_tree().get_nodes_in_group("cover"):
		var mk: Node3D = n
		var d: float = mk.global_position.distance_to(pos)
		if d > 5.0:
			continue
		var facing: Vector3 = -mk.global_transform.basis.z
		var to_t: Vector3 = (threat - mk.global_position)
		to_t.y = 0.0
		if to_t.length() < 2.0 or facing.dot(to_t.normalized()) < 0.55:
			continue
		var score: float = d + to_t.length() * 0.05
		if score < bd:
			bd = score
			best = mk
	cover_goal = best
	return best.global_position if best else Vector3.INF


func _near_pickup(pos: Vector3, goal: Vector3) -> Node3D:
	if sec_dir != null:
		return null   # sections have no area map
	var here: String = String(level.call("area_at", pos))
	var there: String = String(level.call("area_at", goal))
	var health_low: bool = float(player.get("health")) < 70.0
	for n: Node in get_tree().get_nodes_in_group("pickup"):
		var a: Node3D = n
		if not is_instance_valid(a) or a.is_queued_for_deletion():
			continue
		var kind: String = String(a.get_meta("kind", ""))
		if kind == "health" and not health_low:
			continue
		var pa: String = String(level.call("area_at", a.global_position))
		if pa != here or pa != there:
			continue
		if abs(a.global_position.y - pos.y) < 1.5 and a.global_position.distance_to(pos) < 6.0:
			return a
	return null


func _follow(goal: Vector3, delta: float) -> Vector3:
	repath_t -= delta
	if path.is_empty() or repath_t <= 0.0:
		repath_t = 1.0
		var map_rid: RID = player.get_world_3d().navigation_map
		path = NavigationServer3D.map_get_path(map_rid, player.global_position, goal, true)
		path_i = 0
	var pos: Vector3 = player.global_position
	while path_i < path.size() and Vector2(path[path_i].x - pos.x, path[path_i].z - pos.z).length() < 0.45:
		path_i += 1
	if path_i < path.size():
		return path[path_i]
	return goal


func _check_stuck(delta: float, _goal: Vector3) -> void:
	if player.global_position.distance_to(progress_pos) > 0.6:
		progress_pos = player.global_position
		stuck_t = 0.0
		return
	stuck_t += delta
	if stuck_t > 2.0 and unstick_t <= 0.0:
		unstick_t = 1.0
		# blocked by a friendly? step away from him, otherwise a random side step
		var blocker: Node3D = null
		for n: Node in get_tree().get_nodes_in_group("crew"):
			if n != player and n is Node3D and (n as Node3D).global_position.distance_to(player.global_position) < 1.6:
				blocker = n
		if blocker:
			var away: Vector3 = player.global_position - blocker.global_position
			away.y = 0.0
			unstick_dir = (away.normalized() + away.normalized().cross(Vector3.UP) * (1.0 if randf() < 0.5 else -1.0)).normalized() * 1.5
		else:
			var a: float = randf() * TAU
			unstick_dir = Vector3(cos(a), 0, sin(a))
		path = PackedVector3Array()
	if stuck_t > 20.0 and not hold_active:
		m["waypoints_skipped"] += 1
		print("[bot] t=%.0fs stuck at %s, skipping waypoint %d" % [game_t, player.global_position, wp])
		wp += 1
		detour = Vector3.INF
		stuck_t = 0.0
		path = PackedVector3Array()


# ---------------------------------------------------------------- report

## v2: the safe-house choice wrote the save JSON (ARCHITECTURE "Save format") with the expected choice.
func _check_save(res: Dictionary) -> bool:
	var story_node: Node = level.get("story")
	var path: String = str(story_node.call("save_path"))
	var args: Dictionary = game.get("args") if game and game.get("args") is Dictionary else {}
	var want: String = str(args.get("choice", ""))
	if not want in ["strike", "alderman", "morelli"]:
		want = "strike"
	var data: Variant = JSON.parse_string(FileAccess.get_file_as_string(path)) if FileAccess.file_exists(path) else null
	res["save"] = data
	if not (data is Dictionary) or not ((data as Dictionary).get("m1") is Dictionary):
		print("[bot] save JSON missing or bad at ", path)
		return false
	var m1: Dictionary = (data as Dictionary)["m1"]
	var ok: bool = int((data as Dictionary).get("mission", 0)) == 2 and bool(m1.get("done", false)) \
		and str(m1.get("choice", "")) == want and str(m1.get("route", "")) in ["A", "B", "C"]
	for k: String in ["carlo_trust", "carlo_alive", "nicky_alive", "bratva_killed", "heat", "time_s", "deaths"]:
		ok = ok and m1.has(k)
	print("[bot] save %s: %s" % [path, JSON.stringify(data)])
	return ok


func _end(reason: String) -> void:
	if done:
		return
	done = true
	if player:
		player.set("bot_input", {"move": Vector2.ZERO, "look_at": null, "fire": false})
	var ok: bool = _write_report(finished_ok, reason)
	Engine.time_scale = 1.0
	get_tree().quit(0 if ok else 1)


## --force_death: one lethal hit (through Player.take_damage, so last stand / checkpoint logic are the real ones).
func _force_kill() -> void:
	await get_tree().create_timer(4.0, false).timeout   # the beat's wave is in by now
	if player == null or bool(player.get("is_dead")):
		return
	print("[bot] t=%.0fs forcing a death at beat %s" % [game_t, _last_beat])
	for i: int in 3:
		if bool(player.get("is_dead")):
			break
		var di := DamageInfo.new()
		di.amount = 999.0
		di.point = player.global_position + Vector3(0, 1.4, 0)
		di.dir = Vector3.FORWARD
		player.call("take_damage", di)


func _write_report(fin: bool, reason: String) -> bool:
	var st: Dictionary = game.get("stats") if game and game.get("stats") is Dictionary else {}
	var cover_pct: float = 100.0 * float(m["enemy_cover_samples"]) / float(max(1, int(m["enemy_samples"])))
	var res := {
		"finished": fin, "reason": reason, "game_time_s": snappedf(game_t, 0.1),
		"time_scale": Engine.time_scale, "bot_damage_mult": damage_mult,
		"kills": int(st.get("kills", 0)), "deaths": m["deaths"], "shots": int(st.get("shots", 0)),
		"hits": int(st.get("hits", 0)), "headshots": int(st.get("headshots", 0)),
		"wallbang_hits": m["wallbang_hits"], "wallbang_kills": int(st.get("wallbang_kills", 0)),
		"pickups": m["pickups"], "ammo_pickups": m["ammo_pickups"],
		"enemy_shots": m["enemy_shots"], "enemy_shots_at_player": m["enemy_shots_at_player"],
		"enemy_cover_pct": snappedf(cover_pct, 0.1), "ally_deaths": m["ally_deaths"],
		"damage_taken": snappedf(float(st.get("damage_taken", 0.0)), 0.1),
		"waypoints_skipped": m["waypoints_skipped"], "waypoint_reached": wp,
		"stage_times": m["stage_times"], "sections": sec_times,
		"bot_mode": "careless" if careless else "careful", "fallback_respawns": int(m.get("fallback_respawns", 0)),
		"beats": beats, "dead_time": dead_time,
	}
	var checks := {
		"finished_within_12min": fin and game_t <= 720.0,
		"enemies_shot_at_player": int(m["enemy_shots_at_player"]) > 0,
		"enemies_used_cover": cover_pct >= 5.0,
		"wallbang_hit": int(m["wallbang_hits"]) >= 1,
		"ammo_pickup": int(m["ammo_pickups"]) >= 1,
	}
	if not sec_times.is_empty() or (level and level.get("story") and not bool(level.get("story").get("v1"))):
		checks["route_c_roofs_and_safehouse"] = sec_times.has("roofs") and sec_times.has("safehouse")
	var story_node: Node = level.get("story") if level else null
	if story_node and story_node.has_method("write_save") and not bool(story_node.get("v1")):
		checks["save_json"] = _check_save(res)
	res["checks"] = checks
	var all_ok: bool = true
	for k: String in checks:
		print("[bot] %s %s" % ["PASS" if checks[k] else "FAIL", k])
		all_ok = all_ok and bool(checks[k])
	res["pass"] = all_ok
	DirAccess.make_dir_recursive_absolute(report_path.get_base_dir())
	var f := FileAccess.open(report_path, FileAccess.WRITE)
	if f:
		f.store_string(JSON.stringify(res, "  "))
		f.close()
	print("[bot] report ", JSON.stringify(res))
	print("[bot] RESULT %s" % ("PASS" if all_ok else "FAIL"))
	return all_ok
