class_name Assets
extends RefCounted
## Static asset access by MANIFEST id (res://assets/manifest.json). Every call has a primitive fallback.
## Manifest format:
## {"models":{id:path},"materials":{id:{albedo,normal,roughness,ao,uv_scale,triplanar}},"sounds":{id:path},
##  "voice":{id:{path,text,team}},"anims":{model_id:{idle,walk,run,crouch,shoot,hit,death,reload}}}

const MANIFEST_PATH := "res://assets/manifest.json"
const SWARM_AUDIO := "res://scripts/core/swarm_audio.gd"

static var _manifest: Dictionary = {}
static var _loaded: bool = false
static var _scenes: Dictionary = {}     # id -> PackedScene or null
static var _materials: Dictionary = {}  # key -> Material
static var _sounds: Dictionary = {}     # id -> AudioStream or null
static var _textures: Dictionary = {}   # path -> Texture2D or null

## Flat fallback colours by id keyword (first match wins).
const FALLBACK_COLORS := [
	["wood", Color(0.36, 0.22, 0.12)], ["floor", Color(0.3, 0.2, 0.12)], ["drywall", Color(0.78, 0.75, 0.68)],
	["plaster", Color(0.78, 0.75, 0.68)], ["wallpaper", Color(0.45, 0.12, 0.1)], ["brick", Color(0.45, 0.2, 0.14)],
	["concrete", Color(0.5, 0.5, 0.48)], ["asphalt", Color(0.12, 0.12, 0.13)], ["snow", Color(0.92, 0.94, 0.98)],
	["metal", Color(0.4, 0.41, 0.43)], ["car", Color(0.1, 0.1, 0.11)], ["glass", Color(0.6, 0.7, 0.75, 0.25)],
	["fabric", Color(0.5, 0.08, 0.08)], ["tile", Color(0.85, 0.85, 0.82)], ["marble", Color(0.88, 0.86, 0.82)],
]


static func _ensure() -> void:
	if _loaded:
		return
	_loaded = true
	if not FileAccess.file_exists(MANIFEST_PATH):
		return
	var txt: String = FileAccess.get_file_as_string(MANIFEST_PATH)
	var parsed: Variant = JSON.parse_string(txt)
	if parsed is Dictionary:
		_manifest = parsed
	else:
		push_warning("Assets: manifest.json did not parse")


static func manifest() -> Dictionary:
	_ensure()
	return _manifest


static func _section(name: String) -> Dictionary:
	_ensure()
	var s: Variant = _manifest.get(name, {})
	return s if s is Dictionary else {}


static func has_model(id: String) -> bool:
	return _scene(id) != null


static func anims(model_id: String) -> Dictionary:
	var a: Variant = _section("anims").get(model_id, {})
	return a if a is Dictionary else {}


static func voice(id: String) -> Dictionary:
	var v: Variant = _section("voice").get(id, {})
	return v if v is Dictionary else {}


static func _scene(id: String) -> PackedScene:
	if _scenes.has(id):
		return _scenes[id]
	var ps: PackedScene = null
	var path: String = str(_section("models").get(id, ""))
	if path != "":
		if ResourceLoader.exists(path):
			ps = load(path) as PackedScene
		elif path.get_extension().to_lower() in ["glb", "gltf"] and FileAccess.file_exists(path):
			ps = _load_gltf_runtime(path)
	_scenes[id] = ps
	return ps


static func _load_gltf_runtime(path: String) -> PackedScene:
	var doc := GLTFDocument.new()
	var state := GLTFState.new()
	if doc.append_from_file(ProjectSettings.globalize_path(path), state) != OK:
		return null
	var root: Node = doc.generate_scene(state)
	if root == null:
		return null
	_own_all(root, root)
	var ps := PackedScene.new()
	ps.pack(root)
	root.free()
	return ps


static func _own_all(n: Node, owner: Node) -> void:
	for c in n.get_children():
		c.owner = owner
		_own_all(c, owner)


