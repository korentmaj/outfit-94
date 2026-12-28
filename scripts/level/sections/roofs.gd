extends Node3D
## Route C (DESIGN Act 4 C1-C5, compact): top of the fire escape -> three tar roofs (3 + 3 bratva, never more than
## 3 alive) -> slow-mo jump through a lit window across the alley -> 1994 family flat with an old couple hiding ->
## wooden stairwell down (2 bratva come up, balusters are wood: shoot through them) -> street door -> safe house.
## Built by sections/loader.gd as Level/Section. All coordinates below are relative to O.

signal step_changed(name: String)

const Kit := preload("res://scripts/level/sections/kit.gd")
const Props := preload("res://scripts/level/props.gd")
const Loader := preload("res://scripts/level/sections/loader.gd")
const InteractableScript := preload("res://scripts/level/interactable.gd")
const DoorScript := preload("res://scripts/level/door.gd")

## Every resource this section instances (Loader.prefetch reads it; regenerate with --test=section --navdebug).
const PRELOAD: Array = [
	"res://assets/v2kit/textures/asphalt_snow_patchy/asphalt_snow_patchy.tres",
	"res://assets/v2kit/textures/concrete_wet/concrete_wet.tres",
	"res://assets/v2kit/textures/snow_fresh/snow_fresh.tres",
	"res://assets/v2kit/buildings/bld_chi_italianate_a.glb",
	"res://assets/v2kit/buildings/bld_brown_flatfacade_3.glb",
	"res://assets/v2kit/buildings/bld_chi_corner_hotel.glb",
	"res://assets/v2kit/buildings/bld_brown_harlem_1.glb",
	"res://assets/v2kit/buildings/bld_chi_italianate_b.glb",
	"res://assets/v2kit/buildings/bld_brown_classic_1.glb",
	"res://assets/v2kit/buildings/bld_brown_flatfacade_5.glb",
	"res://assets/v2kit/buildings/bld_chi_party_wall.glb",
	"res://assets/v2kit/buildings/bld_brown_flatfacade_1.glb",
	"res://assets/v2kit/buildings/bld_brown_flatfacade_9.glb",
	"res://assets/v2kit/buildings/bld_down_artdeco_1.glb",
	"res://assets/v2kit/buildings/bld_down_classicoffice_1.glb",
	"res://assets/v2kit/textures/metal_painted_chipped/metal_painted_chipped.tres",
	"res://assets/v2kit/textures/brick_old_dirty/brick_old_dirty.tres",
	"res://assets/v2kit/gen/prop_v2_roof_tar_tile.glb",
	"res://assets/v2kit/gen/prop_v2_facade_tenement_4f.glb",
	"res://assets/v2kit/gen/prop_v2_roof_parapet.glb",
	"res://assets/v2kit/gen/prop_v2_roof_chimney.glb",
	"res://assets/v2kit/gen/prop_v2_roof_skylight.glb",
	"res://assets/v2kit/gen/prop_v2_roof_hatch.glb",
	"res://assets/v2kit/gen/prop_v2_roof_tv_antenna.glb",
	"res://assets/v2kit/models/exterior_aircon_unit/exterior_aircon_unit.gltf",
	"res://assets/v2kit/models/old_military_crate/old_military_crate.gltf",
	"res://assets/v2kit/models/barrel_03/barrel_03.gltf",
	"res://assets/v2kit/gen/prop_v2_roof_water_tower.glb",
	"res://assets/v2kit/textures/roof_tar/roof_tar.tres",
	"res://assets/v2kit/gen/prop_v2_roof_washing_line.glb",
	"res://assets/v2kit/textures/planks_old/planks_old.tres",
	"res://assets/v2kit/textures/parquet_floor/parquet_floor.tres",
	"res://assets/v2kit/textures/wallpaper_damask/wallpaper_damask.tres",
	"res://assets/v2kit/textures/wallpaper_faded/wallpaper_faded.tres",
	"res://assets/v2kit/textures/plaster_painted_peeling/plaster_painted_peeling.tres",
	"res://assets/v2kit/textures/tiles_kitchen/tiles_kitchen.tres",
	"res://assets/v2kit/gen/prop_v2_apt_xmas_tree.glb",
	"manifest:prop_cabinet_vintage",
	"res://assets/v2kit/models/Television_01/Television_01.gltf",
	"manifest:prop_sofa",
	"manifest:prop_armchair",
	"res://assets/v2kit/models/WoodenTable_01/WoodenTable_01.gltf",
	"res://assets/v2kit/models/dining_chair_02/dining_chair_02.gltf",
	"res://assets/v2kit/models/wooden_bookshelf_worn/wooden_bookshelf_worn.gltf",
	"res://assets/v2kit/gen/prop_v2_apt_radiator.glb",
	"res://assets/v2kit/gen/prop_v2_apt_picture_frames.glb",
	"manifest:prop_chandelier",
	"res://assets/v2kit/textures/tiles_bathroom/tiles_bathroom.tres",
	"res://assets/v2kit/models/vintage_microwave/vintage_microwave.gltf",
	"res://assets/v2kit/models/vintage_electric_kettle/vintage_electric_kettle.gltf",
	"res://swarm/restaurant/prop_rest_coat_rack.gltf",
	"res://assets/v2kit/models/ClassicNightstand_01/ClassicNightstand_01.gltf",
	"res://assets/v2kit/gen/prop_v2_safe_rotary_phone.glb",
	"res://assets/v2kit/gen/prop_v2_apt_door.glb",
	"res://assets/v2kit/gen/prop_v2_apt_stair_flight.glb",
	"res://assets/v2kit/gen/prop_v2_apt_mailboxes.glb",
	"res://swarm/vehicles/car_suv_bratva.glb",
	"res://swarm/characters/char_crew_suit_grey_beard.glb",
	"res://swarm/characters/char_crew_suit_charcoal.glb",
	"res://swarm/characters/char_bratva_leather_long.glb",
]

const O := Vector3(200.0, 0.0, 0.0)
const S := -10.8          # street level
const F := -1.2           # apartment floor (building D)
const CEIL := 1.7         # apartment ceiling
const WIN_X := -1.0       # the window across the alley (centre x)
const WIN_Z := -66.2      # its wall plane
const JUMP_DUR := 0.9     # game seconds in the air
const CHAR_DIR := "res://swarm/characters/"

var level: Node3D
var k: Kit
var nicky: Node3D
var spawn := Transform3D(Basis.IDENTITY, O + Vector3(1.5, 0.05, -2.2))
var nicky_spawn: Vector3 = O + Vector3(3.2, 0.05, -2.0)
var nav_aabb := AABB(O + Vector3(-7.0, S - 0.5, -88.0), Vector3(14.0, 14.0, 90.0))
var nav_agent_radius: float = 0.25   # stair flights are 0.95 m between stringer and balusters
var bot_route: Array = []
var bot_actions: Dictionary = {}
var tour_points: Array = []

var waves: Dictionary = {}          # "g1" | "g2" | "g3" -> Array of actors (bot + tests read alive_in)
var step: String = ""
var steps_done: Dictionary = {}     # step -> game seconds since start
var interacts: Dictionary = {}      # id -> Interactable
var civilians_ok: bool = true
var saw_leader: bool = false
var max_alive: int = 0

var _t: float = 0.0
var _hatch_lid: Node3D
var _bulkhead_door: Node3D
var _apt_door: Node3D
var _window_glass: Array[Node3D] = []
var _edge_block: Node3D
var _snow: GPUParticles3D
var _tree_lights: Node3D
var _tv_light: OmniLight3D
var _volkov: Node3D
var _look_t: float = 0.0
var _civ_nodes: Array[Node3D] = []
var _jumping: bool = false
var _jump_t: float = 0.0
var _jump_from: Vector3
var _jump_to: Vector3
var _jump_h: float = 0.7
var _jump_mask: int = 0
var _glass_broken: bool = false
var _interiors: Array[AABB] = []


func P(x: float, y: float, z: float) -> Vector3:
	return O + Vector3(x, y, z)


# ================================================================ build

func build(p_level: Node3D) -> void:
	level = p_level
	k = Kit.new(level, O)
	process_physics_priority = 50   # after the player: the window-jump arc has the last word on its position
	var t0: int = Time.get_ticks_msec()
	var times: Dictionary = {}
	for f: String in ["_streets_and_backdrop", "_building_a", "_building_b", "_building_c", "_building_d_shell", "_apartment",
			"_stairwell", "_volkov_street", "_triggers", "_routes"]:
		call(f)
		times[f] = Time.get_ticks_msec() - t0
		t0 = Time.get_ticks_msec()
	print("[roofs] build ms per part: ", times)
	_interiors = [AABB(P(-6.2, F - 0.2, -86.4), Vector3(12.4, 3.4, 20.4)), AABB(P(3.4, S - 0.2, -82.4), Vector3(2.8, 13.0, 6.6))]
	_snow = Kit.snowfall(self)
	Kit.fade_lights(k.b.get("light_root"), _interiors)
	var off: String = String(level.call("_arg", "perfoff"))
	if not off.contains("merge"):
		var mr: Dictionary = load("res://scripts/level/static_merge.gd").run(k.b.get("deco_root"), k.b.get("static_root"),
			func(_p: Vector3) -> bool: return false)
		print("[roofs] static merge: ", mr)
	print("[roofs] props %d" % k.props_placed)


# ---------------------------------------------------------------- streets + city backdrop

