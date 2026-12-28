extends Node
## Player weapon logic: ammo, fire rate, spread/bloom, recoil requests, reload and switch timing.
## Visuals live in weapon_view.gd; this node tells it what happened.

const SWITCH_TIME := 0.35        # full lower + raise
const SPRINT_OUT_TIME := 0.16    # fallback; per weapon: WeaponData.sprint_to_fire

var player: Node = null          # Player
var view: Node = null            # WeaponView
var weapons: Array[WeaponData] = []
var mags: Array[int] = []
var reserves: Array[int] = []
var current: int = 0

var reloading: bool = false
var reload_empty: bool = false
var reload_t: float = 0.0
var reload_dur: float = 0.0
var switching: bool = false
var switch_t: float = 0.0
var switch_to: int = 0

var bloom: float = 0.0
var shot_index: int = 0
var _clock: float = 0.0
var _next_fire: float = 0.0
var _last_shot: float = -10.0
var _trigger_prev: bool = false
var _sprint_out: float = 1.0
var _cone_cache: Basis = Basis.IDENTITY
var _dry_next: float = 0.0
var reload_cancels: int = 0       # test/telemetry: reloads cancelled by sprint or switch
var holstered: bool = false       # story: no gun in the hands (cold open until Sal hands over the Thompson)


func setup(p: Node, v: Node) -> void:
	player = p
	view = v
	for id in ["tommy", "m1911"]:
		var d: WeaponData = WeaponData.by_id(id)
		weapons.append(d)
		mags.append(d.mag_size + d.chamber)
		reserves.append(d.reserve_start)
	view.call("setup", player, self)
	view.call("set_weapon", weapons[current].id)


## Ammo + selected weapon, for checkpoints (SaveGame) and respawn.
func snapshot() -> Dictionary:
	return {"current": current, "mags": Array(mags), "reserves": Array(reserves), "holstered": holstered}


func restore(d: Dictionary) -> void:
	if reloading:
		cancel_reload("respawn")
	switching = false
	view.call("set_switch", 0.0)
	var m: Array = d.get("mags", [])
	var r: Array = d.get("reserves", [])
	for i: int in mini(m.size(), mags.size()):
		mags[i] = int(m[i])
	for i: int in mini(r.size(), reserves.size()):
		reserves[i] = int(r[i])
	current = clampi(int(d.get("current", current)), 0, weapons.size() - 1)
	bloom = 0.0
	holstered = bool(d.get("holstered", false))
	view.call("set_weapon", "" if holstered else weapons[current].id)


## Story: hands empty (no viewmodel, no fire/reload/switch) until draw().
func holster() -> void:
	if reloading:
		cancel_reload("holster")
	switching = false
	holstered = true
	view.call("set_weapon", "")


## Story: take a gun into the hands (index into `weapons`, 0 = Thompson).
func draw(index: int = 0) -> void:
	holstered = false
	current = clampi(index, 0, weapons.size() - 1)
	bloom = 0.0
	_sprint_out = 1.0
	view.call("set_weapon", weapons[current].id)
	view.call("set_switch", 0.0)
	Game.play_sfx("sfx_weapon_switch", player.call("get_eye_position"), -4.0)


## Take a weapon by id into the hands through the controller (HUD label, ammo and view stay in sync).
## Ids not in the loadout are added (tests: "shotgun" = the r870 viewmodel). Returns the index or -1.
func equip(id: String) -> int:
	var i: int = index_of(id)
	if i < 0:
		var d: WeaponData = WeaponData.by_id(id)
		if d == null:
			return -1
		weapons.append(d)
		mags.append(d.mag_size + d.chamber)
		reserves.append(d.reserve_start)
		i = weapons.size() - 1
	if reloading:
		cancel_reload("switch")
	switching = false
	draw(i)
	return i


func data() -> WeaponData:
	if weapons.is_empty():
		return null
	return weapons[current]


