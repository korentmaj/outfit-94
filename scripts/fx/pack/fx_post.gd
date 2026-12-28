class_name FxPost
extends CanvasLayer
## Full-screen 1994 post stack: 3D LUT grade, VHS (YIQ chroma bleed, scanlines, tracking wobble, head-switch noise),
## film grain, vignette, damage flash + low-health heartbeat. One pass, 2..7 texture taps depending on quality.
##
##   var post: FxPost = FxPost.install(get_tree().current_scene)   # once
##   FxPost.hit(0.4)             # on player damage (0..1), decays by itself, adds a VHS tracking wobble
##   FxPost.set_health(0.25)     # 0..1 health fraction; below 0.35 the heartbeat pulse starts
##   FxPost.set_quality(1)       # 0 low, 1 medium, 2 high
##   FxPost.set_lut("cold")      # "warm" (interior), "cold" (street), "identity"
##   FxPost.set_param("grain_amount", 0.07)

const LAYER := 95
const DEFAULTS := {
	"lut_amount": 1.0,
	"exposure": 1.0,
	"grain_amount": 0.05,
	"grain_size": 1.4,
	"grain_color": 0.25,
	"vhs_amount": 1.0,
	"scanline_amount": 0.06,
	"chroma_bleed": 3.0,
	"chroma_shift": 1.2,
	"head_switch": 0.6,
	"aberration": 0.0012,
	"vignette_amount": 0.55,
	"vignette_softness": 0.55,
}

static var _inst: FxPost = null

var damage: float = 0.0
var low_health: float = 0.0
var damage_decay: float = 1.6    # per second
var _rect: ColorRect
var _mat: ShaderMaterial
var _dir: String = ""


static func install(root: Node, quality: int = 2) -> FxPost:
	if _inst != null and is_instance_valid(_inst):
		return _inst
	var p := FxPost.new()
	p.name = "FxPost"
	root.add_child(p)
	p.set_quality(quality)
	return p


static func get_post() -> FxPost:
	return _inst if _inst != null and is_instance_valid(_inst) else null


static func hit(amount: float) -> void:
	var p: FxPost = get_post()
	if p:
		p.damage = clampf(maxf(p.damage, 0.0) + amount, 0.0, 1.0)


static func set_health(fraction: float) -> void:
	var p: FxPost = get_post()
	if p:
		p.low_health = clampf((0.35 - fraction) / 0.3, 0.0, 1.0)


static func set_param(param: String, value: Variant) -> void:
	var p: FxPost = get_post()
	if p:
		p._mat.set_shader_parameter(param, value)


static func set_lut(lut_name: String) -> void:
	var p: FxPost = get_post()
	if p:
		p._mat.set_shader_parameter("lut_tex", load(p._dir + "/textures/lut_%s.png" % lut_name))


func _init() -> void:
	_inst = self
	layer = LAYER
	_dir = (get_script() as Script).resource_path.get_base_dir()
	_rect = ColorRect.new()
	_rect.name = "Post"
	_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_rect.set_anchors_preset(Control.PRESET_FULL_RECT)
	_mat = ShaderMaterial.new()
	_mat.shader = load(_dir + "/shaders/fx_post.gdshader")
	for k: String in DEFAULTS:
		_mat.set_shader_parameter(k, DEFAULTS[k])
	_mat.set_shader_parameter("lut_tex", load(_dir + "/textures/lut_warm.png"))
	_rect.material = _mat
	add_child(_rect)


func set_quality(q: int) -> void:
	_mat.set_shader_parameter("quality", clampi(q, 0, 2))


func _process(delta: float) -> void:
	damage = maxf(damage - damage_decay * delta, 0.0)
	_mat.set_shader_parameter("damage", damage)
	_mat.set_shader_parameter("tracking", clampf(damage * 1.5 + low_health * 0.25, 0.0, 1.0))
	_mat.set_shader_parameter("low_health", low_health)


func _exit_tree() -> void:
	if _inst == self:
		_inst = null
