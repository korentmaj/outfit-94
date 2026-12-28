class_name Actor
extends CharacterBody3D
## AI combatant (bratva enemy or crew bodyguard). Owns body, movement, weapon, health; perception.gd and
## brain.gd do the thinking. See ARCHITECTURE.md for the contract.

const Env := preload("res://scripts/ai/ai_env.gd")
const Cover := preload("res://scripts/ai/cover_system.gd")
const PerceptionScript := preload("res://scripts/ai/perception.gd")
const BrainScript := preload("res://scripts/ai/brain.gd")
const BodyScript := preload("res://scripts/ai/actor_body.gd")
const Looks := preload("res://scripts/ai/char_looks.gd")
const ACTOR_PATH := "res://scripts/ai/actor.gd"
const WEAPON_DATA_PATH := "res://scripts/player/weapon_data.gd"

const RADIUS := 0.35
const HEIGHT_STAND := 1.8
const HEIGHT_CROUCH := 1.15
const WALK_SPEED := 2.3
const RUN_SPEED := 4.6
const CROUCH_SPEED := 1.6
const TURN_SPEED := 7.0
const PERCEPTION_INTERVAL := 0.1
const PATH_INTERVAL := 0.25

## Generic names only: cast names (Sal, Nicky, Arkady ...) pick a unique look, so grunts never get them.
const CREW_NAMES := ["Tony", "Vinnie", "Joey", "Rocco", "Sonny", "Benny", "Gino", "Mikey"]
const BRATVA_NAMES := ["Dmitri", "Lyosha", "Boris", "Kolya", "Gena", "Vadim", "Sergei", "Yura", "Misha", "Zhenya"]
const KNOCKDOWN_TIME := 8.0          # kill_protected allies stay down this long
const YIELD_DIST := 1.3              # allies step out of the player's way (ghost through) inside this
const YIELD_TIME := 0.9

## Fallback stats when WeaponData is missing: damage, penetration, range, rpm, mag, reload.
const WEAPON_FALLBACK := {
	"tommy": [34.0, 22.0, 140.0, 700.0, 50, 3.0], "m1911": [40.0, 16.0, 90.0, 420.0, 7, 1.8],
	"ak": [30.0, 26.0, 200.0, 600.0, 30, 2.6], "shotgun": [14.0, 9.0, 45.0, 70.0, 6, 3.0],
}

@export var team: String = "bratva"
## Shared API (v2): faction "crew" | "bratva" | "civilian" (= team for fighters), look_id = manifest
## "characters" id, display_name (setting a cast name such as "Nicky" swaps to that character's look).
@export var display_name: String = "":
	set(v):
		display_name = v
		_on_name_set()
var faction: String = ""
var look_id: String = ""
## Story-critical ally (Nicky): lethal damage knocks him down for KNOCKDOWN_TIME s, then he gets up.
var kill_protected: bool = false
var knocked_down: bool = false
var _knock_until: float = -1.0
var _yield_until: float = -1.0
var _last_headshot: bool = false
static var _look_seq: Dictionary = {}
@export var weapon_id: String = "tommy"
var role: String = "assault"
var health: float = 100.0
var max_health: float = 100.0
var state: String = "idle"
var dead: bool = false
var is_crouching: bool = false
var lean: float = 0.0
## Last time the player had this actor on screen with a clear line of sight (minimap).
var last_seen_by_player_time: float = -100.0
## Extra damage multiplier on incoming hits (crew bodyguards take x1.3 so they fall during the level).
var damage_taken_mult: float = 1.0
## Per-actor counters for tests/HUD: shots, hits, wallbang_hits, kills, flanks, still_time, cover_still_time,
## covers_used (Dictionary), max_travel.
var ai_stats: Dictionary = {}

var perception: RefCounted
var brain: RefCounted
var body: Node3D
var agent: NavigationAgent3D

# Weapon.
var w_damage: float = 30.0
var w_pen: float = 20.0
var w_range: float = 120.0
var w_rpm: float = 600.0
var w_mag: int = 30
var w_reload: float = 2.5
var w_pellets: int = 1
var w_sfx: String = ""
var mag: int = 30
var reload_until: float = -1.0

