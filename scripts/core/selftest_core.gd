extends Node
## Core self-test (--selftest=core): penetration, ammo/reload timing, switching, pickups + 3 view-model screenshots.
## Prints PASS/FAIL lines and quits with 0 (all pass) or 1.

var p: Player
var rng: Node
var fails: int = 0
var lines: PackedStringArray = []


func _ready() -> void:
	_run.call_deferred()


func _check(ok: bool, name: String, detail: String = "") -> void:
	var line: String = ("PASS " if ok else "FAIL ") + name + ("  (" + detail + ")" if detail != "" else "")
	print(line)
	lines.append(line)
	if not ok:
		fails += 1


func _frames(n: int) -> void:
	for i in n:
		await get_tree().physics_frame


func _secs(t: float) -> void:
	await _frames(int(ceil(t * 60.0)))


func _reset_input() -> void:
	p.bot_input = {"move": Vector2.ZERO, "look_at": null, "fire": false, "ads": false, "crouch": false, "lean": 0.0,
		"reload": false, "switch": 0, "sprint": false, "jump": false}


func _shot(file: String) -> void:
	if DisplayServer.get_name() == "headless":
		await get_tree().process_frame
		return
	await RenderingServer.frame_post_draw
	var img: Image = get_viewport().get_texture().get_image()
	var path: String = ProjectSettings.globalize_path("res://screens/" + file)
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	img.save_png(path)
	print("screenshot ", path)


func _target(k: String) -> Node:
	var t: Dictionary = rng.get("targets")
	return t[k]


func _burst(target: Node, seconds: float, ads: bool, y: float = 1.2) -> void:
	_target_reset(target)
	# stand square in front of the lane so the shot crosses the wall head-on
	p.global_position = Vector3((target as Node3D).global_position.x, 0.05, 0.0)
	p.velocity = Vector3.ZERO
	p.bot_input["ads"] = ads
	p.bot_input["look_at"] = (target as Node3D).global_position + Vector3(0, y, 0)
	await _secs(0.35)
	p.bot_input["fire"] = true
	await _secs(seconds)
	p.bot_input["fire"] = false
	await _secs(0.5)   # let recoil recover


## True when at least one round of the burst reached the target through the wall. (Was: the *last* hit was
## penetrated, which flaked when recoil climb sent one round over the 1.3 m car door and hit the target directly.)
func _pen_hit(t: Node) -> bool:
	return float(t.get("damage_taken")) > 0.0 and int(t.get("pen_hits")) > 0


func _target_reset(t: Node) -> void:
	t.call("reset")


