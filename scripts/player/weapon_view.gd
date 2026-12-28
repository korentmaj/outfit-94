extends Node3D
## First-person view model under the player camera: guns (glb or procedural), arms, procedural animation,
## muzzle flash and shell ejection. Meshes render on layer 20 with a depth-compressed shader so they never
## clip into walls. Gun-local space: sight line is the local Z axis at x=0,y=0, rear sight at z=0, muzzle at -Z.

const VM_LAYER: int = 1 << 19
const MAX_SHELLS := 40
## Real Sketchfab viewmodels (hands + gun + clips, origin = camera eye, looking -Z; see assets/sketchfab/guns/README.md).
## Used when the file exists (and not --proc_guns); the procedural / gun-only builders stay as the fallback.
const VM_DIR := "res://assets/sketchfab/guns/"
const VM_FOV := 54.0          # vertical FOV the viewmodels were framed for (README: VM_FOV_HIP); fixed per material
const VM_Z_CLIP := 0.3        # BaseMaterial3D.z_clip_scale: pulls the gun towards the eye so it never clips into walls
const VM_LOOPS: Array[String] = ["idle", "sprint"]

const VM_SHADER := """
shader_type spatial;
render_mode cull_back;
uniform vec4 albedo : source_color = vec4(1.0);
uniform sampler2D albedo_tex : source_color, filter_linear_mipmap_anisotropic, hint_default_white;
uniform sampler2D normal_tex : hint_normal, filter_linear_mipmap_anisotropic;
uniform bool use_normal = false;
uniform float roughness = 0.5;
uniform float metallic = 0.0;
uniform float specular = 0.5;
uniform float grain = 0.0;
uniform vec4 emission : source_color = vec4(0.0, 0.0, 0.0, 1.0);
varying vec3 lp;
void vertex() {
	lp = VERTEX;
	POSITION = PROJECTION_MATRIX * MODELVIEW_MATRIX * vec4(VERTEX, 1.0);
	POSITION.z = mix(POSITION.z, POSITION.w, 0.94);
}
float h(vec3 p) { return fract(sin(dot(p, vec3(12.9898, 78.233, 37.719))) * 43758.5453); }
void fragment() {
	vec4 c = albedo * texture(albedo_tex, UV);
	float g = 1.0;
	if (grain > 0.0) {
		float s = sin(lp.z * 900.0 + sin(lp.y * 260.0) * 2.5 + sin(lp.x * 300.0)) * 0.5 + 0.5;
		g = mix(1.0 - grain, 1.0 + grain * 0.5, s);
	}
	ALBEDO = c.rgb * g;
	ROUGHNESS = roughness * mix(0.9, 1.1, h(floor(lp * 400.0)));
	METALLIC = metallic;
	SPECULAR = specular;
	EMISSION = emission.rgb;
	if (use_normal) { NORMAL_MAP = texture(normal_tex, UV).rgb; }
}
"""

# poses per weapon: hip position, ADS position (gun root in camera space), hip yaw/pitch/roll (deg)
const POSES := {
	"tommy": {"hip": Vector3(0.135, -0.118, -0.3), "ads": Vector3(0.0, 0.0, -0.215), "hip_rot": Vector3(1.0, 4.5, -3.0),
		"sprint_pos": Vector3(-0.02, -0.05, 0.03), "sprint_rot": Vector3(-10.0, 42.0, 14.0), "kick_z": 0.75, "kick_p": 70.0},
	"m1911": {"hip": Vector3(0.12, -0.125, -0.38), "ads": Vector3(0.0, 0.0, -0.47), "hip_rot": Vector3(0.0, 5.0, -2.0),
		"sprint_pos": Vector3(0.0, -0.09, 0.04), "sprint_rot": Vector3(-35.0, 18.0, 8.0), "kick_z": 0.7, "kick_p": 180.0},
}

# Sketchfab viewmodels: extra camera-space offset at the hip only (fades out with ADS, so the sights stay centred).
# Tommy at the hip filled ~30 % of the screen; pushed down/right/back to ~20-25 % (vm_shots prints the cover).
const VM_HIP_OFFSET := {"tommy": Vector3(0.025, -0.03, -0.06)}

var player: Node = null
var controller: Node = null
var pivot: Node3D
var guns: Dictionary = {}      # id -> Dictionary parts
var gun_id: String = ""
var ads_t: float = 0.0
var sprint_t: float = 0.0
var switch_amt: float = 0.0
var kick_pos: float = 0.0
var kick_pos_v: float = 0.0
var kick_rot: float = 0.0
var kick_rot_v: float = 0.0
var kick_roll: float = 0.0
var sway: Vector2 = Vector2.ZERO
var sway_v: Vector2 = Vector2.ZERO
var reload_on: bool = false
var reload_empty: bool = false
var reload_t: float = 0.0
var reload_dur: float = 1.0
var _cues: Dictionary = {}
var _flash_t: float = 0.0
var _flash: Node3D
var _flash_light: OmniLight3D
var _flash_mesh: MeshInstance3D
var _shells: Array[RigidBody3D] = []
var _shell_t: Array[float] = []
var _shell_snd: Array[bool] = []
var _shell_i: int = 0
var _clock: float = 0.0
var _shader: Shader
var _mats: Dictionary = {}
var _reload_snd: AudioStreamPlayer3D = null
var _vm_state: String = ""
var _last_clink: float = -10.0


func setup(p: Node, c: Node) -> void:
	player = p
	controller = c


func _ready() -> void:
	_shader = Shader.new()
	_shader.code = VM_SHADER
	pivot = Node3D.new()
	pivot.name = "Pivot"
	add_child(pivot)
	# Every gun in normal play is the Sketchfab viewmodel (hands + sleeves + gun, one fixed camera-eye transform).
	# The procedural box guns with capsule arms are a dev fallback only: --proc_guns, or a missing glb (error).
	for id: String in ["tommy", "m1911", "r870"]:
		if ResourceLoader.exists(VM_DIR + id + "_vm.glb") and not Game.args.has("proc_guns"):
			_build_vm(id)
		elif id != "r870":
			if not Game.args.has("proc_guns"):
				push_error("WeaponView: %s_vm.glb missing, procedural fallback" % id)
			_build_gun(id)
	_build_flash()


# ---------------------------------------------------------------- materials / mesh helpers
func _mat(key: String, col: Color, rough: float, metal: float, grain: float = 0.0) -> ShaderMaterial:
	if _mats.has(key):
		return _mats[key]
	var m := ShaderMaterial.new()
	m.shader = _shader
	m.set_shader_parameter("albedo", col)
	m.set_shader_parameter("roughness", rough)
	m.set_shader_parameter("metallic", metal)
	m.set_shader_parameter("grain", grain)
	_mats[key] = m
	return m


func _steel() -> ShaderMaterial:
	return _mat("steel", Color(0.075, 0.078, 0.085), 0.32, 0.85)


