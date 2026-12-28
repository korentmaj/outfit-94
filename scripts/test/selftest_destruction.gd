extends Node
## S10 self-test (--selftest=destruction, boots the core test range):
##   godot --path P --headless --audio-driver Dummy --fixed-fps 60 -- --selftest=destruction
## Proves: cells break after N Tommy hits, a hole lets rounds and sight through with full damage, the extra x0.6
## per penetrated wall, shotgun / heavy hits remove 2x2, brick never breaks, and perf: 10 panels shot to
## nothing cost < 2 ms extra frame time. Prints PASS/FAIL lines, writes res://screens/selftest_destruction.json,
## quits 0 (all pass) or 1.

const TOMMY_DMG := 34.0
const TOMMY_PEN := 22.0
const MASK_SIGHT := 1 | 2 | 4     # Env.MASK_SIGHT (perception rays): world, player, actors
const TargetScript := preload("res://scripts/core/test_range.gd")

var fails: int = 0
var report: Dictionary = {}
var world: World3D


func _ready() -> void:
	_run.call_deferred()


func _check(ok: bool, what: String, detail: String = "") -> void:
	var line: String = ("PASS " if ok else "FAIL ") + what + ("  (" + detail + ")" if detail != "" else "")
	print("[destruction] ", line)
	if not ok:
		fails += 1


func _phys(n: int) -> void:
	for i: int in n:
		await get_tree().physics_frame


func _fire(from: Vector3, to: Vector3, attacker: Node = null, dmg: float = TOMMY_DMG, pen: float = TOMMY_PEN) -> Array[Dictionary]:
	var ex: Array[RID] = []
	return Ballistics.fire(world, from, (to - from).normalized(), dmg, pen, 60.0, attacker, ex)


func _panel(pos: Vector3, surface: String, size: Vector3 = Vector3(2.4, 2.4, 0.14)) -> DestructiblePanel:
	return DestructiblePanel.create(get_parent(), Transform3D(Basis.IDENTITY, pos), size, surface, {"name": "Test_" + surface})


## World point at the centre of cell (c, r) on the front face, and a shooter 3 m in front of it.
func _aim(p: DestructiblePanel, c: int, r: int) -> Array[Vector3]:
	var at: Vector3 = p.to_global(Vector3((float(c) + 0.5) * p.cw, (float(r) + 0.5) * p.ch, p.size.z * 0.5))
	return [at + p.global_transform.basis.z * 3.0, at]


func _target(at: Vector3) -> Node3D:
	var t: Node3D = TargetScript.Target.new()
	get_parent().add_child(t)
	t.global_position = at
	return t


func _run() -> void:
	await _phys(10)
	world = (get_parent() as Node3D).get_world_3d()
	await _hits_to_break()
	await _hole_and_falloff()
	await _two_walls()
	await _shotgun_and_heavy()
	await _brick()
	await _perf()
	report["fails"] = fails
	var path: String = ProjectSettings.globalize_path("res://screens/selftest_destruction.json")
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f != null:
		f.store_string(JSON.stringify(report, "  "))
	print("[destruction] RESULT ", "PASS" if fails == 0 else "FAIL (%d)" % fails)
	get_tree().quit(0 if fails == 0 else 1)


# 1. N Tommy rounds per cell, then the collider is gone
func _hits_to_break() -> void:
	var x: float = -20.0
	for surf: String in ["drywall", "plaster", "wood"]:
		var p: DestructiblePanel = _panel(Vector3(x, 0, 10), surf)
		x += 3.0
		await _phys(3)
		var a: Array[Vector3] = _aim(p, 3, 4)
		var idx: int = 4 * p.cols + 3
		var n: int = 0
		while p.alive[idx] == 1 and n < 20:
			_fire(a[0], a[1])
			n += 1
		var want: int = ceili(float(DestructiblePanel.HP[surf]) / TOMMY_DMG)
		await _phys(2)
		var h: Array[Dictionary] = _fire(a[0], a[1])
		var blocked: bool = not h.is_empty() and h[0]["collider"] == p
		_check(n == want and not blocked and p.left == p.cell_count() - 1,
			"%s cell breaks after %d Tommy hits, collider gone" % [surf, want], "took %d, %dx%d cells, left %d" % [n, p.cols, p.rows, p.left])
		report["hits_" + surf] = n