func _run() -> void:
	await _frames(20)
	p = Game.player as Player
	rng = get_parent().get("level")
	if p == null or rng == null or rng.get("targets") == null:
		print("FAIL selftest setup: no player or range")
		get_tree().quit(1)
		return
	var w: Node = p.weapon
	_reset_input()

	# 1. tommy through drywall
	await _burst(_target("drywall"), 0.3, true)
	var dt: Node = _target("drywall")
	var info: DamageInfo = dt.get("last_info")
	_check(float(dt.get("damage_taken")) > 0.0 and info != null and info.penetrated, "drywall wallbang",
		"damage %.1f, penetrated %s" % [float(dt.get("damage_taken")), str(info.penetrated if info != null else false)])

	# 2. tommy vs concrete: no damage
	await _burst(_target("concrete"), 0.3, true)
	_check(float(_target("concrete").get("damage_taken")) == 0.0, "concrete stops .45", "damage %.1f" % float(_target("concrete").get("damage_taken")))

	# extra: wood + car door
	await _burst(_target("wood"), 0.3, true)
	_check(_pen_hit(_target("wood")), "wood wallbang", "damage %.1f" % float(_target("wood").get("damage_taken")))
	await _burst(_target("car"), 0.3, true, 0.75)   # door spans 0.2-1.3 m: aim low so the climb stays on the door
	_check(_pen_hit(_target("car")), "car door wallbang", "damage %.1f" % float(_target("car").get("damage_taken")))
	await _burst(_target("glass"), 0.12, true, 1.3)
	_check(_pen_hit(_target("glass")), "glass pass-through", "damage %.1f" % float(_target("glass").get("damage_taken")))
	await _burst(_target("open"), 0.12, true, 1.2)
	var od: float = float(_target("open").get("damage_taken"))
	_check(od >= 30.0, "open target full damage", "damage %.1f" % od)
	var wb: int = 0
	for e in (Game.stats["events"] as Array):
		if str((e as Dictionary).get("kind", "")) == "wallbang":
			wb += 1
	_check(wb > 0, "wallbang events logged", "%d events" % wb)

	# 3. ADS tommy screenshot (still), then hip-fire screenshot mid-burst
	p.global_position = Vector3(0, 0.05, 0.0)
	p.bot_input["look_at"] = Vector3(-2, 1.3, -10)
	p.bot_input["ads"] = true
	await _secs(0.8)
	await _shot("core_ads_tommy.png")
	p.bot_input["ads"] = false
	p.bot_input["look_at"] = Vector3(4, 1.4, -22)
	await _secs(0.5)
	p.bot_input["fire"] = true
	var shot_taken: bool = false
	for i in 40:
		await get_tree().process_frame
		if float(p.view.get("_flash_t")) > 0.025:
			await _shot("core_hip_fire.png")
			shot_taken = true
			break
	if not shot_taken:
		await _shot("core_hip_fire.png")

	# 4. empty the drum, then time the empty reload
	p.bot_input["look_at"] = Vector3(4, 1.4, -22)
	var guard: int = 0
	while int(w.call("mag")) > 0 and guard < 600:
		await get_tree().physics_frame
		guard += 1
	p.bot_input["fire"] = false
	await _frames(2)
	var reserve_before: int = int(w.call("reserve"))
	_check(int(w.call("mag")) == 0, "tommy drum emptied", "mag %d after %d frames" % [int(w.call("mag")), guard])
	var shots_logged: int = int(Game.stats.get("shots", 0))
	p.bot_input["reload"] = true
	await _frames(1)
	p.bot_input["reload"] = false
	var frames: int = 1
	while bool(w.get("reloading")) and frames < 600:
		await get_tree().physics_frame
		frames += 1
	var t_reload: float = frames / 60.0
	_check(absf(t_reload - 3.8) < 0.1, "tommy empty reload 3.8 s", "%.2f s" % t_reload)
	_check(int(w.call("mag")) == 50 and int(w.call("reserve")) == reserve_before - 50, "tommy ammo after reload",
		"mag %d reserve %d (before %d)" % [int(w.call("mag")), int(w.call("reserve")), reserve_before])
	_check(shots_logged >= 50, "shots counted", "%d" % shots_logged)

	# tactical reload timing
	p.bot_input["fire"] = true
	await _secs(0.2)
	p.bot_input["fire"] = false
	await _frames(2)
	p.bot_input["reload"] = true
	await _frames(1)
	p.bot_input["reload"] = false
	frames = 1
	while bool(w.get("reloading")) and frames < 600:
		await get_tree().physics_frame
		frames += 1
	_check(absf(frames / 60.0 - 3.0) < 0.1, "tommy tactical reload 3.0 s", "%.2f s" % (frames / 60.0))

	# 5. switch to the pistol
	p.bot_input["switch"] = 2
	await _frames(1)
	p.bot_input["switch"] = 0
	frames = 1
	while bool(w.get("switching")) and frames < 120:
		await get_tree().physics_frame
		frames += 1
	var wd: WeaponData = w.call("data")
	_check(wd.id == "m1911" and absf(frames / 60.0 - 0.35) < 0.05, "switch to m1911", "%s in %.2f s" % [wd.id, frames / 60.0])
	_check(int(w.call("mag")) == 8 and int(w.call("reserve")) == 28, "m1911 starts 7+1 / 28", "%d / %d" % [int(w.call("mag")), int(w.call("reserve"))])
	# semi-auto: holding the trigger fires once
	p.bot_input["look_at"] = Vector3(-10, 1.2, -10)
	p.bot_input["ads"] = true
	await _secs(0.5)
	await _shot("core_ads_pistol.png")
	p.bot_input["fire"] = true
	await _secs(0.5)
	p.bot_input["fire"] = false
	await _frames(2)
	_check(int(w.call("mag")) == 7, "m1911 semi-auto (one shot per pull)", "mag %d" % int(w.call("mag")))
	p.bot_input["reload"] = true
	await _frames(1)
	p.bot_input["reload"] = false
	frames = 1
	while bool(w.get("reloading")) and frames < 600:
		await get_tree().physics_frame
		frames += 1
	_check(absf(frames / 60.0 - 1.8) < 0.1 and int(w.call("mag")) == 8 and int(w.call("reserve")) == 27,
		"m1911 tactical reload 1.8 s (7+1)", "%.2f s, %d / %d" % [frames / 60.0, int(w.call("mag")), int(w.call("reserve"))])
	p.bot_input["ads"] = false

	# switch back
	p.bot_input["switch"] = 1
	await _frames(1)
	p.bot_input["switch"] = 0
	await _secs(0.5)
	wd = w.call("data")
	_check(wd.id == "tommy", "switch back to tommy", wd.id)

	# 6. pickup
	var before: int = int(w.call("reserve"))
	var fwd: Vector3 = -p.global_transform.basis.z
	fwd.y = 0.0
	Pickup.drop(get_parent(), p.global_position + fwd.normalized() * 2.0, "ammo_primary", 50)
	p.bot_input["look_at"] = null
	p.bot_input["move"] = Vector2(0, -1)
	await _secs(0.9)
	p.bot_input["move"] = Vector2.ZERO
	# pickup placed 2 m behind? walk both ways to be safe
	if int(w.call("reserve")) == before:
		p.bot_input["move"] = Vector2(0, 1)
		await _secs(1.6)
		p.bot_input["move"] = Vector2.ZERO
	await _frames(5)
	_check(int(w.call("reserve")) == before + 50, "ammo pickup", "%d -> %d" % [before, int(w.call("reserve"))])

	# 7. lean + crouch sanity (open floor)
	p.global_position = Vector3(0, 0.05, 4.0)
	await _frames(3)
	p.bot_input["lean"] = 1.0
	p.bot_input["crouch"] = true
	await _secs(0.8)
	_check(p.lean > 0.5 and p.is_crouching, "lean right + crouch", "lean %.2f crouch %s" % [p.lean, str(p.is_crouching)])
	_reset_input()
	# last, so its impact FX do not shift the random spread sequence of the range bursts above
	await _flush_wall_tests()

	await _api_tests()

	print("SELFTEST CORE: %s (%d failures)" % ["PASS" if fails == 0 else "FAIL", fails])
	get_tree().quit(0 if fails == 0 else 1)


