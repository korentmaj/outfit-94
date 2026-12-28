class_name Level
extends Node3D
## OUTFIT '94 level: Trattoria Sorrento -> kitchen -> alley -> snowy street -> getaway car.
## build() makes geometry, lights, environment, cover, pickups, nav (baked at runtime), story.

signal level_built

const Builder := preload("res://scripts/level/builder.gd")
const MapScript := preload("res://scripts/level/map.gd")
const Props := preload("res://scripts/level/props.gd")
const StoryScript := preload("res://scripts/level/mission1.gd")   # v2 story, extends story.gd; --story=v1 runs the v1 flow
const SnowScript := preload("res://scripts/level/snow.gd")
const VehicleScript := preload("res://scripts/level/vehicle.gd")
const PickupFallback := preload("res://scripts/level/level_pickup.gd")
const ACTOR_PATH := "res://scripts/ai/actor.gd"
const PICKUP_PATH := "res://scripts/combat/pickup.gd"
const SectionLoader := preload("res://scripts/level/sections/loader.gd")   # v2 S8 (sections agent)

const GETAWAY_POS := Vector3(34.5, 0.0, 11.6)

var player_spawn := Transform3D(Basis(Vector3.UP, -PI * 0.5), Vector3(-16.75, 0.05, -19.0))
var exit_area: Area3D
var checkpoint: Transform3D = Transform3D.IDENTITY
var has_checkpoint: bool = false
var nav_region: NavigationRegion3D
var story: Node
var snow: GPUParticles3D
var world_env: WorldEnvironment
var moon: DirectionalLight3D
var built: bool = false
var nav_baked: bool = false
var nav_bake_ms: float = 0.0
var build_ms: float = 0.0

## Bot route for the playthrough test. bot_actions[i] applies on reaching bot_route[i]:
## {"hold": wave_name, "timeout": s, "crouch": bool, "min_kill": 0..1}
var bot_route: Array[Vector3] = []
var bot_actions: Dictionary = {}
## Screenshot viewpoints: {name, pos, look}
var tour_points: Array[Dictionary] = []

var actors_root: Node3D
var pickups_root: Node3D
var fx_root: Node3D
var triggers_root: Node3D
var b: RefCounted
var map: RefCounted
var swarm_props: RefCounted
var suv: Node3D
var _actor_script: GDScript = null
var _actor_checked: bool = false
var _flicker_t: float = 0.0


func _ready() -> void:
	add_to_group("level")
	if built and not nav_baked:
		_bake_nav()
	if built:
		_after_ready.call_deferred()


func build() -> void:
	if built:
		return
	var t0: int = Time.get_ticks_usec()
	name = "Level"
	nav_region = NavigationRegion3D.new()
	nav_region.name = "Nav"
	add_child(nav_region)
	var static_root := Node3D.new()
	static_root.name = "Static"
	nav_region.add_child(static_root)
	var deco := Node3D.new()
	deco.name = "Deco"
	add_child(deco)
	var lights := Node3D.new()
	lights.name = "Lights"
	add_child(lights)
	var cover := Node3D.new()
	cover.name = "Cover"
	add_child(cover)
	actors_root = _child("Actors")
	pickups_root = _child("Pickups")
	fx_root = _child("FX")
	triggers_root = _child("Triggers")
	b = Builder.new(static_root, deco, lights, cover)
	b.prefetch_textures()
	load("res://scripts/level/perf_warm.gd").call("request")   # perf: character/gun glbs load on worker threads
	_environment()
	map = MapScript.new(b, fx_root)
	map.call("build_all")
	# swarm restaurant-props pack (additive dressing, skipped when its folder is missing)
	if ResourceLoader.exists("res://scripts/level/swarm_props.gd"):
		swarm_props = (load("res://scripts/level/swarm_props.gd") as Script).new(b)
		swarm_props.call("build")
	_probes()
	_getaway_dressing()
	_pickups()
	_exit_and_triggers()
	_driving_suv()
	_routes()
	(load("res://scripts/level/sections/hub_exit.gd") as Script).call("add", self)   # route C fire escape (sections agent)
	snow = SnowScript.new()
	snow.name = "Snow"
	add_child(snow)
	snow.call("setup", self)
	story = StoryScript.new()
	story.name = "Story"
	add_child(story)
	story.call("setup", self)
	built = true
	build_ms = float(Time.get_ticks_usec() - t0) / 1000.0
	var off: String = _arg("perfoff")
	if off.contains("shadows"):
		for l: Node in lights.get_children():
			if l is Light3D:
				(l as Light3D).shadow_enabled = false
		moon.shadow_enabled = false
	if off.contains("snow"):
		snow.emitting = false
		snow.visible = false
	if off.contains("probes"):
		for c: Node in get_children():
			if c is ReflectionProbe:
				c.queue_free()
	if not off.contains("merge"):
		var mr: Dictionary = load("res://scripts/level/static_merge.gd").run(deco, static_root, is_interior)
		print("[level] static merge: ", mr)
	if is_inside_tree():
		_bake_nav()
		_after_ready.call_deferred()
	print("[level] built in %.0f ms, lights %d (shadowed %d), covers %d" % [build_ms, b.lights_made, b.shadow_used, cover.get_child_count()])