func _streets_and_backdrop() -> void:
	var asphalt: Material = k.tex("asphalt_snow_patchy")
	var conc: Material = k.tex("concrete_wet")
	k.box(Vector3(13.0, S - 0.25, -40.0), Vector3(14.0, 0.5, 124.0), asphalt, "concrete")     # east street
	k.box(Vector3(-13.0, S - 0.25, -40.0), Vector3(14.0, 0.5, 124.0), asphalt, "concrete")    # west street
	k.box(Vector3(0.0, S - 0.25, -63.0), Vector3(12.0, 0.5, 6.0), conc, "concrete")            # alley under the jump
	k.box(Vector3(0.0, S - 0.25, 10.0), Vector3(12.0, 0.5, 20.0), conc, "concrete")           # yard behind A
	k.box(Vector3(0.0, S - 0.25, -95.0), Vector3(40.0, 0.5, 18.0), asphalt, "concrete")      # north street
	# kerbs + snow banks along the street edges
	var snow: Material = k.tex("snow_fresh")
	for x: float in [6.6, -6.6, 19.4, -19.4]:
		k.box(Vector3(x, S + 0.12, -40.0), Vector3(1.0, 0.25, 124.0), snow, "", 0.0, false)
	# backdrop rows (Sketchfab, CC-BY): facades face the block, bottoms on the street
	var east: Array = ["bld_chi_italianate_a", "bld_brown_flatfacade_3", "bld_chi_corner_hotel", "bld_brown_harlem_1", "bld_chi_italianate_b", "bld_brown_classic_1"]
	var west: Array = ["bld_brown_flatfacade_5", "bld_chi_party_wall", "bld_brown_flatfacade_1", "bld_chi_italianate_b", "bld_brown_flatfacade_9"]
	var north: Array = ["bld_down_artdeco_1", "bld_chi_corner_hotel", "bld_down_classicoffice_1"]
	var south: Array = ["bld_brown_flatfacade_9", "bld_chi_italianate_a"]
	_row(east, Vector3(20.0, S, -104.0), -PI * 0.5, 124.0)
	_row(west, Vector3(-20.0, S, 20.0), PI * 0.5, 124.0)
	_row(north, Vector3(-26.0, S, -104.0), 0.0, 52.0)
	_row(south, Vector3(26.0, S, 20.0), PI, 52.0)
	# street lamps (sodium) + a couple of lit shop fronts below
	for p: Vector3 in [Vector3(7.4, S + 6.0, -18.0), Vector3(7.4, S + 6.0, -52.0), Vector3(-7.4, S + 6.0, -36.0), Vector3(7.4, S + 6.0, -84.0)]:
		# street-kit cobra-head lamp (post on the kerb, arm over the street), light under the lens
		var arm := Vector3(signf(p.x), 0.0, 0.0)
		var base := Vector3(p.x - arm.x * 1.6, S, p.z)
		if k.prop(Props.STREET % "lamp", base, atan2(arm.x, arm.z), 1.0, "metal_thin", false) != null:
			k.col(base + Vector3(0, 2.0, 0), Vector3(0.24, 4.0, 0.24), "metal_thick")
			k.omni(base + arm * 2.1 + Vector3(0, 5.0, 0), Color(1.0, 0.58, 0.24), 4.5, 16.0, false, 1.0)
			continue
		k.omni(p, Color(1.0, 0.58, 0.24), 4.0, 16.0, false, 1.0)
		k.box(p + Vector3(0, 0.15, 0), Vector3(0.5, 0.12, 0.3), k.flat(Color(0.08, 0.08, 0.08), 0.5, 0.6), "", 0.0, false)
		k.box(p + Vector3(0, 0.07, 0), Vector3(0.3, 0.03, 0.2), k.glow(Color(1.0, 0.62, 0.3), 6.0), "", 0.0, false)
		k.box(Vector3(p.x + signf(p.x) * 0.5, (S + p.y) * 0.5, p.z), Vector3(0.14, p.y - S, 0.14), k.tex("metal_painted_chipped", Color(0.25, 0.27, 0.25)), "metal_thin")
	k.omni(Vector3(19.0, S + 2.5, -30.0), Color(1.0, 0.75, 0.45), 2.0, 10.0)
	k.omni(Vector3(-19.0, S + 2.5, -60.0), Color(0.6, 0.8, 1.0), 1.6, 9.0)


## Places buildings in a row from `start`, each facade facing the block (yaw), until `length` metres are used.
func _row(ids: Array, start: Vector3, yaw: float, length: float) -> void:
	var along := Vector3(cos(yaw), 0.0, -sin(yaw))   # building local +X in world
	var used: float = 0.0
	var i: int = 0
	while used < length and i < 12:
		var id: String = ids[i % ids.size()]
		i += 1
		var n: Node3D = k.prop(Kit.BLD % id, start + along * used, yaw, 1.0, "brick", false)
		if n == null:
			break
		Kit.vis_range(n, 140.0)
		var w: float = Kit.aabb_of(n).size.x
		used += maxf(w, 6.0) + 0.05


# ---------------------------------------------------------------- roof helpers

func _tar_roof(x0: float, x1: float, z0: float, z1: float, y: float) -> void:
	# body below the deck (brick), then 4x4 m tar tiles (bevelled, own collider)
	var w: float = x1 - x0
	var d: float = absf(z1 - z0)
	var zc: float = (z0 + z1) * 0.5
	k.box(Vector3((x0 + x1) * 0.5, (S + y - 0.1) * 0.5, zc), Vector3(w, y - 0.1 - S, d), k.tex("brick_old_dirty"), "brick")
	# one flat walking collider per roof (tile bevels leave grooves the capsule catches on)
	k.col(Vector3((x0 + x1) * 0.5, y - 0.05, zc), Vector3(w, 0.1, d), "concrete")
	var x: float = x0 + 2.0
	while x < x1 - 0.5:
		var z: float = maxf(z0, z1) - 2.0
		while z > minf(z0, z1) + 0.5:
			k.gen("roof_tar_tile", Vector3(x, y, z), 0.0, 1.0, false, false)
			z -= 4.0
		x += 4.0


## Parapet run between a and c along one axis; outward = direction off the roof (+X/-X/+Z/-Z).
func _parapet(a: Vector3, c: Vector3, outward: Vector3) -> void:
	var len: float = a.distance_to(c)
	if len < 0.3:
		return
	var n: int = maxi(1, int(ceil(len / 4.0 - 0.05)))
	var seg: float = len / float(n)
	var yaw: float = atan2(-outward.x, -outward.z)   # model outer face = local -Z
	var dir: Vector3 = (c - a).normalized()
	for i: int in n:
		var mid: Vector3 = a + dir * (seg * (float(i) + 0.5)) - outward * 0.235
		var p: Node3D = k.gen("roof_parapet", mid, yaw)
		if p:
			p.scale = Vector3(seg / 4.0, 1.0, 1.0)
	# snow cap on the coping + a drift at its foot on the roof side
	var snow: Material = k.tex("snow_fresh")
	var c0: Vector3 = (a + c) * 0.5 - outward * 0.235
	var along_x: bool = absf(dir.x) > 0.5
	var sz := Vector3(len if along_x else 0.42, 0.06, 0.42 if along_x else len)
	k.box(c0 + Vector3(0, 1.05, 0), sz, snow, "", 0.0, false)
	var dz := Vector3(len if along_x else 0.5, 0.1, 0.5 if along_x else len)
	k.box(c0 - outward * 0.45 + Vector3(0, 0.04, 0), dz, snow, "", 0.0, false)


## Steel service steps from y0 at z_from, n steps of `rise` going toward z_dir (+1/-1), centred on x.
func _steps(x: float, z_from: float, z_dir: float, y0: float, n: int, rise: float, tread: float, width: float = 1.2) -> void:
	var m: Material = k.tex("metal_painted_chipped", Color(0.3, 0.32, 0.3))
	for i: int in n:
		var top: float = y0 + rise * float(i + 1)
		var zc: float = z_from + z_dir * tread * (float(i) + 0.5)
		k.box(Vector3(x, (y0 + top) * 0.5 - 0.0, zc), Vector3(width, top - y0, tread), m, "")
	var len: float = tread * float(n)
	# the player has no step-up: one ramp collider under the treads (nav walks it too)
	var rise_all: float = rise * float(n)
	var ramp: StaticBody3D = k.col(Vector3(x, y0 + rise_all * 0.5 - 0.06, z_from + z_dir * len * 0.5), Vector3(width, 0.12, sqrt(len * len + rise_all * rise_all)), "metal_thin")
	ramp.rotation.x = atan2(rise_all, len) * -z_dir
	var rail: Material = k.flat(Color(0.05, 0.05, 0.05), 0.5, 0.7)
	for sx: float in [-width * 0.5, width * 0.5]:
		var r: Node3D = k.box(Vector3(x + sx, y0 + rise * n * 0.5 + 0.9, z_from + z_dir * len * 0.5), Vector3(0.05, 0.05, len * 1.15), rail, "", 0.0, false)
		r.rotation.x = atan2(rise * n, len) * -z_dir


# ---------------------------------------------------------------- building A (arrival roof)