# 2. intact wall: KEEP x 0.6; after the hole: full damage, not penetrated, and AI sight passes
func _hole_and_falloff() -> void:
	var p: DestructiblePanel = _panel(Vector3(-10, 0, 10), "drywall")
	var a: Array[Vector3] = _aim(p, 3, 4)
	var t: Node3D = _target(p.to_global(Vector3(1.05, 0, -2.0)))
	await _phys(3)
	var h: Array[Dictionary] = _fire(a[0], a[1] + (a[1] - a[0]))
	var d: float = float(h[1]["damage"]) if h.size() > 1 else -1.0
	var want: float = TOMMY_DMG * 0.75 * 0.6
	_check(h.size() > 1 and h[0]["collider"] == p and h[1]["damageable"] == t and bool(h[1]["penetrated"]) and absf(d - want) < 0.01,
		"intact drywall: target behind gets 34 x 0.75 x 0.6", "%.2f (want %.2f)" % [d, want])
	report["dmg_through_drywall"] = d
	var sight: Dictionary = _ray(a[0], a[1] + (a[1] - a[0]))
	_check(sight.get("collider") == p, "intact wall blocks AI sight")
	_fire(a[0], a[1])
	_fire(a[0], a[1])
	await _phys(2)
	h = _fire(a[0], a[1] + (a[1] - a[0]))
	d = float(h[0]["damage"]) if h.size() > 0 else -1.0
	_check(h.size() > 0 and h[0]["damageable"] == t and not bool(h[0]["penetrated"]) and absf(d - TOMMY_DMG) < 0.01,
		"through the hole: full damage, not penetrated", "%.2f" % d)
	report["dmg_through_hole"] = d
	sight = _ray(a[0], a[1] + (a[1] - a[0]))
	_check(sight.get("collider") == t, "AI sight ray passes the hole and sees the target",
		str((sight.get("collider") as Node).name) if sight.has("collider") else "nothing")
	t.queue_free()


func _ray(from: Vector3, to: Vector3) -> Dictionary:
	var q := PhysicsRayQueryParameters3D.create(from, to, MASK_SIGHT)
	return world.direct_space_state.intersect_ray(q)


# 3. two intact drywalls stack
func _two_walls() -> void:
	var p1: DestructiblePanel = _panel(Vector3(-4, 0, 10), "drywall")
	var p2: DestructiblePanel = _panel(Vector3(-4, 0, 9), "drywall")
	var t: Node3D = _target(p1.to_global(Vector3(1.05, 0, -2.5)))
	await _phys(3)
	var a: Array[Vector3] = _aim(p1, 3, 4)
	var h: Array[Dictionary] = _fire(a[0], a[1] + (a[1] - a[0]))
	var d: float = float(h[2]["damage"]) if h.size() > 2 else -1.0
	var want: float = TOMMY_DMG * pow(0.75 * 0.6, 2.0)
	_check(h.size() > 2 and h[2]["damageable"] == t and absf(d - want) < 0.01, "two drywalls: 34 x (0.75 x 0.6)^2", "%.2f (want %.2f)" % [d, want])
	report["dmg_through_two_drywalls"] = d
	t.queue_free()
	p2.queue_free()


