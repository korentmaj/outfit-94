extends Node3D
## Act 5 safe house: basement of the Vesuvio Social Club (Grand Ave, closed since '91). Bar, card table under one
## bulb, boiler, coal chute, a barred street window (two trucks idle outside), rotary phone, espresso machine,
## gun locker behind a sliding panel. Warm practical light, mus_safehouse.
## Story hooks: Level/Section/<marker> nodes (Marker3D): choice_spot (the chair at the card table, faces the table),
## nicky_window (Nicky at the window), window_pov (camera through the grate), phone_spot, locker_spot, door_spot.
## `sat_down` fires when the player holds [F] at the table (also Game.log_event("safehouse_sit")).
## Nodes the outro can animate: gun_locker_panel (slides +X 1 m), phone (rotary phone root).

signal step_changed(name: String)
signal sat_down

const Kit := preload("res://scripts/level/sections/kit.gd")
const Props := preload("res://scripts/level/props.gd")
const Loader := preload("res://scripts/level/sections/loader.gd")
const InteractableScript := preload("res://scripts/level/interactable.gd")

## Every resource this section instances (Loader.prefetch reads it; regenerate with --test=section --navdebug).
const PRELOAD: Array = [
	"res://assets/v2kit/textures/concrete_wet/concrete_wet.tres",
	"res://assets/v2kit/textures/brick_old_dirty/brick_old_dirty.tres",
	"res://assets/v2kit/textures/plaster_painted_peeling/plaster_painted_peeling.tres",
	"res://assets/v2kit/textures/wallpaper_faded/wallpaper_faded.tres",
	"res://assets/v2kit/textures/planks_old/planks_old.tres",
	"res://assets/v2kit/textures/metal_painted_chipped/metal_painted_chipped.tres",
	"res://swarm/restaurant/prop_rest_bar_counter_2m.gltf",
	"res://swarm/restaurant/prop_rest_back_bar_2m.gltf",
	"res://assets/v2kit/gen/prop_v2_safe_espresso_machine.glb",
	"res://swarm/restaurant/prop_rest_ashtray_cigar.gltf",
	"res://swarm/restaurant/prop_rest_chianti_candle.gltf",
	"manifest:prop_bar_stool",
	"res://assets/v2kit/gen/prop_v2_apt_radiator.glb",
	"res://assets/v2kit/gen/prop_v2_safe_card_table.glb",
	"res://swarm/restaurant/prop_rest_chair_bentwood.gltf",
	"res://swarm/restaurant/prop_rest_cigarette_pack.gltf",
	"res://swarm/restaurant/prop_rest_cash_papers.gltf",
	"res://assets/v2kit/gen/prop_v2_safe_boiler.glb",
	"res://assets/v2kit/gen/prop_v2_safe_coal_chute.glb",
	"res://assets/v2kit/gen/prop_v2_safe_gun_locker.glb",
	"res://assets/v2kit/models/metal_office_desk/metal_office_desk.gltf",
	"res://assets/v2kit/gen/prop_v2_safe_rotary_phone.glb",
	"res://assets/v2kit/models/desk_lamp_arm_01/desk_lamp_arm_01.gltf",
	"res://assets/v2kit/models/vintage_telephone_wall_clock/vintage_telephone_wall_clock.gltf",
	"res://assets/v2kit/models/worn_metal_rack/worn_metal_rack.gltf",
	"res://assets/v2kit/models/plastic_crate_02/plastic_crate_02.gltf",
	"res://assets/v2kit/models/SchoolChair_01/SchoolChair_01.gltf",
	"res://assets/v2kit/models/industrial_caged_sconce/industrial_caged_sconce.gltf",
	"res://assets/v2kit/textures/snow_fresh/snow_fresh.tres",
	"res://assets/v2kit/textures/asphalt_snow_patchy/asphalt_snow_patchy.tres",
	"res://swarm/vehicles/car_suv_bratva.glb",
	"res://assets/v2kit/music/mus_safehouse.ogg",
]

const O := Vector3(300.0, 0.0, 0.0)
const H := 2.7            # ceiling
const STREET_Y := 2.1     # street level outside the window
const MUSIC := "res://assets/v2kit/music/mus_safehouse.ogg"

