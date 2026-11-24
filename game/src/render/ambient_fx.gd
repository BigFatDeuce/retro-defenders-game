class_name AmbientFx
extends Node2D
## Life in the air over the battlefield (EX-117): drifting pollen motes, a few falling leaves and
## butterflies fluttering over the grass. Map "ambient": {"pollen": n, "leaves": n, "butterflies": n}.
## Drawn in battlefield space, above the actors; toggled by Settings.screen_fx["ambient"].
## Quality of the effects (EX-281, D103): all of it on high, half of the motes and butterflies on medium, none
## on low (it cost half a millisecond a frame, redrawn whole every frame).

var FIELD := Rect2(-120, -80, 2800, 1600)  ## battlefield + margin (set from the level in setup)
const WIND := Vector2(14, -3)
const LEAF_COLORS := [Color("8fc23a"), Color("d9a033"), Color("c8642a"), Color("b4cf4a")]
const WING_COLORS := [Color("fff6dc"), Color("ffd84a"), Color("ff9ac8"), Color("8ccaff")]

var level: Level
var _pollen: Array = []       ## [pos, phase, size]
var _leaves: Array = []       ## [pos, vel, rot, spin, color, life]
var _butterflies: Array = []  ## [pos, target, phase, color]
var _leaf_rate := 0.0
var _leaf_in := 2.0
var _t := 0.0


func setup(p_level: Level, cfg: Dictionary) -> void:
	level = p_level
	FIELD = Rect2(Vector2(-120, -80), p_level.field + Vector2(240, 160))
	z_index = 40
	for i in int(cfg.get("pollen", 0)):
		_pollen.append([Vector2(randf_range(FIELD.position.x, FIELD.end.x), randf_range(FIELD.position.y, FIELD.end.y)), randf() * TAU, randf_range(1.6, 3.4)])
	_leaf_rate = float(cfg.get("leaves", 0))
	for i in int(cfg.get("butterflies", 0)):
		var p := _meadow()
		_butterflies.append([p, _meadow(), randf() * TAU, WING_COLORS.pick_random()])


var _n_pollen := 0
var _n_butterflies := 0


func _process(delta: float) -> void:
	visible = Settings.screen_fx.get("ambient", true) and Settings.fx(1)
	if not visible:
		return
	var share := 1.0 if Settings.fx(2) else 0.5
	_n_pollen = int(_pollen.size() * share)
	_n_butterflies = int(ceil(_butterflies.size() * share))
	_t += delta
	for m in _pollen.slice(0, _n_pollen):
		var p: Vector2 = m[0]
		p += (WIND + Vector2(sin(_t * 0.7 + m[1]) * 10.0, cos(_t * 0.9 + m[1]) * 6.0)) * delta
		if p.x > FIELD.end.x:
			p.x = FIELD.position.x
		if p.y < FIELD.position.y:
			p.y = FIELD.end.y
		m[0] = p
	# leaves: one now and then, blown from the left, settling on the ground and fading
	if _leaf_rate > 0.0:
		_leaf_in -= delta
		if _leaf_in <= 0.0:
			_leaf_in = randf_range(8.0, 16.0) / _leaf_rate
			_leaves.append([Vector2(randf_range(-100, level.field.x - 360), -60), Vector2(randf_range(30, 60), randf_range(40, 70)), randf() * TAU,
				randf_range(-2.5, 2.5), LEAF_COLORS.pick_random(), randf_range(9.0, 16.0)])
	for l in _leaves:
		l[5] -= delta
		var v: Vector2 = l[1]
		l[0] += (v + Vector2(sin(_t * 2.0 + l[3]) * 40.0, 0.0)) * delta
		l[2] += l[3] * delta
	_leaves = _leaves.filter(func(l): return l[5] > 0.0 and FIELD.has_point(l[0]))
	for b in _butterflies.slice(0, _n_butterflies):
		var p: Vector2 = b[0]
		var to: Vector2 = b[1] - p
		if to.length() < 20.0:
			b[1] = _meadow()
		else:
			p += to.normalized() * 70.0 * delta + Vector2(0, sin(_t * 5.0 + b[2]) * 30.0 * delta)
		b[0] = p
	queue_redraw()


func _draw() -> void:
	for m in _pollen.slice(0, _n_pollen):
		var a := 0.35 + 0.35 * sin(_t * 2.2 + m[1] * 3.0)
		draw_circle(m[0], m[2] * 2.6, Color(1.0, 0.97, 0.75, a * 0.18))
		draw_circle(m[0], m[2], Color(1.0, 0.98, 0.82, a))
	for l in _leaves:
		var fade := clampf(l[5] / 2.0, 0.0, 1.0)
		draw_set_transform(l[0], l[2], Vector2(1.0, 0.55 + 0.45 * absf(sin(_t * 3.0 + l[3]))))
		var c: Color = l[4]
		draw_colored_polygon(PackedVector2Array([Vector2(-9, 0), Vector2(-3, -4), Vector2(9, 0), Vector2(-3, 4)]), Color(c, 0.9 * fade))
		draw_line(Vector2(-9, 0), Vector2(9, 0), Color(c.darkened(0.35), 0.8 * fade), 1.2, true)
	draw_set_transform(Vector2.ZERO)
	for b in _butterflies.slice(0, _n_butterflies):
		var p: Vector2 = b[0]
		var flap := absf(sin(_t * 16.0 + b[2]))
		var c: Color = b[3]
		draw_circle(p + Vector2(0, 26), 4.0, Color(0, 0, 0, 0.12))  # tiny shadow on the grass
		for side in [-1.0, 1.0]:
			draw_set_transform(p, 0.0, Vector2(side * (0.25 + 0.75 * flap), 1.0))
			draw_colored_polygon(PackedVector2Array([Vector2(0, 0), Vector2(9, -8), Vector2(11, -1), Vector2(6, 5)]), c)
			draw_colored_polygon(PackedVector2Array([Vector2(0, 0), Vector2(6, 4), Vector2(5, 9)]), c.darkened(0.15))
		draw_set_transform(Vector2.ZERO)
		draw_line(p + Vector2(0, -3), p + Vector2(0, 5), Color(0.2, 0.15, 0.1), 1.6, true)


func _meadow() -> Vector2:
	for i in 30:
		var p := Vector2(randf_range(150, level.field.x - 160), randf_range(200, level.field.y - 140))
		var ok := true
		for pid in level.paths:
			var pl: PathLine = level.paths[pid]
			if pl.point_at(pl.closest_offset(p)).distance_to(p) < 90.0:
				ok = false
				break
		if ok:
			return p
	return Vector2(randf_range(150, level.field.x - 160), randf_range(200, level.field.y - 140))
