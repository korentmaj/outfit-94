extends PrimitiveMesh
## Box with rounded edges (playtest: no primitive look). Same size + centre as a BoxMesh; every edge is a
## 2-step arc of `radius` with smooth normals, so the edges catch light like real bevelled trim.
## Stays a PrimitiveMesh, so static_merge.gd still bakes it with the other props (one draw per cell).
## 108 triangles instead of 12. UVs are planar per face in metres (level materials are world triplanar).

var size: Vector3 = Vector3.ONE
var radius: float = 0.01


static func make(p_size: Vector3, p_radius: float) -> PrimitiveMesh:
	var m: PrimitiveMesh = (load("res://scripts/level/bevel_box_mesh.gd") as GDScript).new()
	m.set("size", p_size)
	m.set("radius", clampf(p_radius, 0.0, minf(p_size.x, minf(p_size.y, p_size.z)) * 0.49))
	m.request_update()
	return m


func _create_mesh_array() -> Array:
	var h: Vector3 = size * 0.5
	var r: float = radius
	var inner: Vector3 = h - Vector3(r, r, r)
	var V := PackedVector3Array()
	var N := PackedVector3Array()
	var T := PackedFloat32Array()
	var UV := PackedVector2Array()
	var I := PackedInt32Array()
	# per face: normal axis, sign, the two in-plane axes (ordered so the winding faces out, Godot = clockwise)
	var faces: Array = [[0, 1.0, 2, 1], [0, -1.0, 1, 2], [1, 1.0, 0, 2], [1, -1.0, 2, 0], [2, 1.0, 1, 0], [2, -1.0, 0, 1]]
	for f: Array in faces:
		var ax: int = f[0]
		var sg: float = f[1]
		var ua: int = f[2]
		var va: int = f[3]
		var cu: Array = [-h[ua], -inner[ua], inner[ua], h[ua]]
		var cv: Array = [-h[va], -inner[va], inner[va], h[va]]
		var base: int = V.size()
		for j: int in 4:
			for i: int in 4:
				var p := Vector3.ZERO
				p[ax] = h[ax] * sg
				p[ua] = cu[i]
				p[va] = cv[j]
				var c := Vector3(clampf(p.x, -inner.x, inner.x), clampf(p.y, -inner.y, inner.y), clampf(p.z, -inner.z, inner.z))
				var d: Vector3 = p - c
				var n: Vector3 = d.normalized() if d.length() > 1e-6 else Vector3.ZERO
				if n == Vector3.ZERO:
					n[ax] = sg
				var q: Vector3 = c + n * r if r > 0.0 else p
				V.append(q)
				N.append(n)
				var t := Vector3.ZERO
				t[ua] = 1.0
				t = (t - n * n.dot(t)).normalized() if absf(n.dot(t)) < 0.999 else Vector3.UP
				T.append_array([t.x, t.y, t.z, 1.0])
				UV.append(Vector2(q[ua], -q[va]))
		for j: int in 3:
			for i: int in 3:
				var a: int = base + j * 4 + i
				var b: int = a + 1
				var c2: int = a + 4
				var d2: int = a + 5
				I.append_array([a, b, d2, a, d2, c2])
	var arr: Array = []
	arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = V
	arr[Mesh.ARRAY_NORMAL] = N
	arr[Mesh.ARRAY_TANGENT] = T
	arr[Mesh.ARRAY_TEX_UV] = UV
	arr[Mesh.ARRAY_INDEX] = I
	return arr
