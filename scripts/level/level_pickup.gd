extends Area3D
## Fallback pickup used when scripts/combat/pickup.gd is missing. Group "pickup", layer 5, meta kind/amount.
## Auto-collects on touch by the player.

var kind: String = "ammo_primary"
var amount: int = 60
var _taken: bool = false


func setup(p_kind: String, p_amount: int) -> void:
	kind = p_kind
	amount = p_amount
	set_meta("kind", kind)
	set_meta("amount", amount)
	add_to_group("pickup")
	collision_layer = 16
	collision_mask = 2
	monitoring = true
	monitorable = true
	var cs := CollisionShape3D.new()
	var sh := SphereShape3D.new()
	sh.radius = 0.9
	cs.shape = sh
	cs.position = Vector3(0, 0.5, 0)
	add_child(cs)
	body_entered.connect(_on_body)


func _on_body(body: Node) -> void:
	if _taken or not body.is_in_group("player"):
		return
	if kind == "health":
		var hp: Variant = body.get("health")
		var mx: Variant = body.get("max_health")
		if hp != null and mx != null and float(hp) >= float(mx):
			return
		if body.has_method("heal"):
			body.call("heal", float(amount))
		elif hp != null:
			body.set("health", min(float(mx if mx != null else 100.0), float(hp) + float(amount)))
	elif body.has_method("give_ammo"):
		body.call("give_ammo", kind, amount)
	_taken = true
	var g: Node = get_node_or_null("/root/Game")
	if g:
		if g.has_method("log_event"):
			g.call("log_event", "pickup", {"kind": kind, "amount": amount})
		if g.has_method("play_sfx"):
			g.call("play_sfx", "pickup", global_position, -6.0)
	queue_free()
