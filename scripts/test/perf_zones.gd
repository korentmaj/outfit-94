extends SceneTree
## Per-zone frame-time breakdown at 1920x1080 (perf agent tool).
##   godot --path P --audio-driver Dummy --position -4000,-4000 --resolution 1920x1080 -s res://scripts/test/perf_zones.gd -- --test=perfzones --report=<file.json> [--perfoff=...]
## Boots scenes/main.tscn (player, HUD, viewmodel included), then parks a camera at each zone and samples
## 150 frames: wall delta, CPU process/physics time, viewport CPU/GPU render time, frame setup, draw calls, primitives.

const WARM := 40
const SAMPLE := 150

var zones: Array = [
	{"name": "back_room", "pos": Vector3(-8.7, 1.7, -16.0), "look": Vector3(-14.5, 0.9, -19.8)},
	{"name": "dining", "pos": Vector3(-15.0, 1.75, -13.4), "look": Vector3(-3.0, 1.0, -4.6)},
	{"name": "kitchen", "pos": Vector3(-7.4, 1.75, -15.8), "look": Vector3(2.5, 0.9, -21.5)},
	{"name": "alley", "pos": Vector3(5.0, 1.7, -24.6), "look": Vector3(7.0, 1.4, -3.0)},
	{"name": "street_wide", "pos": Vector3(-22.0, 3.0, 11.5), "look": Vector3(6.0, 1.4, -1.0)},
	{"name": "street_cars", "pos": Vector3(8.6, 1.65, -0.2), "look": Vector3(20.0, 0.9, 7.0)},
	{"name": "fight_dining", "pos": Vector3(-11.6, 1.6, -14.3), "look": Vector3(-9.0, 1.2, -3.5), "storm": true},
	{"name": "fight_street", "pos": Vector3(6.5, 1.7, -4.0), "look": Vector3(18.0, 1.0, 6.0), "street": true},
]
var shots: int = 0


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	root.size = Vector2i(1920, 1080)
	Engine.max_fps = 0
	var main: Node = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	var g: Node = root.get_node_or_null("Game")
	var args: Dictionary = g.get("args") if g else {}
	if g:
		g.connect("shot_fired", func(_s: Node, _p: Vector3, _l: bool) -> void: shots += 1)
	var level: Node = null
	for i: int in 900:
		await process_frame
		level = get_first_node_in_group("level")
		if level and level.get("built") and level.get("nav_baked"):
			break
	if level == null:
		print("[perfzones] no level")
		quit(1)
		return
	var vp: RID = root.get_viewport_rid()
	RenderingServer.viewport_set_measure_render_time(vp, true)
	var cam := Camera3D.new()
	cam.fov = 75.0
	cam.far = 200.0
	(level as Node3D).add_child(cam)
	var story: Node = level.get("story")
	# The bratva crew arrives on a story timer: wait for it (max 20 s) so every zone has the same
	# actor count however fast the frames run (pass 1 had 11 by luck of slow frames, pass 2 had 3).
	var t_wait: int = Time.get_ticks_msec()
	while get_nodes_in_group("bratva").size() + get_nodes_in_group("crew").size() - 1 < 11 and Time.get_ticks_msec() - t_wait < 20000:
		await process_frame
	var out: Array = []
	for z: Dictionary in zones:
		if z.get("storm", false) and story:
			story.call("trigger_storm")
		if z.get("street", false) and story:
			story.call("_start_street")
		cam.make_current()
		cam.global_transform = Transform3D(Basis.looking_at(z["look"] - z["pos"], Vector3.UP), z["pos"])
		for i: int in (WARM + (180 if (z.get("storm", false) or z.get("street", false)) else 0)):
			await process_frame
			cam.make_current()
		shots = 0
		var acc := {"wall": PackedFloat64Array(), "proc": 0.0, "phys": 0.0, "rcpu": 0.0, "rgpu": 0.0, "setup": 0.0, "dc": 0.0, "prim": 0.0, "obj": 0.0}
		for i: int in SAMPLE:
			var t0: int = Time.get_ticks_usec()
			await process_frame
			acc["wall"].append(float(Time.get_ticks_usec() - t0) / 1000.0)
			acc["proc"] += Performance.get_monitor(Performance.TIME_PROCESS) * 1000.0
			acc["phys"] += Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS) * 1000.0
			acc["rcpu"] += RenderingServer.viewport_get_measured_render_time_cpu(vp)
			acc["rgpu"] += RenderingServer.viewport_get_measured_render_time_gpu(vp)
			acc["setup"] += RenderingServer.get_frame_setup_time_cpu()
			acc["dc"] += RenderingServer.viewport_get_render_info(vp, RenderingServer.VIEWPORT_RENDER_INFO_TYPE_VISIBLE, RenderingServer.VIEWPORT_RENDER_INFO_DRAW_CALLS_IN_FRAME)
			acc["prim"] += RenderingServer.viewport_get_render_info(vp, RenderingServer.VIEWPORT_RENDER_INFO_TYPE_VISIBLE, RenderingServer.VIEWPORT_RENDER_INFO_PRIMITIVES_IN_FRAME)
			acc["obj"] += RenderingServer.viewport_get_render_info(vp, RenderingServer.VIEWPORT_RENDER_INFO_TYPE_VISIBLE, RenderingServer.VIEWPORT_RENDER_INFO_OBJECTS_IN_FRAME)
		var w: Array = Array(acc["wall"])
		w.sort()
		var n: float = float(SAMPLE)
		var sh_dc: int = RenderingServer.viewport_get_render_info(vp, RenderingServer.VIEWPORT_RENDER_INFO_TYPE_SHADOW, RenderingServer.VIEWPORT_RENDER_INFO_DRAW_CALLS_IN_FRAME)
		var actors: int = get_nodes_in_group("bratva").size() + get_nodes_in_group("crew").size() - 1
		var r := {
			"zone": z["name"],
			"wall_ms_avg": snappedf(_sum(w) / n, 0.01), "wall_ms_p95": snappedf(w[int(n * 0.95)], 0.01), "wall_ms_max": snappedf(w[w.size() - 1], 0.01),
			"cpu_process_ms": snappedf(acc["proc"] / n, 0.01), "cpu_physics_ms": snappedf(acc["phys"] / n, 0.01),
			"render_cpu_ms": snappedf(acc["rcpu"] / n, 0.01), "gpu_ms": snappedf(acc["rgpu"] / n, 0.01),
			"frame_setup_ms": snappedf(acc["setup"] / n, 0.01),
			"draw_calls": int(acc["dc"] / n), "shadow_draw_calls": sh_dc, "primitives": int(acc["prim"] / n), "objects": int(acc["obj"] / n),
			"actors": actors, "shots_in_window": shots,
		}
		if args.has("zoneshots"):
			var img: Image = root.get_texture().get_image()
			img.save_png(String(args["zoneshots"]).path_join("%s.png" % z["name"]))
		if args.has("ablate"):
			r["ablate"] = await _ablate()
		print("[perfzones] ", JSON.stringify(r))
		out.append(r)
	var rep: String = String(args.get("report", ProjectSettings.globalize_path("res://screens/perfzones.json")))
	var f := FileAccess.open(rep, FileAccess.WRITE)
	if f:
		f.store_string(JSON.stringify({"gpu": RenderingServer.get_video_adapter_name(), "perfoff": String(args.get("perfoff", "")), "zones": out}, "  "))
		f.close()
	quit(0)


