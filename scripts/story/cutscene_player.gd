extends Node
## S1 cutscene player. Plays shot lists on its own Camera3D with letterbox, DOF and subtitles (Game.subtitle ->
## ui94 subtitle bar). Player input is locked while it runs. Skip = hold ESC 1 s. Test mode / --nocutscene = 8x.
##
## Shot: {from, to: Vector3 camera rail (to defaults to from), look_from, look_to: Vector3 (look_to defaults to
##   look_from), track: Node3D (look at it instead), fov (deg, default 50), fov_to, dur (s), focus (DOF distance,
##   default = distance to the look point, <= 0 = no DOF), ease ("inout" | "linear" | "out"),
##   lines: [{at, voice, speaker, text}], actions: [{at, fn: Callable}], caption: [title, sub], title: String}
## Lines: text defaults to the voice line's subtitle. Actions always run, also when the cutscene is skipped.

const LetterboxScript := preload("res://scripts/story/letterbox.gd")
const Voice := preload("res://scripts/story/voice.gd")
const FAST := 8.0

signal finished(id: String)

var speed: float = 1.0
var active: bool = false
var current_id: String = ""
var letterbox: LetterboxScript
var cam: Camera3D
var _voice: AudioStreamPlayer
var _skip_hold: float = 0.0
var _skipped: bool = false
var _hidden: Array[CanvasItem] = []


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	var g: Node = _game()
	var args: Dictionary = g.get("args") if g and g.get("args") is Dictionary else {}
	speed = FAST if (g and bool(g.get("test_mode"))) or args.has("nocutscene") else 1.0
	if args.has("cutscene_speed"):
		speed = maxf(0.1, float(args["cutscene_speed"]))
	letterbox = LetterboxScript.new()
	letterbox.name = "Letterbox"
	add_child(letterbox)
	cam = Camera3D.new()
	cam.name = "CutsceneCam"
	cam.near = 0.05
	cam.far = 600.0
	add_child(cam)
	_voice = AudioStreamPlayer.new()
	_voice.bus = &"Voice" if AudioServer.get_bus_index("Voice") >= 0 else &"Master"
	add_child(_voice)


func _game() -> Node:
	return get_node_or_null("/root/Game")


func _player() -> Node3D:
	var g: Node = _game()
	if g and g.get("player") is Node3D and is_instance_valid(g.get("player")):
		return g.get("player")
	return get_tree().get_first_node_in_group("player") as Node3D


func _log(kind: String, data: Dictionary) -> void:
	var g: Node = _game()
	if g and g.has_method("log_event"):
		g.call("log_event", kind, data)


## Seconds of cutscene time -> real seconds (8x in tests).
func t(sec: float) -> float:
	return sec / speed


# ---------------------------------------------------------------- input lock + HUD

func lock_player(on: bool) -> void:
	var p: Node3D = _player()
	if p:
		p.process_mode = Node.PROCESS_MODE_DISABLED if on else Node.PROCESS_MODE_INHERIT
		if on and p.get("bot_input") is Dictionary:
			p.set("bot_input", {"move": Vector2.ZERO, "look_at": null, "fire": false})
		var v: Variant = p.get("view")   # the first-person gun hangs on the player camera: hide it from the cutscene camera
		if v is Node3D and not bool(p.get("is_dead")):
			(v as Node3D).visible = not on
	_hud_visible(not on)


## Hide the HUD widgets except the subtitle bar while a cutscene / choice runs.
func _hud_visible(on: bool) -> void:
	if on:
		for c: CanvasItem in _hidden:
			if is_instance_valid(c):
				c.visible = true
		_hidden.clear()
		return
	var hud: Node = get_tree().root.find_child("HUD", true, false)
	if hud == null:
		return
	var roots: Array = []
	var r1: Variant = hud.get("root")
	if r1 is Control:
		roots.append(r1)
	var h94: Variant = hud.get("hud94")
	var subs: Variant = null
	if h94 is Node:
		subs = (h94 as Node).get("subtitles")
		var r2: Variant = (h94 as Node).get("root")
		if r2 is Control:
			for c: Node in (r2 as Control).get_children():
				if c is CanvasItem and c != subs and (c as CanvasItem).visible:
					_hidden.append(c)
					(c as CanvasItem).visible = false
	for r: Control in roots:
		for c: Node in r.get_children():
			if c is CanvasItem and c != subs and (c as CanvasItem).visible:
				_hidden.append(c)
				(c as CanvasItem).visible = false


# ---------------------------------------------------------------- skip