func _arg(k: String) -> String:
	var g: Node = get_node_or_null("/root/Game")
	if g and g.get("args") is Dictionary:
		return String((g.get("args") as Dictionary).get(k, ""))
	return ""


func _child(n: String) -> Node3D:
	var c := Node3D.new()
	c.name = n
	add_child(c)
	return c


func _after_ready() -> void:
	level_built.emit()
	var g: Node = get_node_or_null("/root/Game")
	var args: Dictionary = g.get("args") if g and g.get("args") is Dictionary else {}
	if args.has("shots") or String(args.get("test", "")) == "perf" or args.has("nostory"):
		return
	# give main.gd time to spawn the player and HUD first
	await get_tree().process_frame
	await get_tree().process_frame
	story.call("start", String(args.get("test", "")) != "")


# ---------------------------------------------------------------- environment

func _environment() -> void:
	# global look (tonemap, LUT, GI, SSR, fog, bloom, presets): scripts/fx/look.gd
	var env: Environment = (load("res://scripts/fx/look.gd") as Script).call("make_environment")
	# perf A/B switches: --perfoff=fog,ssao,glow,shadows,snow,probes
	var off: String = _arg("perfoff")
	if off.contains("fog"):
		env.volumetric_fog_enabled = false
	if off.contains("ssao"):
		env.ssao_enabled = false
	if off.contains("glow"):
		env.glow_enabled = false
	world_env = WorldEnvironment.new()
	world_env.name = "WorldEnvironment"
	world_env.environment = env
	add_child(world_env)
	moon = DirectionalLight3D.new()
	moon.name = "Moon"
	(load("res://scripts/fx/look.gd") as Script).call("setup_moon", moon)
	# Perf: interior props (static_merge INTERIOR_LAYER) do not cast into the moon map: the roof does.
	moon.shadow_caster_mask = 0xFFFFF & ~(1 << 11)
	add_child(moon)
	(load("res://scripts/fx/look.gd") as Script).call("attach", self)


## Reflection probes (update once): wet street + puddles reflect the neon and lamps, mirror/chrome inside.
func _probes() -> void:
	for p: Array in [[Vector3(2, 3.0, 7), Vector3(88, 9, 22), Vector3(0, 0, 0)],
			[Vector3(6.6, 2.5, -15.5), Vector3(5.2, 6, 25.5), Vector3(0, 0, 0)],
			[Vector3(-9, 1.7, -9), Vector3(18.2, 3.5, 12.2), Vector3(0, 0, 0)],
			[Vector3(-2, 1.7, -19), Vector3(12.2, 3.5, 8.2), Vector3(0, 0, 0)],
			[Vector3(-13, 1.7, -19), Vector3(10.2, 3.5, 8.2), Vector3(0, 0, 0)]]:
		var rp := ReflectionProbe.new()
		rp.position = p[0]
		rp.size = p[1]
		rp.box_projection = true
		rp.update_mode = ReflectionProbe.UPDATE_ONCE
		rp.interior = p[0].z < -3.0 and p[0].x < 4.0
		rp.ambient_mode = ReflectionProbe.AMBIENT_DISABLED
		rp.mesh_lod_threshold = 4.0
		rp.max_distance = 60.0
		rp.intensity = 1.0
		add_child(rp)


