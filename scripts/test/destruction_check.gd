extends SceneTree
## S10 destruction check on the real level (DestructiblePanel walls, doors; DestructibleGlass, DestructibleProp):
##   godot --path P --audio-driver Dummy --position -4000,-4000 --resolution 1280x720 -s res://scripts/test/destruction_check.gd -- --out=<dir>
## Sprays the kitchen drywall, the dining coat-room partition, the back-room wood wall, the swing doors, a chair
## and a front pane with Ballistics.fire, checks a hole lets bullets and sight through, saves before/after PNGs.


func _initialize() -> void:
	var main := Node3D.new()
	main.name = "Main"
	root.add_child.call_deferred(main)
	_boot.call_deferred(main)


func _boot(main: Node3D) -> void:
	await process_frame
	var out: String = ""
	for a: String in OS.get_cmdline_user_args():
		if a.begins_with("--out="):
			out = a.substr(6)
	if out == "":
		out = ProjectSettings.globalize_path("res://screens/destruction")
	DirAccess.make_dir_recursive_absolute(out)
	var g: Node = root.get_node_or_null("Game")
	if g and "test_mode" in g:
		g.set("test_mode", true)
	var level: Node3D = load("res://scripts/level/level.gd").new()
	main.add_child(level)
	level.call("build")
	load("res://scripts/fx/post_fx.gd").call("apply", main)
	current_scene = main
	for i: int in 600:
		if level.get("built") and level.get("nav_baked"):
			break
		await process_frame
	var run: Node = load("res://scripts/test/destruction_check_run.gd").new()
	run.name = "DestructionCheck"
	main.add_child(run)
	run.call("start", main, out)
