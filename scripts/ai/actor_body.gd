extends Node3D
## Visual body of an Actor. Uses the manifest model (char_crew_a/b, char_bratva_a/b) with its AnimationPlayer
## when present; otherwise builds a procedural mannequin (crew: dark overcoat + fedora, bratva: black
## leather jacket) with procedural walk / crouch / lean / aim / flinch / fall poses.
## The actor drives it with set_motion() every frame; logical anims: idle walk run crouch shoot hit death reload.

const Env := preload("res://scripts/ai/ai_env.gd")
const Looks := preload("res://scripts/ai/char_looks.gd")
const PoseScript := preload("res://scripts/ai/actor_pose.gd")

const GUN_SPECS := {
	"tommy": {"len": 0.82, "w": 0.06, "h": 0.12, "drum": true},
	"m1911": {"len": 0.22, "w": 0.035, "h": 0.13, "drum": false},
	"ak": {"len": 0.88, "w": 0.055, "h": 0.1, "drum": false},
	"shotgun": {"len": 1.0, "w": 0.05, "h": 0.08, "drum": false},
}

var team: String = "bratva"
var variant: int = 0
var weapon_id: String = "tommy"
var model_id: String = ""

var muzzle: Marker3D
var procedural: bool = true

# Procedural rig parts.
var _hips: Node3D
var _torso: Node3D
var _head: Node3D
var _thigh_l: Node3D
var _thigh_r: Node3D
var _knee_l: Node3D
var _knee_r: Node3D
var _gun_root: Node3D
var _flash: MeshInstance3D
var _flash_light: OmniLight3D

# Real model.
var _anim: AnimationPlayer
var _anim_map: Dictionary = {}
var _cur_anim: String = ""

# Pose state.
var _phase: float = 0.0
var _crouch: float = 0.0
var _lean: float = 0.0
var _pitch: float = 0.0
var _flinch: float = 0.0
var _flash_t: float = 0.0
var _dead: bool = false
var _fall_t: float = 0.0
var _fall_axis: Vector3 = Vector3.RIGHT
var _reloading: bool = false
var _mats: Dictionary = {}
static var _shared: Dictionary = {}   # perf: materials + primitive meshes shared by all actors


func build(p_team: String, p_variant: int, p_weapon: String, p_look: String = "") -> void:
	team = p_team
	variant = p_variant
	weapon_id = p_weapon
	if p_look != "" and _build_real_look(p_look):
		return
	model_id = ("char_crew_" if team == "crew" else "char_bratva_") + ("a" if variant % 2 == 0 else "b")
	var real: Node3D = _swarm_model()
	if real == null:
		real = Env.real_model(model_id)
	if real != null:
		_anim = real.find_child("AnimationPlayer", true, false) as AnimationPlayer
		var skel: Skeleton3D = _find_skeleton(real)
		if _anim != null or skel != null:
			procedural = false
			real.rotation.y = PI   # glTF characters face +Z, actors look down -Z
			add_child(real)
			_setup_anim_map()
			_attach_gun_to_model(real, skel)
			play("idle")
			return
		real.queue_free()
	_build_mannequin()


func _find_skeleton(n: Node) -> Skeleton3D:
	if n is Skeleton3D:
		return n
	for c in n.get_children():
		var s: Skeleton3D = _find_skeleton(c)
		if s != null:
			return s
	return null


func get_skeleton() -> Skeleton3D:
	if _skel != null:
		return _skel
	return null if procedural else _find_skeleton(self)


# ---------------------------------------------------------------- materials

func _mat(key: String, col: Color, rough: float = 0.8, metal: float = 0.0) -> StandardMaterial3D:
	if _mats.has(key):
		return _mats[key]
	# Perf: share identical materials across actors (static cache) so Forward+ can batch their parts.
	var sk: String = "%s|%s|%.3f|%.3f" % [key, col.to_html(), rough, metal]
	if not _shared.has(sk):
		var m := StandardMaterial3D.new()
		m.albedo_color = col
		m.roughness = rough
		m.metallic = metal
		_shared[sk] = m
	_mats[key] = _shared[sk]
	return _mats[key]


func _part(parent: Node3D, mesh: Mesh, mat: Material, pos: Vector3, rot: Vector3 = Vector3.ZERO) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = mat
	mi.position = pos
	mi.rotation = rot
	parent.add_child(mi)
	return mi


func _box(x: float, y: float, z: float) -> BoxMesh:
	var k: String = "b%.3f,%.3f,%.3f" % [x, y, z]
	if not _shared.has(k):
		var b := BoxMesh.new()
		b.size = Vector3(x, y, z)
		_shared[k] = b
	return _shared[k]


func _caps(r: float, h: float) -> CapsuleMesh:
	var k: String = "p%.3f,%.3f" % [r, h]
	if not _shared.has(k):
		var c := CapsuleMesh.new()
		c.radius = r
		c.height = h
		c.radial_segments = 10
		c.rings = 4
		_shared[k] = c
	return _shared[k]


func _cyl(top: float, bottom: float, h: float) -> CylinderMesh:
	var k: String = "c%.3f,%.3f,%.3f" % [top, bottom, h]
	if not _shared.has(k):
		var c := CylinderMesh.new()
		c.top_radius = top
		c.bottom_radius = bottom
		c.height = h
		c.radial_segments = 14
		_shared[k] = c
	return _shared[k]