# Movement.
var _move_target: Vector3 = Vector3.ZERO
var _has_move: bool = false
var _move_speed: float = RUN_SPEED
var _path_set_time: float = -10.0
var _path_target: Vector3 = Vector3(INF, INF, INF)
var _safe_vel: Vector3 = Vector3.ZERO
var _face_point: Vector3 = Vector3.ZERO
var _has_face: bool = false
var _aim_pitch: float = 0.0
var _crouch_want: bool = false
var _lean_want: float = 0.0
var _shape: CapsuleShape3D
var _col: CollisionShape3D
var _exclude: Array[RID] = []
var _p_exclude: Array[RID] = []
var _next_perception: float = 0.0
var _stuck_check_time: float = 0.0
var _stuck_check_pos: Vector3 = Vector3.ZERO
var stuck: bool = false
var _spawn_pos: Vector3 = Vector3.ZERO
var _seen_q: PhysicsRayQueryParameters3D
var _gravity: float = 9.8
var _dead_time: float = 0.0
var _nav_ok: bool = false
var _nav_check_time: float = -10.0


## p_display: cast name set before _ready, so a named actor builds its body once (not grunt look, then cast look).
static func spawn(parent: Node, p_team: String, pos: Vector3, p_weapon_id: String, p_role: String,
		p_display: String = "") -> Actor:
	var s: GDScript = load(ACTOR_PATH)
	var a: Actor = s.new()
	a.team = p_team
	a.weapon_id = p_weapon_id
	a.role = p_role
	a.position = pos
	if p_display != "":
		a.display_name = p_display
	parent.add_child(a)
	return a


func _init() -> void:
	ai_stats = {"shots": 0, "hits": 0, "wallbang_hits": 0, "wallbang_shots": 0, "kills": 0, "flanks": 0,
		"still_time": 0.0, "cover_still_time": 0.0, "covers_used": {}, "max_travel": 0.0, "pushes": 0,
		"repositions": 0, "retreats": 0, "suppress_bursts": 0}


func _ready() -> void:
	add_to_group("damageable")
	add_to_group(team)
	add_to_group("actors")
	if faction == "":
		faction = team if team in ["crew", "bratva"] else "civilian"
	if display_name == "":
		var pool: Array = CREW_NAMES if team == "crew" else BRATVA_NAMES
		display_name = str(pool[get_instance_id() % pool.size()])
	if team == "crew":
		max_health = 120.0
		if role == "guard":
			damage_taken_mult = BrainScript.ALLY_DAMAGE_TAKEN
	else:
		max_health = 100.0
	health = max_health
	collision_layer = Env.L_ACTORS
	collision_mask = Env.L_WORLD | Env.L_PLAYER | Env.L_ACTORS | Env.L_BLOCKERS
	floor_snap_length = 0.3
	_gravity = float(ProjectSettings.get_setting("physics/3d/default_gravity", 9.8))
	_shape = CapsuleShape3D.new()
	_shape.radius = RADIUS
	_shape.height = HEIGHT_STAND
	_col = CollisionShape3D.new()
	_col.shape = _shape
	_col.position.y = HEIGHT_STAND * 0.5
	add_child(_col)
	_exclude = [get_rid()]
	_load_weapon()
	agent = NavigationAgent3D.new()
	agent.radius = 0.4
	agent.height = HEIGHT_STAND
	agent.avoidance_enabled = true
	agent.max_speed = RUN_SPEED + 0.5
	agent.neighbor_distance = 6.0
	agent.max_neighbors = 6
	agent.path_desired_distance = 0.6
	agent.target_desired_distance = 0.35
	agent.path_max_distance = 3.0
	agent.velocity_computed.connect(_on_velocity_computed)
	add_child(agent)
	if look_id == "":
		look_id = _pick_look(display_name)
	_make_body()
	perception = PerceptionScript.new()
	perception.call("setup", self)
	brain = BrainScript.new()
	brain.call("setup", self)
	_seen_q = PhysicsRayQueryParameters3D.new()
	_seen_q.collision_mask = Env.MASK_SIGHT
	_spawn_pos = global_position
	_stuck_check_pos = global_position
	_next_perception = Env.now() + randf() * PERCEPTION_INTERVAL
	_face_point = global_position - global_basis.z * 5.0


