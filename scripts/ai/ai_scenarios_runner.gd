extends SceneTree
## Runner for the AI scenarios (ai_scenarios.gd), pass -- --scenario=<name> --out=<dir> (no main.gd needed).
## $G --path $P --headless --fixed-fps 60 --script res://scripts/ai/ai_testbed_runner.gd
## Rendering (screenshots to screens/ai_*.png):
## $G --path $P --audio-driver Dummy --position -4000,-4000 --resolution 1280x720 --fixed-fps 60 --script res://scripts/ai/ai_testbed_runner.gd


func _initialize() -> void:
	# Loaded lazily so autoload globals (Game) resolve inside the AI scripts.
	var s: GDScript = load("res://scripts/ai/ai_scenarios.gd")
	var n: Node = s.new()
	n.name = "AiScenarios"
	root.add_child.call_deferred(n)