func _input(event: InputEvent) -> void:
	if active and event.is_action("pause"):
		get_viewport().set_input_as_handled()


func _process(delta: float) -> void:
	if not active:
		return
	var real: float = delta / maxf(Engine.time_scale, 0.01)
	if not bool(_game().get("test_mode")) and Input.is_action_pressed("pause"):
		_skip_hold += real
		if _skip_hold >= 1.0 and not _skipped:
			skip()
	else:
		_skip_hold = maxf(0.0, _skip_hold - real * 2.0)
	letterbox.call("set_skip_progress", _skip_hold)


## Skip the rest of the running sequence (all chapters until end()); actions still run, voice and subtitles stop.
func skip() -> void:
	if not active or _skipped:
		return
	_skipped = true
	_voice.stop()
	var g: Node = _game()
	if g and g.has_signal("subtitle"):
		g.emit_signal("subtitle", "", "", 0.01)
	_log("cutscene_skip", {"id": current_id})


func is_skipped() -> bool:
	return _skipped


# ---------------------------------------------------------------- playback

func begin(id: String) -> void:
	active = true
	_skipped = false
	_skip_hold = 0.0
	current_id = id
	lock_player(true)
	letterbox.call("show_bars", true, t(0.4) if speed > 1.0 else 0.4)
	cam.current = true
	var g: Node = _game()
	if g and g.has_signal("cutscene_started"):
		g.emit_signal("cutscene_started", id)
	_log("cutscene_start", {"id": id})


## Next cutscene id inside one continuous sequence (bars and input lock stay): ends `current_id`, starts `id`.
func chapter(id: String) -> void:
	var g: Node = _game()
	if g and g.has_signal("cutscene_ended"):
		g.emit_signal("cutscene_ended", current_id)
	_log("cutscene_end", {"id": current_id, "skipped": _skipped})
	current_id = id   # _skipped stays: a skip covers the whole sequence (begin .. end), not one chapter
	if g and g.has_signal("cutscene_started"):
		g.emit_signal("cutscene_started", id)
	_log("cutscene_start", {"id": id})


## Last cutscene of the mission: logs the end, keeps the bars and the black card up (the end screen follows).
func finish_no_blend() -> void:
	var g: Node = _game()
	if g and g.has_signal("cutscene_ended"):
		g.emit_signal("cutscene_ended", current_id)
	_log("cutscene_end", {"id": current_id, "skipped": _skipped})
	active = false
	finished.emit(current_id)


func end(blend: bool = true) -> void:
	var id: String = current_id
	var g: Node = _game()
	if g and g.has_signal("cutscene_ended"):
		g.emit_signal("cutscene_ended", id)
	_log("cutscene_end", {"id": id, "skipped": _skipped})
	_voice.stop()
	if blend:
		await blend_to_player(0.8)
	letterbox.call("show_bars", false, 0.4)
	active = false
	lock_player(false)
	finished.emit(id)


## Glide the cutscene camera into the player's eye camera, then hand over control.
func blend_to_player(dur: float = 0.8) -> void:
	var p: Node3D = _player()
	var pc: Camera3D = p.get("camera") as Camera3D if p else null
	if pc == null:
		cam.current = false
		return
	var a: Transform3D = cam.global_transform
	var fa: float = cam.fov
	var el: float = 0.0
	var real_dur: float = t(dur)
	while el < real_dur:
		await get_tree().process_frame
		el += get_process_delta_time()
		var k: float = smoothstep(0.0, 1.0, el / real_dur)
		cam.global_transform = a.interpolate_with(pc.global_transform, k)
		cam.fov = lerpf(fa, pc.fov, k)
	pc.current = true
	cam.current = false


## Plays shots; returns when done (or after the skip ran every remaining action).
func play_shots(shots: Array) -> void:
	for i: int in shots.size():
		var shot: Dictionary = shots[i]
		if _skipped:
			_run_actions(shot, -1.0, INF)
			continue
		await _play_shot(shot)


func play(id: String, shots: Array, blend: bool = true) -> void:
	begin(id)
	await play_shots(shots)
	await end(blend)


