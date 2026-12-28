extends RefCounted
## v2 S8 section loader (called by Level.load_section(name), await it):
## fade out 0.4 s -> free the previous section (player + living crew allies stay) -> build the new section into the
## Level builder roots -> bake nav only for the section's bounds -> place player + Nicky -> fade in ->
## Game.section_loaded.emit(name) (+ Game.log_event("section")).
## A section is a Node3D script with: build(level), start(), vars spawn: Transform3D, nicky_spawn: Vector3,
## nav_aabb: AABB, bot_route: Array, bot_actions: Dictionary, tour_points: Array. It is added as Level/Section.
## Also the shared calls sections make (objective, checkpoint, hint, step) with fallbacks while core's API is missing.

const SECTIONS := {
	"roofs": "res://scripts/level/sections/roofs.gd",
	"safehouse": "res://scripts/level/sections/safehouse.gd",
}
const FADE_S := 0.4

static var _held: Dictionary = {}     # section -> prefetched resources, referenced until that section is built
static var _prefetching: Dictionary = {}
const V1_STORY := "res://scripts/level/story.gd"


static func load_section(level: Node3D, sec: String) -> void:
	if not SECTIONS.has(sec):
		push_error("[sections] unknown section " + sec + " (restaurant/sewer/chase are other agents')")
		return
	if bool(level.get_meta("section_loading", false)):
		return
	level.set_meta("section_loading", true)
	var tree: SceneTree = level.get_tree()
	var fade: ColorRect = _fade_rect(level)
	await _fade(fade, 1.0, FADE_S)
	var t0: int = Time.get_ticks_usec()
	_clear(level)
	await tree.process_frame
	await tree.physics_frame
	var scr: Script = load(SECTIONS[sec]) as Script
	if scr == null or not scr.can_instantiate():
		push_error("[sections] cannot load " + SECTIONS[sec])
		await _fade(fade, 0.0, FADE_S)
		fade.get_parent().queue_free()
		level.set_meta("section_loading", false)
		return
	var dir: Node3D = scr.new()
	dir.name = "Section"
	level.add_child(dir)
	dir.call("build", level)
	var build_ms: float = float(Time.get_ticks_usec() - t0) / 1000.0
	var t1: int = Time.get_ticks_usec()
	_bake_nav(level, dir.get("nav_aabb"), float(dir.get("nav_agent_radius")) if dir.get("nav_agent_radius") != null else 0.4)
	var nav_ms: float = float(Time.get_ticks_usec() - t1) / 1000.0
	(level.get("bot_route") as Array).assign(dir.get("bot_route"))
	level.set("bot_actions", (dir.get("bot_actions") as Dictionary).duplicate())
	(level.get("tour_points") as Array).assign(dir.get("tour_points"))
	level.set("player_spawn", dir.get("spawn"))
	level.set("has_checkpoint", false)
	level.set_meta("section", sec)
	_place_cast(level, dir)
	await tree.physics_frame
	dir.call("start")
	print("[sections] %s built in %.0f ms, nav %.0f ms (%d polys), lights %d (shadowed %d)" % [sec, build_ms, nav_ms,
		(level.get("nav_region") as NavigationRegion3D).navigation_mesh.get_polygon_count(),
		int(level.get("b").get("lights_made")), int(level.get("b").get("shadow_used"))])
	var story: Node = level.get("story")
	if story and story.has_method("_prewarm"):   # compile the section's shaders behind the black fade (no first-look hitch)
		await story.call("_prewarm", level, 4)
	await _fade(fade, 0.0, FADE_S)
	fade.get_parent().queue_free()
	level.set_meta("section_loading", false)
	_held.erase(sec)
	_prefetching.erase(sec)
	var g: Node = level.get_node_or_null("/root/Game")
	if g:
		g.call("log_event", "section", {"name": sec, "build_ms": snappedf(build_ms, 1.0), "nav_ms": snappedf(nav_ms, 1.0)})
		if g.has_signal("section_loaded"):
			g.emit_signal("section_loaded", sec)


# ---------------------------------------------------------------- prefetch