func _building_a() -> void:
	_tar_roof(-6.0, 6.0, 0.0, -20.0, 0.0)
	# tenement facade with the fire escape we climbed, facing the yard (+Z)
	var fac: Node3D = k.gen("facade_tenement_4f", Vector3(0.0, -13.2, 0.0), PI)
	if fac:
		var leaf: Node3D = fac.find_child("ladder_leaf", true, false) as Node3D
		if leaf:
			leaf.position.y -= 2.5   # dropped: that is how we came up
	k.box(Vector3(-5.05, 0.5, -0.2), Vector3(1.9, 1.0, 0.4), k.tex("brick_old_dirty"), "brick")
	k.box(Vector3(5.05, 0.5, -0.2), Vector3(1.9, 1.0, 0.4), k.tex("brick_old_dirty"), "brick")
	_parapet(Vector3(-6, 0, 0), Vector3(-6, 0, -20), Vector3(-1, 0, 0))
	_parapet(Vector3(6, 0, 0), Vector3(6, 0, -20), Vector3(1, 0, 0))
	k.gen("roof_chimney", Vector3(-4.0, 0.0, -7.0))
	k.gen("roof_chimney", Vector3(3.6, 0.0, -14.0), PI * 0.5)
	k.gen("roof_skylight", Vector3(-1.6, 0.0, -11.0))
	k.gen("roof_hatch", Vector3(4.0, 0.0, -17.5))
	k.gen("roof_tv_antenna", Vector3(-4.4, 0.0, -16.5), 0.4)
	var ac: Node3D = k.model("exterior_aircon_unit", Vector3(2.2, 0.32, -6.5), PI)
	if ac:
		k.col(Vector3(2.2, 0.47, -6.5), Vector3(1.8, 0.93, 0.4), "metal_thin")
	k.model("old_military_crate", Vector3(-0.2, 0.0, -4.8), 0.2)
	k.col(Vector3(-0.2, 0.15, -4.8), Vector3(1.8, 0.3, 1.0), "wood")
	k.model("barrel_03", Vector3(4.6, 0.0, -10.5))
	k.col(Vector3(4.6, 0.46, -10.5), Vector3(0.6, 0.93, 0.6), "metal_thick")
	# the hatch light on B, seen from here; a bare bulb over A's hatch
	k.omni(Vector3(4.0, 2.2, -17.0), Color(1.0, 0.72, 0.42), 1.6, 7.0, true)
	k.cover(Vector3(-4.0, 0.0, -8.0), Vector3(0, 0, -1), "high", 1)
	k.cover(Vector3(3.6, 0.0, -15.0), Vector3(0, 0, -1), "high", -1)
	k.cover(Vector3(-1.6, 0.0, -12.3), Vector3(0, 0, -1), "low", 0)
	k.cover(Vector3(2.2, 0.0, -7.3), Vector3(0, 0, -1), "low", 1)
	k.cover(Vector3(-0.2, 0.0, -5.7), Vector3(0, 0, -1), "low", 0)


# ---------------------------------------------------------------- building B (higher roof, water tower, hatch)

func _building_b() -> void:
	var y: float = 1.2
	_tar_roof(-6.0, 6.0, -20.0, -40.0, y)
	_parapet(Vector3(-6, y, -20), Vector3(-6, y, -40), Vector3(-1, 0, 0))
	_parapet(Vector3(6, y, -20), Vector3(6, y, -40), Vector3(1, 0, 0))
	# south edge over roof A and north edge over roof C: a 1.2 m step with only a low coping, so both sides see
	# each other over it (chest-high cover); steel steps up/down
	var cope: Material = k.tex("concrete_wet", Color(0.7, 0.68, 0.64))
	for z: float in [-20.15, -39.85]:
		k.box(Vector3(-3.95, y + 0.15, z), Vector3(4.1, 0.3, 0.3), cope, "concrete")
		k.box(Vector3(3.95, y + 0.15, z), Vector3(4.1, 0.3, 0.3), cope, "concrete")
		k.box(Vector3(0.0, y + 0.31, z), Vector3(12.0, 0.04, 0.34), k.tex("snow_fresh"), "", 0.0, false)
	k.box(Vector3(0.0, y - 0.6, -19.99), Vector3(12.0, 1.2, 0.02), k.tex("brick_old_dirty"), "", 0.0, false)
	_steps(-1.0, -17.0, -1.0, 0.0, 6, 0.2, 0.5)
	_steps(1.0, -43.0, 1.0, 0.0, 6, 0.2, 0.5)
	k.gen("roof_water_tower", Vector3(-3.2, y, -33.5))
	k.omni(Vector3(-3.2, y + 9.4, -33.5), Color(1.0, 0.1, 0.05), 0.8, 4.0, false, 0.4)
	k.box(Vector3(-3.2, y + 9.15, -33.5), Vector3(0.12, 0.12, 0.12), k.glow(Color(1.0, 0.1, 0.05), 8.0), "", 0.0, false)
	k.gen("roof_chimney", Vector3(4.4, y, -26.5))
	k.gen("roof_chimney", Vector3(-4.6, y, -24.0), PI * 0.5)
	var hatch: Node3D = k.gen("roof_hatch", Vector3(2.4, y, -31.0), PI)
	if hatch:
		_hatch_lid = hatch.find_child("lid", true, false) as Node3D
	k.omni(Vector3(2.4, y + 2.4, -30.2), Color(1.0, 0.7, 0.4), 2.2, 8.0, true)
	k.box(Vector3(2.4, y + 2.3, -30.0), Vector3(0.1, 0.1, 0.1), k.glow(Color(1.0, 0.8, 0.5), 10.0), "", 0.0, false)
	k.box(Vector3(2.4, y + 1.2, -29.95), Vector3(0.05, 2.3, 0.05), k.flat(Color(0.05, 0.05, 0.05), 0.5, 0.6), "", 0.0, false)
	var ac: Node3D = k.model("exterior_aircon_unit", Vector3(-1.0, y + 0.32, -37.6))
	if ac:
		k.col(Vector3(-1.0, y + 0.47, -37.6), Vector3(1.8, 0.93, 0.4), "metal_thin")
	k.gen("roof_tv_antenna", Vector3(4.6, y, -37.0), 1.2)
	# cover: player side (facing -Z) and bratva side (facing +Z)
	k.cover(Vector3(4.4, y, -25.6), Vector3(0, 0, -1), "high", -1)
	k.cover(Vector3(-4.6, y, -23.2), Vector3(0, 0, -1), "high", 1)
	k.cover(Vector3(-3.2, y, -31.2), Vector3(0, 0, 1), "high", 1)
	k.cover(Vector3(-1.0, y, -36.9), Vector3(0, 0, 1), "low", 0)
	k.cover(Vector3(4.4, y, -27.6), Vector3(0, 0, 1), "high", -1)
	k.cover(Vector3(2.4, y, -32.2), Vector3(0, 0, 1), "low", 1)


# ---------------------------------------------------------------- building C (washing lines, stair bulkhead)

func _building_c() -> void:
	_tar_roof(-6.0, 6.0, -40.0, -60.0, 0.0)
	_parapet(Vector3(-6, 0, -40), Vector3(-6, 0, -60), Vector3(-1, 0, 0))
	_parapet(Vector3(6, 0, -40), Vector3(6, 0, -60), Vector3(1, 0, 0))
	# north edge over the alley: the gap at x -2.2..0.2 is the jump (a low curb + an invisible rail until the jump)
	_parapet(Vector3(-6, 0, -60), Vector3(-2.2, 0, -60), Vector3(0, 0, -1))
	_parapet(Vector3(0.2, 0, -60), Vector3(6, 0, -60), Vector3(0, 0, -1))
	k.box(Vector3(-1.0, 0.12, -59.8), Vector3(2.4, 0.24, 0.4), k.tex("brick_old_dirty"), "brick")
	k.box(Vector3(-1.0, 0.26, -59.8), Vector3(2.4, 0.04, 0.45), k.tex("snow_fresh"), "", 0.0, false)
	_edge_block = k.box(Vector3(-1.0, 0.8, -59.85), Vector3(2.4, 1.6, 0.3), k.flat(Color(0, 0, 0)), "concrete")
	for c: Node in _edge_block.get_children():
		if c is MeshInstance3D:
			(c as MeshInstance3D).visible = false
	# stair bulkhead (brick hut) the second group comes out of
	var brick: Material = k.tex("brick_old_dirty")
	k.box(Vector3(-4.2, 1.3, -50.0), Vector3(2.8, 2.6, 3.0), brick, "brick")
	k.box(Vector3(-4.2, 2.66, -50.0), Vector3(3.0, 0.12, 3.2), k.tex("roof_tar"), "", 0.0, true)
	k.box(Vector3(-4.2, 2.76, -50.0), Vector3(3.0, 0.08, 3.2), k.tex("snow_fresh"), "", 0.0, false)
	_bulkhead_door = k.box(Vector3(-2.78, 1.05, -50.0), Vector3(0.06, 2.1, 0.95), k.tex("metal_painted_chipped", Color(0.35, 0.4, 0.36)), "", 0.0, true)
	k.omni(Vector3(-2.4, 2.4, -50.0), Color(1.0, 0.7, 0.4), 1.4, 6.0, true)
	k.box(Vector3(-2.68, 2.3, -50.0), Vector3(0.14, 0.1, 0.14), k.glow(Color(1.0, 0.8, 0.5), 8.0), "", 0.0, false)
	k.gen("roof_washing_line", Vector3(1.4, 0.0, -48.0), 0.15)
	k.gen("roof_washing_line", Vector3(-1.0, 0.0, -54.6), -0.1)
	k.gen("roof_chimney", Vector3(4.2, 0.0, -55.5))
	k.gen("roof_chimney", Vector3(3.8, 0.0, -44.0), PI * 0.5)
	k.gen("roof_skylight", Vector3(1.8, 0.0, -51.8), PI * 0.5)
	k.gen("roof_tv_antenna", Vector3(-4.6, 0.0, -57.5), 2.0)
	k.model("old_military_crate", Vector3(-2.6, 0.0, -45.0), 1.4)
	k.col(Vector3(-2.6, 0.15, -45.0), Vector3(1.0, 0.3, 1.8), "wood", 1.4)
	k.cover(Vector3(3.8, 0.0, -43.2), Vector3(0, 0, -1), "high", -1)
	k.cover(Vector3(1.8, 0.0, -50.6), Vector3(0, 0, -1), "low", 0)
	k.cover(Vector3(4.2, 0.0, -54.7), Vector3(0, 0, -1), "high", -1)
	k.cover(Vector3(-4.2, 0.0, -48.2), Vector3(0, 0, -1), "high", 1)
	k.cover(Vector3(-4.2, 0.0, -51.8), Vector3(0, 0, 1), "high", 1)
	k.cover(Vector3(4.2, 0.0, -56.4), Vector3(0, 0, 1), "high", -1)
	k.cover(Vector3(1.8, 0.0, -53.0), Vector3(0, 0, 1), "low", 0)


