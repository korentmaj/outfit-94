extends Node3D
## AI test arena: floor, walls, low/high cover with markers, a wood wall, a runtime-baked navmesh, a dummy
## target in groups player/crew/damageable, 4 bratva + 2 crew guards. Runs SIM_TIME simulated seconds,
## prints metrics, asserts, saves screenshots when rendering, then quits with 0 (pass) or 1 (fail).
## Run: $G --path $P --headless --fixed-fps 60 --script res://scripts/ai/ai_testbed_runner.gd
## (or main.gd with --map=aitest once it supports maps: add this node and it does the rest).

const Env := preload("res://scripts/ai/ai_env.gd")
const Cover := preload("res://scripts/ai/cover_system.gd")
const ActorScript := preload("res://scripts/ai/actor.gd")
const BrainScript := preload("res://scripts/ai/brain.gd")

const SIM_TIME := 40.0
const SPOT_A := Vector3(-1.0, 0.0, 13.0)
const SPOT_B := Vector3(6.0, 0.0, 13.0)
const SPOT_C := Vector3(-8.0, 0.0, 16.0)      # behind the wood wall
const PHASE_STRAFE := 8.0
const PHASE_WALL := 16.0
const WALL_ENTRY := Vector3(-2.0, 0.0, 16.5)

var region: NavigationRegion3D
var dummy: CharacterBody3D
var actors: Array = []
var sim_t: float = 0.0
var deaths: Array = []
var shots_taken: int = 0
var penetrated_hits: int = 0
var screenshots: Array = []
var _shot_times: Array = [14.0, 31.0, 20.0]   # third one is a close-up of a living actor
var _started: bool = false
var _rendering: bool = false
var _cam: Camera3D
var _wood_wall: StaticBody3D
var _ended: bool = false
var _wall_start: int = 0
var _frames: int = 0


func _ready() -> void:
	var args: Variant = Env.game_get(&"args", {})
	seed(int((args as Dictionary).get("seed", "94")) if args is Dictionary else 94)
	Env.ensure_game_signals()
	Cover.reset()
	BrainScript.reset_static()
	_rendering = DisplayServer.get_name() != "headless"
	var g: Node = Env.game()
	if g != null:
		g.connect("actor_died", func(a: Node, team: String) -> void: deaths.append([str(a.get("display_name")), team, sim_t]))
	_build_world()
	_build_dummy()
	region.bake_navigation_mesh(false)
	print("[aitest] navmesh polygons: ", region.navigation_mesh.get_polygon_count(), "  ballistics: ",
		"SHIM" if Env.ballistics() != null and Env.using_shim else "real")
	for i in 3:
		await get_tree().physics_frame
	_spawn_actors()
	_started = true


# ---------------------------------------------------------------- world

func _mat(c: Color) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	m.roughness = 0.85
	return m


func _box(pos: Vector3, size: Vector3, surface: String, col: Color, rot_y: float = 0.0) -> StaticBody3D:
	var b := StaticBody3D.new()
	b.collision_layer = 1
	b.set_meta("surface", surface)
	var cs := CollisionShape3D.new()
	var sh := BoxShape3D.new()
	sh.size = size
	cs.shape = sh
	b.add_child(cs)
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = size
	mi.mesh = bm
	mi.material_override = _mat(col)
	b.add_child(mi)
	b.position = pos
	b.rotation.y = rot_y
	region.add_child(b)
	return b


func _marker(pos: Vector3, threat_dir: Vector3, h: String, side: int) -> void:
	var m := Marker3D.new()
	m.add_to_group("cover")
	m.set_meta("cover_height", h)
	m.set_meta("peek_side", side)
	add_child(m)
	m.position = pos
	# -basis.z must face the threat.
	m.basis = Basis.looking_at(threat_dir.normalized(), Vector3.UP)


## Low box with markers on both long sides.
func _low_cover(c: Vector3, width: float = 1.8, surface: String = "wood") -> void:
	_box(c + Vector3(0, 0.55, 0), Vector3(width, 1.1, 0.5), surface, Color(0.4, 0.25, 0.14) if surface == "wood" else Color(0.5, 0.5, 0.48))
	_marker(c + Vector3(0, 0, 0.75), Vector3(0, 0, -1), "low", 0)    # south side, protects vs north
	_marker(c + Vector3(0, 0, -0.75), Vector3(0, 0, 1), "low", 0)    # north side, protects vs south