func mag() -> int:
	return mags[current] if not mags.is_empty() else 0


func reserve() -> int:
	return reserves[current] if not reserves.is_empty() else 0


func index_of(id: String) -> int:
	for i in weapons.size():
		if weapons[i].id == id:
			return i
	return -1


func give(kind: String, amount: int) -> void:
	var i: int = 0 if kind == "ammo_primary" else 1
	if i < reserves.size():
		reserves[i] += amount


## Current cone half-angle in degrees (for the crosshair).
func current_spread_deg() -> float:
	var d: WeaponData = data()
	if d == null:
		return 0.0
	var ads: bool = bool(player.get("is_ads"))
	var s: float = d.spread_hip_deg
	if ads:
		s *= d.spread_ads_mult
	if bool(player.get("is_crouching")):
		s *= 0.8
	var mf: float = clampf(float(player.get("move_frac")), 0.0, 1.6)
	s += bloom * (d.spread_ads_mult if ads else 1.0) + d.spread_move_deg * mf * (0.4 if ads else 1.0)
	return s


func tick(delta: float, fire: bool, ads: bool, reload_req: bool, switch_req: int) -> void:
	_clock += delta
	var d: WeaponData = data()
	if d == null:
		return
	if holstered:
		_trigger_prev = fire
		return
	var sprinting: bool = bool(player.get("is_sprinting"))
	if sprinting:
		_sprint_out = 0.0
	else:
		_sprint_out += delta
	# bloom recovery
	if _clock - _last_shot > 0.08:
		bloom = maxf(0.0, bloom - d.spread_recover_deg * delta)
	if _clock - _last_shot > 0.4:
		shot_index = 0

	# ---- switching ----
	if switch_req != 0 and not switching:
		var target: int = current
		if switch_req == 3:
			target = (current + 1) % weapons.size()
		elif switch_req >= 1 and switch_req <= weapons.size():
			target = switch_req - 1
		if target != current:
			_start_switch(target)
	if switching:
		var half: float = SWITCH_TIME * 0.5
		var before: float = switch_t
		switch_t += delta
		if before < half and switch_t >= half:
			current = switch_to
			view.call("set_weapon", weapons[current].id)
			bloom = 0.0
		view.call("set_switch", 1.0 - absf(switch_t - half) / half)
		if switch_t >= SWITCH_TIME:
			switching = false
			view.call("set_switch", 0.0)
		_trigger_prev = fire
		return

	# ---- reloading ----
	# sprint cancels a reload until the mag is seated (reload_commit); after that it just completes
	if reloading and sprinting:
		if reload_t / maxf(reload_dur, 0.01) < d.reload_commit:
			cancel_reload("sprint")
		else:
			_finish_reload()
	if reloading:
		reload_t += delta
		if reload_t >= reload_dur:
			_finish_reload()
	elif reload_req:
		start_reload()

	# ---- firing ----
	var can_fire: bool = not reloading and not sprinting and _sprint_out >= d.sprint_to_fire
	if fire and can_fire:
		if mags[current] > 0:
			if _clock >= _next_fire and (d.automatic or not _trigger_prev):
				_shoot(d, ads)
		elif not _trigger_prev or (d.automatic and _clock >= _dry_next and _clock - _last_shot > 0.15):
			# review M7: a held trigger on an empty auto weapon also clicks and auto-reloads (bot holds fire)
			_dry_next = _clock + 0.4
			Game.play_sfx("sfx_dry_fire", player.call("get_eye_position"), -4.0)
			if reserves[current] > 0:
				start_reload()
	_trigger_prev = fire


func _start_switch(target: int) -> void:
	if reloading:
		cancel_reload("switch")
	switching = true
	switch_t = 0.0
	switch_to = target
	Game.play_sfx("sfx_weapon_switch", player.call("get_eye_position"), -6.0)