## The Lincoln: a driver silhouette, dome light, warm dash glow.
func _getaway_dressing() -> void:
	var d: Node3D = figure(GETAWAY_POS + Vector3(0.3, -0.15, -0.45), PI * 0.5, true, Color(0.06, 0.06, 0.07))
	d.position.y = GETAWAY_POS.y + 0.12
	d.name = "Driver"
	var dome := OmniLight3D.new()
	dome.position = GETAWAY_POS + Vector3(0, 1.15, 0.0)
	dome.light_color = Color(1.0, 0.75, 0.45)
	dome.light_energy = 0.6
	dome.omni_range = 1.8
	add_child(dome)


# ---------------------------------------------------------------- pickups, triggers, vehicles

func _pickups() -> void:
	var list: Array = [
		["ammo_primary", 60, Vector3(-16.4, 0, -21.6)],
		["ammo_secondary", 21, Vector3(-14.4, 0, -12.6)],
		["ammo_primary", 60, Vector3(-0.6, 0, -21.4)],
		["health", 50, Vector3(2.4, 0, -17.2)],
		["ammo_primary", 60, Vector3(5.3, 0, -17.0)],
		["ammo_secondary", 21, Vector3(9.4, 0, -1.6)],
		["health", 50, Vector3(5.4, 0, -4.0)],
		["ammo_primary", 60, Vector3(12.4, 0, 1.4)],
	]
	for p: Array in list:
		spawn_pickup(p[0], p[1], p[2])


func spawn_pickup(kind: String, amount: int, pos: Vector3) -> Node3D:
	# prefer the core Pickup (reads meta kind/amount in _ready and builds its own visual)
	if ResourceLoader.exists(PICKUP_PATH):
		var s: Resource = load(PICKUP_PATH)
		if s is GDScript and (s as GDScript).can_instantiate():
			var inst: Object = (s as GDScript).new()
			if inst is Area3D:
				var pk: Area3D = inst
				pk.set_meta("kind", kind)
				pk.set_meta("amount", amount)
				pk.set("kind", kind)
				pk.set("amount", amount)
				pk.position = pos + Vector3(0, 0.05, 0)
				pickups_root.add_child(pk)
				return pk
			elif inst is Node:
				(inst as Node).free()
	var node: Area3D = PickupFallback.new()
	node.position = pos
	pickups_root.add_child(node)
	node.call("setup", kind, amount)
	if not node.is_in_group("pickup"):
		node.add_to_group("pickup")
	node.set_meta("kind", kind)
	node.set_meta("amount", amount)
	# visual: ammo can or first-aid box
	var vis := Node3D.new()
	node.add_child(vis)
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	if kind == "health":
		bm.size = Vector3(0.42, 0.26, 0.3)
		mi.material_override = b.std(Color(0.8, 0.78, 0.72), 0.6)
		var cross := MeshInstance3D.new()
		var cm := BoxMesh.new()
		cm.size = Vector3(0.2, 0.06, 0.31)
		cross.mesh = cm
		cross.material_override = b.emissive(Color(0.9, 0.08, 0.06), 0.6)
		cross.position = Vector3(0, 0.13, 0)
		vis.add_child(cross)
		var cross2 := MeshInstance3D.new()
		var cm2 := BoxMesh.new()
		cm2.size = Vector3(0.07, 0.06, 0.2)
		cross2.mesh = cm2
		cross2.material_override = cross.material_override
		cross2.position = Vector3(0, 0.14, 0)
		cross2.rotation.y = PI * 0.5
		vis.add_child(cross2)
	else:
		bm.size = Vector3(0.5, 0.3, 0.28)
		mi.material_override = b.std(Color(0.2, 0.24, 0.12), 0.55, 0.4)
		var lab := Label3D.new()
		lab.text = ".45 ACP" if kind == "ammo_primary" else "AMMO"
		lab.font_size = 48
		lab.pixel_size = 0.003
		lab.position = Vector3(0, 0.0, 0.145)
		lab.modulate = Color(0.9, 0.85, 0.6)
		vis.add_child(lab)
	mi.mesh = bm
	mi.position = Vector3(0, bm.size.y * 0.5, 0)
	vis.add_child(mi)
	vis.rotation.y = randf() * TAU
	var glow := OmniLight3D.new()
	glow.light_color = Color(1.0, 0.8, 0.5) if kind != "health" else Color(1.0, 0.4, 0.35)
	glow.light_energy = 0.25
	glow.omni_range = 1.4
	glow.position = Vector3(0, 0.6, 0)
	node.add_child(glow)
	return node


