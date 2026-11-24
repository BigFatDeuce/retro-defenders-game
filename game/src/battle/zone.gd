class_name Zone
extends Node2D
## A ground effect on the road: Féca glyph (coloured cells, as the client draws them),
## Sadida poison wind, or a Sram trap that triggers on contact.

var level: Level
var spell: Dictionary
var source: Node
var kind := "glyph"  ## "glyph" | "trap"
var radius := 100.0
var until := 0.0
var tick := 0.5
var color := Color.ORANGE
var dmg_mult := 1.0
var _tick_t := 0.0
var _cells: PackedVector2Array
var _pulse := 0.0

## Isometric cell of the Dofus grid at the 1440p layout scale (53x27 px client cell x 2.4).
const CELL := Vector2(127.2, 64.8)


func setup(p_level: Level, p_spell: Dictionary, p_source: Node, pos: Vector2, p_kind: String) -> void:
	level = p_level
	spell = p_spell
	source = p_source
	kind = p_kind
	position = pos
	radius = float(spell.get("radius", 100))
	color = Color(String(spell.get("color", "#ff8030")))
	if UITheme.colorblind:  # the element's colour of the colour-blind palette (EX-368)
		color = UITheme.ELEMENT_COLORS.get(String(spell.get("el", "neutre")), color)
	tick = float(spell.get("tick", 0.5))
	until = level.time + (float(spell.get("dur", 4)) if kind == "glyph" else 60.0)
	z_index = -1
	_build_cells()


func _build_cells() -> void:
	# Glyphs in Dofus colour whole cells; reproduce that with the isometric grid.
	var n := int(ceil(radius / CELL.y)) + 1
	for gy in range(-n * 2, n * 2 + 1):
		for gx in range(-n, n + 1):
			var c := Vector2(gx * CELL.x + (CELL.x * 0.5 if gy % 2 != 0 else 0.0), gy * CELL.y * 0.5)
			var d := Vector2(c.x / CELL.x, c.y / CELL.y) * CELL.y
			if d.length() <= radius * 0.62:
				_cells.append(c)


func _physics_process(delta: float) -> void:
	if level.time >= until:
		queue_free()
		return
	_pulse += delta
	queue_redraw()
	if kind == "trap":
		for e in level.enemies_in_radius(position, radius * 0.45):
			_trigger()
			return
		return
	_tick_t -= delta
	if _tick_t <= 0.0:
		_tick_t = tick
		for e in level.enemies_in_radius(position, radius):
			var dmg := Combat.roll(spell.get("dmg", [0, 0])) * dmg_mult * tick / 0.5
			if dmg > 0.0:
				e.take_damage(dmg, String(spell.get("el", "neutre")), source, false)
			e.apply_effects(spell.get("effects", []), source, String(spell.get("el", "neutre")))


func _trigger() -> void:
	level.apply_spell_area({"spell": spell, "source": source, "dmg_mult": dmg_mult}, position)
	level.play_spell(level.catalog_entry(int(spell.get("dofus", 0))), position, null, position, Callable())
	Audio.sfx("explosion", -2.0)
	queue_free()


func _draw() -> void:
	var a := 0.32 + 0.08 * sin(_pulse * 4.0)
	if kind == "trap":
		a = 0.55
	var half := CELL * 0.5
	for c in _cells:
		var pts := PackedVector2Array([c + Vector2(0, -half.y), c + Vector2(half.x, 0), c + Vector2(0, half.y), c + Vector2(-half.x, 0)])
		draw_colored_polygon(pts, Color(color, a))
		pts.append(pts[0])
		draw_polyline(pts, Color(color.lightened(0.3), a + 0.2), 2.0)
