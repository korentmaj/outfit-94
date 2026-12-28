class_name Player
extends CharacterBody3D
## First-person player: Don Vito. Movement, Siege-style lean, crouch, health/regen, recoil-aware camera.
## In Game.test_mode everything is driven by `bot_input` (see ARCHITECTURE.md).

const WeaponControllerScript := preload("res://scripts/player/weapon_controller.gd")
const WeaponViewScript := preload("res://scripts/player/weapon_view.gd")

const STAND_H := 1.8
const CROUCH_H := 1.15
const STAND_EYE := 1.63
const CROUCH_EYE := 1.0
const RADIUS := 0.33
## Movement (playtest playtest 2: "slow / sloppy"): quicker walk and sprint, near-instant start/stop (reaches 90 % of
## target speed in ~0.13 s instead of 0.21 s), ADS walk 78 % instead of 62 %.
const WALK_SPEED := 4.9
const SPRINT_SPEED := 7.6
const CROUCH_SPEED := 2.7
const ADS_MULT := 0.78
const ACCEL := 17.0
const DECEL := 20.0
const AIR_ACCEL := 3.0
const LEAN_SPEED := 8.0
const STANCE_SPEED := 7.0
const JUMP_V := 4.3
const LEAN_DIST := 0.36
const LEAN_ROLL := deg_to_rad(12.0)
## CoD-style health (playtest: "dies far too fast"): 150 hp, full regen 4 s after the last hit (~4.5 s from empty), and
## one "last stand" per regen cycle: a hit that would kill from above 25 % leaves 1 hp instead.
const REGEN_DELAY := 4.0
const REGEN_RATE := 34.0
const PLAYER_MAX_HEALTH := 150.0
const LAST_STAND_FRAC := 0.25

var health: float = PLAYER_MAX_HEALTH
var max_health: float = PLAYER_MAX_HEALTH
var is_crouching: bool = false
var lean: float = 0.0
var is_ads: bool = false
var is_sprinting: bool = false
var is_dead: bool = false
var bot_input: Dictionary = {
	"move": Vector2.ZERO, "look_at": null, "fire": false, "ads": false, "crouch": false, "lean": 0.0,
	"reload": false, "switch": 0, "sprint": false, "jump": false,
}

var yaw: float = 0.0
var pitch: float = 0.0
var recoil_offset: Vector2 = Vector2.ZERO   # x pitch, y yaw (radians), recovers when not firing
var look_delta: Vector2 = Vector2.ZERO      # per-frame look change, consumed by the view model
var move_frac: float = 0.0                  # horizontal speed / walk speed (0..~1.6)
var bob_phase: float = 0.0
var land_dip: float = 0.0
var land_dip_v: float = 0.0
var recoil_recover: float = 9.0             # set per shot by the weapon (WeaponData.recoil_recover)
var _recoil_target: Vector2 = Vector2.ZERO  # kick impulses land here; recoil_offset eases to it (no 1-frame snap)

var head: Node3D
var lean_pivot: Node3D
var pitch_node: Node3D
var camera: Camera3D
var weapon: Node          # WeaponController
var view: Node3D          # WeaponView

var _shape: CollisionShape3D
var _capsule: CapsuleShape3D
var _lean_cast: ShapeCast3D
var _height: float = STAND_H
var _eye: float = STAND_EYE
var _head_col: CollisionShape3D   # follows lean so a peeking head is hittable (review H3)
var _toggles: Dictionary = {"aim": false, "crouch": false, "sprint": false}   # hold/toggle memory per settings
var _lean_toggled: int = 0            # lean_mode toggle: -1 left, +1 right, 0 none
var _last_damage_t: float = -100.0
var _last_stand_ready: bool = true
var _clock: float = 0.0
var _last_recoil_t: float = -10.0
var _step_acc: float = 0.0
var _was_on_floor: bool = true
var _fall_v: float = 0.0
var _fov_cur: float = 80.0
var _death_t: float = 0.0
var _gravity: float = 9.8
var _prev_yaw: float = 0.0
var _prev_pitch: float = 0.0
var _jump_prev: bool = false
var _sprint_fov: float = 0.0
var _dof: CameraAttributesPractical = null
## Camera shake (trauma model): shake(amount) adds 0..1, it decays ~1.8/s, the view rotates by trauma^2 * max angles
## with smooth noise. Scaled to the source: a hit by its damage, a close enemy shot / door kick / glass by distance
## (shake_at). Settings "camera_shake" (0..1, default 1) scales it. ADS halves it.
var trauma: float = 0.0
var _shake_t: float = 0.0
const SHAKE_MAX := Vector3(0.028, 0.022, 0.03)   # pitch, yaw, roll (rad) at trauma 1


