extends Node
## Character lineup shots in the real level (offscreen): named cast, crew grunts, bratva grunts, crew vs bratva
## at fight distance, faces. Run (renders, muted, window off screen):
## $G --path $P --audio-driver Dummy --position -4000,-4000 --resolution 1280x720 --script res://scripts/ai/char_lineup_runner.gd -- --test=lineup [--out=<abs dir>]
## Writes <out>/lineup_*.png (default res://screens/v2_people) and quits.

const Looks := preload("res://scripts/ai/char_looks.gd")
const BodyScript := preload("res://scripts/ai/actor_body.gd")

var out_dir: String = ""
var cam: Camera3D
var bodies: Array = []
var _root3d: Node3D


func _ready() -> void:
	out_dir = ProjectSettings.globalize_path("res://screens/v2_people")
	for s in OS.get_cmdline_user_args():
		if s.begins_with("--out="):
			out_dir = s.split("=")[1]
	DirAccess.make_dir_recursive_absolute(out_dir)
	_run.call_deferred()


func _level() -> Node3D:
	for i: int in 900:
		var lv: Node = get_tree().get_first_node_in_group("level")
		if lv and lv.get("built"):
			return lv as Node3D
		await get_tree().process_frame
	return null


func _frames(n: int) -> void:
	for i: int in n:
		await get_tree().process_frame


func _process(delta: float) -> void:
	for b in bodies:
		if is_instance_valid(b):
			b.call("set_motion", delta, 0.0, 0.0, 0.0, 0.0)


func _clear() -> void:
	for b in bodies:
		if is_instance_valid(b):
			b.get_parent().queue_free()
	bodies.clear()


## One posed person: look id, position, yaw, weapon ("" = unarmed idle clip).
func _person(id: String, pos: Vector3, yaw: float, weapon: String) -> void:
	var holder := Node3D.new()
	_root3d.add_child(holder)
	holder.global_position = pos
	holder.rotation.y = yaw
	var b: Node3D = BodyScript.new()
	holder.add_child(b)
	var team: String = str(Looks.look(id).get("faction", "crew"))
	b.call("build", team, 0, weapon if weapon != "" else "m1911", id)
	if not bool(b.get("real_look")):
		push_error("[lineup] look missing: " + id)
	b.set("_last_shot", 1e9)    # aim pose
	bodies.append(b)


func _shot(name: String, from: Vector3, at: Vector3, fov: float = 50.0) -> void:
	cam.fov = fov
	cam.global_transform = Transform3D(Basis.looking_at(at - from, Vector3.UP), from)
	await _frames(45)
	await RenderingServer.frame_post_draw
	var path: String = out_dir.path_join(name + ".png")
	get_viewport().get_texture().get_image().save_png(path)
	print("[lineup] saved ", path)


func _row(ids: Array, origin: Vector3, step: Vector3, yaw: float, weapons: Array) -> void:
	for i in ids.size():
		_person(str(ids[i]), origin + step * float(i), yaw, str(weapons[i % weapons.size()]))


func _run() -> void:
	var level: Node3D = await _level()
	if level == null:
		push_error("[lineup] no level")
		get_tree().quit(1)
		return
	await _frames(30)
	# Hide the story actors so only the lineup is in frame.
	for a in get_tree().get_nodes_in_group("actors"):
		(a as Node3D).visible = false
		(a as Node).process_mode = Node.PROCESS_MODE_DISABLED
	# HUD off (keep the post fx layers).
	for cl in get_tree().root.find_children("*", "CanvasLayer", true, false):
		var sc: Script = cl.get_script()
		if sc == null or not sc.resource_path.contains("post_fx"):
			(cl as CanvasLayer).visible = false
	_root3d = Node3D.new()
	_root3d.name = "Lineup"
	level.add_child(_root3d)
	cam = Camera3D.new()
	cam.near = 0.05
	cam.far = 200.0
	level.add_child(cam)
	cam.make_current()
	var pools: Dictionary = Looks.table().get("_pools", {})
	# Street, under the lamps: z 0..14 is the road, +z south. People face north (-z = toward the camera at z<).
	var named: Array = ["vito", "nicky", "sal", "frankie", "paulie", "carlo", "arkady"]
	_row(named, Vector3(-4.8, 0.02, 6.0), Vector3(1.6, 0, 0), PI, ["m1911", "m1911", "tommy", "shotgun", "m1911", "m1911", "ak"])
	await _shot("lineup_named", Vector3(0, 1.5, 12.5), Vector3(0, 1.1, 6.0), 55.0)
	await _shot("lineup_named_close", Vector3(-2.4, 1.65, 9.0), Vector3(-2.4, 1.5, 6.0), 50.0)
	await _shot("lineup_close_right", Vector3(3.2, 1.65, 9.0), Vector3(3.2, 1.5, 6.0), 50.0)
	_clear()
	# Guns from the side: every weapon in the hands, barrel toward +z (the street side).
	_row(["crew_grunt_3", "bratva_grunt_6", "crew_grunt_5", "bratva_grunt_7"], Vector3(-3.0, 0.02, 6.0), Vector3(2.0, 0, 0), PI, ["tommy", "ak", "shotgun", "m1911"])
	for gi in 4:
		var gx: float = -3.0 + 2.0 * float(gi)
		await _shot("gun_side_%d" % gi, Vector3(gx + 1.9, 1.35, 6.0), Vector3(gx, 1.3, 6.0), 40.0)
		await _shot("gun_front_%d" % gi, Vector3(gx - 0.9, 1.55, 7.9), Vector3(gx, 1.3, 6.0), 40.0)
	_clear()
	_row(pools.get("crew", []), Vector3(-5.6, 0.02, 6.0), Vector3(1.6, 0, 0), PI, ["tommy", "m1911", "shotgun", "tommy"])
	await _shot("lineup_crew_grunts", Vector3(0, 1.5, 13.5), Vector3(0, 1.1, 6.0), 55.0)
	_clear()
	_row(pools.get("bratva", []), Vector3(-5.6, 0.02, 6.0), Vector3(1.6, 0, 0), PI, ["ak", "tommy", "m1911", "ak"])
	await _shot("lineup_bratva_grunts", Vector3(0, 1.5, 13.5), Vector3(0, 1.1, 6.0), 55.0)
	_clear()
	# Fight distance: 3 crew on the left, 3 bratva on the right, 10-14 m from the camera.
	_row(["frankie", "crew_grunt_1", "nicky"], Vector3(-4.6, 0.02, 4.0), Vector3(1.3, 0, 0.7), PI * 0.65, ["tommy", "m1911", "m1911"])
	_row(["bratva_grunt_1", "bratva_grunt_4", "bratva_grunt_2"], Vector3(1.6, 0.02, 5.4), Vector3(1.4, 0, -0.7), -PI * 0.65, ["ak", "tommy", "ak"])
	await _shot("lineup_versus_10m", Vector3(0, 1.7, 15.0), Vector3(0, 1.1, 4.5), 55.0)
	get_tree().quit(0)
