class_name StarIcon
extends Control
## A drawn five-pointed star (EX-176): golden gradient, darker rim, glossy highlight, slow twinkle; an
## empty star is a dim outline. burst() throws sparks and a ring around it (star bought, rank gained).
## Filled polygons are not antialiased: each shape gets an antialiased outline of its own colour so the
## edges stay smooth at any size (EX-195).

var filled := true
var twinkle := true
var label := ""            ## text drawn in the middle (a cost)
var _t := randf() * 10.0
var _sparks: Array = []    ## [pos, vel, life]
var _ring := -1.0


static func make(size_px: float, p_filled := true, p_label := "") -> StarIcon:
	var s := StarIcon.new()
	s.custom_minimum_size = Vector2(size_px, size_px)
	s.size = s.custom_minimum_size
	s.filled = p_filled
	s.label = p_label
	s.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return s


func _process(delta: float) -> void:
	_t += delta
	for p in _sparks:
		p[2] += delta
		p[0] += p[1] * delta
		p[1] *= 0.92
	_sparks = _sparks.filter(func(p): return p[2] < 0.8)
	if _ring >= 0.0:
		_ring += delta / 0.5
		if _ring > 1.0:
			_ring = -1.0
	queue_redraw()


func burst() -> void:
	var c := size / 2.0
	for i in 22:
		var a := randf() * TAU
		_sparks.append([c, Vector2(cos(a), sin(a)) * randf_range(120, 320), 0.0])
	_ring = 0.0
	pivot_offset = size / 2.0
	scale = Vector2.ONE * 1.5
	var tw := create_tween()
	tw.tween_property(self, "scale", Vector2.ONE, 0.45).set_trans(Tween.TRANS_ELASTIC).set_ease(Tween.EASE_OUT)


func _star(c: Vector2, r_out: float, r_in: float, rot: float) -> PackedVector2Array:
	var pts := PackedVector2Array()
	for i in 10:
		var a := rot - PI / 2.0 + TAU * i / 10.0
		var r := r_out if i % 2 == 0 else r_in
		pts.append(c + Vector2(cos(a), sin(a)) * r)
	return pts


func _smooth(pts: PackedVector2Array, col: Color, w: float) -> void:
	var closed := pts.duplicate()
	closed.append(pts[0])
	draw_polyline(closed, col, w, true)


func _draw() -> void:
	var c := size / 2.0
	var r := minf(size.x, size.y) * 0.46
	var rot := sin(_t * 0.8) * 0.06 if twinkle else 0.0
	if filled:
		draw_circle(c, r * 1.05, Color(1.0, 0.8, 0.25, 0.12 + 0.06 * sin(_t * 2.0)))
		var outer := _star(c, r, r * 0.45, rot)
		draw_colored_polygon(outer, Color("b86a10"))
		_smooth(outer, Color("b86a10"), 1.6)
		var inner := _star(c + Vector2(0, -r * 0.03), r * 0.86, r * 0.39, rot)
		var cols := PackedColorArray()
		for i in inner.size():
			var k: float = clampf((inner[i].y - (c.y - r)) / (2.0 * r), 0.0, 1.0)
			cols.append(Color("fff3a0").lerp(Color("f2a01e"), k))
		draw_polygon(inner, cols)
		_smooth(inner, Color("f6b83a"), 1.2)
		# glossy highlight on the upper left branch, and a twinkle cross
		var gloss := _star(c + Vector2(-r * 0.12, -r * 0.18), r * 0.32, r * 0.14, rot)
		draw_colored_polygon(gloss, Color(1, 1, 1, 0.35))
		_smooth(gloss, Color(1, 1, 1, 0.2), 1.0)
		if twinkle:
			var tw := maxf(0.0, sin(_t * 1.7)) * r * 0.5
			var p := c + Vector2(r * 0.42, -r * 0.48)
			draw_line(p - Vector2(tw, 0), p + Vector2(tw, 0), Color(1, 1, 1, 0.8), 2.0, true)
			draw_line(p - Vector2(0, tw), p + Vector2(0, tw), Color(1, 1, 1, 0.8), 2.0, true)
	else:
		var o := _star(c, r, r * 0.45, 0.0)
		o.append(o[0])
		draw_polyline(o, Color(1, 1, 1, 0.3), 2.0, true)
	if label != "":
		var font := UITheme.title_font(700)
		var fs := int(r * 0.85)
		var sz := font.get_string_size(label, HORIZONTAL_ALIGNMENT_LEFT, -1, fs)
		var at := c + Vector2(-sz.x / 2.0, fs * 0.36)
		draw_string_outline(font, at, label, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, 6, Color(0.4, 0.18, 0.0))
		draw_string(font, at, label, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, Color.WHITE)
	if _ring >= 0.0:
		draw_arc(c, r * (1.0 + 1.6 * _ring), 0.0, TAU, 48, Color(1.0, 0.85, 0.35, 1.0 - _ring), 4.0, true)
	for p in _sparks:
		var k2: float = p[2] / 0.8
		draw_circle(p[0], 4.0 * (1.0 - k2) + 1.0, Color(1.0, 0.9, 0.4, 1.0 - k2))
