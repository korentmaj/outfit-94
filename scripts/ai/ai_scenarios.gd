extends "res://scripts/ai/ai_testbed.gd"
## Harder AI scenarios on the testbed arena, with a player stand-in that shoots back (real Ballistics).
## Run one: $G --path $P --headless --fixed-fps 60 --script res://scripts/ai/ai_scenarios_runner.gd -- --scenario=open
## Scenarios: open, cover, flank (side cover on the east lane), wallbang, squad, lose_sight,
## ttk (2 tommy bratva vs a player standing in the open who does not shoot: time to kill),
## nicky (kill_protected Nicky takes a lethal hit at 2 s: down 8 s, then up again; no bratva),
## caps (4 bratva, the same idle player: how many shoot at him at once; --caps=N sets Game.set_combat_caps). --out=<dir> writes <scenario>.json there.
## Player stand-in: 100 hp (real damage, no god mode), Tommy-like fire (24 dmg, pen 22, ~10 rps bursts),
## aim error 1.4 deg (good player). "careless" = stands in the open and trades.

const PLAYER_DMG := 24.0
const PLAYER_PEN := 22.0
const PLAYER_AIM_DEG := 1.4
const COVER_POS := Vector3(4.0, 0.0, 17.75)       # south of the concrete low box at (4,0,17)

var scenario: String = "open"
var sim_len: float = 30.0
var out_dir: String = ""
var log_actors: Dictionary = {}      # actor -> per-actor log
var _p_next_shot: float = 0.0
var _p_burst: int = 0
var _p_shots: int = 0
var _p_hits: int = 0
var _first_enemy_shot: float = -1.0
var _prev_shots: Dictionary = {}
var _prev_hits: Dictionary = {}
var _phase_t: float = 0.0
var _flank_arrive: float = -1.0
var _hide_t: float = -1.0
var _max_shooters: int = 0
var _caps: int = 2
var _nicky_hit: bool = false


func _ready() -> void:
	for s in OS.get_cmdline_user_args():
		if s.begins_with("--scenario="):
			scenario = s.split("=")[1]
		elif s.begins_with("--out="):
			out_dir = s.split("=")[1]
		elif s.begins_with("--caps="):
			_caps = int(s.split("=")[1])
	sim_len = {"open": 20.0, "cover": 60.0, "flank": 40.0, "wallbang": 35.0, "squad": 60.0, "lose_sight": 40.0, "ttk": 45.0, "caps": 30.0, "nicky": 14.0}.get(scenario, 30.0)
	_shot_times = [3.0, 9.0, 16.0] if scenario != "open" else [2.5, 5.0, 8.0]
	super._ready()


func _build_world() -> void:
	super._build_world()
	if scenario == "wallbang":
		# Drywall partition in front of the west cover row: bratva behind it are hidden but not safe.
		_box(Vector3(-9.0, 1.3, -11.0), Vector3(9.0, 2.6, 0.12), "drywall", Color(0.82, 0.8, 0.74))


func _build_dummy() -> void:
	var s := GDScript.new()
	s.source_code = PLAYER_SRC
	s.reload()
	dummy = CharacterBody3D.new()
	dummy.set_script(s)
	dummy.name = "PlayerSim"
	add_child(dummy)
	var start: Vector3 = {"open": Vector3(0, 0, 8), "ttk": Vector3(0, 0, 8), "caps": Vector3(0, 0, 8), "cover": COVER_POS, "squad": COVER_POS,
		"flank": Vector3(12, 0, 12), "wallbang": Vector3(-9, 0, 6), "lose_sight": SPOT_A}.get(scenario, SPOT_A)
	dummy.global_position = start
	dummy.set("goal", start)
	dummy.set("testbed", self)


