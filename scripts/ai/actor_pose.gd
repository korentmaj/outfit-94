extends SkeletonModifier3D
## Procedural layer on top of the animation clips of the real character models (Rocketbox Bip01 80-bone rig,
## also the Quaternius / Mixamo names as fallbacks).
## Runs after the AnimationPlayer every frame, all maths in skeleton space:
##  1. crouch: lowers the Body bone, leans the spine forward, two-bone IK keeps the feet on their clip positions;
##  2. upper body: aim pitch spread over the spine and head, lean/peek roll, flinch;
##  3. gun: placed from the right shoulder along the aim direction (low ready / aim / reload tilt / recoil),
##     then both arms reach it with two-bone IK (right hand on the grip, left hand on the fore-grip or the mag).
## actor_body.gd owns this node and feeds it the state fields below. Missing bones just disable that part.

# ---------------------------------------------------------------- state fed by actor_body.gd
var crouch: float = 0.0        # 0..1
var lean: float = 0.0          # -1..1, + = right
var pitch: float = 0.0         # aim pitch, radians, + = up
var flinch: float = 0.0        # 0..1
var aim_w: float = 0.0         # 0 = low ready, 1 = shouldered / aimed
var reload_t: float = -1.0     # 0..1 progress, < 0 = not reloading
var recoil: float = 0.0        # 0..1 kick
var arms_w: float = 1.0        # IK weight for the arms (0 when dead)
var legs_on: bool = true       # crouch / leg IK allowed (off when dead)
var lod_far: bool = false      # 25+ m from the camera: skip leg IK, hands and fingers
var lod_off: bool = false      # off screen or 60+ m: only place the gun (muzzle position is gameplay)
var gun: Node3D = null         # top_level node, origin at the grip, barrel along -Z
var grip_l: Vector3 = Vector3(0, -0.04, -0.3)   # gun-local fore-grip point for the left hand
var mag_pos: Vector3 = Vector3(0, -0.1, -0.1)   # gun-local magazine point (reload)
var stock: float = 0.25        # how far the stock reaches behind the grip (m); 0 for pistols
var pistol: bool = false
var actor_basis: Basis = Basis()   # yaw-only world basis of the actor (forward = -z)

const CROUCH_DROP := 0.5       # metres the hips go down at full crouch
const CROUCH_BACK := 0.1
const CROUCH_SPINE := 0.42     # radians of forward lean at full crouch
const LEAN_ROLL := 0.42        # radians of spine roll at full peek
const LEAN_SHIFT := 0.12       # metres the hips move sideways at full peek
const HAND_PALM := 0.075       # wrist -> palm centre along the hand

var _b: Dictionary = {}        # logical name -> bone index
var _len_shin_l: float = 0.0
var _len_shin_r: float = 0.0
var _ok_spine: bool = false
var _ok_arms: bool = false
var _ok_legs: bool = false
var _ready_bones: bool = false
## Profiling (testbed prints it): total microseconds spent in this modifier and number of runs.
static var prof_us: int = 0
static var prof_n: int = 0
var _chest_fwd_local: Vector3 = Vector3.ZERO
var _fingers_r: PackedInt32Array = PackedInt32Array()
var _fingers_l: PackedInt32Array = PackedInt32Array()


static func find_bone(sk: Skeleton3D, names: Array, keys: Array, side: String) -> int:
	for n in names:
		var i: int = sk.find_bone(str(n))
		if i >= 0:
			return i
	# Fuzzy: every key must appear, side marker must match (".r", "_r", "right", "r_" ...).
	for i in sk.get_bone_count():
		var bn: String = sk.get_bone_name(i).to_lower()
		var all_keys: bool = false
		for k in keys:
			if bn.contains(str(k)):
				all_keys = true
				break
		if not all_keys:
			continue
		if side == "":
			return i
		var s: String = side.to_lower()
		var other: String = "l" if s == "r" else "r"
		var long_s: String = "right" if s == "r" else "left"
		var long_o: String = "left" if s == "r" else "right"
		if bn.contains(long_o) or bn.ends_with("." + other) or bn.ends_with("_" + other) or bn.begins_with(other + "_"):
			continue
		if bn.contains(long_s) or bn.ends_with("." + s) or bn.ends_with("_" + s) or bn.begins_with(s + "_"):
			return i
	return -1