# ---------------------------------------------------------------- building D (across the alley)

func _building_d_shell() -> void:
	var brick: Material = k.tex("brick_old_dirty", Color(0.85, 0.8, 0.78))
	var top: float = 4.8
	var h: float = top - S
	var t: float = 0.4
	# south facade with the target window (opening sill F+0.3, top F+2.6, x -1.9..-0.1)
	var win: Array = [WIN_X - 0.9, WIN_X + 0.9, F + 0.3 - S, F + 2.6 - S]
	k.wall_x(-66.2, -6.0, 6.0, S, h, t, brick, "brick", [win])
	k.wall_x(-86.0, -6.0, 6.0, S, h, t, brick, "brick")
	k.wall_z(-6.0, -66.0, -86.2, S, h, t, brick, "brick")
	# east wall: street door at the stairwell bottom (z -77.4..-78.6)
	k.wall_z(6.0, -66.0, -86.2, S, h, t, brick, "brick", [[-77.4, -78.6, 0.0, 2.3]])
	k.box(Vector3(0.0, top + 0.1, -76.1), Vector3(12.4, 0.2, 20.4), k.tex("roof_tar"), "concrete")
	k.box(Vector3(0.0, top + 0.25, -76.1), Vector3(12.4, 0.1, 20.4), k.tex("snow_fresh"), "", 0.0, false)
	# cornice + sill bands
	var stone: Material = k.tex("concrete_wet", Color(0.75, 0.72, 0.68))
	k.box(Vector3(0.0, top - 0.2, -65.9), Vector3(12.6, 0.4, 0.3), stone, "", 0.0, true)
	# dummy windows on the facade (dark glass + frame, some lit) so it reads as a tenement
	var rows: Array = [S + 1.0, S + 4.2, S + 7.4, F + 0.3, F + 3.5]
	var cols: Array = [-4.2, WIN_X, 2.2, 4.6]
	var rng := RandomNumberGenerator.new()
	rng.seed = 1994
	for y: float in rows:
		for x: float in cols:
			if is_equal_approx(y, F + 0.3) and is_equal_approx(x, WIN_X):
				continue
			var lit: bool = rng.randf() < 0.3
			var kind: int = (1 + rng.randi() % 3) if lit else 0
			Props.window_dummy(k.b, k.origin + Vector3(x, y + 1.0, -65.9), Vector3(0, 0, 1), 1.1, 1.7, kind, rng)
			k.box(Vector3(x, y - 0.05, -65.9), Vector3(1.3, 0.1, 0.25), stone, "", 0.0, false)
			k.box(Vector3(x, y + 1.95, -65.93), Vector3(1.3, 0.18, 0.15), stone, "", 0.0, false)
	# the target window: frame, two panes (glass layer), warm light behind, sill with snow
	var wood: Material = k.tex("planks_old", Color(0.55, 0.42, 0.3))
	var cx: float = WIN_X
	k.box(Vector3(cx, F + 0.25, WIN_Z + 0.15), Vector3(2.0, 0.1, 0.35), stone, "", 0.0, false)
	k.box(Vector3(cx, F + 0.32, WIN_Z + 0.2), Vector3(1.9, 0.05, 0.25), k.tex("snow_fresh"), "", 0.0, false)
	for sx: float in [-0.92, 0.92]:
		k.box(Vector3(cx + sx, F + 1.45, WIN_Z), Vector3(0.08, 2.3, 0.14), wood, "", 0.0, false)
	k.box(Vector3(cx, F + 2.6, WIN_Z), Vector3(1.92, 0.08, 0.14), wood, "", 0.0, false)
	k.box(Vector3(cx, F + 1.45, WIN_Z), Vector3(0.06, 2.3, 0.1), wood, "", 0.0, false)
	for sx: float in [-0.45, 0.45]:
		_window_glass.append(k.box(Vector3(cx + sx, F + 1.45, WIN_Z), Vector3(0.86, 2.26, 0.02), k.glass(), "glass", 0.0, false))
	k.spot(Vector3(cx, F + 2.4, -67.6), Vector3(cx, F, -62.0), Color(1.0, 0.68, 0.38), 3.0, 12.0, 55.0, false)


# ---------------------------------------------------------------- the 1994 flat (living room, kitchen, hall)

