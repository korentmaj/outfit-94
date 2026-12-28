extends RefCounted
## Character looks: real Rocketbox people (assets/private/characters/real, Bip01 skeleton, one shared clip
## library) dressed per look from the manifest "characters" section: body tint, hat (fedora / knit cap),
## scarf, scale. Faction colour rule (playtest, friend vs foe at a glance): crew = dark suits, warm tint, fedoras;
## bratva = track/denim/wool jackets, cold tint, knit caps.
##
## API (static):
##   pick(faction, display_name, seed) -> String       look id for an actor (named cast first, then the pool)
##   look(id) -> Dictionary                             manifest entry ({} when unknown)
##   make(id) -> Node3D                                 dressed model with AnimationPlayer (null = no asset)
##   display_name(id) -> String
## Cutscenes may call make(id) directly and play any clip of the README list (sit_idle, talk, idle ...).

const DIR := "res://assets/private/characters/real/"
const SECTION := "characters"

## Built-in table, used when the manifest has no "characters" section (keeps the game running on old manifests).
const DEFAULT := {
	"_clips": "char_real_guard_1",
	"_pools": {
		"crew": ["crew_grunt_1", "crew_grunt_2", "crew_grunt_3", "crew_grunt_4", "crew_grunt_5", "crew_grunt_6", "crew_grunt_7", "crew_grunt_8"],
		"bratva": ["bratva_grunt_1", "bratva_grunt_2", "bratva_grunt_3", "bratva_grunt_4", "bratva_grunt_5", "bratva_grunt_6", "bratva_grunt_7", "bratva_grunt_8"],
		"civilian": ["civ_oldman"],
	},
	"_named": {"vito": "vito", "vito russo": "vito", "don": "vito", "boss": "vito", "nicky": "nicky", "nicky bellini": "nicky",
		"sal": "sal", "sal amato": "sal", "frankie": "frankie", "frankie lupo": "frankie", "paulie": "paulie",
		"paulie greco": "paulie", "carlo": "carlo", "carlo morelli": "carlo", "arkady": "arkady", "arkady volkov": "arkady"},
}

static var _table: Dictionary = {}
static var _loaded: bool = false
static var _scenes: Dictionary = {}       # model -> PackedScene (or null)
static var _clip_lib: AnimationLibrary = null
static var _clip_checked: bool = false
static var _mats: Dictionary = {}         # key -> Material
static var _meshes: Dictionary = {}       # prop key -> Mesh
static var _head_top: Dictionary = {}     # model -> Vector3 (model space)


static func table() -> Dictionary:
	if _loaded:
		return _table
	_loaded = true
	var m: Dictionary = {}
	var path: String = "res://assets/manifest.json"
	if FileAccess.file_exists(path):
		var v: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
		if v is Dictionary and (v as Dictionary).get(SECTION) is Dictionary:
			m = (v as Dictionary)[SECTION]
	_table = m if not m.is_empty() else DEFAULT
	for k in DEFAULT.keys():
		if not _table.has(k):
			_table[k] = DEFAULT[k]
	return _table


static func look(id: String) -> Dictionary:
	var v: Variant = table().get(id, {})
	return v if v is Dictionary else {}


static func display_name(id: String) -> String:
	return str(look(id).get("display_name", ""))


static func has_assets() -> bool:
	return ResourceLoader.exists(DIR + str(table().get("_clips", "char_real_guard_1")) + ".glb")


## Named cast first ("Nicky", "Sal Amato" ...), then a pool entry by seed.
static func pick(faction: String, name: String, seed: int) -> String:
	var named: Dictionary = table().get("_named", {})
	var key: String = name.strip_edges().to_lower()
	if named.has(key):
		return str(named[key])
	var pools: Dictionary = table().get("_pools", {})
	var pool: Array = pools.get(faction, pools.get("crew", []))
	if pool.is_empty():
		return ""
	return str(pool[absi(seed) % pool.size()])


