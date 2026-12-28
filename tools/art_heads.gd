extends SceneTree
## Art check (no level): every hatted look + every NPC gun on a plain lit stage, head and gun close-ups.
## $G --path . --audio-driver Dummy --position -4000,-4000 --resolution 1280x720 --script res://tools/art_heads.gd -- --out=<abs dir>

const BodyScript := preload("res://scripts/ai/actor_body.gd")
const Looks := preload("res://scripts/ai/char_looks.gd")

var out_dir: String = ""
var cam: Camera3D
var bodies: Array = []


func _initialize() -> void:
	out_dir = ProjectSettings.globalize_path("res://screens/_art")
	for s in OS.get_cmdline_user_args():
		if s.begins_with("--out="):
			out_dir = s.split("=")[1]
	DirAccess.make_dir_recursive_absolute(out_dir)
	_run.call_deferred()


func _frames(n: int) -> void:
	for i in n:
		await process_frame


func _process(delta: float) -> bool:
	for b in bodies:
		if is_instance_valid(b):
			b.call("set_motion", delta, 0.0, 0.0, 0.0, 0.0)
	return false


func _shot(name: String, from: Vector3, at: Vector3, fov: float) -> void:
	cam.fov = fov
	cam.global_transform = Transform3D(Basis.looking_at(at - from, Vector3.UP), from)
	await _frames(8)
	await RenderingServer.frame_post_draw
	root.get_viewport().get_texture().get_image().save_png(out_dir.path_join(name + ".png"))
	print("[art] ", name)


func _run() -> void:
	var w := Node3D.new()
	root.add_child(w)
	var env := WorldEnvironment.new()
	var e := Environment.new()
	e.background_mode = Environment.BG_COLOR
	e.background_color = Color(0.25, 0.25, 0.27)
	e.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	e.ambient_light_color = Color(0.5, 0.5, 0.55)
	e.ambient_light_energy = 0.6
	e.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.environment = e
	w.add_child(env)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-40, 30, 0)
	sun.light_energy = 1.6
	sun.shadow_enabled = true
	w.add_child(sun)
	var fl := Node3D.new()
	w.add_child(fl)
	var ground := MeshInstance3D.new()
	var pm := PlaneMesh.new()
	pm.size = Vector2(40, 40)
	ground.mesh = pm
	w.add_child(ground)
	cam = Camera3D.new()
	cam.near = 0.02
	w.add_child(cam)
	cam.make_current()
	var ids: Array = []
	var only: String = ""
	for s in OS.get_cmdline_user_args():
		if s.begins_with("--ids="):
			only = s.split("=")[1]
	if only != "":
		ids = Array(only.split(","))
	else:
		for k in Looks.table().keys():
			var L: Dictionary = Looks.look(str(k))
			if not str(k).begins_with("_") and str(L.get("hat", "")) != "":
				ids.append(str(k))
	var weapons: Array = ["tommy", "m1911", "shotgun", "ak"]
	for i in ids.size():
		var holder := Node3D.new()
		w.add_child(holder)
		holder.position = Vector3(float(i) * 2.0, 0, 0)
		var b: Node3D = BodyScript.new()
		holder.add_child(b)
		b.call("build", str(Looks.look(ids[i]).get("faction", "crew")), 0, weapons[i % 4], ids[i])
		b.set("_last_shot", 1e9)
		bodies.append(b)
	await _frames(40)
	for i in ids.size():
		var x: float = float(i) * 2.0
		var skel: Skeleton3D = (bodies[i] as Node).call("get_skeleton")
		var hp: Vector3 = Vector3(x, 1.7, 0)
		if skel:
			var bi: int = skel.find_bone("Bip01 Head")
			if bi >= 0:
				hp = skel.global_transform * skel.get_bone_global_pose(bi).origin + Vector3(0, 0.06, 0)
		await _shot("head_%s_front" % ids[i], hp + Vector3(0, 0.05, -0.75), hp, 35.0)
		await _shot("head_%s_side" % ids[i], hp + Vector3(0.75, 0.1, -0.1), hp, 35.0)
		await _shot("chest_%s" % ids[i], hp + Vector3(0.2, -0.2, -1.3), hp - Vector3(0, 0.3, 0), 35.0)
	for i in mini(4, ids.size()):
		var x: float = float(i) * 2.0
		await _shot("gun_%s_%s" % [weapons[i % 4], ids[i]], Vector3(x + 1.4, 1.4, -0.9), Vector3(x, 1.25, -0.3), 40.0)
	quit(0)
