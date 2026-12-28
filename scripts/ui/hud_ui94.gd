extends "res://scripts/ui/hud.gd"
## Swarm integration: the ui-art pack (res://ui94) as the game's skin on top of hud.gd.
## hud.gd keeps its logic (dynamic spread crosshair, toasts, intro card, pause/end state, restart, tests).
## Its own widgets are hidden; hud94 draws health, ammo, objective, subtitles, minimap, hit markers, damage arcs.
## Pause and end use the ui94 pause_menu / end_screen on CanvasLayer 20. `--ui=classic` boots plain hud.gd (main.gd).

const Hud94Script := preload("res://ui94/scripts/hud94.gd")
const S94 := preload("res://ui94/scripts/ui94_style.gd")
const PauseScene := preload("res://ui94/scenes/pause_menu.tscn")
const EndScene := preload("res://ui94/scenes/end_screen.tscn")
const SettingsMenu := preload("res://scripts/settings/settings_menu.gd")
const CROSS_COLORS := {"ink": Color(0.93, 0.9, 0.82, 0.85), "green": Color(0.3, 1.0, 0.35, 0.95),
	"yellow": Color(1.0, 0.92, 0.2, 0.95), "cyan": Color(0.2, 0.95, 1.0, 0.95), "magenta": Color(1.0, 0.3, 0.95, 0.95)}

var hud94: CanvasLayer
var pause94: Control
var end94: Control
var ui_layer: CanvasLayer
var settings_menu: Control
## Friend vs foe under the crosshair (playtest): "enemy" -> red crosshair, "ally" -> green + name tag, "" -> normal.
var aim_kind: String = ""
var aim_name: String = ""
var _aim_q: PhysicsRayQueryParameters3D
const AIM_MASK := 1 | 4 | 64       # world, actors, glass/bullet blockers
const AIM_RANGE := 70.0


func _ready() -> void:
	super._ready()
	# keep only the overlay (crosshair), toasts and the intro card from hud.gd
	var keep: Array[Node] = []
	for n: Node in [overlay, toast_box, intro_label, intro_sub]:
		var a: Node = n
		while a != null and a != root:
			keep.append(a)
			a = a.get_parent()
	for c: Node in root.get_children():
		if c is CanvasItem and not keep.has(c) and c != pause_panel and c != end_panel:
			(c as CanvasItem).visible = false
	if map_vp:
		map_vp.render_target_update_mode = SubViewport.UPDATE_DISABLED
	hud94 = Hud94Script.new()
	hud94.set("draw_crosshair", false)
	hud94.name = "HUD94"
	add_child(hud94)
	var ui := CanvasLayer.new()
	ui.layer = 20
	ui.process_mode = Node.PROCESS_MODE_ALWAYS
	add_child(ui)
	pause94 = PauseScene.instantiate()
	pause94.visible = false
	ui.add_child(pause94)
	pause94.connect("resume_pressed", func() -> void: set_paused(false))
	pause94.connect("restart_pressed", _restart)
	pause94.connect("quit_pressed", func() -> void: get_tree().quit())
	pause94.connect("options_pressed", open_settings)
	ui_layer = ui
	end94 = EndScene.instantiate()
	end94.visible = false
	ui.add_child(end94)
	end94.connect("restart_pressed", _restart)
	end94.connect("quit_pressed", func() -> void: get_tree().quit())
	Game.settings_changed.connect(_apply_settings)
	_apply_settings()


## OPTIONS from the pause menu: the settings screen on its own layer 95, above the PostFx film pass (90) so the
## text stays clean while the frozen game behind it still shows the filters live. The HUD hides meanwhile.
func open_settings() -> void:
	if settings_menu != null and is_instance_valid(settings_menu):
		return
	var layer := CanvasLayer.new()
	layer.layer = 95
	layer.process_mode = Node.PROCESS_MODE_ALWAYS
	add_child(layer)
	settings_menu = SettingsMenu.new()
	layer.add_child(settings_menu)
	pause94.visible = false
	hud94.visible = false
	settings_menu.connect("closed", func() -> void:
		settings_menu = null
		layer.queue_free()
		hud94.visible = true
		if get_tree().paused:
			pause94.visible = true
			pause94.call("refocus"))


## Live HUD options: minimap, HUD scale (root sized to viewport / scale so anchors still fill the screen).
func _apply_settings() -> void:
	var s: Dictionary = Game.settings
	if hud94 == null:
		return
	var mm: Control = hud94.get("minimap")
	if mm != null:
		mm.visible = bool(s.get("minimap", true))
	var r: Control = hud94.get("root")
	if r != null:
		var k: float = clampf(float(s.get("hud_scale", 1.0)), 0.6, 1.5)
		var vs: Vector2 = get_viewport().get_visible_rect().size
		r.set_anchors_preset(Control.PRESET_TOP_LEFT)
		r.position = Vector2.ZERO
		r.scale = Vector2(k, k)
		r.size = vs / k