func _steel_dark() -> ShaderMaterial:
	return _mat("steel_dark", Color(0.035, 0.035, 0.04), 0.45, 0.7)


func _wood() -> ShaderMaterial:
	return _mat("wood", Color(0.34, 0.15, 0.06), 0.42, 0.0, 0.22)


func _sleeve() -> ShaderMaterial:
	return _mat("sleeve", Color(0.055, 0.055, 0.065), 0.95, 0.0, 0.05)


func _cuff() -> ShaderMaterial:
	return _mat("cuff", Color(0.82, 0.8, 0.75), 0.8, 0.0)


func _skin() -> ShaderMaterial:
	return _mat("glove", Color(0.11, 0.065, 0.04), 0.48, 0.0)


func _setup_mi(mi: MeshInstance3D) -> void:
	mi.layers = VM_LAYER
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.extra_cull_margin = 0.5


func _box(parent: Node3D, size: Vector3, pos: Vector3, rot_deg: Vector3, mat: Material) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var b := BoxMesh.new()
	b.size = size
	mi.mesh = b
	mi.position = pos
	mi.rotation_degrees = rot_deg
	mi.material_override = mat
	_setup_mi(mi)
	parent.add_child(mi)
	return mi


## Cylinder along the local Z axis (barrels).
func _cyl_z(parent: Node3D, r: float, length: float, pos: Vector3, mat: Material, sides: int = 18, r2: float = -1.0) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var c := CylinderMesh.new()
	c.top_radius = r
	c.bottom_radius = r if r2 < 0.0 else r2
	c.height = length
	c.radial_segments = sides
	c.rings = 1
	mi.mesh = c
	mi.position = pos
	mi.rotation_degrees = Vector3(90, 0, 0)
	mi.material_override = mat
	_setup_mi(mi)
	parent.add_child(mi)
	return mi


## Cylinder along the local X axis (drum).
func _cyl_x(parent: Node3D, r: float, length: float, pos: Vector3, mat: Material, sides: int = 28) -> MeshInstance3D:
	var mi := _cyl_z(parent, r, length, pos, mat, sides)
	mi.rotation_degrees = Vector3(0, 0, 90)
	return mi


## Capsule between two points (limbs).
func _limb(parent: Node3D, a: Vector3, b: Vector3, r: float, mat: Material) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var c := CapsuleMesh.new()
	c.radius = r
	c.height = a.distance_to(b) + r * 2.0
	c.radial_segments = 14
	c.rings = 4
	mi.mesh = c
	var y: Vector3 = (b - a).normalized()
	var ref: Vector3 = Vector3.FORWARD if absf(y.dot(Vector3.FORWARD)) < 0.9 else Vector3.RIGHT
	var x: Vector3 = y.cross(ref).normalized()
	var z: Vector3 = x.cross(y).normalized()
	mi.transform = Transform3D(Basis(x, y, z), (a + b) * 0.5)
	mi.material_override = mat
	_setup_mi(mi)
	parent.add_child(mi)
	return mi


## Forearm (sleeve + cuff) from elbow to wrist, and a fist at the wrist.
func _arm(parent: Node3D, elbow: Vector3, hand: Vector3, fist_axis: Vector3) -> Node3D:
	var arm := Node3D.new()
	parent.add_child(arm)
	var wrist: Vector3 = hand + (elbow - hand).normalized() * 0.07
	_limb(arm, elbow, wrist + (elbow - wrist).normalized() * 0.02, 0.043, _sleeve())
	_limb(arm, wrist + (elbow - wrist).normalized() * 0.03, wrist, 0.036, _cuff())
	# fist: palm block around the grip + finger roll
	var fist := Node3D.new()
	fist.position = hand
	arm.add_child(fist)
	var up: Vector3 = fist_axis.normalized()
	var toward_elbow: Vector3 = (elbow - hand).normalized()
	_limb(fist, -up * 0.032 + toward_elbow * 0.012, up * 0.032 + toward_elbow * 0.012, 0.024, _skin())
	_limb(fist, -up * 0.028 - toward_elbow * 0.02, up * 0.028 - toward_elbow * 0.02, 0.014, _skin())
	_limb(fist, up * 0.036 + toward_elbow * 0.008, up * 0.04 - toward_elbow * 0.028, 0.01, _skin())
	_limb(fist, toward_elbow * 0.01, wrist - hand, 0.027, _skin())
	return arm


# ---------------------------------------------------------------- gun construction
func _build_gun(id: String) -> void:
	var root := Node3D.new()
	root.name = id
	root.visible = false
	pivot.add_child(root)
	var parts: Dictionary = {"root": root}
	var glb_id: String = "gun_" + id
	if Assets.has_model(glb_id) and not Game.args.has("proc_guns"):
		_build_glb(root, glb_id, id, parts)
	elif id == "tommy":
		_build_tommy(root, parts)
	else:
		_build_1911(root, parts)
	# markers
	for k in ["mag", "bolt"]:
		if parts.has(k):
			var n: Node3D = parts[k]
			parts[k + "_rest"] = n.transform
	guns[id] = parts


## Sketchfab viewmodel: the glb root is the camera eye, so it sits at the identity under the pivot. The clips carry
## the hip / ADS / sprint / reload poses; the pivot only adds sway, bob, kick, lean and the switch dip on top.
func _build_vm(id: String) -> void:
	var root := Node3D.new()
	root.name = id
	root.visible = false
	pivot.add_child(root)
	var inst: Node3D = (load(VM_DIR + id + "_vm.glb") as PackedScene).instantiate()
	root.add_child(inst)
	var parts: Dictionary = {"root": root, "vm": true, "kind": "pistol" if id == "m1911" else "rifle"}
	var ap: AnimationPlayer = inst.find_child("AnimationPlayer", true, false) as AnimationPlayer
	if ap != null:
		for clip: String in VM_LOOPS:
			if ap.has_animation(clip):
				ap.get_animation(clip).loop_mode = Animation.LOOP_LINEAR
		ap.playback_default_blend_time = 0.1
		parts["ap"] = ap
	for k: String in ["muzzle", "sight_rear", "sight_front", "stock", "bolt", "slide", "pump"]:
		var n: Node = inst.find_child(k, true, false)
		if n is Node3D:
			parts["n_" + k] = n
	if parts.has("n_stock"):
		parts["stock"] = [parts["n_stock"]]
	var meshes: Array[MeshInstance3D] = []
	_collect_meshes(inst, meshes)
	var done: Dictionary = {}
	for mi: MeshInstance3D in meshes:
		_setup_mi(mi)
		if mi.mesh == null:
			continue
		for i: int in mi.mesh.get_surface_count():
			var src: Material = mi.get_active_material(i)
			if not (src is BaseMaterial3D):
				continue
			if not done.has(src):
				var m: BaseMaterial3D = (src as BaseMaterial3D).duplicate()
				m.use_z_clip_scale = true
				m.z_clip_scale = VM_Z_CLIP
				m.use_fov_override = true
				m.fov_override = VM_FOV
				done[src] = m
			mi.set_surface_override_material(i, done[src])
	parts["muzzle"] = Vector3(0, -0.03, -0.6)   # only a fallback; VM muzzle comes from the node
	guns[id] = parts


