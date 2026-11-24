class_name RangeRing
extends Node2D
## Range of the selected tower, on the ground (EX-124): an isometric disc in the tower's element colour,
## brighter toward its edge, a glowing rim, a slow ring of dashes and four small markers. Opens with a
## short grow; follows the range when the tower is upgraded.

var tower: Tower
var color := Color("ffcf4a")
var _t := 0.0
var _open := 0.0
var _branch := ""
var _preview_r := 0.0  ## range shown before a tower is built (two-step build, EX-197)
var upgrade_r := 0.0  ## the next level's range while its upgrade is hovered (EX-369): a second, dashed rim


func _init() -> void:
	z_index = -40  # on the ground: under slots' towers and actors, over the painted map
	visible = false


func show_for(t: Tower) -> void:
	tower = t
	_branch = t.branch
	var el := String(t.cdef.get("element", "neutre"))
	if t.branch != "":
		el = String(t.cdef["branches"][t.branch].get("element", el))
	# neutral (cream) read as a white circle: neutral towers use the theme gold
	color = UITheme.GOLD if el == "neutre" else UITheme.ELEMENT_COLORS.get(el, UITheme.GOLD).lerp(UITheme.GOLD, 0.2)
	position = t.position
	_open = 0.0
	visible = true


## Range of a tower not built yet, at the slot the player is placing it on.
func show_preview(at: Vector2, radius: float, col: Color) -> void:
	tower = null
	_preview_r = radius
	color = col
	position = at
	_open = 0.0
	visible = true


func hide_preview() -> void:
	if _preview_r > 0.0:
		_preview_r = 0.0
		if tower == null:
			visible = false


func hide_for(t: Tower) -> void:
	if tower == t:
		tower = null
		visible = false


func _process(delta: float) -> void:
	if not visible:
		return
	if tower == null or not is_instance_valid(tower):
		if _preview_r <= 0.0:
			visible = false
			return
		tower = null
	else:
		_preview_r = 0.0
		if tower.branch != _branch:
			show_for(tower)  # a path was chosen: its element colour, and the ring opens again
		position = tower.position
	_t += delta
	_open = minf(_open + delta / 0.22, 1.0)
	queue_redraw()


func _draw() -> void:
	if tower == null and _preview_r <= 0.0:
		return
	var ease := 1.0 - pow(1.0 - _open, 3.0)
	var r := (tower.range_px if tower else _preview_r) * (0.86 + 0.14 * ease)
	var a := ease
	draw_set_transform(Vector2.ZERO, 0.0, Vector2(1.0, Level.ISO_Y))
	# soft disc, denser toward the rim
	for i in 7:
		var k := float(i + 1) / 7.0
		draw_circle(Vector2.ZERO, r * k, Color(color, 0.03 * a * (0.3 + k)))
	# rim: wide glow + crisp line + inner hairline
	draw_arc(Vector2.ZERO, r - 5.0, 0.0, TAU, 128, Color(color, 0.28 * a), 14.0, true)
	draw_arc(Vector2.ZERO, r, 0.0, TAU, 128, Color(color.lightened(0.1), a), 4.0, true)
	draw_arc(Vector2.ZERO, r - 14.0, 0.0, TAU, 128, Color(color, 0.22 * a), 1.5, true)
	# slow rotating dashes just inside the rim
	var n := 36
	for i in n:
		var a0 := _t * 0.25 + TAU * i / n
		draw_arc(Vector2.ZERO, r - 24.0, a0, a0 + TAU / n * 0.45, 6, Color(color, 0.55 * a), 3.0, true)
	# four markers on the rim (diamonds), gently pulsing
	var pulse := 0.75 + 0.25 * sin(_t * 3.0)
	for i in 4:
		var ang := PI / 4.0 + PI / 2.0 * i
		var p := Vector2(cos(ang), sin(ang)) * r
		var s := 9.0 * pulse
		draw_colored_polygon(PackedVector2Array([p + Vector2(0, -s), p + Vector2(s, 0), p + Vector2(0, s), p + Vector2(-s, 0)]), Color(color.lightened(0.4), 0.9 * a))
	# the next level's range (EX-369): a white dashed rim, a faint band between the two
	if tower and upgrade_r > 0.0 and absf(upgrade_r - tower.range_px) > 1.0:
		var r2 := upgrade_r * (0.86 + 0.14 * ease)
		draw_arc(Vector2.ZERO, (r + r2) / 2.0, 0.0, TAU, 128, Color(1, 1, 1, 0.07 * a), absf(r2 - r), true)
		var m := 72
		for i in m:
			var a1 := -_t * 0.3 + TAU * i / m
			draw_arc(Vector2.ZERO, r2, a1, a1 + TAU / m * 0.55, 6, Color(1, 1, 1, 0.85 * a), 3.0, true)
	draw_set_transform(Vector2.ZERO)
