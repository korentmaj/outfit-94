extends SceneTree
## Perf tool: count remaining GeometryInstance3D nodes by type/reason (what the static merge left).
func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	var main: Node = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	var level: Node = null
	for i: int in 300:
		await process_frame
		level = get_first_node_in_group("level")
		if level and level.get("built"):
			break
	var counts := {}
	for n: Node in level.find_children("*", "GeometryInstance3D", true, false):
		var g := n as GeometryInstance3D
		var why: String = g.get_class()
		if g is MeshInstance3D:
			var mi := g as MeshInstance3D
			var m: Mesh = mi.mesh
			why += ":" + (m.get_class() if m else "null")
			if mi.visibility_range_end > 0.0: why += ":visrange"
			var sc: Vector3 = mi.scale
			if absf(sc.x - sc.y) > 0.001 or absf(sc.y - sc.z) > 0.001: why += ":nonuniform"
			if mi.material_override == null: why += ":nomatov"
			elif mi.material_override is StandardMaterial3D and (mi.material_override as StandardMaterial3D).transparency != 0: why += ":transp"
			if not mi.name.begins_with("Merged"):
				why += ":parent=" + String(mi.get_parent().name).left(12)
				var mo: Material = mi.material_override
				if mo is ShaderMaterial: why += ":shader=" + (mo as ShaderMaterial).shader.resource_path.get_file()
				elif mo is StandardMaterial3D and (mo as StandardMaterial3D).next_pass: why += ":nextpass"
				if mi.layers != 1: why += ":layers"
				why += ":street" if mi.global_position.z > -3.0 else ":in"
		counts[why] = int(counts.get(why, 0)) + 1
	var keys: Array = counts.keys()
	keys.sort_custom(func(a, b): return counts[a] > counts[b])
	for k in keys:
		print("[inv] ", counts[k], "  ", k)
	quit(0)
