extends Node
## Weapon feel test (--selftest=weapon): measures the Thompson recoil pattern (two sprays, pattern vs noise),
## real rpm, ADS time + FOV, sprint-to-fire delay, tactical/empty reload times and ammo accounting, reload
## cancel by sprint/switch, M1911 muzzle rise + recovery. Screenshots hip/ADS mid-spray when not headless.
## Prints PASS/FAIL + METRIC lines and quits 0 (all pass) or 1.

var p: Player
var w: Node
var fails: int = 0


func _ready() -> void:
	_run.call_deferred()


func _check(ok: bool, name: String, detail: String = "") -> void:
	print(("PASS " if ok else "FAIL ") + name + ("  (" + detail + ")" if detail != "" else ""))
	if not ok:
		fails += 1


func _metric(name: String, v: String) -> void:
	print("METRIC " + name + " = " + v)


func _frames(n: int) -> void:
	for i in n:
		await get_tree().physics_frame


func _secs(t: float) -> void:
	await _frames(int(ceil(t * 60.0)))


func _reset_input() -> void:
	p.bot_input = {"move": Vector2.ZERO, "look_at": null, "fire": false, "ads": false, "crouch": false, "lean": 0.0,
		"reload": false, "switch": 0, "sprint": false, "jump": false}


func _shot(file: String) -> void:
	if DisplayServer.get_name() == "headless":
		return
	await RenderingServer.frame_post_draw
	var img: Image = get_viewport().get_texture().get_image()
	var path: String = ProjectSettings.globalize_path("res://screens/" + file)
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	img.save_png(path)
	print("screenshot ", path)


## Aim in degrees (pitch up, yaw right) = where the next bullet goes.
func _aim() -> Vector2:
	return Vector2(rad_to_deg(p.pitch + p.recoil_offset.x), -rad_to_deg(p.yaw + p.recoil_offset.y))


func _face_range() -> void:
	p.global_position = Vector3(0, 0.05, 0)
	p.velocity = Vector3.ZERO
	p.bot_input["look_at"] = Vector3(0, 1.4, -22)
	await _frames(3)
	p.bot_input["look_at"] = null   # free aim so recoil shows in pitch/yaw
	await _secs(0.6)


func _reload_and_time() -> float:
	p.bot_input["reload"] = true
	await _frames(1)
	p.bot_input["reload"] = false
	var frames: int = 1
	while bool(w.get("reloading")) and frames < 600:
		await get_tree().physics_frame
		frames += 1
	return frames / 60.0


## Holds the trigger for n shots; returns [times[], aims[]] (aim after each shot = pattern).
func _spray(n: int, ads: bool, shot_name: String = "") -> Array:
	p.bot_input["ads"] = ads
	await _secs(0.45)
	var times: Array[float] = []
	var aims: Array[Vector2] = []   # aim the moment each shot left (end of the previous frame)
	var t: float = 0.0
	var last_mag: int = int(w.call("mag"))
	var prev_aim: Vector2 = _aim()
	var shot_done: bool = false
	p.bot_input["fire"] = true
	var guard: int = 0
	while times.size() < n and guard < 900:
		await get_tree().physics_frame
		guard += 1
		t += 1.0 / 60.0
		var m: int = int(w.call("mag"))
		while m < last_mag:
			times.append(t)
			aims.append(prev_aim)
			last_mag -= 1
		prev_aim = _aim()
		if times.size() >= 10 and shot_name != "" and not shot_done:
			shot_done = true
			await _shot(shot_name)
	p.bot_input["fire"] = false
	p.bot_input["ads"] = false
	return [times, aims]