const PLAYER_SRC := """
extends CharacterBody3D
var health: float = 100.0
var max_health: float = 100.0
var dead: bool = false
var dead_at: float = -1.0
var is_crouching: bool = false
var lean: float = 0.0
var is_reloading: bool = false
var hits: int = 0
var pen_hits: int = 0
var damage_taken: float = 0.0
var testbed: Node = null
var goal: Vector3 = Vector3.ZERO
var _cs: CollisionShape3D
var _sh: CapsuleShape3D
func _ready() -> void:
	add_to_group('player'); add_to_group('crew'); add_to_group('damageable')
	collision_layer = 2
	collision_mask = 1
	_cs = CollisionShape3D.new(); _sh = CapsuleShape3D.new(); _sh.radius = 0.35; _sh.height = 1.8
	_cs.shape = _sh; _cs.position.y = 0.9; add_child(_cs)
	var mi := MeshInstance3D.new(); var cm := CapsuleMesh.new(); cm.radius = 0.35; cm.height = 1.8; mi.mesh = cm
	mi.position.y = 0.9
	var m := StandardMaterial3D.new(); m.albedo_color = Color(0.9, 0.15, 0.1); m.emission_enabled = true
	m.emission = Color(0.6, 0.05, 0.02); mi.material_override = m; add_child(mi)
func set_crouch(on: bool) -> void:
	is_crouching = on
	_sh.height = 1.05 if on else 1.8
	_cs.position.y = _sh.height * 0.5
func get_eye_position() -> Vector3:
	return global_position + Vector3.UP * (0.95 if is_crouching else 1.62)
func take_damage(info) -> void:
	if dead:
		return
	hits += 1
	damage_taken += info.amount
	health -= info.amount
	if info.penetrated:
		pen_hits += 1
	if health <= 0.0:
		dead = true
		dead_at = float(testbed.get('sim_t'))
		remove_from_group('player'); remove_from_group('crew'); remove_from_group('damageable')
		visible = false
		collision_layer = 0
func _physics_process(delta: float) -> void:
	var d: Vector3 = goal - global_position
	d.y = 0.0
	if d.length() > 0.1 and not dead:
		velocity = d.normalized() * (2.0 if is_crouching else 4.5)
	else:
		velocity = Vector3.ZERO
	velocity.y = -1.0
	move_and_slide()
"""


# ---------------------------------------------------------------- actors

func _spawn_actors() -> void:
	var bratva: Array = [
		[Vector3(-6, 0, -22), "tommy", "assault"], [Vector3(-1, 0, -23), "ak", "assault"],
		[Vector3(4, 0, -22), "tommy", "flanker"], [Vector3(9, 0, -23), "m1911", "assault"],
	]
	BrainScript.set_combat_caps(_caps)
	if scenario == "nicky":
		var nk: Node = ActorScript.spawn(self, "crew", Vector3(2, 0, 10), "m1911", "guard")
		nk.set("display_name", "Nicky")
		nk.call("set_escort_target", dummy)
		actors.append(nk)
		log_actors[nk] = {"timeline": [], "first_seen": -1.0, "first_shot": -1.0, "cover_t": 0.0, "alive_t": 0.0,
			"dist_shots": [0, 0, 0, 0], "dist_hits": [0, 0, 0, 0], "death": -1.0, "last_state": ""}
		return
	if scenario == "ttk":
		bratva = [[Vector3(-4, 0, -6), "tommy", "holder"], [Vector3(4, 0, -7), "tommy", "holder"]]
	if scenario == "wallbang":
		bratva[0][0] = Vector3(-12, 0, -13.5)
		bratva[1][0] = Vector3(-6, 0, -13.5)
	for b in bratva:
		var na: Node3D = ActorScript.spawn(self, "bratva", b[0], b[1], b[2])
		if scenario == "ttk" or scenario == "caps":
			na.rotation.y = PI   # facing the player: he does not shoot, so they must see him
		actors.append(na)
	if scenario == "squad":
		for c in [[Vector3(-3, 0, 17), "tommy"], [Vector3(3, 0, 16), "m1911"]]:
			var g: Node = ActorScript.spawn(self, "crew", c[0], c[1], "guard")
			g.call("set_escort_target", dummy)
			actors.append(g)
	for a in actors:
		log_actors[a] = {"timeline": [], "first_seen": -1.0, "first_shot": -1.0, "cover_t": 0.0, "alive_t": 0.0,
			"dist_shots": [0, 0, 0, 0], "dist_hits": [0, 0, 0, 0], "death": -1.0, "last_state": ""}


# ---------------------------------------------------------------- player stand-in

func _living_bratva() -> Array:
	var r: Array = []
	for a in actors:
		if is_instance_valid(a) and not bool(a.get("dead")) and a.get("team") == "bratva":
			r.append(a)
	return r