var level: Node3D
var k: Kit
var nicky: Node3D
var spawn := Transform3D(Basis(Vector3.UP, PI * 0.15), O + Vector3(4.4, 0.05, -1.3))
var nicky_spawn: Vector3 = O + Vector3(5.1, 0.05, -0.9)
var nav_aabb := AABB(O + Vector3(-6.5, -0.5, -9.5), Vector3(13.0, 3.5, 10.0))
var bot_route: Array = []
var bot_actions: Dictionary = {}
var tour_points: Array = []
var waves: Dictionary = {}
var step: String = ""
var steps_done: Dictionary = {}
var interacts: Dictionary = {}
var markers: Dictionary = {}
var gun_locker_panel: Node3D
var phone: Node3D
var max_alive: int = 0
var civilians_ok: bool = true

var _t: float = 0.0
var _boiler_light: OmniLight3D
var _bulb: SpotLight3D
var _music: AudioStreamPlayer


func P(x: float, y: float, z: float) -> Vector3:
	return O + Vector3(x, y, z)


func build(p_level: Node3D) -> void:
	level = p_level
	k = Kit.new(level, O)
	_room()
	_bar()
	_table()
	_utility()
	_street_outside()
	_markers()
	_triggers()
	_routes()
	var off: String = String(level.call("_arg", "perfoff"))
	if not off.contains("merge"):
		load("res://scripts/level/static_merge.gd").run(k.b.get("deco_root"), k.b.get("static_root"), func(_p: Vector3) -> bool: return true)
	print("[safehouse] props %d" % k.props_placed)


# ---------------------------------------------------------------- room shell

func _room() -> void:
	var floor_m: Material = k.tex("concrete_wet", Color(0.62, 0.6, 0.58))
	var brick: Material = k.tex("brick_old_dirty", Color(0.8, 0.72, 0.66))
	var plaster: Material = k.tex("plaster_painted_peeling", Color(0.78, 0.74, 0.64))
	var paper: Material = k.tex("wallpaper_faded", Color(0.8, 0.74, 0.66))
	var joist: Material = k.tex("planks_old", Color(0.45, 0.34, 0.25))
	k.box(Vector3(0, -0.15, -4.5), Vector3(12.4, 0.3, 9.4), floor_m, "concrete")
	k.box(Vector3(0, H + 0.15, -4.5), Vector3(12.4, 0.3, 9.4), plaster, "concrete")
	# walls: brick below, papered plaster above a wood rail on the club side (west half)
	k.wall_x(0.0, -6.0, 6.0, 0.0, H, 0.4, brick, "brick", [[4.2, 5.3, 0.0, 2.2]])          # south: rear yard door
	k.wall_x(-9.0, -6.0, 6.0, 0.0, H, 0.4, brick, "brick", [[-2.15, -0.85, 1.9, 2.6]])    # north: street window
	k.wall_z(-6.0, 0.0, -9.0, 0.0, H, 0.4, brick, "brick")
	k.wall_z(6.0, 0.0, -9.0, 0.0, H, 0.4, brick, "brick")
	k.wall_z(-5.78, -0.2, -8.8, 1.1, H - 1.1, 0.04, paper)
	k.box(Vector3(-5.74, 1.1, -4.5), Vector3(0.08, 0.08, 8.6), joist, "", 0.0, false)
	# ceiling joists + pipe runs
	for i: int in 8:
		k.box(Vector3(0, H - 0.1, -0.7 - 1.1 * float(i)), Vector3(12.0, 0.2, 0.12), joist, "", 0.0, false)
	# rear yard door (we came in through it): closed planks door + bolt
	var door: Material = k.tex("metal_painted_chipped", Color(0.32, 0.38, 0.34))
	k.box(Vector3(4.75, 1.1, -0.05), Vector3(1.05, 2.2, 0.08), door, "metal_thin")
	k.box(Vector3(4.35, 1.1, -0.12), Vector3(0.22, 0.04, 0.04), k.flat(Color(0.1, 0.1, 0.1), 0.4, 0.8), "", 0.0, false)