func _ready() -> void:
	add_to_group("player")
	add_to_group("crew")
	add_to_group("damageable")
	Game.player = self
	_head_col = CollisionShape3D.new()
	var hs := SphereShape3D.new()
	hs.radius = 0.14
	_head_col.shape = hs
	add_child(_head_col)
	_gravity = float(ProjectSettings.get_setting("physics/3d/default_gravity", 9.8))
	collision_layer = 2
	collision_mask = 1 | 4 | 64   # world, actors, glass/bullet-only blockers (no walking through the phone booth)
	floor_max_angle = deg_to_rad(50.0)
	floor_snap_length = 0.35
	_capsule = CapsuleShape3D.new()
	_capsule.radius = RADIUS
	_capsule.height = STAND_H
	_shape = CollisionShape3D.new()
	_shape.shape = _capsule
	_shape.position.y = STAND_H * 0.5
	add_child(_shape)

	head = Node3D.new()
	head.name = "Head"
	head.position.y = STAND_EYE
	add_child(head)
	lean_pivot = Node3D.new()
	lean_pivot.name = "Lean"
	head.add_child(lean_pivot)
	pitch_node = Node3D.new()
	pitch_node.name = "Pitch"
	lean_pivot.add_child(pitch_node)
	camera = Camera3D.new()
	camera.name = "Camera"
	camera.near = 0.03
	camera.far = 600.0
	camera.current = true
	pitch_node.add_child(camera)

	_lean_cast = ShapeCast3D.new()
	var s := SphereShape3D.new()
	s.radius = 0.2
	_lean_cast.shape = s
	_lean_cast.collision_mask = 1
	_lean_cast.add_exception(self)
	_lean_cast.enabled = false
	head.add_child(_lean_cast)

	weapon = WeaponControllerScript.new()
	weapon.name = "Weapon"
	add_child(weapon)
	view = WeaponViewScript.new()
	view.name = "WeaponView"
	camera.add_child(view)
	weapon.call("setup", self, view)

	yaw = rotation.y
	rotation = Vector3.ZERO
	_prev_yaw = yaw
	_fov_cur = float(Game.settings.get("fov", 80.0))
	_apply_fov(_fov_cur)
	if not Game.test_mode:
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	Game.player_damaged.connect(func(amount: float, _from: Vector3) -> void: shake(clampf(amount / 70.0, 0.08, 0.55)))
	Game.shot_fired.connect(_on_any_shot)


## Add camera shake (0..1). See `trauma`.
func shake(amount: float) -> void:
	trauma = clampf(trauma + amount * clampf(float(Game.settings.get("camera_shake", 1.0)), 0.0, 1.0), 0.0, 1.0)


## Shake from a world event (door kick, glass, a gun going off next to you): full `strength` at 0 m, none at `radius`.
func shake_at(pos: Vector3, strength: float, radius: float = 12.0) -> void:
	var d: float = global_position.distance_to(pos)
	if d < radius:
		shake(strength * pow(1.0 - d / radius, 1.5))


func _on_any_shot(shooter: Node, pos: Vector3, loud: bool) -> void:
	if shooter == self or shooter == null or not is_instance_valid(shooter):
		return
	shake_at(pos, 0.1 if loud else 0.04, 9.0)


