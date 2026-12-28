extends Node
## --test=slice_tour [--slice_shots=<abs dir>]: one 1920x1080 shot per area of the v2 slice, in play order:
## restaurant cutscene (the sit-down, real seated cast), dining fight, kitchen, alley + fire escape, then
## Level.load_section("roofs") (arrival, the window, mid window jump, apartment, stairwell) and "safehouse"
## (arrival, card table). Run with --nostory so the mission does not drive the camera. Quits 0 when done.

var out_dir: String = ""
var cam: Camera3D
var level: Node3D
var saved: int = 0


func _ready() -> void:
	out_dir = String(Game.args.get("slice_shots", ProjectSettings.globalize_path("res://screens/v2_slice")))
	DirAccess.make_dir_recursive_absolute(out_dir)
	get_window().size = Vector2i(1920, 1080)
	_run.call_deferred()


func _frames(n: int) -> void:
	for i: int in n:
		await get_tree().process_frame


func _shot(name: String, from: Vector3, at: Vector3, fov: float = 62.0, settle: int = 30) -> void:
	cam.make_current()
	cam.fov = fov
	cam.global_transform = Transform3D(Basis.looking_at(at - from, Vector3.UP), from)
	await _frames(settle)
	await _save(name)


func _save(name: String) -> void:
	await RenderingServer.frame_post_draw
	var path: String = out_dir.path_join(name + ".png")
	get_viewport().get_texture().get_image().save_png(path)
	saved += 1
	print("[slice_tour] ", path)


func _hud(on: bool) -> void:
	for n: Node in get_tree().root.find_children("*", "CanvasLayer", true, false):
		if n.name != "SectionFade":
			(n as CanvasLayer).visible = on


## Close shot of the first living actor of `group` (gun scale check): camera 2.6 m in front of him, chest high.
func _actor_shot(name: String, group: String) -> void:
	for n: Node in get_tree().get_nodes_in_group(group):
		if n is CharacterBody3D and not n.is_in_group("player") and is_instance_valid(n):
			var a: Node3D = n
			var f: Vector3 = -a.global_basis.z
			f.y = 0.0
			f = f.normalized() if f.length() > 0.1 else Vector3.FORWARD
			var side: Vector3 = f.cross(Vector3.UP)
			await _shot(name, a.global_position + f * 2.4 + side * 0.9 + Vector3(0, 1.45, 0), a.global_position + Vector3(0, 1.15, 0), 45.0, 6)
			return