## Next pool look for this faction (sequential, so a group shows different people), or the cast look.
func _pick_look(nm: String) -> String:
	if not Looks.has_assets():
		return ""
	var named: Dictionary = Looks.table().get("_named", {})
	if named.has(nm.strip_edges().to_lower()):
		return Looks.pick(faction, nm, 0)
	var n: int = int(_look_seq.get(faction, randi() % 8))
	_look_seq[faction] = n + 1
	return Looks.pick(faction, "", n)


func _make_body() -> void:
	if body != null:
		remove_child(body)
		body.queue_free()
	body = BodyScript.new()
	body.name = "Body"
	add_child(body)
	body.call("build", team, get_instance_id() % 2, weapon_id, look_id)
	if look_id != "" and not bool(body.get("real_look")):
		look_id = ""
	var L: Dictionary = Looks.look(look_id)
	if bool(L.get("kill_protected", false)):
		kill_protected = true
	Env.call_game(&"log_event", ["actor_look", {"name": display_name, "team": team, "look": look_id}])


## display_name set after spawn (Level.spawn_actor does that): a cast name swaps to the cast look.
func _on_name_set() -> void:
	if body == null or dead or not is_inside_tree():
		return
	var named: Dictionary = Looks.table().get("_named", {})
	if not named.has(display_name.strip_edges().to_lower()):
		return
	var want: String = Looks.pick(faction, display_name, 0)
	if want == look_id or want == "":
		return
	look_id = want
	_make_body()


## Force a look (cutscene / level): rebuilds the body.
func set_look(id: String) -> void:
	look_id = id
	if body != null and not dead:
		_make_body()


func _exit_tree() -> void:
	if perception != null:
		perception.call("shutdown")
	Cover.release_all(self)


func _load_weapon() -> void:
	var wd: Object = null
	if ResourceLoader.exists(WEAPON_DATA_PATH):
		var s: Script = load(WEAPON_DATA_PATH)
		if s != null and Env.script_has(s, "by_id"):
			var v: Variant = s.call(&"by_id", weapon_id)
			if v is Object:
				wd = v
	if wd != null:
		w_damage = float(wd.get("damage"))
		w_pen = float(wd.get("penetration"))
		w_range = float(wd.get("range_m"))
		w_rpm = float(wd.get("rpm"))
		w_mag = int(wd.get("mag_size"))
		w_reload = float(wd.get("reload_tactical"))
		w_pellets = maxi(1, int(wd.get("pellets")))
		w_sfx = str(wd.get("sfx_fire"))
	else:
		var f: Array = WEAPON_FALLBACK.get(weapon_id, WEAPON_FALLBACK["tommy"])
		w_damage = f[0]
		w_pen = f[1]
		w_range = f[2]
		w_rpm = f[3]
		w_mag = f[4]
		w_reload = f[5]
		w_pellets = 8 if weapon_id == "shotgun" else 1
	mag = w_mag


# ---------------------------------------------------------------- contract API

func get_eye_position() -> Vector3:
	var h: float = 1.05 if is_crouching else 1.62
	return global_position + Vector3.UP * h + global_basis.x * lean * 0.35


## World Y where the head starts (Ballistics marks hits above it as headshots).
func get_head_height() -> float:
	return global_position.y + (0.88 if is_crouching else 1.45)


func take_damage(info: DamageInfo) -> void:
	if dead:
		return
	var amount: float = info.amount * damage_taken_mult
	if not info.headshot and info.point.y >= get_head_height():
		info.headshot = true
		amount *= 2.5
	if knocked_down:
		return
	_last_headshot = info.headshot
	health -= amount
	if kill_protected and health <= 0.0:
		_knock_down()
		return
	if body != null:
		body.call("flinch")
	var now: float = Env.now()
	var att: Node3D = info.attacker as Node3D
	if att != null and perception != null:
		perception.call("remember", att, att.global_position, now, true)
	if brain != null:
		brain.call("on_damaged", info, now)
	if health <= 0.0:
		_die(info)


func set_escort_target(n: Node3D) -> void:
	brain.call("set_escort_target", n)


