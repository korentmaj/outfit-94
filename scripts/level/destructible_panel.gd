class_name DestructiblePanel
extends StaticBody3D
## S10 destructible wall section: a grid of ~0.3 m cells (max 64) on drywall / plaster / wood.
## Each bullet hit damages the cell under the hit; at 0 HP the cell is removed (mesh + collider) and throws
## debris + dust. Heavy hits (>= HEAVY_DAMAGE) and shotgun bursts (2+ hits by one attacker in one physics frame)
## remove a 2x2 block. The hole shows the wall layers (skin / cavity or lath / skin on the cut faces) and the
## studs, which stay. Removed cells have no collider, so bullets and AI sight rays (perception) pass freely;
## intact cells use the Ballistics penetration table. Brick / concrete / metal_thick panels never break
## (Ballistics + ImpactFx + DestructionFx give them a decal and chips only).
##
## Local frame: x 0..size.x along the wall, y 0..size.y up, z -size.z/2..+size.z/2, front face = +z.
## The panel is the collider (StaticBody3D, one box shape owner per cell, group "damageable"); the whole
## panel draws as one MultiMesh of unit quads per material (front/back bands, cut faces, studs); a dying cell
## only zeroes its instances. Build single panels with create(), whole walls with openings with build_wall().

signal cells_destroyed(count: int, at: Vector3)

const MAX_CELLS := 64
const CELL := 0.3
const HEAVY_DAMAGE := 60.0
const STUD_W := 0.045
const SOFT := ["drywall", "plaster", "wood"]
## Cell HP. Tommy .45 = 34 per round: drywall 3 rounds, plaster 4, wood 5 (ceil(hp / 34)).
const HP := {"drywall": 90.0, "plaster": 130.0, "wood": 160.0}
## Cut faces across the thickness: [skin fraction per side, skin color, core color].
const LAYERS := {
	"drywall": [0.12, Color(0.9, 0.89, 0.84), Color(0.13, 0.11, 0.09)],     # gypsum board, empty cavity
	"plaster": [0.2, Color(0.84, 0.78, 0.66), Color(0.42, 0.29, 0.16)],     # plaster over wood lath
	"wood": [0.22, Color(0.52, 0.36, 0.21), Color(0.16, 0.11, 0.07)],       # boards, dark cavity
}

## Totals over all panels (perf + tests).
static var totals: Dictionary = {"hits": 0, "cells_destroyed": 0, "usec": 0, "fx_usec": 0, "shape_usec": 0}
static var _edge_mats: Dictionary = {}
static var _burst_frame: int = -1
static var _burst_key: int = 0
static var _burst_n: int = 0

var surface: String = "drywall"
var size: Vector3 = Vector3(2.4, 2.4, 0.14)
var cols: int = 1
var rows: int = 1
var cw: float = CELL
var ch: float = CELL
var breakable: bool = true
var cell_hp: float = 90.0
var hp: PackedFloat32Array = PackedFloat32Array()
var alive: PackedByteArray = PackedByteArray()
var left: int = 0

var _owners: PackedInt32Array = PackedInt32Array()
var _front: Array = []      # [[y0, y1, Material]] in panel-local y
var _back: Array = []
var _stud_mat: Material = null
var _studs_x: PackedFloat32Array = PackedFloat32Array()
var _pending: PackedInt32Array = PackedInt32Array()
var _flush_queued: bool = false
var _mms: Array[MultiMesh] = []        # one per material band + the cut faces
var _cell_inst: Array = []              # per cell: PackedInt32Array of (multimesh index, instance index) pairs


## One panel. opts: cell (0.3), front/back (Material or [[y0, y1, Material]] bands in panel y), studs (bool),
## stud_material, layer (collision layer bits, default 1), hp (per cell), name.
static func create(parent: Node3D, xform: Transform3D, p_size: Vector3, p_surface: String, opts: Dictionary = {}) -> DestructiblePanel:
	var p := DestructiblePanel.new()
	p.name = str(opts.get("name", "Panel_" + p_surface))
	p.transform = xform
	p._setup(p_size, p_surface, opts)
	parent.add_child(p)
	return p