func set_paused(p: bool) -> void:
	super.set_paused(p)
	pause_panel.visible = false
	if p and not _ended:
		pause94.call("open", objective_label.text)
	else:
		pause94.call("close")
		if settings_menu != null and is_instance_valid(settings_menu):
			settings_menu.call("close_now")
		Game.save_settings()   # the pause card's sensitivity slider writes Game.settings directly


func _on_level_finished(success: bool) -> void:
	super._on_level_finished(success)
	end_panel.visible = false   # ui94 end_screen shows itself on Game.level_finished


## Crosshair per settings (crosshair: dynamic | static | dot | circle | off, crosshair_color);
## hud94 draws the hit marker and the damage arcs.
## Who is under the crosshair: walks up from the hit collider to a node with faction / team / a team group.
func _update_aim(p: Node) -> void:
	aim_kind = ""
	aim_name = ""
	var cam: Camera3D = p.get("camera") as Camera3D
	if cam == null or not cam.is_inside_tree():
		return
	if _aim_q == null:
		_aim_q = PhysicsRayQueryParameters3D.new()
		_aim_q.collision_mask = AIM_MASK
		_aim_q.exclude = [(p as CollisionObject3D).get_rid()]
	var from: Vector3 = cam.global_position
	_aim_q.from = from
	_aim_q.to = from - cam.global_transform.basis.z * AIM_RANGE
	var hit: Dictionary = cam.get_world_3d().direct_space_state.intersect_ray(_aim_q)
	var n: Node = hit.get("collider", null)
	while n != null and n != get_tree().root:
		var f: String = faction_of(n)
		if f != "":
			var h: Variant = n.get("health")
			if h != null and float(h) <= 0.0:
				return
			aim_kind = "enemy" if f == "bratva" else ("ally" if f == "crew" else "")
			var dn: Variant = n.get("display_name")
			aim_name = str(dn) if dn != null else ""
			return
		n = n.get_parent()


static func faction_of(n: Node) -> String:
	var f: Variant = n.get("faction")
	if f is String and f != "":
		return f
	if n.is_in_group("bratva"):
		return "bratva"
	if n.is_in_group("crew"):
		return "crew"
	if n.is_in_group("civilian"):
		return "civilian"
	return ""


func _draw_overlay() -> void:
	var size: Vector2 = overlay.size
	var c: Vector2 = size * 0.5
	var p: Node = Game.player
	var style: String = str(Game.settings.get("crosshair", "dynamic"))
	if p == null or not is_instance_valid(p) or _ended:
		return
	_update_aim(p)
	if aim_kind == "ally" and aim_name != "":
		var f: Font = S94.font("hud_bold", 600, 2)
		var tw: float = f.get_string_size(aim_name.to_upper(), HORIZONTAL_ALIGNMENT_LEFT, -1, 20).x
		var tp: Vector2 = c + Vector2(-tw * 0.5, 54)
		overlay.draw_string(f, tp + Vector2(1, 1), aim_name.to_upper(), HORIZONTAL_ALIGNMENT_LEFT, -1, 20, Color(0, 0, 0, 0.7))
		overlay.draw_string(f, tp, aim_name.to_upper(), HORIZONTAL_ALIGNMENT_LEFT, -1, 20, S94.ALLY)
	if style == "off":
		return
	var w: Node = p.get("weapon")
	if w == null or bool(p.get("is_ads")) or bool(p.get("is_sprinting")) or bool(w.get("switching")):
		return
	var cam: Camera3D = p.get("camera")
	var col: Color = CROSS_COLORS.get(str(Game.settings.get("crosshair_color", "ink")), CROSS_COLORS["ink"])
	if aim_kind == "enemy":
		col = Color(1.0, 0.16, 0.14, 0.95)
	elif aim_kind == "ally":
		col = Color(S94.ALLY, 0.95)
	var sh := Color(0, 0, 0, 0.5)
	if style == "dot":
		overlay.draw_circle(c + Vector2(1, 1), 3.0, sh)
		overlay.draw_circle(c, 2.5, col)
		return
	if style == "circle":
		overlay.draw_arc(c, 14.0, 0.0, TAU, 40, sh, 3.0)
		overlay.draw_arc(c, 14.0, 0.0, TAU, 40, col, 1.6)
		overlay.draw_circle(c, 1.6, col)
		return
	var spread: float = float(w.call("current_spread_deg")) if style == "dynamic" else 0.0
	var gap: float = clampf(tan(deg_to_rad(spread)) / tan(deg_to_rad(cam.fov * 0.5)) * size.y * 0.5, 4.0, 120.0)
	for dvec: Vector2 in [Vector2.RIGHT, Vector2.LEFT, Vector2.DOWN, Vector2.UP]:
		overlay.draw_line(c + dvec * gap + Vector2(1, 1), c + dvec * (gap + 9.0) + Vector2(1, 1), sh, 2.0)
		overlay.draw_line(c + dvec * gap, c + dvec * (gap + 9.0), col, 2.0)
	overlay.draw_rect(Rect2(c - Vector2(1, 1), Vector2(2, 2)), col)


## ui94's subtitle bar shows the line (it connects Game.subtitle itself); hud.gd's label stays hidden.
func _on_subtitle(_speaker: String, _text: String, _duration: float) -> void:
	subtitle_label.visible = false
