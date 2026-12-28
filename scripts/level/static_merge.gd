extends RefCounted
## Perf: merge static primitive props (Builder boxes/cylinders/spheres) into one ArrayMesh per
## material x shadow mode x 8 m cell x interior/exterior. Draw calls drop from ~1 per prop to ~1 per
## (material, cell). The look stays identical: proc_surface works in world space (MODEL_MATRIX * VERTEX),
## StandardMaterial3D UVs are per vertex, and transforms are baked into the vertices.
## Colliders, surface meta and occluders stay where they were (nav bakes from colliders).
## Skipped: glass layer bodies, scripted nodes, hidden nodes, transparent or local-triplanar materials,
## nodes with children other than an occluder. Visibility-range props merge only with the same range.

const CELL := 8.0
const LAYER_WORLD := 1
const SURF_SHADER := "res://shaders/proc_surface.gdshader"
## Merged meshes fully inside the roofed restaurant go on this render layer only; the moon's
## shadow_caster_mask leaves it out (the roof already shadows the whole interior), omni/spot lights
## still cast from it. Camera, minimap and bullet-hole decals include it.
const INTERIOR_LAYER := 1 << 11
const CORE_MIN := Vector3(-17.9, -1.0, -22.9)
const CORE_MAX := Vector3(3.9, 3.4, -3.1)


static func run(deco_root: Node3D, static_root: Node3D, is_interior: Callable) -> Dictionary:
	var groups: Dictionary = {}   # key -> {mat, shadow, items: [[mesh, xform]], nodes: []}
	var taken: int = 0
	for mi: Node in deco_root.get_children():
		if mi is MeshInstance3D and _ok(mi as MeshInstance3D):
			_add(groups, mi as MeshInstance3D, (mi as MeshInstance3D).transform, is_interior)
			taken += 1
	for body: Node in static_root.get_children():
		if not (body is StaticBody3D) or body.get_script() != null:
			continue
		if (body as StaticBody3D).collision_layer != LAYER_WORLD or not (body as Node3D).visible:
			continue
		for mi: Node in body.get_children():
			if mi is MeshInstance3D and _ok(mi as MeshInstance3D):
				_add(groups, mi as MeshInstance3D, (body as Node3D).transform * (mi as MeshInstance3D).transform, is_interior)
				taken += 1
	var made: int = 0
	var freed: int = 0
	for k: String in groups:
		var g: Dictionary = groups[k]
		var items: Array = g["items"]
		if items.size() < 2:
			continue
		var out := MeshInstance3D.new()
		out.name = "Merged_%d" % made
		out.position = g["origin"]
		out.mesh = _bake(items, g["origin"])
		out.material_override = g["mat"]
		out.cast_shadow = g["shadow"]
		if g["core"]:
			out.layers = INTERIOR_LAYER
		var src: MeshInstance3D = g["nodes"][0]
		out.visibility_range_end = src.visibility_range_end
		out.visibility_range_end_margin = src.visibility_range_end_margin
		out.visibility_range_fade_mode = src.visibility_range_fade_mode
		deco_root.add_child(out)
		made += 1
		for n: MeshInstance3D in g["nodes"]:
			_keep_occluder(n)
			n.get_parent().remove_child(n)
			n.free()
			freed += 1
	return {"candidates": taken, "merged_meshes": made, "freed_nodes": freed}