## A whole wall (length x height x thickness) with openings [[x0, x1, y0, y1]] split into panels of <= 64 cells.
## Same frame as a panel. Bands in opts are in wall y and get shifted per panel.
static func build_wall(parent: Node3D, xform: Transform3D, length: float, height: float, thickness: float,
		p_surface: String, opts: Dictionary = {}) -> Array[DestructiblePanel]:
	var out: Array[DestructiblePanel] = []
	var cell: float = float(opts.get("cell", CELL))
	var openings: Array = opts.get("openings", [])
	var xs: Array[float] = [0.0, length]
	for o: Array in openings:
		xs.append(clampf(float(o[0]), 0.0, length))
		xs.append(clampf(float(o[1]), 0.0, length))
	xs.sort()
	var base_name: String = str(opts.get("name", "Wall_" + p_surface))
	var n: int = 0
	for i: int in xs.size() - 1:
		var xa: float = xs[i]
		var xb: float = xs[i + 1]
		if xb - xa < 0.02:
			continue
		# solid y spans of this x strip = [0, height] minus openings covering it
		var spans: Array = [[0.0, height]]
		for o: Array in openings:
			if float(o[0]) <= xa + 0.001 and float(o[1]) >= xb - 0.001:
				var cut: Array = []
				for s: Array in spans:
					if float(o[3]) <= s[0] or float(o[2]) >= s[1]:
						cut.append(s)
						continue
					if float(o[2]) > s[0]:
						cut.append([s[0], float(o[2])])
					if float(o[3]) < s[1]:
						cut.append([float(o[3]), s[1]])
				spans = cut
		for s: Array in spans:
			var ya: float = s[0]
			var yb: float = s[1]
			if yb - ya < 0.02:
				continue
			var tc: int = maxi(1, roundi((xb - xa) / cell))
			var tr: int = clampi(roundi((yb - ya) / cell), 1, MAX_CELLS)
			var per: int = maxi(1, MAX_CELLS / tr)
			var np: int = ceili(float(tc) / float(per))
			var c0: int = 0
			for k: int in np:
				var c1: int = roundi(float(tc) * float(k + 1) / float(np))
				var px: float = xa + (xb - xa) * float(c0) / float(tc)
				var pw: float = (xb - xa) * float(c1 - c0) / float(tc)
				var po: Dictionary = opts.duplicate()
				po["name"] = "%s_%d" % [base_name, n]
				po["front"] = _shift_bands(opts.get("front", null), ya)
				po["back"] = _shift_bands(opts.get("back", null), ya)
				po["cols"] = c1 - c0
				po["rows"] = tr
				out.append(create(parent, xform * Transform3D(Basis.IDENTITY, Vector3(px, ya, 0.0)), Vector3(pw, yb - ya, thickness), p_surface, po))
				n += 1
				c0 = c1
	return out


static func _shift_bands(bands: Variant, dy: float) -> Variant:
	if not (bands is Array):
		return bands
	var out: Array = []
	for bd: Array in bands:
		out.append([float(bd[0]) - dy, float(bd[1]) - dy, bd[2]])
	return out


func _setup(p_size: Vector3, p_surface: String, opts: Dictionary) -> void:
	size = p_size
	surface = p_surface
	breakable = SOFT.has(surface)
	var cell: float = float(opts.get("cell", CELL))
	cols = int(opts.get("cols", maxi(1, roundi(size.x / cell))))
	rows = int(opts.get("rows", maxi(1, roundi(size.y / cell))))
	while cols * rows > MAX_CELLS:
		if cols >= rows:
			cols -= 1
		else:
			rows -= 1
	cw = size.x / float(cols)
	ch = size.y / float(rows)
	cell_hp = float(opts.get("hp", HP.get(surface, 1.0e9)))
	collision_layer = int(opts.get("layer", 1))
	collision_mask = 0
	set_meta("surface", surface)
	add_to_group("destructible")
	if breakable:
		add_to_group("damageable")
	_front = _bands_of(opts.get("front", null))
	_back = _bands_of(opts.get("back", opts.get("front", null)))
	var n: int = cols * rows
	hp.resize(n)
	hp.fill(cell_hp)
	alive.resize(n)
	alive.fill(1)
	left = n
	_owners.resize(n)
	var box := BoxShape3D.new()     # all cells share one shape resource
	box.size = Vector3(cw, ch, size.z)
	for i: int in n:
		var o: int = create_shape_owner(self)
		shape_owner_add_shape(o, box)
		shape_owner_set_transform(o, Transform3D(Basis.IDENTITY, _cell_center(i)))
		_owners[i] = o
	# studs every second cell boundary (0.6 m at 0.3 m cells), centred on the boundary so a 1-cell hole is clear
	if bool(opts.get("studs", breakable)):
		_stud_mat = opts.get("stud_material", null)
		if _stud_mat == null:
			var sm := StandardMaterial3D.new()
			sm.albedo_color = Color(0.55, 0.4, 0.24)
			sm.roughness = 0.9
			_stud_mat = sm
		var step: int = maxi(1, roundi(0.6 / cw))
		var c: int = 0
		while c < cols:
			_studs_x.append(float(c) * cw)
			c += step
	_build_visuals()


