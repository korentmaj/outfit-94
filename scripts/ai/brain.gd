extends RefCounted
## Utility / state machine for one Actor.
## States: idle, follow (guards), alert, move_to_cover, in_cover, peek_shoot, suppress, flank, push,
## reposition, retreat, dead. Decisions run at ~5 Hz; firing and movement execute every physics frame.

const Env := preload("res://scripts/ai/ai_env.gd")
const Cover := preload("res://scripts/ai/cover_system.gd")
const ActorScript := preload("res://scripts/ai/actor.gd")
const PerceptionScript := preload("res://scripts/ai/perception.gd")

# ---------------------------------------------------------------- tuning (normal difficulty)
const THINK_INTERVAL := 0.2
const REACTION := Vector2(0.3, 0.55)          # seconds after first seeing a hostile before the first shot
const BURST_AUTO := Vector2i(3, 7)            # rounds per burst, tommy / ak
const BURST_PISTOL := Vector2i(1, 3)
const BURST_PAUSE := Vector2(0.3, 0.75)
const PISTOL_INTERVAL := Vector2(0.22, 0.42)
const PEEK_TIME := Vector2(1.0, 2.5)
const SUPPRESS_TIME := Vector2(1.4, 2.8)
const COVER_WAIT := Vector2(0.5, 1.5)
const COVER_WAIT_SUPPRESSED := Vector2(1.5, 2.5)
const SUPPRESS_MEMORY := 7.0                  # keep firing at a last known position this long
const LOSE_TARGET := 45.0                     # memory of a hostile; after SEARCH_AFTER without contact they search
const SEARCH_AFTER := 8.0
const SEARCH_CHECK := 2.5                     # seconds looking around at the last known position
const MAX_SEARCHERS := 2
const REEXPOSE_HIDDEN := 0.6                  # hidden this long, then seen again = new exposure (first burst misses)
const REEXPOSE_REACTION := Vector2(0.12, 0.25)
const FLANK_MIN_ANGLE := 60.0
const MAX_FLANKERS := 2
const FLANK_CHANCE := 0.3                     # per cover decision, role "assault" (x2.5 for "flanker")
const FLANK_COOLDOWN := 9.0
const FLANK_TIMEOUT := 14.0
const PUSH_RANGE := 15.0
const PUSH_CHANCE := 0.55
const PUSH_TIME := 3.5
const RETREAT_HEALTH := 30.0
const REPOSITION_COOLDOWN := 2.5
## Per-shot hit chance at <= FALLOFF_NEAR m against a still, standing target.
const BASE_HIT := {"tommy": 0.37, "m1911": 0.43, "ak": 0.4, "shotgun": 0.6}
const FALLOFF_NEAR := 8.0
const FALLOFF_FAR := 60.0
const MOVING_MULT := 0.7
const EXPOSED_MULT := 1.6                     # target in view for longer than EXPOSED_AFTER
const EXPOSED_AFTER := 1.5
const AIM_SETTLE_MIN := 0.55                  # hit chance factor right after he comes into view
const AIM_SETTLE_TIME := 1.2
const LOW_PROFILE_MULT := 0.6                 # target crouched or leaning
const SUPPRESSED_MULT := 0.5
const RUN_AND_GUN_MULT := 0.5
const ALLY_ACCURACY := 0.45
const ALLY_DAMAGE_TAKEN := 1.3
const ALLY_DAMAGE := 0.9                      # damage scale of guard rounds vs bratva
const DAMAGE_SCALE := 0.45                    # AI rounds vs other actors (allies)
## playtest v2: a normal player must survive the first fight. Against the player AI rounds do less and miss more:
## standing in the open against 2 shooters lasts ~6-8 s (measured: ai_scenarios --scenario=ttk).
const PLAYER_DAMAGE_SCALE := 0.5   # feel agent: 0.38 -> 0.5, careless bot took 47-124 dmg per slice (150 hp + regen), never in danger
const PLAYER_ACC_MULT := 1.0
## Attack tokens: only max_shooters bratva fire at the player at once; the rest wait in cover or put
## harmless suppressing rounds near him. A token is leased for TOKEN_LEASE s, then handed on.
const DEFAULT_MAX_SHOOTERS := 2
const TOKEN_LEASE := Vector2(2.5, 4.0)
const TOKEN_COOLDOWN := 1.5
const STAGGER_TIME := 0.45                    # hit: no shot for this long (flinch)
const FIRST_BURST_MISSES := true
const GUARD_COVER_RADIUS := 9.0               # guards take cover within this of the escort target
const VOICE_GLOBAL_COOLDOWN := 2.5
const VOICE_SAME_COOLDOWN := 9.0
const DIFFICULTY := {
	"easy": {"acc": 0.65, "react": 1.35, "dmg": 0.7},
	"normal": {"acc": 1.0, "react": 1.0, "dmg": 1.0},
	"hard": {"acc": 1.3, "react": 0.75, "dmg": 1.25},
}
const FORMATION := [Vector3(-1.8, 0, -2.6), Vector3(1.8, 0, -2.6), Vector3(2.6, 0, 0.6), Vector3(-2.6, 0, 0.6)]