func _los(from: Vector3, to: Vector3, ex: Node) -> bool:
	var q := PhysicsRayQueryParameters3D.create(from, to, 1 | 4)
	q.exclude = [dummy.get_rid()]
	var r: Dictionary = get_world_3d().direct_space_state.intersect_ray(q)
	return r.is_empty() or r["collider"] == ex


## Fires one round at the nearest bratva the player can see (or, wallbang=true, at any bratva he knows of).
func _player_fire(wallbang: bool, aim_deg: float) -> void:
	if bool(dummy.get("dead")) or sim_t < _p_next_shot:
		return
	var eye: Vector3 = dummy.call("get_eye_position")
	var best: Node3D = null
	var bd: float = 1e9
	for a in _living_bratva():
		var chest: Vector3 = (a as Node3D).global_position + Vector3.UP * (0.8 if bool(a.get("is_crouching")) else 1.2)
		if not wallbang and not _los(eye, chest, a):
			continue
		var d: float = eye.distance_to(chest)
		if d < bd:
			bd = d
			best = a
	if best == null:
		return
	var aim: Vector3 = best.global_position + Vector3.UP * (0.8 if bool(best.get("is_crouching")) else 1.2)
	var dir: Vector3 = (aim - eye).normalized()
	var err := deg_to_rad(aim_deg)
	dir = dir.rotated(Vector3.UP, randfn(0.0, err)).rotated(dir.cross(Vector3.UP).normalized(), randfn(0.0, err))
	var hits: Array = Env.fire(get_world_3d(), eye, dir, PLAYER_DMG, PLAYER_PEN, 120.0, dummy, [dummy.get_rid()])
	Env.emit(&"shot_fired", [dummy, eye, true])   # the real weapon_controller emits this; Ballistics does not
	_p_shots += 1
	for h in hits:
		var c: Node = h.get("collider") as Node
		if c != null and (c.is_in_group("bratva") or (c.get_parent() != null and c.get_parent().is_in_group("bratva"))):
			_p_hits += 1
			break
	_p_burst -= 1
	if _p_burst <= 0:
		_p_burst = randi_range(4, 7)
		_p_next_shot = sim_t + randf_range(0.35, 0.6)
	else:
		_p_next_shot = sim_t + 0.1


func _drive_dummy() -> void:
	if bool(dummy.get("dead")):
		return
	match scenario:
		"nicky":
			var nk: Node = actors[0]
			if sim_t > 2.0 and not bool(nk.get("knocked_down")) and float(nk.get("health")) > 1.5 and not _nicky_hit:
				_nicky_hit = true
				var info := DamageInfo.new()
				info.amount = 999.0
				info.point = (nk as Node3D).global_position + Vector3.UP * 1.2
				info.dir = Vector3.FORWARD
				info.surface = "flesh"
				nk.call("take_damage", info)
				print("[scn] nicky lethal hit at %.1f: knocked_down=%s dead=%s" % [sim_t, nk.get("knocked_down"), nk.get("dead")])
			if sim_t > 6.0 and sim_t < 6.02:
				print("[scn] nicky at 6 s: knocked_down=%s look=%s" % [nk.get("knocked_down"), nk.get("look_id")])
		"ttk", "caps":
			dummy.call("set_crouch", false)   # stands in the open, never shoots back
		"open":
			dummy.call("set_crouch", false)
			_player_fire(false, PLAYER_AIM_DEG * 1.6)   # careless: standing, spraying
		"cover", "squad":
			# Crouch 2.2 s behind the box, stand and fire for 1.3 s, repeat.
			var cyc: float = fmod(sim_t, 3.5)
			var up: bool = cyc > 2.2
			dummy.call("set_crouch", not up)
			if up:
				_player_fire(false, PLAYER_AIM_DEG)
		"flank":
			# Runs up the east lane to the side cover at (18,0,-6), then peeks from it into the side of the bratva line.
			if sim_t < 3.0:
				dummy.call("set_crouch", false)
				dummy.set("goal", Vector3(19.4, 0, 10))
			else:
				dummy.set("goal", Vector3(19.0, 0, -6))
				if dummy.global_position.distance_to(Vector3(19.0, 0, -6)) < 0.6:
					if _flank_arrive < 0.0:
						_flank_arrive = sim_t
					var cyc: float = fmod(sim_t - _flank_arrive, 3.5)
					var up: bool = cyc > 2.2
					dummy.call("set_crouch", not up)
					if up:
						_player_fire(false, PLAYER_AIM_DEG)
				else:
					dummy.call("set_crouch", false)
		"wallbang":
			dummy.call("set_crouch", false)
			_player_fire(true, PLAYER_AIM_DEG)
		"lose_sight":
			if sim_t < 7.0:
				dummy.call("set_crouch", false)
				_player_fire(false, PLAYER_AIM_DEG)
			else:
				if _hide_t < 0.0:
					_hide_t = sim_t
				dummy.set("goal", Vector3(-8, 0, 21))
				dummy.call("set_crouch", true)