func _exit_and_triggers() -> void:
	exit_area = Area3D.new()
	exit_area.name = "Exit"
	exit_area.collision_layer = 32
	exit_area.collision_mask = 2
	exit_area.position = GETAWAY_POS + Vector3(0, 1.0, -1.6)
	var cs := CollisionShape3D.new()
	var bs := BoxShape3D.new()
	bs.size = Vector3(7.0, 2.0, 3.0)
	cs.shape = bs
	exit_area.add_child(cs)
	exit_area.add_to_group("exit")
	triggers_root.add_child(exit_area)
	# area triggers (informational; the story polls area_at() too)
	for t: Array in [["kitchen", Vector3(-2, 1, -19), Vector3(12, 2, 8)], ["alley", Vector3(6.6, 1, -15.5), Vector3(4.6, 2, 25)],
			["street", Vector3(2, 1, 7), Vector3(88, 2, 20)]]:
		var a := Area3D.new()
		a.name = "Trigger_" + String(t[0])
		a.collision_layer = 32
		a.collision_mask = 2
		a.position = t[1]
		a.set_meta("area", t[0])
		var c2 := CollisionShape3D.new()
		var b2 := BoxShape3D.new()
		b2.size = t[2]
		c2.shape = b2
		a.add_child(c2)
		triggers_root.add_child(a)


func _driving_suv() -> void:
	suv = VehicleScript.new()
	suv.name = "DrivingSUV"
	add_child(suv)
	var saved: Array = [b.static_root, b.deco_root, b.light_root]
	b.static_root = suv
	b.deco_root = suv
	b.light_root = suv
	var f := Transform3D(Basis.IDENTITY, Vector3(0, -0.15, 0))
	Props.gwagon(b, f, [], true)
	b.static_root = saved[0]
	b.deco_root = saved[1]
	b.light_root = saved[2]
	var pts: Array[Vector3] = [Vector3(-48, 0, 4.0), Vector3(-20, 0, 4.0), Vector3(-6, 0, 4.2), Vector3(-1.5, 0, 5.4)]
	suv.call("setup", pts)
	suv.visible = false
	suv.process_mode = Node.PROCESS_MODE_INHERIT
	suv.connect("arrived", _on_suv_arrived)


func start_driving_suv() -> void:
	if suv and not suv.get("driving") and not suv.get("done"):
		suv.call("go")
		var g: Node = get_node_or_null("/root/Game")
		if g and g.has_method("play_sfx"):
			g.call("play_sfx", "car_skid", suv.global_position, 0.0)


func _on_suv_arrived(v: Node3D) -> void:
	var side: Vector3 = v.global_transform.basis.x
	story.call("on_suv_arrived", v.global_position + side * 1.8)


# ---------------------------------------------------------------- routes, tour