## Instantiates the model, or a grey primitive named after the id.
static func model(id: String) -> Node3D:
	var ps: PackedScene = _scene(id)
	if ps != null:
		var inst: Node = ps.instantiate()
		if inst is Node3D:
			return inst
		var wrap := Node3D.new()
		wrap.add_child(inst)
		return wrap
	var mi := MeshInstance3D.new()
	mi.name = id
	var box := BoxMesh.new()
	box.size = Vector3(0.5, 0.5, 0.5)
	mi.mesh = box
	mi.material_override = material(id)
	return mi


static func material(id: String, triplanar: bool = false) -> Material:
	var key: String = id + ("#t" if triplanar else "")
	if _materials.has(key):
		return _materials[key]
	var m := StandardMaterial3D.new()
	var def: Variant = _section("materials").get(id, null)
	var used_tex: bool = false
	if def is Dictionary:
		var d: Dictionary = def
		var alb: Texture2D = _texture(str(d.get("albedo", "")))
		if alb != null:
			m.albedo_texture = alb
			used_tex = true
		var nrm: Texture2D = _texture(str(d.get("normal", "")))
		if nrm != null:
			m.normal_enabled = true
			m.normal_texture = nrm
		var rough: Texture2D = _texture(str(d.get("roughness", "")))
		if rough != null:
			m.roughness_texture = rough
			m.roughness_texture_channel = BaseMaterial3D.TEXTURE_CHANNEL_GREEN
		var ao: Texture2D = _texture(str(d.get("ao", "")))
		if ao != null:
			m.ao_enabled = true
			m.ao_texture = ao
		var uvs: float = float(d.get("uv_scale", 1.0))
		if triplanar or bool(d.get("triplanar", false)):
			m.uv1_triplanar = true
			m.uv1_world_triplanar = true
			m.uv1_scale = Vector3.ONE * uvs * 0.5
		else:
			m.uv1_scale = Vector3(uvs, uvs, uvs)
		m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	if not used_tex:
		var c: Color = Color(0.55, 0.55, 0.55)
		var lid: String = id.to_lower()
		for pair in FALLBACK_COLORS:
			if lid.contains(str(pair[0])):
				c = pair[1]
				break
		m.albedo_color = c
		m.roughness = 0.85
		if lid.contains("metal") or lid.contains("car"):
			m.metallic = 0.6
			m.roughness = 0.45
		if c.a < 1.0:
			m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
			m.roughness = 0.05
	_materials[key] = m
	return m


static func _texture(path: String) -> Texture2D:
	if path == "":
		return null
	if _textures.has(path):
		return _textures[path]
	var t: Texture2D = null
	if ResourceLoader.exists(path):
		t = load(path) as Texture2D
	elif FileAccess.file_exists(path):
		var img := Image.load_from_file(ProjectSettings.globalize_path(path))
		if img != null and not img.is_empty():
			img.generate_mipmaps()
			t = ImageTexture.create_from_image(img)
	_textures[path] = t
	return t


## Sound by id from "sounds" or "voice". Cached; null when missing.
static func sound(id: String) -> AudioStream:
	if _sounds.has(id):
		return _sounds[id]
	var path: String = str(_section("sounds").get(id, ""))
	if path == "":
		var v: Dictionary = voice(id)
		path = str(v.get("path", ""))
	var s: AudioStream = null
	if path != "":
		if ResourceLoader.exists(path):
			s = load(path) as AudioStream
		elif FileAccess.file_exists(path):
			var abs_path: String = ProjectSettings.globalize_path(path)
			match path.get_extension().to_lower():
				"ogg":
					s = AudioStreamOggVorbis.load_from_file(abs_path)
				"wav":
					s = AudioStreamWAV.load_from_file(abs_path)
				"mp3":
					s = AudioStreamMP3.load_from_file(abs_path)
	if s == null and ResourceLoader.exists(SWARM_AUDIO):
		s = (load(SWARM_AUDIO) as Script).call("stream", id)   # swarm audio-design pack
	_sounds[id] = s
	return s