## Script-cost ablation: wall ms with one system's process callbacks paused for 60 frames each.
## delta vs "none" ~= that system's CPU share per frame (noisy under shared load, so 3 rounds, min).
func _ablate() -> Dictionary:
	var sets := {
		"none": [],
		"actors": get_nodes_in_group("actors"),
		"player": get_nodes_in_group("player"),
		"hud": [root.get_node_or_null("Main/HUD")],
		"snow_story": _level_misc(),
	}
	var best := {}
	for round_i: int in 3:
		for k: String in sets:
			var nodes: Array = sets[k]
			for n: Variant in nodes:
				if n is Node and is_instance_valid(n):
					(n as Node).process_mode = Node.PROCESS_MODE_DISABLED
			for i: int in 10:
				await process_frame
			var t0: int = Time.get_ticks_usec()
			for i: int in 60:
				await process_frame
			var ms: float = float(Time.get_ticks_usec() - t0) / 1000.0 / 60.0
			for n: Variant in nodes:
				if n is Node and is_instance_valid(n):
					(n as Node).process_mode = Node.PROCESS_MODE_INHERIT
			best[k] = minf(float(best.get(k, 1e9)), ms)
	for k: String in best:
		best[k] = snappedf(best[k], 0.01)
	return best


func _level_misc() -> Array:
	var out: Array = []
	var lv: Node = get_first_node_in_group("level")
	if lv:
		out.append(lv.get("snow"))
		out.append(lv.get("story"))
	return out


func _sum(a: Array) -> float:
	var s: float = 0.0
	for v: float in a:
		s += v
	return s