# 4. shotgun burst (8 pellets, one attacker, one frame) and a heavy hit remove 2x2; a lone pellet does not
func _shotgun_and_heavy() -> void:
	var p: DestructiblePanel = _panel(Vector3(2, 0, 10), "drywall")
	var shooter := Node3D.new()
	get_parent().add_child(shooter)
	await _phys(3)
	var a: Array[Vector3] = _aim(p, 3, 4)
	_fire(a[0], a[1], null, 14.0, 9.0)
	await _phys(2)
	_check(p.left == p.cell_count(), "one lone pellet (14) breaks nothing", "left %d" % p.left)
	await _phys(1)
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	for i: int in 8:
		var j := Vector3(rng.randf_range(-1, 1), rng.randf_range(-1, 1), 0.0) * 0.06
		_fire(a[0], a[1] + j, shooter, 14.0, 9.0)
	await _phys(2)
	var gone: int = p.cell_count() - p.left
	_check(gone >= 4 and gone <= 5, "shotgun burst removes a 2x2 block", "%d cells" % gone)
	report["shotgun_cells"] = gone
	var q: DestructiblePanel = _panel(Vector3(5, 0, 10), "wood")
	await _phys(3)
	var b: Array[Vector3] = _aim(q, 5, 2)
	_fire(b[0], b[1], null, 80.0, 30.0)
	await _phys(2)
	_check(q.cell_count() - q.left == 4, "heavy hit (80) removes 2x2 in wood", "%d cells" % (q.cell_count() - q.left))
	shooter.queue_free()


# 5. brick: never breaks, every round stops
func _brick() -> void:
	var p: DestructiblePanel = _panel(Vector3(20, 0, 10), "brick", Vector3(2.4, 2.4, 0.23))
	await _phys(3)
	var a: Array[Vector3] = _aim(p, 3, 4)
	var stopped: int = 0
	for i: int in 200:
		var h: Array[Dictionary] = _fire(a[0], a[1], null, 80.0, 30.0)
		if h.size() == 1 and str(h[0]["surface"]) == "brick":
			stopped += 1
	await _phys(2)
	var h2: Array[Dictionary] = _fire(a[0], a[1])
	_check(stopped == 200 and p.left == p.cell_count() and not p.is_in_group("damageable") and h2.size() == 1,
		"brick never breaks (200 heavy rounds, all stopped)", "stopped %d, cells %d/%d" % [stopped, p.left, p.cell_count()])
	report["brick_rounds_stopped"] = stopped


