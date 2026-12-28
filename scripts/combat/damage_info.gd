class_name DamageInfo
extends RefCounted
## Everything a damageable needs to know about one hit.

var amount: float = 0.0
var point: Vector3 = Vector3.ZERO
var dir: Vector3 = Vector3.FORWARD
var normal: Vector3 = Vector3.UP
var attacker: Node = null
var surface: String = ""
var penetrated: bool = false
var headshot: bool = false
