extends Node
## --selftest=vmshots [--map=range]: screenshots of every first-person gun at hip and ADS into res://screens/v2_guns/
## and a numeric check that the iron sights sit on the camera axis at full ADS. Exit code 0 = sights centred.

const OUT := "res://screens/v2_guns/"
var _fails: int = 0


func _ready() -> void:
	_run.call_deferred()


func _wait(n: int) -> void:
	for i: int in n:
		await get_tree().process_frame


func _run() -> void:
	await _wait(30)
	var p: Node = Game.player
	var view: Node3D = p.get("view")
	var cam: Camera3D = p.get("camera")
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUT))
	var guns: Dictionary = view.get("guns")
	for id: String in ["tommy", "m1911", "r870"]:
		if not guns.has(id):
			continue
		(p.get("weapon") as Node).call("equip", "shotgun" if id == "r870" else id)   # controller: HUD label follows
		p.set("bot_input", {"move": Vector2.ZERO, "look_at": null, "fire": false, "ads": false})
		await _wait(50)
		await _shot(id + "_hip")
		await _cover(cam, id)
		p.bot_input["ads"] = true
		await _wait(60)
		await _shot(id + "_ads")
		var parts: Dictionary = guns[id]
		for k: String in ["n_sight_rear", "n_sight_front"]:
			if parts.has(k):
				var lp: Vector3 = cam.global_transform.affine_inverse() * (parts[k] as Node3D).global_position
				var ang: float = rad_to_deg(Vector2(lp.x, lp.y).length() / maxf(-lp.z, 0.001))
				print("[vmshots] %s %s cam-space %s off-axis %.3f deg" % [id, k, str(lp), ang])
				if ang > 0.35:
					_fails += 1
		p.bot_input["ads"] = false
		await _wait(30)
	# HUD: objective line + waypoint, one-time hint, ally under the crosshair (green + name tag)
	p.call("respawn", Transform3D(Basis.IDENTITY, Vector3(0, 0.05, 4.0)), 150.0, {})
	(p.get("weapon") as Node).call("equip", "tommy")
	Game.objective("Follow Nicky to the kitchen", Vector3(7, 0, -14))
	Game.hint("vmshots_lean", "[Q] Lean out of cover")
	if ResourceLoader.exists("res://scripts/ai/actor.gd"):
		var ally: Node3D = (load("res://scripts/ai/actor.gd") as Script).call("spawn", get_tree().current_scene, "crew", Vector3(0.5, 0.05, -3.0), "m1911", "holder")
		ally.set("display_name", "Nicky")
		await _wait(20)
		ally.global_position = Vector3(0.5, 0.05, -3.0)
		p.bot_input["look_at"] = ally.global_position + Vector3(0, 1.3, 0)
	await _wait(40)
	await _shot("hud_objective_ally")
	print("[vmshots] done fails=%d" % _fails)
	get_tree().quit(1 if _fails > 0 else 0)


func _shot(name: String) -> void:
	await RenderingServer.frame_post_draw
	var img: Image = get_viewport().get_texture().get_image()
	img.save_png(ProjectSettings.globalize_path(OUT + name + ".png"))


## Share of the screen the viewmodel covers: the frame with and without the VM layer, pixels that differ.
func _cover(cam: Camera3D, id: String) -> void:
	await RenderingServer.frame_post_draw
	var a: Image = get_viewport().get_texture().get_image()
	var mask: int = cam.cull_mask
	cam.cull_mask = mask & ~(1 << 19)
	await RenderingServer.frame_post_draw
	await RenderingServer.frame_post_draw
	var b: Image = get_viewport().get_texture().get_image()
	cam.cull_mask = mask
	var n: int = 0
	var box := Rect2i()
	for y: int in range(0, a.get_height(), 2):
		for x: int in range(0, a.get_width(), 2):
			var ca: Color = a.get_pixel(x, y)
			var cb: Color = b.get_pixel(x, y)
			if absf(ca.r - cb.r) + absf(ca.g - cb.g) + absf(ca.b - cb.b) > 0.06:
				n += 1
				box = Rect2i(x, y, 1, 1) if box.size == Vector2i.ZERO else box.expand(Vector2i(x, y))
	print("[vmshots] %s hip screen cover %.1f %% of pixels, box %.0f %% w x %.0f %% h" % [id,
		100.0 * n / float((a.get_width() / 2) * (a.get_height() / 2)),
		100.0 * box.size.x / a.get_width(), 100.0 * box.size.y / a.get_height()])