## Starts threaded loads of everything section `sec` instances (its PRELOAD const), so load_section() later builds
## from memory instead of disk (the roofs read ~15 s of glb/texture data cold). Call it a minute before the load:
## hub_exit.gd does it for "roofs" when the restaurant is built, roofs.gd for "safehouse" at its start.
static func prefetch(node: Node, sec: String) -> void:
	if not SECTIONS.has(sec) or _prefetching.has(sec):
		return
	var lv: Node = node.get_tree().get_first_node_in_group("level")
	if lv and (String(lv.get_meta("section", "")) == sec or bool(lv.get_meta("section_loading", false))):
		return
	_prefetching[sec] = true
	var scr: GDScript = load(SECTIONS[sec]) as GDScript
	if scr == null:
		return
	var list: Array = scr.get_script_constant_map().get("PRELOAD", [])
	var models: Dictionary = {}
	if ResourceLoader.exists("res://assets/manifest.json"):
		var mj: Variant = JSON.parse_string(FileAccess.get_file_as_string("res://assets/manifest.json"))
		if mj is Dictionary and (mj as Dictionary).get("models") is Dictionary:
			models = mj["models"]
	var paths: Array = []
	for p: String in list:
		var path: String = String(models.get(p.substr(9), "")) if p.begins_with("manifest:") else p
		if path != "" and ResourceLoader.exists(path) and not ResourceLoader.has_cached(path):
			paths.append(path)
	var tree: SceneTree = node.get_tree()
	var t0: int = Time.get_ticks_msec()
	# perf: one resource at a time. All at once, their mesh uploads + pipeline compiles land on the main thread in
	# one frame (a 200-250 ms hitch mid-fight on the RTX 2060); one by one each costs a few ms.
	for path: String in paths:
		if not _prefetching.has(sec):   # the section got built meanwhile
			break
		if ResourceLoader.load_threaded_request(path, "", true) != OK:
			continue
		while true:
			await tree.process_frame
			var st: int = ResourceLoader.load_threaded_get_status(path)
			if st == ResourceLoader.THREAD_LOAD_LOADED:
				(_held.get_or_add(sec, []) as Array).append(ResourceLoader.load_threaded_get(path))
				break
			if st == ResourceLoader.THREAD_LOAD_FAILED or st == ResourceLoader.THREAD_LOAD_INVALID_RESOURCE:
				break
	print("[sections] prefetched %s: %d resources in %d ms" % [sec, list.size(), Time.get_ticks_msec() - t0])


# ---------------------------------------------------------------- fade

static func _fade_rect(level: Node3D) -> ColorRect:
	var layer := CanvasLayer.new()
	layer.name = "SectionFade"
	layer.layer = 95
	layer.process_mode = Node.PROCESS_MODE_ALWAYS
	var r := ColorRect.new()
	r.color = Color(0, 0, 0, 1)
	r.modulate.a = 0.0
	r.mouse_filter = Control.MOUSE_FILTER_IGNORE
	r.set_anchors_preset(Control.PRESET_FULL_RECT)
	layer.add_child(r)
	level.get_tree().root.add_child(layer)
	return r


static func _fade(r: ColorRect, to: float, dur: float) -> void:
	var tw: Tween = r.create_tween()
	tw.set_ignore_time_scale(true)
	tw.tween_property(r, "modulate:a", to, dur)
	await tw.finished


# ---------------------------------------------------------------- clear / nav / cast

## Frees everything the previous section built. Player, HUD, Game and living crew allies stay.
static func _clear(level: Node3D) -> void:
	var b: RefCounted = level.get("b")
	var roots: Array = [b.get("static_root"), b.get("deco_root"), b.get("light_root"), b.get("cover_root"),
		level.get("pickups_root"), level.get("fx_root"), level.get("triggers_root")]
	for r: Variant in roots:
		if r is Node:
			for c: Node in (r as Node).get_children():
				c.queue_free()
	var actors: Node = level.get("actors_root")
	if actors:
		for c: Node in actors.get_children():
			if c.is_in_group("crew") and _alive(c):
				# allies forget the enemies of the old section (they are freed below)
				var per: Variant = c.get("perception")
				if per is Object and (per as Object).get("memory") is Dictionary:
					((per as Object).get("memory") as Dictionary).clear()
					(per as Object).set("alerted", false)
				continue
			c.remove_from_group("bratva")
			c.remove_from_group("actors")
			c.remove_from_group("damageable")
			c.queue_free()
	for c: Node in level.get_children():
		if c is ReflectionProbe or c.name == "Section" or c.name == "DrivingSUV" or c.name.begins_with("SectionOwned"):
			c.name = "Freed_" + c.name
			c.queue_free()
	# restaurant-only runtime bits of the v1 level
	level.set("suv", null)
	level.set("map", null)
	level.set("swarm_props", null)
	level.set("exit_area", null)
	var snow: Variant = level.get("snow")
	if snow is GPUParticles3D:
		(snow as GPUParticles3D).emitting = false
		(snow as GPUParticles3D).visible = false
		(snow as Node).process_mode = Node.PROCESS_MODE_DISABLED
	# the v1 story polls restaurant areas; mission1 (story agent) keeps running across sections
	var story: Variant = level.get("story")
	if story is Node and (story as Node).get_script() and ((story as Node).get_script() as Script).resource_path == V1_STORY:
		(story as Node).process_mode = Node.PROCESS_MODE_DISABLED
	b.set("shadow_used", 0)
	b.set("lights_made", 0)


static func _alive(a: Node) -> bool:
	if not is_instance_valid(a) or a.is_queued_for_deletion() or a.has_meta("placeholder"):
		return false
	if a.get("dead") != null and bool(a.get("dead")):
		return false
	var h: Variant = a.get("health")
	return h == null or float(h) > 0.0