func _run() -> void:
	for i: int in 900:
		var lv: Node = get_tree().get_first_node_in_group("level")
		if lv and lv.get("built") and lv.get("nav_baked"):
			level = lv
			break
		await get_tree().process_frame
	if level == null:
		push_error("[slice_tour] no level")
		get_tree().quit(1)
		return
	_hud(false)
	cam = Camera3D.new()
	cam.name = "SliceTourCam"
	cam.near = 0.05
	cam.far = 220.0
	level.add_child(cam)
	var story: Node = level.get("story")
	story.call("_spawn_cast_v2")
	story.call("_player_weapon", "holster")   # as in the cold open: no viewmodel floating at Vito's chair
	if story.has_method("_prewarm"):
		await story.call("_prewarm")
	await _frames(60)
	# 1. the sit-down (cold open C3): Vito's table, Carlo and his two men seated across
	await _shot("01_restaurant_cutscene_sitdown", Vector3(-15.2, 1.45, -17.6), Vector3(-9.4, 0.95, -19.0), 45.0, 45)
	await _shot("01b_restaurant_cutscene_vito", Vector3(-11.4, 1.5, -20.2), Vector3(-16.45, 1.0, -19.0), 45.0, 10)
	await _shot("02_restaurant_cutscene_carlo", Vector3(-11.6, 1.35, -19.0), Vector3(-9.0, 1.05, -19.0), 40.0, 10)
	# 2. dining fight: the first wave in the front door, the crew in cover
	await _shot("02b_sitdown_crew_closeup", Vector3(-13.4, 1.4, -20.4), Vector3(-16.45, 1.0, -19.0), 38.0, 10)
	await _actor_shot("03_crew_gun_closeup", "crew")
	level.call("shatter_front_windows")
	story.call("_wave", "d1", [[Vector3(-9.0, 0, -4.2), "ak", "assault"], [Vector3(-11.6, 0, -4.4), "m1911", "assault"]])
	await get_tree().create_timer(2.0).timeout
	await _shot("04_dining_fight", Vector3(-11.6, 1.6, -14.3), Vector3(-9.0, 1.2, -3.5), 62.0, 10)
	await _actor_shot("04b_bratva_gun_closeup", "bratva")
	# the same fight through the player's own camera: Thompson at the hip, then aimed down the sights
	var pl: Node3D = get_tree().get_first_node_in_group("player") as Node3D
	if pl:
		story.call("_player_weapon", "draw")
		pl.call("place", Transform3D(Basis.looking_at(Vector3(-9.0, 1.2, -3.5) - Vector3(-11.6, 1.2, -14.3), Vector3.UP), Vector3(-11.6, 0.05, -14.3)))
		pl.set("bot_input", {"move": Vector2.ZERO, "look_at": Vector3(-9.6, 1.3, -4.3), "fire": false, "ads": false})
		var pcam0: Camera3D = pl.get("camera")
		pcam0.make_current()
		_hud(true)
		await _frames(45)
		await _save("04c_dining_fight_hip")
		pl.bot_input["ads"] = true
		await _frames(50)
		await _save("04d_dining_fight_ads")
		pl.bot_input["ads"] = false
		pl.set("bot_input", {})
		_hud(false)
		story.call("_player_weapon", "holster")
	story.call("_clear_all_bratva")
	# 3. kitchen, 4. alley with the fire escape
	await _shot("05_kitchen", Vector3(-7.4, 1.75, -15.8), Vector3(2.5, 0.9, -21.5), 64.0, 40)
	await _shot("06_alley_fire_escape", Vector3(5.3, 1.7, -19.6), Vector3(7.6, 2.4, -8.8), 64.0, 40)
	# 5. route C: roofs section
	await level.call("load_section", "roofs")
	await _frames(60)
	var sec: Node = level.get_node_or_null("Section")
	var pts: Dictionary = {}
	for p: Dictionary in level.get("tour_points"):
		pts[String(p["name"])] = p
	for pair: Array in [["07_roofs_arrival", "roofs_01_arrival"], ["08_roofs_water_tower", "roofs_02_water_tower"],
			["09_roofs_the_window", "roofs_05_the_window"]]:
		if pts.has(pair[1]):
			await _shot(pair[0], pts[pair[1]]["pos"], pts[pair[1]]["look"], 64.0, 40)
	# window jump: the player at the window trigger, jump, shot through the player's camera mid-air
	var player: Node3D = get_tree().get_first_node_in_group("player") as Node3D
	var its: Dictionary = sec.get("interacts") if sec and sec.get("interacts") is Dictionary else {}
	if player and its.has("window"):
		var win: Dictionary = pts.get("roofs_05_the_window", {})
		if not win.is_empty():
			var pos: Vector3 = win["pos"]
			player.call("place", Transform3D(Basis.looking_at((win["look"] as Vector3) - pos, Vector3.UP), pos - Vector3(0, 1.65, 0)))
		(its["window"] as Node).set("enabled", true)
		var pcam: Camera3D = null
		for c: Node in player.find_children("*", "Camera3D", true, false):
			pcam = c
			break
		_hud(true)
		story.call("_player_weapon", "draw")
		sec.call("bot_interact", "window")
		await get_tree().create_timer(0.55).timeout
		if pcam:
			pcam.make_current()
		await _frames(2)
		await _save("10_window_jump_midair")
		_hud(false)
		await get_tree().create_timer(2.5).timeout
	for pair: Array in [["11_apartment", "roofs_06_apartment"], ["12_apartment_kitchen_couple", "roofs_07_kitchen_couple"],
			["13_stairwell", "roofs_08_stairwell"]]:
		if pts.has(pair[1]):
			await _shot(pair[0], pts[pair[1]]["pos"], pts[pair[1]]["look"], 64.0, 40)
	# 6. safe house
	await level.call("load_section", "safehouse")
	await _frames(60)
	pts.clear()
	for p: Dictionary in level.get("tour_points"):
		pts[String(p["name"])] = p
	for pair: Array in [["14_safehouse_arrival", "safe_01_arrival"], ["15_safehouse_card_table", "safe_02_card_table"],
			["16_safehouse_window", "safe_05_window_pov"]]:
		if pts.has(pair[1]):
			await _shot(pair[0], pts[pair[1]]["pos"], pts[pair[1]]["look"], 64.0, 40)
	# safe house through the player's camera, Thompson at the hip
	if player and pts.has("safe_01_arrival"):
		var a: Dictionary = pts["safe_01_arrival"]
		var flat: Vector3 = (a["look"] as Vector3) - (a["pos"] as Vector3)
		flat.y = 0.0
		story.call("_player_weapon", "draw")
		player.call("place", Transform3D(Basis.looking_at(flat, Vector3.UP), (a["pos"] as Vector3) - Vector3(0, 1.6, 0)))
		(player.get("camera") as Camera3D).make_current()
		_hud(true)
		await _frames(45)
		await _save("17_safehouse_gun_hip")
	print("[slice_tour] RESULT %d shots in %s" % [saved, out_dir])
	get_tree().quit(0)