func _setup_bones() -> void:
	_ready_bones = true
	var sk: Skeleton3D = get_skeleton()
	if sk == null:
		return
	_b["body"] = find_bone(sk, ["Bip01 Pelvis", "Body", "Hips", "mixamorig:Hips", "pelvis"], ["body", "hips", "pelvis"], "")
	# Bip01: the thighs hang off "Bip01 Spine", so the spine layer starts at Spine1 (Spine2 takes 2/3).
	_b["abdomen"] = find_bone(sk, ["Bip01 Spine1", "Abdomen", "Spine", "mixamorig:Spine", "spine_01"], ["abdomen", "spine"], "")
	_b["torso"] = find_bone(sk, ["Bip01 Spine2", "Torso", "Spine1", "mixamorig:Spine1", "spine_02"], ["torso", "spine1"], "")
	_b["chest"] = find_bone(sk, ["Bip01 Spine2", "Chest", "Spine2", "mixamorig:Spine2", "spine_03"], ["chest", "spine2"], "")
	_b["neck"] = find_bone(sk, ["Bip01 Neck", "Neck", "mixamorig:Neck", "neck_01"], ["neck"], "")
	_b["head"] = find_bone(sk, ["Bip01 Head", "Head", "mixamorig:Head", "head"], ["head"], "")
	_b["uarm_r"] = find_bone(sk, ["Bip01 R UpperArm", "UpperArm.R", "UpperArm_R", "upperarm_r", "RightArm", "mixamorig:RightArm"], ["upperarm", "arm"], "r")
	_b["larm_r"] = find_bone(sk, ["Bip01 R Forearm", "LowerArm.R", "LowerArm_R", "lowerarm_r", "RightForeArm", "mixamorig:RightForeArm"], ["lowerarm", "forearm"], "r")
	_b["hand_r"] = find_bone(sk, ["Bip01 R Hand", "Wrist.R", "Wrist_R", "hand_r", "Hand.R", "Hand_R", "RightHand", "mixamorig:RightHand"], ["wrist", "hand"], "r")
	_b["uarm_l"] = find_bone(sk, ["Bip01 L UpperArm", "UpperArm.L", "UpperArm_L", "upperarm_l", "LeftArm", "mixamorig:LeftArm"], ["upperarm", "arm"], "l")
	_b["larm_l"] = find_bone(sk, ["Bip01 L Forearm", "LowerArm.L", "LowerArm_L", "lowerarm_l", "LeftForeArm", "mixamorig:LeftForeArm"], ["lowerarm", "forearm"], "l")
	_b["hand_l"] = find_bone(sk, ["Bip01 L Hand", "Wrist.L", "Wrist_L", "hand_l", "Hand.L", "Hand_L", "LeftHand", "mixamorig:LeftHand"], ["wrist", "hand"], "l")
	_b["uleg_l"] = find_bone(sk, ["Bip01 L Thigh", "UpperLeg.L", "UpperLeg_L", "thigh_l", "LeftUpLeg", "mixamorig:LeftUpLeg"], ["upperleg", "thigh", "upleg"], "l")
	_b["lleg_l"] = find_bone(sk, ["Bip01 L Calf", "LowerLeg.L", "LowerLeg_L", "calf_l", "LeftLeg", "mixamorig:LeftLeg"], ["lowerleg", "calf", "shin"], "l")
	_b["foot_l"] = find_bone(sk, ["Bip01 L Foot", "Foot.L", "Foot_L", "foot_l", "LeftFoot", "mixamorig:LeftFoot"], ["foot"], "l")
	_b["uleg_r"] = find_bone(sk, ["Bip01 R Thigh", "UpperLeg.R", "UpperLeg_R", "thigh_r", "RightUpLeg", "mixamorig:RightUpLeg"], ["upperleg", "thigh", "upleg"], "r")
	_b["lleg_r"] = find_bone(sk, ["Bip01 R Calf", "LowerLeg.R", "LowerLeg_R", "calf_r", "RightLeg", "mixamorig:RightLeg"], ["lowerleg", "calf", "shin"], "r")
	_b["foot_r"] = find_bone(sk, ["Bip01 R Foot", "Foot.R", "Foot_R", "foot_r", "RightFoot", "mixamorig:RightFoot"], ["foot"], "r")
	_ok_spine = _has(["body", "abdomen", "chest", "head"])
	_ok_arms = _has(["uarm_r", "larm_r", "hand_r", "uarm_l", "larm_l", "hand_l"]) \
		and sk.get_bone_parent(_b["hand_r"]) == _b["larm_r"] and sk.get_bone_parent(_b["larm_r"]) == _b["uarm_r"]
	_ok_legs = _has(["uleg_l", "lleg_l", "foot_l", "uleg_r", "lleg_r", "foot_r"])
	# Finger joints: descendants of the wrists named index/middle/ring/pinky, not the last (tip) bone.
	for side in ["r", "l"]:
		var hand: int = int(_b["hand_" + side])
		if hand < 0:
			continue
		var out := PackedInt32Array()
		for i in sk.get_bone_count():
			var bn: String = sk.get_bone_name(i).to_lower()
			if not (bn.contains("index") or bn.contains("middle") or bn.contains("ring") or bn.contains("pinky") or bn.contains("finger1")):
				continue
			if sk.get_bone_children(i).is_empty():
				continue
			var p: int = sk.get_bone_parent(i)
			while p >= 0 and p != hand:
				p = sk.get_bone_parent(p)
			if p == hand:
				out.append(i)
		if side == "r":
			_fingers_r = out
		else:
			_fingers_l = out
	if _ok_legs:
		# Feet may sit outside the leg chain (IK rigs): shin length = rest distance knee -> foot.
		_len_shin_l = sk.get_bone_global_rest(_b["lleg_l"]).origin.distance_to(sk.get_bone_global_rest(_b["foot_l"]).origin)
		_len_shin_r = sk.get_bone_global_rest(_b["lleg_r"]).origin.distance_to(sk.get_bone_global_rest(_b["foot_r"]).origin)