func _routes() -> void:
	bot_route = [
		Vector3(-16.6, 0, -19.0), Vector3(-16.3, 0, -16.6), Vector3(-12.6, 0, -16.1),
		Vector3(-12.0, 0, -13.4), Vector3(-8.0, 0, -13.6), Vector3(-6.0, 0, -14.3), Vector3(-6.0, 0, -16.3),
		Vector3(-5.0, 0, -18.9), Vector3(-0.5, 0, -21.2), Vector3(2.4, 0, -17.2), Vector3(3.3, 0, -19.0),
		Vector3(5.4, 0, -19.4), Vector3(5.6, 0, -21.0), Vector3(5.3, 0, -17.0), Vector3(5.2, 0, -10.2),
		Vector3(6.5, 0, -4.0), Vector3(9.4, 0, -1.6), Vector3(11.2, 0, 0.6), Vector3(12.4, 0, 1.4),
		Vector3(20.0, 0, 1.6), Vector3(28.0, 0, 6.0), Vector3(32.0, 0, 9.4), Vector3(34.0, 0, 9.8),
	]
	bot_actions = {
		2: {"hold": "dining", "timeout": 45.0, "crouch": false, "min_kill": 0.8},
		6: {"hold": "kitchen", "timeout": 10.0, "crouch": false, "min_kill": 0.0},
		7: {"hold": "kitchen", "timeout": 40.0, "crouch": true, "min_kill": 1.0},
		12: {"hold": "alley", "timeout": 45.0, "crouch": false, "min_kill": 0.8},
		14: {"hold": "street", "timeout": 25.0, "crouch": true, "min_kill": 0.4, "also": "alley"},
		17: {"hold": "street", "timeout": 25.0, "crouch": true, "min_kill": 0.5},
	}
	tour_points = [
		{"name": "01_backroom_table", "pos": Vector3(-8.7, 1.7, -16.0), "look": Vector3(-14.5, 0.9, -19.8)},
		{"name": "02_dining_from_bar", "pos": Vector3(-15.0, 1.75, -13.4), "look": Vector3(-3.0, 1.0, -4.6)},
		{"name": "11_street_north", "pos": Vector3(4.0, 1.7, 12.0), "look": Vector3(-20.0, 4.0, -4.0)},
		{"name": "03_storm", "pos": Vector3(-11.6, 1.6, -14.3), "look": Vector3(-9.0, 1.2, -3.5), "storm": true},
		{"name": "04_kitchen", "pos": Vector3(-7.4, 1.75, -15.8), "look": Vector3(2.5, 0.9, -21.5)},
		{"name": "05_alley", "pos": Vector3(5.3, 1.7, -19.6), "look": Vector3(7.2, 1.3, -3.0)},
		{"name": "06_street_wide", "pos": Vector3(-22.0, 3.0, 11.5), "look": Vector3(6.0, 1.4, -1.0)},
		{"name": "07_gwagons", "pos": Vector3(8.6, 1.65, -0.2), "look": Vector3(20.0, 0.9, 7.0)},
		{"name": "08_getaway_car", "pos": Vector3(25.5, 1.7, 3.2), "look": Vector3(35.5, 0.7, 11.8)},
		{"name": "10_kitchen_range", "pos": Vector3(-2.5, 1.7, -17.0), "look": Vector3(-7.2, 0.9, -22.5)},
	]


# ---------------------------------------------------------------- sections (v2 S8, owner: sections agent)

## Fade out, free the current section (player + living crew stay), build `sec_name` ("roofs" | "safehouse"),
## bake its nav, place player + Nicky, fade in, Game.section_loaded. Await it. Logic: sections/loader.gd.
func load_section(sec_name: String) -> void:
	await SectionLoader.load_section(self, sec_name)


# ---------------------------------------------------------------- navigation

func _bake_nav() -> void:
	if nav_baked:
		return
	var t0: int = Time.get_ticks_usec()
	var map_rid: RID = get_world_3d().navigation_map
	NavigationServer3D.map_set_cell_size(map_rid, 0.2)
	NavigationServer3D.map_set_cell_height(map_rid, 0.1)
	var nm := NavigationMesh.new()
	nm.cell_size = 0.2
	nm.cell_height = 0.1
	nm.agent_radius = 0.4
	nm.agent_height = 1.8
	nm.agent_max_climb = 0.3
	nm.agent_max_slope = 40.0
	nm.region_min_size = 4.0
	nm.geometry_parsed_geometry_type = NavigationMesh.PARSED_GEOMETRY_STATIC_COLLIDERS
	nm.geometry_collision_mask = 1 | 64   # glass blocks paths too
	nm.geometry_source_geometry_mode = NavigationMesh.SOURCE_GEOMETRY_ROOT_NODE_CHILDREN
	nm.filter_baking_aabb = AABB(Vector3(-46, -1.0, -30), Vector3(94, 4.3, 49))
	nav_region.navigation_mesh = nm
	nav_region.bake_navigation_mesh(false)
	nav_baked = true
	nav_bake_ms = float(Time.get_ticks_usec() - t0) / 1000.0
	print("[level] nav baked in %.0f ms, polygons %d" % [nav_bake_ms, nm.get_polygon_count()])


# ---------------------------------------------------------------- runtime helpers (story, tests, AI)

func _process(delta: float) -> void:
	if map == null:
		return
	if swarm_props:
		swarm_props.call("spin", delta)
	_flicker_t -= delta
	if _flicker_t <= 0.0:
		var fl: Array = map.get("flicker_lights")
		for l: Light3D in fl:
			var r: float = randf()
			l.light_energy = 1.5 if r > 0.25 else (0.0 if r < 0.12 else 0.5)
		_flicker_t = randf_range(0.03, 0.35)


