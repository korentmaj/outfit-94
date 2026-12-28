extends SceneTree
## Prints AABB (metres, at import scale), mesh count, animations and bone count of every model in assets/thirdparty.
## Run: godot --path . --headless --script res://tools/inspect_assets.gd

func _init() -> void:
	var files: PackedStringArray = []
	_collect("res://assets/thirdparty", files)
	files.sort()
	for path: String in files:
		var packed: PackedScene = load(path) as PackedScene
		if packed == null:
			print("FAIL|", path)
			continue
		var node: Node = packed.instantiate()
		var meshes: Array[Node] = node.find_children("*", "MeshInstance3D", true, false)
		var box: AABB = AABB()
		var first: bool = true
		for m: Node in meshes:
			var mi: MeshInstance3D = m as MeshInstance3D
			var b: AABB = _xform(mi, node) * mi.get_aabb()
			box = b if first else box.merge(b)
			first = false
		var bones: int = 0
		for s: Node in node.find_children("*", "Skeleton3D", true, false):
			bones += (s as Skeleton3D).get_bone_count()
		var anims: PackedStringArray = []
		for a: Node in node.find_children("*", "AnimationPlayer", true, false):
			anims.append_array((a as AnimationPlayer).get_animation_list())
		print("OK|%s|size=%.2f,%.2f,%.2f|min=%.2f,%.2f,%.2f|meshes=%d|bones=%d|anims=%s" % [path, box.size.x, box.size.y, box.size.z,
				box.position.x, box.position.y, box.position.z, meshes.size(), bones, ",".join(anims)])
		node.free()
	quit()

func _xform(n: Node3D, root: Node) -> Transform3D:
	var t: Transform3D = Transform3D.IDENTITY
	var c: Node = n
	while c != null and c != root:
		if c is Node3D:
			t = (c as Node3D).transform * t
		c = c.get_parent()
	if root is Node3D:
		t = (root as Node3D).transform * t
	return t

func _collect(dir: String, out: PackedStringArray) -> void:
	for f: String in DirAccess.get_files_at(dir):
		if f.get_extension() in ["glb", "gltf"]:
			out.append(dir.path_join(f))
	for d: String in DirAccess.get_directories_at(dir):
		_collect(dir.path_join(d), out)