## Controller right stick (actions look_*, added by the settings store). Rad/s from settings pad_sens.
func _pad_look(delta: float) -> void:
	if not InputMap.has_action("look_left"):
		return
	var look: Vector2 = Input.get_vector("look_left", "look_right", "look_up", "look_down")
	if look == Vector2.ZERO:
		return
	look = look * look.length()   # response curve: fine aim near the centre
	var rate: float = float(Game.settings.get("pad_sens", 2.6))
	if is_ads:
		rate *= _fov_cur / float(Game.settings.get("fov", 80.0)) * float(Game.settings.get("ads_mult", 1.0))
	var inv: float = -1.0 if bool(Game.settings.get("invert_y", false)) else 1.0
	yaw -= look.x * rate * delta
	pitch = clampf(pitch - look.y * rate * 0.7 * inv * delta, deg_to_rad(-88.0), deg_to_rad(88.0))


## Hold / toggle for "aim" | "crouch" | "sprint" per Game.settings[<kind>_mode]. `just` = pressed this frame,
## `held` = key down. Toggle mode flips on each press; hold mode follows the key. (Settings selftest calls it.)
func mode_input(kind: String, just: bool, held: bool) -> bool:
	if str(Game.settings.get(kind + "_mode", "hold")) != "toggle":
		return held
	if just:
		_toggles[kind] = not bool(_toggles.get(kind, false))
	return bool(_toggles.get(kind, false))


## Lean per Game.settings.lean_mode (default "toggle"): Q/E starts a lean that stays; the same key again or the
## other key ends it; sprinting ends it. "hold": lean only while the key is down. Returns -1..1.
func lean_input(just_l: bool, just_r: bool, held_l: bool, held_r: bool, sprinting: bool) -> float:
	if str(Game.settings.get("lean_mode", "toggle")) != "toggle":
		_lean_toggled = 0
		return 0.0 if sprinting else float(held_r) - float(held_l)
	if just_l:
		_lean_toggled = 0 if _lean_toggled != 0 else -1
	elif just_r:
		_lean_toggled = 0 if _lean_toggled != 0 else 1
	if sprinting:
		_lean_toggled = 0
	return float(_lean_toggled)


## Mouse look in pixels (sensitivity, ADS sensitivity scaled by zoom, invert Y). Not scaled by Engine.time_scale,
## so aiming stays normal during slow-mo. The settings selftest calls it directly (no pointer lock in tests).
func mouse_look(rel: Vector2) -> void:
	var sens: float = float(Game.settings.get("mouse_sens", 0.0022))
	if is_ads:
		sens *= _fov_cur / float(Game.settings.get("fov", 80.0)) * float(Game.settings.get("ads_mult", 1.0))
	var inv: float = -1.0 if bool(Game.settings.get("invert_y", false)) else 1.0
	yaw -= rel.x * sens
	pitch = clampf(pitch - rel.y * sens * inv, deg_to_rad(-88.0), deg_to_rad(88.0))


## Spawn helper: place at a transform, keep yaw from it.
func place(xf: Transform3D) -> void:
	global_position = xf.origin
	var f: Vector3 = -xf.basis.z
	yaw = atan2(-f.x, -f.z)
	pitch = 0.0
	rotation = Vector3(0, yaw, 0)
	_prev_yaw = yaw


func _unhandled_input(event: InputEvent) -> void:
	if Game.test_mode or is_dead:
		return
	if event is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		mouse_look((event as InputEventMouseMotion).relative)
	elif event is InputEventMouseButton and event.pressed and Input.mouse_mode != Input.MOUSE_MODE_CAPTURED:
		if not get_tree().paused and not Game.finished:
			Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


