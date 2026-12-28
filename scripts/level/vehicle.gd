extends Node3D
## Scripted SUV that drives along a Path3D-like polyline, brakes and stops. Built from Props.gwagon.

signal arrived(vehicle: Node3D)

var curve := Curve3D.new()
var speed: float = 14.0
var progress: float = 0.0
var driving: bool = false
var done: bool = false
var _len: float = 0.0


func setup(points: Array[Vector3]) -> void:
	for p: Vector3 in points:
		curve.add_point(p)
	curve.bake_interval = 0.5
	_len = curve.get_baked_length()
	_apply(0.0)


func go() -> void:
	driving = true
	visible = true


func _physics_process(delta: float) -> void:
	if not driving or done:
		return
	var remaining: float = _len - progress
	var v: float = speed
	if remaining < 14.0:
		v = max(1.5, speed * remaining / 14.0)
	progress = min(_len, progress + v * delta)
	_apply(progress)
	if progress >= _len - 0.05:
		done = true
		driving = false
		arrived.emit(self)


func _apply(d: float) -> void:
	var p: Vector3 = curve.sample_baked(d)
	var ahead: Vector3 = curve.sample_baked(min(_len, d + 1.0))
	if d + 1.0 > _len:
		ahead = p + (p - curve.sample_baked(max(0.0, d - 1.0)))
	var dir: Vector3 = ahead - p
	dir.y = 0.0
	if dir.length() > 0.01:
		global_transform = Transform3D(Basis.looking_at(dir.normalized(), Vector3.UP), p)
	else:
		global_position = p