func _ready() -> void:
	if _studs_x.is_empty():
		return
	# studs: a sibling body (wood), so hits on a stud never count as hits on the panel
	var sb := StaticBody3D.new()
	sb.name = str(name) + "_Studs"
	sb.collision_layer = collision_layer
	sb.collision_mask = 0
	sb.set_meta("surface", "wood")
	var shape := BoxShape3D.new()
	shape.size = Vector3(STUD_W, size.y, size.z * 0.64)
	for x: float in _studs_x:
		var cs := CollisionShape3D.new()
		cs.shape = shape
		cs.position = Vector3(x + (STUD_W * 0.5 if x < 0.001 else 0.0), size.y * 0.5, 0.0)
		sb.add_child(cs)
	get_parent().add_child.call_deferred(sb)
	sb.transform = transform


static func _bands_of(m: Variant) -> Array:
	if m is Array:
		return m
	if m is Material:
		return [[-1.0e6, 1.0e6, m]]
	var d := StandardMaterial3D.new()
	d.albedo_color = Color(0.8, 0.78, 0.72)
	return [[-1.0e6, 1.0e6, d]]


func _cell_center(i: int) -> Vector3:
	return Vector3((float(i % cols) + 0.5) * cw, (float(i / cols) + 0.5) * ch, 0.0)


func cell_count() -> int:
	return cols * rows


func damage_ratio() -> float:
	return 1.0 - float(left) / float(cols * rows)


## Cell index at a local point (clamped), -1 outside the panel.
func cell_at_local(p: Vector3) -> int:
	if p.x < -0.01 or p.y < -0.01 or p.x > size.x + 0.01 or p.y > size.y + 0.01:
		return -1
	return clampi(int(p.y / ch), 0, rows - 1) * cols + clampi(int(p.x / cw), 0, cols - 1)


func is_solid_at(p_local: Vector3) -> bool:
	var i: int = cell_at_local(p_local)
	return i >= 0 and alive[i] == 1


func take_damage(info: DamageInfo) -> void:
	if not breakable or left <= 0:
		return
	var t0: int = Time.get_ticks_usec()
	totals["hits"] = int(totals["hits"]) + 1
	# a point just inside the surface that was hit (front, back or a cut face)
	var lp: Vector3 = to_local(info.point + info.dir.normalized() * 0.02)
	var i: int = cell_at_local(lp)
	if i < 0 or alive[i] == 0:
		i = _nearest_alive(lp)
	if i >= 0:
		if info.amount >= HEAVY_DAMAGE or _burst(info.attacker):
			var c: int = i % cols
			var r: int = i / cols
			var dc: int = 1 if lp.x - float(c) * cw > cw * 0.5 else -1
			var dr: int = 1 if lp.y - float(r) * ch > ch * 0.5 else -1
			if c + dc < 0 or c + dc >= cols:
				dc = -dc
			if r + dr < 0 or r + dr >= rows:
				dr = -dr
			for k: Vector2i in [Vector2i(c, r), Vector2i(c + dc, r), Vector2i(c, r + dr), Vector2i(c + dc, r + dr)]:
				if k.x >= 0 and k.x < cols and k.y >= 0 and k.y < rows:
					_kill(k.y * cols + k.x, info)
		else:
			hp[i] -= info.amount
			if hp[i] <= 0.0:
				_kill(i, info)
	totals["usec"] = int(totals["usec"]) + Time.get_ticks_usec() - t0


## Shotgun-like burst: the 2nd hit by the same attacker in one physics frame (once per burst).
static func _burst(attacker: Node) -> bool:
	if attacker == null:
		return false
	var f: int = Engine.get_physics_frames()
	var key: int = attacker.get_instance_id()
	if f != _burst_frame or key != _burst_key:
		_burst_frame = f
		_burst_key = key
		_burst_n = 0
	_burst_n += 1
	return _burst_n == 2


func _nearest_alive(lp: Vector3) -> int:
	var best: int = -1
	var bd: float = cw * cw + ch * ch   # only cells adjacent to the point
	for i: int in alive.size():
		if alive[i] == 0:
			continue
		var d: float = (_cell_center(i) - Vector3(lp.x, lp.y, 0.0)).length_squared()
		if d < bd:
			bd = d
			best = i
	return best