func escort_to(pos: Vector3) -> void:
	brain.call("escort_to", pos)


## Story beat: kill this actor now (level script).
func kill_scripted(from_dir: Vector3 = Vector3.ZERO) -> void:
	if dead:
		return
	var info := DamageInfo.new()
	info.amount = health + 1.0
	info.point = global_position + Vector3.UP * 1.2
	info.dir = from_dir if from_dir != Vector3.ZERO else -global_basis.z
	info.surface = "flesh"
	health = 0.0
	_die(info)


## Level hook: make this actor shout a callout kind ("flank", "reload", "hit", "find_him", "cover_me",
## "kitchen", "get_down", "down", "car").
func callout(kind: String) -> void:
	brain.call("callout", kind, true)


# ---------------------------------------------------------------- movement primitives (brain uses these)

func move_to(p: Vector3, run: bool = true) -> void:
	_move_target = p
	_has_move = true
	_move_speed = RUN_SPEED if run else WALK_SPEED


func stop_moving() -> void:
	_has_move = false
	_path_target = Vector3(INF, INF, INF)


func is_moving() -> bool:
	return _has_move


func arrived(tol: float = 0.45) -> bool:
	var d: Vector3 = _move_target - global_position
	d.y = 0.0
	return d.length() <= tol


func face(p: Vector3) -> void:
	_face_point = p
	_has_face = true


func clear_face() -> void:
	_has_face = false


func set_crouch(on: bool) -> void:
	_crouch_want = on


func set_lean(v: float) -> void:
	_lean_want = clampf(v, -1.0, 1.0)


func is_reloading() -> bool:
	return reload_until > Env.now()


func start_reload() -> void:
	if is_reloading() or mag >= w_mag:
		return
	reload_until = Env.now() + w_reload
	body.call("set_reloading", true, w_reload)


func muzzle_position() -> Vector3:
	var m: Node3D = body.get("muzzle")
	if m == null:
		return get_eye_position() - global_basis.z * 0.5
	return m.global_position


## Facing error to a point, radians (yaw only).
func yaw_error(p: Vector3) -> float:
	var to: Vector3 = p - global_position
	to.y = 0.0
	if to.length_squared() < 0.0001:
		return 0.0
	var fwd: Vector3 = -global_basis.z
	fwd.y = 0.0
	return absf(fwd.normalized().signed_angle_to(to.normalized(), Vector3.UP))


## Fires one round (or one shotgun shell) toward aim_point with a spread cone in degrees.
## Returns the Ballistics hit list.
func fire_at(aim_point: Vector3, spread_deg: float, damage_scale: float) -> Array:
	if mag <= 0 or is_reloading():
		return []
	mag -= 1
	var from: Vector3 = muzzle_position()
	# Muzzle buried in cover or a wall? Fire from the eye line instead so they don't shoot their own cover.
	var eye: Vector3 = get_eye_position()
	_seen_q.from = eye
	_seen_q.to = from
	_seen_q.exclude = _exclude
	if not get_world_3d().direct_space_state.intersect_ray(_seen_q).is_empty():
		from = eye
	var all_hits: Array = []
	Env.emit(&"shot_fired", [self, from, true])
	for p in w_pellets:
		var dir: Vector3 = (aim_point - from).normalized()
		var sp: float = spread_deg + (3.5 if w_pellets > 1 else 0.0)
		dir = _spread(dir, sp)
		var hits: Array = Env.fire(get_world_3d(), from, dir,
			w_damage * damage_scale, w_pen, w_range, self, _exclude)
		all_hits.append_array(hits)
	ai_stats["shots"] = int(ai_stats["shots"]) + 1
	for h in all_hits:
		var c: Node = h.get("collider") as Node
		var d: Node = _damageable_of(c)
		if d != null and d != self:
			ai_stats["hits"] = int(ai_stats["hits"]) + 1
			if bool(h.get("penetrated", false)):
				ai_stats["wallbang_hits"] = int(ai_stats["wallbang_hits"]) + 1
	if body != null:
		body.call("muzzle_flash")
	if w_sfx != "":
		Env.call_game(&"play_sfx", [w_sfx, from, 0.0])
	if mag <= 0:
		start_reload()
	return all_hits