## Pillar with high-cover markers both sides, peeking left/right.
func _pillar(c: Vector3) -> void:
	_box(c + Vector3(0, 1.5, 0), Vector3(0.9, 3.0, 0.9), "concrete", Color(0.55, 0.53, 0.5))
	_marker(c + Vector3(0, 0, 0.85), Vector3(0, 0, -1), "high", 0)
	_marker(c + Vector3(0, 0, -0.85), Vector3(0, 0, 1), "high", 0)


## Side cover (box running along z) protecting against threats from the east or west.
func _side_cover(c: Vector3) -> void:
	_box(c + Vector3(0, 0.55, 0), Vector3(0.5, 1.1, 1.8), "concrete", Color(0.45, 0.45, 0.44))
	_marker(c + Vector3(0.75, 0, 0), Vector3(-1, 0, 0.6), "low", 0)
	_marker(c + Vector3(-0.75, 0, 0), Vector3(1, 0, 0.6), "low", 0)


func _build_world() -> void:
	region = NavigationRegion3D.new()
	var nm := NavigationMesh.new()
	nm.agent_radius = 0.5
	nm.agent_height = 2.0
	nm.agent_max_climb = 0.25
	nm.cell_size = 0.25
	nm.cell_height = 0.25
	nm.geometry_parsed_geometry_type = NavigationMesh.PARSED_GEOMETRY_STATIC_COLLIDERS
	nm.geometry_collision_mask = 1
	region.navigation_mesh = nm
	add_child(region)
	_box(Vector3(0, -0.5, 0), Vector3(44, 1, 56), "concrete", Color(0.32, 0.3, 0.28))
	_box(Vector3(0, 1.5, -27.5), Vector3(44, 3, 1), "brick", Color(0.42, 0.2, 0.15))
	_box(Vector3(0, 1.5, 27.5), Vector3(44, 3, 1), "brick", Color(0.42, 0.2, 0.15))
	_box(Vector3(-21.5, 1.5, 0), Vector3(1, 3, 56), "brick", Color(0.42, 0.2, 0.15))
	_box(Vector3(21.5, 1.5, 0), Vector3(1, 3, 56), "brick", Color(0.42, 0.2, 0.15))
	# Rows of low cover.
	for x in [-12.0, -6.0, 0.0, 6.0, 12.0]:
		_low_cover(Vector3(x, 0, -12), 1.8, "concrete" if int(x) % 12 == 0 else "wood")
	for x in [-9.0, -3.0, 3.0, 9.0]:
		_low_cover(Vector3(x, 0, -4), 1.8, "wood")
	for x in [-12.0, 0.0, 12.0]:
		_low_cover(Vector3(x, 0, 4), 1.8, "concrete")
	# Pillars (high cover).
	for c in [Vector3(-7, 0, -8), Vector3(7, 0, -8), Vector3(-1.5, 0, 0), Vector3(15, 0, 0), Vector3(-15, 0, 0)]:
		_pillar(c)
	# Flank lanes along the side walls.
	for z in [-6.0, 2.0, 9.0]:
		_side_cover(Vector3(-18, 0, z))
		_side_cover(Vector3(18, 0, z))
	# Wood wall the target hides behind (wallbang test). 0.1 m thick, Tommy .45 goes through.
	_wood_wall = _box(Vector3(-8, 1.3, 14.5), Vector3(9, 2.6, 0.1), "wood", Color(0.5, 0.33, 0.18))
	# Guard cover near the target.
	_low_cover(Vector3(4, 0, 17), 1.8, "concrete")
	_low_cover(Vector3(-2, 0, 19), 1.8, "concrete")
	# Light + environment + camera.
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-55, 35, 0)
	sun.shadow_enabled = true
	add_child(sun)
	var we := WorldEnvironment.new()
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.12, 0.13, 0.16)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.5, 0.5, 0.55)
	env.ambient_light_energy = 0.8
	we.environment = env
	add_child(we)
	_cam = Camera3D.new()
	_cam.fov = 60.0
	add_child(_cam)
	_cam.position = Vector3(0, 34, 26)
	_cam.look_at(Vector3(0, 0, 2), Vector3.UP)
	_cam.current = true


# ---------------------------------------------------------------- dummy target

func _build_dummy() -> void:
	var s := GDScript.new()
	s.source_code = DUMMY_SRC
	s.reload()
	dummy = CharacterBody3D.new()
	dummy.set_script(s)
	dummy.name = "DummyPlayer"
	add_child(dummy)
	dummy.global_position = SPOT_A
	dummy.rotation.y = 0.0   # facing -Z (toward the bratva)
	dummy.set("testbed", self)