func _bar() -> void:
	# counter along the west side (front toward the room = +X), back bar against the wall
	k.rest("bar_counter_2m", Vector3(-3.6, 0.0, -2.6), PI * 0.5)
	k.rest("bar_counter_2m", Vector3(-3.6, 0.0, -4.6), PI * 0.5)
	k.rest("back_bar_2m", Vector3(-5.45, 0.0, -2.6), PI * 0.5)
	k.rest("back_bar_2m", Vector3(-5.45, 0.0, -4.6), PI * 0.5)
	k.col(Vector3(-3.6, 0.55, -3.6), Vector3(0.78, 1.1, 4.0), "wood")   # the counter stops bullets as thick wood
	k.gen("safe_espresso_machine", Vector3(-3.65, 1.11, -2.2), -PI * 0.5)
	k.rest("ashtray_cigar", Vector3(-3.5, 1.11, -4.1), 0.0)
	k.rest("chianti_candle", Vector3(-3.55, 1.11, -5.2), 0.0)
	for z: float in [-2.2, -3.4, -4.6]:
		k.manifest("prop_bar_stool", Vector3(-2.9, 0.0, z), 0.0)
	# warm back-bar light (practical) + a radiator
	k.omni(Vector3(-5.0, 2.1, -3.6), Color(1.0, 0.62, 0.32), 2.6, 5.5, false, 0.5)   # v2 art: was 1.4/4.5 (too dark)
	k.box(Vector3(-5.6, 2.15, -3.6), Vector3(0.1, 0.06, 3.8), k.glow(Color(1.0, 0.6, 0.3), 3.0), "", 0.0, false)
	k.gen("apt_radiator", Vector3(-1.6, 0.0, -0.22), PI)


func _table() -> void:
	var c := Vector3(0.6, 0.0, -4.8)
	k.gen("safe_card_table", c)
	for i: int in 4:
		var a: float = PI * 0.5 * float(i)
		var off := Vector3(sin(a), 0.0, cos(a)) * 0.78
		k.rest("chair_bentwood", c + off, a + PI)
	k.rest("cigarette_pack", c + Vector3(0.15, 0.77, 0.1), 0.3)
	k.rest("cash_papers", c + Vector3(-0.2, 0.77, -0.1), 1.2)
	k.rest("ashtray_cigar", c + Vector3(0.25, 0.77, -0.25), 0.0)
	# the single bulb over the table: cord, tin shade, bulb, shadowed warm light
	k.box(c + Vector3(0, H - 0.45, 0), Vector3(0.015, 0.9, 0.015), k.flat(Color(0.05, 0.05, 0.05)), "", 0.0, false)
	var shade: Node3D = k.b.call("cyl", O + c + Vector3(0, H - 0.95, 0), 0.26, 0.16, k.tex("metal_painted_chipped", Color(0.3, 0.38, 0.32)), "", true, 0.05, 16)
	shade.name = "TableShade"
	k.box(c + Vector3(0, H - 1.05, 0), Vector3(0.07, 0.09, 0.07), k.glow(Color(1.0, 0.82, 0.55), 12.0), "", 0.0, false)
	_bulb = k.spot(c + Vector3(0, H - 1.0, 0), c, Color(1.0, 0.76, 0.48), 6.0, 5.0, 62.0, true)
	k.omni(c + Vector3(0, H - 1.2, 0), Color(1.0, 0.7, 0.42), 0.8, 6.0, false, 0.4)
	k.cover(c + Vector3(0, 0, 0.9), Vector3(0, 0, -1), "low", 0)