## kind -> [default voice id, keyword, subtitle]
const CALLOUTS := {
	"bratva": {
		"flank": ["vo_bratva_flank", "flank", "Go around! Flank him!"],
		"reload": ["vo_bratva_reload", "reload", "Reloading!"],
		"hit": ["vo_bratva_hit", "hit", "Blyat! I'm hit!"],
		"find_him": ["vo_bratva_find_him", "find", "Find him! He's here!"],
		"cover_me": ["vo_bratva_cover_me", "cover", "Cover me!"],
		"kitchen": ["vo_bratva_kitchen", "kitchen", "Kitchen! He went to the kitchen!"],
	},
	"crew": {
		"get_down": ["vo_crew_get_down", "down", "Boss, get down!"],
		"reload": ["vo_crew_reload", "reload", "Reloading! Cover me!"],
		"down": ["vo_crew_down", "down", "We got a man down!"],
		"kitchen": ["vo_crew_kitchen", "kitchen", "Through the kitchen, boss!"],
		"car": ["vo_crew_car", "car", "The car! Get to the car!"],
		"cover_me": ["vo_crew_get_down", "down", "Stay behind me, boss!"],
		"flank": ["vo_crew_get_down", "down", "They're coming around the side!"],
		"hit": ["vo_crew_down", "down", "I'm hit! Keep going!"],
		"find_him": ["vo_crew_get_down", "down", "Russians! Get down!"],
	},
}

static var _voice_last: float = -100.0
static var _voice_by_kind: Dictionary = {}
static var _guards: Array = []
static var _searchers: Array = []
static var max_shooters: int = DEFAULT_MAX_SHOOTERS
static var _tokens: Dictionary = {}           # Actor -> lease expiry (Env.now())

var a: ActorScript
var p: PerceptionScript
var state: String = "idle"
var state_time: float = 0.0
var _t_state_start: float = 0.0
var _think_timer: float = 0.0
var _diff: Dictionary = {}

# Target.
var target: Node3D = null
var tpos: Vector3 = Vector3.ZERO
var t_visible: bool = false
var t_time: float = -100.0
var reaction_until: float = 0.0
var _engaged: Dictionary = {}          # target id -> true (reaction already spent)
var _miss_pending: Dictionary = {}     # target id -> true until the first aimed burst is fired

# Cover / movement.
var cover: Node3D = null
var _goal_cover: Node3D = null
var _peek_pos: Vector3 = Vector3.ZERO
var _peek_side: int = 0
var _state_dur: float = 0.0
var _last_flank: float = -100.0
var _last_reposition: float = -100.0
var _push_point: Vector3 = Vector3.ZERO
var _retreated: bool = false
var _cover_decisions: int = 0
var _last_vis_time: float = -100.0
var _prev_visible: bool = false
var _vis_since: float = 0.0
var _search_phase: int = 0
var _search_until: float = 0.0

# Firing.
var _burst_left: int = 0
var _burst_miss: bool = false
var _next_shot: float = 0.0
var _next_burst: float = 0.0
var _last_hit_on_target: float = -100.0
var _last_damaged: float = -100.0
var _stagger_until: float = -100.0
var _token_cool_until: float = -100.0

# Escort (guards).
var escort_target: Node3D = null
var _escort_goal: Vector3 = Vector3.ZERO
var _has_escort_goal: bool = false
var _last_forget: float = 0.0
var _ff_shape: PhysicsShapeQueryParameters3D = null
var _ff_ex: Array[RID] = []


func setup(actor: ActorScript) -> void:
	a = actor
	p = actor.perception
	_diff = DIFFICULTY.get(Env.difficulty(), DIFFICULTY["normal"])
	_think_timer = randf() * THINK_INTERVAL
	if is_guard():
		_guards.append(a)
		state = "follow"


# ---------------------------------------------------------------- attack tokens

## Game.set_combat_caps(n) forwards here: at most n enemies shoot at the player at the same time.
static func set_combat_caps(n: int) -> void:
	max_shooters = clampi(n, 1, 8)
	Env.call_game(&"log_event", ["combat_caps", {"max_shooters": max_shooters}])


static func shooters_now() -> int:
	_purge_tokens(Env.now())
	return _tokens.size()


static func _purge_tokens(now: float) -> void:
	for k in _tokens.keys():
		if not is_instance_valid(k) or bool((k as Node).get("dead")) or float(_tokens[k]) < now:
			_tokens.erase(k)


func _target_is_player() -> bool:
	return target != null and is_instance_valid(target) and target.is_in_group("player")


func _has_token() -> bool:
	return _tokens.has(a) and float(_tokens[a]) >= Env.now()


