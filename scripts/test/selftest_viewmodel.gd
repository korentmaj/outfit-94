extends Node
## --selftest=viewmodel [--nostory] [--vm_shots=<abs dir>]: the first-person gun in the REAL level, not the range.
## With the story (default) it runs the real flow: the cold open holsters the gun, the test skips each cutscene through
## the real skip path (CutscenePlayer.skip(), = hold ESC) and waits for the hand-back to the player camera.
## Paths: restaurant after Sal's hand-over (holster -> draw), roofs + safe house (Level.load_section), and after a
## checkpoint respawn. Per gun (tommy, m1911, r870), through the controller (Weapon.equip):
##   - muzzle forward: muzzle node -Z vs camera -Z, dot > 0.95
##   - hands are the Sketchfab viewmodel (glb instance, no procedural capsule arms anywhere in the view)
##   - HUD weapon label = the equipped weapon's display name
## plus: the viewmodel is hidden when any other camera (cutscene / tour) is current.
## Hip shots of every gun in the restaurant and the safe house. Exit 0 = all checks pass.

const VM_DIR := "res://assets/sketchfab/guns/"
const GUNS := [["tommy", "tommy"], ["m1911", "m1911"], ["shotgun", "r870"]]   # [WeaponData id, viewmodel id]

var out_dir: String = ""
var level: Node3D
var player: Node3D
var view: Node3D
var cam: Camera3D
var fails: int = 0
var checks: int = 0


func _ready() -> void:
	out_dir = String(Game.args.get("vm_shots", ProjectSettings.globalize_path("res://screens/v2_final/viewmodel")))
	DirAccess.make_dir_recursive_absolute(out_dir)
	_run.call_deferred()


func _frames(n: int) -> void:
	for i: int in n:
		await get_tree().process_frame


func _check(ok: bool, what: String, detail: String = "") -> void:
	checks += 1
	if not ok:
		fails += 1
	print("[vmtest] %s %s %s" % ["PASS" if ok else "FAIL", what, detail])


func _save(name: String) -> void:
	await RenderingServer.frame_post_draw
	var path: String = out_dir.path_join(name + ".png")
	get_viewport().get_texture().get_image().save_png(path)
	print("[vmtest] shot ", path)


func _hud_label() -> String:
	var hud: Node = get_tree().current_scene.get_node_or_null("HUD")
	if hud == null:
		return "?"
	var l: Variant = hud.get("weapon_label")
	return (l as Label).text if l is Label else "?"


func _no_capsules(n: Node) -> bool:
	if n is MeshInstance3D and ((n as MeshInstance3D).mesh is CapsuleMesh):
		return false
	for c: Node in n.get_children():
		if not _no_capsules(c):
			return false
	return true


## The story's cutscene player (mission1.cs), or null with --nostory / the v1 story.
func _cs() -> Node:
	var story: Node = level.get("story") if level else null
	var c: Variant = story.get("cs") if story else null
	return c as Node if c is Node and is_instance_valid(c) else null


## Real flow: skip any running cutscene the way the player does and wait for the hand-back to the player camera
## (CutscenePlayer.end -> blend_to_player -> lock_player(false)). No camera is forced here: if the game does not give
## the camera back, the "visible to the player camera" checks fail.
func _wait_player_cam(where: String) -> void:
	for i: int in 1200:
		var c: Node = _cs()
		var busy: bool = c != null and bool(c.get("active"))
		if busy and not bool(c.call("is_skipped")):
			c.call("skip")
		if not busy and get_viewport().get_camera_3d() == cam and not bool(player.get("is_dead")):
			break
		await get_tree().process_frame
	await _frames(2)
	_check(get_viewport().get_camera_3d() == cam, "%s player camera current" % where,
		String(get_viewport().get_camera_3d().get_path()) if get_viewport().get_camera_3d() else "none")


