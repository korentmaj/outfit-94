extends Node3D
## Boot: args -> Level.build() -> PostFx.apply() -> Player at level.player_spawn -> HUD -> intro -> test hooks.
## Level/PostFx/test scripts are loaded dynamically so core runs alone (falls back to the core test range).

const TestRangeScript := preload("res://scripts/core/test_range.gd")
const HudScript := preload("res://scripts/ui/hud.gd")
const HUD94_PATH := "res://scripts/ui/hud_ui94.gd"   # swarm ui-art skin; --ui=classic keeps plain hud.gd
const TITLE_PATH := "res://ui94/scenes/title_screen.tscn"
const BRIEFING_PATH := "res://ui94/scenes/briefing_card.tscn"
const LEVEL_PATH := "res://scripts/level/level.gd"
const POSTFX_PATH := "res://scripts/fx/post_fx.gd"
const SETTINGS_MENU_PATH := "res://scripts/settings/settings_menu.gd"

var level: Node3D = null
var player: Player = null
var hud: CanvasLayer = null


func _ready() -> void:
	if not Game.test_mode and str(Game.args.get("ui", "")) != "classic" and ResourceLoader.exists(TITLE_PATH):
		await _front_end()
	Game.reset_run()
	var map: String = str(Game.args.get("map", "level"))
	if str(Game.args.get("selftest", "")) in ["core", "weapon", "destruction", "vmshots"]:
		map = "range"
	var use_range: bool = map == "range" or not ResourceLoader.exists(LEVEL_PATH)
	if use_range:
		level = TestRangeScript.new()
		add_child(level)
		level.call("build")
	else:
		var level_script: Script = load(LEVEL_PATH)
		level = level_script.new()
		add_child(level)
		level.call("build")

	if ResourceLoader.exists(POSTFX_PATH) and (not use_range or Game.args.has("postfx")):
		var pfx: Script = load(POSTFX_PATH)
		pfx.call("apply", self)
	elif use_range:
		level.call("ensure_environment")

	ImpactFx.instance()
	if ResourceLoader.exists("res://scripts/core/swarm_audio.gd"):
		var sa: Node = (load("res://scripts/core/swarm_audio.gd") as Script).new()
		sa.name = "SwarmAudio"
		add_child(sa)
	player = Player.new()
	player.name = "Player"
	add_child(player)
	var spawn: Variant = level.get("player_spawn")
	player.place(spawn if spawn is Transform3D else Transform3D.IDENTITY)

	var use94: bool = str(Game.args.get("ui", "")) != "classic" and ResourceLoader.exists(HUD94_PATH)
	hud = (load(HUD94_PATH) as Script).new() if use94 else HudScript.new()
	hud.name = "HUD"
	add_child(hud)
	if not Game.test_mode:
		hud.call("show_intro", "CHICAGO, DECEMBER 1994", "Trattoria Sorrento. The sit-down with the Morellis.")

	_add_hook("playthrough", "res://scripts/test/playthrough_bot.gd")
	_add_hook("perf", "res://scripts/test/perf_probe.gd")              # 30 s camera flight, avg + 1 % low fps
	_add_hook("slice_tour", "res://scripts/test/slice_tour.gd")        # 1080p shot per area of the slice (+ --nostory)
	_add_hook("section", "res://scripts/test/section_bot.gd")          # v2 sections agent
	_add_hook("section_tour", "res://scripts/test/section_tour.gd")    # v2 sections agent: shots + perf per section
	if Game.args.has("shots"):
		_add_script_node("res://scripts/test/screenshot_tour.gd")
	if str(Game.args.get("selftest", "")) == "core":
		_add_script_node("res://scripts/core/selftest_core.gd")
	if str(Game.args.get("selftest", "")) == "destruction":
		_add_script_node("res://scripts/test/selftest_destruction.gd")
	if str(Game.args.get("selftest", "")) == "pen":
		_add_script_node("res://scripts/test/selftest_pen.gd")
	if str(Game.args.get("selftest", "")) == "weapon":
		_add_script_node("res://scripts/player/weapon_feel_test.gd")
	if str(Game.args.get("selftest", "")) == "vmshots":
		_add_script_node("res://scripts/player/vm_shots.gd")
	if str(Game.args.get("selftest", "")) == "viewmodel":
		_add_script_node("res://scripts/test/selftest_viewmodel.gd")
	if str(Game.args.get("selftest", "")) == "settings":
		_add_script_node("res://scripts/settings/settings_selftest.gd")
	if Game.args.has("settingsshots"):
		_add_script_node("res://scripts/settings/settings_shots.gd")
	if Game.args.has("coreshot"):
		_coreshot(str(Game.args["coreshot"]))


## Title screen -> newspaper briefing (ui-art pack), on a CanvasLayer before the level is built.
func _front_end() -> void:
	var ui := CanvasLayer.new()
	ui.layer = 30
	add_child(ui)
	var title: Control = (load(TITLE_PATH) as PackedScene).instantiate()
	ui.add_child(title)
	var menu_music: Node = null
	if ResourceLoader.exists("res://scripts/core/swarm_audio.gd"):   # voice-music pack: menu theme (loops from 26.667 s)
		menu_music = (load("res://scripts/core/swarm_audio.gd") as Script).call("music_player", ui, "mus_menu_theme")
	title.connect("quit_pressed", func() -> void: get_tree().quit())
	if ResourceLoader.exists(SETTINGS_MENU_PATH):
		title.connect("options_pressed", func() -> void:
			var items: Control = title.get("menu")
			items.visible = false
			var menu: Control = (load(SETTINGS_MENU_PATH) as Script).new()
			ui.add_child(menu)
			menu.connect("closed", func() -> void:
				if is_instance_valid(items):
					items.visible = true
					(items.get_child(1) as Control).grab_focus()))
	await title.start_pressed
	title.queue_free()
	var brief: Control = (load(BRIEFING_PATH) as PackedScene).instantiate()
	ui.add_child(brief)
	await brief.continue_pressed
	if menu_music:
		menu_music.queue_free()
	ui.queue_free()


## --coreshot=<file.png>: save one frame after ~2 s and quit (quick visual check of the boot).
func _coreshot(file: String) -> void:
	for i in 120:
		await get_tree().process_frame
	await RenderingServer.frame_post_draw
	var path: String = file if file.is_absolute_path() else ProjectSettings.globalize_path("res://screens/" + file)
	get_viewport().get_texture().get_image().save_png(path)
	print("coreshot ", path)
	get_tree().quit(0)


func _add_hook(test_value: String, path: String) -> void:
	if str(Game.args.get("test", "")) == test_value:
		_add_script_node(path)


func _add_script_node(path: String) -> void:
	if not ResourceLoader.exists(path):
		push_warning("main: missing test script " + path)
		return
	var s: Script = load(path)
	var n: Node = s.new()
	n.name = path.get_file().get_basename()
	add_child(n)
