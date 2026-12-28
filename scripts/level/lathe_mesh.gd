extends PrimitiveMesh
## Turned (lathe) prop mesh: plates, tumblers, wine glasses, bottles, candlesticks, ashtrays.
## `profile` = [Vector2(radius, y)] from the top centre down and around (closed shapes start and end on
## the axis); smooth normals, Godot clockwise winding. A PrimitiveMesh, so static_merge still bakes it.

var profile: PackedVector2Array = PackedVector2Array()
var segments: int = 24

static var _cache: Dictionary = {}


static func make(key: String, p_profile: PackedVector2Array, p_segments: int = 24) -> PrimitiveMesh:
	if _cache.has(key):
		return _cache[key]
	var m: PrimitiveMesh = (load("res://scripts/level/lathe_mesh.gd") as GDScript).new()
	m.set("profile", p_profile)
	m.set("segments", p_segments)
	m.request_update()
	_cache[key] = m
	return m


func _create_mesh_array() -> Array:
	var V := PackedVector3Array()
	var N := PackedVector3Array()
	var UV := PackedVector2Array()
	var I := PackedInt32Array()
	var n: int = profile.size()
	# 2D profile normals (outward), averaged at the inner points
	var pn: Array[Vector2] = []
	for i: int in n:
		var a: Vector2 = profile[maxi(i - 1, 0)]
		var c: Vector2 = profile[mini(i + 1, n - 1)]
		var t: Vector2 = (c - a)
		var nn := Vector2(-t.y, t.x)   # profile runs top -> down around the outside: (-dy, dx) points out
		if nn.length() < 1e-6:
			nn = Vector2(1, 0)
		pn.append(nn.normalized())
	for s: int in segments + 1:
		var ang: float = TAU * float(s) / float(segments)
		var cs: float = cos(ang)
		var sn: float = sin(ang)
		for i: int in n:
			var p: Vector2 = profile[i]
			V.append(Vector3(sn * p.x, p.y, -cs * p.x))
			var q: Vector2 = pn[i]
			N.append(Vector3(sn * q.x, q.y, -cs * q.x).normalized())
			UV.append(Vector2(float(s) / float(segments), float(i) / float(n - 1)))
	for s: int in segments:
		for i: int in n - 1:
			var a0: int = s * n + i
			var a1: int = a0 + 1
			var b0: int = a0 + n
			var b1: int = b0 + 1
			I.append_array([a0, b1, b0, a0, a1, b1])
	var arr: Array = []
	arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = V
	arr[Mesh.ARRAY_NORMAL] = N
	arr[Mesh.ARRAY_TEX_UV] = UV
	arr[Mesh.ARRAY_INDEX] = I
	return arr