static func _bake_nav(level: Node3D, aabb: AABB, radius: float = 0.4) -> void:
	var region: NavigationRegion3D = level.get("nav_region")
	# finer cells than the restaurant (0.2): the 0.95 m stair flights survive the agent-radius erosion
	var map_rid: RID = level.get_world_3d().navigation_map
	NavigationServer3D.map_set_cell_size(map_rid, 0.1)
	NavigationServer3D.map_set_cell_height(map_rid, 0.05)
	var nm := NavigationMesh.new()
	nm.cell_size = 0.1
	nm.cell_height = 0.05
	nm.agent_radius = radius
	nm.agent_height = 1.8
	nm.agent_max_climb = 0.3
	nm.agent_max_slope = 40.0
	nm.region_min_size = 4.0
	nm.geometry_parsed_geometry_type = NavigationMesh.PARSED_GEOMETRY_STATIC_COLLIDERS
	nm.geometry_collision_mask = 1 | 64
	nm.geometry_source_geometry_mode = NavigationMesh.SOURCE_GEOMETRY_ROOT_NODE_CHILDREN
	nm.filter_baking_aabb = aabb
	region.navigation_mesh = nm
	region.bake_navigation_mesh(false)
	level.set("nav_baked", true)


static func player_of(level: Node) -> Node3D:
	var p: Node = level.get_tree().get_first_node_in_group("player")
	return p as Node3D


static func nicky_of(level: Node) -> Node3D:
	var actors: Node = level.get("actors_root")
	if actors == null:
		return null
	var best: Node3D = null
	for c: Node in actors.get_children():
		if not (c is Node3D) or not c.is_in_group("crew") or not _alive(c):
			continue
		if String(c.get("display_name")) == "Nicky" or String(c.name).begins_with("Nicky"):
			return c
		if best == null:
			best = c
	return best


## Player at the section spawn, Nicky at nicky_spawn (spawned when nobody from the crew is left), other living
## crew next to him. Everyone escorts the player.
static func _place_cast(level: Node3D, dir: Node3D) -> void:
	var p: Node3D = player_of(level)
	var spawn: Transform3D = dir.get("spawn")
	if p:
		if p.has_method("place"):
			p.call("place", spawn)
		else:
			p.global_transform = spawn
		if p is CharacterBody3D:
			(p as CharacterBody3D).velocity = Vector3.ZERO
	var nicky: Node3D = nicky_of(level)
	var ns: Vector3 = dir.get("nicky_spawn")
	if nicky == null:
		var n: Variant = level.call("spawn_actor", "crew", ns, "m1911", "guard", "Nicky")
		nicky = n as Node3D
	var i: int = 0
	for c: Node in (level.get("actors_root") as Node).get_children():
		if not (c is Node3D) or not c.is_in_group("crew") or not _alive(c):
			continue
		var a: Node3D = c
		a.global_position = ns + Vector3(0.9 * i, 0.0, 0.7 * i) if a != nicky else ns
		if a is CharacterBody3D:
			(a as CharacterBody3D).velocity = Vector3.ZERO
		if p and a.has_method("set_escort_target"):
			a.call("set_escort_target", p)
		if a != nicky:
			i += 1
	dir.set("nicky", nicky)


# ---------------------------------------------------------------- shared API calls (core owns Game.*)

static func objective(node: Node, text: String, world_pos: Variant = null) -> void:
	var g: Node = node.get_node_or_null("/root/Game")
	if g == null:
		return
	if g.has_method("objective"):
		g.call("objective", text, world_pos)
	else:
		g.emit_signal("objective_changed", text)
		g.call("log_event", "objective", {"text": text})


static func hint(node: Node, id: String, text: String) -> void:
	var g: Node = node.get_node_or_null("/root/Game")
	if g and g.has_method("hint"):
		g.call("hint", id, text)


static func checkpoint(level: Node3D, id: String, xform: Transform3D) -> void:
	level.call("set_checkpoint", xform)
	var g: Node = level.get_node_or_null("/root/Game")
	if g == null:
		return
	if g.has_method("checkpoint"):
		g.call("checkpoint", id, xform)
	else:
		g.call("log_event", "checkpoint_id", {"id": id})


## Writes a Mission 1 flag (SaveGame.set_flag when core has it, else straight into Game.save.m1).
static func set_flag(node: Node, key: String, v: Variant) -> void:
	var g: Node = node.get_node_or_null("/root/Game")
	if g == null:
		return
	if ResourceLoader.exists("res://scripts/core/save_game.gd"):
		var sg: Script = load("res://scripts/core/save_game.gd")
		if sg:
			for m: Dictionary in sg.get_script_method_list():
				if String(m.get("name", "")) == "set_flag":
					sg.call("set_flag", key, v)
					return
	var save: Variant = g.get("save")
	if save is Dictionary:
		if not (save as Dictionary).has("m1"):
			(save as Dictionary)["m1"] = {}
		((save as Dictionary)["m1"] as Dictionary)[key] = v
	g.call("log_event", "flag", {"key": key, "value": v})
