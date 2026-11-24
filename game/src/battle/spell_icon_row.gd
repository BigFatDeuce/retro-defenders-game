class_name SpellIconRow
extends Node2D
## A row of spell icons over a character (EX-192, EX-198), centred on x = 0, top at y = 0: dark plate,
## the client icon as a real Sprite2D (icons drawn by hand with draw_texture_rect sometimes came out as
## plain white squares under the Compatibility renderer), and on top a clock sweep for the cooldown or a
## golden frame when the spell is ready.

const ICON := 39.0   ## icon size (×1.5)
const GAP := 6.0

var _icons: Array = []    ## Texture2D | null
var _ratios: Array = []   ## remaining share of each cooldown (0 = ready)
var _sprites: Array[Sprite2D] = []
var _top: Node2D          ## clock sweeps and frames, drawn over the sprites


func _init() -> void:
	_top = Node2D.new()
	_top.z_index = 1
	_top.draw.connect(_draw_top)
	add_child(_top)


func set_spells(icons: Array, ratios: Array) -> void:
	if icons != _icons:
		_icons = icons.duplicate()
		for s in _sprites:
			s.queue_free()
		_sprites.clear()
		for i in _icons.size():
			var sp := Sprite2D.new()
			var tex: Texture2D = _icons[i]
			sp.texture = tex
			if tex:
				sp.scale = Vector2.ONE * (ICON - 6.0) / maxf(tex.get_width(), tex.get_height())
			sp.position = _rect(i).get_center()
			add_child(sp)
			move_child(sp, 0)
			_sprites.append(sp)
	_ratios = ratios.duplicate()
	queue_redraw()
	_top.queue_redraw()


func _rect(i: int) -> Rect2:
	var w := _icons.size() * ICON + (_icons.size() - 1) * GAP
	return Rect2(Vector2(-w / 2.0 + i * (ICON + GAP), 0.0), Vector2(ICON, ICON))


func _draw() -> void:
	for i in _icons.size():
		draw_rect(_rect(i), Color(0.08, 0.06, 0.04, 0.85))


func _draw_top() -> void:
	for i in _icons.size():
		var r := _rect(i)
		var k: float = _ratios[i] if i < _ratios.size() else 0.0
		if k > 0.0:
			_draw_clock(r.grow(-2), k)
		else:
			_top.draw_rect(r, Color(1.0, 0.85, 0.4, 0.85), false, 2.0)


## Clock sweep: the dark sector is the time left; it shrinks clockwise from 12 o'clock, a golden hand on its edge.
func _draw_clock(r: Rect2, k: float) -> void:
	var c := r.get_center()
	var half := r.size.x / 2.0
	var a_hand := -PI / 2.0 + TAU * (1.0 - k)
	var pts := PackedVector2Array([c])
	var steps := maxi(4, int(48 * k))
	for i in steps + 1:
		var a := lerpf(a_hand, -PI / 2.0 + TAU, float(i) / steps)
		var d := Vector2(cos(a), sin(a))
		pts.append(c + d * half / maxf(absf(d.x), absf(d.y)))  # onto the square's edge
	_top.draw_colored_polygon(pts, Color(0, 0, 0, 0.62))
	var hd := Vector2(cos(a_hand), sin(a_hand))
	_top.draw_line(c, c + hd * half / maxf(absf(hd.x), absf(hd.y)), Color(1.0, 0.85, 0.4, 0.95), 2.0, true)
	_top.draw_line(c, c + Vector2(0, -half), Color(1.0, 0.85, 0.4, 0.35), 1.0, true)