# 6. perf: 10 panels of 64 cells shot to nothing, 4 Tommy rounds per frame (~20 Tommys at once)
func _perf() -> void:
	if DisplayServer.get_name() != "headless":   # windowed run: measure render cost too, uncapped
		DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
		Engine.max_fps = 0
	var panels: Array[DestructiblePanel] = []
	for i: int in 10:
		panels.append(_panel(Vector3(-13.0 + float(i) * 2.6, 0, -14.0), "drywall"))
	var brick: DestructiblePanel = _panel(Vector3(14, 0, 10), "brick", Vector3(2.4, 2.4, 0.23))
	await _phys(10)
	var cells: Array[Array] = []
	for p: DestructiblePanel in panels:
		for r: int in p.rows:
			for c: int in p.cols:
				cells.append([p, r * p.cols + c, _aim(p, c, r)])
	var rounds_needed: int = cells.size() * ceili(90.0 / TOMMY_DMG)
	var ba: Array[Vector3] = _aim(brick, 3, 4)
	var noop := func() -> void:
		pass
	var idle_a: Array[float] = await _measure(240, noop)
	var at_brick := func() -> void:
		for k: int in 4:
			_fire(ba[0], ba[1])
	var ctl: Array[float] = await _measure(ceili(float(rounds_needed) / 4.0), at_brick)
	var ci: Array[int] = [0]
	var at_panels := func() -> void:
		var n: int = 0
		while n < 4 and ci[0] < cells.size():
			var e: Array = cells[ci[0]]
			var p: DestructiblePanel = e[0]
			if p.alive[int(e[1])] == 0:
				ci[0] += 1
				continue
			var a: Array = e[2]
			_fire(a[0], a[1])
			n += 1
	var all_gone := func() -> bool:
		return ci[0] >= cells.size()
	var u0: int = int(DestructiblePanel.totals["usec"])
	var tot0: Dictionary = DestructiblePanel.totals.duplicate()
	var fire_frames: Array[float] = await _measure(2000, at_panels, all_gone)
	var panel_ms: float = float(int(DestructiblePanel.totals["usec"]) - u0) / 1000.0 / float(maxi(fire_frames.size(), 1))
	await _phys(2)
	var left: int = 0
	for p: DestructiblePanel in panels:
		left += p.left
	var idle_d: Array[float] = await _measure(240, noop)
	var s_a: Dictionary = _stats(idle_a)
	var s_b: Dictionary = _stats(ctl)
	var s_c: Dictionary = _stats(fire_frames)
	var s_d: Dictionary = _stats(idle_d)
	# medians: other jobs on the same PC put 30-80 ms spikes into single frames (see p99); means are reported too
	var extra_fire: float = float(s_c["p50"]) - float(s_b["p50"])
	var extra_after: float = float(s_d["p50"]) - float(s_a["p50"])
	report["perf"] = {"display": DisplayServer.get_name(), "cells": cells.size(), "frames_firing": fire_frames.size(),
		"idle_intact": s_a, "firing_at_brick": s_b, "firing_at_panels": s_c, "idle_all_broken": s_d,
		"extra_ms_while_breaking_median": extra_fire, "extra_ms_after_broken_median": extra_after,
		"extra_ms_while_breaking_mean": float(s_c["mean"]) - float(s_b["mean"]), "extra_ms_after_broken_mean": float(s_d["mean"]) - float(s_a["mean"]), "panel_code_ms_per_frame": panel_ms,
		"totals_while_breaking": _diff(DestructiblePanel.totals, tot0)}
	print("[destruction] perf ", JSON.stringify(report["perf"]))
	_check(left == 0, "10 panels shot to nothing", "%d cells left of %d" % [left, cells.size()])
	_check(extra_fire < 2.0, "breaking 10 panels costs < 2 ms extra per frame vs the same fire at brick",
		"%.3f ms median (panel code %.3f ms/frame, mean %.2f vs %.2f)" % [extra_fire, panel_ms, float(s_c["mean"]), float(s_b["mean"])])
	_check(extra_after < 2.0, "10 fully shot panels cost < 2 ms extra frame time vs intact",
		"%.3f ms median (mean %.2f vs %.2f)" % [extra_after, float(s_d["mean"]), float(s_a["mean"])])


## Runs `step` once per frame for `frames` frames (or until `done` is true) and returns the frame times in ms.
func _measure(frames: int, step: Callable, done: Callable = Callable()) -> Array[float]:
	var out: Array[float] = []
	await get_tree().process_frame
	var last: int = Time.get_ticks_usec()
	for i: int in frames:
		if done.is_valid() and bool(done.call()):
			break
		step.call()
		await get_tree().process_frame
		var now: int = Time.get_ticks_usec()
		out.append(float(now - last) / 1000.0)
		last = now
	return out


func _stats(a: Array[float]) -> Dictionary:
	if a.is_empty():
		return {"mean": 0.0, "p50": 0.0, "p99": 0.0, "n": 0}
	var s: Array[float] = a.duplicate()
	s.sort()
	var sum: float = 0.0
	for v: float in s:
		sum += v
	return {"mean": snappedf(sum / float(s.size()), 0.001), "p50": snappedf(s[s.size() / 2], 0.001), "p99": snappedf(s[mini(s.size() - 1, int(float(s.size()) * 0.99))], 0.001), "n": s.size()}


func _diff(a: Dictionary, b: Dictionary) -> Dictionary:
	var o: Dictionary = {}
	for k: String in a:
		o[k] = int(a[k]) - int(b.get(k, 0))
	return o