func _physics_process(delta: float) -> void:
	_clock += delta
	if is_dead:
		_death_anim(delta)
		return
	# ---- gather input ----
	var mv := Vector2.ZERO
	var want_sprint: bool = false
	var want_crouch: bool = false
	var want_lean: float = 0.0
	var want_ads: bool = false
	var want_fire: bool = false
	var want_reload: bool = false
	var want_switch: int = 0
	var want_jump: bool = false
	if Game.test_mode:
		var m: Variant = bot_input.get("move", Vector2.ZERO)
		mv = m if m is Vector2 else Vector2.ZERO
		want_sprint = bool(bot_input.get("sprint", false))
		want_crouch = bool(bot_input.get("crouch", false))
		want_lean = clampf(float(bot_input.get("lean", 0.0)), -1.0, 1.0)
		want_ads = bool(bot_input.get("ads", false))
		want_fire = bool(bot_input.get("fire", false))
		want_reload = bool(bot_input.get("reload", false))
		want_switch = int(bot_input.get("switch", 0))
		want_jump = bool(bot_input.get("jump", false))
		var la: Variant = bot_input.get("look_at", null)
		if la is Vector3:
			_look_at_point(la)
	elif Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		mv = Input.get_vector("move_left", "move_right", "move_forward", "move_back")
		_pad_look(delta)
		# hold / toggle per settings (aim_mode, crouch_mode, sprint_mode, lean_mode); C is always a crouch toggle
		want_sprint = mode_input("sprint", Input.is_action_just_pressed("sprint"), Input.is_action_pressed("sprint"))
		if mv.y > -0.2:
			_toggles["sprint"] = false
			if str(Game.settings.get("sprint_mode", "hold")) == "toggle":
				want_sprint = false
		if Input.is_action_just_pressed("crouch_toggle"):
			_toggles["crouch"] = not bool(_toggles["crouch"])
		want_crouch = mode_input("crouch", Input.is_action_just_pressed("crouch"), Input.is_action_pressed("crouch")) \
				or bool(_toggles["crouch"])
		want_lean = lean_input(Input.is_action_just_pressed("lean_left"), Input.is_action_just_pressed("lean_right"),
				Input.is_action_pressed("lean_left"), Input.is_action_pressed("lean_right"), want_sprint and mv.y < -0.3)
		if want_sprint:
			_toggles["aim"] = false
		want_ads = mode_input("aim", Input.is_action_just_pressed("aim"), Input.is_action_pressed("aim"))
		want_fire = Input.is_action_pressed("fire")
		want_reload = Input.is_action_just_pressed("reload")
		want_jump = Input.is_action_just_pressed("jump")
		if Input.is_action_just_pressed("weapon_1"):
			want_switch = 1
		elif Input.is_action_just_pressed("weapon_2"):
			want_switch = 2
		elif Input.is_action_just_pressed("weapon_next") or Input.is_action_just_pressed("weapon_prev"):
			want_switch = 3
	if Game.test_mode:
		var jp: bool = want_jump
		want_jump = jp and not _jump_prev
		_jump_prev = jp

	# ---- stance ----
	if want_sprint and want_crouch:
		want_crouch = false
	if is_crouching and not want_crouch and not _can_stand():
		want_crouch = true
	if is_crouching != want_crouch:
		is_crouching = want_crouch
		Game.play_sfx("sfx_land", global_position, -15.0)   # stance foley: a soft cloth/shoe scuff (no cloth pack yet)
		if not want_crouch:
			_toggles["crouch"] = false
	var target_h: float = CROUCH_H if is_crouching else STAND_H
	var target_eye: float = CROUCH_EYE if is_crouching else STAND_EYE
	_height = move_toward(_height, target_h, delta * STANCE_SPEED)
	_eye = lerpf(_eye, target_eye, 1.0 - exp(-18.0 * delta))
	_capsule.height = _height
	_shape.position.y = _height * 0.5

	var forward_pressed: bool = mv.y < -0.3
	# sprinting during a reload is allowed: it cancels the reload (weapon_controller) unless the mag is seated
	is_sprinting = want_sprint and forward_pressed and not want_ads and not is_crouching and is_on_floor() \
			and not want_fire
	is_ads = want_ads and not is_sprinting and not bool(weapon.get("switching")) and not bool(weapon.get("holstered"))

	# ---- move ----
	var speed: float = WALK_SPEED
	if is_sprinting:
		speed = SPRINT_SPEED
	elif is_crouching:
		speed = CROUCH_SPEED
	if is_ads:
		speed *= ADS_MULT
	if absf(lean) > 0.3:
		speed *= 0.8
	rotation.y = yaw
	var wish: Vector3 = (transform.basis * Vector3(mv.x, 0.0, mv.y))
	wish.y = 0.0
	if wish.length_squared() > 1.0:
		wish = wish.normalized()
	var hv := Vector3(velocity.x, 0.0, velocity.z)
	var target_v: Vector3 = wish * speed
	var on_floor: bool = is_on_floor()
	var rate: float = (ACCEL if wish.length_squared() > 0.01 else DECEL) if on_floor else AIR_ACCEL
	hv = hv.lerp(target_v, 1.0 - exp(-rate * delta))
	velocity.x = hv.x
	velocity.z = hv.z
	if on_floor:
		if want_jump and not is_crouching:
			velocity.y = JUMP_V
	else:
		velocity.y -= _gravity * delta
	_fall_v = velocity.y
	move_and_slide()
	move_frac = Vector2(velocity.x, velocity.z).length() / WALK_SPEED

	# ---- landing / footsteps ----
	var now_floor: bool = is_on_floor()
	if now_floor and not _was_on_floor:
		var impact: float = -_fall_v
		if impact > 2.5:
			land_dip_v += clampf(impact * 0.22, 0.3, 1.6)   # downward kick, spring brings it back with a small overshoot
			Game.play_sfx("sfx_land", global_position, -4.0)
	_was_on_floor = now_floor
	if now_floor and move_frac > 0.15:
		_step_acc += move_frac * WALK_SPEED * delta
		var stride: float = 2.6 if is_sprinting else (1.5 if is_crouching else 2.1)
		bob_phase += delta * move_frac * WALK_SPEED / stride * PI
		if _step_acc >= stride:
			_step_acc = 0.0
			_footstep()
	land_dip_v += (-160.0 * land_dip - 15.0 * land_dip_v) * delta
	land_dip += land_dip_v * delta

	# ---- lean (blocked by walls) ----
	var lean_target: float = want_lean
	if is_sprinting:
		lean_target = 0.0
	if absf(lean_target) > 0.01:
		_lean_cast.target_position = Vector3(signf(lean_target) * (LEAN_DIST + 0.15), 0.0, 0.0)
		_lean_cast.force_shapecast_update()
		if _lean_cast.is_colliding():
			var frac: float = _lean_cast.get_closest_collision_safe_fraction()
			lean_target = signf(lean_target) * minf(absf(lean_target), frac * 0.95)
	lean = move_toward(lean, lean_target, delta * LEAN_SPEED)

	# ---- weapon ----
	weapon.call("tick", delta, want_fire, is_ads, want_reload, want_switch)

	# ---- health regen ----
	if _clock - _last_damage_t > REGEN_DELAY and health < max_health:
		health = minf(max_health, health + REGEN_RATE * delta)
	if health >= max_health * 0.6:
		_last_stand_ready = true

	# ---- recoil recovery ----
	# Kick lands on a target that the camera reaches in ~3 frames (smooth punch, not a snap). While the
	# trigger is held it barely recovers; after the last shot it springs back at the weapon's rate.
	var since: float = _clock - _last_recoil_t
	var rec_rate: float = 0.8 if since < 0.1 else recoil_recover
	_recoil_target = _recoil_target.lerp(Vector2.ZERO, 1.0 - exp(-rec_rate * delta))
	recoil_offset = recoil_offset.lerp(_recoil_target, 1.0 - exp(-38.0 * delta))