func area_at(p: Vector3) -> String:
	if p.y > 3.6 and p.z < -3.0:
		return "roof"
	if p.z > -3.0:
		return "street"
	if p.x >= 4.0 and p.x <= 9.5 and p.z >= -28.5:
		return "alley"
	if p.x >= -18.0 and p.x < -8.0 and p.z < -15.0 and p.z >= -23.5:
		return "backroom"
	if p.x >= -8.0 and p.x < 4.0 and p.z < -15.0 and p.z >= -23.5:
		return "kitchen"
	if p.x >= -18.0 and p.x < 0.0 and p.z >= -15.0:
		return "dining"
	if p.x >= 0.0 and p.x < 4.0 and p.z >= -15.0:
		return "storage"
	return "outside"


func is_interior(p: Vector3) -> bool:
	return p.x > -18.4 and p.x < 4.4 and p.z > -23.4 and p.z < -2.6 and p.y < 3.6


func manifest_has(id: String) -> bool:
	return b != null and (b.get("_manifest_ids") as Dictionary).has(id)


## Voice line text from the manifest ("" when unknown).
func voice_text(id: String) -> String:
	if b == null:
		return ""
	var e: Dictionary = b.call("manifest_entry", id)
	var v: Variant = e.get("value", null)
	return String((v as Dictionary).get("text", "")) if v is Dictionary else ""


## Respawn after death: at the alley checkpoint once reached, otherwise the table. Used by the bot; core may call it.
func respawn_player(p: Node3D) -> void:
	var t: Transform3D = get_respawn_transform()
	if p.has_method("place"):
		p.call("place", t)
	else:
		p.global_transform = t
	p.set("health", float(p.get("max_health")) if p.get("max_health") != null else 100.0)
	if "is_dead" in p:
		p.set("is_dead", false)
	var v: Variant = p.get("view")
	if v is Node3D:
		(v as Node3D).visible = true
	var g: Node = get_node_or_null("/root/Game")
	if g:
		if "finished" in g:
			g.set("finished", false)
		if g.get("stats") is Dictionary:
			(g.get("stats") as Dictionary)["end_ms"] = 0
		if g.has_method("log_event"):
			g.call("log_event", "respawn", {"checkpoint": has_checkpoint})


func has_actor_class() -> bool:
	if not _actor_checked:
		_actor_checked = true
		if ResourceLoader.exists(ACTOR_PATH):
			var s: Resource = load(ACTOR_PATH)
			if s is GDScript and (s as GDScript).can_instantiate():
				_actor_script = s
	return _actor_script != null


func spawn_actor(team: String, pos: Vector3, weapon: String, role: String, display: String = "") -> Node:
	if has_actor_class():
		var a: Variant = _actor_script.call("spawn", actors_root, team, pos, weapon, role, display)
		if a is Node:
			if display != "":
				(a as Node).set("display_name", display)
				(a as Node).name = display
			return a
	# placeholder figure so the scene still reads (not damageable, not counted)
	var yaw: float = 0.0 if team == "bratva" else PI
	var f: Node3D = figure(pos, yaw, false, Color(0.03, 0.03, 0.035) if team == "bratva" else Color(0.12, 0.1, 0.09))
	f.set_meta("placeholder", true)
	f.set_meta("team", team)
	if display != "":
		f.name = display
	return f