func _run() -> void:
	await _frames(20)
	p = Game.player as Player
	if p == null:
		print("FAIL weapon test setup: no player")
		get_tree().quit(1)
		return
	w = p.weapon
	_reset_input()
	var d: WeaponData = w.call("data")
	_check(d.id == "tommy" and int(w.call("mag")) == 51, "tommy starts 50+1", "%s mag %d" % [d.id, int(w.call("mag"))])

	# ---- 1. ADS time + FOV + sight alignment ----
	await _face_range()
	var hip_fov: float = p.camera.fov
	p.bot_input["ads"] = true
	var f: int = 0
	while float(p.view.call("ads_amount")) < 0.999 and f < 120:
		await get_tree().physics_frame
		f += 1
	await _frames(1)
	var ads_fov: float = p.camera.fov
	_metric("tommy_ads_time_s", "%.3f" % (f / 60.0))
	_metric("tommy_fov_hip_ads_vertical_deg", "%.1f -> %.1f" % [hip_fov, ads_fov])
	_check(f / 60.0 >= 0.2 and f / 60.0 <= 0.3, "ADS in ~0.22 s", "%.2f s" % (f / 60.0))
	_check(ads_fov < hip_fov - 5.0, "ADS zooms FOV", "%.1f -> %.1f" % [hip_fov, ads_fov])
	await _shot("wf_ads_still.png")
	p.bot_input["ads"] = false
	await _secs(0.4)

	# ---- 2. recoil pattern: two hip sprays + one ADS spray, 20 shots each ----
	var sprays: Array = []
	for k in 3:
		await _face_range()
		var ads: bool = k == 2
		var r: Array = await _spray(20, ads, "wf_ads_spray.png" if ads else ("wf_hip_spray.png" if k == 0 else ""))
		sprays.append(r)
		await _secs(1.2)
		# refill for the next spray without touching the reload tests
		w.get("mags")[0] = 51
	var times: Array = sprays[0][0]
	var rpm: float = 60.0 * float(times.size() - 1) / maxf(float(times[-1]) - float(times[0]), 0.001)
	_metric("tommy_rpm_measured", "%.0f" % rpm)
	_check(absf(rpm - 700.0) < 35.0, "tommy ~700 rpm", "%.0f rpm" % rpm)
	# per-shot deltas
	var lines: PackedStringArray = []
	var dv_a: Array[float] = []
	var dv_b: Array[float] = []
	var dh_diff: float = 0.0
	var climb: Array[float] = []
	var drift: Array[float] = []
	for k in 3:
		var aims: Array = sprays[k][1]
		var c: Vector2 = (aims[aims.size() - 1] as Vector2) - (aims[0] as Vector2)
		climb.append(c.x)
		drift.append(c.y)
	var a0: Array = sprays[0][1]
	var a1: Array = sprays[1][1]
	var n: int = mini(a0.size(), a1.size()) - 1
	for i in n:
		var da: Vector2 = (a0[i + 1] as Vector2) - (a0[i] as Vector2)
		var db: Vector2 = (a1[i + 1] as Vector2) - (a1[i] as Vector2)
		dv_a.append(da.x)
		dv_b.append(db.x)
		dh_diff += absf(da.y - db.y)
		lines.append("%2d  up %.2f / %.2f   right %+.2f / %+.2f" % [i + 1, da.x, db.x, da.y, db.y])
	print("RECOIL per shot (deg, spray A / spray B, hip):")
	for l in lines:
		print("  " + l)
	_metric("tommy_hip_climb_20_shots_deg", "%.1f / %.1f (ADS %.1f)" % [climb[0], climb[1], climb[2]])
	_metric("tommy_hip_drift_20_shots_deg", "%+.2f / %+.2f (ADS %+.2f)" % [drift[0], drift[1], drift[2]])
	_metric("tommy_spray_to_spray_horizontal_diff_deg_per_shot", "%.3f" % (dh_diff / maxf(n, 1)))
	var vdiff: float = 0.0
	for i in n:
		vdiff += absf(dv_a[i] - dv_b[i])
	_metric("tommy_spray_to_spray_vertical_diff_deg_per_shot", "%.3f" % (vdiff / maxf(n, 1)))
	_check(climb[0] > 8.0 and climb[1] > 8.0, "strong vertical climb (>8 deg over 20 hip shots)", "%.1f / %.1f" % [climb[0], climb[1]])
	_check(absf(climb[0] - climb[1]) < 1.5, "pattern is learnable (two sprays climb within 1.5 deg)", "%.2f" % absf(climb[0] - climb[1]))
	_check(absf(drift[0]) < 3.0 and absf(drift[1]) < 3.0, "horizontal stays small (<3 deg)", "%+.2f / %+.2f" % [drift[0], drift[1]])
	_check(climb[2] < climb[0], "ADS kicks less than hip", "%.1f < %.1f" % [climb[2], climb[0]])
	# recovery after release
	var settle: Vector2 = _aim()
	_metric("tommy_aim_after_1_2s_recover_deg", "%.2f above the spray start" % (settle.x - (sprays[2][1][0] as Vector2).x))

	# ---- 3. sprint-to-fire delay ----
	await _face_range()
	p.yaw = PI   # face +Z (open floor)
	p.bot_input["move"] = Vector2(0, -1)
	p.bot_input["sprint"] = true
	await _secs(0.5)
	_check(p.is_sprinting, "sprinting", str(p.is_sprinting))
	var m0: int = int(w.call("mag"))
	p.bot_input["sprint"] = false
	p.bot_input["move"] = Vector2.ZERO
	p.bot_input["fire"] = true
	f = 0
	while int(w.call("mag")) == m0 and f < 120:
		await get_tree().physics_frame
		f += 1
	p.bot_input["fire"] = false
	_metric("tommy_sprint_to_fire_s", "%.3f" % (f / 60.0))
	_check(f / 60.0 >= 0.15 and f / 60.0 <= 0.26, "sprint-to-fire delay ~0.18 s", "%.2f s" % (f / 60.0))
	await _secs(0.4)

	# ---- 4. reloads + ammo accounting ----
	await _face_range()
	w.get("mags")[0] = 51
	w.get("reserves")[0] = 200
	p.bot_input["fire"] = true
	await _secs(0.4)
	p.bot_input["fire"] = false
	await _frames(2)
	var mag_b: int = int(w.call("mag"))
	var res_b: int = int(w.call("reserve"))
	var t_tac: float = await _reload_and_time()
	_metric("tommy_tactical_reload_s", "%.2f" % t_tac)
	_check(absf(t_tac - 3.0) < 0.1 and int(w.call("mag")) == 51 and int(w.call("reserve")) == res_b - (51 - mag_b),
		"tactical reload 3.0 s -> 50+1, reserve exact", "%.2f s, mag %d->%d, reserve %d->%d" % [t_tac, mag_b, int(w.call("mag")), res_b, int(w.call("reserve"))])
	p.bot_input["fire"] = true
	f = 0
	while int(w.call("mag")) > 0 and f < 900:
		await get_tree().physics_frame
		f += 1
	p.bot_input["fire"] = false
	await _frames(2)
	res_b = int(w.call("reserve"))
	var t_empty: float = await _reload_and_time()
	_metric("tommy_empty_reload_s", "%.2f" % t_empty)
	_check(absf(t_empty - 3.8) < 0.1 and int(w.call("mag")) == 50 and int(w.call("reserve")) == res_b - 50,
		"empty reload 3.8 s (bolt pull) -> 50, no +1", "%.2f s, mag %d, reserve %d->%d" % [t_empty, int(w.call("mag")), res_b, int(w.call("reserve"))])

	# cancel by sprint (before the mag is seated): no ammo moves
	p.bot_input["fire"] = true
	await _secs(0.3)
	p.bot_input["fire"] = false
	await _frames(2)
	mag_b = int(w.call("mag"))
	res_b = int(w.call("reserve"))
	p.bot_input["reload"] = true
	await _frames(1)
	p.bot_input["reload"] = false
	await _secs(1.0)
	p.yaw = PI
	p.bot_input["move"] = Vector2(0, -1)
	p.bot_input["sprint"] = true
	await _frames(3)
	_check(not bool(w.get("reloading")) and int(w.call("mag")) == mag_b and int(w.call("reserve")) == res_b,
		"sprint cancels reload, ammo untouched", "reloading %s mag %d reserve %d" % [str(w.get("reloading")), int(w.call("mag")), int(w.call("reserve"))])
	p.bot_input["sprint"] = false
	p.bot_input["move"] = Vector2.ZERO
	await _secs(0.4)
	# cancel by switch
	p.bot_input["reload"] = true
	await _frames(1)
	p.bot_input["reload"] = false
	await _secs(0.8)
	p.bot_input["switch"] = 2
	await _frames(1)
	p.bot_input["switch"] = 0
	await _secs(0.5)
	d = w.call("data")
	_check(d.id == "m1911" and int(w.get("mags")[0]) == mag_b and int(w.get("reserves")[0]) == res_b,
		"switch cancels reload, tommy ammo untouched", "%s, tommy %d / %d" % [d.id, int(w.get("mags")[0]), int(w.get("reserves")[0])])
	_metric("reload_cancels", str(int(w.get("reload_cancels"))))

	# ---- 5. M1911: snappy single shots ----
	await _face_range()
	var rises: Array[float] = []
	var recov: Array[float] = []
	for i in 4:
		var before: Vector2 = _aim()
		p.bot_input["fire"] = true
		await _frames(4)
		p.bot_input["fire"] = false
		var peak: Vector2 = _aim()
		rises.append(peak.x - before.x)
		var fr: int = 0
		var perm: float = (peak.x - before.x) * 0.4
		while _aim().x - before.x > perm + 0.15 and fr < 120:
			await get_tree().physics_frame
			fr += 1
		recov.append(fr / 60.0)
		await _secs(0.3)
	_metric("m1911_muzzle_rise_deg", str(rises))
	_metric("m1911_kick_recover_s", str(recov))
	_check(rises.min() > 1.5, "m1911 muzzle rise > 1.5 deg per shot", "%.2f min" % rises.min())
	_check(recov.max() < 0.35, "m1911 kick springs back < 0.35 s", "%.2f max" % recov.max())
	_check(int(w.call("mag")) == 4, "m1911 one round per pull", "mag %d" % int(w.call("mag")))

	_reset_input()
	print("WEAPON FEEL TEST: %s (%d failures)" % ["PASS" if fails == 0 else "FAIL", fails])
	get_tree().quit(0 if fails == 0 else 1)