## True when this actor may shoot at the player now (crew and non-player targets always may).
func _want_token(now: float) -> bool:
	if a.team != "bratva" or not _target_is_player():
		return true
	if _tokens.has(a):
		if float(_tokens[a]) >= now:
			return true
		_tokens.erase(a)
		_token_cool_until = now + TOKEN_COOLDOWN   # lease over: hand it on
		return false
	if now < _token_cool_until:
		return false
	_purge_tokens(now)
	if _tokens.size() >= max_shooters:
		return false
	_tokens[a] = now + randf_range(TOKEN_LEASE.x, TOKEN_LEASE.y)
	# Newly exposed shooter: his first burst misses.
	if target != null:
		_miss_pending[target.get_instance_id()] = true
	return true


func is_guard() -> bool:
	return a.team == "crew" and a.role == "guard"


func is_in_cover() -> bool:
	if cover == null or not is_instance_valid(cover):
		return false
	if state != "in_cover" and state != "peek_shoot" and state != "suppress":
		return false
	var d: Vector3 = cover.global_position - a.global_position
	d.y = 0.0
	return d.length() < 1.4


func set_escort_target(n: Node3D) -> void:
	escort_target = n


func escort_to(pos: Vector3) -> void:
	_escort_goal = pos
	_has_escort_goal = true


# ---------------------------------------------------------------- main loop

func update(delta: float, now: float) -> void:
	if a.dead:
		return
	state_time = now - _t_state_start
	_think_timer -= delta
	if _think_timer <= 0.0:
		_think_timer = THINK_INTERVAL + randf() * 0.05
		_think(now)
	_execute(delta, now)
	a.state = state


func _enter(s: String, now: float) -> void:
	if s == state:
		return
	if state == "flank" and s != "flank":
		Cover.release_flank(a.team, a)
	if state == "search" and s != "search":
		_searchers.erase(a)
	state = s
	_t_state_start = now
	state_time = 0.0
	_burst_left = 0
	match s:
		"in_cover":
			var susp: bool = p.suppression > 0.5
			var w: Vector2 = COVER_WAIT_SUPPRESSED if susp else COVER_WAIT
			_state_dur = randf_range(w.x, w.y) * (1.8 if _retreated else 1.0)
			a.set_lean(0.0)
		"peek_shoot":
			_state_dur = randf_range(PEEK_TIME.x, PEEK_TIME.y)
			_setup_peek()
		"suppress":
			_state_dur = randf_range(SUPPRESS_TIME.x, SUPPRESS_TIME.y)
			_setup_peek()
			a.ai_stats["suppress_bursts"] = int(a.ai_stats["suppress_bursts"]) + 1
		"push":
			cover = null
			_state_dur = PUSH_TIME
			a.ai_stats["pushes"] = int(a.ai_stats["pushes"]) + 1
		"flank":
			cover = null
			_state_dur = FLANK_TIMEOUT
		_:
			_state_dur = 0.0


func _think(now: float) -> void:
	if now - _last_forget > 1.0:
		_last_forget = now
		p.forget_dead()
		for i in range(_guards.size() - 1, -1, -1):
			var g: Variant = _guards[i]
			if not is_instance_valid(g) or bool(g.get("dead")):
				_guards.remove_at(i)
	_update_target(now)
	var has_t: bool = target != null and now - t_time < LOSE_TARGET
	# Retreat once when badly hurt.
	if has_t and not _retreated and a.health < RETREAT_HEALTH and not is_guard():
		_retreated = true
		a.ai_stats["retreats"] = int(a.ai_stats["retreats"]) + 1
		var c: Node3D = _pick_cover({"retreat": true, "max_dist": 30.0, "exclude": cover})
		if c != null:
			_go_cover(c, now)
			_enter("retreat", now)
			return
	match state:
		"idle", "follow", "alert":
			if has_t:
				_engage(now)
			elif p.alerted and now - p.alert_time < 6.0 and not is_guard():
				_enter("alert", now)
			elif is_guard():
				_enter("follow", now)
			else:
				_enter("idle", now)
		"move_to_cover", "retreat", "reposition":
			if _goal_cover == null or not is_instance_valid(_goal_cover):
				_engage(now)
			elif a.stuck:
				var c: Node3D = _pick_cover({"exclude": _goal_cover})
				if c != null:
					_go_cover(c, now)
				else:
					cover = null
					_enter("peek_shoot", now)
		"in_cover":
			if not has_t:
				_enter("follow" if is_guard() else _calm_state(), now)
				return
			if _flanked(now):
				return
			if is_guard() and _escort_far():
				_engage(now)
				return
			if state_time >= _state_dur and not a.is_reloading():
				_choose_cover_action(now)
		"peek_shoot", "suppress":
			if not has_t or (is_guard() and _escort_far_from_self()):
				_enter("follow" if is_guard() else _calm_state(), now)
				return
			if _flanked(now):
				return
			if state_time >= _state_dur or (p.suppression > 0.85 and state_time > 0.6 and cover != null):
				_back_to_cover(now)
			elif state == "peek_shoot" and cover != null and state_time > 0.8 and not _want_token(now):
				_back_to_cover(now)   # no attack token: wait behind cover
			elif state == "suppress" and t_visible:
				_enter("peek_shoot", now)
		"flank":
			if state_time > _state_dur or a.stuck:
				_back_to_cover(now)
		"search":
			if t_visible or (has_t and now - t_time < 1.0 and _search_phase == 2):
				_engage(now)
			elif _search_phase == 0 and (a.arrived(2.5) or a.stuck or state_time > 15.0):
				_search_phase = 1
				_search_until = now + SEARCH_CHECK
				a.stop_moving()
			elif _search_phase == 1 and now > _search_until:
				_enter("hold", now)
		"hold":
			if t_visible or (has_t and now - t_time < 1.0):
				_engage(now)
			elif p.memory.is_empty():
				_enter("idle", now)
		"push":
			if state_time > _state_dur or a.arrived(1.0) or not has_t:
				var c: Node3D = _pick_cover({"pref_min": 4.0, "pref_max": 12.0, "max_dist": 10.0})
				if c != null:
					_go_cover(c, now)
				else:
					_enter("peek_shoot", now)