## Primitive person (dark coat, head, hat). Used for seated Morelli men and when the AI is missing.
func figure(pos: Vector3, yaw: float, seated: bool, coat: Color) -> Node3D:
	var root := Node3D.new()
	root.position = pos
	root.rotation.y = yaw
	actors_root.add_child(root)
	var coat_m: Material = b.std(coat, 0.7)
	var skin_m: Material = b.std(Color(0.55, 0.38, 0.3), 0.6)
	var hip_y: float = 0.5 if seated else 0.95
	var parts: Array = []
	# legs
	for x: float in [-0.11, 0.11]:
		if seated:
			parts.append([Vector3(x, 0.5, -0.22), Vector3(0.15, 0.14, 0.45), coat_m])
			parts.append([Vector3(x, 0.25, -0.42), Vector3(0.14, 0.5, 0.14), coat_m])
		else:
			parts.append([Vector3(x, 0.47, 0), Vector3(0.15, 0.94, 0.16), coat_m])
	parts.append([Vector3(0, hip_y + 0.36, 0), Vector3(0.46, 0.72, 0.26), coat_m])
	parts.append([Vector3(0, hip_y + 0.75, -0.02), Vector3(0.12, 0.08, 0.12), skin_m])
	for x: float in [-0.29, 0.29]:
		parts.append([Vector3(x, hip_y + 0.36, -0.05 if seated else 0.0), Vector3(0.12, 0.62, 0.14), coat_m])
	for p: Array in parts:
		var mi := MeshInstance3D.new()
		var bm := BoxMesh.new()
		bm.size = p[1]
		mi.mesh = bm
		mi.material_override = p[2]
		mi.position = p[0]
		root.add_child(mi)
	var head := MeshInstance3D.new()
	var sm := SphereMesh.new()
	sm.radius = 0.11
	sm.height = 0.25
	head.mesh = sm
	head.material_override = skin_m
	head.position = Vector3(0, hip_y + 0.92, 0)
	root.add_child(head)
	var hat := MeshInstance3D.new()
	var hm := CylinderMesh.new()
	hm.top_radius = 0.1
	hm.bottom_radius = 0.12
	hm.height = 0.1
	hat.mesh = hm
	hat.material_override = b.std(Color(0.05, 0.05, 0.05), 0.8)
	hat.position = Vector3(0, hip_y + 1.06, 0)
	root.add_child(hat)
	var brim := MeshInstance3D.new()
	var brm := CylinderMesh.new()
	brm.top_radius = 0.19
	brm.bottom_radius = 0.19
	brm.height = 0.015
	brim.mesh = brm
	brim.material_override = hat.material_override
	brim.position = Vector3(0, hip_y + 1.01, 0)
	root.add_child(brim)
	return root


func shatter_front_windows() -> void:
	var g: Node = get_node_or_null("/root/Game")
	if map == null or not is_instance_valid(map):
		return   # restaurant map is gone (another section is loaded)
	var glass: Array = map.get("front_glass")
	for i: int in glass.size():
		var pane: Node3D = glass[i]
		if not is_instance_valid(pane):
			continue
		var pos: Vector3 = pane.global_position
		_shards(pos)
		if g and g.has_method("play_sfx") and i % 2 == 0:
			g.call("play_sfx", "glass_break", pos, 0.0)
		pane.queue_free()
	glass.clear()
	if g and g.has_method("log_event"):
		g.call("log_event", "windows_shattered", {})


func _shards(pos: Vector3) -> void:
	var p := GPUParticles3D.new()
	p.position = pos
	p.one_shot = true
	p.amount = 40
	p.lifetime = 1.6
	p.explosiveness = 0.95
	p.visibility_aabb = AABB(Vector3(-4, -3, -6), Vector3(8, 6, 8))
	var pm := ParticleProcessMaterial.new()
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	pm.emission_box_extents = Vector3(1.0, 0.9, 0.05)
	pm.direction = Vector3(0, 0.2, -1)
	pm.spread = 35.0
	pm.initial_velocity_min = 2.0
	pm.initial_velocity_max = 5.0
	pm.gravity = Vector3(0, -9.8, 0)
	pm.angular_velocity_min = -400.0
	pm.angular_velocity_max = 400.0
	pm.scale_min = 0.5
	pm.scale_max = 1.5
	pm.collision_mode = ParticleProcessMaterial.COLLISION_RIGID
	p.process_material = pm
	var bm := BoxMesh.new()
	bm.size = Vector3(0.06, 0.06, 0.005)
	bm.material = b.mat("glass")
	p.draw_pass_1 = bm
	fx_root.add_child(p)
	p.emitting = true
	get_tree().create_timer(3.0).timeout.connect(p.queue_free)


func set_checkpoint(t: Transform3D) -> void:
	checkpoint = t
	has_checkpoint = true
	var g: Node = get_node_or_null("/root/Game")
	if g:
		if "checkpoint" in g:
			g.set("checkpoint", t)
		if g.has_method("log_event"):
			g.call("log_event", "checkpoint", {"pos": [t.origin.x, t.origin.y, t.origin.z]})


## Where to respawn the player after death (alley checkpoint once reached).
func get_respawn_transform() -> Transform3D:
	return checkpoint if has_checkpoint else player_spawn


func getaway_position() -> Vector3:
	return GETAWAY_POS