func _process(delta: float) -> void:
	if head == null:
		return
	# camera rig: eye height, lean shift + roll, pitch (+recoil), bob
	var ease_l: float = sin(lean * PI * 0.5)
	head.position.y = _eye - land_dip
	lean_pivot.position = Vector3(ease_l * LEAN_DIST, -absf(ease_l) * 0.06, 0.0)
	_head_col.position = Vector3(ease_l * LEAN_DIST, _eye - 0.05, 0.0)
	lean_pivot.rotation.z = -ease_l * LEAN_ROLL
	var sk := Vector3.ZERO
	if trauma > 0.0:
		_shake_t += delta
		trauma = maxf(0.0, trauma - delta * 1.8)
		var k: float = trauma * trauma * (0.5 if is_ads else 1.0)
		var t: float = _shake_t * 22.0
		sk = Vector3(sin(t * 1.13) * cos(t * 0.71 + 1.3), sin(t * 0.93 + 2.1) * cos(t * 1.37), sin(t * 1.29 + 0.4)) * SHAKE_MAX * k
	pitch_node.rotation = Vector3(clampf(pitch + recoil_offset.x + sk.x, deg_to_rad(-89.0), deg_to_rad(89.0)), recoil_offset.y + sk.y, sk.z)
	var bob_amt: float = clampf(move_frac, 0.0, 1.6) * (0.25 if is_ads else 1.0) * (1.0 if is_on_floor() else 0.0) \
			* clampf(float(Game.settings.get("head_bob", 1.0)), 0.0, 1.0)
	camera.position = Vector3(cos(bob_phase) * 0.012 * bob_amt, -absf(sin(bob_phase)) * 0.022 * bob_amt, 0.0)
	camera.rotation.z = cos(bob_phase) * 0.004 * bob_amt
	# fov
	var base_fov: float = float(Game.settings.get("fov", 80.0))
	# ADS zoom follows the view model's sight alignment (same curve, same ads_time) so the sights and
	# the zoom arrive together; sprint widens a little.
	var wd: WeaponData = weapon.call("data")
	var ads_a: float = float(view.call("ads_amount")) if view != null else (1.0 if is_ads else 0.0)
	_sprint_fov = lerpf(_sprint_fov, 6.0 if is_sprinting else 0.0, 1.0 - exp(-10.0 * delta))
	var ads_fov: float = wd.ads_fov if wd != null else base_fov
	_fov_cur = lerpf(base_fov + _sprint_fov, ads_fov, ads_a)
	_apply_fov(_fov_cur)
	_ads_dof(ads_a)
	# look delta for the view model sway
	look_delta = Vector2(wrapf(yaw - _prev_yaw, -PI, PI), pitch - _prev_pitch)
	_prev_yaw = yaw
	_prev_pitch = pitch
	if not is_dead:
		rotation.y = yaw


