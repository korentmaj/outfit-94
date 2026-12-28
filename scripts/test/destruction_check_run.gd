extends Node
## Runs inside the tree (so class_name scripts that use the Game autoload compile). Booted by destruction_check.gd.

var out: String = ""
var main: Node3D
var cam: Camera3D
var fails: Array[String] = []
var rng := RandomNumberGenerator.new()


func start(p_main: Node3D, p_out: String) -> void:
	main = p_main
	out = p_out
	rng.seed = 1994
	cam = Camera3D.new()
	cam.fov = 70.0
	cam.near = 0.05
	main.add_child(cam)
	cam.make_current()
	_glass_check()   # before the story's storm shatters the front windows itself
	await get_tree().create_timer(7.5).timeout   # the story's intro card covers the screen for ~6 s
	await _run()


func _frames(n: int) -> void:
	for i: int in n:
		await get_tree().process_frame


func _shot(name: String) -> void:
	await _frames(4)
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(out + "/" + name)
	print("[destruction] saved ", out + "/" + name)


func _look(from: Vector3, at: Vector3) -> void:
	cam.global_position = from
	cam.look_at(at, Vector3.UP)


func _fire(from: Vector3, to: Vector3, dmg: float = 34.0, pen: float = 22.0, spread: float = 0.0, who: Node = null) -> Array[Dictionary]:
	var d: Vector3 = (to - from).normalized()
	if spread > 0.0:
		d = (d + Vector3(rng.randf_range(-1, 1), rng.randf_range(-1, 1), rng.randf_range(-1, 1)) * spread).normalized()
	var ex: Array[RID] = []
	return Ballistics.fire(main.get_world_3d(), from, d, dmg, pen, 60.0, who, ex)


func _spray(from: Vector3, at: Vector3, n: int, radius: float, axis_u: Vector3) -> void:
	for i: int in n:
		var a: float = float(i) * 0.9
		var r: float = radius * sqrt(float(i) / float(maxi(n - 1, 1)))
		_fire(from, at + axis_u * cos(a) * r + Vector3.UP * sin(a) * r * 0.8, 34.0, 22.0, 0.004)
		await _frames(3)


func _wall_of(c: Variant) -> DestructiblePanel:
	return c as DestructiblePanel if c is DestructiblePanel else null


func _check(ok: bool, what: String) -> void:
	print("[destruction] ", "PASS " if ok else "FAIL ", what)
	if not ok:
		fails.append(what)


func _shotgun(from: Vector3, at: Vector3) -> void:
	for k: int in 8:
		_fire(from, at, 14.0, 9.0, 0.025, shooter)
	await _frames(3)


var shooter: Node3D = null


