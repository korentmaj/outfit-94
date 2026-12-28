extends RefCounted
## Route C entry in the restaurant world: the fire escape on the alley's east wall (map.gd, x 8.45, z -10).
## Hold [F] at its foot: the drop ladder slides down, the player climbs (scripted, 1.6 s), then
## Level.load_section("roofs"). The trigger is an Interactable with meta route_exit = "C" (ARCHITECTURE S5);
## mission1/hub_director can disable it (`enabled = false`) until the hub stage and listen to `activated`.

const InteractableScript := preload("res://scripts/level/interactable.gd")
const Loader := preload("res://scripts/level/sections/loader.gd")
const LADDER_X := 8.85
const LADDER_Z := -8.8


static func add(level: Node3D) -> Area3D:
	var root: Node3D = level.get("triggers_root")
	if root == null:
		return null
	var it: Area3D = InteractableScript.new().call("setup", "route_c", "Pull down the ladder - over the rooftops",
		Vector3(8.0, 1.0, LADDER_Z), Vector3(1.8, 2.0, 1.8), 0.6)
	it.set_meta("route_exit", "C")
	root.add_child(it)
	# the drop section of the ladder, hanging folded up until pulled
	var drop := Node3D.new()
	drop.name = "FireEscapeDrop"
	drop.position = Vector3(LADDER_X - 0.05, 2.4, LADDER_Z)
	var b: RefCounted = level.get("b")
	var iron: Material = b.call("mat", "iron_black")
	for z: float in [-0.2, 0.2]:
		var rail := MeshInstance3D.new()
		rail.mesh = BoxMesh.new()
		(rail.mesh as BoxMesh).size = Vector3(0.05, 2.3, 0.05)
		rail.material_override = iron
		rail.position = Vector3(0, -1.15, z)
		drop.add_child(rail)
	for i: int in 7:
		var rung := MeshInstance3D.new()
		rung.mesh = BoxMesh.new()
		(rung.mesh as BoxMesh).size = Vector3(0.03, 0.03, 0.42)
		rung.material_override = iron
		rung.position = Vector3(0, -0.2 - 0.3 * float(i), 0)
		drop.add_child(rung)
	root.add_child(drop)
	it.connect("activated", func(by: Node) -> void: _climb(level, it, drop, by))
	# read the roofs' assets in the background from the start of the cold open (the cold build is ~15 s; the first
	# texture uploads cost 100-300 ms of main thread, so not in a fight); the safe house
	# right after, so its texture uploads land in the cold open too and not in the roofs firefight (perf)
	if level.is_inside_tree():
		level.get_tree().create_timer(1.0).timeout.connect(func() -> void:
			if is_instance_valid(level):
				await Loader.prefetch(level, "roofs")
			if is_instance_valid(level):
				Loader.prefetch(level, "safehouse"))
	return it


static func _climb(level: Node3D, it: Area3D, drop: Node3D, by: Node) -> void:
	var g: Node = level.get_node_or_null("/root/Game")
	if g:
		g.call("log_event", "route_commit", {"route": "C"})
		g.call("play_sfx", "sfx_impact_metal_heavy", drop.global_position, 2.0)
	var tw: Tween = drop.create_tween()
	tw.tween_property(drop, "position:y", 2.3, 0.35).set_trans(Tween.TRANS_BOUNCE).set_ease(Tween.EASE_OUT)
	var p: Node3D = by as Node3D
	if p == null:
		p = level.get_tree().get_first_node_in_group("player") as Node3D
	if p:
		p.set_physics_process(false)
		var t2: Tween = p.create_tween()
		t2.tween_interval(0.35)
		t2.tween_property(p, "global_position", Vector3(LADDER_X - 0.55, p.global_position.y, LADDER_Z), 0.3)
		t2.tween_property(p, "global_position", Vector3(LADDER_X - 0.55, 2.6, LADDER_Z), 1.6).set_trans(Tween.TRANS_SINE)
		await t2.finished
		if is_instance_valid(p):
			p.set_physics_process(true)
	if is_instance_valid(it) and level.has_method("load_section"):
		level.call("load_section", "roofs")
