class_name FieldVeil
extends Node2D
## Where monsters cannot be hit (EX-212): outside the battlefield the scenery sits under a soft dark mist that
## fades in over ~140 px from the field's edge (no hard line, EX-200), with slow drifting wisps; inside, nothing.

var level: Level
var _t := 0.0
const FADE := 110.0
const STEPS := 14


func _init(p_level: Level) -> void:
	level = p_level
	z_index = -50  # over the painted ground, under the scenery objects and the monsters


func _process(delta: float) -> void:
	_t += delta
	queue_redraw()


func _draw() -> void:
	var f := Rect2(Vector2(-40, -40), level.field + Vector2(80, 80))
	var big := f.grow(4000.0)
	var col := Color(0.05, 0.06, 0.12)
	# solid veil beyond the fade band
	var outer := f.grow(FADE)
	_frame(big, outer, Color(col, 0.6))
	# fade band: nested frames, darker outward
	for i in STEPS:
		var a := f.grow(FADE * float(i) / STEPS)
		var b := f.grow(FADE * float(i + 1) / STEPS)
		_frame(b, a, Color(col, 0.6 * pow((float(i) + 0.5) / STEPS, 1.4)))
	# a few slow mist wisps along the edge
	for i in 24:
		var u := fposmod(float(i) / 24.0 + _t * 0.004 * (1.0 if i % 2 == 0 else -1.0), 1.0)
		var p := _perimeter(f.grow(FADE * 0.5), u)
		var r := 60.0 + 30.0 * sin(_t * 0.5 + i)
		draw_circle(p, r, Color(0.75, 0.8, 0.95, 0.035))


## Fills `o` minus `i` with four rectangles.
func _frame(o: Rect2, i: Rect2, c: Color) -> void:
	draw_rect(Rect2(o.position, Vector2(o.size.x, i.position.y - o.position.y)), c)
	draw_rect(Rect2(Vector2(o.position.x, i.end.y), Vector2(o.size.x, o.end.y - i.end.y)), c)
	draw_rect(Rect2(Vector2(o.position.x, i.position.y), Vector2(i.position.x - o.position.x, i.size.y)), c)
	draw_rect(Rect2(Vector2(i.end.x, i.position.y), Vector2(o.end.x - i.end.x, i.size.y)), c)


func _perimeter(r: Rect2, u: float) -> Vector2:
	var per := 2.0 * (r.size.x + r.size.y)
	var d := u * per
	if d < r.size.x:
		return r.position + Vector2(d, 0)
	d -= r.size.x
	if d < r.size.y:
		return Vector2(r.end.x, r.position.y + d)
	d -= r.size.y
	if d < r.size.x:
		return Vector2(r.end.x - d, r.end.y)
	return Vector2(r.position.x, r.end.y - (d - r.size.x))