## ADS depth of field: the far background (past ~18 m) softens while aiming, like an eye focused on the sights.
## The viewmodel is not affected (it draws with its own depth range). Off on the "low" preset (no glow there).
func _ads_dof(ads_a: float) -> void:
	if _dof == null:
		_dof = CameraAttributesPractical.new()
		_dof.dof_blur_far_distance = 18.0
		_dof.dof_blur_far_transition = 12.0
		camera.attributes = _dof
	var on: bool = ads_a > 0.02 and bool(Game.settings.get("glow", true))
	_dof.dof_blur_far_enabled = on
	_dof.dof_blur_amount = 0.07 * ads_a


## Settings FOV is the classic 4:3 horizontal value; Godot wants vertical.
func _apply_fov(h43: float) -> void:
	camera.fov = rad_to_deg(2.0 * atan(tan(deg_to_rad(h43) * 0.5) * 0.75))


func _look_at_point(p: Vector3) -> void:
	var from: Vector3 = global_position + Vector3(0, _eye, 0)
	var d: Vector3 = p - from
	if d.length_squared() < 0.0001:
		return
	yaw = atan2(-d.x, -d.z)
	pitch = clampf(atan2(d.y, Vector2(d.x, d.z).length()), deg_to_rad(-88.0), deg_to_rad(88.0))


func _can_stand() -> bool:
	var up: float = STAND_H - _height + 0.05
	if up <= 0.0:
		return true
	return not test_move(global_transform, Vector3(0, up, 0))


func _footstep() -> void:
	var surf: String = "concrete"
	for i in get_slide_collision_count():
		var c: KinematicCollision3D = get_slide_collision(i)
		if c.get_normal().y > 0.6:
			surf = Ballistics.surface_of(c.get_collider(), c.get_collider_shape_index())
			break
	var vol: float = -14.0 if is_crouching else (-2.0 if is_sprinting else -7.0)
	var id: String = "sfx_step_" + surf
	if Assets.sound(id) == null:
		id = "sfx_step"
	Game.play_sfx(id, global_position, vol)


