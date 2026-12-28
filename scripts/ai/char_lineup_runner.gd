extends SceneTree
## Runs main.tscn (level + post fx) and adds char_lineup.gd. See char_lineup.gd for the command line.


func _initialize() -> void:
	var main: Node = (load("res://scenes/main.tscn") as PackedScene).instantiate()
	root.add_child.call_deferred(main)
	var s: GDScript = load("res://scripts/ai/char_lineup.gd")
	var n: Node = s.new()
	n.name = "CharLineup"
	root.add_child.call_deferred(n)