## Abort a reload before the mag is seated: no ammo moves, the old mag stays in.
func cancel_reload(reason: String = "") -> void:
	if not reloading:
		return
	reloading = false
	reload_cancels += 1
	view.call("cancel_reload")
	Game.log_event("reload_cancel", {"weapon": data().id, "reason": reason, "at": reload_t})


func start_reload() -> void:
	var d: WeaponData = data()
	if reloading or switching:
		return
	var capacity: int = d.mag_size + (d.chamber if mags[current] > 0 else 0)
	if mags[current] >= capacity or reserves[current] <= 0:
		return
	reloading = true
	reload_empty = mags[current] == 0
	reload_t = 0.0
	reload_dur = d.reload_empty if reload_empty else d.reload_tactical
	view.call("start_reload", reload_empty, reload_dur)
	Game.log_event("reload", {"weapon": d.id, "empty": reload_empty})


func _finish_reload() -> void:
	var d: WeaponData = data()
	reloading = false
	var capacity: int = d.mag_size + (d.chamber if not reload_empty else 0)
	var need: int = capacity - mags[current]
	var take: int = mini(need, reserves[current])
	mags[current] += take
	reserves[current] -= take


func _shoot(d: WeaponData, ads: bool) -> void:
	mags[current] -= 1
	_next_fire = maxf(_next_fire, _clock - 0.02) + d.shot_interval()
	var crouch: bool = bool(player.get("is_crouching"))
	var spread: float = current_spread_deg()
	if d.first_shot_accurate and _clock - _last_shot > 0.45 and float(player.get("move_frac")) < 0.25:
		spread *= 0.0 if ads else 0.3
	var cam: Camera3D = player.get("camera")
	var b: Basis = cam.global_transform.basis
	var origin: Vector3 = cam.global_position
	var world: World3D = cam.get_world_3d()
	var excl: Array[RID] = [(player as CollisionObject3D).get_rid()]
	var any_hit: bool = false
	var killed: bool = false
	var head: bool = false
	for i in maxi(1, d.pellets):
		var s: float = spread + (d.pellet_spread_deg if d.pellets > 1 else 0.0)
		var dir: Vector3 = _cone(b, s)
		var hits: Array[Dictionary] = Ballistics.fire(world, origin, dir, d.damage, d.penetration, d.range_m, player, excl)
		for h in hits:
			var dn: Variant = h.get("damageable")
			if dn is Node and is_instance_valid(dn) and not (dn as Node).is_in_group("crew"):   # hit marker: enemies only
				any_hit = true
				killed = killed or bool(h.get("killed", false))
				head = head or bool(h.get("headshot", false))
	bloom = minf(bloom + d.spread_per_shot_deg, d.spread_max_deg)
	var r: Vector2 = d.recoil_for(shot_index)
	r += Vector2(randf_range(-d.recoil_random.x, d.recoil_random.x), randf_range(-d.recoil_random.y, d.recoil_random.y))
	var mult: float = (0.6 if ads else 1.0) * (0.8 if crouch else 1.0)
	player.set("recoil_recover", d.recoil_recover)
	player.call("add_recoil", maxf(r.x, 0.2) * mult, r.y * mult)
	shot_index += 1
	_last_shot = _clock
	var muzzle: Vector3 = view.call("muzzle_position")
	Game.shot_fired.emit(player, muzzle, d.loud)
	Game.play_sfx(d.sfx_fire, origin, 0.0)
	view.call("on_fire", ads)
	Game.stats["shots"] = int(Game.stats.get("shots", 0)) + 1
	if any_hit:
		Game.stats["hits"] = int(Game.stats.get("hits", 0)) + 1
		Game.hit_confirmed.emit(killed, head)


func _cone(b: Basis, deg: float) -> Vector3:
	var fwd: Vector3 = -b.z
	if deg <= 0.001:
		return fwd
	var r: float = tan(deg_to_rad(deg)) * sqrt(randf())
	var a: float = randf() * TAU
	return (fwd + b.x * cos(a) * r + b.y * sin(a) * r).normalized()
