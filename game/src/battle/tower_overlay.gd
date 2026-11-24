class_name TowerOverlay
extends Node2D
## Drawn with each tower (EX-179, EX-181):
## - under its feet, an aura that grows with its level: a faint ring at level 2, a glow at level 3, the
##   element's colour on a chosen path, rotating runes and rising motes at level 5;
## - over its head (under the equipped item), its spells as icons; a clock hand sweeps a dark sector
##   away while the spell recharges (EX-192), always shown, selected or not.
## Cost (EX-281, D103): the aura's shapes are drawn once per level or path; what moves (the turning arcs and
## runes, the ring's pulse) moves as node properties, which costs nothing to redraw. Only the motes are drawn
## every frame, and only on the highest quality. Was 1.3 ms a frame for seven towers.

var tower: Tower
var _t := 0.0
var _motes: Array = []  ## [pos, life]
var _row: SpellIconRow
var _iso: Node2D        ## the ground's ellipse: everything under it is drawn round and squashed by it
var _glow: Node2D
var _ring: Node2D
var _arcs: Node2D
var _runes: Node2D
var _mote_layer: Node2D
var _shown := ""        ## level, path and quality the shapes were drawn for
var _ring_alpha := 1.0
var _spell_keys: Array = []
var _spell_ratios: Array = []
var _spell_t := 0.0


func _init(t: Tower) -> void:
	tower = t
	z_index = 0
	_iso = Node2D.new()
	_iso.position = Vector2(0, 4)
	_iso.scale = Vector2(1.0, 0.45)
	add_child(_iso)
	for n in ["_glow", "_ring", "_arcs", "_runes"]:
		var node := Node2D.new()
		node.draw.connect(Callable(self, "_draw" + n).bind(node))
		_iso.add_child(node)
		set(n, node)
	_mote_layer = Node2D.new()
	_mote_layer.draw.connect(_draw_motes)
	add_child(_mote_layer)
	_row = SpellIconRow.new()
	_row.z_index = 5
	add_child(_row)


func _process(delta: float) -> void:
	_t += delta
	var key := "%d|%s|%d" % [tower.lvl, tower.branch, Settings.quality]
	if key != _shown:
		_shown = key
		for n in [_glow, _ring, _arcs, _runes]:
			n.queue_redraw()
	var lvl := tower.lvl
	var moving := Settings.fx(1)
	_arcs.visible = lvl >= 3
	_runes.visible = lvl >= 4
	if moving:
		_arcs.rotation = _t * 0.6
		_runes.rotation = -_t * 0.8
		_ring.modulate.a = (0.18 + 0.08 * lvl + 0.08 * (0.5 + 0.5 * sin(_t * 2.0))) / maxf(_ring_alpha, 0.01)
	if lvl >= 4 and Settings.fx(2):
		if randf() < delta * 6.0:
			_motes.append([Vector2(randf_range(-50, 50), randf_range(-10, 10)), 0.0])
	if not _motes.is_empty():
		for m in _motes:
			m[1] += delta
			m[0] += Vector2(0, -40.0 * delta)
		_motes = _motes.filter(func(m): return m[1] < 1.4)
		_mote_layer.queue_redraw()
	elif _mote_layer.visible:
		_mote_layer.queue_redraw()
	_mote_layer.visible = not _motes.is_empty()
	_spell_t -= delta
	if _spell_t <= 0.0:
		_spell_t = 1.0 / 30.0  # the clock hands turn at 30 frames a second, which is plenty
		_update_spells()


func _color() -> Color:
	var el := String(tower.cdef.get("element", "neutre"))
	if tower.branch != "":
		el = String(tower.cdef["branches"][tower.branch].get("element", el))
	return UITheme.GOLD if el == "neutre" else UITheme.ELEMENT_COLORS.get(el, UITheme.GOLD)


func _radius() -> float:
	return 50.0 + 8.0 * tower.lvl


func _draw_glow(n: Node2D) -> void:
	var lvl := tower.lvl
	if lvl < 2:
		return
	var col := _color()
	var r := _radius()
	for i in 4:
		var k := float(i + 1) / 4.0
		n.draw_circle(Vector2.ZERO, r * k, Color(col, (0.025 + 0.02 * lvl) * (1.2 - k)))


func _draw_ring(n: Node2D) -> void:
	var lvl := tower.lvl
	if lvl <= 0:
		return
	_ring_alpha = 0.18 + 0.08 * lvl + 0.08  # drawn at the pulse's peak, the node's alpha does the rest
	n.modulate.a = (0.18 + 0.08 * lvl + 0.04) / _ring_alpha
	n.draw_arc(Vector2.ZERO, _radius(), 0.0, TAU, 64, Color(_color(), _ring_alpha), 2.0 + 0.6 * lvl, Settings.fx(1))


func _draw_arcs(n: Node2D) -> void:
	var col := _color()
	var r := _radius() + 10.0
	for i in 3:
		var a0 := TAU * i / 3.0
		n.draw_arc(Vector2.ZERO, r, a0, a0 + 0.8, 16, Color(col.lightened(0.3), 0.55), 3.0, Settings.fx(1))


func _draw_runes(n: Node2D) -> void:
	var col := _color()
	var r := _radius() - 6.0
	for i in 6:
		var a := TAU * i / 6.0
		var p := Vector2(cos(a), sin(a)) * r
		var s := 6.0
		n.draw_colored_polygon(PackedVector2Array([p + Vector2(0, -s), p + Vector2(s, 0), p + Vector2(0, s), p + Vector2(-s, 0)]), Color(col.lightened(0.4), 0.8))


func _draw_motes() -> void:
	var col := _color()
	for m in _motes:
		var k2: float = m[1] / 1.4
		_mote_layer.draw_circle(m[0], 3.0 * (1.0 - k2) + 1.0, Color(col.lightened(0.5), 0.8 * (1.0 - k2)))


## The spell row is only touched when what it shows changes: other spells (level, path, item) or a clock
## hand that moved by a visible step.
func _update_spells() -> void:
	_row.position.y = ITEM_SPELLS_Y if tower.item != "" else SPELLS_Y
	var keys := tower.shown_spells()
	var ratios: Array = []
	for key in keys:
		ratios.append(snappedf(tower.spell_cooldown_ratio(key), 1.0 / 96.0))
	if keys == _spell_keys and ratios == _spell_ratios:
		return
	_spell_ratios = ratios
	var icons: Array = []
	if keys != _spell_keys:
		_spell_keys = keys.duplicate()
	for key in keys:
		icons.append(DB.spell_icon(key))
	_row.set_spells(icons, ratios)


const SPELLS_Y := -178.0    ## top of the spell row
const ITEM_SPELLS_Y := -190.0
const ITEM_Y := -232.0      ## centre of the equipped item's icon (66 px)