func _has(keys: Array) -> bool:
	for k in keys:
		if int(_b.get(k, -1)) < 0:
			return false
	return true


func has_bone(key: String) -> bool:
	if not _ready_bones:
		_setup_bones()
	return int(_b.get(key, -1)) >= 0


func bone(key: String) -> int:
	if not _ready_bones:
		_setup_bones()
	return int(_b.get(key, -1))


# ---------------------------------------------------------------- helpers (skeleton space)

func _gp(sk: Skeleton3D, i: int) -> Transform3D:
	return sk.get_bone_global_pose(i)


## Rotates bone i about its own origin by a skeleton-space rotation.
func _rot_global(sk: Skeleton3D, i: int, q: Quaternion) -> void:
	if i < 0 or q.is_equal_approx(Quaternion.IDENTITY):
		return
	var gb: Basis = _gp(sk, i).basis.orthonormalized()
	var par: int = sk.get_bone_parent(i)
	var pb: Basis = _gp(sk, par).basis.orthonormalized() if par >= 0 else Basis.IDENTITY
	var nb: Basis = Basis(q) * gb
	sk.set_bone_pose_rotation(i, (pb.inverse() * nb).get_rotation_quaternion())


## Moves bone i by a skeleton-space offset.
func _move_global(sk: Skeleton3D, i: int, off: Vector3) -> void:
	if i < 0:
		return
	var par: int = sk.get_bone_parent(i)
	var pb: Basis = _gp(sk, par).basis if par >= 0 else Basis.IDENTITY
	sk.set_bone_pose_position(i, sk.get_bone_pose_position(i) + pb.inverse() * off)


## Two-bone IK: root -> mid -> end (end < 0 = virtual end along mid's +Y with length end_len).
func _ik(sk: Skeleton3D, root: int, mid: int, end: int, end_len: float, target: Vector3, pole: Vector3, w: float) -> void:
	if w <= 0.001:
		return
	var A: Vector3 = _gp(sk, root).origin
	var B: Vector3 = _gp(sk, mid).origin
	var C: Vector3 = _gp(sk, end).origin if end >= 0 else B + _gp(sk, mid).basis.y.normalized() * end_len
	var la: float = A.distance_to(B)
	var lb: float = B.distance_to(C)
	if la < 1e-6 or lb < 1e-6:
		return
	var T: Vector3 = C.lerp(target, w)
	var at: Vector3 = T - A
	var dl: float = at.length()
	if dl < 1e-6:
		return
	var dir: Vector3 = at / dl
	var d: float = clampf(dl, absf(la - lb) + 1e-5, (la + lb) * 0.999)
	var pv: Vector3 = pole - A
	var pn: Vector3 = pv - dir * pv.dot(dir)
	if pn.length_squared() < 1e-10:
		pn = (B - A) - dir * (B - A).dot(dir)
		if pn.length_squared() < 1e-10:
			return
	pn = pn.normalized()
	var ca: float = clampf((la * la + d * d - lb * lb) / (2.0 * la * d), -1.0, 1.0)
	var sa: float = sqrt(maxf(0.0, 1.0 - ca * ca))
	var B2: Vector3 = A + dir * (la * ca) + pn * (la * sa)
	var C2: Vector3 = A + dir * d
	_rot_global(sk, root, Quaternion((B - A).normalized(), (B2 - A).normalized()))
	var Bn: Vector3 = _gp(sk, mid).origin
	var Cn: Vector3 = _gp(sk, end).origin if end >= 0 else Bn + _gp(sk, mid).basis.y.normalized() * end_len
	if (Cn - Bn).length_squared() > 1e-12 and (C2 - Bn).length_squared() > 1e-12:
		_rot_global(sk, mid, Quaternion((Cn - Bn).normalized(), (C2 - Bn).normalized()))