func _utility() -> void:
	# boiler (NE corner), coal chute (north wall), gun locker (east wall), phone desk, shelves, crates
	k.gen("safe_boiler", Vector3(4.4, 0.0, -7.6), PI)
	_boiler_light = k.omni(Vector3(4.4, 0.5, -6.5), Color(1.0, 0.42, 0.12), 1.2, 4.0, false, 0.6)
	k.gen("safe_coal_chute", Vector3(1.6, 0.0, -8.8), PI)
	var locker: Node3D = k.gen("safe_gun_locker", Vector3(5.78, 0.0, -4.2), PI * 0.5)
	if locker:
		locker.name = "GunLocker"
		gun_locker_panel = locker.find_child("panel", true, false) as Node3D
	k.model("metal_office_desk", Vector3(4.9, 0.0, -1.9), PI * 0.5, 0.8)
	k.col(Vector3(4.9, 0.4, -1.9), Vector3(0.8, 0.8, 1.6), "metal_thin")
	phone = k.gen("safe_rotary_phone", Vector3(4.8, 0.64, -1.6), PI * 0.5)
	if phone:
		phone.name = "RotaryPhone"
	k.model("desk_lamp_arm_01", Vector3(4.9, 0.64, -2.4), PI * 0.5)
	k.omni(Vector3(4.7, 1.2, -2.3), Color(1.0, 0.8, 0.55), 0.7, 3.0, false, 0.3)
	k.model("vintage_telephone_wall_clock", Vector3(5.78, 1.7, -1.0), -PI * 0.5)
	k.model("worn_metal_rack", Vector3(-1.4, 0.0, -8.55), 0.0)
	k.col(Vector3(-3.9, 0.95, -8.55), Vector3(0.92, 1.9, 0.6), "metal_thin")
	k.model("worn_metal_rack", Vector3(-3.9, 0.0, -8.55), 0.0)
	k.col(Vector3(-1.4, 0.95, -8.55), Vector3(0.92, 1.9, 0.6), "metal_thin")
	for p: Array in [[Vector3(-2.4, 0.0, -0.6), 0.3], [Vector3(-2.4, 0.25, -0.6), 0.1], [Vector3(-3.0, 0.0, -0.5), -0.2], [Vector3(2.2, 0.0, -8.3), 0.5]]:
		k.model("plastic_crate_02", p[0], p[1])
	for i: int in 3:
		k.model("SchoolChair_01", Vector3(2.4, 0.0 + 0.05 * float(i), -0.6), PI + 0.05 * float(i))
	k.model("industrial_caged_sconce", Vector3(0.0, 2.1, -8.78), 0.0, 0.6)
	k.omni(Vector3(0.0, 2.0, -8.3), Color(1.0, 0.7, 0.4), 1.1, 5.0, false, 0.3)
	# v2 art: more warm practicals so the basement reads (caged sconces by the door and on the east wall)
	k.model("industrial_caged_sconce", Vector3(3.6, 2.1, -0.22), PI, 0.6)
	k.omni(Vector3(3.6, 2.0, -0.7), Color(1.0, 0.68, 0.38), 1.3, 5.0, false, 0.3)
	k.model("industrial_caged_sconce", Vector3(5.78, 2.1, -6.0), -PI * 0.5, 0.6)
	k.omni(Vector3(5.3, 2.0, -6.0), Color(1.0, 0.68, 0.38), 1.1, 5.0, false, 0.3)
	k.omni(Vector3(-1.5, 2.4, -1.6), Color(1.0, 0.72, 0.46), 0.9, 6.5, false, 0.2)   # soft bounce fill


## Darkens a backdrop model's albedo: up close the moon turns these facades into a daylit wall.
static func _night_tint(n: Node, f: float) -> void:
	for c: Node in n.find_children("*", "MeshInstance3D", true, false):
		var mi: MeshInstance3D = c
		if mi.mesh == null:
			continue
		for i: int in mi.mesh.get_surface_count():
			var m: StandardMaterial3D = mi.mesh.surface_get_material(i) as StandardMaterial3D
			if m:
				var m2: StandardMaterial3D = m.duplicate()
				m2.albedo_color = m.albedo_color * Color(f, f, f * 1.1, 1.0)
				mi.set_surface_override_material(i, m2)