func _pivot(parent: Node3D, pos: Vector3) -> Node3D:
	var p := Node3D.new()
	p.position = pos
	parent.add_child(p)
	return p


# ---------------------------------------------------------------- mannequin

func _build_mannequin() -> void:
	var crew: bool = team == "crew"
	var skin: StandardMaterial3D = _mat("skin", Color(0.78, 0.6, 0.5) if variant % 2 == 0 else Color(0.7, 0.53, 0.43), 0.7)
	var coat_col: Color = Color(0.13, 0.12, 0.13) if variant % 2 == 0 else Color(0.2, 0.17, 0.14)
	var coat: StandardMaterial3D = _mat("coat", coat_col, 0.9) if crew else _mat("leather", Color(0.04, 0.04, 0.045), 0.32, 0.1)
	var pants: StandardMaterial3D = _mat("pants", Color(0.09, 0.09, 0.1) if crew else Color(0.12, 0.13, 0.17), 0.9)
	var shoe: StandardMaterial3D = _mat("shoe", Color(0.03, 0.03, 0.03), 0.35)
	var shirt: StandardMaterial3D = _mat("shirt", Color(0.82, 0.8, 0.74) if crew else Color(0.15, 0.15, 0.16), 0.8)
	var hat: StandardMaterial3D = _mat("hat", Color(0.1, 0.09, 0.09), 0.85)
	var band: StandardMaterial3D = _mat("band", Color(0.35, 0.08, 0.06), 0.7)
	var hair: StandardMaterial3D = _mat("hair", Color(0.08, 0.06, 0.05) if variant % 2 == 0 else Color(0.35, 0.3, 0.22), 0.9)

	_hips = _pivot(self, Vector3(0, 0.95, 0))
	_part(_hips, _box(0.36, 0.2, 0.22), pants, Vector3(0, 0.0, 0))
	# Legs: thigh pivot at hip, knee pivot below.
	_thigh_l = _pivot(_hips, Vector3(-0.1, -0.05, 0))
	_thigh_r = _pivot(_hips, Vector3(0.1, -0.05, 0))
	for th in [_thigh_l, _thigh_r]:
		_part(th, _caps(0.075, 0.5), pants, Vector3(0, -0.22, 0))
		var knee: Node3D = _pivot(th, Vector3(0, -0.44, 0))
		_part(knee, _caps(0.065, 0.48), pants, Vector3(0, -0.22, 0))
		_part(knee, _box(0.11, 0.08, 0.27), shoe, Vector3(0, -0.46, -0.05))
		if th == _thigh_l:
			_knee_l = knee
		else:
			_knee_r = knee
	# Torso.
	_torso = _pivot(_hips, Vector3(0, 0.08, 0))
	_part(_torso, _box(0.44, 0.58, 0.25), coat, Vector3(0, 0.32, 0))
	_part(_torso, _box(0.14, 0.3, 0.02), shirt, Vector3(0, 0.45, -0.125))
	if crew:
		# Overcoat skirt down to the knees + lapels.
		_part(_torso, _box(0.48, 0.62, 0.3), coat, Vector3(0, -0.28, 0.0))
		_part(_torso, _box(0.5, 0.1, 0.27), coat, Vector3(0, 0.58, 0))
		_part(_torso, _box(0.04, 0.24, 0.02), _mat("tie", Color(0.3, 0.05, 0.05), 0.6), Vector3(0, 0.44, -0.133))
	else:
		# Short leather jacket with a collar, belt line.
		_part(_torso, _box(0.46, 0.12, 0.27), coat, Vector3(0, 0.02, 0))
		_part(_torso, _box(0.3, 0.07, 0.24), coat, Vector3(0, 0.63, 0.02))
		_part(_torso, _box(0.37, 0.05, 0.23), _mat("belt", Color(0.05, 0.04, 0.03), 0.4), Vector3(0, -0.08, 0))
	# Head.
	_head = _pivot(_torso, Vector3(0, 0.62, 0))
	_part(_head, _cyl(0.055, 0.06, 0.1), skin, Vector3(0, 0.04, 0))
	var head_mesh := SphereMesh.new()
	head_mesh.radius = 0.11
	head_mesh.height = 0.25
	_part(_head, head_mesh, skin, Vector3(0, 0.2, -0.005))
	if crew:
		_part(_head, _cyl(0.2, 0.2, 0.018), hat, Vector3(0, 0.27, 0))
		_part(_head, _cyl(0.105, 0.12, 0.13), hat, Vector3(0, 0.335, 0))
		_part(_head, _cyl(0.122, 0.122, 0.03), band, Vector3(0, 0.29, 0))
	else:
		var hm := SphereMesh.new()
		hm.radius = 0.118
		hm.height = 0.16
		_part(_head, hm, hair, Vector3(0, 0.25, 0.01))
	# Gun on the torso, arms reaching to it (static relative to the torso).
	_gun_root = _pivot(_torso, Vector3(0.12, 0.36, -0.3))
	_build_gun(_gun_root)
	var spec: Dictionary = GUN_SPECS.get(weapon_id, GUN_SPECS["tommy"])
	var glen: float = float(spec["len"])
	var grip_r: Vector3 = _gun_root.position + Vector3(0, -0.06, 0.05)
	var grip_l: Vector3 = _gun_root.position + Vector3(0, -0.04, -glen * 0.45) if glen > 0.4 else grip_r + Vector3(-0.05, 0, -0.02)
	_arm(_torso, Vector3(0.24, 0.55, 0), grip_r, coat, skin)
	_arm(_torso, Vector3(-0.24, 0.55, 0), grip_l, coat, skin)
	_build_flash()