# ---------------------------------------------------------------- run + logging

func _physics_process(delta: float) -> void:
	if not _started or _ended:
		return
	sim_t += delta
	if _wall_start == 0:
		_wall_start = Time.get_ticks_usec()
	_frames += 1
	_drive_dummy()
	_log_frame(delta)
	_max_shooters = maxi(_max_shooters, BrainScript.shooters_now())
	if _rendering and not _shot_times.is_empty() and sim_t >= float(_shot_times[0]):
		_shot_times.pop_front()
		_screenshot()
	if scenario == "nicky":
		if sim_t >= sim_len:
			var nk2: Node = actors[0]
			var ok: bool = not bool(nk2.get("dead")) and not bool(nk2.get("knocked_down")) and float(nk2.get("health")) > 1.5
			print("[scn] nicky end: dead=%s knocked_down=%s hp=%.0f look=%s -> %s" % [nk2.get("dead"), nk2.get("knocked_down"), float(nk2.get("health")), nk2.get("look_id"), "PASS" if ok else "FAIL"])
			_ended = true
			get_tree().quit(0 if ok else 1)
		return
	var over: bool = sim_t >= sim_len or (bool(dummy.get("dead")) and scenario != "lose_sight") or _living_bratva().is_empty()
	if over:
		_ended = true
		_finish()


func _log_frame(delta: float) -> void:
	var tp: Vector3 = dummy.global_position
	for a in actors:
		var L: Dictionary = log_actors[a]
		if not is_instance_valid(a):
			continue
		if bool(a.get("dead")):
			if float(L["death"]) < 0.0:
				L["death"] = sim_t
				(L["timeline"] as Array).append([snappedf(sim_t, 0.01), "dead"])
			continue
		L["alive_t"] = float(L["alive_t"]) + delta
		var st: String = str(a.get("state"))
		if st != str(L["last_state"]):
			L["last_state"] = st
			(L["timeline"] as Array).append([snappedf(sim_t, 0.01), st])
		var b: RefCounted = a.get("brain")
		if bool(b.call("is_in_cover")):
			L["cover_t"] = float(L["cover_t"]) + delta
		if float(L["first_seen"]) < 0.0 and bool(b.get("t_visible")):
			L["first_seen"] = sim_t
		var s: Dictionary = a.get("ai_stats")
		var sh: int = int(s["shots"])
		var hi: int = int(s["hits"])
		var ps: int = int(_prev_shots.get(a, 0))
		var ph: int = int(_prev_hits.get(a, 0))
		if sh > ps:
			if float(L["first_shot"]) < 0.0:
				L["first_shot"] = sim_t
			if a.get("team") == "bratva" and _first_enemy_shot < 0.0:
				_first_enemy_shot = sim_t
			var d: float = (a as Node3D).global_position.distance_to(tp)
			var bi: int = 0 if d < 10.0 else (1 if d < 20.0 else (2 if d < 30.0 else 3))
			(L["dist_shots"] as Array)[bi] = int((L["dist_shots"] as Array)[bi]) + (sh - ps)
			(L["dist_hits"] as Array)[bi] = int((L["dist_hits"] as Array)[bi]) + (hi - ph)
		_prev_shots[a] = sh
		_prev_hits[a] = hi


func _screenshot() -> void:
	await RenderingServer.frame_post_draw
	var idx: int = screenshots.size() + 1
	var dir: String = out_dir if out_dir != "" else ProjectSettings.globalize_path("res://screens")
	var path: String = dir.path_join("%s_%d.png" % [scenario, idx])
	DirAccess.make_dir_recursive_absolute(dir)
	get_viewport().get_texture().get_image().save_png(path)
	screenshots.append(path)