## A point in camera space as the viewmodel shows it: the VM renders with its own FOV (VM_FOV), the world camera
## with another, so off-axis points must be pushed out by tan(cam/2) / tan(vm/2) to line up on screen (muzzle
## flash, shells). Points on the sight axis are unchanged, so ADS stays centred at every FOV.
func _vm_screen_match(n: Node3D) -> Vector3:
	var local: Vector3 = global_transform.affine_inverse() * n.global_position
	var cam: Camera3D = get_parent() as Camera3D
	if cam != null:
		var r: float = tan(deg_to_rad(cam.fov) * 0.5) / tan(deg_to_rad(VM_FOV) * 0.5)
		local.x *= r
		local.y *= r
	return local


func _build_tommy(root: Node3D, parts: Dictionary) -> void:
	var st := _steel()
	var dk := _steel_dark()
	var wd := _wood()
	var sights: Node3D = root
	# everything but the sights sits 2 cm under the sight line (tall Lyman-style rear sight, raised front blade)
	var body := Node3D.new()
	body.name = "Body"
	body.position.y = -0.02
	root.add_child(body)
	root = body
	# receiver
	_box(root, Vector3(0.038, 0.05, 0.27), Vector3(0, -0.033, -0.09), Vector3.ZERO, st)
	_cyl_z(root, 0.0185, 0.27, Vector3(0, -0.026, -0.09), st, 20)
	_box(root, Vector3(0.03, 0.018, 0.2), Vector3(0, -0.064, -0.06), Vector3.ZERO, st)     # lower / trigger frame
	_box(root, Vector3(0.004, 0.012, 0.09), Vector3(0.0195, -0.028, -0.05), Vector3.ZERO, dk)  # cocking slot (right)
	# rear sight: base + two ears (notch at x=0, top flush with y=0)
	_box(sights, Vector3(0.028, 0.012, 0.03), Vector3(0, -0.022, 0.005), Vector3.ZERO, st)
	_box(sights, Vector3(0.007, 0.019, 0.008), Vector3(-0.0075, -0.0085, 0.008), Vector3.ZERO, st)
	_box(sights, Vector3(0.007, 0.019, 0.008), Vector3(0.0075, -0.0085, 0.008), Vector3.ZERO, st)
	_box(sights, Vector3(0.022, 0.006, 0.006), Vector3(0, -0.015, 0.008), Vector3.ZERO, st)
	# barrel, cooling fins, compensator, front sight
	_cyl_z(root, 0.0095, 0.3, Vector3(0, -0.028, -0.37), st, 16)
	_cyl_z(root, 0.0125, 0.14, Vector3(0, -0.028, -0.305), st, 16)
	for i in 12:
		_cyl_z(root, 0.0195, 0.0035, Vector3(0, -0.028, -0.242 - i * 0.0115), st, 20)
	_cyl_z(root, 0.0145, 0.06, Vector3(0, -0.028, -0.545), st, 18)
	for i in 3:
		_box(root, Vector3(0.016, 0.004, 0.006), Vector3(0, -0.0145, -0.53 - i * 0.012), Vector3.ZERO, dk)
	_cyl_z(root, 0.0075, 0.004, Vector3(0, -0.028, -0.5755), dk, 14)
	_box(sights, Vector3(0.0032, 0.024, 0.01), Vector3(0, -0.012, -0.545), Vector3.ZERO, st)
	_box(sights, Vector3(0.012, 0.012, 0.03), Vector3(0, -0.03, -0.545), Vector3.ZERO, st)
	# vertical foregrip
	_box(root, Vector3(0.022, 0.02, 0.05), Vector3(0, -0.047, -0.31), Vector3.ZERO, st)
	var fg := _cyl_z(root, 0.019, 0.1, Vector3(0, -0.1, -0.312), wd, 16, 0.016)
	fg.rotation_degrees = Vector3(-8, 0, 0)
	for i in 3:
		var ring := _cyl_z(root, 0.0195, 0.006, Vector3(0, -0.075 - i * 0.022, -0.31 - i * 0.003), wd, 16)
		ring.rotation_degrees = Vector3(-8, 0, 0)
	# trigger guard + trigger
	var tg := MeshInstance3D.new()
	var tor := TorusMesh.new()
	tor.inner_radius = 0.016
	tor.outer_radius = 0.021
	tor.rings = 16
	tor.ring_segments = 8
	tg.mesh = tor
	tg.position = Vector3(0, -0.08, 0.002)
	tg.rotation_degrees = Vector3(0, 0, 90)
	tg.scale = Vector3(1, 1, 1.25)
	tg.material_override = st
	_setup_mi(tg)
	root.add_child(tg)
	_box(root, Vector3(0.005, 0.018, 0.006), Vector3(0, -0.078, 0.0), Vector3(-15, 0, 0), dk)
	# pistol grip (walnut)
	_box(root, Vector3(0.032, 0.1, 0.044), Vector3(0, -0.115, 0.048), Vector3(-20, 0, 0), wd)
	# stock: tang + wood
	# (the stock is hidden at full ADS: the cheek sits on it and it would only fill the lower screen)
	parts["stock"] = [
		_box(root, Vector3(0.03, 0.03, 0.06), Vector3(0, -0.04, 0.06), Vector3.ZERO, st),
		_box(root, Vector3(0.034, 0.058, 0.3), Vector3(0, -0.062, 0.235), Vector3(7, 0, 0), wd),
		_box(root, Vector3(0.033, 0.05, 0.22), Vector3(0, -0.1, 0.3), Vector3(16, 0, 0), wd),
		_box(root, Vector3(0.037, 0.13, 0.012), Vector3(0, -0.105, 0.385), Vector3(6, 0, 0), dk),
	]
	# 50-round drum (mag) with feed throat, hub and winding key
	var mag := Node3D.new()
	mag.name = "Drum"
	mag.position = Vector3(0, -0.155, -0.125)
	root.add_child(mag)
	_cyl_x(mag, 0.084, 0.044, Vector3.ZERO, _mat("drum", Color(0.06, 0.062, 0.066), 0.4, 0.8), 36)
	_cyl_x(mag, 0.086, 0.012, Vector3(0.0, 0.0, 0.0), st, 36)
	_cyl_x(mag, 0.024, 0.052, Vector3.ZERO, dk, 16)
	_box(mag, Vector3(0.006, 0.03, 0.008), Vector3(0.027, 0.0, 0.0), Vector3.ZERO, st)
	_box(mag, Vector3(0.026, 0.04, 0.045), Vector3(0, 0.08, 0.0), Vector3.ZERO, st)
	parts["mag"] = mag
	# cocking knob (right side), moves on bolt pull
	var bolt := Node3D.new()
	bolt.name = "Bolt"
	bolt.position = Vector3(0.024, -0.025, -0.075)
	root.add_child(bolt)
	var knob := _cyl_x(bolt, 0.0065, 0.016, Vector3(0.004, 0, 0), st, 12)
	knob.scale = Vector3(1, 1, 1)
	_box(bolt, Vector3(0.006, 0.01, 0.014), Vector3(0.012, 0.003, 0), Vector3.ZERO, st)
	parts["bolt"] = bolt
	parts["muzzle"] = Vector3(0, -0.048, -0.58)
	parts["port"] = Vector3(0.022, -0.04, -0.03)
	# arms: right hand on the pistol grip, left hand on the foregrip
	parts["arm_r"] = _arm(root, Vector3(0.16, -0.3, 0.33), Vector3(0.0, -0.11, 0.045), Vector3(0, 1, -0.35))
	parts["arm_l"] = _arm(root, Vector3(-0.2, -0.33, -0.05), Vector3(0.0, -0.105, -0.312), Vector3(0, 1, 0.15))
	parts["arm_l_rest"] = (parts["arm_l"] as Node3D).transform
	root = sights
	parts["kind"] = "rifle"


