class_name WeaponData
extends Resource
## Weapon stats shared by the player and the AI. Use WeaponData.by_id("tommy"|"m1911"|"ak"|"shotgun").

@export var id: String = ""
@export var display_name: String = ""
@export var damage: float = 30.0          # per pellet for shotguns
@export var penetration: float = 20.0
@export var range_m: float = 150.0
@export var rpm: float = 600.0
@export var automatic: bool = true
@export var pellets: int = 1
@export var pellet_spread_deg: float = 0.0
@export var mag_size: int = 30
@export var chamber: int = 0              # +1 round when reloading with a round chambered (closed bolt)
@export var reserve_start: int = 90
@export var reload_tactical: float = 2.5
@export var reload_empty: float = 3.0
@export var spread_hip_deg: float = 2.0
@export var spread_ads_mult: float = 0.3  # ADS spread multiplier (70% less)
@export var spread_per_shot_deg: float = 0.2
@export var spread_max_deg: float = 4.0
@export var spread_recover_deg: float = 6.0   # per second
@export var spread_move_deg: float = 1.5      # added at full run speed
@export var first_shot_accurate: bool = false
## Per-shot recoil in degrees: x = pitch up, y = yaw right. Pattern loops on its last third.
@export var recoil_pattern: PackedVector2Array = PackedVector2Array([Vector2(1.0, 0.0)])
@export var recoil_random: Vector2 = Vector2(0.15, 0.2)
@export var ads_fov: float = 65.0
@export var ads_time: float = 0.25           # seconds hip -> sights (view model + FOV move together)
@export var sprint_to_fire: float = 0.18     # weapon must come up this long after a sprint before it fires
@export var recoil_recover: float = 9.0      # camera kick spring-back rate (1/s) once the trigger is released
@export var reload_commit: float = 0.8       # fraction of the reload after which the mag is seated (no cancel)
@export var loud: bool = true
@export var sfx_fire: String = ""
@export var sfx_reload: String = ""
@export var sfx_reload_empty: String = ""

static var _cache: Dictionary = {}


func shot_interval() -> float:
	return 60.0 / maxf(rpm, 1.0)


func recoil_for(shot_index: int) -> Vector2:
	var n: int = recoil_pattern.size()
	if n == 0:
		return Vector2.ZERO
	if shot_index < n:
		return recoil_pattern[shot_index]
	var loop_from: int = n - maxi(1, int(n / 3.0))
	return recoil_pattern[loop_from + (shot_index - n) % (n - loop_from)]