func _finish() -> void:
	var res: Dictionary = {"scenario": scenario, "sim_t": snappedf(sim_t, 0.01), "actors": []}
	var p_dead: bool = bool(dummy.get("dead"))
	res["player"] = {"dead": p_dead, "dead_at": snappedf(float(dummy.get("dead_at")), 0.01),
		"ttd_from_first_enemy_shot": snappedf(float(dummy.get("dead_at")) - _first_enemy_shot, 0.01) if p_dead else -1.0,
		"damage_taken": snappedf(float(dummy.get("damage_taken")), 0.1), "hits_taken": int(dummy.get("hits")),
		"pen_hits_taken": int(dummy.get("pen_hits")), "shots": _p_shots, "hits": _p_hits}
	res["first_enemy_shot"] = snappedf(_first_enemy_shot, 0.01)
	res["max_shooters"] = _max_shooters
	res["caps"] = _caps
	res["flank_arrive"] = snappedf(_flank_arrive, 0.01)
	res["hide_t"] = snappedf(_hide_t, 0.01)
	var deaths_by: Dictionary = {"bratva": 0, "crew": 0}
	print("[scn] ==== %s  %.1f s ====" % [scenario, sim_t])
	for a in actors:
		if not is_instance_valid(a):
			continue
		var L: Dictionary = log_actors[a]
		var s: Dictionary = a.get("ai_stats")
		var team: String = a.get("team")
		if float(L["death"]) >= 0.0:
			deaths_by[team] = int(deaths_by[team]) + 1
		var rates: Array = []
		for i in 4:
			var n: int = int((L["dist_shots"] as Array)[i])
			rates.append(-1.0 if n == 0 else snappedf(float((L["dist_hits"] as Array)[i]) / float(n), 0.01))
		var tl: Array = L["timeline"]
		var r: Dictionary = {"name": a.get("display_name"), "team": team, "weapon": a.get("weapon_id"),
			"role": a.get("role"), "first_seen": snappedf(float(L["first_seen"]), 0.01),
			"first_shot": snappedf(float(L["first_shot"]), 0.01),
			"reaction": snappedf(float(L["first_shot"]) - float(L["first_seen"]), 0.01) if float(L["first_seen"]) >= 0.0 and float(L["first_shot"]) >= 0.0 else -1.0,
			"shots": int(s["shots"]), "hits": int(s["hits"]), "hit_rate_by_dist_0_10_20_30": rates,
			"dist_shots": L["dist_shots"], "cover_pct_alive": snappedf(100.0 * float(L["cover_t"]) / maxf(0.01, float(L["alive_t"])), 0.1),
			"flanks": int(s["flanks"]), "repositions": int(s.get("repositions", 0)), "suppress_bursts": int(s.get("suppress_bursts", 0)), "searches": int(s.get("searches", 0)),
			"pushes": int(s["pushes"]), "death": snappedf(float(L["death"]), 0.01), "hp": snappedf(float(a.get("health")), 0.1),
			"travel": snappedf(float(s["max_travel"]), 0.1), "states": tl.size(), "timeline": tl}
		(res["actors"] as Array).append(r)
		print("[scn] %-7s %-6s %-6s react=%5.2f shots=%3d hits=%3d rate<10/20/30/30+=%s cover=%4.0f%% fl=%d rep=%d sup=%d death=%5.1f last=%s" % [
			r["name"], team, r["weapon"], float(r["reaction"]), r["shots"], r["hits"], str(rates), float(r["cover_pct_alive"]),
			r["flanks"], r["repositions"], r["suppress_bursts"], float(r["death"]), str(a.get("state"))])
	res["deaths_by_team"] = deaths_by
	res["winner"] = "player" if _living_bratva().is_empty() and not p_dead else ("bratva" if p_dead else "none")
	print("[scn] player: ", JSON.stringify(res["player"]), " deaths=", deaths_by, " winner=", res["winner"],
		" max_shooters=", _max_shooters, " caps=", _caps)
	if out_dir != "":
		DirAccess.make_dir_recursive_absolute(out_dir)
		var f := FileAccess.open(out_dir.path_join(scenario + ".json"), FileAccess.WRITE)
		f.store_string(JSON.stringify(res, "  "))
		f.close()
	get_tree().quit(0)
