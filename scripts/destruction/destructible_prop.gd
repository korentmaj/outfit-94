class_name DestructibleProp
extends Node3D
## Wooden furniture (tables, chairs) that splinters after enough damage. Each hit throws a few splinters;
## at 0 HP the parts become short-lived rigid pieces (largest parts split in two), the static collision goes.

signal broken(at: Vector3)

const MAX_PIECES := 6
const PIECE_LIFE := 8.0

var max_hp: float = 80.0
var hp_left: float = 80.0     # not called "health": Ballistics would count a kill
var surface: String = "wood"
var is_broken: bool = false


## Wrap already-built nodes (StaticBody3D / MeshInstance3D roots of one prop) into a breakable prop.
## The nodes keep their global transforms. hp: total hit points (a chair ~60, a table ~160).
static func wrap(parent: Node3D, nodes: Array, p_hp: float, p_surface: String = "wood") -> DestructibleProp:
	var p := DestructibleProp.new()
	p.name = "Prop"
	p.max_hp = p_hp
	p.hp_left = p_hp
	p.surface = p_surface
	p.add_to_group("damageable")
	p.add_to_group("destructible")
	parent.add_child(p)
	for n: Variant in nodes:
		if not (n is Node3D):
			continue
		var nd: Node3D = n
		var gt: Transform3D = nd.global_transform if nd.is_inside_tree() else nd.transform
		if nd.get_parent() != null:
			nd.get_parent().remove_child(nd)
		p.add_child(nd)
		nd.global_transform = gt
	return p


func take_damage(info: DamageInfo) -> void:
	if is_broken:
		return
	hp_left -= info.amount
	var fx: DestructionFx = DestructionFx.instance()
	if fx != null:
		fx.debris(info.point + info.normal * 0.02, info.normal * 0.6 + info.dir * 0.4, surface, 3, 0.03, 2.0)
	if hp_left <= 0.0:
		break_apart(info.point, info.dir)


func break_apart(at: Vector3, dir: Vector3) -> void:
	is_broken = true
	# collect visual boxes (largest first)
	var parts: Array = []
	_collect(self, parts)
	parts.sort_custom(func(a: Array, b: Array) -> bool: return float(a[2]) > float(b[2]))
	var fx: DestructionFx = DestructionFx.instance()
	var made: int = 0
	var root: Node = get_parent()
	for pr: Array in parts:
		var mi: MeshInstance3D = pr[0]
		var sz: Vector3 = pr[1]
		var gt: Transform3D = mi.global_transform
		if made < MAX_PIECES:
			# split the biggest pieces in two along their long axis -> splintered halves
			var halves: int = 2 if made < 2 and sz[sz.max_axis_index()] > 0.3 else 1
			var ax: int = sz.max_axis_index()
			for h: int in halves:
				var hs: Vector3 = sz
				var off := Vector3.ZERO
				if halves == 2:
					hs[ax] = sz[ax] * 0.5 - 0.01
					off[ax] = (float(h) - 0.5) * sz[ax] * 0.5
				_piece(root, Transform3D(gt.basis, gt * off), hs, mi.material_override, at, dir)
				made += 1
		elif fx != null:
			fx.debris(gt.origin, dir, surface, 4, 0.04, 2.0)
	if fx != null:
		fx.debris(at, dir, surface, 24, 0.05, 3.0)
		fx.dust(at, -dir, surface, 0.6)
	var game: Node = get_node_or_null("/root/Game")
	if game != null and game.has_method("play_sfx"):
		game.call("play_sfx", "sfx_wood_break", at, 0.0)
	broken.emit(at)
	queue_free()


func _collect(n: Node, out: Array) -> void:
	for c: Node in n.get_children():
		if c is MeshInstance3D and (c as MeshInstance3D).mesh != null and (c as MeshInstance3D).visible:
			var mi: MeshInstance3D = c
			var aabb: AABB = mi.mesh.get_aabb()
			var sz: Vector3 = aabb.size * mi.global_transform.basis.get_scale()
			out.append([mi, sz, sz.x * sz.y * sz.z])
		_collect(c, out)


func _piece(root: Node, gt: Transform3D, sz: Vector3, mat: Material, at: Vector3, dir: Vector3) -> void:
	var rb := RigidBody3D.new()
	rb.collision_layer = 0          # never blocks bullets, players or AI
	rb.collision_mask = 1           # lands on the world
	rb.mass = maxf(0.5, sz.x * sz.y * sz.z * 600.0)
	var cs := CollisionShape3D.new()
	var bs := BoxShape3D.new()
	bs.size = sz.max(Vector3(0.02, 0.02, 0.02))
	cs.shape = bs
	rb.add_child(cs)
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = bs.size
	mi.mesh = bm
	mi.material_override = mat
	rb.add_child(mi)
	root.add_child(rb)
	rb.global_transform = Transform3D(gt.basis.orthonormalized(), gt.origin)
	var push: Vector3 = (gt.origin - at).normalized() * 1.5 + dir.normalized() * 2.0 + Vector3.UP * 1.2
	rb.apply_central_impulse(push * rb.mass * randf_range(0.6, 1.2))
	rb.apply_torque_impulse(Vector3(randf_range(-1, 1), randf_range(-1, 1), randf_range(-1, 1)) * rb.mass * 0.3)
	var t: SceneTreeTimer = rb.get_tree().create_timer(PIECE_LIFE)
	t.timeout.connect(func() -> void:
		if is_instance_valid(rb):
			rb.freeze = true)