func _arm(parent: Node3D, shoulder: Vector3, hand: Vector3, sleeve: Material, skin: Material) -> void:
	var mid: Vector3 = (shoulder + hand) * 0.5 + Vector3(shoulder.x * 0.35, -0.12, 0.06)
	_limb(parent, shoulder, mid, 0.06, sleeve)
	_limb(parent, mid, hand, 0.052, sleeve)
	var hm := SphereMesh.new()
	hm.radius = 0.045
	hm.height = 0.09
	_part(parent, hm, skin, hand)


func _limb(parent: Node3D, a: Vector3, b: Vector3, r: float, mat: Material) -> void:
	var ln: float = a.distance_to(b)
	var mi := MeshInstance3D.new()
	mi.mesh = _caps(r, ln + r * 2.0)
	mi.material_override = mat
	parent.add_child(mi)
	var up: Vector3 = (b - a).normalized()
	var side: Vector3 = up.cross(Vector3.FORWARD)
	if side.length_squared() < 0.001:
		side = Vector3.RIGHT
	side = side.normalized()
	var fwd: Vector3 = side.cross(up).normalized()
	mi.transform = Transform3D(Basis(side, up, fwd), (a + b) * 0.5)


func _build_gun(root: Node3D) -> void:
	var real_id: String = "gun_" + weapon_id
	var spec: Dictionary = GUN_SPECS.get(weapon_id, GUN_SPECS["tommy"])
	var glen: float = float(spec["len"])
	var real: Node3D = Env.real_model(real_id)
	if real != null:
		root.add_child(real)
		var aabb: AABB = _model_aabb(real, real)
		if aabb.size.length() > 0.01:
			# Scale to the expected length along its longest axis and center it on the grip. The AABB includes the
			# glb's inner node transforms, and the holder's own scale (hand_r_attach under a 0.01-scaled rig) is undone,
			# so the gun is glen metres long in the world (was 12-16 m for Shotgun_3 / AssaultRifle_2).
			var longest: float = maxf(aabb.size.x, maxf(aabb.size.y, aabb.size.z))
			var ps: float = _rel_xf(root, self).basis.get_scale().x
			var s: float = glen / longest / (ps if ps > 0.0001 else 1.0)
			real.scale = Vector3.ONE * s
			if aabb.size.x >= aabb.size.z and aabb.size.x >= aabb.size.y:
				real.rotation.y = PI * 0.5
	else:
		var metal: StandardMaterial3D = _mat("gunmetal", Color(0.06, 0.06, 0.065), 0.35, 0.8)
		var wood: StandardMaterial3D = _mat("gunwood", Color(0.3, 0.15, 0.07), 0.6)
		var w: float = float(spec["w"])
		var h: float = float(spec["h"])
		if weapon_id == "m1911":
			_part(root, _box(w, 0.045, glen), metal, Vector3(0, 0.02, -glen * 0.4))
			_part(root, _box(w * 0.9, 0.12, 0.05), metal, Vector3(0, -0.04, 0.0), Vector3(0.25, 0, 0))
		else:
			_part(root, _box(w, h * 0.6, glen * 0.55), metal, Vector3(0, 0.0, -glen * 0.35))
			_part(root, _cyl(0.014, 0.014, glen * 0.45), metal, Vector3(0, 0.01, -glen * 0.72), Vector3(PI * 0.5, 0, 0))
			_part(root, _box(w * 0.9, h * 0.8, glen * 0.3), wood, Vector3(0, -0.03, glen * 0.12))
			_part(root, _box(w * 0.8, 0.1, 0.04), wood, Vector3(0, -0.07, -0.02), Vector3(0.3, 0, 0))
			if bool(spec["drum"]):
				_part(root, _cyl(0.085, 0.085, 0.05), metal, Vector3(0, -0.08, -glen * 0.32), Vector3(0, 0, PI * 0.5))
			elif weapon_id == "ak":
				_part(root, _box(0.03, 0.18, 0.06), metal, Vector3(0, -0.1, -glen * 0.3), Vector3(-0.35, 0, 0))
	muzzle = Marker3D.new()
	muzzle.name = "Muzzle"
	muzzle.position = Vector3(0, 0.01, -glen * 0.95)
	root.add_child(muzzle)


## Transform of `n` relative to its ancestor `top` (identity chain if `top` is not an ancestor: stops at the root).
func _rel_xf(n: Node3D, top: Node) -> Transform3D:
	var xf: Transform3D = Transform3D.IDENTITY
	var c: Node = n
	while c != null and c != top and c is Node3D:
		xf = (c as Node3D).transform * xf
		c = c.get_parent()
	return xf


func _model_aabb(n: Node, space: Node = null) -> AABB:
	var out: AABB = AABB()
	var first: bool = true
	for mi in n.find_children("*", "MeshInstance3D", true, false):
		var m: MeshInstance3D = mi
		var a: AABB = m.get_aabb() if space == null else _rel_xf(m, space) * m.get_aabb()
		if first:
			out = a
			first = false
		else:
			out = out.merge(a)
	return out