func _damageable_of(c: Node) -> Node:
	var n: Node = c
	while n != null:
		if n.is_in_group("damageable"):
			return n
		n = n.get_parent()
	return null


func _spread(dir: Vector3, deg: float) -> Vector3:
	if deg <= 0.0:
		return dir
	var r: float = deg_to_rad(deg) * sqrt(randf())
	var a: float = randf() * TAU
	var side: Vector3 = dir.cross(Vector3.UP)
	if side.length_squared() < 0.001:
		side = Vector3.RIGHT
	side = side.normalized()
	var up: Vector3 = side.cross(dir).normalized()
	return (dir + (side * cos(a) + up * sin(a)) * tan(r)).normalized()


# ---------------------------------------------------------------- frame

func _physics_process(delta: float) -> void:
	if dead:
		_dead_time += delta
		body.call("set_motion", delta, 0.0, 0.0, 0.0, 0.0)
		if not is_on_floor() and _dead_time < 3.0:
			velocity = Vector3(0, velocity.y - _gravity * delta, 0)
			move_and_slide()
		elif _dead_time > 3.0:
			set_physics_process(false)
		return
	var now: float = Env.now()
	if knocked_down:
		_update_knockdown(now, delta)
		return
	if team == "crew":
		_update_yield(now)
	perception.call("decay", delta)
	if now >= _next_perception:
		_next_perception = now + PERCEPTION_INTERVAL
		perception.call("tick", now)
		_update_seen_by_player(now)
	if reload_until > 0.0 and now >= reload_until:
		reload_until = -1.0
		mag = w_mag
		body.call("set_reloading", false)
	brain.call("update", delta, now)
	_update_stance()
	_move(delta, now)
	_turn(delta)
	var hs: float = Vector2(velocity.x, velocity.z).length()
	body.call("set_motion", delta, hs, 1.0 if is_crouching else 0.0, lean, _aim_pitch)
	_track_stats(delta, hs)


func _update_stance() -> void:
	if _crouch_want != is_crouching:
		is_crouching = _crouch_want
		_shape.height = HEIGHT_CROUCH if is_crouching else HEIGHT_STAND
		_col.position.y = _shape.height * 0.5
	lean = move_toward(lean, _lean_want, 0.08)


func _nav_ready(now: float) -> bool:
	if now - _nav_check_time > 1.0:
		_nav_check_time = now
		var map: RID = get_world_3d().navigation_map
		_nav_ok = NavigationServer3D.map_get_iteration_id(map) > 0 and not NavigationServer3D.map_get_regions(map).is_empty()
	return _nav_ok


func _move(delta: float, now: float) -> void:
	var desired: Vector3 = Vector3.ZERO
	if _has_move:
		var flat_to: Vector3 = _move_target - global_position
		flat_to.y = 0.0
		if flat_to.length() <= 0.35:
			_has_move = false
		else:
			var speed: float = _move_speed
			if is_crouching:
				speed = minf(speed, CROUCH_SPEED)
			var next: Vector3 = _move_target
			if _nav_ready(now):
				if now - _path_set_time >= PATH_INTERVAL and _path_target.distance_to(_move_target) > 0.3:
					agent.target_position = _move_target
					_path_target = _move_target
					_path_set_time = now
				next = agent.get_next_path_position()
			var d: Vector3 = next - global_position
			d.y = 0.0
			if d.length_squared() < 0.0001:
				if _nav_ready(now) and agent.is_navigation_finished():
					_has_move = false   # closest reachable point: stop instead of grinding into the wall (M2)
					d = Vector3.ZERO
				else:
					d = flat_to
			desired = d.normalized() * speed
			# Slow down on the last meter so they settle on the marker.
			if flat_to.length() < 1.0:
				desired *= clampf(flat_to.length() + 0.3, 0.3, 1.0)
	if agent.avoidance_enabled and _nav_ready(now):
		agent.velocity = desired
		if desired == Vector3.ZERO:
			_safe_vel = Vector3.ZERO
	else:
		_safe_vel = desired
	velocity.x = _safe_vel.x
	velocity.z = _safe_vel.z
	if is_on_floor():
		velocity.y = -0.5
	else:
		velocity.y -= _gravity * delta
	move_and_slide()
	# Stuck check every 1.5 s while trying to move.
	if now - _stuck_check_time > 1.5:
		var moved: float = global_position.distance_to(_stuck_check_pos)
		stuck = _has_move and moved < 0.25
		_stuck_check_time = now
		_stuck_check_pos = global_position