func _kill(i: int, info: DamageInfo) -> void:
	if alive[i] == 0:
		return
	alive[i] = 0
	hp[i] = 0.0
	left -= 1
	totals["cells_destroyed"] = int(totals["cells_destroyed"]) + 1
	_pending.append(i)
	var at: Vector3 = to_global(_cell_center(i))
	var tf: int = Time.get_ticks_usec()
	var fx: DestructionFx = DestructionFx.instance()
	if fx != null:
		var dir: Vector3 = info.dir.normalized() if info.dir.length() > 0.01 else -global_transform.basis.z
		fx.debris(at + dir * size.z * 0.5, dir, surface, 7, 0.045, 3.0, 0.8)
		fx.debris(at - dir * size.z * 0.5, -dir, surface, 3, 0.03, 1.5, 0.9)
		fx.dust(at + dir * size.z * 0.5, dir, surface, 0.8)
		fx.dust(at - dir * size.z * 0.5, -dir, surface, 0.5)
	totals["fx_usec"] = int(totals["fx_usec"]) + Time.get_ticks_usec() - tf
	if not _flush_queued:
		_flush_queued = true
		_flush.call_deferred()   # after this physics step, so Ballistics still finds the exit of this shot


## Applies pending removals: colliders off, mesh rebuilt once.
func flush() -> void:
	if _flush_queued:
		_flush()


func _flush() -> void:
	if not _flush_queued:
		return
	_flush_queued = false
	var t0: int = Time.get_ticks_usec()
	var at := Vector3.ZERO
	for i: int in _pending:
		shape_owner_set_disabled(_owners[i], true)
		at += _cell_center(i)
	totals["shape_usec"] = int(totals["shape_usec"]) + Time.get_ticks_usec() - t0
	var n: int = _pending.size()
	var z := Transform3D(Basis(Vector3.ZERO, Vector3.ZERO, Vector3.ZERO), Vector3.ZERO)
	for i: int in _pending:
		var ci: PackedInt32Array = _cell_inst[i]
		for k: int in range(0, ci.size(), 2):
			_mms[ci[k]].set_instance_transform(ci[k + 1], z)
	_pending.clear()
	if left <= 0:
		remove_from_group("damageable")
	totals["usec"] = int(totals["usec"]) + Time.get_ticks_usec() - t0
	if n > 0:
		cells_destroyed.emit(n, to_global(at / float(n)))


# ---------------------------------------------------------------- mesh
# Every visible rectangle (a cell's front / back face per material band, its 4 cut faces, which sit inside the
# wall until a neighbour is gone) is one instance of a unit quad in a MultiMesh per material. Removing a cell
# zeroes its instances: no mesh rebuild, the panel stays a handful of draw calls.

const EDGE_SHADER := """
shader_type spatial;
uniform vec3 skin : source_color;
uniform vec3 core : source_color;
uniform float f = 0.12;
void fragment() {
	float k = step(f, UV.x) * step(UV.x, 1.0 - f);
	ALBEDO = mix(skin, core, k);
	ROUGHNESS = 0.95;
}
"""

static var _quad_mesh: ArrayMesh = null
static var _edge_shader: Shader = null


static func _unit_quad() -> ArrayMesh:
	if _quad_mesh == null:
		var arr: Array = []
		arr.resize(Mesh.ARRAY_MAX)
		arr[Mesh.ARRAY_VERTEX] = PackedVector3Array([Vector3(0, 0, 0), Vector3(1, 1, 0), Vector3(1, 0, 0), Vector3(0, 0, 0), Vector3(0, 1, 0), Vector3(1, 1, 0)])
		arr[Mesh.ARRAY_NORMAL] = PackedVector3Array([Vector3.BACK, Vector3.BACK, Vector3.BACK, Vector3.BACK, Vector3.BACK, Vector3.BACK])
		var tan := PackedFloat32Array()
		for k: int in 6:
			tan.append_array([1.0, 0.0, 0.0, 1.0])
		arr[Mesh.ARRAY_TANGENT] = tan
		arr[Mesh.ARRAY_TEX_UV] = PackedVector2Array([Vector2(0, 0), Vector2(1, 1), Vector2(1, 0), Vector2(0, 0), Vector2(0, 1), Vector2(1, 1)])
		_quad_mesh = ArrayMesh.new()
		_quad_mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	return _quad_mesh