func _build_flash() -> void:
	_flash = MeshInstance3D.new()
	var q := QuadMesh.new()
	q.size = Vector2(0.22, 0.22)
	_flash.mesh = q
	var fm := StandardMaterial3D.new()
	fm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	fm.albedo_color = Color(1.0, 0.75, 0.35, 0.9)
	fm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	fm.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	fm.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	_flash.material_override = fm
	_flash.visible = false
	_flash.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	muzzle.add_child(_flash)
	_flash_light = OmniLight3D.new()
	_flash_light.light_color = Color(1.0, 0.7, 0.35)
	_flash_light.light_energy = 2.5
	_flash_light.omni_range = 4.0
	_flash_light.visible = false
	muzzle.add_child(_flash_light)


func _attach_gun_to_model(real: Node3D, skel: Skeleton3D) -> void:
	var holder: Node3D = null
	var attach: Node3D = real.find_child("hand_r_attach", true, false) as Node3D
	if attach != null:
		# swarm characters: origin in the right fist, -Z = barrel in the aim poses
		holder = Node3D.new()
		attach.add_child(holder)
	if holder == null and skel != null:
		var bone: int = -1
		for i in skel.get_bone_count():
			var bn: String = skel.get_bone_name(i).to_lower()
			if bn.contains("hand") and (bn.contains("right") or bn.ends_with("_r") or bn.ends_with(".r") or bn.contains("r_")):
				bone = i
				break
		if bone >= 0:
			var ba := BoneAttachment3D.new()
			ba.bone_idx = bone
			skel.add_child(ba)
			holder = Node3D.new()
			ba.add_child(holder)
	if holder == null:
		holder = _pivot(self, Vector3(0.12, 1.3, -0.3))
	_gun_root = holder
	_build_gun(holder)
	_build_flash()
	if _gun_root.get_parent() is BoneAttachment3D:
		# Bone orientation is unknown; keep the gun pointing where the actor looks.
		_gun_root.top_level = false


# ---------------------------------------------------------------- real model animation

## Swarm characters pack: 8 looks on one skeleton, 50 clips. Look by team + variant; null = pack missing.
const SWARM_CHAR_DIR := "res://swarm/characters/"
const SWARM_LOOKS := {
	"crew": ["char_crew_suit_charcoal", "char_crew_suit_navy_fedora", "char_crew_overcoat_fedora", "char_crew_suit_grey_beard"],
	"bratva": ["char_bratva_leather", "char_bratva_leather_beard", "char_bratva_tracksuit", "char_bratva_leather_long"],
}
var swarm_char: bool = false


func _swarm_model() -> Node3D:
	var looks: Array = SWARM_LOOKS.get(team, [])
	if looks.is_empty():
		return null
	var path: String = SWARM_CHAR_DIR + str(looks[variant % looks.size()]) + ".glb"
	if not ResourceLoader.exists(path):
		return null
	var ps: PackedScene = load(path) as PackedScene
	if ps == null:
		return null
	swarm_char = true
	var n: Node3D = ps.instantiate() as Node3D
	n.scale = Vector3.ONE * (0.96 + 0.02 * float(variant % 4))
	return n


func _swarm_anim_map() -> void:
	var rifle: bool = weapon_id != "m1911"
	var want := {
		"idle": "rifle_aim" if rifle else "pistol_aim", "walk": "rifle_walk_aim" if rifle else "walk",
		"run": "run", "crouch": "rifle_crouch_aim" if rifle else "crouch_aim",
		"shoot": "rifle_shoot" if rifle else "pistol_shoot", "hit": "hit_react",
		"death": "death_a" if variant % 2 == 0 else "death_b", "reload": "rifle_reload" if rifle else "reload",
	}
	for k: String in want:
		if _anim.has_animation(str(want[k])):
			_anim_map[k] = str(want[k])


func _setup_anim_map() -> void:
	if _anim == null:
		return
	if swarm_char:
		_swarm_anim_map()
		if _anim_map.size() >= 6:
			return
	var a: Script = Env.assets()
	var mapped: Dictionary = {}
	if a != null and Env.script_has(a, "anims"):
		var v: Variant = a.call(&"anims", model_id)
		if v is Dictionary:
			mapped = v
	var names: PackedStringArray = _anim.get_animation_list()
	for logical in ["idle", "walk", "run", "crouch", "shoot", "hit", "death", "reload"]:
		var want: String = str(mapped.get(logical, ""))
		if want != "" and _anim.has_animation(want):
			_anim_map[logical] = want
			continue
		for nm in names:
			if nm.to_lower().contains(logical):
				_anim_map[logical] = nm
				break
	if not _anim_map.has("run") and _anim_map.has("walk"):
		_anim_map["run"] = _anim_map["walk"]
	if not _anim_map.has("crouch") and _anim_map.has("idle"):
		_anim_map["crouch"] = _anim_map["idle"]
	if not _anim_map.has("shoot") and _anim_map.has("idle"):
		_anim_map["shoot"] = _anim_map["idle"]


func play(logical: String) -> void:
	if _anim == null or not _anim_map.has(logical):
		return
	var nm: String = _anim_map[logical]
	if nm == _cur_anim:
		return
	_cur_anim = nm
	_anim.play(nm, 0.2)


## Real look: plays a clip by its real name with a crossfade and a playback speed (feet match the ground speed).
func play_clip(nm: String, blend: float = XFADE, speed: float = 1.0) -> void:
	if _anim == null or nm == "" or not _anim.has_animation(nm):
		return
	_anim.speed_scale = speed
	if nm == _cur_anim:
		return
	_cur_anim = nm
	_anim.play(nm, blend)


# ---------------------------------------------------------------- driving

