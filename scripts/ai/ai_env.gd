extends RefCounted
## Static glue between the AI and the rest of the game. Everything here degrades gracefully when the
## core agent's pieces (Game signals, Ballistics, Assets, Pickup) are not there yet.

const BALLISTICS_PATH := "res://scripts/combat/ballistics.gd"
const BALLISTICS_SHIM_PATH := "res://scripts/ai/_shims/ballistics_shim.gd"
const ASSETS_PATH := "res://scripts/core/assets.gd"
const PICKUP_PATH := "res://scripts/combat/pickup.gd"
const PICKUP_PATH_ALT := "res://scripts/player/pickup.gd"
const MANIFEST_PATH := "res://assets/manifest.json"

## Layers as bit values.
const L_WORLD := 1
const L_PLAYER := 2
const L_ACTORS := 4
const L_BLOCKERS := 64
const MASK_BULLET := L_WORLD | L_PLAYER | L_ACTORS | L_BLOCKERS
const MASK_SIGHT := L_WORLD | L_PLAYER | L_ACTORS

static var _ballistics: Script = null
static var _ballistics_checked: bool = false
static var _assets: Script = null
static var _assets_checked: bool = false
static var _pickup: Script = null
static var _pickup_checked: bool = false
static var _manifest: Dictionary = {}
static var _manifest_loaded: bool = false
static var using_shim: bool = false


static func game() -> Node:
	var ml: MainLoop = Engine.get_main_loop()
	if ml is SceneTree:
		return (ml as SceneTree).root.get_node_or_null("Game")
	return null


static func emit(sig: StringName, args: Array) -> void:
	var g: Node = game()
	if g == null or not g.has_signal(sig):
		return
	match args.size():
		0: g.emit_signal(sig)
		1: g.emit_signal(sig, args[0])
		2: g.emit_signal(sig, args[0], args[1])
		3: g.emit_signal(sig, args[0], args[1], args[2])
		_: g.emit_signal(sig, args[0], args[1], args[2], args[3])


static func call_game(method: StringName, args: Array) -> void:
	var g: Node = game()
	if g != null and g.has_method(method):
		g.callv(method, args)


static func connect_game(sig: StringName, c: Callable) -> void:
	var g: Node = game()
	if g != null and g.has_signal(sig) and not g.is_connected(sig, c):
		g.connect(sig, c)


static func disconnect_game(sig: StringName, c: Callable) -> void:
	var g: Node = game()
	if g != null and g.has_signal(sig) and g.is_connected(sig, c):
		g.disconnect(sig, c)


## Adds the contract signals to a stub Game at runtime (test runs only). Never edits the file.
static func ensure_game_signals() -> void:
	var g: Node = game()
	if g == null:
		return
	var sigs: Array = [
		["shot_fired", ["shooter", "pos", "loud"]], ["bullet_impact", ["pos", "surface", "shooter"]],
		["actor_died", ["actor", "team"]], ["player_damaged", ["amount", "from_pos"]],
		["subtitle", ["speaker", "text", "duration"]], ["objective_changed", ["text"]],
	]
	for s in sigs:
		if not g.has_signal(s[0]):
			var arr: Array = []
			for a in s[1]:
				arr.append({"name": a, "type": TYPE_NIL})
			g.add_user_signal(s[0], arr)


static func game_get(prop: StringName, def: Variant = null) -> Variant:
	var g: Node = game()
	if g == null:
		return def
	var v: Variant = g.get(prop)
	return def if v == null else v


static func difficulty() -> String:
	var s: Variant = game_get(&"settings", null)
	if s is Dictionary:
		return str((s as Dictionary).get("difficulty", "normal"))
	return "normal"


static func player() -> Node3D:
	var p: Variant = game_get(&"player", null)
	if p is Node3D and is_instance_valid(p):
		return p
	var ml: SceneTree = Engine.get_main_loop() as SceneTree
	if ml != null:
		var n: Node = ml.get_first_node_in_group("player")
		if n is Node3D:
			return n
	return null


## Simulated game time (physics steps), so --fixed-fps test runs and pauses stay consistent.
static func now() -> float:
	return float(Engine.get_physics_frames()) / float(Engine.physics_ticks_per_second)