## The street above the window: snow, a lamp and the two bratva trucks idling (Nicky's POV in the C4 cutscene).
func _street_outside() -> void:
	var snow: Material = k.tex("snow_fresh")
	k.box(Vector3(0.0, STREET_Y - 0.25, -17.0), Vector3(24.0, 0.5, 16.0), k.tex("asphalt_snow_patchy"), "concrete")
	k.box(Vector3(0.0, STREET_Y - 0.25, -9.7), Vector3(24.0, 0.5, 1.4), snow, "", 0.0, false)
	k.box(Vector3(-1.5, 1.6, -9.4), Vector3(1.6, 0.7, 0.4), k.tex("concrete_wet"), "concrete")   # light well
	for p: Array in [[Vector3(-3.0, STREET_Y, -15.0), 0.15], [Vector3(3.6, STREET_Y, -16.2), -0.1]]:
		var t: Node3D = k.prop("res://swarm/vehicles/car_suv_bratva.glb", p[0], PI * 0.5 + float(p[1]), 1.0, "car_body", false)
		if t:
			Kit.no_shadow(t)
		var front: Vector3 = (p[0] as Vector3) + Vector3(-2.3, 0.75, 0)
		k.spot(front, front + Vector3(-6.0, -0.6, 0.6), Color(1.0, 0.95, 0.82), 5.0, 14.0, 28.0, false)
	k.omni(Vector3(1.0, STREET_Y + 5.0, -13.0), Color(1.0, 0.58, 0.24), 3.0, 14.0, false)
	# v2 art: the far side of the street (was black sky): a lamp post and a tenement row with lit windows
	if k.prop(Props.STREET % "lamp", Vector3(2.5, STREET_Y, -20.5), PI, 1.0, "metal_thin", false) != null:
		k.omni(Vector3(2.5, STREET_Y + 5.0, -18.5), Color(1.0, 0.58, 0.24), 3.5, 14.0, false)
	for bp: Array in [["bld_brown_flatfacade_9", Vector3(-16.0, STREET_Y, -23.0)], ["bld_chi_italianate_a", Vector3(-4.0, STREET_Y, -23.0)]]:
		var bld: Node3D = k.prop(Kit.BLD % bp[0], bp[1], 0.0, 1.0, "brick", false, false)
		if bld:
			Kit.no_shadow(bld)
			_night_tint(bld, 0.32)
	for wp: Vector3 in [Vector3(-9.0, STREET_Y + 1.6, -22.0), Vector3(3.0, STREET_Y + 1.6, -22.0)]:
		k.omni(wp, Color(1.0, 0.72, 0.42), 1.6, 7.0, false, 0.5)
	# cold moonlight through the grate: a visible shaft in the basement haze
	k.spot(Vector3(-1.5, 3.4, -11.0), Vector3(0.0, 0.0, -5.0), Color(0.55, 0.65, 0.95), 2.5, 9.0, 18.0, true)
	var sn: GPUParticles3D = Kit.snowfall(self)
	sn.amount = 500
	(sn.process_material as ParticleProcessMaterial).emission_box_extents = Vector3(8.0, 0.5, 4.0)
	sn.visibility_aabb = AABB(Vector3(-10, -12, -6), Vector3(20, 14, 12))
	sn.global_position = P(0.0, STREET_Y + 9.0, -16.0)
	sn.name = "StreetSnow"


func _markers() -> void:
	var c := Vector3(0.6, 0.0, -4.8)
	var defs: Dictionary = {
		"choice_spot": [c + Vector3(0, 0, 0.78), c],
		"nicky_window": [Vector3(-1.5, 0.0, -8.2), Vector3(-1.5, 0.0, -12.0)],
		"window_pov": [Vector3(-1.5, 2.15, -8.85), Vector3(-1.0, STREET_Y + 0.8, -15.5)],
		"phone_spot": [Vector3(4.2, 0.0, -1.6), Vector3(4.9, 0.0, -1.6)],
		"locker_spot": [Vector3(4.6, 0.0, -4.2), Vector3(5.8, 0.0, -4.2)],
		"door_spot": [Vector3(4.75, 0.0, -0.8), Vector3(4.75, 0.0, 0.0)],
	}
	for n: String in defs:
		var m := Marker3D.new()
		m.name = n
		var from: Vector3 = O + (defs[n][0] as Vector3)
		var to: Vector3 = O + (defs[n][1] as Vector3)
		var d: Vector3 = to - from
		if n != "window_pov":
			d.y = 0.0
		m.transform = Transform3D(Basis.looking_at(d.normalized(), Vector3.UP), from)
		m.add_to_group("section_marker")
		add_child(m)
		markers[n] = m