func _build_1911(root: Node3D, parts: Dictionary) -> void:
	var st := _steel()
	var dk := _steel_dark()
	var wd := _wood()
	# slide (moves back on fire / locks back on empty)
	var slide := Node3D.new()
	slide.name = "Slide"
	root.add_child(slide)
	_box(slide, Vector3(0.029, 0.029, 0.215), Vector3(0, -0.021, -0.096), Vector3.ZERO, st)
	for i in 6:
		_box(slide, Vector3(0.0305, 0.02, 0.003), Vector3(0, -0.022, -0.0 - i * 0.007 + 0.005), Vector3.ZERO, dk)
	_box(slide, Vector3(0.004, 0.012, 0.05), Vector3(0.0135, -0.016, -0.06), Vector3.ZERO, dk)   # ejection port
	# sights: rear notch (top flush with y=0), front blade
	_box(slide, Vector3(0.007, 0.009, 0.008), Vector3(-0.0072, -0.0045, 0.006), Vector3.ZERO, st)
	_box(slide, Vector3(0.007, 0.009, 0.008), Vector3(0.0072, -0.0045, 0.006), Vector3.ZERO, st)
	_box(slide, Vector3(0.0028, 0.009, 0.008), Vector3(0, -0.0045, -0.19), Vector3.ZERO, st)
	parts["bolt"] = slide
	# barrel bushing + bore
	_cyl_z(root, 0.0105, 0.012, Vector3(0, -0.024, -0.2), st, 16)
	_cyl_z(root, 0.0055, 0.014, Vector3(0, -0.024, -0.2), _mat("bore", Color(0.0, 0.0, 0.0), 1.0, 0.0), 12)
	# frame, dust cover, trigger guard, hammer
	_box(root, Vector3(0.027, 0.016, 0.185), Vector3(0, -0.043, -0.09), Vector3.ZERO, st)
	_box(root, Vector3(0.005, 0.01, 0.022), Vector3(0, -0.003, 0.022), Vector3(-25, 0, 0), st)
	var tg := MeshInstance3D.new()
	var tor := TorusMesh.new()
	tor.inner_radius = 0.016
	tor.outer_radius = 0.0205
	tor.rings = 16
	tor.ring_segments = 8
	tg.mesh = tor
	tg.position = Vector3(0, -0.061, -0.035)
	tg.rotation_degrees = Vector3(0, 0, 90)
	tg.scale = Vector3(1, 1, 1.2)
	tg.material_override = st
	_setup_mi(tg)
	root.add_child(tg)
	_box(root, Vector3(0.005, 0.016, 0.006), Vector3(0, -0.06, -0.028), Vector3(-10, 0, 0), dk)
	# grip: frame + walnut panels
	_box(root, Vector3(0.026, 0.11, 0.05), Vector3(0, -0.1, 0.018), Vector3(-17, 0, 0), st)
	_box(root, Vector3(0.033, 0.075, 0.04), Vector3(0, -0.098, 0.016), Vector3(-17, 0, 0), wd)
	# magazine (drops along the grip axis)
	var mag := Node3D.new()
	mag.name = "Mag"
	mag.position = Vector3(0, -0.1, 0.018)
	mag.rotation_degrees = Vector3(-17, 0, 0)
	root.add_child(mag)
	_box(mag, Vector3(0.022, 0.1, 0.034), Vector3(0, 0.0, 0.0), Vector3.ZERO, dk)
	_box(mag, Vector3(0.028, 0.008, 0.048), Vector3(0, -0.058, 0.0), Vector3.ZERO, st)
	parts["mag"] = mag
	parts["muzzle"] = Vector3(0, -0.024, -0.21)
	parts["port"] = Vector3(0.016, -0.014, -0.06)
	# two-handed grip
	parts["arm_r"] = _arm(root, Vector3(0.1, -0.32, 0.32), Vector3(0.004, -0.105, 0.03), Vector3(0, 1, -0.3))
	parts["arm_l"] = _arm(root, Vector3(-0.2, -0.36, 0.3), Vector3(-0.028, -0.118, 0.022), Vector3(0.45, 1, -0.3))
	parts["arm_l_rest"] = (parts["arm_l"] as Node3D).transform
	parts["kind"] = "pistol"