func _check_guns(where: String, shots: bool) -> void:
	var w: Node = player.get("weapon")
	await _wait_player_cam(where)
	for g: Array in GUNS:
		var idx: int = int(w.call("equip", g[0]))
		player.set("bot_input", {"move": Vector2.ZERO, "look_at": null, "fire": false, "ads": false})
		await _frames(45)
		var parts: Dictionary = (view.get("guns") as Dictionary).get(g[1], {})
		_check(idx >= 0 and String(view.get("gun_id")) == g[1], "%s %s equipped" % [where, g[1]], String(view.get("gun_id")))
		# muzzle forward
		var dot: float = -2.0
		if parts.has("n_muzzle"):
			var mz: Node3D = parts["n_muzzle"]
			var fwd: Vector3 = -mz.global_basis.z.normalized()
			dot = fwd.dot(-cam.global_basis.z.normalized())
		_check(dot > 0.95, "%s %s muzzle forward" % [where, g[1]], "dot=%.3f" % dot)
		# real hands: Sketchfab glb, no capsule arms
		var root: Node3D = parts.get("root", null)
		var inst: Node = root.get_child(0) if root != null and root.get_child_count() > 0 else null
		var glb: bool = inst != null and inst.scene_file_path == VM_DIR + g[1] + "_vm.glb" and bool(parts.get("vm", false))
		_check(glb and _no_capsules(view), "%s %s sketchfab hands" % [where, g[1]], inst.scene_file_path if inst else "none")
		_check(root != null and root.is_visible_in_tree(), "%s %s visible to the player camera" % [where, g[1]])
		# HUD label follows the equipped weapon
		var d: WeaponData = w.call("data")
		await _frames(2)
		var lbl: String = _hud_label()
		_check(d != null and lbl.begins_with(d.display_name), "%s %s HUD label" % [where, g[1]], "'%s'" % lbl)
		if shots:
			await _save("%s_%s_hip" % [where, g[1]])
			if g[1] == "tommy":
				player.bot_input["ads"] = true
				await _frames(50)
				await _save("%s_%s_ads" % [where, g[1]])
				player.bot_input["ads"] = false
				await _frames(25)
	# another camera current (cutscene / tour): the viewmodel must not draw
	var other := Camera3D.new()
	level.add_child(other)
	other.global_transform = cam.global_transform.translated(Vector3(1.5, 0.3, 1.5))
	other.make_current()
	await _frames(3)
	var piv: Node3D = view.get("pivot")
	_check(not piv.is_visible_in_tree(), "%s viewmodel hidden under a cutscene camera" % where)
	cam.make_current()
	other.queue_free()
	await _frames(3)
	_check(piv.is_visible_in_tree(), "%s viewmodel back on the player camera" % where)
	w.call("equip", "tommy")


func _run() -> void:
	for i: int in 900:
		var lv: Node = get_tree().get_first_node_in_group("level")
		if lv and lv.get("built") and lv.get("nav_baked"):
			level = lv
			break
		await get_tree().process_frame
	if level == null:
		push_error("[vmtest] no level")
		get_tree().quit(1)
		return
	player = get_tree().get_first_node_in_group("player") as Node3D
	view = player.get("view")
	cam = player.get("camera")
	var story: Node = level.get("story")
	# restaurant: the cold open holsters, Sal hands over the Thompson
	if _cs() != null:
		# real story: wait for the cold open, check the holster, skip it, then wait for Sal's hand-over (draw)
		for i: int in 600:
			if bool(_cs().get("active")):
				break
			await get_tree().process_frame
		await _frames(10)
		_check(String(view.get("gun_id")) == "", "restaurant holstered: no viewmodel")
		for i: int in 1800:
			var c: Node = _cs()
			if c and bool(c.get("active")) and not bool(c.call("is_skipped")):
				c.call("skip")
			if String(view.get("gun_id")) != "" and not bool(c.get("active")):
				break
			await get_tree().process_frame
	elif story:
		story.call("_spawn_cast_v2")
		story.call("_player_weapon", "holster")
		await _frames(10)
		_check(String(view.get("gun_id")) == "", "restaurant holstered: no viewmodel")
		story.call("_player_weapon", "draw")
	player.call("place", Transform3D(Basis.looking_at(Vector3(-9.0, 1.2, -3.5) - Vector3(-11.6, 0, -14.3), Vector3.UP), Vector3(-11.6, 0.05, -14.3)))
	await _frames(60)
	await _check_guns("restaurant", true)
	# roofs
	await level.call("load_section", "roofs")
	await _frames(60)
	await _check_guns("roofs", false)
	# safe house
	await level.call("load_section", "safehouse")
	await _frames(60)
	var pts: Dictionary = {}
	for p: Dictionary in level.get("tour_points"):
		pts[String(p["name"])] = p
	if pts.has("safe_01_arrival"):
		var a: Dictionary = pts["safe_01_arrival"]
		var flat: Vector3 = (a["look"] as Vector3) - (a["pos"] as Vector3)
		flat.y = 0.0
		player.call("place", Transform3D(Basis.looking_at(flat, Vector3.UP), (a["pos"] as Vector3) - Vector3(0, 1.6, 0)))
		await _frames(30)
	await _check_guns("safehouse", true)
	# respawn through the real checkpoint path
	Game.checkpoint("vmtest", player.global_transform)
	for i: int in 3:
		if bool(player.get("is_dead")):
			break
		var di := DamageInfo.new()
		di.amount = 999.0
		di.point = player.global_position + Vector3(0, 1.4, 0)
		di.dir = Vector3.FORWARD
		player.call("take_damage", di)
		await _frames(2)
	_check(bool(player.get("is_dead")), "player died")
	for i: int in 600:
		if not bool(player.get("is_dead")):
			break
		await get_tree().process_frame
	if bool(player.get("is_dead")) and Game.has_method("respawn_at_checkpoint"):
		await Game.respawn_at_checkpoint()
	await _frames(30)
	_check(not bool(player.get("is_dead")), "respawned")
	await _check_guns("respawn", false)
	print("[vmtest] RESULT %s %d/%d checks" % ["PASS" if fails == 0 else "FAIL", checks - fails, checks])
	get_tree().quit(0 if fails == 0 else 1)
