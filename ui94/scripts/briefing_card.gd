extends Control
## OUTFIT '94 mission briefing: a fictional newspaper front page ("THE CHICAGO LEDGER", Dec 23 1994)
## lying on a dark desk under a lamp, plus a typed briefing note with the objectives on the right.
## Press accept (Space/Enter/click) -> continue_pressed. All text is editable through the exports.

signal continue_pressed

const S := preload("res://ui94/scripts/ui94_style.gd")

@export var headline: String = "MOB BOSSES TO SIT DOWN ON WEST SIDE"
@export var deck: String = "Russo, Morelli families said to meet tonight at a Taylor St. trattoria as Moscow crews push into city rackets"
@export var objectives: PackedStringArray = PackedStringArray([
	"Hear Morelli out in the back room.",
	"Get out alive. Trust your bodyguards.",
	"Reach the car waiting on the street.",
])

const BODY_1 := "CHICAGO -- Two of the city's oldest crime families will sit down tonight in the back room of a Near West Side restaurant, according to three people familiar with the meeting, in what one called \"a Christmas truce with a gun under the table.\"\n\nVittorio \"Vito\" Russo, 63, and the Morelli brothers have been at odds since a September shooting on Grand Avenue. Both now face a common problem: a Moscow crew that has moved into gas-tax schemes and nightclubs since spring."
const BODY_2 := "\"They don't make deals, they make widows,\" a retired detective said Thursday. \"Everybody old-school is nervous.\"\n\nPolice said they were aware of reports of a meeting but would not say whether officers would be posted nearby. The restaurant's owner could not be reached.\n\nA winter storm warning is in effect for Cook County, with 8 to 12 inches of snow after midnight.\n\nSee MOB, Page 6"


var _paper: Control
var _note_lines: Array[Label] = []
var _t: float = 0.0
var _prompt: Label


