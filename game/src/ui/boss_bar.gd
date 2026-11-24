class_name BossBar
extends Control
## Boss health: a capsule with the boss's round portrait, its name, a gradient gauge with a white
## damage trail that catches up, and the remaining percentage.

const W := 1100.0
const H := 34.0

var boss: Enemy
var _shown := 1.0   ## eased health ratio (gauge)
var _trail := 1.0   ## delayed ratio (white trail)
var _hold := 0.0
var _name: Label
var _pct: Label
var _desc: Label
var _portrait: TextureRect


func setup(e: Enemy) -> void:
	boss = e
	_shown = 1.0
	_trail = 1.0
	_name.text = String(e.def.get("display_name", e.def["name"]))
	_desc.text = String(e.def.get("desc", ""))
	_desc.visible = _desc.text != ""
	var icon := "res://assets/gen/icons/big/%d.png" % int(e.def.get("gfx", 0))
	_portrait.texture = load(icon) if ResourceLoader.exists(icon) else null
	visible = true
	modulate.a = 0.0
	position.y -= 30
	var tw := create_tween().set_parallel(true)
	tw.tween_property(self, "modulate:a", 1.0, 0.3)
	tw.tween_property(self, "position:y", position.y + 30, 0.4).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	get_tree().create_timer(8.0, false).timeout.connect(func(): if is_instance_valid(_desc): _desc.visible = false)


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	custom_minimum_size = Vector2(W + 120, 150)
	_portrait = TextureRect.new()
	_portrait.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_portrait.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_portrait.position = Vector2(4, 4)
	_portrait.size = Vector2(96, 96)
	add_child(_portrait)
	_name = UITheme.outlined("", 34, UITheme.GOLD)
	_name.position = Vector2(118, 0)
	add_child(_name)
	_pct = UITheme.outlined("", 22)
	_pct.position = Vector2(118 + W - 80, 6)
	add_child(_pct)
	_desc = UITheme.outlined("", 20)
	_desc.position = Vector2(118, 96)
	_desc.custom_minimum_size.x = W
	_desc.autowrap_mode = TextServer.AUTOWRAP_WORD
	add_child(_desc)


func _process(delta: float) -> void:
	if boss == null:
		return
	var ratio := clampf(boss.hp / boss.max_hp, 0.0, 1.0) if is_instance_valid(boss) and boss.alive else 0.0
	_shown = move_toward(_shown, ratio, delta * 1.6)
	if _trail > _shown:
		_hold -= delta
		if _hold <= 0.0:
			_trail = move_toward(_trail, _shown, delta * 0.5)
	if ratio < _shown - 0.001:
		_hold = 0.5
	_trail = maxf(_trail, _shown)
	_pct.text = "%d %%" % roundi(ratio * 100.0)
	queue_redraw()
	if ratio <= 0.0 and modulate.a > 0.99:
		var tw := create_tween()
		tw.tween_interval(1.0)
		tw.tween_property(self, "modulate:a", 0.0, 0.5)
		tw.tween_callback(func(): visible = false)
		boss = null


func _draw() -> void:
	# portrait medallion
	draw_circle(Vector2(52, 52), 54, Color(0.08, 0.06, 0.04, 0.9))
	draw_arc(Vector2(52, 52), 54, 0.0, TAU, 64, UITheme.RIM_LIGHT, 3.0, true)
	draw_arc(Vector2(52, 52), 47, 0.0, TAU, 64, Color(UITheme.RIM, 0.6), 1.5, true)
	# capsule gauge
	var x0 := 118.0
	var y0 := 52.0
	var track := Rect2(x0, y0, W, H)
	_capsule(track.grow(4.0), Color(0.06, 0.05, 0.04, 0.92))
	_capsule(track.grow(4.0), UITheme.RIM, false)
	_capsule(track, Color("2b1612"))
	if _trail > 0.0:
		_capsule(Rect2(x0, y0, W * _trail, H), Color(1, 0.92, 0.85, 0.85))
	if _shown > 0.0:
		var fill := Rect2(x0, y0, W * _shown, H)
		_capsule(fill, Color("b5241b"))
		_capsule(Rect2(fill.position, Vector2(fill.size.x, H * 0.48)), Color("ff6a4a", 0.55))
	# segments every 10 %
	for i in range(1, 10):
		var x := x0 + W * i / 10.0
		draw_line(Vector2(x, y0 + 4), Vector2(x, y0 + H - 4), Color(0, 0, 0, 0.25), 2.0)


func _capsule(r: Rect2, c: Color, filled := true) -> void:
	if r.size.x <= 0.0:
		return
	var rad := minf(r.size.y / 2.0, r.size.x / 2.0)
	var sb := StyleBoxFlat.new()
	sb.set_corner_radius_all(int(rad))
	sb.anti_aliasing = true
	if filled:
		sb.bg_color = c
	else:
		sb.draw_center = false
		sb.border_color = c
		sb.set_border_width_all(2)
	draw_style_box(sb, r)
