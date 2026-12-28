extends Node
## --shots=<abs dir>: after the level is built, visits the level's tour_points with its own camera,
## saves a PNG per viewpoint (+ one ADS shot if a Player exists), then quits 0.

var out_dir: String = ""
var cam: Camera3D


func _ready() -> void:
	var g: Node = get_node_or_null("/root/Game")
	var args: Dictionary = g.get("args") if g and g.get("args") is Dictionary else {}
	out_dir = String(args.get("shots", ProjectSettings.globalize_path("res://screens")))
	DirAccess.make_dir_recursive_absolute(out_dir)
	_run.call_deferred()


func _level() -> Node3D:
	for i: int in 600:
		var lv: Node = get_tree().get_first_node_in_group("level")
		if lv and lv.get("built") and lv.get("nav_baked"):
			return lv as Node3D
		await get_tree().process_frame
	return null


func _frames(n: int) -> void:
	for i: int in n:
		await get_tree().process_frame


func _run() -> void:
	var level: Node3D = await _level()
	if level == null:
		push_error("[tour] no level")
		get_tree().quit(1)
		return
	cam = Camera3D.new()
	cam.name = "TourCam"
	cam.fov = 70.0
	cam.near = 0.05
	cam.far = 200.0
	level.add_child(cam)
	cam.make_current()
	# seat the cast (guards + Morelli men) so the table shot has people in it
	var story0: Node = level.get("story")
	if story0 and (story0.get("allies") as Dictionary).is_empty():
		story0.call("_spawn_cast")
	var points: Array = level.get("tour_points")
	var saved: int = 0
	for p: Dictionary in points:
		var pos: Vector3 = p["pos"]
		cam.global_transform = Transform3D(Basis.looking_at((p["look"] as Vector3) - pos, Vector3.UP), pos)
		if p.get("storm", false):
			var story: Node = level.get("story")
			if story:
				story.call("trigger_storm")
			await get_tree().create_timer(2.2).timeout
		await _frames(40)
		await RenderingServer.frame_post_draw
		var path: String = out_dir.path_join(String(p["name"]) + ".png")
		var img: Image = get_viewport().get_texture().get_image()
		if img and img.save_png(path) == OK:
			saved += 1
			print("[tour] saved ", path)
	# ADS shot from the player's own camera, if the player exists
	var player: Node = get_tree().get_first_node_in_group("player")
	if player:
		var pcam: Camera3D = _find_cam(player)
		if pcam:
			pcam.make_current()
			if "bot_input" in player:
				var bi: Dictionary = player.get("bot_input")
				bi["ads"] = true
				player.set("bot_input", bi)
			await get_tree().create_timer(1.2).timeout
			await _frames(10)
			await RenderingServer.frame_post_draw
			var path2: String = out_dir.path_join("09_ads.png")
			if get_viewport().get_texture().get_image().save_png(path2) == OK:
				saved += 1
				print("[tour] saved ", path2)
	print("[tour] done, %d images" % saved)
	get_tree().quit(0 if saved >= points.size() else 1)


func _find_cam(n: Node) -> Camera3D:
	if n is Camera3D:
		return n
	for c in n.get_children():
		var r: Camera3D = _find_cam(c)
		if r:
			return r
	return null