## Recoil kick in degrees. Part is permanent (you must pull down), part springs back.
func add_recoil(pitch_deg: float, yaw_deg: float) -> void:
	var p: float = deg_to_rad(pitch_deg)
	var y: float = deg_to_rad(yaw_deg)
	pitch = clampf(pitch + p * 0.4, deg_to_rad(-88.0), deg_to_rad(88.0))
	yaw -= y * 0.4
	_recoil_target.x += p * 0.6
	_recoil_target.y -= y * 0.6
	_last_recoil_t = _clock


func aim_basis() -> Basis:
	return camera.global_transform.basis


func get_eye_position() -> Vector3:
	if camera != null:
		return camera.global_position
	return global_position + Vector3(0, _eye, 0)


func get_head_height() -> float:
	return global_position.y + _eye - 0.14


func give_ammo(kind: String, amount: int) -> void:
	if kind == "health":
		health = minf(max_health, health + float(amount))
		return
	weapon.call("give", kind, amount)


func take_damage(info: DamageInfo) -> void:
	if is_dead:
		return
	var att: Node = info.attacker
	if att != null and att != self and is_instance_valid(att) and att.is_in_group("crew"):
		return   # no friendly fire from the bodyguards (review H4)
	var from_pos: Vector3 = info.point - info.dir * 8.0
	if info.attacker is Node3D and is_instance_valid(info.attacker):
		from_pos = (info.attacker as Node3D).global_position
	_last_damage_t = _clock
	if not Game.args.has("god"):
		var before: float = health
		health -= info.amount
		if health <= 0.0 and _last_stand_ready and before > max_health * LAST_STAND_FRAC:
			health = 1.0
			_last_stand_ready = false
			Game.log_event("last_stand", {"hit": info.amount})
	Game.stats["damage_taken"] = float(Game.stats.get("damage_taken", 0.0)) + info.amount
	Game.player_damaged.emit(info.amount, from_pos)
	Game.play_sfx("sfx_player_hit", get_eye_position(), -3.0)
	# flinch
	_recoil_target += Vector2(randf_range(0.005, 0.02), randf_range(-0.015, 0.015))
	if health <= 0.0:
		health = 0.0
		_die()


func _die() -> void:
	is_dead = true
	is_ads = false
	Game.log_event("player_died", {})
	view.visible = false
	if Game.has_checkpoint():
		Game.respawn_at_checkpoint()   # fade, back at the last checkpoint (Game.player_respawned)
		return
	if not Game.test_mode:
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	Game.level_finished.emit(false)


## Back to life at a checkpoint: transform, health (at least half), ammo/weapon from the checkpoint snapshot.
func respawn(xf: Transform3D, hp: float, weapon_state: Variant) -> void:
	place(xf)
	velocity = Vector3.ZERO
	is_dead = false
	_death_t = 0.0
	health = clampf(hp, max_health * 0.5, max_health) if hp > 0.0 else max_health
	_last_damage_t = -100.0
	_last_stand_ready = true
	_eye = STAND_EYE
	lean = 0.0
	_lean_toggled = 0
	is_crouching = false
	_recoil_target = Vector2.ZERO
	recoil_offset = Vector2.ZERO
	view.visible = true
	if weapon_state is Dictionary and not (weapon_state as Dictionary).is_empty():
		weapon.call("restore", weapon_state)


func _death_anim(delta: float) -> void:
	_death_t += delta
	velocity.x = move_toward(velocity.x, 0.0, delta * 10.0)
	velocity.z = move_toward(velocity.z, 0.0, delta * 10.0)
	velocity.y -= _gravity * delta
	move_and_slide()
	_eye = lerpf(_eye, 0.3, 1.0 - exp(-3.0 * delta))
	lean = move_toward(lean, 0.7, delta)
	pitch = lerpf(pitch, deg_to_rad(-25.0), 1.0 - exp(-2.0 * delta))
