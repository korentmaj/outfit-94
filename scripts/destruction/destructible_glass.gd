class_name DestructibleGlass
extends StaticBody3D
## A glass pane (bullet-only layer 7 by default) that shatters fully on the first hit: the pane and its
## collision go, shards fly along the bullet and settle on the floor. Bullets keep flying (glass costs little).

signal shattered(at: Vector3)

const LAYER_GLASS := 64

var size: Vector3 = Vector3(1, 1, 0.02)
var broken: bool = false
var _mesh: MeshInstance3D = null


## Center-origin pane. xform: pane transform (centre). size: x width, y height, z thickness.
static func create(parent: Node, xform: Transform3D, p_size: Vector3, material: Material = null, layer: int = LAYER_GLASS) -> DestructibleGlass:
	var g := DestructibleGlass.new()
	g.name = "Glass"
	g.transform = xform
	g.size = p_size
	g.collision_layer = layer
	g.collision_mask = 0
	g.set_meta("surface", "glass")
	g.add_to_group("damageable")
	g.add_to_group("destructible")
	var cs := CollisionShape3D.new()
	var bs := BoxShape3D.new()
	bs.size = p_size
	cs.shape = bs
	g.add_child(cs)
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = p_size
	mi.mesh = bm
	if material == null:
		var m := StandardMaterial3D.new()
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		m.albedo_color = Color(0.75, 0.85, 0.9, 0.25)
		m.roughness = 0.05
		material = m
	mi.material_override = material
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	g.add_child(mi)
	g._mesh = mi
	if parent != null:
		parent.add_child(g)
	return g


## Turn an existing pane (StaticBody3D with a MeshInstance3D child, surface "glass") into a breakable one.
static func adopt(body: StaticBody3D) -> DestructibleGlass:
	var mi: MeshInstance3D = null
	var sz := Vector3(1, 1, 0.02)
	for c: Node in body.get_children():
		if c is MeshInstance3D:
			mi = c
		elif c is CollisionShape3D and (c as CollisionShape3D).shape is BoxShape3D:
			sz = ((c as CollisionShape3D).shape as BoxShape3D).size
	var mat: Material = mi.material_override if mi != null else null
	var parent: Node = body.get_parent()
	var g := create(null, body.transform, sz, mat, body.collision_layer)
	g.name = body.name
	parent.add_child(g)
	body.queue_free()
	return g


func take_damage(info: DamageInfo) -> void:
	if broken:
		return
	shatter(info.point, info.dir)


func shatter(at: Vector3, dir: Vector3) -> void:
	broken = true
	collision_layer = 0
	if _mesh != null:
		_mesh.visible = false
	var fx: DestructionFx = DestructionFx.instance()
	if fx != null:
		var area: float = size.x * size.y
		var n: int = clampi(int(area * 70.0), 16, 90)
		# shards from all over the pane, most near the impact, thrown along the bullet
		var half: int = n / 2
		fx.debris(at, dir * 0.8, "glass", half, 0.06, 2.5, 0.8)
		var steps: int = 4
		for i: int in steps:
			var p: Vector3 = global_transform * Vector3(randf_range(-0.45, 0.45) * size.x, randf_range(-0.45, 0.45) * size.y, 0)
			fx.debris(p, dir * 0.3 + Vector3.DOWN * 0.2, "glass", (n - half) / steps, 0.08, 1.2, 0.6)
	var game: Node = get_node_or_null("/root/Game")
	if game != null and game.has_method("play_sfx"):
		game.call("play_sfx", "sfx_glass_break", at, 0.0)
	shattered.emit(at)