const DUMMY_SRC := """
extends CharacterBody3D
var health: float = 100000.0
var max_health: float = 100.0
var is_crouching: bool = false
var lean: float = 0.0
var is_reloading: bool = false
var hits: int = 0
var pen_hits: int = 0
var damage_taken: float = 0.0
var testbed: Node = null
var goal: Vector3 = Vector3.ZERO
func _ready() -> void:
	add_to_group('player'); add_to_group('crew'); add_to_group('damageable')
	collision_layer = 2
	collision_mask = 1
	var cs := CollisionShape3D.new(); var sh := CapsuleShape3D.new(); sh.radius = 0.35; sh.height = 1.8
	cs.shape = sh; cs.position.y = 0.9; add_child(cs)
	var mi := MeshInstance3D.new(); var cm := CapsuleMesh.new(); cm.radius = 0.35; cm.height = 1.8; mi.mesh = cm
	mi.position.y = 0.9
	var m := StandardMaterial3D.new(); m.albedo_color = Color(0.9, 0.15, 0.1); m.emission_enabled = true
	m.emission = Color(0.6, 0.05, 0.02); mi.material_override = m; add_child(mi)
	goal = global_position
func get_eye_position() -> Vector3:
	return global_position + Vector3.UP * 1.62
func take_damage(info) -> void:
	hits += 1
	damage_taken += info.amount
	if info.penetrated:
		pen_hits += 1
func _physics_process(delta: float) -> void:
	var d: Vector3 = goal - global_position
	d.y = 0.0
	if d.length() > 0.1:
		velocity = d.normalized() * 3.0
	else:
		velocity = Vector3.ZERO
	velocity.y = -1.0
	move_and_slide()
"""


func _drive_dummy() -> void:
	if sim_t < PHASE_STRAFE:
		dummy.set("goal", SPOT_A)
	elif sim_t < PHASE_WALL:
		var g: Vector3 = dummy.get("goal")
		if dummy.global_position.distance_to(g) < 0.3 or (g != SPOT_A and g != SPOT_B):
			dummy.set("goal", SPOT_B if g == SPOT_A else SPOT_A)
	elif sim_t < PHASE_WALL + 1.8:
		dummy.set("goal", WALL_ENTRY)
	else:
		dummy.set("goal", SPOT_C)
		# The "player" fires from behind the wall every 1.5 s, so the bratva hear where he is.
		if int(sim_t * 60.0) % 90 == 0:
			Env.emit(&"shot_fired", [dummy, dummy.call("get_eye_position"), true])


# ---------------------------------------------------------------- actors

func _spawn_actors() -> void:
	var bratva: Array = [
		[Vector3(-6, 0, -22), "tommy", "assault"], [Vector3(-1, 0, -23), "ak", "assault"],
		[Vector3(4, 0, -22), "tommy", "flanker"], [Vector3(9, 0, -23), "m1911", "assault"],
	]
	for b in bratva:
		var a: Node = ActorScript.spawn(self, "bratva", b[0], b[1], b[2])
		actors.append(a)
	# Perf mode: --count=N adds bratva up to N actors in total.
	var args: Variant = Env.game_get(&"args", {})
	var want: int = int((args as Dictionary).get("count", "0")) if args is Dictionary else 0
	var extra: int = maxi(0, want - 6)
	for i in extra:
		var pos := Vector3(-15.0 + float(i % 8) * 4.0, 0, -25.0 + float(i / 8) * 1.5)
		actors.append(ActorScript.spawn(self, "bratva", pos, "tommy" if i % 2 == 0 else "ak", "assault"))
	for c in [[Vector3(-3, 0, 17), "tommy"], [Vector3(3, 0, 16), "m1911"]]:
		var g: Node = ActorScript.spawn(self, "crew", c[0], c[1], "guard")
		g.call("set_escort_target", dummy)
		actors.append(g)


# ---------------------------------------------------------------- run

func _physics_process(delta: float) -> void:
	if not _started or _ended:
		return
	sim_t += delta
	if _wall_start == 0:
		_wall_start = Time.get_ticks_usec()
	_frames += 1
	_drive_dummy()
	if OS.get_cmdline_user_args().has("--aidebug") and int(sim_t * 60.0) % 60 == 0:
		_debug_dump()
	if _rendering and not _shot_times.is_empty() and sim_t >= float(_shot_times[0]):
		_shot_times.pop_front()
		_screenshot()
	if sim_t >= SIM_TIME:
		_ended = true
		_finish()


