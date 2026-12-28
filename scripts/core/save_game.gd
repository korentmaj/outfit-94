class_name SaveGame
extends RefCounted
## v2 S7 save file (format: ARCHITECTURE.md "Save format"). The live dictionary is Game.save.
## File: user://outfit94_save.json, or --save=<abs path> (tests). Test runs without --save never touch the disk.
## Written atomically (.tmp, then rename) at every checkpoint and on SaveGame.save().
## Extra keys (core): "cp" = the last checkpoint's respawn data {id, xform, health, weapon}, "hints" = hint ids shown.

const DEFAULT_PATH := "user://outfit94_save.json"
const VERSION := 2


static func _game() -> Node:
	var ml: SceneTree = Engine.get_main_loop() as SceneTree
	return ml.root.get_node_or_null("Game") if ml != null else null


## Where the save lives; "" = memory only (test run without --save).
static func path() -> String:
	var g: Node = _game()
	var args: Dictionary = g.get("args") if g != null else {}
	if args.has("save") and str(args["save"]) != "1":
		return str(args["save"])
	if g != null and bool(g.get("test_mode")):
		return ""
	return DEFAULT_PATH


static func fresh() -> Dictionary:
	return {"version": VERSION, "mission": 1, "checkpoint": "", "m1": {}, "hints": [], "cp": {}}


## Reads the file into Game.save (fresh dictionary when missing or broken) and returns it.
static func load() -> Dictionary:
	var d: Dictionary = fresh()
	var p: String = path()
	if p != "" and FileAccess.file_exists(p):
		var v: Variant = JSON.parse_string(FileAccess.get_file_as_string(p))
		if v is Dictionary:
			d.merge(v as Dictionary, true)
	var g: Node = _game()
	if g != null:
		g.set("save", d)
	return d


## Writes Game.save atomically. No-op when path() is "".
static func save() -> void:
	var g: Node = _game()
	var p: String = path()
	if g == null or p == "":
		return
	var d: Dictionary = g.get("save")
	d["version"] = VERSION
	var tmp: String = p + ".tmp"
	var f: FileAccess = FileAccess.open(tmp, FileAccess.WRITE)
	if f == null:
		push_warning("SaveGame: cannot write " + tmp)
		return
	f.store_string(JSON.stringify(d, " "))
	f.close()
	var abs_tmp: String = ProjectSettings.globalize_path(tmp)
	var abs_p: String = ProjectSettings.globalize_path(p)
	if FileAccess.file_exists(p):
		DirAccess.remove_absolute(abs_p)
	DirAccess.rename_absolute(abs_tmp, abs_p)


## Mission-1 flag (key in Game.save["m1"]), e.g. set_flag("route", "C"). Not written until the next save().
static func set_flag(key: String, v: Variant) -> void:
	var g: Node = _game()
	if g == null:
		return
	var d: Dictionary = g.get("save")
	if not (d.get("m1") is Dictionary):
		d["m1"] = {}
	(d["m1"] as Dictionary)[key] = v


## Stores a checkpoint (id, where to respawn, the player's health and weapon state) and writes the file.
static func checkpoint(id: String, xform: Transform3D) -> void:
	var g: Node = _game()
	if g == null:
		return
	var d: Dictionary = g.get("save")
	var cp: Dictionary = {"id": id, "xform": xform_to_array(xform)}
	var p: Variant = g.get("player")
	if p is Node and is_instance_valid(p):
		cp["health"] = float((p as Node).get("health"))
		var w: Variant = (p as Node).get("weapon")
		if w is Node and (w as Node).has_method("snapshot"):
			cp["weapon"] = (w as Node).call("snapshot")
	d["checkpoint"] = id
	d["cp"] = cp
	save()


static func xform_to_array(t: Transform3D) -> Array:
	var b: Basis = t.basis
	return [b.x.x, b.x.y, b.x.z, b.y.x, b.y.y, b.y.z, b.z.x, b.z.y, b.z.z, t.origin.x, t.origin.y, t.origin.z]


static func array_to_xform(a: Array) -> Transform3D:
	if a.size() < 12:
		return Transform3D.IDENTITY
	var f: Array[float] = []
	for v: Variant in a:
		f.append(float(v))
	return Transform3D(Basis(Vector3(f[0], f[1], f[2]), Vector3(f[3], f[4], f[5]), Vector3(f[6], f[7], f[8])),
		Vector3(f[9], f[10], f[11]))