static func _edge_mat(p_surface: String) -> Material:
	if not _edge_mats.has(p_surface):
		if _edge_shader == null:
			_edge_shader = Shader.new()
			_edge_shader.code = EDGE_SHADER
		var lay: Array = LAYERS.get(p_surface, LAYERS["drywall"])
		var m := ShaderMaterial.new()
		m.shader = _edge_shader
		m.set_shader_parameter("f", float(lay[0]))
		m.set_shader_parameter("skin", lay[1])
		m.set_shader_parameter("core", lay[2])
		_edge_mats[p_surface] = m
	return _edge_mats[p_surface]


## Rectangle o, o+u, o+u+v, o+v with u x v = outward normal, as a unit-quad instance transform.
static func _rect(o: Vector3, u: Vector3, v: Vector3) -> Transform3D:
	return Transform3D(Basis(u, v, u.cross(v).normalized()), o)


func _build_visuals() -> void:
	var hz: float = size.z * 0.5
	var t: float = size.z
	var mats: Array[Material] = []
	var lists: Array = []          # per material: Array[Transform3D]
	var owner_of: Array = []       # per material: cell index per instance
	var floating: bool = position.y > 0.05   # above a door / pass-through: the underside shows
	var add := func(mat: Material, cell: int, xf: Transform3D) -> void:
		var k: int = mats.find(mat)
		if k < 0:
			mats.append(mat)
			lists.append([])
			owner_of.append([])
			k = mats.size() - 1
		(lists[k] as Array).append(xf)
		(owner_of[k] as Array).append(cell)
	var edge: Material = _edge_mat(surface)
	for i: int in cols * rows:
		var x0: float = float(i % cols) * cw
		var x1: float = x0 + cw
		var r: int = i / cols
		var y0: float = float(r) * ch
		var y1: float = y0 + ch
		for side: int in 2:
			for bd: Array in (_front if side == 0 else _back):
				var a: float = maxf(y0, float(bd[0]))
				var b: float = minf(y1, float(bd[1]))
				if b - a < 0.0005:
					continue
				if side == 0:
					add.call(bd[2], i, _rect(Vector3(x0, a, hz), Vector3(cw, 0, 0), Vector3(0, b - a, 0)))
				else:
					add.call(bd[2], i, _rect(Vector3(x1, a, -hz), Vector3(-cw, 0, 0), Vector3(0, b - a, 0)))
		# cut faces: u runs across the thickness (the edge shader paints skin | core | skin along UV.x)
		add.call(edge, i, _rect(Vector3(x0, y0, -hz), Vector3(0, 0, t), Vector3(0, ch, 0)))     # -x
		add.call(edge, i, _rect(Vector3(x1, y0, hz), Vector3(0, 0, -t), Vector3(0, ch, 0)))     # +x
		add.call(edge, i, _rect(Vector3(x0, y1, -hz), Vector3(0, 0, t), Vector3(cw, 0, 0)))     # +y
		if r > 0 or floating:
			add.call(edge, i, _rect(Vector3(x1, y0, -hz), Vector3(0, 0, t), Vector3(-cw, 0, 0)))  # -y
	_cell_inst.resize(cols * rows)
	for i: int in cols * rows:
		_cell_inst[i] = PackedInt32Array()
	for k: int in mats.size():
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.mesh = _unit_quad()
		var l: Array = lists[k]
		mm.instance_count = l.size()
		var own: Array = owner_of[k]
		for j: int in l.size():
			mm.set_instance_transform(j, l[j])
			var ci: PackedInt32Array = _cell_inst[own[j]]
			ci.append(k)
			ci.append(j)
			_cell_inst[own[j]] = ci
		var mmi := MultiMeshInstance3D.new()
		mmi.name = "Cells%d" % k
		mmi.multimesh = mm
		mmi.material_override = mats[k]
		add_child(mmi)
		_mms.append(mm)
	if not _studs_x.is_empty():
		var st := MultiMesh.new()
		st.transform_format = MultiMesh.TRANSFORM_3D
		var bm := BoxMesh.new()
		bm.size = Vector3(STUD_W, size.y, t * 0.64)
		st.mesh = bm
		st.instance_count = _studs_x.size()
		for j: int in _studs_x.size():
			var x: float = _studs_x[j] + (STUD_W * 0.5 if _studs_x[j] < 0.001 else 0.0)
			st.set_instance_transform(j, Transform3D(Basis.IDENTITY, Vector3(x, size.y * 0.5, 0.0)))
		var smi := MultiMeshInstance3D.new()
		smi.name = "Studs"
		smi.multimesh = st
		smi.material_override = _stud_mat
		add_child(smi)