func _ready() -> void:
	theme = load(S.THEME_PATH)
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var desk := ColorRect.new()
	S.full_rect(desk)
	var dm := ShaderMaterial.new()
	var dsh := Shader.new()
	dsh.code = "shader_type canvas_item;\nvoid fragment(){ vec2 p = UV - vec2(0.4, 0.35); float l = exp(-dot(p * vec2(1.0, 1.4), p * vec2(1.0, 1.4)) * 3.2);\n vec3 c = mix(vec3(0.018, 0.014, 0.012), vec3(0.2, 0.13, 0.07), l); COLOR = vec4(c, 1.0); }"
	dm.shader = dsh
	desk.material = dm
	add_child(desk)

	_paper = Control.new()
	_paper.position = Vector2(170, 34)
	_paper.size = Vector2(1000, 1012)
	_paper.pivot_offset = _paper.size * 0.5
	_paper.rotation = deg_to_rad(-1.2)
	_paper.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_paper)
	var shadow := ColorRect.new()
	shadow.color = Color(0, 0, 0, 0.55)
	shadow.position = Vector2(14, 18)
	shadow.size = _paper.size
	_paper.add_child(shadow)
	var sheet := ColorRect.new()
	sheet.size = _paper.size
	var pm := ShaderMaterial.new()
	pm.shader = S.shader("newsprint_paper")
	pm.set_shader_parameter("aspect", _paper.size.x / _paper.size.y)
	pm.set_shader_parameter("fold_y", 0.5)
	sheet.material = pm
	_paper.add_child(sheet)

	var mc := MarginContainer.new()
	mc.size = _paper.size
	mc.clip_contents = true
	for side in ["left", "right"]:
		mc.add_theme_constant_override("margin_" + side, 44)
	mc.add_theme_constant_override("margin_top", 26)
	mc.add_theme_constant_override("margin_bottom", 30)
	_paper.add_child(mc)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 6)
	mc.add_child(v)

	# ears + masthead
	var ears := HBoxContainer.new()
	v.add_child(ears)
	var ear_l := _news("FINAL\nEDITION", "NewsSmallLabel")
	ear_l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	ears.add_child(ear_l)
	var ear_r := _news("SNOW TONIGHT\nLOW 14\u00B0", "NewsSmallLabel")
	ear_r.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	ear_r.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	ears.add_child(ear_r)
	var mast := _news("THE CHICAGO LEDGER", "NewsMastheadLabel")
	mast.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(mast)
	v.add_child(_rule(3))
	var dl := _news("VOL. CXLVII  NO. 357        FRIDAY, DECEMBER 23, 1994        CHICAGO, ILLINOIS        50 CENTS", "NewsSmallLabel")
	dl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(dl)
	v.add_child(_rule(1))
	v.add_child(_space(4))

	var hl := _news(headline, "NewsHeadlineLabel")
	hl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	hl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	hl.custom_minimum_size = Vector2(900, 0)
	hl.add_theme_font_size_override("font_size", 78)
	hl.add_theme_constant_override("line_spacing", -22)
	v.add_child(hl)
	var dk := _news(deck, "NewsDeckLabel")
	dk.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	dk.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	dk.custom_minimum_size = Vector2(900, 0)
	v.add_child(dk)
	v.add_child(_space(4))
	v.add_child(_rule(1))
	v.add_child(_space(6))

	# body: two text columns + photo column
	var cols := HBoxContainer.new()
	cols.add_theme_constant_override("separation", 22)
	cols.size_flags_vertical = Control.SIZE_EXPAND_FILL
	v.add_child(cols)
	var c1 := VBoxContainer.new()
	c1.custom_minimum_size = Vector2(262, 0)
	cols.add_child(c1)
	var by := _news("BY WALTER KAMINSKI\nLEDGER STAFF WRITER", "NewsSmallLabel")
	c1.add_child(by)
	c1.add_child(_body(BODY_1, 262))
	cols.add_child(_vrule())
	cols.add_child(_body(BODY_2, 262))
	cols.add_child(_vrule())
	var c3 := VBoxContainer.new()
	c3.custom_minimum_size = Vector2(300, 0)
	c3.add_theme_constant_override("separation", 8)
	cols.add_child(c3)
	var photo := ColorRect.new()
	photo.custom_minimum_size = Vector2(300, 230)
	var phm := ShaderMaterial.new()
	phm.shader = S.shader("halftone_photo")
	phm.set_shader_parameter("aspect", 300.0 / 230.0)
	phm.set_shader_parameter("dots", 72.0)
	photo.material = phm
	c3.add_child(photo)
	var cap := _body("A sedan idles outside a Near West Side restaurant late Thursday. Neighbors reported \"big black trucks\" circling the block. -- Ledger photo", 300)
	cap.theme_type_variation = "NewsBodyLabel"
	cap.add_theme_font_size_override("font_size", 15)
	c3.add_child(cap)
	c3.add_child(_rule(2))
	var inside := _news("INSIDE", "NewsSmallLabel")
	c3.add_child(inside)
	c3.add_child(_body("Plows out at 2 a.m. ... 3\nNightclub raid on Rush St. ... 5", 300))

	# typed briefing note on the right
	var note := VBoxContainer.new()
	note.position = Vector2(1270, 250)
	note.custom_minimum_size = Vector2(560, 0)
	note.add_theme_constant_override("separation", 14)
	add_child(note)
	note.add_child(S.label("BRIEFING", "display", 52, S.INK, 700, 8))
	var r := ColorRect.new()
	r.color = S.NEON
	r.custom_minimum_size = Vector2(120, 4)
	r.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	note.add_child(r)
	note.add_child(_space(6))
	var who := S.label("DON VITTORIO RUSSO\nTRATTORIA SORRENTO, BACK ROOM, 11:50 PM", "type_bold", 22, S.INK_DIM, 700)
	note.add_child(who)
	note.add_child(_space(10))
	var i: int = 1
	for o in objectives:
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 14)
		var num := S.label("%02d" % i, "display", 30, S.NEON, 600, 2)
		num.custom_minimum_size = Vector2(44, 0)
		row.add_child(num)
		var tl := S.label(o, "type", 25, S.INK, 400)
		tl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		tl.custom_minimum_size = Vector2(480, 0)
		row.add_child(tl)
		note.add_child(row)
		_note_lines.append(tl)
		i += 1
	note.add_child(_space(30))
	_prompt = S.label("PRESS  SPACE  TO BEGIN", "hud_bold", 22, S.INK, 600, 6)
	note.add_child(_prompt)

	add_child(S.vhs_overlay(0.45))


func _news(text: String, variation: String) -> Label:
	var l := Label.new()
	l.text = text
	l.theme_type_variation = variation
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return l


func _body(text: String, w: float) -> Label:
	var l := _news(text, "NewsBodyLabel")
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.custom_minimum_size = Vector2(w, 0)
	l.add_theme_constant_override("line_spacing", -2)
	return l


func _rule(h: int) -> ColorRect:
	var r := ColorRect.new()
	r.color = S.PRINT
	r.custom_minimum_size = Vector2(0, h)
	return r


func _vrule() -> ColorRect:
	var r := ColorRect.new()
	r.color = Color(S.PRINT, 0.6)
	r.custom_minimum_size = Vector2(1, 0)
	return r


func _space(h: int) -> Control:
	var c := Control.new()
	c.custom_minimum_size = Vector2(0, h)
	return c


func _process(delta: float) -> void:
	_t += delta
	_prompt.modulate.a = 0.55 + 0.45 * absf(sin(_t * 1.8))


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_accept") or (event is InputEventMouseButton and (event as InputEventMouseButton).pressed):
		continue_pressed.emit()
		get_viewport().set_input_as_handled()