## Own array merge instead of SurfaceTool.append_from: normals use the inverse-transpose so
## non-uniformly scaled snow-bank spheres keep their shading. Vertices are relative to `origin`
## (the group's first item) so visibility range distances stay per cell, not per world origin.
static func _bake(items: Array, origin: Vector3) -> ArrayMesh:
	var V := PackedVector3Array()
	var N := PackedVector3Array()
	var T := PackedFloat32Array()
	var UV := PackedVector2Array()
	var I := PackedInt32Array()
	for it: Array in items:
		var a: Array = (it[0] as Mesh).surface_get_arrays(0)
		var xf: Transform3D = it[1]
		xf.origin -= origin
		var nb: Basis = xf.basis.inverse().transposed()
		var base: int = V.size()
		var vs: PackedVector3Array = a[Mesh.ARRAY_VERTEX]
		var ns: PackedVector3Array = a[Mesh.ARRAY_NORMAL]
		var ts: Variant = a[Mesh.ARRAY_TANGENT]
		var us: Variant = a[Mesh.ARRAY_TEX_UV]
		for i: int in vs.size():
			V.append(xf * vs[i])
			N.append((nb * ns[i]).normalized())
			if ts is PackedFloat32Array and (ts as PackedFloat32Array).size() >= (i + 1) * 4:
				var tv: Vector3 = (xf.basis * Vector3(ts[i * 4], ts[i * 4 + 1], ts[i * 4 + 2])).normalized()
				T.append_array([tv.x, tv.y, tv.z, ts[i * 4 + 3]])
			else:
				T.append_array([1.0, 0.0, 0.0, 1.0])
			UV.append((us as PackedVector2Array)[i] if us is PackedVector2Array and i < (us as PackedVector2Array).size() else Vector2.ZERO)
		var idx: Variant = a[Mesh.ARRAY_INDEX]
		if idx is PackedInt32Array and (idx as PackedInt32Array).size() > 0:
			for j: int in idx:
				I.append(base + j)
		else:
			for j: int in vs.size():
				I.append(base + j)
	var arr: Array = []
	arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = V
	arr[Mesh.ARRAY_NORMAL] = N
	arr[Mesh.ARRAY_TANGENT] = T
	arr[Mesh.ARRAY_TEX_UV] = UV
	arr[Mesh.ARRAY_INDEX] = I
	var am := ArrayMesh.new()
	am.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	return am


static func _ok(mi: MeshInstance3D) -> bool:
	if mi.get_script() != null or not mi.visible or mi.mesh == null or not (mi.mesh is PrimitiveMesh):
		return false
	if mi.mesh.get_surface_count() != 1 or mi.material_override == null or mi.material_overlay != null:
		return false
	if mi.visibility_range_begin > 0.0 or mi.transparency > 0.0 or mi.layers != 1:
		return false
	for c: Node in mi.get_children():
		if not (c is OccluderInstance3D):
			return false
	var m: Material = mi.material_override
	if m is ShaderMaterial:
		var sh: Shader = (m as ShaderMaterial).shader
		return sh != null and sh.resource_path == SURF_SHADER
	if m is StandardMaterial3D:
		var s := m as StandardMaterial3D
		if s.transparency != BaseMaterial3D.TRANSPARENCY_DISABLED or s.billboard_mode != BaseMaterial3D.BILLBOARD_DISABLED:
			return false
		if (s.uv1_triplanar and not s.uv1_world_triplanar) or s.next_pass != null:
			return false
		return true
	return false


static func _add(groups: Dictionary, mi: MeshInstance3D, xf: Transform3D, is_interior: Callable) -> void:
	var c: Vector3 = xf * mi.mesh.get_aabb().get_center()
	var inside: bool = is_interior.call(c)
	# Visibility-range props fade per mesh: keep their cells small (4 m) so the fade distance moves < 3 m.
	var cell: float = CELL if mi.visibility_range_end <= 0.0 else CELL * 0.5
	var k: String = "%d|%d|%d|%d|%d|%.1f|%.1f|%d" % [mi.material_override.get_instance_id(), mi.cast_shadow,
		floori(c.x / cell), floori(c.z / cell), int(inside), mi.visibility_range_end, mi.visibility_range_end_margin,
		mi.visibility_range_fade_mode]
	if not groups.has(k):
		groups[k] = {"mat": mi.material_override, "shadow": mi.cast_shadow, "items": [], "nodes": [], "origin": c, "core": true}
	var bb: AABB = xf * mi.mesh.get_aabb()
	if not (bb.position.x > CORE_MIN.x and bb.end.x < CORE_MAX.x and bb.position.z > CORE_MIN.z and bb.end.z < CORE_MAX.z and bb.end.y < CORE_MAX.y):
		groups[k]["core"] = false
	groups[k]["items"].append([mi.mesh, xf])
	groups[k]["nodes"].append(mi)


## Big slabs carry a BoxOccluder3D child: move it to the mesh's parent so occlusion stays.
static func _keep_occluder(mi: MeshInstance3D) -> void:
	for c: Node in mi.get_children():
		if c is OccluderInstance3D:
			var o := c as OccluderInstance3D
			var t: Transform3D = mi.transform * o.transform
			mi.remove_child(o)
			mi.get_parent().add_child(o)
			o.transform = t