## speed: horizontal m/s, crouch 0..1, lean -1..1, pitch radians (aim up +).
func set_motion(delta: float, speed: float, crouch: float, lean: float, pitch: float) -> void:
	if _dead:
		_update_fall(delta)
		return
	_crouch = lerpf(_crouch, crouch, minf(1.0, delta * 10.0))
	_lean = lerpf(_lean, lean, minf(1.0, delta * 8.0))
	_pitch = lerpf(_pitch, pitch, minf(1.0, delta * 10.0))
	_flinch = maxf(0.0, _flinch - delta * 4.0)
	if _flash_t > 0.0:
		_flash_t -= delta
		if _flash_t <= 0.0:
			_flash.visible = false
			_flash_light.visible = false
	if real_look:
		_drive_look(delta, speed)
		return
	if not procedural:
		if _reloading:
			play("reload")
		elif speed > 3.5:
			play("run")
		elif speed > 0.3:
			play("walk")
		elif _crouch > 0.5:
			play("crouch")
		else:
			play("idle")
		return
	_phase += delta * speed * 2.6
	var swing: float = sin(_phase) * clampf(speed / 3.0, 0.0, 1.0) * 0.6
	var c: float = _crouch
	_hips.position.y = 0.95 - 0.38 * c - absf(sin(_phase)) * 0.03 * clampf(speed / 3.0, 0.0, 1.0)
	_hips.position.x = _lean * 0.12
	_thigh_l.rotation.x = swing + c * 1.25
	_thigh_r.rotation.x = -swing + c * 0.55
	_knee_l.rotation.x = -maxf(0.0, -swing) * 0.9 - c * 1.9
	_knee_r.rotation.x = -maxf(0.0, swing) * 0.9 - c * 0.6
	_torso.rotation.x = clampf(_pitch, -0.6, 0.6) * 0.75 - c * 0.12 - _flinch * 0.25 + (0.08 if speed > 3.5 else 0.0) * -1.0
	_torso.rotation.z = -_lean * 0.35
	_torso.position.x = _lean * 0.06
	_head.rotation.x = clampf(_pitch, -0.6, 0.6) * 0.25
	if _reloading:
		_gun_root.rotation.x = lerpf(_gun_root.rotation.x, -0.6, minf(1.0, delta * 8.0))
	else:
		_gun_root.rotation.x = lerpf(_gun_root.rotation.x, 0.0, minf(1.0, delta * 8.0))


func muzzle_flash() -> void:
	if _flash == null:
		return
	var fx: Script = Ballistics.fx_pack()
	if fx != null:
		fx.call("muzzle", weapon_id, _flash)        # swarm fx pack flash + light + smoke at the gun
		if weapon_id != "shotgun" and _gun_root != null:
			fx.call("eject_shell", weapon_id, _gun_root, Vector3.ZERO)
		_flash.visible = false
	else:
		_flash.visible = true
	_flash.rotation.z = randf() * TAU
	_flash.scale = Vector3.ONE * randf_range(0.8, 1.3)
	_flash_light.visible = true
	_flash_t = 0.05
	_last_shot = Env.now()
	if real_look:
		_recoil = 1.0
		_aim_w = maxf(_aim_w, 0.7)
	elif not procedural:
		play("shoot")
	else:
		_gun_root.position.z += 0.03
		var tw: Tween = create_tween()
		tw.tween_property(_gun_root, "position:z", _gun_root.position.z - 0.03, 0.06)


func flinch() -> void:
	_flinch = 1.0
	if real_look:
		if not _dead:
			_hit_until = Env.now() + 0.45
			_hit_clip = "hit_head" if randf() < 0.2 else ("hit_back" if randf() < 0.35 else "hit_front")
	elif not procedural:
		play("hit")


func set_reloading(on: bool, duration: float = 2.5) -> void:
	_reloading = on
	_reload_dur = duration
	_reload_start = Env.now() if on else -1.0


## Procedural fall in the direction of the killing shot (world dir), or the death animation.
func die(world_dir: Vector3) -> void:
	_dead = true
	if _flash != null:
		_flash.visible = false
		_flash_light.visible = false
	if real_look:
		_die_look(world_dir)
		return
	if not procedural:
		play("death")
		return
	var d: Vector3 = global_basis.inverse() * world_dir
	d.y = 0.0
	if d.length_squared() < 0.01:
		d = Vector3(0, 0, 1)
	d = d.normalized()
	_fall_axis = Vector3.UP.cross(d).normalized()
	_fall_t = 0.0


func _update_fall(delta: float) -> void:
	if not procedural or _fall_t >= 1.0:
		return
	_fall_t = minf(1.0, _fall_t + delta * 1.6)
	var k: float = _fall_t * _fall_t
	# Knees buckle first, then the body tips over and settles flat.
	_thigh_l.rotation.x = lerpf(_thigh_l.rotation.x, 0.6, k)
	_knee_l.rotation.x = lerpf(_knee_l.rotation.x, -1.1, k)
	_thigh_r.rotation.x = lerpf(_thigh_r.rotation.x, 0.2, k)
	_torso.rotation.x = lerpf(_torso.rotation.x, 0.0, k)
	var ang: float = k * PI * 0.48
	basis = Basis(_fall_axis, ang)
	position.y = -0.05 * k
	_hips.position.y = lerpf(_hips.position.y, 0.75, k)


# ---------------------------------------------------------------- real people (Rocketbox looks, char_looks.gd)

