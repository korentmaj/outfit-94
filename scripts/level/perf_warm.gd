extends RefCounted
## Perf: moves first-use costs out of the fight (RTX 2060 1080p, 1% low).
##  request()            at level build: threaded disk loads of every character look model and the enemy gun models,
##                       so the first wave does not load a 10 MB glb per new face on the main thread (20-60 ms each).
##  extra_sources(story) during the cold-open shader prewarm: installs the FX pack (its first install was a 180 ms
##                       stall on the first shot, then ~70 pipeline compiles), builds one muzzle rig per weapon and one
##                       copy of every character look, and returns these roots so mission1._prewarm compiles them too.
##  release()            after the prewarm frames: frees the look copies and the hidden muzzle rigs.

const LOOKS := "res://scripts/ai/char_looks.gd"
const GUNS := ["gun_tommy", "gun_m1911", "gun_ak", "gun_shotgun"]
const FX_PACK := "res://scripts/fx/pack/fx_pack.gd"
const FX_TEX_DIR := "res://scripts/fx/pack/textures/"
const FX_KINDS := ["wood", "concrete", "brick", "drywall", "metal", "glass", "fabric", "snow"]

static var _requested: bool = false
static var _done: bool = false        # the looks/rigs/decals are warmed once per run
static var _tmp: Array = []           # nodes freed by release()


static func _model_paths() -> PackedStringArray:
	var out := PackedStringArray()
	if not ResourceLoader.exists(LOOKS):
		return out
	var looks: Script = load(LOOKS)
	var t: Dictionary = looks.call("table")
	var dir: String = str(looks.get("DIR")) if looks.get("DIR") != null else "res://assets/private/characters/real/"
	var models: Dictionary = {str(t.get("_clips", "char_real_guard_1")): true}
	for k: Variant in t.keys():
		var v: Variant = t[k]
		if v is Dictionary and str(k).substr(0, 1) != "_" and str((v as Dictionary).get("model", "")) != "":
			models[str((v as Dictionary)["model"])] = true
	for m: String in models:
		out.append(dir + m + ".glb")
	var man: Dictionary = {}
	if FileAccess.file_exists("res://assets/manifest.json"):
		var j: Variant = JSON.parse_string(FileAccess.get_file_as_string("res://assets/manifest.json"))
		if j is Dictionary and (j as Dictionary).get("models") is Dictionary:
			man = (j as Dictionary)["models"]
	for g: String in GUNS:
		if man.has(g):
			out.append(str(man[g]))
	return out


## Start background loads (idempotent). load() of the same path later joins the threaded load.
static func request() -> void:
	if _requested:
		return
	_requested = true
	for p: String in _model_paths():
		if ResourceLoader.exists(p) and not ResourceLoader.has_cached(p):
			ResourceLoader.load_threaded_request(p, "", false)


## Roots for the shader prewarm: FX pack, hidden muzzle rigs, one copy of every look. Spreads the look builds over
## frames (a few per frame) so the cold open stays smooth.
static func extra_sources(host: Node) -> Array:
	request()
	var out: Array = []
	var tree: SceneTree = host.get_tree()
	var fxs: Script = load(FX_PACK) if ResourceLoader.exists(FX_PACK) else null
	var fx: Node = fxs.call("install") as Node if fxs else null
	if _done:
		return out
	_done = true
	if fx != null:
		out.append(fx)
		# decal textures: in memory now, so the first hit of a kind does not read PNGs mid-fight. Not held by
		# hidden decals: all 32 in the decal atlas cost +3..7 ms GPU per frame (snow decals sample that atlas)
		var tex: Array = []
		for k: String in FX_KINDS:
			for v: int in 2:
				for f: String in ["decal_%s_%d.png" % [k, v], "decal_%s_%d_n.png" % [k, v]]:
					if ResourceLoader.exists(FX_TEX_DIR + f):
						tex.append(load(FX_TEX_DIR + f))
		fx.set_meta("perf_warm_decal_tex", tex)
		# one muzzle rig per weapon under a hidden marker (the prewarm draws sub-pixel copies of its meshes)
		var rigs := Node3D.new()
		rigs.name = "PerfWarmMuzzles"
		rigs.visible = false
		rigs.position = Vector3(0, -500, 0)
		host.add_child(rigs)
		_tmp.append(rigs)
		for w: String in (fxs.get("WEAPONS") as Dictionary):
			var m := Node3D.new()
			rigs.add_child(m)
			fxs.call("muzzle", w, m)
		out.append(rigs)
	if ResourceLoader.exists(LOOKS):
		var looks: Script = load(LOOKS)
		var t: Dictionary = looks.call("table")
		var holder := Node3D.new()
		holder.name = "PerfWarmLooks"
		_tmp.append(holder)
		var i: int = 0
		for k: Variant in t.keys():
			if not (t[k] is Dictionary) or str(k).substr(0, 1) == "_":
				continue
			var n: Variant = looks.call("make", str(k))
			if n is Node3D:
				holder.add_child(n)
			i += 1
			if i % 3 == 0:
				await tree.process_frame
		out.append(holder)
	return out


static func release() -> void:
	for n: Variant in _tmp:
		if is_instance_valid(n):
			(n as Node).queue_free()
	_tmp.clear()