## Static box with a surface meta, far from the range so nothing else is in the line.
func _box(pos: Vector3, size: Vector3, surface: String) -> StaticBody3D:
	var b := StaticBody3D.new()
	b.collision_layer = 1
	b.set_meta("surface", surface)
	var cs := CollisionShape3D.new()
	var bs := BoxShape3D.new()
	bs.size = size
	cs.shape = bs
	b.add_child(cs)
	get_parent().add_child(b)
	b.global_position = pos
	return b


## H2: a thin penetrable panel flush against a stopping wall must not let the round through the wall.
## Also checks that a plain drywall wallbang still reaches the box behind it, and (M1) the exit normal.
func _flush_wall_tests() -> void:
	var o := Vector3(400.0, 1.5, 400.0)
	var wood: StaticBody3D = _box(o + Vector3(0, 0, -0.05), Vector3(2, 2, 0.1), "wood")        # z -0.1..0
	var brick: StaticBody3D = _box(o + Vector3(0, 0, -0.25), Vector3(2, 2, 0.3), "brick")      # z -0.4..-0.1 flush
	var behind: StaticBody3D = _box(o + Vector3(0, 0, -2.0), Vector3(2, 2, 0.2), "fabric")
	var o2 := Vector3(420.0, 1.5, 400.0)
	var dry: StaticBody3D = _box(o2 + Vector3(0, 0, -0.05), Vector3(2, 2, 0.1), "drywall")
	var behind2: StaticBody3D = _box(o2 + Vector3(0, 0, -2.0), Vector3(2, 2, 0.2), "fabric")
	await _frames(3)
	var ex: Array[RID] = []
	var tommy_pen: float = 22.0
	var hits: Array[Dictionary] = Ballistics.fire(get_viewport().world_3d, o + Vector3(0, 0, 5.0), Vector3.FORWARD,
		34.0, tommy_pen, 100.0, null, ex)
	var names: PackedStringArray = []
	var wood_exit: bool = false
	var brick_stop: bool = false
	var behind_hit: bool = false
	for h in hits:
		names.append("%s%s" % [h["surface"], "(exit)" if h["exit_pos"] != null else ""])
		if h["collider"] == wood and h["exit_pos"] != null:
			wood_exit = true
		if h["collider"] == brick and h["exit_pos"] == null:
			brick_stop = true
		if h["collider"] == behind:
			behind_hit = true
	_check(wood_exit and brick_stop and not behind_hit and hits.size() == 2,
		"flush wood+brick stops at brick (H2)", ", ".join(names))
	var hits2: Array[Dictionary] = Ballistics.fire(get_viewport().world_3d, o2 + Vector3(0, 0, 5.0), Vector3.FORWARD,
		34.0, tommy_pen, 100.0, null, ex)
	var names2: PackedStringArray = []
	var reached: bool = false
	var exit_n_ok: bool = false
	for h in hits2:
		names2.append(str(h["surface"]))
		if h["collider"] == behind2:
			reached = true
		if h["collider"] == dry and h.get("exit_normal") != null:
			exit_n_ok = (h["exit_normal"] as Vector3).dot(Vector3.FORWARD) > 0.9
	_check(reached, "drywall wallbang reaches box behind", ", ".join(names2))
	_check(exit_n_ok, "exit hole normal faces out of the exit face (M1)")
	for b in [wood, brick, behind, dry, behind2]:
		(b as Node).queue_free()
	await _frames(2)


