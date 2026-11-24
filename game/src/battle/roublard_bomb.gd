class_name RoublardBomb
extends Node2D
## A bomb of the secret Roublard (EX-417): thrown in an arc on the road ahead of the monsters, it sits there with
## its wick fizzing, blinks faster and faster, then blows up (Fire burns, Air throws back, Water slows). The
## Détonateur sets off every bomb at once, stronger, and joins the close ones with walls of fire.
## Drawn from game/assets/gen/roublard/bomb_<element>.png (tools/build/roublard_art.py).

const SIZE := 64.0      ## on-screen diameter of the ball
const ARM := 0.35       ## no blast during the throw's landing
const COLORS := {"feu": Color("ffb02e"), "air": Color("5ce8a8"), "eau": Color("70c4fa")}
const WICK_TIP := Vector2(0.57, 0.11)  ## the wick's tip in the image (roublard_art.WICK_TIP)
const BALL := 0.66                     ## the ball's width in the image (2 × roublard_art.BR)
const FEET := 0.91                     ## the ball's bottom in the image

var hero: Hero
var sp: Dictionary
var el := "feu"
var fuse := 2.2
var radius := 130.0
var born := 0.0
var exploded := false
var _tex: Texture2D
var _spr: Sprite2D
var _t := 0.0
var _landed := false


static func color_of(element: String) -> Color:
	return COLORS.get(element, Color("ffd34a"))


func setup(p_hero: Hero, p_sp: Dictionary, from: Vector2, to: Vector2) -> void:
	hero = p_hero
	sp = p_sp
	el = String(sp.get("el", "feu"))
	fuse = float(sp.get("fuse", 2.2))
	radius = float(sp.get("radius", 130))
	position = to
	z_index = 0  # sorted with the units
	var path := "res://assets/gen/roublard/bomb_%s.png" % el
	_tex = load(path) if ResourceLoader.exists(path) else null
	_spr = Sprite2D.new()
	_spr.texture = _tex
	if _tex:
		_spr.scale = Vector2.ONE * SIZE / (float(_tex.get_width()) * BALL)
	_spr.offset = Vector2(0, -float(_tex.get_height()) * (FEET - 0.5)) if _tex else Vector2.ZERO  # stands on the ground
	add_child(_spr)
	born = hero.level.time
	# the throw: an arc from the Roublard's hand, a little spin, a bounce on landing
	var start := from - to
	_spr.position = start
	var tw := create_tween()
	tw.tween_method(func(k: float):
		_spr.position = start.lerp(Vector2.ZERO, k) - Vector2(0, sin(k * PI) * 110.0)
		_spr.rotation = (1.0 - k) * -TAU * 0.75, 0.0, 1.0, 0.42)
	tw.tween_callback(func():
		_landed = true
		Juice.puff(hero.level.fx_layer, position, Color(0.85, 0.8, 0.7, 0.8), 5, 0.6)
		Juice.bounce(_spr, 0.22, 0.3))


func _process(delta: float) -> void:
	_t += delta
	queue_redraw()
	if exploded or not is_instance_valid(hero) or hero.level.finished:
		return
	var age := hero.level.time - born
	if _landed and _spr:
		# blinks faster as the fuse burns down
		var left := maxf(fuse - age, 0.0)
		var hz := lerpf(2.0, 11.0, clampf(1.0 - left / fuse, 0.0, 1.0))
		_spr.modulate = Color(1, 1, 1).lerp(Color(1.6, 1.25, 1.0), maxf(0.0, sin(_t * hz * TAU)) * 0.55)
	if age >= fuse and age >= ARM:
		explode(1.0)


## The fizzing wick: a few sparks at its tip, and the blast's reach on the ground as a faint ring.
func _draw() -> void:
	if exploded or not _landed:
		return
	var col := color_of(el)
	var k := clampf((hero.level.time - born) / maxf(fuse, 0.1), 0.0, 1.0) if is_instance_valid(hero) else 0.0
	draw_set_transform(Vector2.ZERO, 0.0, Vector2(1.0, 0.5))
	draw_arc(Vector2.ZERO, radius, 0.0, TAU, 48, Color(col, 0.18 + 0.3 * k), 3.0, true)
	draw_circle(Vector2.ZERO, radius * k, Color(col, 0.07))
	draw_set_transform(Vector2.ZERO)
	if _spr == null or _tex == null:
		return
	var ts := Vector2(_tex.get_size())
	var tip := _spr.position + ((WICK_TIP - Vector2(0.5, 0.5)) * ts + _spr.offset).rotated(_spr.rotation) * _spr.scale
	for i in 5:
		var a := _t * 9.0 + i * 1.7
		var r := 4.0 + 7.0 * fmod(_t * 3.0 + i * 0.37, 1.0)
		draw_circle(tip + Vector2(cos(a), sin(a)) * r, 2.6, Color(1.0, 0.85 - 0.12 * i, 0.3, 0.9))
	draw_circle(tip, 4.5, Color(1.0, 0.97, 0.8))


## Blows up: the element's damage and effect in its radius, a flash, a ring, motes and a shake.
func explode(mult: float) -> void:
	if exploded:
		return
	exploded = true
	if not is_instance_valid(hero):
		queue_free()
		return
	var lv := hero.level
	var col := color_of(el)
	for e: Enemy in lv.enemies_in_radius(position, radius):
		hero.bomb_hit(e, sp, mult)
	Juice.ring(lv.fx_layer, position, Color(col, 0.95), radius, 0.4, 8.0)
	Juice.ring(lv.fx_layer, position, Color(1, 1, 1, 0.7), radius * 0.55, 0.3, 5.0)
	Juice.sparkles(lv.fx_layer, position + Vector2(0, -20), col, 14, radius * 0.45)
	Juice.puff(lv.fx_layer, position, Color(0.35, 0.3, 0.28, 0.85), 10, 1.3)
	var flash := Node2D.new()
	flash.position = position
	flash.z_index = 3
	var t0 := Time.get_ticks_msec()
	flash.draw.connect(func():
		var k := clampf((Time.get_ticks_msec() - t0) / 260.0, 0.0, 1.0)
		flash.draw_circle(Vector2(0, -24), radius * (0.35 + 0.5 * k), Color(col.lightened(0.4), 0.75 * (1.0 - k)))
		flash.draw_circle(Vector2(0, -24), radius * (0.18 + 0.25 * k), Color(1, 1, 0.92, 0.9 * (1.0 - k))))
	lv.fx_layer.add_child(flash)
	var ft := flash.create_tween()
	ft.tween_method(func(_k: float): flash.queue_redraw(), 0.0, 1.0, 0.27)
	ft.tween_callback(flash.queue_free)
	lv.shake(4.0 * mult, 0.18)
	Audio.event("interact_rockfall")
	queue_free()