func _apartment() -> void:
	var parquet: Material = k.tex("parquet_floor")
	var damask: Material = k.tex("wallpaper_damask", Color(0.95, 0.9, 0.88))
	var faded: Material = k.tex("wallpaper_faded")
	var plaster: Material = k.tex("plaster_painted_peeling", Color(0.92, 0.9, 0.85))
	var tiles: Material = k.tex("tiles_kitchen")
	var h: float = CEIL - F
	# floor + ceiling (also the stairwell landing at F)
	k.box(Vector3(0.0, F - 0.15, -71.2), Vector3(11.6, 0.3, 9.6), parquet, "wood")
	k.box(Vector3(3.7, F + 0.004, -69.5), Vector3(4.2, 0.01, 6.2), tiles, "", 0.0, false)
	k.box(Vector3(0.0, CEIL + 0.15, -76.1), Vector3(11.6, 0.3, 19.4), plaster, "concrete")
	# room walls inside the brick shell (veneers carry the wallpaper; partitions are plaster = wallbang)
	k.wall_x(-66.42, -5.8, 1.6, F, h, 0.04, damask, "", [[WIN_X - 0.9, WIN_X + 0.9, 0.3, 2.6]])
	k.wall_x(-66.42, 1.6, 5.8, F, h, 0.04, tiles, "", [[3.0, 4.4, 1.0, 2.2]])
	k.wall_z(-5.78, -66.4, -76.0, F, h, 0.04, damask)
	k.wall_z(5.78, -66.4, -72.6, F, h, 0.04, tiles)
	k.wall_z(1.6, -66.4, -72.6, F, h, 0.12, plaster, "plaster", [[-67.9, -69.3, 0.0, 2.1]])
	k.wall_x(-72.6, -5.8, 5.8, F, h, 0.12, faded, "plaster", [[-1.8, -0.5, 0.0, 2.1], [2.7, 4.0, 0.0, 2.1]])
	# hall north wall: front door opening (apt_door frame 1.19 x 2.29) at x 4.7; the stairwell is behind it
	k.wall_x(-76.0, -5.8, 5.8, F, h, 0.15, faded, "plaster", [[4.105, 5.295, 0.0, 2.29]])
	k.wall_z(3.55, -76.0, -82.2, S, CEIL - S, 0.12, plaster, "plaster")   # stairwell west wall, all storeys
	# skirting + crown moulding in the living room
	var trim: Material = k.tex("planks_old", Color(0.45, 0.32, 0.22))
	k.box(Vector3(-2.1, F + 0.06, -66.46), Vector3(7.4, 0.12, 0.03), trim, "", 0.0, false)
	k.box(Vector3(-2.1, CEIL - 0.06, -66.46), Vector3(7.4, 0.12, 0.06), trim, "", 0.0, false)
	k.box(Vector3(-5.74, F + 0.06, -69.5), Vector3(0.03, 0.12, 6.2), trim, "", 0.0, false)
	# curtains either side of the window
	var curtain: Material = k.flat(Color(0.42, 0.08, 0.06), 0.9)
	for sx: float in [-1.15, 1.15]:
		k.box(Vector3(WIN_X + sx, F + 1.4, -66.55), Vector3(0.4, 2.5, 0.08), curtain, "fabric", 0.0, true)
	# living room: tree, TV, sofa, armchair, table, shelf, radiator, chandelier, rug, pictures
	var tree: Node3D = k.gen("apt_xmas_tree", Vector3(-4.8, F, -67.4))
	if tree:
		_tree_lights = tree.find_child("lights", true, false) as Node3D
		Kit.emission(tree, 4.0)
	k.omni(Vector3(-4.8, F + 1.3, -67.6), Color(1.0, 0.5, 0.35), 0.8, 3.5, false, 0.3)
	k.manifest("prop_cabinet_vintage", Vector3(-5.35, F, -70.0), PI * 0.5)
	k.col(Vector3(-5.35, F + 0.45, -70.0), Vector3(0.5, 0.9, 1.2), "wood")
	var tv: Node3D = k.model("Television_01", Vector3(-5.3, F + 0.9, -70.0), PI * 0.5, 1.15)
	if tv == null:
		k.model("television_02", Vector3(-5.3, F + 0.9, -70.0), PI * 0.5, 1.4)
	k.box(Vector3(-5.02, F + 1.17, -70.0), Vector3(0.02, 0.33, 0.44), k.glow(Color(0.45, 0.55, 0.9), 1.8), "", 0.0, false)
	_tv_light = k.omni(Vector3(-4.6, F + 1.2, -70.0), Color(0.5, 0.6, 1.0), 0.9, 4.0, false, 0.2)
	k.manifest("prop_sofa", Vector3(-2.3, F, -70.2), -PI * 0.5)
	k.col(Vector3(-2.3, F + 0.4, -70.2), Vector3(0.9, 0.8, 2.0), "fabric")
	k.manifest("prop_armchair", Vector3(-3.9, F, -68.2), PI * 0.8)
	k.col(Vector3(-3.9, F + 0.4, -68.2), Vector3(0.8, 0.8, 0.8), "fabric")
	k.box(Vector3(-3.4, F + 0.006, -69.8), Vector3(2.6, 0.012, 3.0), k.flat(Color(0.3, 0.08, 0.07), 0.95), "", 0.0, false)
	k.model("WoodenTable_01", Vector3(-0.2, F, -71.0), 0.0, 0.85)
	k.col(Vector3(-0.2, F + 0.27, -71.0), Vector3(1.5, 0.55, 0.6), "wood")
	for p: Array in [[Vector3(-0.7, F, -70.4), PI], [Vector3(0.3, F, -70.4), PI], [Vector3(-0.2, F, -71.7), 0.0]]:
		k.model("dining_chair_02", p[0], p[1])
	k.model("wooden_bookshelf_worn", Vector3(-5.45, F, -72.1), PI * 0.5)
	k.col(Vector3(-5.45, F + 1.0, -72.1), Vector3(0.55, 2.0, 1.35), "wood")
	k.gen("apt_radiator", Vector3(-3.6, F, -66.45))
	k.gen("apt_picture_frames", Vector3(-3.6, F, -72.53), PI)
	k.manifest("prop_chandelier", Vector3(-2.4, CEIL, -69.4))
	k.omni(Vector3(-2.4, CEIL - 0.7, -69.4), Color(1.0, 0.74, 0.46), 2.2, 7.5, true)
	# kitchen: counter + fridge + stove, small table; the old couple hides by the counter
	var cab: Material = k.tex("planks_old", Color(0.75, 0.7, 0.6))
	k.box(Vector3(5.45, F + 0.45, -69.4), Vector3(0.6, 0.9, 4.4), cab, "wood")
	k.box(Vector3(5.45, F + 0.92, -69.4), Vector3(0.64, 0.04, 4.44), k.tex("tiles_bathroom"), "", 0.0, false)
	k.model("vintage_microwave", Vector3(5.45, F + 0.94, -67.6), -PI * 0.5, 0.6)
	k.model("vintage_electric_kettle", Vector3(5.45, F + 0.94, -70.6), -PI * 0.5)
	k.box(Vector3(5.4, F + 0.9, -72.0), Vector3(0.7, 1.8, 0.7), k.tex("metal_painted_chipped", Color(0.95, 0.93, 0.85)), "metal_thin")
	k.box(Vector3(5.4, F + 0.45, -66.95), Vector3(0.7, 0.9, 0.7), k.tex("metal_painted_chipped", Color(0.85, 0.85, 0.82)), "metal_thick")
	k.model("WoodenTable_01", Vector3(3.2, F, -67.6), PI * 0.5, 0.6)
	k.col(Vector3(3.2, F + 0.27, -67.6), Vector3(0.45, 0.55, 1.1), "wood")
	k.omni(Vector3(3.7, CEIL - 0.3, -69.5), Color(1.0, 0.85, 0.65), 1.4, 6.0, false)
	_civilian("char_crew_suit_grey_beard", Vector3(4.6, F, -70.9), -PI * 0.5)
	_civilian("char_crew_suit_charcoal", Vector3(4.0, F, -71.8), -PI * 0.35)
	# hall: runner, coat rack, phone table, bulb
	k.box(Vector3(0.0, F + 0.006, -74.3), Vector3(9.0, 0.012, 1.0), k.flat(Color(0.25, 0.1, 0.08), 0.95), "", 0.0, false)
	k.rest("coat_rack", Vector3(-5.2, F, -75.4), 0.0)
	k.model("ClassicNightstand_01", Vector3(-2.6, F, -75.6), 0.0)
	k.gen("safe_rotary_phone", Vector3(-2.6, F + 0.7, -75.6), PI)
	k.gen("apt_picture_frames", Vector3(1.2, F, -72.67), 0.0)
	k.omni(Vector3(0.0, CEIL - 0.3, -74.3), Color(1.0, 0.72, 0.45), 1.2, 6.0, false)
	# front door (kickable)
	var door: Node3D = k.gen("apt_door", Vector3(4.7, F, -76.0), 0.0, 1.0, false)
	if door:
		var leaf: Node3D = door.find_child("door_leaf", true, false) as Node3D
		if leaf:
			_apt_door = DoorScript.new()
			add_child(_apt_door)
			_apt_door.call("setup", leaf, 100.0, Vector3(0, 0, -1))


## A cowering civilian (old couple): swarm character in crouch_idle, a damageable body that sets civilians_ok.
func _civilian(look: String, p: Vector3, yaw: float) -> void:
	var path: String = CHAR_DIR + look + ".glb"
	var root := Node3D.new()
	root.name = "Civilian"
	root.position = O + p
	root.rotation.y = yaw
	(k.b.get("deco_root") as Node3D).add_child(root)
	if ResourceLoader.exists(path):
		var ch: Node3D = (load(path) as PackedScene).instantiate()
		root.add_child(ch)
		for ap: Node in ch.find_children("*", "AnimationPlayer", true, false):
			var anim: AnimationPlayer = ap
			for nm: String in ["crouch_idle", "crouch_idle_loop", "sit_idle", "idle"]:
				if anim.has_animation(nm):
					anim.get_animation(nm).loop_mode = Animation.LOOP_LINEAR
					anim.play(nm)
					anim.seek(randf() * 2.0, true)
					break
	var body := CivilianBody.new()
	body.director = self
	body.position = Vector3(0, 0.55, 0)
	var cs := CollisionShape3D.new()
	var cap := CapsuleShape3D.new()
	cap.radius = 0.3
	cap.height = 1.1
	cs.shape = cap
	body.add_child(cs)
	root.add_child(body)
	_civ_nodes.append(root)


class CivilianBody extends StaticBody3D:
	var director: Node
	var hit: bool = false

	func _ready() -> void:
		collision_layer = 4      # actors layer: bullets hit, the player does not walk through
		collision_mask = 0
		set_meta("surface", "flesh")
		add_to_group("damageable")
		add_to_group("civilian")

	func take_damage(_info: Variant) -> void:
		if hit:
			return
		hit = true
		if director and director.has_method("on_civilian_shot"):
			director.call("on_civilian_shot", self)


func on_civilian_shot(_body: Node) -> void:
	if not civilians_ok:
		return
	civilians_ok = false
	Loader.set_flag(self, "civilians_ok", false)
	_say("Nicky", "Boss! They're civilians! Jesus...", 2.6)
	for c: Node3D in _civ_nodes:
		var tw := c.create_tween()
		tw.tween_property(c, "rotation:x", -PI * 0.45, 0.5)


# ---------------------------------------------------------------- stairwell (3 storeys, wood, balusters wallbang)

