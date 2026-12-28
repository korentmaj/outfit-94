extends Node3D
## Core test range (--map=range or when no level exists): one wall per penetration class with a target behind it.
## Wall row at z=-8, targets at z=-10. Lanes: drywall x=-6, wood x=-2, concrete x=2, car door x=6.

var player_spawn: Transform3D = Transform3D(Basis.IDENTITY, Vector3(0, 0.05, 0))
var exit_area: Area3D = null
var targets: Dictionary = {}     # lane name -> Target


class Target:
	extends StaticBody3D
	## Simple damageable mannequin (actors-layer collider).
	var health: float = 100.0
	var damage_taken: float = 0.0
	var hits: int = 0
	var pen_hits: int = 0   # hits that came through a surface (wallbang)
	var last_info: DamageInfo = null
	var _mesh: MeshInstance3D
	var _flash: float = 0.0

	func _ready() -> void:
		add_to_group("damageable")
		collision_layer = 4
		collision_mask = 0
		set_meta("surface", "flesh")
		var cs := CollisionShape3D.new()
		var cap := CapsuleShape3D.new()
		cap.radius = 0.28
		cap.height = 1.8
		cs.shape = cap
		cs.position.y = 0.9
		add_child(cs)
		_mesh = MeshInstance3D.new()
		var cm := CapsuleMesh.new()
		cm.radius = 0.28
		cm.height = 1.8
		_mesh.mesh = cm
		_mesh.position.y = 0.9
		var m := StandardMaterial3D.new()
		m.albedo_color = Color(0.55, 0.45, 0.35)
		m.roughness = 0.8
		_mesh.material_override = m
		add_child(_mesh)
		var head := MeshInstance3D.new()
		var sm := SphereMesh.new()
		sm.radius = 0.14
		sm.height = 0.28
		head.mesh = sm
		head.position.y = 1.62
		head.material_override = m
		add_child(head)

	func get_head_height() -> float:
		return global_position.y + 1.5

	func get_eye_position() -> Vector3:
		return global_position + Vector3(0, 1.6, 0)

	func take_damage(info: DamageInfo) -> void:
		damage_taken += info.amount
		hits += 1
		if info.penetrated:
			pen_hits += 1
		last_info = info
		health -= info.amount
		_flash = 0.15
		if health <= 0.0:
			health = 100.0   # range targets reset

	func reset() -> void:
		health = 100.0
		damage_taken = 0.0
		hits = 0
		pen_hits = 0
		last_info = null

	func _process(delta: float) -> void:
		if _flash > 0.0:
			_flash -= delta
			(_mesh.material_override as StandardMaterial3D).albedo_color = Color(0.8, 0.2, 0.15) if _flash > 0.0 else Color(0.55, 0.45, 0.35)


func build() -> void:
	name = "TestRange"
	# floor
	_static_box("Floor", Vector3(60, 0.4, 60), Vector3(0, -0.2, -10), "concrete", Assets.material("concrete_floor"))
	# back stop
	_static_box("Backstop", Vector3(40, 6, 1), Vector3(0, 3, -22), "brick", Assets.material("brick"))
	# penetration lane walls
	_static_box("Drywall", Vector3(2.4, 2.6, 0.12), Vector3(-6, 1.3, -8), "drywall", Assets.material("drywall"))
	_static_box("Wood", Vector3(2.4, 2.6, 0.05), Vector3(-2, 1.3, -8), "wood", Assets.material("wood_planks"))
	_static_box("Concrete", Vector3(2.4, 2.6, 0.25), Vector3(2, 1.3, -8), "concrete", Assets.material("concrete"))
	_static_box("CarDoor", Vector3(1.6, 1.1, 0.1), Vector3(6, 0.75, -8), "car_body", Assets.material("car_paint"))
	_static_box("Glass", Vector3(1.6, 1.2, 0.01), Vector3(10, 1.4, -8), "glass", Assets.material("glass"))
	# side cover pieces to test lean / crouch
	_static_box("LowCover", Vector3(2.0, 1.0, 0.6), Vector3(-3, 0.5, -3), "wood", Assets.material("wood_crate"))
	_static_box("Pillar", Vector3(0.6, 3.0, 0.6), Vector3(2.5, 1.5, -2), "concrete", Assets.material("concrete"))
	# targets
	var lanes := {"drywall": -6.0, "wood": -2.0, "concrete": 2.0, "car": 6.0, "glass": 10.0, "open": -10.0}
	for k in lanes:
		var t := Target.new()
		t.name = "Target_" + str(k)
		add_child(t)
		t.position = Vector3(float(lanes[k]), 0.0, -10.0)
		targets[k] = t
	# light + environment
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-48, -35, 0)
	sun.light_energy = 1.4
	sun.shadow_enabled = true
	add_child(sun)
	var fill := OmniLight3D.new()
	fill.position = Vector3(0, 3, 1)
	fill.omni_range = 8.0
	fill.light_energy = 0.6
	add_child(fill)


func ensure_environment() -> void:
	var we := WorldEnvironment.new()
	var env := Environment.new()
	var sky := Sky.new()
	var mat := ProceduralSkyMaterial.new()
	mat.sky_top_color = Color(0.32, 0.4, 0.52)
	mat.sky_horizon_color = Color(0.7, 0.72, 0.75)
	mat.ground_horizon_color = Color(0.5, 0.5, 0.5)
	sky.sky_material = mat
	env.background_mode = Environment.BG_SKY
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.ssao_enabled = true
	env.glow_enabled = true
	we.environment = env
	add_child(we)


func _static_box(n: String, size: Vector3, pos: Vector3, surface: String, mat: Material) -> StaticBody3D:
	var sb := StaticBody3D.new()
	sb.name = n
	sb.collision_layer = 1
	sb.set_meta("surface", surface)
	var cs := CollisionShape3D.new()
	var bs := BoxShape3D.new()
	bs.size = size
	cs.shape = bs
	sb.add_child(cs)
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = size
	mi.mesh = bm
	mi.material_override = mat
	sb.add_child(mi)
	sb.position = pos
	add_child(sb)
	return sb