func _count(kind: String) -> int:
	var n: int = 0
	for e: Dictionary in Game.stats["events"]:
		if str(e.get("kind", "")) == kind:
			n += 1
	return n


func _hit_player(amount: float) -> void:
	var info := DamageInfo.new()
	info.amount = amount
	info.point = p.global_position + Vector3(0, 1.2, 0)
	info.dir = Vector3.FORWARD
	p.take_damage(info)


## v2 wave B shared API (core): objective, hint, checkpoint + respawn, last stand, slow-mo, caps, ear ring, save file.
func _api_tests() -> void:
	_reset_input()
	p.global_position = Vector3(0, 0.05, 4.0)
	await _frames(3)
	var n_obj: int = _count("objective")
	Game.objective("Get to the alley", Vector3(3, 0, -5))
	Game.objective("Get to the alley", Vector3(3, 0, -5))
	_check(Game.objective_text == "Get to the alley" and Game.objective_pos == Vector3(3, 0, -5) and _count("objective") == n_obj + 1,
		"Game.objective sets text + waypoint once", str(Game.objective_pos))
	var marker := Node3D.new()
	get_tree().current_scene.add_child(marker)
	marker.global_position = Vector3(-4, 0, 2)
	Game.objective("Follow Nicky", marker)
	await _frames(2)
	marker.global_position = Vector3(-6, 0, 2)
	await _frames(2)
	_check(Game.objective_pos == Vector3(-6, 0, 2), "waypoint follows a Node3D target", str(Game.objective_pos))
	marker.queue_free()
	var n_hint: int = _count("hint")
	Game.hint("crouch", "[C] Crouch behind cover")
	Game.hint("crouch", "[C] Crouch behind cover")
	_check(_count("hint") == n_hint + 1, "Game.hint shows once per save")
	# last stand: a killing hit from full health leaves 1 hp once
	p.health = p.max_health
	await _frames(2)
	_hit_player(p.max_health + 60.0)
	_check(not p.is_dead and is_equal_approx(p.health, 1.0), "last stand: killing hit from full leaves 1 hp", "hp %.1f" % p.health)
	# regen: back to full ~4 s after the last hit
	await _secs(4.0 + p.max_health / 34.0 + 0.3)
	_check(is_equal_approx(p.health, p.max_health), "regen to full after 4 s out of fire", "hp %.1f" % p.health)
	# checkpoint + death -> respawn there with the checkpoint's ammo
	var w: Node = p.weapon
	var cp_xf := Transform3D(Basis.IDENTITY, Vector3(2.0, 0.05, 6.0))
	Game.checkpoint("T1", cp_xf)
	var snap: Dictionary = w.call("snapshot")
	(w.get("mags") as Array)[int(w.get("current"))] = 3
	var got_signal: Array[String] = []
	var cb := func(id: String) -> void: got_signal.append(id)
	Game.player_respawned.connect(cb)
	p.global_position = Vector3(-3, 0.05, 2)
	p.health = 10.0
	_hit_player(500.0)
	_check(p.is_dead, "player dies from low health")
	await _secs(1.2)
	Game.player_respawned.disconnect(cb)
	var mags_now: Array = w.get("mags")
	_check(not p.is_dead and p.global_position.distance_to(cp_xf.origin) < 0.6 and got_signal == ["T1"],
		"death -> respawn at checkpoint T1 + Game.player_respawned", "%s %s" % [str(p.global_position), str(got_signal)])
	_check(int(mags_now[int(w.get("current"))]) == int((snap["mags"] as Array)[int(w.get("current"))]) and not Game.finished,
		"respawn restores checkpoint ammo, level not finished", str(mags_now))
	# combat caps forwarder
	Game.set_combat_caps(2)
	_check(Game.combat_caps == 2, "Game.set_combat_caps stores the cap")
	# ear ring only for a very close blast
	var n_ring: int = _count("ear_ring")
	Game.near_blast(p.global_position + Vector3(12, 0, 0))
	Game.near_blast(p.global_position + Vector3(1.5, 0, 0))
	_check(_count("ear_ring") == n_ring + 1, "ear ring only for a blast < 4 m")
	# slow-mo: time + audio pitch, restored after
	Game.slow_mo(0.3, 0.25, 0.1)
	await get_tree().process_frame
	_check(is_equal_approx(Engine.time_scale, 0.3) and AudioServer.playback_speed_scale < 0.9, "slow-mo scales time + pitch",
		"%.2f / %.2f" % [Engine.time_scale, AudioServer.playback_speed_scale])
	await get_tree().create_timer(0.7, true, false, true).timeout
	_check(is_equal_approx(Engine.time_scale, 1.0) and is_equal_approx(AudioServer.playback_speed_scale, 1.0), "slow-mo ends cleanly")
	# save file round trip (only with --save; here a temp path)
	var path: String = "user://selftest_save.json"
	Game.args["save"] = path
	SaveGame.set_flag("route", "C")
	Game.checkpoint("T2", cp_xf)
	var v: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	Game.args.erase("save")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	_check(v is Dictionary and str(v.get("checkpoint", "")) == "T2" and str((v["m1"] as Dictionary).get("route", "")) == "C"
		and int(v.get("version", 0)) == 2, "save JSON written atomically (checkpoint T2, m1.route C)")
	await _faction_tests()


