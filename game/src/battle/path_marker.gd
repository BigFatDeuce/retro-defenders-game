class_name PathMarker
extends Node2D
## Subtle ground markers drawn on the road: at an entry, chevrons gliding along the path in the walking
## direction (brighter, warmer and faster when the next wave is close: `alert`); at the exit, a soft
## pulsing iso ring where the monsters leave with the player's lives.

const CHEVRONS := 4
const SPAN := 260.0  ## road length covered by the entry chevrons

var path: PathLine
var exit := false
var alert := 0.0  ## 0..1, eased toward `alert_target`
var alert_target := 0.0
var _t := 0.0
## Before the first wave both ends stand out clearly, whatever the map's colours (EX-316): a bright ring
## with a dark outline and a labelled tag; they fade back to the subtle markers once the battle starts.
var prelude := 1.0
var _tag: PanelContainer
var _s0 := 0.0  ## path offset where the road enters (or leaves) the battlefield


var _field := Rect2(0, 0, 2560, 1440)  ## battlefield; roads run on into the painted margin


func _init(p_path: PathLine, p_exit: bool, p_field := Vector2(2560, 1440)) -> void:
	path = p_path
	exit = p_exit
	z_index = -50  # on the ground: above the painted map, under slots and actors
	_field = Rect2(Vector2.ZERO, p_field)
	_s0 = _edge_offset()
	position = path.point_at(_s0)


func _ready() -> void:
	_tag = PanelContainer.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.08, 0.06, 0.05, 0.86)
	sb.border_color = Color("ff5a44") if exit else Color("ffb347")
	sb.set_border_width_all(3)
	sb.set_corner_radius_all(14)
	sb.content_margin_left = 16
	sb.content_margin_right = 16
	sb.content_margin_top = 6
	sb.content_margin_bottom = 6
	_tag.add_theme_stylebox_override("panel", sb)
	_tag.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var l := UITheme.outlined(I18n.t("♥ Sortie : une vie perdue par monstre") if exit else I18n.t("» Les monstres arrivent ici"), 26,
		Color("ffb0a0") if exit else Color("ffd27a"))
	_tag.add_child(l)
	_tag.z_as_relative = false
	_tag.z_index = 100  # above the decor and the actors
	add_child(_tag)
	_tag.reset_size()
	# above the marker, kept inside the battlefield (entries and exits sit on its edges)
	var want := position + Vector2(-_tag.size.x / 2.0, -130.0)
	want.x = clampf(want.x, _field.position.x + 20.0, _field.end.x - _tag.size.x - 20.0)
	want.y = clampf(want.y, _field.position.y + 110.0, _field.end.y - _tag.size.y - 140.0)
	_tag.position = want - position


## Keeps the tag inside what the camera shows right now (the battlefield is often wider than the
## screen): clear of the top bar and of the bottom panels, with a slow bob that draws the eye.
func _place_tag() -> void:
	var ct := get_viewport().get_canvas_transform()
	var z := ct.get_scale().x
	var view := ct.affine_inverse() * get_viewport().get_visible_rect()
	var want := position + Vector2(-_tag.size.x / 2.0, -130.0)
	var margin_x := 24.0 / z
	want.x = clampf(want.x, view.position.x + margin_x, maxf(view.position.x + margin_x, view.end.x - _tag.size.x - margin_x))
	want.y = clampf(want.y, view.position.y + 130.0 / z, maxf(view.position.y + 130.0 / z, view.end.y - _tag.size.y - 260.0 / z))
	want.y += sin(_t * 2.4) * 5.0
	_tag.position = want - position


## First (entry) or last (exit) path offset inside the battlefield.
func _edge_offset() -> float:
	var step := 8.0
	if exit:
		var s := path.length
		while s > 0.0 and not _field.grow(-30).has_point(path.point_at(s)):
			s -= step
		return maxf(s - 90.0, 0.0)  # fully on screen, not half cut by the window edge
	var s2 := 0.0
	while s2 < path.length and not _field.grow(-30).has_point(path.point_at(s2)):
		s2 += step
	return s2