func _debug_dump() -> void:
	var line: String = "[t=%4.1f]" % sim_t
	for a in actors:
		if not is_instance_valid(a) or bool(a.get("dead")):
			continue
		var b: RefCounted = a.get("brain")
		var pos: Vector3 = a.global_position
		line += " | %s %s (%.0f,%.0f) vis=%s mag=%d sup=%.1f" % [a.get("display_name"), a.get("state"), pos.x, pos.z,
			str(b.get("t_visible")), int(a.get("mag")), float(a.get("perception").get("suppression"))]
	print(line)


func _screenshot() -> void:
	var close: bool = screenshots.size() == 2
	if close:
		for a in actors:
			if is_instance_valid(a) and not bool(a.get("dead")) and a.get("team") == "bratva":
				var ap: Vector3 = (a as Node3D).global_position
				var fwd: Vector3 = -(a as Node3D).global_basis.z
				_cam.global_position = ap + fwd * 2.6 + Vector3(1.2, 1.7, 0)
				_cam.look_at(ap + Vector3.UP * 1.0, Vector3.UP)
				break
	await RenderingServer.frame_post_draw
	var idx: int = screenshots.size() + 1
	var path: String = ProjectSettings.globalize_path("res://screens/ai_%d.png" % idx)
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	var img: Image = get_viewport().get_texture().get_image()
	img.save_png(path)
	screenshots.append(path)
	print("[aitest] screenshot ", path)


func _finish() -> void:
	if _rendering:
		while not _shot_times.is_empty():
			_shot_times.pop_front()
			await _screenshot()
	var ok: bool = true
	var fails: Array = []
	print("")
	print("[aitest] ==== metrics after %.1f s simulated ====" % sim_t)
	print("[aitest] %-8s %-6s %-7s %-8s %5s %5s %4s %6s %6s %5s %5s %6s %5s %s" % ["name", "team", "weapon",
		"role", "shots", "hits", "wb", "cover%", "covers", "flank", "push", "kills", "hp", "state"])
	var total_flanks: int = 0
	var guard_kills: int = 0
	var any_wallbang: int = 0
	for a in actors:
		if not is_instance_valid(a):
			continue
		var st: Dictionary = a.get("ai_stats")
		var still: float = float(st["still_time"])
		var cov: float = float(st["cover_still_time"])
		var pct: float = 100.0 * cov / still if still > 0.01 else 0.0
		var team: String = a.get("team")
		print("[aitest] %-8s %-6s %-7s %-8s %5d %5d %4d %5.0f%% %6d %5d %5d %6d %5.0f %s  travel=%.1fm still=%.1fs" % [
			a.get("display_name"), team, a.get("weapon_id"), a.get("role"), int(st["shots"]), int(st["hits"]),
			int(st["wallbang_hits"]), pct, (st["covers_used"] as Dictionary).size(), int(st["flanks"]),
			int(st["pushes"]), int(st["kills"]), float(a.get("health")), a.get("state"), float(st["max_travel"]), still])
		total_flanks += int(st["flanks"])
		any_wallbang += int(st["wallbang_hits"])
		if team == "crew":
			guard_kills += int(st["kills"])
		if team == "bratva":
			if int(st["shots"]) == 0:
				ok = false
				fails.append("%s never fired" % a.get("display_name"))
			if still > 3.0 and pct < 50.0:
				ok = false
				fails.append("%s in cover only %.0f%% of still time" % [a.get("display_name"), pct])
		if float(st["max_travel"]) < 2.0:
			ok = false
			fails.append("%s stuck (travel %.1f m)" % [a.get("display_name"), float(st["max_travel"])])
	var d_hits: int = int(dummy.get("hits"))
	var d_pen: int = int(dummy.get("pen_hits"))
	print("[aitest] target: hits=%d penetrated(wallbang)=%d damage=%.0f" % [d_hits, d_pen, float(dummy.get("damage_taken"))])
	print("[aitest] flank attempts=%d  guard kills=%d  deaths=%s" % [total_flanks, guard_kills, str(deaths)])
	if total_flanks < 1:
		ok = false
		fails.append("no flank happened")
	if d_pen < 1:
		ok = false
		fails.append("no wallbang hit on the target behind the wood wall")
	var wall_ms: float = float(Time.get_ticks_usec() - _wall_start) / 1000.0
	print("[aitest] perf: %d actors, %d physics frames, %.2f ms per frame (whole process, headless=%s)" % [
		actors.size(), _frames, wall_ms / maxf(1.0, float(_frames)), str(not _rendering)])
	print("[aitest] RESULT: ", "PASS" if ok else "FAIL " + str(fails))
	get_tree().quit(0 if ok else 1)