func _triggers() -> void:
	var root: Node3D = level.get("triggers_root")
	var s: Area3D = InteractableScript.new().setup("sit", "Sit down", P(0.6, 1.0, -3.7), Vector3(1.8, 2.0, 1.6), 0.5)
	root.add_child(s)
	s.connect("activated", func(_by: Node) -> void: _sit())
	interacts["sit"] = s


func start() -> void:
	_step("arrival")
	Loader.checkpoint(level, "SAFE", spawn)
	Loader.objective(self, "Sit down at the card table", P(0.6, 1.0, -4.8))
	_start_music()
	if nicky and is_instance_valid(nicky):
		Kit.say(self, "Nicky", "I'm gettin' too old for windows, boss." if _route() == "C" else "In, in. I got the door.", 3.0,
			"vo_nicky_safe_roof" if _route() == "C" else "", nicky.global_position + Vector3(0, 1.6, 0))
		get_tree().create_timer(2.5).timeout.connect(func() -> void:
			if is_instance_valid(nicky) and nicky.has_method("escort_to"):
				nicky.call("escort_to", (markers["nicky_window"] as Node3D).global_position))
	Game.play_sfx("sfx_door_slam", P(4.75, 1.0, 0.0), -2.0)


func _route() -> String:
	var s: Variant = Game.get("save")
	if s is Dictionary and (s as Dictionary).get("m1") is Dictionary:
		return String(((s as Dictionary)["m1"] as Dictionary).get("route", "C"))
	return "C"


func _start_music() -> void:
	var sa: Node = get_tree().root.find_child("SwarmAudio", true, false)
	if sa and sa.get("_music") is AudioStreamPlayer:
		var old: AudioStreamPlayer = sa.get("_music")
		if is_instance_valid(old):
			var tw := old.create_tween()
			tw.tween_property(old, "volume_db", -40.0, 1.2)
			tw.tween_callback(old.stop)
	if not ResourceLoader.exists(MUSIC):
		return
	_music = AudioStreamPlayer.new()
	var st: AudioStream = load(MUSIC)
	if st is AudioStreamOggVorbis:
		(st as AudioStreamOggVorbis).loop = true
	_music.stream = st
	_music.bus = "Music" if AudioServer.get_bus_index("Music") >= 0 else "Master"
	_music.volume_db = -30.0
	add_child(_music)
	_music.play()
	_music.create_tween().tween_property(_music, "volume_db", -8.0, 2.5)


func _sit() -> void:
	_step("sit")
	Game.log_event("safehouse_sit", {})
	sat_down.emit()


func _step(s: String) -> void:
	if steps_done.has(s):
		return
	step = s
	steps_done[s] = snappedf(_t, 0.1)
	Game.log_event("section_step", {"section": "safehouse", "step": s})
	step_changed.emit(s)


func _process(delta: float) -> void:
	_t += delta
	if _boiler_light:
		_boiler_light.light_energy = 1.0 + 0.35 * sin(_t * 9.0) * sin(_t * 3.7)


func alive_in(name: String) -> Array:
	return []


func all_alive_bratva() -> Array:
	return []


func bot_interact(id: String) -> bool:
	var it: Area3D = interacts.get(id)
	if it == null or not bool(it.get("enabled")):
		return false
	it.call("activate", Loader.player_of(level))
	return true


func bot_busy() -> bool:
	return bool(level.get_meta("section_loading", false))


func _routes() -> void:
	bot_route = [P(4.0, 0, -2.2), P(0.9, 0, -3.5)]
	bot_actions = {1: {"interact": "sit", "timeout": 5.0}}
	tour_points = [
		{"name": "safe_01_arrival", "pos": P(4.6, 1.65, -0.8), "look": P(-1.0, 0.9, -6.0)},
		{"name": "safe_02_card_table", "pos": P(2.6, 1.6, -2.6), "look": P(0.6, 0.7, -4.8)},
		{"name": "safe_03_bar", "pos": P(0.8, 1.6, -1.6), "look": P(-4.6, 1.2, -4.2)},
		{"name": "safe_04_boiler_locker", "pos": P(-0.6, 1.6, -3.0), "look": P(5.0, 1.0, -6.4)},
		{"name": "safe_05_window_pov", "pos": P(-1.5, 2.15, -8.85), "look": P(-1.0, STREET_Y + 0.8, -15.5)},
	]
