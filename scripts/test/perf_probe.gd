extends Node
## --test=perf: flies a camera along the level's bot route for 30 s at 1920x1080 and writes
## min / avg / 1%-low fps to --report (default res://screens/perf.json). Window is off-screen but renders.

const DURATION := 30.0
const WARMUP := 3.0

var cam: Camera3D
var curve := Curve3D.new()
var frames: PackedFloat32Array = PackedFloat32Array()
var gpu_ms: PackedFloat32Array = PackedFloat32Array()
var cpu_ms: PackedFloat32Array = PackedFloat32Array()
var hitches: Array = []
var proc_ms: PackedFloat32Array = PackedFloat32Array()   # main thread: _process + _physics_process time per frame
var phys_ms: PackedFloat32Array = PackedFloat32Array()
var t: float = 0.0
var running: bool = false
var report_path: String = ""


func _ready() -> void:
	var g: Node = get_node_or_null("/root/Game")
	var args: Dictionary = g.get("args") if g and g.get("args") is Dictionary else {}
	report_path = String(args.get("report", ProjectSettings.globalize_path("res://screens/perf.json")))
	if report_path.get_file() == "playthrough.json":
		report_path = report_path.get_base_dir().path_join("perf.json")
	var res: String = String(args.get("perf_res", "1920x1080"))
	var wh: PackedStringArray = res.split("x")
	get_window().size = Vector2i(int(wh[0]), int(wh[1]))
	Engine.max_fps = 0
	_start.call_deferred()


func _start() -> void:
	var level: Node3D = null
	for i: int in 600:
		var lv: Node = get_tree().get_first_node_in_group("level")
		if lv and lv.get("built") and lv.get("nav_baked"):
			level = lv
			break
		await get_tree().process_frame
	if level == null:
		get_tree().quit(1)
		return
	var route: Array = level.get("bot_route")
	for p: Vector3 in route:
		curve.add_point(p + Vector3(0, 1.65, 0))
	cam = Camera3D.new()
	cam.fov = 75.0
	cam.far = 200.0
	level.add_child(cam)
	cam.make_current()
	# populate: storm + street enemies so actors/lights/particles are part of the measurement
	var story: Node = level.get("story")
	if story and story.get("v1") == false and story.has_method("_wave"):
		# v2 mission: what the player really meets in the dining room: the cast, shattered front windows, wave d1 (2 men)
		# plus the kitchen wave (3) so actors, lights, glass and particles are part of the measurement
		story.call("_spawn_cast_v2")
		await story.call("_prewarm")   # the game compiles the level's shaders during the cold open
		level.call("shatter_front_windows")
		story.call("_wave", "d1", [[Vector3(-9.0, 0, -4.2), "ak", "assault"], [Vector3(-11.6, 0, -4.4), "m1911", "assault"]])
		story.call("_wave", "kitchen", [[Vector3(6.0, 0, -19.4), "ak", "assault"], [Vector3(6.8, 0, -18.4), "shotgun", "assault"],
			[Vector3(7.4, 0, -20.4), "ak", "flanker"]])
	elif story:
		story.call("trigger_storm")
		story.call("_start_street")
	RenderingServer.viewport_set_measure_render_time(get_viewport().get_viewport_rid(), true)
	running = true


func _process(delta: float) -> void:
	if not running:
		return
	t += delta
	var len: float = curve.get_baked_length()
	var d: float = clampf(t / DURATION, 0.0, 1.0) * len
	var p: Vector3 = curve.sample_baked(d)
	var ahead: Vector3 = curve.sample_baked(min(len, d + 3.0))
	ahead.y = p.y - 0.2
	if Vector2(ahead.x - p.x, ahead.z - p.z).length() > 0.3:
		cam.global_transform = Transform3D(Basis.looking_at(ahead - p, Vector3.UP), p)
	if t > WARMUP:
		frames.append(delta)
		if delta > 0.025 and hitches.size() < 40:
			hitches.append([snappedf(t - WARMUP, 0.01), snappedf(delta * 1000.0, 0.1), "%.0f,%.0f" % [p.x, p.z]])
		var vp: RID = get_viewport().get_viewport_rid()
		gpu_ms.append(RenderingServer.viewport_get_measured_render_time_gpu(vp))
		cpu_ms.append(RenderingServer.viewport_get_measured_render_time_cpu(vp) + RenderingServer.get_frame_setup_time_cpu())
		proc_ms.append(Performance.get_monitor(Performance.TIME_PROCESS) * 1000.0)
		phys_ms.append(Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS) * 1000.0)
	if t >= DURATION + WARMUP:
		running = false
		_finish()


func _finish() -> void:
	var sorted: Array = Array(frames)
	sorted.sort()
	var n: int = sorted.size()
	var total: float = 0.0
	for f: float in sorted:
		total += f
	var avg_fps: float = float(n) / max(total, 0.0001)
	var worst: float = sorted[n - 1] if n > 0 else 0.0
	var k: int = max(1, int(n * 0.01))
	var slow: float = 0.0
	for i: int in k:
		slow += sorted[n - 1 - i]
	var low1: float = float(k) / max(slow, 0.0001)
	var g: Array = Array(gpu_ms)
	g.sort()
	var gsum: float = 0.0
	for v: float in g:
		gsum += v
	var csum: float = 0.0
	for v: float in cpu_ms:
		csum += v
	var out := {
		"gpu_ms_avg": snappedf(gsum / max(1, g.size()), 0.01),
		"gpu_ms_p99": snappedf(g[int(g.size() * 0.99)] if g.size() > 0 else 0.0, 0.01),
		"render_cpu_ms_avg": snappedf(csum / max(1, cpu_ms.size()), 0.01),
		"process_ms_avg": snappedf(_avg(proc_ms), 0.01), "physics_ms_avg": snappedf(_avg(phys_ms), 0.01),
		"vsync": DisplayServer.window_get_vsync_mode(),
		"gpu_fps_equiv": snappedf(1000.0 / max(0.01, gsum / max(1, g.size())), 0.1),
		"resolution": "%dx%d" % [get_window().size.x, get_window().size.y],
		"frames": n, "seconds": DURATION,
		"fps_avg": snappedf(avg_fps, 0.1), "fps_min": snappedf(1.0 / max(worst, 0.0001), 0.1),
		"fps_1pct_low": snappedf(low1, 0.1),
		"gpu": RenderingServer.get_video_adapter_name(),
		"hitches_over_25ms": hitches,
		"fx": "off" if String(_args().get("fx", "on")) == "off" else "on",
		"draw_calls_last": RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME),
		"objects_last": RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_OBJECTS_IN_FRAME),
		"vram_mb": snappedf(float(RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_VIDEO_MEM_USED)) / 1048576.0, 0.1),
	}
	DirAccess.make_dir_recursive_absolute(report_path.get_base_dir())
	var f := FileAccess.open(report_path, FileAccess.WRITE)
	if f:
		f.store_string(JSON.stringify(out, "  "))
		f.close()
	print("[perf] ", JSON.stringify(out))
	get_tree().quit(0)


func _args() -> Dictionary:
	var g: Node = get_node_or_null("/root/Game")
	return g.get("args") if g and g.get("args") is Dictionary else {}


func _avg(a: PackedFloat32Array) -> float:
	var t: float = 0.0
	for v: float in a:
		t += v
	return t / maxf(1.0, float(a.size()))