static func _scene(model: String) -> PackedScene:
	if _scenes.has(model):
		return _scenes[model]
	var p: String = DIR + model + ".glb"
	var ps: PackedScene = load(p) as PackedScene if ResourceLoader.exists(p) else null
	_scenes[model] = ps
	return ps


## The shared clip library (all looks share the Bip01 skeleton and the same 63 clips).
static func clip_library() -> AnimationLibrary:
	if _clip_checked:
		return _clip_lib
	_clip_checked = true
	var ps: PackedScene = _scene(str(table().get("_clips", "char_real_guard_1")))
	if ps == null:
		return null
	var n: Node = ps.instantiate()
	var ap: AnimationPlayer = n.find_child("AnimationPlayer", true, false) as AnimationPlayer
	if ap != null and ap.has_animation_library(&""):
		_clip_lib = ap.get_animation_library(&"")
		for nm in _clip_lib.get_animation_list():
			var an: Animation = _clip_lib.get_animation(nm)
			# Hit reacts and deaths must not loop; everything the README marks as loop already does.
			if str(nm).begins_with("hit_") or str(nm).begins_with("death_"):
				an.loop_mode = Animation.LOOP_NONE
	n.free()
	return _clip_lib


## Dressed model for a look id: Node3D root (faces -Z, origin between the feet) with Armature/Skeleton3D,
## Body and an AnimationPlayer that has every clip. Null when the asset is missing.
static func make(id: String) -> Node3D:
	var L: Dictionary = look(id)
	if L.is_empty():
		return null
	var model: String = str(L.get("model", ""))
	var ps: PackedScene = _scene(model)
	if ps == null:
		return null
	var root: Node3D = ps.instantiate() as Node3D
	if root == null:
		return null
	root.name = "Look_" + id
	var ap: AnimationPlayer = root.find_child("AnimationPlayer", true, false) as AnimationPlayer
	if ap == null:
		ap = AnimationPlayer.new()
		ap.name = "AnimationPlayer"
		root.add_child(ap)
	if not ap.has_animation(&"rifle_aim"):
		var lib: AnimationLibrary = clip_library()
		if lib != null:
			if ap.has_animation_library(&""):
				ap.remove_animation_library(&"")
			ap.add_animation_library(&"", lib)
	var sc: float = float(L.get("scale", 1.0))
	root.scale = Vector3.ONE * sc
	var skel: Skeleton3D = root.find_child("Skeleton3D", true, false) as Skeleton3D
	var body: MeshInstance3D = root.find_child("Body", true, false) as MeshInstance3D
	if body != null:
		_tint(body, model, L)
	if skel != null and body != null:
		_dress(root, skel, body, model, L)
	root.set_meta("look_id", id)
	return root


# ---------------------------------------------------------------- tint

static func _col(v: Variant, def: Color) -> Color:
	if v is Array and (v as Array).size() >= 3:
		var a: Array = v
		return Color(float(a[0]), float(a[1]), float(a[2]), float(a[3]) if a.size() > 3 else 1.0)
	if v is String and str(v) != "":
		return Color.html(str(v))
	return def


## Multiplies the clothes (body surface) by "tint"; the face keeps its colour ("skin" tints it lightly).
static func _tint(body: MeshInstance3D, model: String, L: Dictionary) -> void:
	var mesh: Mesh = body.mesh
	if mesh == null:
		return
	var tint: Color = _col(L.get("tint"), Color.WHITE)
	var skin: Color = _col(L.get("skin"), Color.WHITE)
	for i in mesh.get_surface_count():
		var m: Material = mesh.surface_get_material(i)
		if not (m is StandardMaterial3D):
			continue
		var nm: String = m.resource_name.to_lower()
		var t: Color = tint if nm.contains("body") else (skin if nm.contains("head") else Color.WHITE)
		if t == Color.WHITE:
			continue
		var key: String = "%s|%d|%s" % [model, i, t.to_html()]
		if not _mats.has(key):
			var d: StandardMaterial3D = (m as StandardMaterial3D).duplicate()
			d.albedo_color = (m as StandardMaterial3D).albedo_color * t
			_mats[key] = d
		body.set_surface_override_material(i, _mats[key])