## Imported model: fit its longest axis to the expected length, barrel to -Z, top of the AABB onto the sight line.
## Optional manifest override: {"viewmodels": {"gun_tommy": {"rot_deg": [x,y,z], "scale": s, "offset": [x,y,z]}}}
func _build_glb(root: Node3D, glb_id: String, id: String, parts: Dictionary) -> void:
	var m: Node3D = Assets.model(glb_id)
	var holder := Node3D.new()
	root.add_child(holder)
	holder.add_child(m)
	var meshes: Array[MeshInstance3D] = []
	_collect_meshes(m, meshes)
	var cfg: Dictionary = {}
	var vmd: Variant = Assets.manifest().get("viewmodels", {})
	if vmd is Dictionary and (vmd as Dictionary).get(glb_id) is Dictionary:
		cfg = (vmd as Dictionary)[glb_id]
	if cfg.has("rot_deg"):
		var r: Array = cfg["rot_deg"]
		m.rotation_degrees = Vector3(float(r[0]), float(r[1]), float(r[2]))
	else:
		m.rotation_degrees = Vector3(0, 180, 0)   # glTF forward is +Z
	var aabb: AABB = _aabb_of(meshes, holder)
	var length_target: float = 0.86 if id == "tommy" else 0.215
	var longest: float = maxf(aabb.size.z, maxf(aabb.size.x, aabb.size.y))
	var s: float = float(cfg.get("scale", length_target / maxf(longest, 0.001)))
	holder.scale = Vector3.ONE * s
	aabb = _aabb_of(meshes, root)
	var off: Vector3 = Vector3(-aabb.get_center().x, -aabb.end.y + 0.002, -aabb.end.z + (0.38 if id == "tommy" else 0.03))
	if cfg.has("offset"):
		var o: Array = cfg["offset"]
		off = Vector3(float(o[0]), float(o[1]), float(o[2]))
	holder.position = off
	for mi in meshes:
		_setup_mi(mi)
		_convert_materials(mi)
	aabb = _aabb_of(meshes, root)
	parts["muzzle"] = Vector3(0, -0.025, aabb.position.z)
	parts["port"] = Vector3(0.02, -0.02, -0.05)
	if id == "tommy":
		parts["arm_r"] = _arm(root, Vector3(0.16, -0.3, 0.33), Vector3(0.0, -0.11, 0.045), Vector3(0, 1, -0.35))
		parts["arm_l"] = _arm(root, Vector3(-0.2, -0.33, -0.05), Vector3(0.0, -0.1, -0.31), Vector3(0, 1, 0.15))
		parts["kind"] = "rifle"
	else:
		parts["arm_r"] = _arm(root, Vector3(0.12, -0.3, 0.3), Vector3(0.004, -0.1, 0.022), Vector3(0, 1, -0.3))
		parts["arm_l"] = _arm(root, Vector3(-0.15, -0.32, 0.26), Vector3(-0.022, -0.112, 0.0), Vector3(0.2, 1, -0.3))
		parts["kind"] = "pistol"
	parts["arm_l_rest"] = (parts["arm_l"] as Node3D).transform


func _collect_meshes(n: Node, out: Array[MeshInstance3D]) -> void:
	if n is MeshInstance3D:
		out.append(n)
	for c in n.get_children():
		_collect_meshes(c, out)


func _aabb_of(meshes: Array[MeshInstance3D], space: Node3D) -> AABB:
	var first: bool = true
	var total := AABB()
	for mi in meshes:
		if mi.mesh == null:
			continue
		var a: AABB = _rel_xf(mi, space) * mi.mesh.get_aabb()
		if first:
			total = a
			first = false
		else:
			total = total.merge(a)
	return total


## Transform of node n relative to ancestor `space` (works before entering the tree).
func _rel_xf(n: Node3D, space: Node3D) -> Transform3D:
	var xf: Transform3D = Transform3D.IDENTITY
	var cur: Node = n
	while cur != null and cur != space:
		if cur is Node3D:
			xf = (cur as Node3D).transform * xf
		cur = cur.get_parent()
	return xf


func _convert_materials(mi: MeshInstance3D) -> void:
	if mi.mesh == null:
		return
	for i in mi.mesh.get_surface_count():
		var src: Material = mi.get_active_material(i)
		var m := ShaderMaterial.new()
		m.shader = _shader
		if src is BaseMaterial3D:
			var b: BaseMaterial3D = src
			m.set_shader_parameter("albedo", b.albedo_color)
			if b.albedo_texture != null:
				m.set_shader_parameter("albedo_tex", b.albedo_texture)
			if b.normal_enabled and b.normal_texture != null:
				m.set_shader_parameter("normal_tex", b.normal_texture)
				m.set_shader_parameter("use_normal", true)
			m.set_shader_parameter("roughness", b.roughness)
			m.set_shader_parameter("metallic", b.metallic)
		else:
			m.set_shader_parameter("albedo", Color(0.1, 0.1, 0.1))
		mi.set_surface_override_material(i, m)


func _build_flash() -> void:
	_flash = Node3D.new()
	_flash.name = "MuzzleFlash"
	_flash.visible = false
	pivot.add_child(_flash)
	_flash_light = OmniLight3D.new()
	_flash_light.light_color = Color(1.0, 0.72, 0.38)
	_flash_light.light_energy = 3.5
	_flash_light.omni_range = 6.0
	_flash_light.shadow_enabled = false
	_flash_light.position = Vector3(0, 0.05, -0.05)
	_flash.add_child(_flash_light)
	var tex: ImageTexture = _flash_texture()
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.no_depth_test = true
	mat.albedo_texture = tex
	mat.albedo_color = Color(1.0, 0.75, 0.45)
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mat.render_priority = 10
	var star := QuadMesh.new()
	star.size = Vector2(0.16, 0.16)
	_flash_mesh = MeshInstance3D.new()
	_flash_mesh.mesh = star
	_flash_mesh.material_override = mat
	_setup_mi(_flash_mesh)
	_flash.add_child(_flash_mesh)
	# two crossed side plumes along the barrel axis
	var side := QuadMesh.new()
	side.size = Vector2(0.09, 0.2)
	for k in 2:
		var p := MeshInstance3D.new()
		p.mesh = side
		p.material_override = mat
		p.position = Vector3(0, 0, -0.08)
		p.rotation_degrees = Vector3(90, 0, 90 * k)
		_setup_mi(p)
		_flash.add_child(p)


func _flash_texture() -> ImageTexture:
	var n := 64
	var img := Image.create(n, n, false, Image.FORMAT_RGBA8)
	var c := Vector2(n * 0.5, n * 0.5)
	for y in n:
		for x in n:
			var v: Vector2 = Vector2(x + 0.5, y + 0.5) - c
			var d: float = v.length() / (n * 0.5)
			var ang: float = v.angle()
			var spikes: float = pow(absf(cos(ang * 3.0)), 6.0) * 0.7 + pow(absf(cos(ang * 5.0 + 0.4)), 12.0) * 0.4
			var a: float = clampf((1.0 - d / (0.35 + spikes * 0.65)), 0.0, 1.0)
			a = a * a
			var core: float = clampf(1.0 - d * 3.0, 0.0, 1.0)
			img.set_pixel(x, y, Color(1.0, 0.85 + core * 0.15, 0.6 + core * 0.4, clampf(a + core, 0.0, 1.0)))
	img.generate_mipmaps()
	return ImageTexture.create_from_image(img)


# ---------------------------------------------------------------- API used by the controller
func set_weapon(id: String) -> void:
	if id == "shotgun":
		id = "r870"   # WeaponData id -> viewmodel id
	gun_id = id if guns.has(id) else ""
	for k in guns:
		var parts: Dictionary = guns[k]
		(parts["root"] as Node3D).visible = k == id
	reload_on = false
	_reset_parts()
	var p: Dictionary = guns.get(id, {})
	if p.has("muzzle"):
		_flash.position = p["muzzle"]
	_vm_state = ""
	if p.has("ap"):
		_vm_play(p, "idle", 0.0)


func set_switch(amount: float) -> void:
	switch_amt = clampf(amount, 0.0, 1.0)