func _update_target(now: float) -> void:
	var m: Dictionary = p.best_target(now, LOSE_TARGET)
	if m.is_empty():
		target = null
		t_visible = false
		return
	var n: Node3D = m["node"]
	target = n
	tpos = m["pos"]
	t_visible = bool(m["visible"])
	t_time = float(m["time"])
	var id: int = n.get_instance_id()
	# New exposure after hiding: short re-acquire and the first burst lands near him, so a quick peek is not
	# punished; staying out is.
	if t_visible and not _prev_visible and _engaged.has(id) and now - _last_vis_time > REEXPOSE_HIDDEN:
		_miss_pending[id] = true
		reaction_until = maxf(reaction_until, now + randf_range(REEXPOSE_REACTION.x, REEXPOSE_REACTION.y) * float(_diff["react"]))
	if t_visible and not _prev_visible:
		_vis_since = now
	_prev_visible = t_visible
	# Only time spent looking for him counts as "he was hidden": our own cover breaking LOS does not.
	if t_visible or not (state in ["peek_shoot", "suppress", "search", "hold", "push"]):
		_last_vis_time = now
	if not _engaged.has(id):
		_engaged[id] = true
		_miss_pending[id] = FIRST_BURST_MISSES
		reaction_until = maxf(reaction_until, now + randf_range(REACTION.x, REACTION.y) * float(_diff["react"]))
		if a.team == "bratva":
			callout("find_him" if not t_visible else "cover_me", false)
		else:
			callout("get_down", false)


func _engage(now: float) -> void:
	var c: Node3D = _pick_cover({})
	if c != null:
		_go_cover(c, now)
		return
	cover = null
	# No cover and no sight of him for 3 s: go and look (search walks to the last known spot). Without this a man in
	# a room without cover markers "peek-shot" a wall forever and the wave never ended (feel agent, wave C).
	if not t_visible and target != null and now - t_time > 3.0 and not is_guard() and a.role != "holder" \
			and a.role != "driver" and _searchers.filter(func(x: Variant) -> bool: return is_instance_valid(x)).size() < MAX_SEARCHERS:
		_start_search(now)
		return
	if state == "peek_shoot":
		# Re-arm the timer instead of re-running Cover.find every think (review H1).
		_t_state_start = now
		state_time = 0.0
		_state_dur = randf_range(PEEK_TIME.x, PEEK_TIME.y)
		_setup_peek()
	else:
		_enter("peek_shoot", now)


func _escort_far_from_self() -> bool:
	var e: Node3D = _escort()
	return e != null and e.global_position.distance_to(a.global_position) > GUARD_COVER_RADIUS + 3.0


func _go_cover(c: Node3D, now: float) -> void:
	_goal_cover = c
	Cover.reserve(c, a)
	var covers: Dictionary = a.ai_stats["covers_used"]
	covers[c.get_instance_id()] = true
	a.move_to(c.global_position, true)
	a.set_crouch(false)
	a.set_lean(0.0)
	if state != "retreat" and state != "reposition" and state != "flank":
		_enter("move_to_cover", now)


func _back_to_cover(now: float) -> void:
	if cover != null and is_instance_valid(cover) and Cover.protection(cover, tpos) > 0.2 and Cover.is_free(cover, a):
		Cover.reserve(cover, a)
		a.move_to(cover.global_position, false)
		_enter("in_cover", now)
	else:
		_engage(now)


func _pick_cover(extra: Dictionary) -> Node3D:
	var threat: Vector3 = tpos
	if target == null and p.alerted:
		threat = p.alert_pos
	var opts: Dictionary = extra
	if is_guard():
		var esc: Node3D = _escort()
		if esc != null:
			opts["anchor"] = esc.global_position
			opts["anchor_radius"] = GUARD_COVER_RADIUS
	return Cover.find(a, threat, threat + Vector3.UP * 1.5, opts)


func _escort() -> Node3D:
	if escort_target != null and is_instance_valid(escort_target):
		return escort_target
	return Env.player()


func _escort_far() -> bool:
	var e: Node3D = _escort()
	return e != null and cover != null and e.global_position.distance_to(cover.global_position) > GUARD_COVER_RADIUS + 3.0