# ---------------------------------------------------------------- props

static func _xform_to(n: Node, root: Node) -> Transform3D:
	var t := Transform3D.IDENTITY
	var c: Node = n
	while c != null and c != root:
		if c is Node3D:
			t = (c as Node3D).transform * t
		c = c.get_parent()
	return t


## Top of the head (hair included) in model space, from the bind-pose vertices of the head + hair surfaces.
static func _top(root: Node3D, body: MeshInstance3D, model: String) -> Vector3:
	if _head_top.has(model):
		return _head_top[model]
	var mesh: Mesh = body.mesh
	var top: float = -1e9
	var pts: PackedVector3Array = PackedVector3Array()
	for i in mesh.get_surface_count():
		var m: Material = mesh.surface_get_material(i)
		var nm: String = m.resource_name.to_lower() if m != null else ""
		if not (nm.contains("head") or nm.contains("hair")):
			continue
		var arr: Array = mesh.surface_get_arrays(i)
		var v: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
		pts.append_array(v)
		for p in v:
			top = maxf(top, p.y)
	var xf: Transform3D = _xform_to(body, root)
	var sum := Vector3.ZERO
	var n: int = 0
	for p in pts:
		if p.y > top - 0.05:
			sum += p
			n += 1
	var c: Vector3 = sum / float(maxi(n, 1)) if n > 0 else Vector3(0, 1.8, 0)
	c.y = top
	var out: Vector3 = xf * c
	_head_top[model] = out
	return out


static func _attach(skel: Skeleton3D, bone_name: String, node: Node3D, model_pos: Transform3D, root: Node3D) -> void:
	var bi: int = skel.find_bone(bone_name)
	if bi < 0:
		return
	var ba := BoneAttachment3D.new()
	ba.name = "Att_" + node.name
	ba.bone_idx = bi
	skel.add_child(ba)
	ba.add_child(node)
	var bone_model: Transform3D = _xform_to(skel, root) * skel.get_bone_global_rest(bi)
	node.transform = bone_model.affine_inverse() * model_pos


static func _dress(root: Node3D, skel: Skeleton3D, body: MeshInstance3D, model: String, L: Dictionary) -> void:
	var hat: String = str(L.get("hat", ""))
	var top: Vector3 = _top(root, body, model)
	if hat != "":
		var hc: Color = _col(L.get("hat_color"), Color(0.06, 0.055, 0.05))
		var mi := MeshInstance3D.new()
		mi.name = "Hat"
		var pos: Vector3
		var tilt: float = 0.0
		match hat:
			"fedora":
				mi.mesh = _fedora_mesh()
				mi.material_override = _felt(hc, 0.82)
				var band := MeshInstance3D.new()
				band.mesh = _band_mesh()
				band.material_override = _felt(_col(L.get("band_color"), Color(0.02, 0.018, 0.016)), 0.55)
				mi.add_child(band)
				pos = top + Vector3(0, -0.072, -0.008)
				tilt = -0.09
			_:
				mi.mesh = _beanie_mesh()
				mi.material_override = _knit(hc)
				# cuff at the top of the ears, crown 3 cm over the scalp, pulled down at the back
				pos = top + Vector3(0, -0.128, 0.004)
				tilt = 0.16
		var t := Transform3D(Basis(Vector3.RIGHT, tilt), pos)
		_attach(skel, "Bip01 Head", mi, t, root)
	if L.has("scarf"):
		var sc: Color = _col(L.get("scarf"), Color(0.5, 0.05, 0.04))
		var s := MeshInstance3D.new()
		s.name = "Scarf"
		s.mesh = _scarf_mesh()
		# silk / wool scarf: matte, no rim fuzz (the rim on a cream scarf glowed like a white napkin)
		var sm: StandardMaterial3D = _knit(sc * Color(0.55, 0.53, 0.5)).duplicate()   # cream read as a lit white collar at 0.78
		sm.rim_enabled = false
		sm.roughness = 0.9
		s.material_override = sm
		var ni: int = skel.find_bone("Bip01 Neck")
		if ni >= 0:
			var neck: Vector3 = (_xform_to(skel, root) * skel.get_bone_global_rest(ni)).origin
			_attach(skel, "Bip01 Neck", s, Transform3D(Basis.IDENTITY, Vector3(top.x, neck.y + 0.02, top.z + 0.01)), root)


