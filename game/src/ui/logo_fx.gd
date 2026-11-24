class_name LogoFx
extends Control
## Life around the title logo (EX-142): golden glints rising like Dofus sparkles, a few leaves and
## kamas tumbling around it, and a slow light sweep. Drawn behind/over the logo in its own rect.

const KAMA := "res://assets/gen/ui/skin/KamaSymbol.png"

var _t := 0.0
var _motes: Array = []   ## [pos, vel, life, max, size]
var _kamas: Array = []   ## [pos, vel, rot, spin, life]
var _kama_tex: Texture2D
var _spawn := 0.0


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	if ResourceLoader.exists(KAMA):
		_kama_tex = load(KAMA)


func _process(delta: float) -> void:
	_t += delta
	_spawn -= delta
	if _spawn <= 0.0:
		_spawn = 0.06
		var x := randf_range(size.x * 0.15, size.x * 0.85)
		var y := randf_range(size.y * 0.35, size.y * 0.9)
		_motes.append([Vector2(x, y), Vector2(randf_range(-12, 12), randf_range(-60, -25)), 0.0, randf_range(1.6, 3.2), randf_range(2.0, 5.0)])
		if randf() < 0.05 and _kama_tex and _kamas.size() < 4:
			_kamas.append([Vector2(randf_range(size.x * 0.2, size.x * 0.8), -30.0), Vector2(randf_range(-40, 40), randf_range(60, 110)),
				randf() * TAU, randf_range(-3, 3), 0.0])
	for m in _motes:
		m[2] += delta
		m[0] += m[1] * delta
	_motes = _motes.filter(func(m): return m[2] < m[3])
	for k in _kamas:
		k[4] += delta
		k[1].y += 140.0 * delta
		k[0] += k[1] * delta
		k[2] += k[3] * delta
	_kamas = _kamas.filter(func(k): return k[0].y < size.y + 40.0)
	queue_redraw()


func _draw() -> void:
	for m in _motes:
		var k: float = m[2] / m[3]
		var a := sin(k * PI)
		var p: Vector2 = m[0] + Vector2(sin(_t * 2.0 + m[4]) * 6.0, 0.0)
		draw_circle(p, m[4] * 2.6, Color(1.0, 0.85, 0.35, 0.12 * a))
		draw_circle(p, m[4], Color(1.0, 0.95, 0.65, 0.85 * a))
		if m[4] > 4.0:  # the bigger ones twinkle as little stars
			var s: float = m[4] * 2.4 * a
			draw_line(p - Vector2(s, 0), p + Vector2(s, 0), Color(1, 1, 0.85, 0.6 * a), 1.5, true)
			draw_line(p - Vector2(0, s), p + Vector2(0, s), Color(1, 1, 0.85, 0.6 * a), 1.5, true)
	for k in _kamas:
		var flip := absf(cos(k[2]))  # coin spinning on itself
		draw_set_transform(k[0], 0.0, Vector2(maxf(flip, 0.15), 1.0))
		draw_texture_rect(_kama_tex, Rect2(-20, -20, 40, 40), false, Color(1, 1, 1, clampf(1.0 - k[4] * 0.4, 0.0, 1.0)))
	draw_set_transform(Vector2.ZERO)
