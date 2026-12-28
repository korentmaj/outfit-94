extends Node
## --settingsshots=<dir>: offscreen 1920x1080 screenshots of the options screen over the paused level
## (every tab, the key swap notice, the 15 s display prompt) and over the title screen. Then quits.

const Menu := preload("res://scripts/settings/settings_menu.gd")
const TITLE := "res://ui94/scenes/title_screen.tscn"

var _dir: String = ""


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_dir = str(Game.args.get("settingsshots", ""))
	if _dir == "" or _dir == "1":
		_dir = ProjectSettings.globalize_path("res://screens/settings")
	DirAccess.make_dir_recursive_absolute(_dir)
	_run.call_deferred()


func _frames(n: int) -> void:
	for i in n:
		await get_tree().process_frame


func _shot(name: String) -> void:
	await RenderingServer.frame_post_draw
	var p: String = _dir.path_join(name + ".png")
	get_viewport().get_texture().get_image().save_png(p)
	print("[settings-shots] ", p)


func _run() -> void:
	await _frames(200)
	var hud: Node = get_tree().current_scene.get_node_or_null("HUD")
	if hud == null or not hud.has_method("open_settings"):
		push_error("settings-shots: no ui94 HUD")
		get_tree().quit(1)
		return
	hud.call("set_paused", true)
	await _frames(12)
	await _shot("00_pause_menu")
	hud.call("open_settings")
	await _frames(4)
	var m: Control = hud.get("settings_menu")
	var names: Array[String] = ["01_graphics", "03_filters", "04_controls", "05_keys", "07_audio", "08_gameplay", "09_accessibility"]
	for i in Menu.TABS.size():
		m.call("select_tab", i)
		await _frames(8)
		await _shot(names[i])
		if i == 0:
			var list: VBoxContainer = m.get("_list")
			(list.get_child(list.get_child_count() - 1) as Control).grab_focus()
			await _frames(4)
			(list.get_child(10) as Control).grab_focus()   # QUALITY PRESET row, list scrolled
			await _frames(8)
			await _shot("02_graphics_quality")
		if i == 3:
			m.call("debug_bind", "reload", 0, "k:%d" % KEY_F)
			await _frames(8)
			await _shot("06_keys_swap_notice")
	m.call("select_tab", 0)
	m.call("_set_value", "display_mode", "borderless")
	m.call("_on_apply")
	m.call("_tick_modal", 3.2)
	await _frames(8)
	await _shot("10_display_keep_revert")
	m.call("_revert_display")
	m.call("close_now")
	hud.call("set_paused", false)
	# title screen + options over it (the real title runs before the level, so no film pass behind it)
	var pfx: Node = get_tree().current_scene.get_node_or_null("PostFxLayer")
	if pfx != null:
		(pfx as CanvasLayer).visible = false
	var layer := CanvasLayer.new()
	layer.layer = 30
	add_child(layer)
	var title: Control = (load(TITLE) as PackedScene).instantiate()
	layer.add_child(title)
	await _frames(30)
	((title.get("menu") as Control).get_child(1) as Control).grab_focus()
	await _frames(6)
	await _shot("11_title_options")
	(title.get("menu") as Control).visible = false
	var menu: Control = Menu.new()
	layer.add_child(menu)
	menu.call("select_tab", 5)
	await _frames(10)
	await _shot("12_title_settings_gameplay")
	get_tree().quit(0)