static func _felt(c: Color, rough: float) -> StandardMaterial3D:
	var key: String = "felt|%s|%.2f" % [c.to_html(), rough]
	if not _mats.has(key):
		var m := StandardMaterial3D.new()
		m.albedo_color = c
		m.roughness = rough
		m.specular_mode = BaseMaterial3D.SPECULAR_SCHLICK_GGX
		m.rim_enabled = true          # soft fuzz on felt / wool edges
		m.rim = 0.35
		m.rim_tint = 0.6
		var nt := NoiseTexture2D.new()
		var fn := FastNoiseLite.new()
		fn.frequency = 0.15
		nt.noise = fn
		nt.as_normal_map = true
		nt.bump_strength = 2.0
		nt.width = 128
		nt.height = 128
		nt.seamless = true
		m.normal_enabled = true
		m.normal_texture = nt
		m.normal_scale = 0.35
		m.uv1_scale = Vector3(8, 2, 1)
		_mats[key] = m
	return _mats[key]


static func _knit(c: Color) -> StandardMaterial3D:
	var key: String = "knit|%s" % c.to_html()
	if not _mats.has(key):
		var m: StandardMaterial3D = _felt(c, 0.95).duplicate()
		var nt := NoiseTexture2D.new()
		var fn := FastNoiseLite.new()
		fn.frequency = 0.08
		nt.noise = fn
		nt.as_normal_map = true
		nt.bump_strength = 6.0
		nt.width = 128
		nt.height = 128
		nt.seamless = true
		m.normal_enabled = true
		m.normal_texture = nt
		m.normal_scale = 0.8
		m.uv1_scale = Vector3(34, 3, 1)   # stretched noise = vertical knit ribs
		_mats[key] = m
	return _mats[key]


## Per-vertex height offset of a lathe ring point; a = 0 is the front (-Z).
static func _deform(kind: String, a: float, i: int, r: float) -> float:
	var front: float = maxf(0.0, cos(a))
	var back: float = maxf(0.0, -cos(a))
	var side: float = absf(sin(a))
	match kind:
		"fedora":
			if i >= 7:   # brim: snapped down at the front, curled up at the sides, a little up at the back
				var k: float = clampf((r - 0.11) / 0.06, 0.0, 1.0)
				return k * (0.022 * side * side - 0.018 * front * front + 0.006 * back)
			if i >= 1 and i <= 3:   # crown top: front pinch dents (apex kept flat: no star-shaped shading pole)
				return -0.012 * front * front * (1.0 - float(i) / 4.0) - 0.004 * pow(absf(sin(a * 2.0)), 4.0)
		"beanie":
			return (-0.012 * back if i >= 6 else 0.0) + (0.008 * front if i >= 7 else 0.0)
		"scarf":
			return -0.03 * front
	return 0.0