func start_reload(empty: bool, duration: float) -> void:
	reload_on = true
	reload_empty = empty
	reload_t = 0.0
	reload_dur = maxf(duration, 0.1)
	_cues = {}
	var vp: Dictionary = guns.get(gun_id, {})
	if vp.has("ap"):
		var clip: String = "reload_empty" if empty else "reload"
		var ap: AnimationPlayer = vp["ap"]
		if ap.has_animation(clip):
			_vm_state = "reload"
			ap.play(clip, 0.12, ap.get_animation(clip).length / reload_dur)
	var d: WeaponData = controller.call("data")
	var full_snd: String = d.sfx_reload_empty if empty else d.sfx_reload
	var snd: AudioStream = Assets.sound(full_snd)
	if snd != null:
		_cues["full"] = true
		# own player (not the shared Game pool) so a switch/sprint cancel can stop it (review L2)
		if _reload_snd == null:
			_reload_snd = AudioStreamPlayer3D.new()
			_reload_snd.name = "ReloadSnd"
			add_child(_reload_snd)
		_reload_snd.stream = snd
		_reload_snd.volume_db = -2.0 + float(Game.settings.get("volume_db", 0.0))
		_reload_snd.play()


func cancel_reload() -> void:
	reload_on = false
	var vp: Dictionary = guns.get(gun_id, {})
	if vp.has("ap"):
		_vm_play(vp, "idle", 0.15)
	if _reload_snd != null:
		_reload_snd.stop()
	_reset_parts()


func on_fire(ads: bool) -> void:
	var pose: Dictionary = POSES.get(gun_id, POSES["tommy"])
	var k: float = 0.5 if ads else 1.0
	var vp: Dictionary = guns.get(gun_id, {})
	if vp.has("ap"):
		# the fire clip carries the hip kick and the bolt/slide cycle; at ADS (no clip) only a small procedural kick
		k = 0.45 if ads else 0.25
		if not ads and ads_t <= 0.001 and not reload_on:
			var ap: AnimationPlayer = vp["ap"]
			_vm_state = "fire"
			ap.play("fire", 0.0)
			ap.seek(0.0, true)
	kick_pos_v += float(pose["kick_z"]) * k * randf_range(0.85, 1.15)
	kick_rot_v += float(pose["kick_p"]) * k * randf_range(0.8, 1.2)
	kick_roll = randf_range(-1.5, 1.5) * k
	_flash_t = 0.05
	var fx: Script = Ballistics.fx_pack()
	var mk: Marker3D = _fx_marker()
	if fx != null and mk != null:
		fx.call("muzzle", gun_id, mk)   # swarm fx pack: flash star, Cutts jets, room light, smoke
	else:
		_flash.visible = true
	_flash_mesh.rotation.z = randf() * TAU
	var sc: float = randf_range(0.8, 1.25) * (0.75 if gun_id == "m1911" else 1.0)
	_flash.scale = Vector3(sc, sc, sc)
	_eject_shell()
	var gparts: Dictionary = guns.get(gun_id, {})
	if gun_id == "m1911" and gparts.has("bolt"):   # model-based M1911 has no separate slide part
		(gparts["bolt"] as Node3D).position.z = 0.032


## 0..1 eased ADS blend (sight alignment); the player's FOV zoom uses the same value.
func ads_amount() -> float:
	return _smooth(ads_t)


## Marker at the current gun's muzzle, gun-local -Z = shot direction (for the swarm fx pack).
func _fx_marker() -> Marker3D:
	var p: Dictionary = guns.get(gun_id, {})
	if p.has("n_muzzle"):
		var vm_mk: Marker3D = get_node_or_null("FxMuzzleVM") as Marker3D
		if vm_mk == null:
			vm_mk = Marker3D.new()
			vm_mk.name = "FxMuzzleVM"
			add_child(vm_mk)
		_vm_place_marker(vm_mk, p)
		return vm_mk
	var root: Node3D = p.get("root", null)
	if root == null or not p.has("muzzle"):
		return null
	var mk: Marker3D = root.get_node_or_null("FxMuzzle") as Marker3D
	if mk == null:
		mk = Marker3D.new()
		mk.name = "FxMuzzle"
		mk.position = p["muzzle"]
		root.add_child(mk)
	return mk


func _vm_place_marker(mk: Node3D, p: Dictionary) -> void:
	var mz: Node3D = p["n_muzzle"]
	var b: Basis = (global_transform.basis.inverse() * mz.global_transform.basis).orthonormalized()
	mk.transform = Transform3D(b, _vm_screen_match(mz))


func muzzle_position() -> Vector3:
	var p: Dictionary = guns.get(gun_id, {})
	if p.has("n_muzzle") and is_inside_tree():
		return global_transform * _vm_screen_match(p["n_muzzle"])
	var root: Node3D = p.get("root", null)
	if root == null or not root.is_inside_tree():
		return global_position
	return root.global_transform * (p.get("muzzle", Vector3.ZERO) as Vector3)


func _cam_pos() -> Vector3:
	return global_position