func _play_shot(shot: Dictionary) -> void:
	var dur: float = float(shot.get("dur", 3.0))
	var from: Vector3 = shot.get("from", cam.global_position)
	var to: Vector3 = shot.get("to", from)
	var lf: Vector3 = shot.get("look_from", from + Vector3(0, 0, -1))
	var lt: Vector3 = shot.get("look_to", lf)
	var fov0: float = float(shot.get("fov", 50.0))
	var fov1: float = float(shot.get("fov_to", fov0))
	var track: Node3D = shot.get("track", null)
	var ease_kind: String = str(shot.get("ease", "inout"))
	var focus: float = float(shot.get("focus", from.distance_to(lf)))
	_apply_dof(focus, focus <= 0.0)
	if shot.has("caption"):
		var cp: Array = shot["caption"]
		letterbox.call("show_caption", str(cp[0]), str(cp[1]) if cp.size() > 1 else "", float(cp[2]) if cp.size() > 2 else 4.0, speed)
	if shot.has("title"):
		letterbox.call("show_title", str(shot["title"]), float(shot.get("title_hold", 3.0)), speed)
	var lines: Array = (shot.get("lines", []) as Array).duplicate()
	var fired_lines: int = 0
	var el: float = 0.0
	var prev_el: float = -1.0
	while true:
		var k: float = clampf(el / maxf(dur, 0.001), 0.0, 1.0)
		var e: float = k
		match ease_kind:
			"inout":
				e = smoothstep(0.0, 1.0, k)
			"out":
				e = 1.0 - pow(1.0 - k, 2.0)
		var pos: Vector3 = from.lerp(to, e)
		var look: Vector3 = lf.lerp(lt, e)
		if track != null and is_instance_valid(track):
			look = track.global_position + Vector3(0, 1.5, 0)
		cam.global_position = pos
		if pos.distance_to(look) > 0.01:
			var up: Vector3 = Vector3.UP if absf((look - pos).normalized().y) < 0.98 else Vector3.FORWARD
			cam.look_at(look, up)
		cam.fov = lerpf(fov0, fov1, e)
		_run_actions(shot, prev_el, el)
		while fired_lines < lines.size() and float((lines[fired_lines] as Dictionary).get("at", 0.0)) <= el:
			say_line(lines[fired_lines])
			fired_lines += 1
		if el >= dur or _skipped:
			break
		await get_tree().process_frame
		prev_el = el
		el = minf(dur, el + get_process_delta_time() * speed)
	if _skipped:
		_run_actions(shot, el, INF)


func _run_actions(shot: Dictionary, after: float, upto: float) -> void:
	for a: Dictionary in shot.get("actions", []):
		var at: float = float(a.get("at", 0.0))
		if at > after and at <= upto:
			var fn: Variant = a.get("fn")
			if fn is Callable and (fn as Callable).is_valid():
				(fn as Callable).call()


## One line: subtitle (Game.subtitle) + voice (non-positional, only at normal speed) + log.
func say_line(l: Dictionary) -> void:
	var id: String = str(l.get("voice", ""))
	var txt: String = str(l.get("text", ""))
	if txt == "" and id != "":
		txt = Voice.text(id)
	var dur: float = float(l.get("dur", Voice.duration(id) + 0.4 if id != "" else 3.0))
	var speaker: String = str(l.get("speaker", ""))
	var g: Node = _game()
	if g and g.has_signal("subtitle"):
		g.emit_signal("subtitle", speaker, txt, dur / speed)
	if id != "" and speed <= 1.01:
		var s: AudioStream = Voice.stream(id)
		if s:
			_voice.stream = s
			_voice.play()
	_log("subtitle", {"speaker": speaker, "text": txt, "voice": id})


## DOF on the cutscene camera: sharp around `focus` m, soft before and behind.
func _apply_dof(focus: float, off: bool) -> void:
	var base: CameraAttributes = null
	var p: Node3D = _player()
	var pc: Camera3D = p.get("camera") as Camera3D if p else null
	if pc and pc.attributes:
		base = pc.attributes
	if base == null:
		var we: Node = get_tree().root.find_child("WorldEnvironment", true, false)
		if we is WorldEnvironment and (we as WorldEnvironment).camera_attributes:
			base = (we as WorldEnvironment).camera_attributes
	var at: CameraAttributesPractical = null
	if base is CameraAttributesPractical:
		at = (base as CameraAttributesPractical).duplicate()
	elif base != null:
		cam.attributes = base   # physical attributes: keep exposure, no DOF tweak
		return
	else:
		at = CameraAttributesPractical.new()
	at.dof_blur_far_enabled = not off
	at.dof_blur_near_enabled = not off and focus > 2.0
	focus = maxf(focus, 0.5)
	at.dof_blur_far_distance = focus * 1.35 + 0.8
	at.dof_blur_far_transition = maxf(2.0, focus * 1.2)
	at.dof_blur_near_distance = focus * 0.45
	at.dof_blur_near_transition = focus * 0.35
	at.dof_blur_amount = 0.08
	cam.attributes = at