func _flanked(now: float) -> bool:
	if cover == null or now - _last_reposition < REPOSITION_COOLDOWN:
		return false
	var prot: float = Cover.protection(cover, tpos)
	var pinned: bool = p.suppression > 0.9 and now - _last_damaged < 2.0
	if prot < 0.3 or pinned or (t_visible and prot < 0.6 and now - _last_damaged < 1.5):
		return _reposition(now)
	return false


## Leave this cover for another one (flanked, pinned, or the cover is being shot through).
func _reposition(now: float) -> bool:
	if now - _last_reposition < REPOSITION_COOLDOWN or (is_guard() and _escort_far_from_self()):
		return false
	_last_reposition = now
	a.ai_stats["repositions"] = int(a.ai_stats["repositions"]) + 1
	var c: Node3D = _pick_cover({"exclude": cover})
	if c == null:
		return false
	_enter("reposition", now)
	_go_cover(c, now)
	return true


func _choose_cover_action(now: float) -> void:
	_cover_decisions += 1
	var age: float = now - t_time
	var dist: float = a.global_position.distance_to(tpos)
	var role: String = a.role
	var can_move: bool = not is_guard() and role != "holder" and role != "driver" and not _retreated
	# Push: target reloading or just hit, close enough.
	if can_move and a.health > 50.0 and dist < PUSH_RANGE and age < 3.0:
		var reloading: bool = _target_reloading()
		if (reloading or now - _last_hit_on_target < 2.0) and randf() < PUSH_CHANCE:
			var dir: Vector3 = (tpos - a.global_position)
			dir.y = 0.0
			_push_point = a.global_position + dir.normalized() * maxf(0.0, dir.length() - 5.0)
			a.move_to(_push_point, true)
			a.set_crouch(false)
			_enter("push", now)
			callout("cover_me", false)
			return
	# Flank: someone else should keep him busy; max two at once per team.
	if can_move and _cover_decisions >= 2 and now - _last_flank > FLANK_COOLDOWN:
		var chance: float = FLANK_CHANCE * (2.5 if role == "flanker" else 1.0)
		if randf() < chance and Cover.flank_slot_free(a.team, a, MAX_FLANKERS, now):
			var c: Node3D = Cover.find(a, tpos, tpos + Vector3.UP * 1.5, {"min_flank_angle": FLANK_MIN_ANGLE,
				"flank_from": a.global_position, "pref_min": 5.0, "pref_max": 20.0, "max_dist": 30.0, "exclude": cover})
			if c != null:
				Cover.claim_flank(a.team, a, now + FLANK_TIMEOUT)
				_last_flank = now
				a.ai_stats["flanks"] = int(a.ai_stats["flanks"]) + 1
				Env.call_game(&"log_event", ["ai_flank", {"actor": a.display_name}])
				_enter("flank", now)
				_go_cover(c, now)
				callout("flank", false)
				return
	if t_visible or age < 2.0:
		_enter("peek_shoot", now)
	elif age < SUPPRESS_MEMORY:
		_enter("suppress" if randf() < 0.65 else "peek_shoot", now)
	elif can_move and age > SEARCH_AFTER and _searchers.size() < MAX_SEARCHERS:
		_start_search(now)
	elif can_move:
		# Lost him: advance to cover closer to where he was.
		var c2: Node3D = _pick_cover({"pref_min": 4.0, "pref_max": 10.0, "exclude": cover})
		if c2 != null and c2.global_position.distance_to(tpos) < dist - 2.0:
			_go_cover(c2, now)
		else:
			_enter("peek_shoot", now)
	else:
		_enter("in_cover", now)
		_t_state_start = now


## Not in contact any more: hold and watch the last known position while hostiles are remembered.
func _calm_state() -> String:
	return "idle" if p.memory.is_empty() else "hold"


## Approach the last known position, look around there, then hold.
func _start_search(now: float) -> void:
	_searchers.append(a)
	Cover.release_all(a)
	cover = null
	_search_phase = 0
	a.move_to(tpos, true)
	a.ai_stats["searches"] = int(a.ai_stats.get("searches", 0)) + 1
	Env.call_game(&"log_event", ["ai_search", {"actor": a.display_name}])
	_enter("search", now)
	callout("find_him", false)


func _setup_peek() -> void:
	if cover == null or not is_instance_valid(cover):
		_peek_pos = a.global_position
		_peek_side = 0
		return
	_peek_side = Cover.peek_side(cover)
	if Cover.height(cover) == "high":
		if _peek_side == 0:
			# Pick the side that opens toward the target.
			var right: Vector3 = cover.global_basis.x
			var to: Vector3 = tpos - cover.global_position
			_peek_side = 1 if right.dot(to) >= 0.0 else -1
		_peek_pos = cover.global_position + cover.global_basis.x * float(_peek_side) * 0.75
	else:
		_peek_pos = cover.global_position


# ---------------------------------------------------------------- execution (every frame)