# ---------------------------------------------------------------- animation
func _process(delta: float) -> void:
	# Only the player's own camera draws the viewmodel. Its materials use fov_override + z_clip_scale, which are
	# applied relative to whichever camera renders: a cutscene / tour / death camera would show the gun and arms
	# stretched, pointing at the lens and floating where the player stands (v2_slice 14_safehouse_arrival).
	var cam: Camera3D = get_parent() as Camera3D
	pivot.visible = cam == null or cam.is_current()
	if player == null or gun_id == "":
		return
	_clock += delta
	var parts: Dictionary = guns[gun_id]
	var root: Node3D = parts["root"]
	var pose: Dictionary = POSES.get(gun_id, POSES["tommy"])
	var ads: bool = bool(player.get("is_ads"))
	var sprint: bool = bool(player.get("is_sprinting"))
	var mf: float = clampf(float(player.get("move_frac")), 0.0, 1.6)
	var wd: WeaponData = controller.call("data")
	var ads_time: float = wd.ads_time if wd != null else 0.25
	var vm: bool = parts.has("ap")
	if vm and reload_on:
		ads = false   # the reload clips start from the hip pose
	ads_t = move_toward(ads_t, 1.0 if ads else 0.0, delta / maxf(ads_time, 0.05))
	sprint_t = move_toward(sprint_t, 1.0 if sprint else 0.0, delta / 0.2)
	var a: float = _smooth(ads_t)
	var s: float = _smooth(sprint_t)
	if parts.has("stock"):
		var show_stock: bool = ads_t < 0.85
		for mi in (parts["stock"] as Array):
			(mi as Node3D).visible = show_stock

	# springs: recoil kick + mouse sway
	kick_pos_v += (-260.0 * kick_pos - 26.0 * kick_pos_v) * delta
	kick_pos += kick_pos_v * delta
	kick_rot_v += (-240.0 * kick_rot - 24.0 * kick_rot_v) * delta
	kick_rot += kick_rot_v * delta
	kick_roll = lerpf(kick_roll, 0.0, 1.0 - exp(-14.0 * delta))
	var ld: Vector2 = player.get("look_delta")
	var sway_target: Vector2 = Vector2(clampf(ld.x * 120.0, -6.0, 6.0), clampf(ld.y * 120.0, -5.0, 5.0)) * (1.0 - a * 0.8)
	sway_v += ((sway_target - sway) * 140.0 - sway_v * 18.0) * delta
	sway += sway_v * delta

	# base pose (VM: the clips hold it, the pivot only adds motion on top)
	var pos: Vector3 = Vector3.ZERO
	var rot: Vector3 = Vector3.ZERO
	if vm:
		_vm_anim(parts, a, sprint)
		pos = (VM_HIP_OFFSET.get(gun_id, Vector3.ZERO) as Vector3) * (1.0 - a)
	else:
		pos = (pose["hip"] as Vector3).lerp(pose["ads"], a)
		rot = (pose["hip_rot"] as Vector3) * (1.0 - a)
		pos += (pose["sprint_pos"] as Vector3) * s
		rot += (pose["sprint_rot"] as Vector3) * s
	# breathing idle + movement bob
	var bob_phase: float = float(player.get("bob_phase"))
	var bob: float = minf(mf, 1.4) * (1.0 - a * 0.85)
	var sprint_mult: float = (1.0 + s * 1.3) * (0.6 if vm else 1.0)
	pos.x += cos(bob_phase) * 0.009 * bob * sprint_mult
	pos.y += -absf(sin(bob_phase)) * 0.008 * bob * sprint_mult + sin(_clock * 1.6) * 0.0012 * (1.0 - a * 0.7)
	rot.z += cos(bob_phase) * 1.2 * bob * sprint_mult
	rot.x += sin(_clock * 1.1) * 0.25 * (1.0 - a)
	# sway (lags behind the mouse)
	rot.y += sway.x
	rot.x += sway.y
	pos.x += sway.x * 0.0012
	pos.y += sway.y * 0.0012
	# landing dip
	pos.y -= float(player.get("land_dip")) * 0.35
	# recoil
	pos.z += kick_pos * 0.03
	rot.x += kick_rot * 0.05
	rot.z += kick_roll
	# lean: counter part of the camera roll so the gun stays readable
	rot.z += float(player.get("lean")) * 3.0
	# reload
	if reload_on:
		reload_t += delta
		if not vm:
			var rr: Array = _reload_pose(parts, reload_t / reload_dur)
			pos += rr[0]
			rot += rr[1]
		if reload_t >= reload_dur:
			reload_on = false
			_reset_parts()
			if vm:
				_vm_play(parts, "idle", 0.15)
	# weapon switch: lower out of view
	var sw: float = _smooth(switch_amt)
	pos.y -= 0.28 * sw
	rot.x -= 40.0 * sw
	pivot.transform = Transform3D(Basis.from_euler(Vector3(deg_to_rad(rot.x), deg_to_rad(rot.y), deg_to_rad(rot.z)), EULER_ORDER_YXZ), pos)

	# pistol slide: snap back after the shot, stays locked back on an empty mag
	if gun_id == "m1911" and parts.has("bolt"):
		var slide: Node3D = parts["bolt"]
		var empty: bool = int(controller.call("mag")) == 0
		var target_z: float = 0.032 if empty else 0.0
		if not (reload_on and reload_empty):
			slide.position.z = move_toward(slide.position.z, target_z, delta * 0.9)

	# muzzle flash
	if vm and parts.has("n_muzzle"):
		_flash.global_position = global_transform * _vm_screen_match(parts["n_muzzle"])
	if _flash_t > 0.0:
		_flash_t -= delta
		_flash_light.light_energy = 3.5 * clampf(_flash_t / 0.05, 0.0, 1.0)
		if _flash_t <= 0.0:
			_flash.visible = false

	_update_shells(delta)


func _vm_play(parts: Dictionary, clip: String, blend: float) -> void:
	var ap: AnimationPlayer = parts["ap"]
	_vm_state = clip
	if ap.has_animation(clip):
		ap.play(clip, blend)


## Picks the clip for this frame. ADS is not played but scrubbed: the ads_in pose follows ads_t exactly (same
## timing as the FOV zoom), so aiming in and out half-way never pops.
func _vm_anim(parts: Dictionary, ads_amt: float, sprint: bool) -> void:
	var ap: AnimationPlayer = parts["ap"]
	if reload_on:
		return
	if ads_t > 0.001 and ap.has_animation("ads_in"):
		var len_s: float = ap.get_animation("ads_in").length
		if _vm_state != "ads":
			_vm_state = "ads"
			ap.play("ads_in", 0.05)
		ap.seek(ads_amt * len_s, true)
		ap.pause()
		return
	if _vm_state == "fire" and ap.is_playing() and ap.current_animation == "fire":
		return
	var want: String = "sprint" if sprint_t > 0.5 or (sprint and sprint_t > 0.0) else "idle"
	if _vm_state != want:
		_vm_play(parts, want, 0.2 if want == "sprint" or _vm_state == "sprint" else 0.1)


func _smooth(t: float) -> float:
	return t * t * (3.0 - 2.0 * t)


func _seg(t: float, a: float, b: float) -> float:
	return _smooth(clampf((t - a) / (b - a), 0.0, 1.0))