# ---------------------------------------------------------------- ballistics

static func ballistics() -> Script:
	if not _ballistics_checked:
		_ballistics_checked = true
		if ResourceLoader.exists(BALLISTICS_PATH):
			var s: Script = load(BALLISTICS_PATH)
			if s != null and s.can_instantiate():
				_ballistics = s
		if _ballistics == null:
			_ballistics = load(BALLISTICS_SHIM_PATH)
			using_shim = true
	return _ballistics


static func fire(world: World3D, from: Vector3, dir: Vector3, damage: float, penetration: float,
		range_m: float, attacker: Node, exclude: Array[RID]) -> Array:
	var b: Script = ballistics()
	if b == null:
		return []
	var r: Variant = b.call(&"fire", world, from, dir, damage, penetration, range_m, attacker, exclude)
	return r if r is Array else []


# ---------------------------------------------------------------- assets

static func assets() -> Script:
	if not _assets_checked:
		_assets_checked = true
		if ResourceLoader.exists(ASSETS_PATH):
			var s: Script = load(ASSETS_PATH)
			if s != null and s.can_instantiate():
				_assets = s
	return _assets


static func manifest() -> Dictionary:
	if not _manifest_loaded:
		_manifest_loaded = true
		if FileAccess.file_exists(MANIFEST_PATH):
			var v: Variant = JSON.parse_string(FileAccess.get_file_as_string(MANIFEST_PATH))
			if v is Dictionary:
				_manifest = v
	return _manifest


static func manifest_section(name: String) -> Dictionary:
	var v: Variant = manifest().get(name, {})
	return v if v is Dictionary else {}


## Real model for an id, or null when the manifest has none (callers build their own fallback).
static func real_model(id: String) -> Node3D:
	var a: Script = assets()
	if a == null or not manifest_section("models").has(id):
		return null
	if script_has(a, "has_model") and not bool(a.call(&"has_model", id)):
		return null
	var n: Variant = a.call(&"model", id)
	return n if n is Node3D else null


static func material(id: String) -> Material:
	var a: Script = assets()
	if a == null or not manifest_section("materials").has(id):
		return null
	var m: Variant = a.call(&"material", id)
	return m if m is Material else null


## Voice id for a callout keyword list, matched against manifest "voice" ids; falls back to the default id.
static func voice_id(default_id: String, keywords: PackedStringArray) -> String:
	var v: Dictionary = manifest_section("voice")
	if v.is_empty() or v.has(default_id):
		return default_id
	for id in v.keys():
		var sid: String = str(id)
		var ok: bool = true
		for k in keywords:
			if not sid.contains(k):
				ok = false
				break
		if ok:
			return sid
	return default_id


static func voice_text(id: String, fallback: String) -> String:
	var v: Variant = manifest_section("voice").get(id, null)
	if v is Dictionary and (v as Dictionary).has("text"):
		return str((v as Dictionary)["text"])
	return fallback


static func script_has(s: Script, method: String) -> bool:
	if s == null:
		return false
	for m in s.get_script_method_list():
		if str(m.get("name", "")) == method:
			return true
	return false


# ---------------------------------------------------------------- pickups

static func drop_pickup(parent: Node, pos: Vector3, kind: String, amount: int) -> void:
	if not _pickup_checked:
		_pickup_checked = true
		for p in [PICKUP_PATH, PICKUP_PATH_ALT]:
			if ResourceLoader.exists(p):
				var s: Script = load(p)
				if s != null and s.can_instantiate():
					_pickup = s
					break
	if _pickup == null or parent == null:
		return
	if not script_has(_pickup, "drop"):
		return
	for m in _pickup.get_script_method_list():
		if str(m.get("name", "")) == "drop":
			# Accept drop(parent, pos, kind, amount) or drop(pos, kind, amount).
			var argc: int = (m.get("args", []) as Array).size()
			if argc >= 4:
				_pickup.call(&"drop", parent, pos, kind, amount)
			elif argc == 3:
				_pickup.call(&"drop", pos, kind, amount)
			return