func _execute(delta: float, now: float) -> void:
	var aim: Vector3 = tpos + Vector3.UP * 1.2
	match state:
		"idle":
			a.stop_moving()
			a.set_crouch(false)
			a.clear_face()
		"follow":
			_exec_follow(now)
		"alert":
			a.stop_moving()
			a.face(p.alert_pos)
		"move_to_cover", "retreat", "reposition", "flank":
			if _goal_cover != null and is_instance_valid(_goal_cover):
				a.move_to(_goal_cover.global_position, true)
				if a.arrived(0.5):
					cover = _goal_cover
					a.stop_moving()
					_enter("in_cover", now)
					return
			a.set_crouch(false)
			if t_visible and target != null and state != "flank":
				a.face(aim)
				if a.global_position.distance_to(tpos) < 22.0:
					_fire(now, true, RUN_AND_GUN_MULT)
			else:
				a.clear_face()
		"in_cover":
			if cover != null and is_instance_valid(cover):
				if not a.arrived(0.5):
					a.move_to(cover.global_position, false)
				a.set_crouch(Cover.height(cover) == "low")
			a.set_lean(0.0)
			a.face(aim)
			if a.mag < int(a.w_mag * 0.35) and not a.is_reloading():
				a.start_reload()
				callout("reload", false)
		"peek_shoot":
			a.set_crouch(cover == null and p.suppression > 0.5)
			if cover != null:
				if _peek_pos.distance_to(a.global_position) > 0.3:
					a.move_to(_peek_pos, false)
				else:
					a.stop_moving()
				a.set_lean(float(_peek_side) if Cover.height(cover) == "high" else 0.0)
			else:
				a.stop_moving()
			a.face(aim)
			_fire(now, t_visible, 1.0)
		"suppress":
			a.set_crouch(false)
			if cover != null and _peek_pos.distance_to(a.global_position) > 0.3:
				a.move_to(_peek_pos, false)
			else:
				a.stop_moving()
			if cover != null:
				a.set_lean(float(_peek_side) if Cover.height(cover) == "high" else 0.0)
			a.face(aim)
			_fire(now, false, 1.0)
		"search":
			if _search_phase == 0:
				a.move_to(tpos, a.global_position.distance_to(tpos) > 10.0)
				a.set_crouch(false)
				a.clear_face()
			else:
				a.stop_moving()
				var ang: float = now * 1.4
				a.face(a.global_position + Vector3(sin(ang), 0.0, cos(ang)) * 5.0 + Vector3.UP * 1.5)
			if t_visible:
				a.face(aim)
				_fire(now, true, 0.8)
		"hold":
			a.stop_moving()
			a.set_crouch(true)
			a.face(aim)
			if t_visible:
				_fire(now, true, 1.0)
		"push":
			a.move_to(_push_point, true)
			a.set_crouch(false)
			a.face(aim)
			if t_visible:
				_fire(now, true, 0.75)


func _exec_follow(now: float) -> void:
	a.set_crouch(false)
	a.set_lean(0.0)
	var esc: Node3D = _escort()
	if esc == null:
		a.stop_moving()
		return
	var idx: int = maxi(0, _guards.find(a))
	var slot: Vector3 = FORMATION[idx % FORMATION.size()]
	var anchor: Vector3 = esc.global_position
	var yaw_basis: Basis = Basis(Vector3.UP, esc.global_rotation.y)
	if _has_escort_goal:
		var to_goal: Vector3 = _escort_goal - esc.global_position
		to_goal.y = 0.0
		if to_goal.length() < 6.0:
			_has_escort_goal = false
		else:
			# Lead toward the goal: stand ahead of the boss along the route, up to the goal itself.
			var lead: float = minf(to_goal.length(), 6.0)
			anchor = esc.global_position + to_goal.normalized() * lead
			yaw_basis = Basis(Vector3.UP, atan2(-to_goal.x, -to_goal.z))
	var want: Vector3 = anchor + yaw_basis * slot
	var map: RID = a.get_world_3d().navigation_map
	if NavigationServer3D.map_get_iteration_id(map) == 0:
		return   # nav map not synced yet (first physics frames after a build / section load): no query this tick
	var snapped: Vector3 = NavigationServer3D.map_get_closest_point(map, want)
	if snapped != Vector3.ZERO and Vector2(snapped.x - want.x, snapped.z - want.z).length() > 0.6:
		# Slot is inside a counter or wall: fall in behind the boss instead (review M2).
		want = NavigationServer3D.map_get_closest_point(map, anchor - (yaw_basis * Vector3.FORWARD) * 2.0)
	elif snapped != Vector3.ZERO:
		want = snapped
	var d: float = Vector2(want.x - a.global_position.x, want.z - a.global_position.z).length()
	if d > 1.2:
		a.move_to(want, d > 4.0)
		a.clear_face()
	else:
		a.stop_moving()
		a.face(a.global_position + (yaw_basis * Vector3.FORWARD) * 5.0 + Vector3.UP * 1.5)


# ---------------------------------------------------------------- firing