func _stairwell() -> void:
	var planks: Material = k.tex("planks_old", Color(0.62, 0.45, 0.32))
	var plaster: Material = k.tex("plaster_painted_peeling", Color(0.82, 0.8, 0.72))
	var faded: Material = k.tex("wallpaper_faded", Color(0.85, 0.82, 0.75))
	# north wall of the stairwell (other flats behind it)
	k.wall_x(-82.2, 3.55, 5.8, S, CEIL - S, 0.12, plaster, "plaster")
	# hall wall z=-76 below the flat (the storeys under it)
	k.wall_x(-76.05, 3.55, 5.8, S, F - S, 0.12, faded, "plaster", [[4.105, 5.295, 0.0, 2.29], [4.105, 5.295, 3.2, 5.49], [4.105, 5.295, 6.4, 8.69]])
	var storeys: Array = [F, F - 3.2, F - 6.4]
	for i: int in storeys.size():
		var y: float = storeys[i]
		# floor landing at y
		k.box(Vector3(4.675, y - 0.12, -76.85), Vector3(2.25, 0.24, 1.5), planks, "wood")
		if i > 0:
			var d: Node3D = k.gen("apt_door", Vector3(4.7, y, -76.0), 0.0, 1.0, false)
			if d:
				pass   # neighbours' doors stay shut
			k.omni(Vector3(4.6, y + 2.2, -77.0), Color(1.0, 0.7, 0.42), 1.1, 5.0, i == 1, 0.5)
			k.box(Vector3(4.6, y + 2.35, -77.0), Vector3(0.09, 0.09, 0.09), k.glow(Color(1.0, 0.8, 0.5), 8.0), "", 0.0, false)
		# flight down from y (x 5.25, climbing +Z from the half landing), half landing, flight down to y - 3.2
		k.gen("apt_stair_flight", Vector3(5.25, y - 1.6, -79.68))
		_half_landing(Vector3(4.675, y - 1.6, -80.24), planks)
		k.gen("apt_stair_flight", Vector3(4.15, y - 3.2, -77.6), PI)
		# small window on the half landing (east wall), cold light
		k.box(Vector3(5.77, y - 0.4, -80.2), Vector3(0.04, 1.0, 0.7), k.glow(Color(0.35, 0.45, 0.65), 0.6), "", 0.0, false)
	k.omni(Vector3(4.6, CEIL - 0.3, -77.0), Color(1.0, 0.72, 0.45), 1.2, 5.0, true, 0.5)
	k.box(Vector3(4.6, CEIL - 0.25, -77.0), Vector3(0.09, 0.09, 0.09), k.glow(Color(1.0, 0.8, 0.5), 8.0), "", 0.0, false)
	# lobby at street level: tiles, mailboxes, the street door
	k.box(Vector3(4.675, S - 0.1, -79.1), Vector3(2.25, 0.2, 6.2), k.tex("tiles_kitchen", Color(0.7, 0.68, 0.62)), "concrete")
	k.gen("apt_mailboxes", Vector3(3.62, S, -79.0), -PI * 0.5)
	k.omni(Vector3(4.8, S + 2.4, -78.4), Color(1.0, 0.72, 0.45), 1.4, 6.0, true, 0.5)
	var sd: Node3D = k.gen("apt_door", Vector3(6.0, S, -78.0), PI * 0.5, 1.0, false)
	if sd:
		sd.name = "StreetDoor"
	k.cover(Vector3(4.15, F, -77.2), Vector3(0, 0, -1), "low", 0)


func _half_landing(c: Vector3, m: Material) -> void:
	k.box(c - Vector3(0, 0.09, 0), Vector3(2.25, 0.18, 1.12), m, "wood")
	var post: Material = k.tex("planks_old", Color(0.5, 0.33, 0.2))
	# open side rail (west edge toward the well is closed by the flights; south rail between the flights' ends)
	k.box(c + Vector3(0, 0.95, -0.52), Vector3(2.2, 0.06, 0.06), post, "", 0.0, false)
	for i: int in 9:
		k.box(c + Vector3(-1.0 + 0.25 * float(i), 0.47, -0.52), Vector3(0.035, 0.94, 0.035), post, "", 0.0, false)
	k.col(Vector3(c.x, c.y + 0.5, c.z - 0.52), Vector3(2.2, 1.0, 0.08), "wood")


# ---------------------------------------------------------------- Volkov on Carrow St (story beat C2)

func _volkov_street() -> void:
	var truck: Node3D = k.prop("res://swarm/vehicles/car_suv_bratva.glb", Vector3(12.4, S, -51.0), 0.25, 1.0, "car_body", false)
	if truck:
		k.spot(Vector3(12.0, S + 0.8, -53.4), Vector3(11.0, S, -62.0), Color(1.0, 0.95, 0.85), 6.0, 18.0, 30.0, false)
	var path: String = CHAR_DIR + "char_bratva_leather_long.glb"
	if ResourceLoader.exists(path):
		_volkov = (load(path) as PackedScene).instantiate()
		_volkov.name = "Volkov"
		_volkov.position = P(10.6, S, -49.6)
		_volkov.rotation.y = -PI * 0.5
		(k.b.get("deco_root") as Node3D).add_child(_volkov)
		for ap: Node in _volkov.find_children("*", "AnimationPlayer", true, false):
			var anim: AnimationPlayer = ap
			for nm: String in ["idle_phone", "idle_phone_loop", "talk", "idle"]:
				if anim.has_animation(nm):
					anim.get_animation(nm).loop_mode = Animation.LOOP_LINEAR
					anim.play(nm)
					break
	k.omni(Vector3(10.6, S + 3.0, -49.6), Color(1.0, 0.6, 0.3), 1.5, 6.0)


# ---------------------------------------------------------------- interactables, fall catch

func _triggers() -> void:
	var root: Node3D = level.get("triggers_root")
	var w: Area3D = InteractableScript.new().setup("window", "Jump for the window", P(WIN_X, 1.0, -58.9), Vector3(3.0, 2.0, 2.2), 0.25)
	w.set("enabled", false)
	root.add_child(w)
	w.connect("activated", func(_by: Node) -> void: _window_jump())
	interacts["window"] = w
	var d: Area3D = InteractableScript.new().setup("apt_door", "Kick the door open", P(4.7, F + 1.0, -75.3), Vector3(1.6, 2.0, 1.4), 0.3)
	root.add_child(d)
	d.connect("activated", func(_by: Node) -> void: _kick_door())
	interacts["apt_door"] = d
	var s: Area3D = InteractableScript.new().setup("street_door", "Out the street door - to the Vesuvio", P(5.2, S + 1.0, -78.0), Vector3(1.4, 2.0, 1.6), 0.4)
	root.add_child(s)
	s.set("enabled", false)   # on once the stairwell men (g3) are down
	s.connect("activated", func(_by: Node) -> void: _street_door())
	interacts["street_door"] = s
	# fall catch over the streets and the alley (respawn at the checkpoint)
	for box: Array in [[Vector3(0, S + 1.2, -63.0), Vector3(12, 1.6, 6)], [Vector3(13, S + 1.2, -40), Vector3(13, 1.6, 124)],
			[Vector3(-13, S + 1.2, -40), Vector3(13, 1.6, 124)], [Vector3(0, S + 1.2, 10.0), Vector3(12, 1.6, 19)]]:
		var a := Area3D.new()
		a.name = "FallCatch"
		a.collision_layer = 32
		a.collision_mask = 2
		a.position = O + (box[0] as Vector3)
		var cs := CollisionShape3D.new()
		var bs := BoxShape3D.new()
		bs.size = box[1]
		cs.shape = bs
		a.add_child(cs)
		root.add_child(a)
		a.body_entered.connect(_on_fall)


func _on_fall(body: Node) -> void:
	if not body.is_in_group("player") or _jumping:
		return
	_say("Nicky", "Boss! Watch your step!", 2.0)
	level.call("respawn_player", body)
	Game.log_event("fall", {})


# ================================================================ runtime

func start() -> void:
	Game.player_respawned.connect(_on_respawn)
	get_tree().create_timer(3.0).timeout.connect(func() -> void: Loader.prefetch(self, "safehouse"))
	_step("C1_roofs")
	Loader.checkpoint(level, "C2", spawn)
	Loader.objective(self, "Cross the rooftops", P(-1.0, 0.0, -17.0))
	Loader.hint(self, "roof_cover", "Chimneys and parapets are brick: they stop bullets. Skylights do not.")
	_say("Nicky", "Over the roofs, boss. Keep your head down.", 2.6)


func _step(s: String) -> void:
	if steps_done.has(s):
		return
	step = s
	steps_done[s] = snappedf(_t, 0.1)
	Game.log_event("section_step", {"section": "roofs", "step": s})
	step_changed.emit(s)


func _physics_process(delta: float) -> void:
	if level == null:
		return
	_t += delta
	var pl: Node3D = Loader.player_of(level)
	if pl == null:
		return
	if _jumping:
		_jump_tick(pl, delta)
		return
	var rp: Vector3 = pl.global_position - O
	var alive_now: int = all_alive_bratva().size()
	max_alive = maxi(max_alive, alive_now)
	_straggler_tick(delta, alive_now)
	match step:
		"C1_roofs":
			if rp.z < -6.0 or _t > 20.0:
				_spawn_g1()
		"C1_fight":
			if alive_in("g1").is_empty():
				_step("C2_roofs")
				Loader.objective(self, "Over the next roof", P(1.0, 0.0, -42.0))
				_say("Nicky", "Clear! Keep movin', boss.", 2.0)
		"C2_roofs":
			if rp.z < -29.0:
				_spawn_g2()
		"C2_fight":
			if alive_in("g2").is_empty():
				_step("C3_window")
				(interacts["window"] as Area3D).set("enabled", true)
				Loader.objective(self, "Jump for the lit window across the alley", P(WIN_X, F + 1.2, WIN_Z))
				Loader.checkpoint(level, "C2", Transform3D(Basis.IDENTITY, P(1.0, 0.05, -44.0)))
				_say_later(1.0, "Nicky", "Too far! ...The window - go, go!", 3.0, "vo_nicky_window")
		"C5_stairwell":
			if not waves.has("g3") and pl.global_position.y < O.y + S + 2.2:
				_spawn_g3()
			if waves.has("g3") and (_wave_spots.get("g3", []) as Array).size() >= 2 and alive_in("g3").is_empty() and not bool((interacts["street_door"] as Area3D).get("enabled")):
				(interacts["street_door"] as Area3D).set("enabled", true)
				Loader.objective(self, "Out the street door, to the Vesuvio", P(5.2, S + 1.0, -78.0))
				_say("Nicky", "Stairs are clear. Street door, boss - the club's two blocks.", 2.8)
		"C3_window":
			var w: Area3D = interacts["window"]
			if w.call("player_inside") and Vector2(pl.velocity.x, pl.velocity.z).length() > 5.4 and pl.velocity.z < -2.0:
				w.call("activate", pl)
	_leader_look(pl, rp, delta)


