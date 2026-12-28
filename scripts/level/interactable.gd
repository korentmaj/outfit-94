class_name Interactable
extends Area3D
## v2 S6 hold-interact: stand inside the box, hold F (action `use`, same key as `interact_hold`) for `hold_s`
## seconds -> `activated`. Shows "[F] HOLD - <prompt>" on the HUD (hud94.show_prompt, else HUD toast).
## Bots and scripts call activate() directly. Meta `prompt` / `hold_s` mirror the vars (ARCHITECTURE S6).

signal activated(by: Node)

var prompt: String = "Use"
var hold_s: float = 0.6
var enabled: bool = true
var once: bool = true
var id: String = ""
var _inside: Node3D = null
var _hold: float = 0.0
var _shown: String = ""

static var _hud: Object = null
static var _prompt_owner: Interactable = null


## Builds the trigger box. `center` is global, `size` the box size; call after adding to the tree or before.
func setup(p_id: String, p_prompt: String, center: Vector3, size: Vector3, p_hold_s: float = 0.6) -> Interactable:
	id = p_id
	name = "Interact_" + p_id
	prompt = p_prompt
	hold_s = p_hold_s
	set_meta("prompt", prompt)
	set_meta("hold_s", hold_s)
	position = center
	var cs := CollisionShape3D.new()
	var bs := BoxShape3D.new()
	bs.size = size
	cs.shape = bs
	add_child(cs)
	return self


func _ready() -> void:
	collision_layer = 32
	collision_mask = 2
	monitoring = true
	add_to_group("interactable")
	body_entered.connect(func(b: Node) -> void:
		if b.is_in_group("player"):
			_inside = b)
	body_exited.connect(func(b: Node) -> void:
		if b == _inside:
			_inside = null
			_hold = 0.0
			_hide())


func player_inside() -> bool:
	return _inside != null and is_instance_valid(_inside)


func _physics_process(delta: float) -> void:
	if not enabled or not player_inside():
		_hide()
		return
	var real_dt: float = delta / maxf(Engine.time_scale, 0.05)
	var g: Node = get_node_or_null("/root/Game")
	var test: bool = g != null and bool(g.get("test_mode"))
	if not test and (Input.is_action_pressed("use") or Input.is_action_pressed("interact_hold")):
		_hold += real_dt
	else:
		_hold = maxf(0.0, _hold - real_dt * 2.0)
	var bar: String = ""
	if _hold > 0.0 and hold_s > 0.05:
		var n: int = int(clampf(_hold / hold_s, 0.0, 1.0) * 6.0)
		bar = "  " + "|".repeat(n) + ".".repeat(6 - n)
	_show(("HOLD - " if hold_s > 0.25 else "") + prompt + bar)
	if _hold >= hold_s:
		activate(_inside)


func activate(by: Node = null) -> void:
	if not enabled:
		return
	if once:
		enabled = false
	_hold = 0.0
	_hide()
	var g: Node = get_node_or_null("/root/Game")
	if g and g.has_method("log_event"):
		g.call("log_event", "interact", {"id": id})
	activated.emit(by)


func _find_hud() -> Object:
	if _hud != null and is_instance_valid(_hud):
		return _hud
	var root: Node = get_tree().root
	var h94: Node = root.find_child("HUD94", true, false)
	if h94 and h94.has_method("show_prompt"):
		_hud = h94
		return _hud
	var h: Node = root.find_child("HUD", true, false)
	_hud = h
	return _hud


func _show(text: String) -> void:
	if text == _shown and _prompt_owner == self:
		return
	_shown = text
	_prompt_owner = self
	var h: Object = _find_hud()
	if h == null:
		return
	if h.has_method("show_prompt"):
		h.call("show_prompt", "F", text)
	elif h.has_method("toast"):
		h.call("toast", "[F] " + text)


func _hide() -> void:
	if _shown == "":
		return
	_shown = ""
	if _prompt_owner != self:
		return
	_prompt_owner = null
	var h: Object = _find_hud()
	if h and h.has_method("hide_prompt"):
		h.call("hide_prompt")


func _exit_tree() -> void:
	_hide()