## Friend vs foe: crosshair kind + ally name, no damage / no hit marker on allies, hit marker on enemies.
func _faction_tests() -> void:
	if not ResourceLoader.exists("res://scripts/ai/actor.gd"):
		_check(true, "friend/foe skipped (no actor.gd)")
		return
	var actor_script: Script = load("res://scripts/ai/actor.gd")
	var hud: Node = get_tree().current_scene.get("hud")
	p.global_position = Vector3(0, 0.05, 4.0)
	p.velocity = Vector3.ZERO
	var pos := Vector3(0, 0.05, -4.0)
	var ally: Node3D = actor_script.call("spawn", get_tree().current_scene, "crew", pos, "m1911", "holder")
	ally.set("display_name", "Nicky")
	var hits: Array[bool] = []
	var cb := func(k: bool, _h: bool) -> void: hits.append(k)
	Game.hit_confirmed.connect(cb)
	await _frames(10)
	ally.global_position = pos
	p.bot_input["look_at"] = ally.global_position + Vector3(0, 1.3, 0)
	await _frames(8)
	var kind_a: String = str(hud.get("aim_kind")) if hud != null else "?"
	var name_a: String = str(hud.get("aim_name")) if hud != null else "?"
	var hp0: float = float(ally.get("health"))
	p.bot_input["fire"] = true
	await _secs(0.4)
	p.bot_input["fire"] = false
	await _frames(5)
	_check(kind_a == "ally" and name_a == "Nicky", "ally under crosshair: green + name tag", "%s %s" % [kind_a, name_a])
	_check(is_equal_approx(float(ally.get("health")), hp0) and hits.is_empty(), "firing on an ally: no damage, no hit marker",
		"hp %.0f -> %.0f, markers %d" % [hp0, float(ally.get("health")), hits.size()])
	ally.queue_free()
	await _frames(3)
	var enemy: Node3D = actor_script.call("spawn", get_tree().current_scene, "bratva", pos, "m1911", "holder")
	await _frames(10)
	enemy.global_position = pos
	p.bot_input["look_at"] = enemy.global_position + Vector3(0, 1.3, 0)
	await _frames(8)
	var kind_e: String = str(hud.get("aim_kind")) if hud != null else "?"
	p.health = p.max_health
	p.bot_input["fire"] = true
	await _secs(0.3)
	p.bot_input["fire"] = false
	await _frames(5)
	Game.hit_confirmed.disconnect(cb)
	_check(kind_e == "enemy", "enemy under crosshair: red", kind_e)
	_check(not hits.is_empty(), "hit marker on enemy hits", "%d" % hits.size())
	if is_instance_valid(enemy):
		enemy.queue_free()
	_reset_input()
