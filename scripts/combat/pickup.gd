class_name Pickup
extends Area3D
## Auto-collected on touch by the player. Group "pickup", meta kind ("ammo_primary"|"ammo_secondary"|"health") + amount.

var kind: String = "ammo_primary"
var amount: int = 25
var _vis: Node3D = null
var _t: float = 0.0
var _base_y: float = 0.0
var _taken: bool = false
var _scan_until: float = 0.0   # overlap scan runs only briefly after spawn and while a player stands on it
var _player_on: bool = false


static func drop(parent: Node, pos: Vector3, kind_: String, amount_: int) -> Pickup:
	var p := Pickup.new()
	p.kind = kind_
	p.amount = amount_
	parent.add_child(p)
	p.global_position = pos
	return p


func _ready() -> void:
	add_to_group("pickup")
	if has_meta("kind"):
		kind = str(get_meta("kind"))
	if has_meta("amount"):
		amount = int(get_meta("amount"))
	set_meta("kind", kind)
	set_meta("amount", amount)
	collision_layer = 16   # layer 5 pickups
	collision_mask = 2     # player
	monitorable = true
	var cs := CollisionShape3D.new()
	var sph := SphereShape3D.new()
	sph.radius = 0.7
	cs.shape = sph
	cs.position.y = 0.4
	add_child(cs)
	_vis = _build_visual()
	add_child(_vis)
	_scan_until = _t + 0.2
	body_exited.connect(_on_body_exited)
	_base_y = 0.35
	_t = randf() * TAU
	body_entered.connect(_on_body_entered)


func _build_visual() -> Node3D:
	var root := Node3D.new()
	var glow := Color(1.0, 0.8, 0.35) if kind != "health" else Color(1.0, 0.25, 0.2)
	if kind == "health":
		root.add_child(_box(Vector3(0.32, 0.2, 0.22), Vector3.ZERO, Color(0.85, 0.83, 0.78), 0.0))
		root.add_child(_box(Vector3(0.18, 0.05, 0.005), Vector3(0, 0, 0.112), Color(0.8, 0.05, 0.05), 1.5))
		root.add_child(_box(Vector3(0.05, 0.16, 0.005), Vector3(0, 0, 0.112), Color(0.8, 0.05, 0.05), 1.5))
	else:
		var primary: bool = kind == "ammo_primary"
		var sz: Vector3 = Vector3(0.34, 0.18, 0.2) if primary else Vector3(0.2, 0.12, 0.14)
		root.add_child(_box(sz, Vector3.ZERO, Color(0.24, 0.27, 0.16), 0.0))
		root.add_child(_box(Vector3(sz.x * 0.9, 0.035, sz.z + 0.004), Vector3(0, 0.03, 0), Color(0.75, 0.6, 0.2), 0.8))
	var l := OmniLight3D.new()
	l.light_color = glow
	l.light_energy = 0.6
	l.omni_range = 1.4
	l.shadow_enabled = false
	l.position = Vector3(0, 0.3, 0)
	root.add_child(l)
	return root


func _box(size: Vector3, pos: Vector3, col: Color, emit: float) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var b := BoxMesh.new()
	b.size = size
	mi.mesh = b
	mi.position = pos
	var m := StandardMaterial3D.new()
	m.albedo_color = col
	m.roughness = 0.6
	m.rim_enabled = true
	m.rim = 0.4
	if emit > 0.0:
		m.emission_enabled = true
		m.emission = col
		m.emission_energy_multiplier = emit
	mi.material_override = m
	return mi


func _process(delta: float) -> void:
	_t += delta
	if _vis != null:
		_vis.rotation.y += delta * 1.6
		_vis.position.y = _base_y + sin(_t * 2.4) * 0.06


func _physics_process(_delta: float) -> void:
	# also catch a player who spawned inside / stands still on it
	# (body_entered covers everything else; this avoids a get_overlapping_bodies() array per pickup per frame)
	if _taken or (_t > _scan_until and not _player_on):
		return
	for b in get_overlapping_bodies():
		_on_body_entered(b)


func _on_body_exited(body: Node) -> void:
	if body.is_in_group("player"):
		_player_on = false


func _on_body_entered(body: Node) -> void:
	if _taken or not body.is_in_group("player") or not body.has_method("give_ammo"):
		return
	_player_on = true   # keep scanning while he stands on it (health refused at full health)
	if kind == "health" and body.get("health") != null and float(body.get("health")) >= float(body.get("max_health")):
		return
	_taken = true
	body.call("give_ammo", kind, amount)
	Game.play_sfx("sfx_pickup_health" if kind == "health" else "sfx_pickup_ammo", global_position)
	Game.log_event("pickup", {"kind": kind, "amount": amount})
	queue_free()