func _fire(now: float, aimed: bool, acc_mult: float) -> void:
	if now < reaction_until or a.is_reloading() or now < _stagger_until:
		return
	var tokened: bool = _want_token(now)
	if a.mag <= 0:
		a.start_reload()
		callout("reload", false)
		return
	if not aimed and now - t_time > SUPPRESS_MEMORY:
		return
	var aim: Vector3 = tpos + Vector3.UP * 1.2
	if a.yaw_error(aim) > 0.3:
		return
	if _burst_left <= 0:
		if now < _next_burst:
			return
		if a.weapon_id == "tommy" or a.weapon_id == "ak":
			_burst_left = randi_range(BURST_AUTO.x, BURST_AUTO.y)
		elif a.weapon_id == "m1911":
			_burst_left = randi_range(BURST_PISTOL.x, BURST_PISTOL.y)
		else:
			_burst_left = 1
		_burst_miss = false
		if not tokened:
			# No token: a short harmless burst near him (keeps the pressure audible), then a long wait.
			if randf() < 0.45:
				_burst_left = mini(_burst_left, 3)
				_burst_miss = true
			else:
				_burst_left = 0
				_next_burst = now + randf_range(0.8, 1.6)
				return
		elif aimed and target != null:
			var id: int = target.get_instance_id()
			if bool(_miss_pending.get(id, false)):
				_burst_miss = true
				_miss_pending[id] = false
	if now < _next_shot:
		return
	var interval: float = 60.0 / maxf(a.w_rpm, 1.0)
	if a.weapon_id == "m1911":
		interval = randf_range(PISTOL_INTERVAL.x, PISTOL_INTERVAL.y)
	_next_shot = now + interval
	_burst_left -= 1
	if _burst_left <= 0:
		_next_burst = now + randf_range(BURST_PAUSE.x, BURST_PAUSE.y)
	var point: Vector3
	var spread: float = 0.35
	if _burst_miss and target != null and is_instance_valid(target):
		point = _near_miss(_target_point(target))
	elif aimed and target != null and is_instance_valid(target):
		var chest: Vector3 = _target_point(target)
		var dist: float = a.global_position.distance_to(target.global_position)
		var p_hit: float = hit_chance(dist) * acc_mult
		if _burst_miss or randf() > p_hit:
			point = _near_miss(chest)
		else:
			point = chest
	elif not tokened:
		return
	else:
		# Suppressive fire at the last known position: they know wood and drywall stop nothing.
		point = tpos + Vector3(randf_range(-1.0, 1.0), randf_range(0.5, 1.6), randf_range(-1.0, 1.0))
		spread = 2.0
		a.ai_stats["wallbang_shots"] = int(a.ai_stats["wallbang_shots"]) + 1
	var dmg_scale: float = DAMAGE_SCALE * float(_diff["dmg"])
	if _target_is_player():
		dmg_scale = PLAYER_DAMAGE_SCALE * float(_diff["dmg"])
	if a.team == "crew":
		dmg_scale = ALLY_DAMAGE   # guards help, the player still does most of the killing
	if _friend_in_line(point):
		_next_shot = now + 0.25
		_burst_left += 1
		return
	var hits: Array = a.fire_at(point, spread, dmg_scale)
	for h in hits:
		var c: Node = h.get("collider") as Node
		if c != null and target != null and (c == target or target.is_ancestor_of(c)):
			_last_hit_on_target = now


## True when a teammate stands within ~0.45 m of the line the round will actually fly (review H4).
func _friend_in_line(to: Vector3) -> bool:
	if _ff_shape == null:
		_ff_shape = PhysicsShapeQueryParameters3D.new()
		var sp := SphereShape3D.new()
		sp.radius = 0.45
		_ff_shape.shape = sp
		_ff_shape.collision_mask = Env.L_ACTORS | Env.L_PLAYER
		_ff_ex = [a.get_rid()]
		_ff_shape.exclude = _ff_ex
	var space: PhysicsDirectSpaceState3D = a.get_world_3d().direct_space_state
	var from: Vector3 = a.muzzle_position()
	_ff_shape.transform = Transform3D(Basis.IDENTITY, from)
	_ff_shape.motion = to - from
	var frac: PackedFloat32Array = space.cast_motion(_ff_shape)
	if frac.size() < 2 or frac[1] >= 1.0:
		return false
	_ff_shape.transform = Transform3D(Basis.IDENTITY, from + (to - from) * frac[1])
	_ff_shape.motion = Vector3.ZERO
	for h in space.intersect_shape(_ff_shape, 4):
		var c: Node = h["collider"] as Node
		if c != null and c != target and c.is_in_group(a.team):
			return true
	return false


func _target_reloading() -> bool:
	if target == null or not is_instance_valid(target):
		return false
	var v: Variant = target.get("is_reloading")
	if v is bool:
		return v
	var w: Variant = target.get("weapon")
	if w is Object and is_instance_valid(w):
		var r: Variant = (w as Object).get("reloading")
		return r is bool and r
	return false