func _process(delta: float) -> void:
	# snow follows the camera outdoors, off inside the flat/stairwell
	var cam: Camera3D = get_viewport().get_camera_3d()
	if cam and _snow:
		var cp: Vector3 = cam.global_position
		var inside: bool = false
		for a: AABB in _interiors:
			if a.has_point(cp):
				inside = true
		_snow.visible = not inside
		var want := Vector3(cp.x, cp.y + 12.0, cp.z)
		if _snow.global_position.distance_to(want) > 6.0:
			_snow.global_position = want
	if _tree_lights:
		_tree_lights.visible = fmod(_t, 1.6) < 1.1
	if _tv_light:
		_tv_light.light_energy = 0.6 + 0.5 * absf(sin(_t * 7.3) * sin(_t * 2.1))


## Saw Arkady Volkov: look at him for 2 s from roof B/C (DESIGN C2 story beat) -> saw_leader.
func _leader_look(pl: Node3D, rp: Vector3, delta: float) -> void:
	if saw_leader or _volkov == null or rp.z > -30.0 or rp.z < -62.0:
		return
	var cam: Camera3D = get_viewport().get_camera_3d()
	if cam == null:
		return
	var head: Vector3 = _volkov.global_position + Vector3(0, 1.6, 0)
	var to: Vector3 = head - cam.global_position
	if to.length() > 45.0 or (-cam.global_transform.basis.z).dot(to.normalized()) < cos(deg_to_rad(9.0)):
		_look_t = maxf(0.0, _look_t - delta)
		return
	_look_t += delta
	if _look_t >= 2.0:
		saw_leader = true
		Loader.set_flag(self, "saw_leader", true)
		_say("Nicky", "That's the one givin' orders. Remember the face.", 4.0, "vo_nicky_leader")


# ---------------------------------------------------------------- enemy groups (never more than 3 alive)

func _spawn_g1() -> void:
	_step("C1_fight")
	if _hatch_lid:
		var tw := _hatch_lid.create_tween()
		tw.tween_property(_hatch_lid, "rotation:x", deg_to_rad(-110.0), 0.5).set_trans(Tween.TRANS_BACK)
	Game.play_sfx("sfx_door_slam", P(2.4, 1.6, -31.0), 2.0)
	_shake(P(2.4, 1.6, -31.0), 0.25, 30.0)
	_say("Nicky", "Roof hatch - they're comin' up! Get to cover!", 2.6)
	Loader.objective(self, "Take out the men on the next roof", P(2.4, 1.2, -31.0))
	_wave("g1", [[P(2.4, 1.25, -31.8), "ak", "assault"], [P(-3.2, 1.25, -32.0), "ak", "holder"], [P(4.2, 1.25, -28.6), "shotgun", "assault"]])


func _spawn_g2() -> void:
	if not alive_in("g1").is_empty():
		return
	_step("C2_fight")
	if _bulkhead_door:
		var tw := _bulkhead_door.create_tween()
		tw.tween_property(_bulkhead_door, "position:x", _bulkhead_door.position.x + 0.05, 0.05)
		_bulkhead_door.rotation.y = -1.2
	Game.play_sfx("sfx_door_slam", P(-2.8, 1.0, -50.0), 2.0)
	_shake(P(-2.8, 1.0, -50.0), 0.25, 24.0)
	_say("Nicky", "Stairs on the next roof - here they come!", 2.4)
	Loader.objective(self, "Clear the last roof", P(-2.8, 0.0, -50.0))
	_wave("g2", [[P(-2.2, 0.05, -50.0), "ak", "assault"], [P(-2.0, 0.05, -51.2), "ak", "flanker"], [P(3.0, 0.05, -56.4), "ak", "holder"]])


func _spawn_g3() -> void:
	# The player is on the last flight: the street door bangs open and two men come into the lobby (flat floor, in
	# view). They used to wait on the landings, out of sight below the stair slabs, peeking at nothing (the player
	# never saw them and walked past them out of the street door).
	Game.play_sfx("sfx_door_bang", P(6.0, S + 1.0, -78.0), 3.0)
	_shake(P(6.0, S + 1.0, -78.0), 0.3, 8.0)
	_say("Nicky", "Street door! They're comin' in!", 2.0)
	Loader.objective(self, "Take out the two men in the lobby", P(5.0, S + 1.0, -79.5))
	_wave("g3", [[P(5.3, S + 0.05, -78.4), "shotgun", "assault"]])
	get_tree().create_timer(1.6).timeout.connect(func() -> void:
		if is_inside_tree():
			_wave("g3", [[P(5.1, S + 0.05, -79.0), "ak", "assault"]]))


## Player died in a roof fight and is back at the checkpoint: that group starts over (fresh men at their spots).
var _wave_spots: Dictionary = {}

func _on_respawn(_cp: String) -> void:
	var wn: String = {"C1_fight": "g1", "C2_fight": "g2", "C5_stairwell": "g3"}.get(step, "")
	if wn == "" or not is_inside_tree() or alive_in(wn).is_empty():
		return
	for a: Variant in waves.get(wn, []):
		if is_instance_valid(a):
			(a as Node).queue_free()
	waves[wn] = []
	_quiet = 0.0
	_wave(wn, _wave_spots.get(wn, []), false)
	Game.log_event("wave_reset", {"name": wn})


func _wave(name: String, spots: Array, record: bool = true) -> void:
	if record:
		_wave_spots[name] = (_wave_spots.get(name, []) as Array) + spots
	var list: Array = waves.get(name, [])
	for s: Array in spots:
		var a: Variant = level.call("spawn_actor", "bratva", s[0], s[1], s[2], "")
		if a is Node:
			list.append(a)
	waves[name] = list
	Game.log_event("wave", {"name": name, "count": list.size()})
	# they come announced (hatch, door, kick): they know roughly where the boss is
	get_tree().create_timer(0.3).timeout.connect(func() -> void: _alert(list))


func _alert(list: Array) -> void:
	var pl: Node3D = Loader.player_of(level)
	if pl == null:
		return
	var env: Script = load("res://scripts/ai/ai_env.gd") if ResourceLoader.exists("res://scripts/ai/ai_env.gd") else null
	var now: float = float(env.call("now")) if env else 0.0
	for a: Variant in list:
		if a is Node and is_instance_valid(a):
			var per: Variant = (a as Node).get("perception")
			if per is Object and (per as Object).has_method("remember"):
				(per as Object).call("remember", pl, pl.global_position, now, true)


## No dead time and no soft-lock (playtest: "too slow, vague"): the last man of a group, 8 s without a loss, stops holding
## his spot and comes for the player, with the objective waypoint on him; 20 s: all left hunt; 32 s: removed.
var _quiet: float = 0.0
var _last_alive: int = -1

func _straggler_tick(delta: float, alive_now: int) -> void:
	if alive_now == 0 or _jumping:
		_quiet = 0.0
		_last_alive = alive_now
		return
	var before: float = _quiet
	_quiet = 0.0 if alive_now != _last_alive else _quiet + delta
	_last_alive = alive_now
	var alive: Array = all_alive_bratva()
	if alive_now == 1 and before < 8.0 and _quiet >= 8.0:
		var a: Node = alive[0]
		if "role" in a:
			a.set("role", "assault")
		_alert([a])
		var br: Variant = a.get("brain")
		var env: Script = load("res://scripts/ai/ai_env.gd") if ResourceLoader.exists("res://scripts/ai/ai_env.gd") else null
		if br is Object and (br as Object).has_method("_start_search") and env:
			(br as Object).set("target", pl_node())
			(br as Object).set("tpos", pl_node().global_position)
			(br as Object).call("_start_search", float(env.call("now")))   # he comes to the boss, engages on sight
		if a is Node3D:
			Game.set_objective_pos(a)
		_say("Nicky", "One left, boss! He's comin' to you.", 2.2)
		Game.log_event("wave_last_man", {"name": step})
	if before < 20.0 and _quiet >= 20.0:
		_alert(alive)
	if before < 32.0 and _quiet >= 32.0:
		for a: Variant in alive:
			if is_instance_valid(a):
				(a as Node).queue_free()
		_say("Nicky", "The last one ran off, boss!", 2.0)
		Game.log_event("wave_straggler_gone", {"name": step})


func pl_node() -> Node3D:
	return Loader.player_of(level)


func alive_in(name: String) -> Array:
	var out: Array = []
	for a: Variant in waves.get(name, []):
		if is_instance_valid(a) and a is Node and Loader._alive(a):
			out.append(a)
	return out


func all_alive_bratva() -> Array:
	var out: Array = []
	for n: String in waves:
		out.append_array(alive_in(n))
	return out


# ---------------------------------------------------------------- the window jump (S4 slow-mo set piece)

func _window_jump() -> void:
	if _jumping or steps_done.has("C4_apartment"):
		return
	var pl: Node3D = Loader.player_of(level)
	if pl == null:
		return
	_step("C3_jump")
	_jumping = true
	_jump_t = 0.0
	_jump_from = pl.global_position
	_jump_to = P(WIN_X, F + 0.02, -68.4)
	# apex chosen so the camera passes the window plane ~0.6 m above the floor line of the opening centre
	var s_plane: float = clampf((_jump_from.z - (O.z + WIN_Z)) / maxf(_jump_from.z - _jump_to.z, 0.1), 0.2, 0.95)
	var eye: float = 1.63
	var base: float = lerpf(_jump_from.y + eye, _jump_to.y + eye, s_plane)
	_jump_h = clampf((O.y + F + 1.45 - base) / (4.0 * s_plane * (1.0 - s_plane)), 0.15, 1.2)
	if pl is CollisionObject3D:
		_jump_mask = (pl as CollisionObject3D).collision_mask
		(pl as CollisionObject3D).collision_mask = 0
	if is_instance_valid(_edge_block):
		_edge_block.queue_free()
	Game.slow_mo(0.3, 2.0, 0.4)
	Game.play_sfx("sfx_step_concrete", pl.global_position, 0.0)