func _on_velocity_computed(v: Vector3) -> void:
	_safe_vel = Vector3(v.x, 0.0, v.z)


func _turn(delta: float) -> void:
	var target_dir: Vector3 = Vector3.ZERO
	if _has_face:
		target_dir = _face_point - global_position
	elif Vector2(velocity.x, velocity.z).length() > 0.5:
		target_dir = velocity
	target_dir.y = 0.0
	if target_dir.length_squared() < 0.0001:
		return
	var want: float = atan2(-target_dir.x, -target_dir.z)
	rotation.y = rotate_toward(rotation.y, want, TURN_SPEED * delta)
	if _has_face:
		var eye: Vector3 = get_eye_position()
		var dv: Vector3 = _face_point - eye
		var hd: float = Vector2(dv.x, dv.z).length()
		_aim_pitch = atan2(dv.y, maxf(hd, 0.1))
	else:
		_aim_pitch = 0.0


func _update_seen_by_player(now: float) -> void:
	if team == "crew":
		return
	var p: Node3D = Env.player()
	if p == null:
		return
	var peye: Vector3 = p.call("get_eye_position") if p.has_method("get_eye_position") else p.global_position + Vector3.UP * 1.6
	var chest: Vector3 = global_position + Vector3.UP * (0.8 if is_crouching else 1.3)
	var to: Vector3 = chest - peye
	if to.length() > 60.0:
		return
	var cam: Camera3D = p.get_viewport().get_camera_3d() if p.is_inside_tree() else null
	var fwd: Vector3 = -(cam.global_basis.z if cam != null else p.global_basis.z)
	if fwd.dot(to.normalized()) < 0.64:
		return
	_seen_q.from = peye
	_seen_q.to = chest
	_p_exclude.clear()
	if p is CollisionObject3D:
		_p_exclude.append((p as CollisionObject3D).get_rid())
	_seen_q.exclude = _p_exclude
	var r: Dictionary = get_world_3d().direct_space_state.intersect_ray(_seen_q)
	if r.is_empty() or r["collider"] == self:
		last_seen_by_player_time = now


func _track_stats(delta: float, hs: float) -> void:
	var travel: float = global_position.distance_to(_spawn_pos)
	if travel > float(ai_stats["max_travel"]):
		ai_stats["max_travel"] = travel
	if hs < 0.3:
		ai_stats["still_time"] = float(ai_stats["still_time"]) + delta
		if bool(brain.call("is_in_cover")):
			ai_stats["cover_still_time"] = float(ai_stats["cover_still_time"]) + delta


# ---------------------------------------------------------------- knock-down (kill_protected) + yield

func _knock_down() -> void:
	knocked_down = true
	health = 1.0
	_knock_until = Env.now() + KNOCKDOWN_TIME
	state = "down"
	velocity = Vector3.ZERO
	_has_move = false
	Cover.release_all(self)
	remove_from_group("damageable")
	body.call("knock_down")
	Env.call_game(&"log_event", ["ally_down", {"name": display_name}])
	Env.emit(&"subtitle", [display_name, "Agh! I'm hit...", 2.0])


func _update_knockdown(now: float, delta: float) -> void:
	body.call("set_motion", delta, 0.0, 0.0, 0.0, 0.0)
	if not is_on_floor():
		velocity = Vector3(0, velocity.y - _gravity * delta, 0)
		move_and_slide()
	if now < _knock_until:
		return
	knocked_down = false
	health = max_health * 0.5
	state = "follow"
	add_to_group("damageable")
	body.call("get_up")
	var vid: String = "vo_nicky_im_good" if display_name.to_lower().begins_with("nicky") else ""
	if vid != "":
		Env.call_game(&"play_voice", [vid, get_eye_position()])
	Env.emit(&"subtitle", [display_name, Env.voice_text(vid, "I'm good, I'm good."), 2.2])
	Env.call_game(&"log_event", ["ally_up", {"name": display_name}])