func _target_point(t: Node3D) -> Vector3:
	var crouch_v: Variant = t.get("is_crouching")
	var crouched: bool = crouch_v is bool and crouch_v
	if t.has_method("get_eye_position") and randf() < 0.15:
		return t.call("get_eye_position") - Vector3.UP * 0.05
	var lean_v: Variant = t.get("lean")
	var lean: float = float(lean_v) if lean_v != null else 0.0
	var pt: Vector3 = t.global_position + Vector3.UP * (0.75 if crouched else 1.25)
	if absf(lean) > 0.2:
		# Leaning out: the head and shoulder are what shows.
		pt = (t.call("get_eye_position") if t.has_method("get_eye_position") else pt) - Vector3.UP * 0.15
	return pt


## Close miss: passes 0.4-1.1 m beside or over the target so tracers and impacts are felt.
func _near_miss(chest: Vector3) -> Vector3:
	var to: Vector3 = (chest - a.get_eye_position()).normalized()
	var side: Vector3 = to.cross(Vector3.UP).normalized()
	var s: float = randf_range(0.45, 1.1) * (1.0 if randf() < 0.5 else -1.0)
	return chest + side * s + Vector3.UP * randf_range(-0.2, 0.7)


func hit_chance(dist: float) -> float:
	var base: float = float(BASE_HIT.get(a.weapon_id, 0.3))
	var fall: float = 1.0
	if dist > FALLOFF_NEAR:
		fall = clampf(1.0 - (dist - FALLOFF_NEAR) / (FALLOFF_FAR - FALLOFF_NEAR) * 0.75, 0.25, 1.0)
	var pch: float = base * fall
	if target != null:
		var v: Variant = target.get("velocity")
		if v is Vector3 and Vector2((v as Vector3).x, (v as Vector3).z).length() > 1.2:
			pch *= MOVING_MULT
		var cv: Variant = target.get("is_crouching")
		var lv: Variant = target.get("lean")
		if (cv is bool and cv) or (lv != null and absf(float(lv)) > 0.2):
			pch *= LOW_PROFILE_MULT
		# Aim settles while he stays in view: a quick peek is hard to hit, staying out gets punished.
		var seen_for: float = Env.now() - _vis_since
		pch *= clampf(AIM_SETTLE_MIN + (1.0 - AIM_SETTLE_MIN) * seen_for / AIM_SETTLE_TIME, AIM_SETTLE_MIN, 1.0)
		if seen_for > EXPOSED_AFTER:
			pch *= EXPOSED_MULT
	if p.suppression > 0.5:
		pch *= SUPPRESSED_MULT
	if a.team == "crew":
		pch *= ALLY_ACCURACY
	elif _target_is_player():
		pch *= PLAYER_ACC_MULT
	return clampf(pch * float(_diff["acc"]), 0.0, 0.95)


# ---------------------------------------------------------------- events

func on_damaged(info: DamageInfo, now: float) -> void:
	_last_damaged = now
	_stagger_until = now + STAGGER_TIME
	_burst_left = 0
	reaction_until = minf(reaction_until, now + 0.3)
	if randf() < 0.5:
		callout("hit", false)
	var att: Node3D = info.attacker as Node3D
	if att != null and cover != null and (state == "in_cover" or state == "peek_shoot" or state == "suppress"):
		# Hit from the side, or through the cover itself (wallbang): this cover is no good.
		if info.penetrated or Cover.protection(cover, att.global_position) < 0.35:
			_reposition(now)


func on_death() -> void:
	_tokens.erase(a)
	state = "dead"
	a.state = "dead"
	Cover.release_all(a)
	Cover.release_flank(a.team, a)
	_guards.erase(a)
	_searchers.erase(a)
	if a.team == "crew":
		for g in _guards:
			if is_instance_valid(g) and not bool(g.get("dead")):
				(g as ActorScript).brain.call("callout", "down", true)
				break


## Shouts a callout with a global cooldown (force skips the per-kind cooldown, not the global one).
func callout(kind: String, force: bool) -> void:
	var now: float = Env.now()
	if now - _voice_last < VOICE_GLOBAL_COOLDOWN:
		return
	var key: String = a.team + ":" + kind
	if not force and now - float(_voice_by_kind.get(key, -100.0)) < VOICE_SAME_COOLDOWN:
		return
	var table: Dictionary = CALLOUTS.get(a.team, {})
	if not table.has(kind):
		return
	var e: Array = table[kind]
	_voice_last = now
	_voice_by_kind[key] = now
	var id: String = Env.voice_id(str(e[0]), PackedStringArray([a.team, str(e[1])]))
	Env.call_game(&"play_voice", [id, a.get_eye_position()])
	Env.emit(&"subtitle", [a.display_name, Env.voice_text(id, str(e[2])), 2.5])
	Env.call_game(&"log_event", ["callout", {"actor": a.display_name, "id": id}])


static func reset_static() -> void:
	_voice_last = -100.0
	_voice_by_kind.clear()
	_guards.clear()
	_searchers.clear()
	_tokens.clear()
	max_shooters = DEFAULT_MAX_SHOOTERS