func _jump_tick(pl: Node3D, delta: float) -> void:
	_jump_t += delta
	var s: float = clampf(_jump_t / JUMP_DUR, 0.0, 1.0)
	var pos: Vector3 = _jump_from.lerp(_jump_to, s) + Vector3(0, 4.0 * _jump_h * s * (1.0 - s), 0)
	pl.global_position = pos
	if pl is CharacterBody3D:
		(pl as CharacterBody3D).velocity = (_jump_to - _jump_from) / JUMP_DUR
	if not _glass_broken and pos.z < O.z + WIN_Z + 1.4:
		_break_window()
	if s >= 1.0:
		_jumping = false
		if pl is CharacterBody3D:
			(pl as CharacterBody3D).velocity = Vector3.ZERO
			(pl as CollisionObject3D).collision_mask = _jump_mask
		Game.play_sfx("sfx_land", pl.global_position, 2.0)
		Game.play_sfx("sfx_impact_wood_heavy", pl.global_position, 0.0)
		if pl.get("land_dip_v") != null:
			pl.set("land_dip_v", float(pl.get("land_dip_v")) + 1.4)
		_arrive_apartment()


func _break_window() -> void:
	_glass_broken = true
	for g: Node3D in _window_glass:
		if is_instance_valid(g):
			g.queue_free()
	var c: Vector3 = P(WIN_X, F + 1.45, WIN_Z)
	Game.play_sfx("sfx_glass_break", c, 4.0)
	Game.play_sfx("sfx_glass_break_2", c, 2.0)
	_shake(c, 0.55, 6.0)
	_shards(c)
	Game.log_event("window_break", {})


func _shards(pos: Vector3) -> void:
	var p := GPUParticles3D.new()
	p.position = pos
	p.one_shot = true
	p.amount = 60
	p.lifetime = 2.2
	p.explosiveness = 0.95
	p.visibility_aabb = AABB(Vector3(-5, -5, -8), Vector3(10, 8, 10))
	var pm := ParticleProcessMaterial.new()
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	pm.emission_box_extents = Vector3(0.9, 1.1, 0.05)
	pm.direction = Vector3(0, 0.1, -1)
	pm.spread = 40.0
	pm.initial_velocity_min = 2.0
	pm.initial_velocity_max = 5.5
	pm.gravity = Vector3(0, -9.8, 0)
	pm.angular_velocity_min = -500.0
	pm.angular_velocity_max = 500.0
	pm.scale_min = 0.5
	pm.scale_max = 1.6
	p.process_material = pm
	var bm := BoxMesh.new()
	bm.size = Vector3(0.07, 0.07, 0.004)
	bm.material = k.glass()
	p.draw_pass_1 = bm
	(level.get("fx_root") as Node3D).add_child(p)
	p.global_position = pos
	p.emitting = true


func _arrive_apartment() -> void:
	_step("C4_apartment")
	Loader.checkpoint(level, "C5", Transform3D(Basis(Vector3.UP, PI), P(WIN_X, F + 0.05, -68.6)))
	Loader.objective(self, "Don't shoot the civilians. Out the front door", P(4.7, F + 1.0, -76.0))
	_say_later(0.8, "Signora", "Madonna... go, go, the back stairs!", 2.4, "vo_signora", P(4.3, F + 1.0, -71.3))
	get_tree().create_timer(1.0).timeout.connect(func() -> void:
		if nicky and is_instance_valid(nicky) and Loader._alive(nicky):
			nicky.global_position = P(WIN_X + 0.8, F + 0.05, -67.4)
			if nicky is CharacterBody3D:
				(nicky as CharacterBody3D).velocity = Vector3.ZERO
			Game.play_sfx("sfx_land", nicky.global_position, 0.0))


func _kick_door() -> void:
	if _apt_door:
		_apt_door.call("kick")
	_shake(P(4.7, F + 1.0, -76.0), 0.3, 5.0)
	_step("C5_stairwell")
	Loader.objective(self, "Down the stairwell to the street", P(5.2, S + 1.0, -78.0))
	_say("Nicky", "Stairs, boss. All the way down - the street door.", 2.6)


func _street_door() -> void:
	_step("C6_street")
	Game.play_sfx("sfx_door_open", P(6.0, S + 1.0, -78.0), 0.0)
	Loader.set_flag(self, "route", "C")
	Loader.set_flag(self, "civilians_ok", civilians_ok)
	Loader.set_flag(self, "saw_leader", saw_leader)
	level.call("load_section", "safehouse")


# ---------------------------------------------------------------- bot + talk helpers

## Section bot: trigger an interactable by id (what a player does with [F]). Returns false when not available.
func bot_interact(id: String) -> bool:
	var it: Area3D = interacts.get(id)
	if it == null or not bool(it.get("enabled")):
		return false
	it.call("activate", Loader.player_of(level))
	return true


func bot_busy() -> bool:
	return _jumping or bool(level.get_meta("section_loading", false))


func _shake(pos: Vector3, strength: float, radius: float) -> void:
	var pl: Node3D = Loader.player_of(level)
	if pl and pl.has_method("shake_at"):
		pl.call("shake_at", pos, strength, radius)


func _say(speaker: String, text: String, dur: float, voice: String = "", pos: Variant = null) -> void:
	var at: Variant = pos
	if at == null and speaker == "Nicky" and nicky and is_instance_valid(nicky):
		at = nicky.global_position + Vector3(0, 1.6, 0)
	Kit.say(self, speaker, text, dur, voice, at)


func _say_later(delay: float, speaker: String, text: String, dur: float, voice: String = "", pos: Variant = null) -> void:
	get_tree().create_timer(delay).timeout.connect(func() -> void: _say(speaker, text, dur, voice, pos))


func _routes() -> void:
	var r: Array = [
		[Vector3(1.5, 0, -4.0), {}],
		[Vector3(0.6, 0, -9.0), {"hold": "g1", "timeout": 80.0, "crouch": true, "min_kill": 1.0}],
		[Vector3(-1.0, 0, -15.6), {}],
		[Vector3(-1.0, 1.2, -21.6), {}],
		[Vector3(0.2, 1.2, -30.2), {"hold": "g2", "timeout": 80.0, "crouch": true, "min_kill": 1.0}],
		[Vector3(1.0, 1.2, -38.4), {}],
		[Vector3(1.0, 0, -44.2), {}],
		[Vector3(-1.0, 0, -55.6), {}],
		[Vector3(-1.0, 0, -58.8), {"interact": "window", "timeout": 12.0}],
		[Vector3(-1.0, F, -69.2), {}],
		[Vector3(-1.1, F, -74.0), {}],
		[Vector3(4.7, F, -75.2), {"interact": "apt_door", "timeout": 6.0}],
		[Vector3(4.7, F, -77.0), {}],
		[Vector3(5.25, F - 1.6, -80.2), {}],
		[Vector3(4.7, F - 3.2, -77.0), {}],
		[Vector3(5.25, F - 4.8, -80.2), {}],
		[Vector3(4.7, F - 6.4, -77.0), {}],
		[Vector3(5.25, F - 8.0, -80.2), {}],
		[Vector3(4.2, S, -77.2), {"hold": "g3", "timeout": 60.0, "crouch": false, "min_kill": 1.0}],
		[Vector3(4.7, S, -78.6), {}],
		[Vector3(5.2, S, -78.0), {"interact": "street_door", "timeout": 15.0}],
	]
	bot_route.clear()
	bot_actions.clear()
	for i: int in r.size():
		bot_route.append(O + (r[i][0] as Vector3))
		if not (r[i][1] as Dictionary).is_empty():
			bot_actions[i] = r[i][1]
	tour_points = [
		{"name": "roofs_01_arrival", "pos": P(2.2, 1.7, -1.4), "look": P(-1.0, 1.4, -24.0)},
		{"name": "roofs_02_water_tower", "pos": P(-0.6, 2.9, -22.4), "look": P(-3.2, 5.0, -34.0)},
		{"name": "roofs_03_last_roof", "pos": P(1.2, 1.7, -43.6), "look": P(-1.0, 1.0, -60.0)},
		{"name": "roofs_04_volkov_street", "pos": P(3.6, 1.75, -50.6), "look": P(12.0, S + 1.0, -51.0)},
		{"name": "roofs_05_the_window", "pos": P(-1.0, 1.7, -58.6), "look": P(WIN_X, F + 1.2, WIN_Z)},
		{"name": "roofs_06_apartment", "pos": P(-0.4, F + 1.65, -68.0), "look": P(-5.0, F + 1.0, -69.8)},
		{"name": "roofs_07_kitchen_couple", "pos": P(1.0, F + 1.6, -68.6), "look": P(4.4, F + 0.6, -71.2)},
		{"name": "roofs_08_stairwell", "pos": P(4.7, F + 1.7, -76.8), "look": P(4.6, F - 3.0, -80.2)},
		{"name": "roofs_09_city", "pos": P(-5.0, 2.4, -38.0), "look": P(18.0, 4.0, -70.0)},
	]