static func by_id(weapon_id: String) -> WeaponData:
	if _cache.has(weapon_id):
		return _cache[weapon_id]
	var w := WeaponData.new()
	w.id = weapon_id
	match weapon_id:
		"tommy":
			w.display_name = "THOMPSON M1928"
			w.damage = 34.0
			w.penetration = 22.0
			w.range_m = 140.0
			w.rpm = 700.0
			w.automatic = true
			w.mag_size = 50
			w.reserve_start = 100
			w.reload_tactical = 3.0
			w.reload_empty = 3.8
			w.spread_hip_deg = 2.4
			w.spread_per_shot_deg = 0.28
			w.spread_max_deg = 5.5
			w.spread_recover_deg = 7.0
			w.spread_move_deg = 1.6
			# Learnable pattern: hard vertical climb for ~8 rounds, then a slow drift right (shots 9-16)
			# and back left (17-24); the last third loops. Pull down + slightly left, then right.
			w.recoil_pattern = PackedVector2Array([
				Vector2(1.15, 0.0), Vector2(1.3, 0.02), Vector2(1.4, 0.04), Vector2(1.45, 0.05),
				Vector2(1.45, 0.06), Vector2(1.4, 0.08), Vector2(1.35, 0.08), Vector2(1.3, 0.1),
				Vector2(1.0, 0.22), Vector2(0.95, 0.26), Vector2(0.9, 0.28), Vector2(0.9, 0.26),
				Vector2(0.85, 0.22), Vector2(0.85, 0.16), Vector2(0.85, 0.08), Vector2(0.85, 0.0),
				Vector2(0.85, -0.12), Vector2(0.85, -0.2), Vector2(0.85, -0.24), Vector2(0.85, -0.24),
				Vector2(0.85, -0.18), Vector2(0.85, -0.08), Vector2(0.85, 0.06), Vector2(0.85, 0.16),
			])
			w.recoil_random = Vector2(0.08, 0.12)
			w.chamber = 1           # tactical reload keeps a round up: 50+1
			w.ads_time = 0.22
			w.sprint_to_fire = 0.18
			w.recoil_recover = 7.0
			w.ads_fov = 62.0
			w.sfx_fire = "sfx_tommy_shot"
			w.sfx_reload = "sfx_reload_tommy"
			w.sfx_reload_empty = "sfx_reload_tommy_empty"
		"m1911":
			w.display_name = "COLT M1911"
			w.damage = 40.0
			w.penetration = 16.0
			w.range_m = 90.0
			w.rpm = 420.0
			w.automatic = false
			w.mag_size = 7
			w.chamber = 1
			w.reserve_start = 28
			w.reload_tactical = 1.8
			w.reload_empty = 2.2
			w.spread_hip_deg = 1.6
			w.spread_per_shot_deg = 0.7
			w.spread_max_deg = 4.0
			w.spread_recover_deg = 5.0
			w.spread_move_deg = 1.2
			w.first_shot_accurate = true
			# snappy: big muzzle rise per shot, fast spring back so follow-ups are on target in ~0.25 s
			w.recoil_pattern = PackedVector2Array([Vector2(2.6, 0.0)])
			w.recoil_random = Vector2(0.3, 0.35)
			w.ads_time = 0.18
			w.sprint_to_fire = 0.12
			w.recoil_recover = 14.0
			w.ads_fov = 70.0
			w.sfx_fire = "sfx_m1911_shot"
			w.sfx_reload = "sfx_reload_m1911"
			w.sfx_reload_empty = "sfx_reload_m1911_empty"
		"ak":
			w.display_name = "AKM"
			w.damage = 30.0
			w.penetration = 26.0
			w.range_m = 200.0
			w.rpm = 600.0
			w.automatic = true
			w.mag_size = 30
			w.chamber = 1
			w.reserve_start = 120
			w.reload_tactical = 2.6
			w.reload_empty = 3.2
			w.spread_hip_deg = 2.8
			w.spread_per_shot_deg = 0.3
			w.spread_max_deg = 6.0
			w.recoil_pattern = PackedVector2Array([Vector2(1.2, 0.2), Vector2(1.3, -0.1), Vector2(1.3, 0.3)])
			w.ads_fov = 60.0
			w.sfx_fire = "sfx_ak_shot"
			w.sfx_reload = "sfx_reload_ak"
			w.sfx_reload_empty = "sfx_reload_ak"
		"shotgun":
			w.display_name = "SHOTGUN"
			w.damage = 14.0
			w.penetration = 9.0
			w.range_m = 45.0
			w.rpm = 70.0
			w.automatic = false
			w.pellets = 8
			w.pellet_spread_deg = 3.5
			w.mag_size = 6
			w.chamber = 1
			w.reserve_start = 24
			w.reload_tactical = 3.0
			w.reload_empty = 3.5
			w.spread_hip_deg = 1.0
			w.recoil_pattern = PackedVector2Array([Vector2(4.0, 0.3)])
			w.ads_fov = 65.0
			w.sfx_fire = "sfx_shotgun_shot"
			w.sfx_reload = "sfx_reload_shotgun"
			w.sfx_reload_empty = "sfx_reload_shotgun"
		_:
			push_warning("WeaponData: unknown id %s, using defaults" % weapon_id)
			w.display_name = weapon_id.to_upper()
	_cache[weapon_id] = w
	return w