## Turns bone i so its +Y points along dir (skeleton space), keeping twist.
func _aim_bone(sk: Skeleton3D, i: int, dir: Vector3, w: float) -> void:
	if i < 0 or w <= 0.001:
		return
	var y: Vector3 = _gp(sk, i).basis.y.normalized()
	var q: Quaternion = Quaternion(y, dir.normalized())
	_rot_global(sk, i, Quaternion.IDENTITY.slerp(q, w))


# ---------------------------------------------------------------- frame

func _process_modification_with_delta(_delta: float) -> void:
	var t0: int = Time.get_ticks_usec()
	_modify()
	prof_us += Time.get_ticks_usec() - t0
	prof_n += 1


func _modify() -> void:
	if not _ready_bones:
		_setup_bones()
	var sk: Skeleton3D = get_skeleton()
	if sk == null:
		return
	if lod_off:
		_place_gun_only(sk)
		return
	var S: Transform3D = sk.global_transform
	var Si: Transform3D = S.affine_inverse()
	var unit: float = (Si.basis * Vector3.UP).length()   # skeleton units per metre
	var fwd_w: Vector3 = -actor_basis.z
	var right_w: Vector3 = actor_basis.x
	var fwd_s: Vector3 = (Si.basis * fwd_w).normalized()
	var right_s: Vector3 = (Si.basis * right_w).normalized()
	var up_s: Vector3 = (Si.basis * Vector3.UP).normalized()

	# 1. Crouch: hips down + back, spine forward, legs keep their feet.
	var c: float = crouch if legs_on else 0.0
	var feet: Array = []
	if _ok_legs and c > 0.01 and not lod_far:
		feet = [_gp(sk, _b["foot_l"]).origin, _gp(sk, _b["foot_r"]).origin]
	if _ok_spine:
		var shift: Vector3 = (-up_s * CROUCH_DROP * c - fwd_s * CROUCH_BACK * c + right_s * LEAN_SHIFT * lean) * unit
		if shift.length_squared() > 1e-12:
			_move_global(sk, _b["body"], shift)
		if not feet.is_empty():
			var pole_l: Vector3 = _gp(sk, _b["lleg_l"]).origin + (fwd_s * 0.6 - right_s * 0.1) * unit
			var pole_r: Vector3 = _gp(sk, _b["lleg_r"]).origin + (fwd_s * 0.6 + right_s * 0.1) * unit
			_ik(sk, _b["uleg_l"], _b["lleg_l"], -1, _len_shin_l, feet[0], pole_l, 1.0)
			_ik(sk, _b["uleg_r"], _b["lleg_r"], -1, _len_shin_r, feet[1], pole_r, 1.0)
		# 2a. Square the chest to the aim: some clips (Idle_Gun_Pointing) blade the torso ~40 deg sideways.
		if _b["chest"] >= 0:
			# Chest forward axis in bone space, taken from the rest pose (rigs differ: Quaternius +Z, Bip01 other).
			if _chest_fwd_local == Vector3.ZERO:
				# Rest forward = up x (right shoulder - left shoulder), all in skeleton space.
				var rf: Vector3 = Vector3.FORWARD
				if _ok_arms:
					var rr: Vector3 = sk.get_bone_global_rest(_b["uarm_r"]).origin - sk.get_bone_global_rest(_b["uarm_l"]).origin
					rr.y = 0.0
					if rr.length_squared() > 1e-6:
						rf = Vector3.UP.cross(rr.normalized())
				_chest_fwd_local = (sk.get_bone_global_rest(_b["chest"]).basis.orthonormalized().inverse() * rf).normalized()
			var cz: Vector3 = _gp(sk, _b["chest"]).basis.orthonormalized() * _chest_fwd_local
			var cf: Vector3 = cz - up_s * cz.dot(up_s)
			if cf.length_squared() > 1e-8:
				var yaw_err: float = cf.normalized().signed_angle_to(fwd_s, up_s)
				var corr := Quaternion(up_s, yaw_err / 3.0)
				for bi2 in [_b["abdomen"], _b["torso"], _b["chest"]]:
					if int(bi2) >= 0:
						_rot_global(sk, int(bi2), corr)
		# 2. Spine: crouch lean, aim pitch, peek roll, flinch. A + rotation about +right tips the chest back/up.
		var p: float = clampf(pitch, -0.9, 0.9)
		var spine: Array = [_b["abdomen"], _b["torso"], _b["chest"]]
		var fwd_lean: float = CROUCH_SPINE * c + flinch * -0.25
		for i in spine.size():
			var bi: int = spine[i]
			if bi < 0:
				continue
			var q := Quaternion(right_s, -(fwd_lean / 3.0) + p * 0.22)
			q = Quaternion(fwd_s, LEAN_ROLL * lean / 3.0) * q
			_rot_global(sk, bi, q)
		if _b["neck"] >= 0:
			_rot_global(sk, _b["neck"], Quaternion(right_s, p * 0.15 + fwd_lean * 0.3))
		if _b["head"] >= 0:
			_rot_global(sk, _b["head"], Quaternion(right_s, p * 0.2 + fwd_lean * 0.3) * Quaternion(fwd_s, -LEAN_ROLL * lean * 0.4))

	# 3. Gun + arms.
	if gun == null or not is_instance_valid(gun):
		return
	if arms_w <= 0.001:
		return
	var sh_r_s: Vector3 = _gp(sk, _b["uarm_r"]).origin if _ok_arms else _gp(sk, _b.get("chest", 0)).origin
	var sh_l_s: Vector3 = _gp(sk, _b["uarm_l"]).origin if _ok_arms else sh_r_s
	var sh_r: Vector3 = S * sh_r_s
	var sh_l: Vector3 = S * sh_l_s
	var mid_sh: Vector3 = (sh_r + sh_l) * 0.5
	# Aim basis: actor yaw, pitched; low ready tilts down and inward; reload tilts and rolls.
	var ready_down: float = (1.0 - aim_w) * 0.55
	var ready_in: float = (1.0 - aim_w) * 0.35
	var rl: float = 0.0
	if reload_t >= 0.0:
		rl = clampf(minf(reload_t / 0.15, (1.0 - reload_t) / 0.15), 0.0, 1.0)
	var gpitch: float = clampf(pitch, -0.9, 0.9) - ready_down - rl * 0.5 + recoil * 0.06
	var yaw_b: Basis = actor_basis.orthonormalized()
	var gb: Basis = yaw_b * Basis(Vector3.UP, ready_in + rl * 0.12) * Basis(Vector3.RIGHT, gpitch) * Basis(Vector3.FORWARD, -rl * 0.6)
	var gp_pos: Vector3
	if pistol:
		# Two-handed pistol in front of the chest centre, arms nearly straight at full aim.
		var reach: float = lerpf(0.24, 0.34, aim_w) - recoil * 0.03
		gp_pos = mid_sh + yaw_b.x * 0.02 + gb * Vector3(0.0, -0.02, -reach) - yaw_b.y * (0.2 * (1.0 - aim_w) + 0.1 * rl)
	else:
		# Long gun: stock in the right shoulder pocket, grip just ahead of and below it.
		var base: Vector3 = sh_r - yaw_b.x * 0.07
		var ahead: float = maxf(0.1, stock - 0.12) - recoil * 0.04
		gp_pos = base + gb * Vector3(0.0, -0.05, -ahead)
		gp_pos += yaw_b.y * (-0.1 * (1.0 - aim_w) - 0.08 * rl) + yaw_b.x * (-0.04 * (1.0 - aim_w))
	gun.global_transform = Transform3D(gb, gp_pos)
	if not _ok_arms:
		return
	var gt: Transform3D = gun.global_transform
	var g_f: Vector3 = -gb.z
	var g_r: Vector3 = gb.x
	var g_u: Vector3 = gb.y
	# Right hand on the grip: knuckles forward, back of the hand to the right, thumb up.
	var r_y: Vector3 = (g_f * 0.75 - g_u * 0.35 - g_r * 0.15).normalized()
	var r_z: Vector3 = g_r
	var wr_r: Vector3 = gt.origin - r_y * HAND_PALM + r_z * 0.03
	# Left hand under the fore-grip (or on the mag / belt during a reload): palm up, knuckles forward-right.
	var lhand_local: Vector3 = grip_l
	if reload_t >= 0.0:
		var belt: Vector3 = gt.affine_inverse() * (sh_l - yaw_b.y * 0.55 + yaw_b.x * 0.05 - yaw_b.z * 0.08)
		var k: float = reload_t
		if k < 0.25:
			lhand_local = grip_l.lerp(mag_pos, k / 0.25)
		elif k < 0.5:
			lhand_local = mag_pos.lerp(belt, (k - 0.25) / 0.25)
		elif k < 0.75:
			lhand_local = belt.lerp(mag_pos, (k - 0.5) / 0.25)
		else:
			lhand_local = mag_pos.lerp(grip_l, (k - 0.75) / 0.25)
	var l_y: Vector3
	var l_z: Vector3
	if pistol:
		l_y = (g_f * 0.55 + g_r * 0.6 + g_u * 0.1).normalized()
		l_z = -g_r * 0.8 - g_u * 0.4
	else:
		l_y = (g_f * 0.6 + g_r * 0.5).normalized()
		l_z = -g_u * 0.8 - g_r * 0.4
	var wr_l: Vector3 = gt * lhand_local - l_y * HAND_PALM + l_z.normalized() * 0.035
	var pole_r: Vector3 = sh_r + yaw_b.x * 0.3 - yaw_b.y * 0.5 + yaw_b.z * 0.2
	var pole_l: Vector3 = sh_l - yaw_b.x * 0.3 - yaw_b.y * 0.5 + yaw_b.z * 0.05
	_ik(sk, _b["uarm_r"], _b["larm_r"], _b["hand_r"], 0.0, Si * wr_r, Si * pole_r, arms_w)
	_ik(sk, _b["uarm_l"], _b["larm_l"], _b["hand_l"], 0.0, Si * wr_l, Si * pole_l, arms_w)
	if lod_far:
		return
	_orient_bone(sk, _b["hand_r"], Si.basis * r_y, Si.basis * r_z, arms_w)
	_orient_bone(sk, _b["hand_l"], Si.basis * l_y, Si.basis * l_z, arms_w)
	_curl(sk, _fingers_r, 0.75 * arms_w)
	_curl(sk, _fingers_l, (0.25 if reload_t >= 0.0 else 0.55) * arms_w)


