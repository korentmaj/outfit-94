extends Node
## --test=section_tour [--section=roofs|safehouse|all] [--shots=<abs dir>] [--perf_s=<s>]: for each section,
## Level.load_section(), save a PNG per tour point (HUD hidden), then fly a camera along the bot route for perf_s
## seconds at 1920x1080 (vsync off) and record avg / 1%-low / min fps. Writes <shots>/perf_sections.json, quits 0
## when every section kept avg >= 60 fps. Needs a rendering window (offscreen): --position -4000,-4000.

var out_dir: String = ""
var sections: Array = []
var perf_s: float = 15.0
var cam: Camera3D
var results: Dictionary = {}


func _ready() -> void:
	var args: Dictionary = Game.args
	out_dir = String(args.get("shots", ProjectSettings.globalize_path("res://screens/v2_sections")))
	DirAccess.make_dir_recursive_absolute(out_dir)
	var s: String = String(args.get("section", "all"))
	sections = ["roofs", "safehouse"] if s == "all" else [s]
	perf_s = float(args.get("perf_s", "15"))
	get_window().size = Vector2i(1920, 1080)
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	Engine.max_fps = 0
	_run.call_deferred()


func _frames(n: int) -> void:
	for i: int in n:
		await get_tree().process_frame


func _run() -> void:
	var level: Node3D = null
	for i: int in 900:
		var lv: Node = get_tree().get_first_node_in_group("level")
		if lv and lv.get("built") and lv.get("nav_baked"):
			level = lv
			break
		await get_tree().process_frame
	if level == null:
		get_tree().quit(1)
		return
	var hud: Node = get_tree().root.find_child("HUD", true, false)
	var all_ok: bool = true
	for sec: String in sections:
		await level.call("load_section", sec)
		if hud:
			for c: Node in hud.find_children("*", "CanvasLayer", true, false):
				(c as CanvasLayer).visible = false
			if hud is CanvasLayer:
				(hud as CanvasLayer).visible = false
		var dir: Node = level.get_node_or_null("Section")
		if cam == null or not is_instance_valid(cam):
			cam = Camera3D.new()
			cam.name = "SectionTourCam"
			cam.fov = 72.0
			cam.near = 0.05
			cam.far = 300.0
			get_tree().current_scene.add_child(cam)
		cam.make_current()
		await _frames(30)
		for p: Dictionary in level.get("tour_points"):
			var pos: Vector3 = p["pos"]
			cam.global_transform = Transform3D(Basis.looking_at((p["look"] as Vector3) - pos, Vector3.UP), pos)
			await _frames(45)
			await RenderingServer.frame_post_draw
			var path: String = out_dir.path_join(String(p["name"]) + ".png")
			var img: Image = get_viewport().get_texture().get_image()
			if img and img.save_png(path) == OK:
				print("[tour] saved ", path)
		# perf: populate the first fight so actors + muzzle lights count, then fly the route
		if dir and dir.has_method("_spawn_g1"):
			dir.call("_spawn_g1")
		var r: Dictionary = await _fly(level.get("bot_route"))
		results[sec] = r
		print("[tour] perf %s: %s" % [sec, JSON.stringify(r)])
		all_ok = all_ok and float(r.get("avg_fps", 0.0)) >= 60.0
	var f := FileAccess.open(out_dir.path_join("perf_sections.json"), FileAccess.WRITE)
	if f:
		f.store_string(JSON.stringify(results, "  "))
		f.close()
	print("[tour] RESULT %s" % ("PASS" if all_ok else "FAIL"))
	get_tree().quit(0 if all_ok else 1)


func _fly(route: Array) -> Dictionary:
	var curve := Curve3D.new()
	for p: Vector3 in route:
		curve.add_point(p + Vector3(0, 1.65, 0))
	var length: float = curve.get_baked_length()
	var frames: PackedFloat32Array = PackedFloat32Array()
	var t: float = 0.0
	var warm: float = 2.0
	while t < perf_s + warm:
		var dt: float = get_process_delta_time()
		await get_tree().process_frame
		t += dt
		var d: float = clampf((t / (perf_s + warm)) * length, 0.0, length)
		var p: Vector3 = curve.sample_baked(d)
		var ahead: Vector3 = curve.sample_baked(minf(d + 3.0, length))
		if ahead.distance_to(p) > 0.2:
			cam.global_transform = Transform3D(Basis.looking_at(ahead - p, Vector3.UP), p)
		if t > warm and dt > 0.0:
			frames.append(dt)
	if frames.is_empty():
		return {"avg_fps": 0.0}
	var sorted: Array = Array(frames)
	sorted.sort()
	var sum: float = 0.0
	for x: float in frames:
		sum += x
	var n: int = frames.size()
	var p99: float = float(sorted[clampi(int(n * 0.99), 0, n - 1)])
	return {"frames": n, "avg_fps": snappedf(float(n) / sum, 0.1), "low1_fps": snappedf(1.0 / p99, 0.1),
		"min_fps": snappedf(1.0 / float(sorted[n - 1]), 0.1),
		"draw_calls": RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME),
		"prims": RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_PRIMITIVES_IN_FRAME)}