func _process(delta: float) -> void:
	_t += delta * (1.0 + alert * 1.5)
	alert = move_toward(alert, alert_target, delta * 2.0)
	var lv := get_parent() as Level
	prelude = move_toward(prelude, 1.0 if lv and lv.wave_index < 0 and not lv.finished else 0.0, delta * 1.5)
	if _tag:
		_tag.visible = prelude > 0.01
		_tag.modulate.a = prelude
		if _tag.visible:
			_place_tag()
	queue_redraw()


func _draw() -> void:
	if prelude > 0.01:
		_draw_prelude()
	if exit:
		_draw_exit()
	else:
		_draw_entry()


func _draw_entry() -> void:
	var col := Color("fff2d0").lerp(Color("ff8a4a"), alert)
	for i in CHEVRONS:
		var k := fposmod(_t * 0.35 + float(i) / CHEVRONS, 1.0)  # 0 → 1 along the span
		var s := _s0 + 40.0 + k * SPAN
		var p := path.point_at(s) - position
		var d := path.direction_at(s)
		var a := sin(k * PI) * (0.22 + 0.5 * alert)  # fade in and out along the span
		_chevron(p, d, Color(col, a), 26.0 + 6.0 * alert)


## A thick ring on the ground under a dark halo: readable on pale and on dark roads alike.
func _draw_prelude() -> void:
	var col := Color("ff5a44") if exit else Color("ffb347")
	var pulse := 0.5 + 0.5 * sin(_t * 3.0)
	draw_set_transform(Vector2.ZERO, 0.0, Vector2(1.0, 0.5))
	draw_circle(Vector2.ZERO, 96.0, Color(0, 0, 0, 0.22 * prelude))
	draw_circle(Vector2.ZERO, 96.0, Color(col, (0.14 + 0.08 * pulse) * prelude))
	draw_arc(Vector2.ZERO, 98.0, 0.0, TAU, 72, Color(0.05, 0.03, 0.02, 0.75 * prelude), 13.0, true)
	draw_arc(Vector2.ZERO, 98.0, 0.0, TAU, 72, Color(col, (0.8 + 0.2 * pulse) * prelude), 7.0, true)
	var k := fposmod(_t * 0.6, 1.0)
	draw_arc(Vector2.ZERO, 98.0 + 50.0 * k, 0.0, TAU, 72, Color(col, 0.6 * (1.0 - k) * prelude), 4.0, true)
	draw_set_transform(Vector2.ZERO)
	if not exit:
		# big arrows showing the way the monsters will walk
		for i in 3:
			var kk := fposmod(_t * 0.45 + float(i) / 3.0, 1.0)
			var s := _s0 + 60.0 + kk * 300.0
			var p := path.point_at(s) - position
			var d := path.direction_at(s)
			var a := sin(kk * PI) * prelude
			_chevron(p, d, Color(0.05, 0.03, 0.02, 0.7 * a), 46.0, 14.0)
			_chevron(p, d, Color(col, a), 46.0, 8.0)


func _chevron(p: Vector2, d: Vector2, c: Color, size: float, width := 6.0) -> void:
	var n := Vector2(-d.y, d.x)
	# iso flattening: the road is seen at ~30°, so the shape is squashed vertically
	var flat := Vector2(1.0, 0.55)
	var tip := p + d * size * 0.5 * flat
	var l := p - d * size * 0.3 * flat + n * size * 0.6 * flat
	var r := p - d * size * 0.3 * flat - n * size * 0.6 * flat
	draw_polyline(PackedVector2Array([l, tip, r]), c, width, true)


func _draw_exit() -> void:
	var pulse := 0.5 + 0.5 * sin(_t * 2.2)
	var col := Color("ff5a44")
	draw_set_transform(Vector2.ZERO, 0.0, Vector2(1.0, 0.5))
	draw_circle(Vector2.ZERO, 70.0, Color(col, 0.08 + 0.05 * pulse))
	for i in 2:
		var k := fposmod(_t * 0.4 + i * 0.5, 1.0)
		draw_arc(Vector2.ZERO, 30.0 + 60.0 * k, 0.0, TAU, 48, Color(col, 0.35 * (1.0 - k)), 3.0, true)
	draw_arc(Vector2.ZERO, 70.0, 0.0, TAU, 64, Color(col, 0.22 + 0.12 * pulse), 2.5, true)
	draw_set_transform(Vector2.ZERO)