## Gun-local hand points relative to the grip (origin), barrel along -Z, as fractions of the gun length L:
## grip sits g*L behind the gun centre; fore-grip, magazine, stock length, muzzle.
const LOOK_GUNS := {
	"tommy": {"g": 0.12, "fore": -0.3, "mag": -0.22, "stock": 0.4, "up": 0.035},
	"ak": {"g": 0.1, "fore": -0.32, "mag": -0.1, "stock": 0.3, "up": 0.03},
	"shotgun": {"g": 0.12, "fore": -0.38, "mag": -0.3, "stock": 0.3, "up": 0.03},
	"m1911": {"g": 0.3, "fore": 0.02, "mag": 0.0, "stock": 0.0, "up": 0.035},
}
## Real Sketchfab gun-only models for the NPC hands (same models as the player's viewmodels; muzzle -Z).
## Used before the manifest "gun_<id>" model (the old low-poly / procedural guns).
const NPC_GUN_GLB := {"tommy": "res://assets/sketchfab/guns/npc_tommy.glb", "m1911": "res://assets/sketchfab/guns/npc_m1911.glb",
	"shotgun": "res://assets/sketchfab/guns/npc_r870.glb", "ak": "res://assets/sketchfab/guns/npc_ak.glb"}
static var _npc_gun_scenes: Dictionary = {}
## Some gun models point their barrel along +Z after the longest-axis alignment: flip those.
const LOOK_GUN_FLIP := {"tommy": false, "ak": false, "shotgun": false, "m1911": false}
const AIM_STATES := ["peek_shoot", "suppress", "push", "in_cover", "move_to_cover", "reposition", "retreat", "flank", "alert", "hold", "search"]
const XFADE := 0.18
const CLIP_WALK_SPEED := 1.66
const CLIP_RUN_SPEED := 4.16
const CLIP_CROUCH_SPEED := 1.76

var real_look: bool = false
var look_id: String = ""
var _model: Node3D
var _skel: Skeleton3D
var _pose: SkeletonModifier3D
var _gun: Node3D
var _hit_until: float = -1.0
var _hit_clip: String = "hit_front"
var _last_shot: float = -100.0
var _reload_start: float = -1.0
var _reload_dur: float = 2.5
var _aim_w: float = 0.0
var _recoil: float = 0.0
var _vis: VisibleOnScreenNotifier3D


func _build_real_look(id: String) -> bool:
	var m: Node3D = Looks.make(id)
	if m == null:
		return false
	var skel: Skeleton3D = _find_skeleton(m)
	var ap: AnimationPlayer = m.find_child("AnimationPlayer", true, false) as AnimationPlayer
	if skel == null or ap == null or not ap.has_animation(&"rifle_aim"):
		m.free()
		return false
	look_id = id
	real_look = true
	procedural = false
	_model = m
	_skel = skel
	_anim = ap
	add_child(m)    # Rocketbox looks already face -Z
	_attach_look_gun()
	play_clip(_c("idle"), 0.0)
	return true


## Clip name for a logical slot and the current weapon (pistol set for the M1911).
func _c(slot: String) -> String:
	var pistol: bool = weapon_id == "m1911"
	match slot:
		"idle":
			return "pistol_aim" if pistol else "rifle_idle"
		"aim":
			return "pistol_aim" if pistol else "rifle_aim"
		"crouch":
			return "pistol_kneel_aim" if pistol else "rifle_crouch_aim"
	return slot


func _attach_look_gun() -> void:
	_gun = Node3D.new()
	_gun.name = "Gun"
	add_child(_gun)
	_gun.top_level = true
	_gun_root = _gun
	var spec: Dictionary = GUN_SPECS.get(weapon_id, GUN_SPECS["tommy"])
	var hand: Dictionary = LOOK_GUNS.get(weapon_id, LOOK_GUNS["tommy"])
	var glen: float = float(spec["len"])
	var real: Node3D = _npc_gun()
	if real == null:
		real = Env.real_model("gun_" + weapon_id)
	if real != null:
		var holder := Node3D.new()
		_gun.add_child(holder)
		holder.add_child(real)
		var aabb: AABB = _model_aabb_xf(real)
		if aabb.size.length() > 0.01:
			var longest: float = maxf(aabb.size.x, maxf(aabb.size.y, aabb.size.z))
			real.scale = real.scale * (glen / longest)
			if aabb.size.x >= aabb.size.z and aabb.size.x >= aabb.size.y:
				holder.rotation.y = PI * 0.5
			# Centre the scaled gun on the holder, then move the grip to the origin.
			real.position = -(real.basis * (aabb.position + aabb.size * 0.5))
			if _gun_barrel_back(real, holder.rotation.y) != bool(LOOK_GUN_FLIP.get(weapon_id, false)):
				holder.rotation.y += PI
			holder.position = Vector3(0, float(hand["up"]), -float(hand["g"]) * glen)
		for mi in real.find_children("*", "MeshInstance3D", true, false):
			(mi as MeshInstance3D).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	else:
		var proc := Node3D.new()
		_gun.add_child(proc)
		_build_gun(proc)
		muzzle.queue_free()
	muzzle = Marker3D.new()
	muzzle.name = "Muzzle"
	muzzle.position = Vector3(0, float(hand["up"]) + 0.01, -(0.5 + float(hand["g"])) * glen)
	_gun.add_child(muzzle)
	_build_flash()
	_gun.global_transform = Transform3D(global_basis, global_position + Vector3.UP * 1.3 - global_basis.z * 0.3)
	_pose = PoseScript.new()
	_pose.name = "ActorPose"
	_pose.set("gun", _gun)
	_pose.set("grip_l", Vector3(0, -0.045, float(hand["fore"]) * glen))
	_pose.set("mag_pos", Vector3(0, -0.1, float(hand["mag"]) * glen))
	_pose.set("stock", float(hand["stock"]) * glen)
	_pose.set("pistol", weapon_id == "m1911")
	_skel.add_child(_pose)
	_vis = VisibleOnScreenNotifier3D.new()
	_vis.aabb = AABB(Vector3(-0.8, 0.0, -1.2), Vector3(1.6, 2.1, 2.0))
	add_child(_vis)


