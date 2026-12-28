class_name Door
extends Node3D
## v2 S6 door: swings a hinged `door_leaf` (its collider lives under the leaf, so it moves with it).
## open() = normal swing, kick() = fast slam + stuns actors within 1.2 m on the far side for 1.5 s.
## Built by sections: Door.new().setup(leaf, open_deg, far_dir) where far_dir is the side the leaf swings to.

signal opened(kicked: bool)

const KICK_STUN_R := 1.2
const KICK_STUN_S := 1.5

var leaf: Node3D
var open_deg: float = 100.0
var far_dir: Vector3 = Vector3.FORWARD
var is_open: bool = false
var _closed_y: float = 0.0


func setup(p_leaf: Node3D, p_open_deg: float, p_far_dir: Vector3) -> Door:
	leaf = p_leaf
	open_deg = p_open_deg
	far_dir = p_far_dir.normalized()
	_closed_y = leaf.rotation.y
	name = "Door"
	add_to_group("door")
	return self


func open(kicked: bool = false) -> void:
	if is_open or leaf == null:
		return
	is_open = true
	var g: Node = get_node_or_null("/root/Game")
	var p: Vector3 = leaf.global_position
	if g:
		g.call("play_sfx", "sfx_door_slam" if kicked else "sfx_door_open", p, 2.0 if kicked else -4.0)
		g.call("log_event", "door", {"kicked": kicked, "pos": [p.x, p.y, p.z]})
	var tw := create_tween()
	var target: float = _closed_y + deg_to_rad(open_deg)
	if kicked:
		tw.tween_property(leaf, "rotation:y", target + deg_to_rad(4.0), 0.14).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
		tw.tween_property(leaf, "rotation:y", target, 0.25).set_trans(Tween.TRANS_SINE)
		_stun_behind(p)
		var pl: Node = g.get("player") if g else null
		if pl and pl.has_method("add_recoil"):
			pl.call("add_recoil", 1.2, 0.4)   # a small camera jolt from the kick
	else:
		tw.tween_property(leaf, "rotation:y", target, 0.7).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
	opened.emit(kicked)


func kick() -> void:
	open(true)


func _stun_behind(p: Vector3) -> void:
	for n: Node in get_tree().get_nodes_in_group("actors"):
		if not (n is Node3D):
			continue
		var a: Node3D = n
		var d: Vector3 = a.global_position - p
		d.y = 0.0
		if d.length() > KICK_STUN_R + 0.6 or d.dot(far_dir) < 0.0:
			continue
		if a.has_method("stun"):
			a.call("stun", KICK_STUN_S)
		elif a.has_method("take_damage") and ResourceLoader.exists("res://scripts/combat/damage_info.gd"):
			var di: RefCounted = load("res://scripts/combat/damage_info.gd").new()
			di.set("amount", 25.0)
			di.set("point", a.global_position + Vector3(0, 1.2, 0))
			a.call("take_damage", di)
