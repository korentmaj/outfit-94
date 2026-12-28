extends GPUParticles3D
## Cheap world-space snowfall. Follows the active camera's xz when it is outdoors;
## parks over the street in front of the windows when the camera is inside.

var level: Node3D
var park_pos := Vector3(-8.0, 0.0, 5.0)


func setup(p_level: Node3D) -> void:
	level = p_level
	amount = 3000
	lifetime = 9.0
	preprocess = 9.0
	local_coords = false
	fixed_fps = 30
	explosiveness = 0.0
	visibility_aabb = AABB(Vector3(-30, -20, -30), Vector3(60, 36, 60))
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var pm := ParticleProcessMaterial.new()
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	pm.emission_box_extents = Vector3(22, 0.5, 22)
	pm.direction = Vector3(0.15, -1, 0.05)
	pm.spread = 8.0
	pm.initial_velocity_min = 0.9
	pm.initial_velocity_max = 1.6
	pm.gravity = Vector3(0.25, -0.35, 0.1)
	pm.scale_min = 0.6
	pm.scale_max = 1.3
	pm.turbulence_enabled = false
	pm.hue_variation_min = 0.0
	process_material = pm
	var q := QuadMesh.new()
	q.size = Vector2(0.035, 0.035)
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.albedo_color = Color(0.85, 0.88, 0.95, 0.85)
	var g := GradientTexture2D.new()
	g.fill = GradientTexture2D.FILL_RADIAL
	g.fill_from = Vector2(0.5, 0.5)
	g.fill_to = Vector2(0.5, 0.0)
	var gr := Gradient.new()
	gr.colors = PackedColorArray([Color(1, 1, 1, 1), Color(1, 1, 1, 0)])
	g.gradient = gr
	g.width = 32
	g.height = 32
	m.albedo_texture = g
	q.material = m
	draw_pass_1 = q
	position = park_pos + Vector3(0, 13, 0)
	emitting = true


func _process(_delta: float) -> void:
	var cam: Camera3D = get_viewport().get_camera_3d()
	if cam == null or level == null:
		return
	var p: Vector3 = cam.global_position
	var inside: bool = level.call("is_interior", p)
	var target: Vector3 = park_pos if inside else Vector3(p.x, 0.0, p.z)
	# move the emitter in steps so particles already falling stay where they are
	var want := Vector3(target.x, 13.0, target.z)
	if global_position.distance_to(want) > 6.0:
		global_position = want
