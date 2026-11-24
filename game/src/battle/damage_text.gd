class_name DamageText
extends Label
## Floating combat number, styled like Dofus (bold, outlined, red for damage, green for heals).

const COLORS := {
	"heal": Color("6dde4c"), "neutre": Color("e8352a"), "terre": Color("e8352a"), "feu": Color("ff4a1c"),
	"eau": Color("e8352a"), "air": Color("e8352a"), "gold": Color("ffd34a"),
}

var _t := 0.0
var _rise := 60.0


func _init() -> void:
	horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	add_theme_font_size_override("font_size", 26)
	add_theme_constant_override("outline_size", 7)
	add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.9))
	z_index = 50
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	size = Vector2(120, 34)


var _crit := false
var _rest := 1.0


## crit: a critical hit pops larger, golden, with an exclamation mark, and settles (EX-253).
func start(pos: Vector2, value: float, kind: String, crit := false) -> void:
	var sign := "+" if kind in ["heal", "gold"] else "-"
	_crit = crit
	text = ("%s%d !" if crit else "%s%d") % [sign, roundi(value)]
	var col: Color = COLORS.get(kind, COLORS["neutre"])
	if UITheme.colorblind and kind == "heal":
		col = UITheme.GREEN  # heals in blue, damage stays red-orange (EX-368)
	add_theme_color_override("font_color", Color("ffb21e") if crit else col)
	position = pos - Vector2(size.x / 2, 0)
	pivot_offset = size / 2.0
	_t = 0.0
	visible = true
	modulate.a = 1.0
	_rest = 1.5 if crit else (1.25 if value >= 100 else 1.0)
	scale = Vector2.ONE * _rest * (1.7 if crit else 1.0)
	z_index = 52 if crit else 50
	set_process(true)


func _process(delta: float) -> void:
	_t += delta
	if _crit:
		scale = Vector2.ONE * _rest * (1.0 + 0.7 * maxf(0.0, 1.0 - _t / 0.18))
	position.y -= _rise * delta * (1.0 - _t)
	if _t > 0.6:
		modulate.a = maxf(0.0, 1.0 - (_t - 0.6) / 0.4)
	if _t >= 1.0:
		visible = false
		set_process(false)