## Allies never block the player (doors, corridors): when he walks into one, the ally lets him pass through
## for a moment (no collision with the player) and steps aside.
func _update_yield(now: float) -> void:
	var p: Node3D = Env.player()
	if p == null or not (p is CharacterBody3D):
		return
	var to_me: Vector3 = global_position - p.global_position
	to_me.y = 0.0
	var d: float = to_me.length()
	var pv: Vector3 = (p as CharacterBody3D).velocity
	pv.y = 0.0
	if d < YIELD_DIST and pv.length() > 0.5 and pv.normalized().dot(to_me.normalized()) > 0.2:
		if _yield_until < now:
			Env.call_game(&"log_event", ["ally_yield", {"name": display_name}])
		_yield_until = now + YIELD_TIME
		collision_mask = Env.L_WORLD | Env.L_ACTORS | Env.L_BLOCKERS
		add_collision_exception_with(p)
		var side: Vector3 = pv.normalized().cross(Vector3.UP)
		if side.dot(to_me) < 0.0:
			side = -side
		move_to(global_position + side * 1.1 + pv.normalized() * 0.3, false)
	elif _yield_until > 0.0 and now > _yield_until:
		_yield_until = -1.0
		collision_mask = Env.L_WORLD | Env.L_PLAYER | Env.L_ACTORS | Env.L_BLOCKERS
		remove_collision_exception_with(p)


# ---------------------------------------------------------------- death

func _die(info: DamageInfo) -> void:
	dead = true
	health = 0.0
	state = "dead"
	velocity = Vector3.ZERO
	_has_move = false
	brain.call("on_death")
	perception.call("shutdown")
	Cover.release_all(self)
	Cover.release_flank(team, self)
	remove_from_group("damageable")
	collision_layer = 0
	collision_mask = Env.L_WORLD
	agent.avoidance_enabled = false
	set_crouch(false)
	if not _try_ragdoll(info):
		body.call("die", info.dir)
	var killer: Node = info.attacker
	if killer != null and is_instance_valid(killer) and killer.get("ai_stats") is Dictionary:
		var ks: Dictionary = killer.get("ai_stats")
		ks["kills"] = int(ks.get("kills", 0)) + 1
	Env.emit(&"actor_died", [self, team])
	Env.call_game(&"log_event", ["kill", {"victim": display_name, "team": team, "role": role,
		"by": (killer.name if killer != null and is_instance_valid(killer) else ""),
		"by_player": killer != null and is_instance_valid(killer) and killer.is_in_group("player"),
		"headshot": info.headshot, "penetrated": info.penetrated, "weapon": weapon_id}])
	if team == "bratva":
		var kind: String = "ammo_secondary" if weapon_id == "m1911" else "ammo_primary"
		var amt: int = 7 if weapon_id == "m1911" else (20 if weapon_id == "tommy" else 15)
		Env.drop_pickup(get_parent(), global_position + Vector3.UP * 0.3, kind, amt)


## Ragdoll only when the model ships a PhysicalBoneSimulator3D with bones (we never generate them at
## runtime, that path is editor-only and fragile). Returns true when a ragdoll started.
func _try_ragdoll(info: DamageInfo) -> bool:
	var skel: Skeleton3D = body.call("get_skeleton")
	if skel == null:
		return false
	var sims: Array[Node] = skel.find_children("*", "PhysicalBoneSimulator3D", true, false)
	if sims.is_empty():
		return false
	var sim: PhysicalBoneSimulator3D = sims[0]
	var bones: Array[Node] = sim.find_children("*", "PhysicalBone3D", true, false)
	if bones.is_empty():
		return false
	var anim: AnimationPlayer = body.find_child("AnimationPlayer", true, false) as AnimationPlayer
	if anim != null:
		anim.stop()
	sim.active = true
	sim.physical_bones_start_simulation()
	for b in bones:
		var pb: PhysicalBone3D = b
		pb.apply_central_impulse(info.dir * 40.0 * pb.mass / maxf(1.0, float(bones.size())))
	return true
