extends SceneTree
## Level-only boot for look/perf tests when main.gd is not wired yet:
##   godot --path P -s res://scripts/test/standalone.gd -- --shots=<dir> | --test=perf
## Builds Level + PostFx under a "Main" node and attaches the requested test node.

func _initialize() -> void:
	var main := Node3D.new()
	main.name = "Main"
	root.add_child.call_deferred(main)
	_boot.call_deferred(main)


func _boot(main: Node3D) -> void:
	await process_frame
	var args: Dictionary = {}
	var g: Node = root.get_node_or_null("Game")
	if g and g.get("args") is Dictionary:
		args = g.get("args")
	if g and "test_mode" in g:
		g.set("test_mode", true)
	var level: Node3D = load("res://scripts/level/level.gd").new()
	main.add_child(level)
	level.call("build")
	load("res://scripts/fx/post_fx.gd").call("apply", main)
	if args.has("shots"):
		var tour: Node = load("res://scripts/test/screenshot_tour.gd").new()
		tour.name = "ScreenshotTour"
		main.add_child(tour)
	elif String(args.get("test", "")) == "perf":
		var probe: Node = load("res://scripts/test/perf_probe.gd").new()
		probe.name = "PerfProbe"
		main.add_child(probe)
	else:
		print("[standalone] no --shots or --test=perf given; quitting")
		quit(2)