## Lathe: profile [(r, y)], 40 segments, oval x/z scale, per-vertex _deform(kind).
static func _lathe(profile: Array, sx: float, sz: float, kind: String) -> ArrayMesh:
	var seg: int = 40
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	st.set_smooth_group(0)
	var rows: Array = []
	for s in seg + 1:
		var a: float = TAU * float(s) / float(seg)
		var row: Array = []
		for i in profile.size():
			var pr: Vector2 = profile[i]
			var dy: float = _deform(kind, a, i, pr.x)
			row.append(Vector3(sin(a) * pr.x * sx, pr.y + dy, -cos(a) * pr.x * sz))
		rows.append(row)
	for s in seg:
		for i in profile.size() - 1:
			var a0: Vector3 = rows[s][i]
			var a1: Vector3 = rows[s][i + 1]
			var b0: Vector3 = rows[s + 1][i]
			var b1: Vector3 = rows[s + 1][i + 1]
			var u0: float = float(s) / float(seg)
			var u1: float = float(s + 1) / float(seg)
			var v0: float = float(i) / float(profile.size() - 1)
			var v1: float = float(i + 1) / float(profile.size() - 1)
			# Godot front faces wind clockwise: a0 -> b1 -> b0 faces outward (the old order rendered the
			# crown inside out, so the bald head showed through and the hat looked like it floated)
			st.set_uv(Vector2(u0, v0)); st.add_vertex(a0)
			st.set_uv(Vector2(u1, v1)); st.add_vertex(b1)
			st.set_uv(Vector2(u1, v0)); st.add_vertex(b0)
			st.set_uv(Vector2(u0, v0)); st.add_vertex(a0)
			st.set_uv(Vector2(u0, v1)); st.add_vertex(a1)
			st.set_uv(Vector2(u1, v1)); st.add_vertex(b1)
	st.generate_normals()
	st.generate_tangents()
	return st.commit()


## Fedora: pinched crown with a centre crease, band line, snap brim (down at the front, up at the sides).
static func _fedora_mesh() -> Mesh:
	if _meshes.has("fedora"):
		return _meshes["fedora"]
	var prof: Array = [Vector2(0.0, 0.088), Vector2(0.03, 0.1), Vector2(0.065, 0.112), Vector2(0.09, 0.108),
		Vector2(0.101, 0.085), Vector2(0.106, 0.045), Vector2(0.109, 0.004), Vector2(0.125, -0.002),
		Vector2(0.155, -0.006), Vector2(0.172, 0.0), Vector2(0.17, 0.007), Vector2(0.15, 0.004),
		Vector2(0.12, 0.006), Vector2(0.1095, 0.008)]
	var m: ArrayMesh = _lathe(prof, 0.9, 1.06, "fedora")
	_meshes["fedora"] = m
	return m


static func _band_mesh() -> Mesh:
	if _meshes.has("band"):
		return _meshes["band"]
	var prof: Array = [Vector2(0.1105, 0.004), Vector2(0.108, 0.03), Vector2(0.1065, 0.034)]
	var m: ArrayMesh = _lathe(prof, 0.9, 1.06, "")
	_meshes["band"] = m
	return m


## Knit watch cap with a folded cuff.
static func _beanie_mesh() -> Mesh:
	if _meshes.has("beanie"):
		return _meshes["beanie"]
	# origin = bottom of the cuff; thick rolled cuff (2 cm proud of the body), soft dome
	var prof: Array = [Vector2(0.0, 0.17), Vector2(0.035, 0.168), Vector2(0.068, 0.158), Vector2(0.092, 0.137),
		Vector2(0.106, 0.108), Vector2(0.111, 0.078), Vector2(0.112, 0.056), Vector2(0.121, 0.054),
		Vector2(0.124, 0.03), Vector2(0.122, 0.006), Vector2(0.114, -0.002), Vector2(0.104, -0.002)]
	var m: ArrayMesh = _lathe(prof, 0.93, 1.05, "beanie")
	_meshes["beanie"] = m
	return m


## Scarf: a thick wrap round the neck (ends tucked into the coat).
static func _scarf_mesh() -> Mesh:
	if _meshes.has("scarf"):
		return _meshes["scarf"]
	var prof: Array = [Vector2(0.075, -0.035), Vector2(0.095, -0.03), Vector2(0.1, 0.0), Vector2(0.093, 0.03),
		Vector2(0.072, 0.035), Vector2(0.066, 0.0), Vector2(0.075, -0.035)]
	# wrap only: the ends are tucked into the coat (two flat boxes on the chest read as a white napkin)
	var m: ArrayMesh = _lathe(prof, 1.05, 1.0, "scarf")
	_meshes["scarf"] = m
	return m