func _npc_gun() -> Node3D:
	var path: String = str(NPC_GUN_GLB.get(weapon_id, ""))
	if path == "":
		return null
	if not _npc_gun_scenes.has(path):
		_npc_gun_scenes[path] = load(path) as PackedScene if ResourceLoader.exists(path) else null
	var ps: PackedScene = _npc_gun_scenes[path]
	return ps.instantiate() as Node3D if ps != null else null


## 8-way clip for a local move direction (x right, z back), rifle or pistol set; speed scale keeps the feet planted.
func _move_clip(local: Vector3, speed: float, crouched: bool) -> Array:
	var d: Vector3 = local.normalized() if local.length_squared() > 0.01 else Vector3.FORWARD
	var ang: float = atan2(d.x, -d.z)    # 0 = forward, +PI/2 = right
	var sector: int = int(round(ang / (PI * 0.25))) % 8
	if sector < 0:
		sector += 8
	if crouched:
		var cn: String = ["crouch_walk_f", "crouch_walk_r", "crouch_walk_r", "crouch_walk_b", "crouch_walk_b",
			"crouch_walk_b", "crouch_walk_l", "crouch_walk_l"][sector]
		return [cn, clampf(speed / CLIP_CROUCH_SPEED, 0.6, 1.4)]
	if weapon_id == "m1911":
		var running: bool = speed > 3.2
		var pn: String
		match sector:
			0, 1, 7:
				pn = "pistol_run_f" if running else "pistol_walk_f"
			3, 4, 5:
				pn = "pistol_run_b" if running else "pistol_walk_b"
			2:
				pn = "pistol_strafe_r"
			_:
				pn = "pistol_strafe_l"
		var ref: float = {"pistol_run_f": 4.28, "pistol_walk_f": 2.3, "pistol_run_b": 2.98, "pistol_walk_b": 1.27,
			"pistol_strafe_r": 2.18, "pistol_strafe_l": 1.93}[pn]
		return [pn, clampf(speed / ref, 0.6, 1.5)]
	var suf: String = ["f", "fr", "r", "br", "b", "bl", "l", "fl"][sector]
	if speed > 3.2:
		return ["rifle_run_" + suf, clampf(speed / CLIP_RUN_SPEED, 0.7, 1.3)]
	return ["rifle_walk_" + suf, clampf(speed / CLIP_WALK_SPEED, 0.6, 1.5)]


static var _barrel_back: Dictionary = {}


## True when the barrel of the aligned gun points to +Z (backwards): the muzzle end is the thinner end
## (stock or pistol grip hang lower at the back). Cached per weapon.
func _gun_barrel_back(real: Node3D, yaw: float) -> bool:
	if _barrel_back.has(weapon_id):
		return _barrel_back[weapon_id]
	var rot := Basis(Vector3.UP, yaw)
	var pts: PackedVector3Array = PackedVector3Array()
	for mi in real.find_children("*", "MeshInstance3D", true, false):
		var m3: MeshInstance3D = mi
		if m3.mesh == null:
			continue
		var t := Transform3D.IDENTITY
		var c: Node = m3
		while c != null and c != real.get_parent():
			if c is Node3D:
				t = (c as Node3D).transform * t
			c = c.get_parent()
		for si in m3.mesh.get_surface_count():
			var arr: Array = m3.mesh.surface_get_arrays(si)
			for v in (arr[Mesh.ARRAY_VERTEX] as PackedVector3Array):
				pts.append(rot * (t * v))
	var zmin: float = INF
	var zmax: float = -INF
	for v in pts:
		zmin = minf(zmin, v.z)
		zmax = maxf(zmax, v.z)
	var span: float = zmax - zmin
	var fy := Vector2(INF, -INF)
	var by := Vector2(INF, -INF)
	for v in pts:
		if v.z < zmin + span * 0.2:
			fy = Vector2(minf(fy.x, v.y), maxf(fy.y, v.y))
		elif v.z > zmax - span * 0.2:
			by = Vector2(minf(by.x, v.y), maxf(by.y, v.y))
	var back: bool = (fy.y - fy.x) > (by.y - by.x)    # the -Z end is the taller one: that is the stock
	_barrel_back[weapon_id] = back
	return back


## AABB of all meshes in model-root space (node transforms included, the root's own transform not).
func _model_aabb_xf(root: Node3D) -> AABB:
	var out := AABB()
	var first: bool = true
	for mi in root.find_children("*", "MeshInstance3D", true, false):
		var t := Transform3D.IDENTITY
		var c: Node = mi
		while c != null and c != root:
			if c is Node3D:
				t = (c as Node3D).transform * t
			c = c.get_parent()
		var a: AABB = t * (mi as MeshInstance3D).get_aabb()
		if first:
			out = a
			first = false
		else:
			out = out.merge(a)
	return out