## Returns [pos_offset, rot_offset_deg] and moves the mag / bolt / left arm parts.
func _reload_pose(parts: Dictionary, t: float) -> Array:
	var pistol: bool = str(parts.get("kind", "rifle")) == "pistol"
	var e: bool = reload_empty
	# phase windows (normalised)
	var tilt_in: float = _seg(t, 0.0, 0.12)
	var tilt_out: float = _seg(t, 0.86, 1.0)
	var out_a: float = 0.1
	var out_b: float = 0.3 if not e else 0.24
	var in_a: float = 0.46 if not e else 0.38
	var in_b: float = 0.72 if not e else 0.58
	var bolt_a: float = 0.66
	var bolt_b: float = 0.8
	var tilt: float = tilt_in * (1.0 - tilt_out)
	var pos := Vector3(-0.02, -0.035, 0.03) * tilt
	var rot := Vector3(14.0, -8.0, 28.0) * tilt
	if pistol:
		rot = Vector3(22.0, -10.0, 18.0) * tilt
		pos = Vector3(-0.03, -0.02, 0.05) * tilt
	var mag_out: float = _seg(t, out_a, out_b)
	var mag_in: float = _seg(t, in_a, in_b)
	var hidden: bool = mag_out >= 0.999 and mag_in <= 0.001
	if parts.has("mag"):
		var mag: Node3D = parts["mag"]
		var rest: Transform3D = parts["mag_rest"]
		var down: Vector3 = rest.basis.y * -1.0
		var off: Vector3 = (down * 0.32 + Vector3(-0.04, 0.0, 0.03)) * (mag_out * (1.0 - mag_in) if mag_in > 0.0 else mag_out)
		if mag_in > 0.0:
			off = (down * 0.32 + Vector3(-0.04, 0.0, 0.03)) * (1.0 - mag_in)
		mag.transform = Transform3D(rest.basis, rest.origin + off)
		mag.visible = not hidden
	# left hand follows the mag out and back in
	if parts.has("arm_l"):
		var arm: Node3D = parts["arm_l"]
		var arest: Transform3D = parts["arm_l_rest"]
		var away: float = _seg(t, out_a, out_a + 0.08) * (1.0 - _seg(t, in_b, in_b + 0.1))
		var travel: float = maxf(mag_out * (1.0 - _seg(t, out_b, in_a)), 1.0 - mag_in) * away
		if mag_in <= 0.0 and mag_out < 0.999:
			travel = mag_out * away
		arm.transform = Transform3D(arest.basis, arest.origin + Vector3(0.02, -0.3, 0.18) * travel * (0.6 if pistol else 1.0))
	# slap kick when the mag seats
	if mag_in > 0.85 and not _cues.has("seat"):
		kick_rot_v += 25.0
		kick_pos_v += 0.25
	# bolt pull (empty only): rifle knob back + forward, pistol slide release
	if parts.has("bolt"):
		var bolt: Node3D = parts["bolt"]
		var brest: Transform3D = parts["bolt_rest"]
		if e:
			var pull: float = _seg(t, bolt_a, bolt_a + 0.05) * (1.0 - _seg(t, bolt_a + 0.07, bolt_b))
			if pistol:
				pull = 1.0 - _seg(t, bolt_a, bolt_a + 0.04)
				bolt.position = brest.origin + Vector3(0, 0, 0.032 * pull)
			else:
				bolt.position = brest.origin + Vector3(0, 0, 0.07 * pull)
				var bt: float = _seg(t, bolt_a - 0.06, bolt_a) * (1.0 - _seg(t, bolt_b, bolt_b + 0.06))
				rot += Vector3(-4.0, 10.0, -36.0) * bt
				pos += Vector3(-0.02, 0.01, 0.0) * bt
	# sound cues (only when there is no single full-reload sound)
	var pos_snd: Vector3 = _cam_pos()
	if not _cues.has("full"):
		if t >= out_a and not _cues.has("out"):
			_cues["out"] = true
			Game.play_sfx("sfx_reload_magout", pos_snd, -3.0)
		if t >= in_b - 0.03 and not _cues.has("in"):
			_cues["in"] = true
			Game.play_sfx("sfx_reload_magin", pos_snd, -2.0)
		if e and t >= bolt_a and not _cues.has("bolt"):
			_cues["bolt"] = true
			Game.play_sfx("sfx_reload_bolt", pos_snd, -2.0)
	if mag_in > 0.85:
		_cues["seat"] = true
	return [pos, rot]


func _reset_parts() -> void:
	for k in guns:
		var parts: Dictionary = guns[k]
		if parts.has("mag"):
			var mag: Node3D = parts["mag"]
			mag.transform = parts["mag_rest"]
			mag.visible = true
		if parts.has("bolt"):
			var b: Node3D = parts["bolt"]
			b.transform = parts["bolt_rest"]
		if parts.has("arm_l_rest"):
			(parts["arm_l"] as Node3D).transform = parts["arm_l_rest"]


# ---------------------------------------------------------------- shells
func _eject_shell() -> void:
	var scene_root: Node = get_tree().current_scene
	if scene_root == null:
		return
	var parts: Dictionary = guns[gun_id]
	var root: Node3D = parts["root"]
	var body: RigidBody3D
	if _shells.size() < MAX_SHELLS:
		body = _make_shell()
		scene_root.add_child(body)
		_shells.append(body)
		_shell_t.append(0.0)
		_shell_snd.append(false)
		_shell_i = _shells.size() - 1
	else:
		_shell_i = (_shell_i + 1) % MAX_SHELLS
		body = _shells[_shell_i]
	var cam_b: Basis = global_transform.basis
	# the view model is depth-compressed: spawn the world shell a bit further out so it is not hidden by walls
	var port_world: Vector3 = root.global_transform * (parts.get("port", Vector3.ZERO) as Vector3)
	if parts.has("vm"):
		var pn: Node3D = parts.get("n_bolt", parts.get("n_slide", parts.get("n_pump", parts.get("n_muzzle", null))))
		if pn != null:
			port_world = global_transform * (_vm_screen_match(pn) + Vector3(0.03, 0.0, 0.0))
	body.global_transform = Transform3D(Basis(cam_b.x, deg_to_rad(randf() * 360.0)) * Basis(Vector3.FORWARD, PI * 0.5), port_world)
	body.freeze = false
	body.visible = true
	body.sleeping = false
	var pv: Vector3 = (player as CharacterBody3D).velocity
	body.linear_velocity = pv + cam_b.x * randf_range(1.8, 2.6) + cam_b.y * randf_range(1.2, 2.0) - cam_b.z * randf_range(-0.2, 0.3)
	body.angular_velocity = Vector3(randf_range(-20, 20), randf_range(-20, 20), randf_range(-20, 20))
	_shell_t[_shell_i] = 0.0
	_shell_snd[_shell_i] = false


func _make_shell() -> RigidBody3D:
	var b := RigidBody3D.new()
	b.collision_layer = 0
	b.collision_mask = 1
	b.mass = 0.015
	b.continuous_cd = true
	b.can_sleep = true
	var cs := CollisionShape3D.new()
	var sh := CylinderShape3D.new()
	sh.radius = 0.0065
	sh.height = 0.023
	cs.shape = sh
	b.add_child(cs)
	var mi := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = 0.006
	cm.bottom_radius = 0.0062
	cm.height = 0.023
	cm.radial_segments = 8
	cm.rings = 1
	mi.mesh = cm
	var m := StandardMaterial3D.new()
	m.albedo_color = Color(0.78, 0.58, 0.25)
	m.metallic = 0.9
	m.roughness = 0.3
	mi.material_override = m
	mi.layers = 2
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	b.add_child(mi)
	var pm := PhysicsMaterial.new()
	pm.bounce = 0.35
	pm.friction = 0.6
	b.physics_material_override = pm
	return b


func _update_shells(delta: float) -> void:
	for i in _shells.size():
		var b: RigidBody3D = _shells[i]
		if not b.visible:
			continue
		_shell_t[i] += delta
		if not _shell_snd[i] and _shell_t[i] > 0.45:
			_shell_snd[i] = true
			# one quiet casing clink per 0.35 s at most: a Tommy burst no longer jingles nonstop (playtest: "cinglanje")
			if _clock - _last_clink > 0.35:
				_last_clink = _clock
				Game.play_sfx("sfx_shell_drop", b.global_position, -19.0)
		if _shell_t[i] > 10.0:
			b.freeze = true
			b.visible = false