## Off screen: the gun still goes where the shoulder is, so muzzle positions (gameplay) stay right.
func _place_gun_only(sk: Skeleton3D) -> void:
	if gun == null or not is_instance_valid(gun) or arms_w <= 0.001:
		return
	var yaw_b: Basis = actor_basis.orthonormalized()
	var sh: Vector3 = sk.global_transform * _gp(sk, _b["uarm_r"]).origin if _ok_arms else gun.global_position
	sh += -yaw_b.y * 0.45 * crouch
	var gb: Basis = yaw_b * Basis(Vector3.RIGHT, clampf(pitch, -0.9, 0.9) - (1.0 - aim_w) * 0.55)
	gun.global_transform = Transform3D(gb, sh - yaw_b.x * 0.07 + gb * Vector3(0.0, -0.05, -0.2))


## Bends every finger joint toward the palm (bone -Z side) by ang radians.
func _curl(sk: Skeleton3D, bones: PackedInt32Array, ang: float) -> void:
	if ang <= 0.001:
		return
	var q := Quaternion(Vector3.RIGHT, -ang)
	for i in bones:
		sk.set_bone_pose_rotation(i, sk.get_bone_pose_rotation(i) * q)


## Sets bone i's global orientation: +Y along y_dir, +Z toward z_dir (skeleton space), blended by w.
func _orient_bone(sk: Skeleton3D, i: int, y_dir: Vector3, z_dir: Vector3, w: float) -> void:
	if i < 0 or w <= 0.001:
		return
	var y: Vector3 = y_dir.normalized()
	var z: Vector3 = z_dir - y * y.dot(z_dir)
	if z.length_squared() < 1e-10:
		return
	z = z.normalized()
	var x: Vector3 = y.cross(z)
	var want: Basis = Basis(x, y, z)
	var par: int = sk.get_bone_parent(i)
	var pb: Basis = _gp(sk, par).basis.orthonormalized() if par >= 0 else Basis.IDENTITY
	var cur: Quaternion = sk.get_bone_pose_rotation(i)
	var tgt: Quaternion = (pb.inverse() * want).get_rotation_quaternion()
	sk.set_bone_pose_rotation(i, cur.slerp(tgt, w))