func _run() -> void:
	shooter = Node3D.new()
	shooter.name = "TestShotgunner"
	main.add_child(shooter)
	var walls: Array[Node] = get_tree().get_nodes_in_group("destructible")
	var panels: int = 0
	for n: Node in walls:
		panels += 1 if n is DestructiblePanel else 0
	print("[destruction] destructibles in level: ", walls.size(), "  panels: ", panels)
	_check(panels >= 30, "level has destructible panels (%d)" % panels)
	# 1. dining -> kitchen drywall (z = -15, x -8..0), seen from the dining room
	_look(Vector3(-3.2, 1.6, -11.0), Vector3(-4.0, 1.3, -15.0))
	await _shot("game_01_kitchen_wall_before.png")
	var gun := Vector3(-4.0, 1.4, -12.5)
	var tgt := Vector3(-4.0, 1.4, -18.0)
	var h0: Array[Dictionary] = _fire(gun, tgt)
	var w: DestructiblePanel = _wall_of(h0[0]["collider"]) if h0.size() > 0 else null
	_check(w != null and str(h0[0]["surface"]) == "drywall", "intact kitchen wall is hit first (drywall panel)")
	var dmg_after: float = float(h0[1]["damage"]) if h0.size() > 1 else -1.0
	_check(h0.size() > 1 and bool(h0[1]["penetrated"]) and absf(dmg_after - 34.0 * 0.75 * 0.6) < 0.01, "behind intact drywall the bullet keeps 34 x 0.75 x 0.6 (%.2f)" % dmg_after)
	await _spray(gun, Vector3(-4.0, 1.4, -15.0), 40, 0.3, Vector3.RIGHT)
	await _shotgun(Vector3(-4.9, 1.0, -12.5), Vector3(-4.9, 0.8, -15.0))
	await _shotgun(Vector3(-3.1, 1.9, -12.5), Vector3(-3.1, 1.9, -15.0))
	await _frames(3)
	var h1: Array[Dictionary] = _fire(gun, tgt)
	var through: bool = h1.is_empty() or _wall_of(h1[0]["collider"]) == null
	_check(through, "after a drum the same ray passes the hole (first hit: %s)" % (str(h1[0]["collider"].name) if not h1.is_empty() else "nothing"))
	_check(h1.is_empty() or (absf(float(h1[0]["damage"]) - 34.0) < 0.01 and not bool(h1[0]["penetrated"])), "through the hole: full damage, not penetrated")
	print("[destruction] cells destroyed so far: ", DestructiblePanel.totals["cells_destroyed"])
	await _frames(30)
	_look(Vector3(-3.2, 1.6, -11.0), Vector3(-4.0, 1.3, -15.0))
	await _shot("game_02_kitchen_wall_after.png")
	_look(Vector3(-4.0, 1.45, -13.4), Vector3(-4.0, 1.25, -19.0))
	await _shot("game_03_through_hole_into_kitchen.png")
	_look(Vector3(-2.6, 1.5, -17.2), Vector3(-4.0, 1.3, -15.0))
	await _shot("game_04_hole_from_kitchen_studs.png")
	# 2. coat-room partition in the dining room: the east side (x = -15.07, z -5..-3) faces the tables
	_look(Vector3(-11.6, 1.6, -6.6), Vector3(-15.07, 1.2, -3.9))
	await _shot("game_05_coat_room_before.png")
	var cg := Vector3(-13.9, 1.4, -3.45)
	await _spray(cg, Vector3(-15.07, 1.35, -3.45), 30, 0.35, Vector3.BACK)
	await _shotgun(Vector3(-13.9, 0.8, -3.5), Vector3(-15.07, 0.7, -3.5))
	await _spray(Vector3(-13.9, 2.25, -4.4), Vector3(-15.07, 2.25, -4.4), 6, 0.05, Vector3.BACK)
	await _frames(40)
	_look(Vector3(-11.6, 1.6, -6.6), Vector3(-15.07, 1.2, -3.9))
	await _shot("game_06_coat_room_after.png")
	var sight := PhysicsRayQueryParameters3D.create(Vector3(-13.9, 1.35, -3.45), Vector3(-17.5, 1.35, -3.45), 1 | 2 | 4)
	var sr: Dictionary = main.get_world_3d().direct_space_state.intersect_ray(sight)
	_check(sr.is_empty() or not (sr["collider"] is DestructiblePanel), "AI sight ray passes the coat-room hole (%s)" % (str(sr["collider"].name) if not sr.is_empty() else "clear"))
	# 3. back room wood wall from the dining side
	await _spray(Vector3(-14.5, 1.5, -12.0), Vector3(-14.5, 1.5, -15.0), 40, 0.3, Vector3.RIGHT)
	await _frames(30)
	_look(Vector3(-14.0, 1.6, -17.6), Vector3(-14.5, 1.3, -15.0))
	await _shot("game_07_backroom_wood_wall_from_inside.png")
	# 4. kitchen swing doors take holes, a chair splinters
	var doors: int = 0
	var door_gone: int = 0
	for n: Variant in walls:
		if is_instance_valid(n) and n is DestructiblePanel and str((n as Node).name).begins_with("SwingDoor"):
			doors += 1
			var d: DestructiblePanel = n
			var p: Vector3 = d.to_global(Vector3(d.size.x * 0.5, d.size.y * 0.5, 0.0))
			var nrm: Vector3 = d.global_transform.basis.z
			for i: int in 4:
				_fire(p + nrm * 2.0, p)
			door_gone += d.cell_count() - d.left
	_check(doors >= 2 and door_gone > 0, "swing doors take holes (%d panels, %d cells)" % [doors, door_gone])
	var chairs: int = 0
	var broke: bool = false
	for n: Variant in walls:
		if not is_instance_valid(n):
			continue
		if n is DestructibleProp:
			chairs += 1
			if not broke:
				var c: Vector3 = (n as DestructibleProp).get_child(0).global_position
				for i: int in 4:
					_fire(c + Vector3(0, 1.0, 1.5), c)
				broke = (n as DestructibleProp).is_broken
	_check(chairs >= 10 and broke, "back-room chairs splinter (%d chairs)" % chairs)
	var fx: DestructionFx = DestructionFx.instance()
	print("[destruction] fx ", fx.stats if fx else {}, "  panels ", DestructiblePanel.totals)
	print("[destruction] RESULT ", "PASS" if fails.is_empty() else "FAIL " + str(fails))
	get_tree().quit(0 if fails.is_empty() else 1)


func _glass_check() -> void:
	var walls: Array[Node] = get_tree().get_nodes_in_group("destructible")
	var panes: int = 0
	var shattered: bool = false
	for n: Variant in walls:
		if not is_instance_valid(n):
			continue
		if n is DestructibleGlass:
			panes += 1
			if not shattered:
				var gp: Vector3 = (n as Node3D).global_position
				_fire(gp + Vector3(0, 0, -2.0), gp)
				shattered = (n as DestructibleGlass).broken
	_check(panes == 6 and shattered, "front panes shatter on a hit (%d panes)" % panes)