func _drive_look(delta: float, speed: float) -> void:
	var now: float = Env.now()
	_recoil = maxf(0.0, _recoil - delta * 14.0)
	var actor: Node = get_parent()
	var st: String = str(actor.get("state")) if actor != null else ""
	var want_aim: float = 1.0 if (AIM_STATES.has(st) or now - _last_shot < 1.5) else 0.0
	if _reloading:
		want_aim = 0.6
	_aim_w = move_toward(_aim_w, want_aim, delta * 4.0)
	var crouched: bool = _crouch > 0.5
	var clip_crouch: bool = false
	if now < _hit_until:
		play_clip(_hit_clip, 0.08)
	elif speed > 0.3:
		var vel: Variant = actor.get("velocity") if actor != null else Vector3.ZERO
		var local: Vector3 = global_basis.inverse() * (vel as Vector3)
		local.y = 0.0
		var mc: Array = _move_clip(local, speed, crouched)
		play_clip(str(mc[0]), XFADE, float(mc[1]))
		clip_crouch = crouched
	elif crouched:
		play_clip(_c("crouch"))
		clip_crouch = true
	elif _aim_w > 0.5:
		play_clip(_c("aim"))
	else:
		play_clip(_c("idle"))
	if _pose == null:
		return
	# Crouch clips already crouch: the pose only adds the rest (lean, pitch, arms on the gun).
	_pose.set("crouch", 0.0 if clip_crouch else _crouch)
	_pose.set("lean", _lean)
	_pose.set("pitch", _pitch)
	_pose.set("flinch", _flinch)
	_pose.set("aim_w", _aim_w)
	_pose.set("recoil", _recoil)
	_pose.set("actor_basis", Basis(Vector3.UP, global_rotation.y))
	var rt: float = -1.0
	if _reloading and _reload_start >= 0.0:
		rt = clampf((now - _reload_start) / maxf(0.3, _reload_dur), 0.0, 1.0)
	_pose.set("reload_t", rt)
	var cam: Camera3D = get_viewport().get_camera_3d() if is_inside_tree() else null
	var far: bool = true
	var off: bool = true
	if cam != null:
		var dc: float = cam.global_position.distance_to(global_position)
		far = dc > 25.0
		off = dc > 60.0 or (_vis != null and not _vis.is_on_screen())
	_pose.set("lod_far", far)
	_pose.set("lod_off", off)


## Death clip by where the shot came from; the gun drops.
func _die_look(world_dir: Vector3) -> void:
	if _pose != null:
		_pose.set("legs_on", false)
		_pose.set("crouch", 0.0)
		_pose.set("lean", 0.0)
		_pose.set("reload_t", -1.0)
		var tw0: Tween = create_tween()
		tw0.tween_property(_pose, "arms_w", 0.0, 0.2)
	var d: Vector3 = global_basis.inverse() * world_dir    # local travel direction of the bullet
	d.y = 0.0
	var clip: String = "death_front"
	var actor: Node = get_parent()
	var head: bool = false
	if actor != null and actor.get("_last_headshot") is bool:
		head = bool(actor.get("_last_headshot"))
	if _crouch > 0.5:
		clip = "death_crouch"
	elif head:
		clip = "death_headshot"
	elif d.length_squared() > 0.01:
		d = d.normalized()
		if d.z < -0.5:
			clip = "death_back"       # bullet travels forward = shot in the back
		elif d.x < -0.6:
			clip = "death_right"      # bullet travels left = hit on the right side
	_cur_anim = ""
	play_clip(clip, 0.12, 1.0)
	_drop_look_gun()


func _drop_look_gun() -> void:
	if _gun == null:
		return
	if _pose != null:
		_pose.set("gun", null)
	var from: Transform3D = _gun.global_transform
	var floor_y: float = global_position.y + 0.04
	var side: Vector3 = global_basis.x * randf_range(0.3, 0.6) - global_basis.z * randf_range(0.2, 0.6)
	var to_pos: Vector3 = Vector3(from.origin.x, floor_y, from.origin.z) + side
	var flat: Basis = Basis(Vector3.UP, global_rotation.y + randf_range(-1.2, 1.2)) * Basis(Vector3.FORWARD, PI * 0.5)
	var tw: Tween = create_tween()
	tw.tween_method(func(k: float) -> void:
		if is_instance_valid(_gun):
			var p: Vector3 = from.origin.lerp(to_pos, k)
			p.y = lerpf(from.origin.y, floor_y, k * k)
			_gun.global_transform = Transform3D(from.basis.slerp(flat, k), p), 0.0, 1.0, 0.45)


## Kill-protected allies (Nicky): down for a while, then back up.
func knock_down() -> void:
	if not real_look:
		_flinch = 1.0
		return
	_dead = true
	if _pose != null:
		_pose.set("legs_on", false)
		_pose.set("arms_w", 0.0)
	_cur_anim = ""
	play_clip("death_front", 0.12, 1.0)


func get_up() -> void:
	_dead = false
	if not real_look:
		return
	if _pose != null:
		_pose.set("legs_on", true)
		var tw: Tween = create_tween()
		tw.tween_property(_pose, "arms_w", 1.0, 0.6)
	_cur_anim = ""
	play_clip("injured_idle", 0.6, 1.0)
	_hit_until = Env.now() + 1.2
	_hit_clip = "injured_idle"
