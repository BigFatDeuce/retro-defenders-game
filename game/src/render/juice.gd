class_name Juice
extends RefCounted
## Small, reusable feedback motions shared by every interaction (game feel).
## Everything is short (< 0.6 s), eased, and never changes gameplay state.


## Reduced motion (EX-401): the interface's entrances and bounces are skipped; a control then simply shows.
static func calm() -> bool:
	return Settings.reduce_motion


## Appearance: dropped from a little above, squashed on landing, then settled (towers, summons).
static func drop_in(node: Node2D, sprite: Node2D, height := 70.0) -> void:
	# back to the sprite's own scale (a hero is drawn 1.6x: landing at 1 shrank it)
	var base: Vector2 = sprite.get_meta("drop_scale", sprite.scale)
	sprite.set_meta("drop_scale", base)
	sprite.position.y = -height
	sprite.scale = base * Vector2(0.75, 1.25)
	var tw := node.create_tween()
	tw.tween_property(sprite, "position:y", 0.0, 0.22).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	tw.tween_property(sprite, "scale", base * Vector2(1.22, 0.8), 0.06)
	tw.tween_property(sprite, "scale", base, 0.28).set_trans(Tween.TRANS_ELASTIC).set_ease(Tween.EASE_OUT)


## Quick squash-and-stretch pulse (selection, upgrade, reward counters).
## Restartable: the rest scale is remembered once and any running pulse is replaced, so rapid
## repeats (kamas gained every few frames) never accumulate a distortion.
static func bounce(node: CanvasItem, amount := 0.18, dur := 0.32) -> void:
	if calm() and node is Control:
		return
	# rest scale = the node's real size: capturing the current scale stored the squash of a running
	# animation (a tower selected while it was still landing), and every later pulse restored it
	# remembered at the first pulse (a hero is drawn 1.3x: a default of 1 shrank it back, EX-204)
	if not node.has_meta("juice_scale"):
		node.set_meta("juice_scale", node.get_meta("drop_scale", node.scale))
	var base: Vector2 = node.get_meta("juice_scale")
	var prev: Variant = node.get_meta("juice_tween") if node.has_meta("juice_tween") else null
	if prev is Tween and (prev as Tween).is_valid():
		(prev as Tween).kill()
	node.scale = base
	if node is Control:
		(node as Control).pivot_offset = (node as Control).size / 2.0
	var tw := node.create_tween()
	node.set_meta("juice_tween", tw)
	tw.tween_property(node, "scale", base * Vector2(1.0 + amount, 1.0 - amount * 0.6), dur * 0.3).set_trans(Tween.TRANS_QUAD)
	tw.tween_property(node, "scale", base, dur * 0.7).set_trans(Tween.TRANS_ELASTIC).set_ease(Tween.EASE_OUT)


## White flash on a FlashSprite (decays by itself, see FlashSprite.flash).
static func flash(sprite: FlashSprite, amount := 0.85) -> void:
	sprite.flash = maxf(sprite.flash, amount)


## How many of the effect's pieces to make at the chosen quality (EX-281, D103): all, half, a quarter.
static func scaled(count: int) -> int:
	if count <= 0:
		return 0
	return maxi(1, roundi(count * [0.25, 0.5, 1.0][Settings.quality]))


## Isometric shock ring on the ground (a flat ellipse that widens and fades).
## The wave reads the screen back (one copy of the picture per ring): on high quality always, on medium three at
## a time at most, otherwise (and on low) a thin drawn ellipse stands in for it (EX-281, D103).
static func ring(parent: Node, pos: Vector2, color: Color, radius := 90.0, dur := 0.45, width := 5.0) -> void:
	if not Settings.fx(2) and (not Settings.fx(1) or RingFx.alive >= 3):
		var e := EllipseFx.new()
		e.position = pos
		e.color = color
		e.max_radius = radius
		e.duration = dur
		parent.add_child(e)
		return
	var r := RingFx.new()
	r.position = pos
	r.color = color
	r.max_radius = radius
	r.duration = dur
	r.width = width
	parent.add_child(r)


## Text that pops, rises and fades above the battlefield (level ups, specialisation names).
static func float_text(parent: Node, pos: Vector2, text: String, color: Color, size := 34, rise := 70.0) -> void:
	var l := Label.new()
	l.text = text
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	l.add_theme_constant_override("outline_size", 9)
	l.add_theme_color_override("font_outline_color", Color(0.12, 0.07, 0.02, 0.95))
	l.z_index = 60
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(l)
	l.reset_size()
	l.position = pos - Vector2(l.size.x / 2, l.size.y)
	l.pivot_offset = l.size / 2
	l.scale = Vector2.ONE * 0.4
	var tw := l.create_tween().set_parallel(true)
	tw.tween_property(l, "scale", Vector2.ONE, 0.25).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tw.tween_property(l, "position:y", l.position.y - rise, 1.1).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tw.tween_property(l, "modulate:a", 0.0, 0.35).set_delay(0.85)
	tw.chain().tween_callback(l.queue_free)


## Little sparks rising around a point (upgrade, reward).
static func sparkles(parent: Node, pos: Vector2, color: Color, count := 10, spread := 50.0) -> void:
	for i in scaled(count):
		var s := SparkFx.new()
		s.position = pos + Vector2(randf_range(-spread, spread), randf_range(-spread * 0.4, spread * 0.2))
		s.color = color
		s.velocity = Vector2(randf_range(-30, 30), randf_range(-170, -90))
		s.life = randf_range(0.5, 0.9)
		parent.add_child(s)


## A bright line from a to b that thins and fades at once (a shot too fast to see: volleys, flurries).
static func streak(parent: Node, a: Vector2, b: Vector2, color: Color, width := 5.0) -> void:
	var l := Line2D.new()
	l.points = PackedVector2Array([a, b])
	l.width = width
	l.default_color = Color(color.lightened(0.4), 0.95)
	l.begin_cap_mode = Line2D.LINE_CAP_ROUND
	l.end_cap_mode = Line2D.LINE_CAP_ROUND
	l.z_index = 44
	parent.add_child(l)
	var tw := l.create_tween().set_parallel(true)
	tw.tween_property(l, "width", 0.5, 0.22)
	tw.tween_property(l, "modulate:a", 0.0, 0.22)
	tw.chain().tween_callback(l.queue_free)


## Little puff where a monster falls: a few motes thrown outward (EX-253).
static func puff(parent: Node, pos: Vector2, color: Color, count := 6, power := 1.0) -> void:
	count = scaled(count)
	for i in count:
		var s := SparkFx.new()
		var a := TAU * (float(i) + randf() * 0.6) / float(count)
		s.position = pos
		s.color = color
		s.velocity = Vector2(cos(a), sin(a) * 0.6 - 0.5) * randf_range(110.0, 190.0) * power
		s.life = randf_range(0.3, 0.55)
		parent.add_child(s)


# ------------------------------------------------------------------ interface motions (EX-250)
## Entrance of an interface element: fades in while settling to its size. `delay` staggers the items of a
## list. Works on controls placed by a container: only scale and opacity move.
static func pop_in(c: Control, delay := 0.0, from := 0.9) -> void:
	if calm():
		return
	c.modulate.a = 0.0
	c.scale = Vector2.ONE * from
	var tw := c.create_tween().set_ignore_time_scale(true)
	tw.tween_interval(delay)
	tw.tween_callback(func(): c.pivot_offset = c.size / 2.0)
	tw.tween_property(c, "modulate:a", 1.0, 0.16)
	tw.parallel().tween_property(c, "scale", Vector2.ONE, 0.28).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)


## The children of a list enter one after the other (the first `limit` ones: the rest is below the fold).
static func stagger(parent: Node, step := 0.035, limit := 14, from := 0.94) -> void:
	var i := 0
	for ch in parent.get_children():
		if ch is Control and i < limit:
			pop_in(ch, 0.08 + i * step, from)
			i += 1


## Slow breathing of a control that asks for attention (a ready action). Stopped by stop_pulse.
static func pulse(c: Control, amount := 0.06, period := 0.9) -> void:
	if calm():
		return
	if c.has_meta("pulse_tween") and (c.get_meta("pulse_tween") as Tween).is_valid():
		return
	c.pivot_offset = c.size / 2.0
	var tw := c.create_tween().set_loops().set_ignore_time_scale(true)
	tw.tween_property(c, "scale", Vector2.ONE * (1.0 + amount), period / 2.0).set_trans(Tween.TRANS_SINE)
	tw.tween_property(c, "scale", Vector2.ONE, period / 2.0).set_trans(Tween.TRANS_SINE)
	c.set_meta("pulse_tween", tw)


static func stop_pulse(c: Control) -> void:
	if c.has_meta("pulse_tween"):
		var tw: Tween = c.get_meta("pulse_tween")
		if tw and tw.is_valid():
			tw.kill()
		c.remove_meta("pulse_tween")
		c.scale = Vector2.ONE


## Paper confetti raining over an interface layer (victory).
static func confetti(parent: Control, count := 90, colors: Array = []) -> void:
	var c := ConfettiFx.new()
	c.count = scaled(count)
	if not colors.is_empty():
		c.colors = colors
	c.set_anchors_preset(Control.PRESET_FULL_RECT)
	c.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(c)


class ConfettiFx:
	extends Control
	var count := 90
	var colors: Array = [Color("ffd34a"), Color("f28a24"), Color("63b8ff"), Color("8ee07f"), Color("ff6a6a"), Color("b48cff")]
	var _p: Array = []  ## [pos, vel, colour, size, spin, age]
	var _t := 0.0

	func _ready() -> void:
		process_mode = Node.PROCESS_MODE_ALWAYS
		var w := get_viewport_rect().size.x
		for i in count:
			_p.append([Vector2(randf() * w, randf_range(-500.0, -20.0)), Vector2(randf_range(-60, 60), randf_range(260, 520)),
				colors.pick_random(), randf_range(9.0, 18.0), randf_range(3.0, 9.0), randf() * 6.0])

	func _process(delta: float) -> void:
		var real := delta / maxf(Engine.time_scale, 0.01)
		_t += real
		for q in _p:
			q[5] += real
			q[0] += (q[1] + Vector2(sin(q[5] * 2.3) * 70.0, 0.0)) * real
		if _t > 6.0:
			queue_free()
			return
		modulate.a = clampf(6.0 - _t, 0.0, 1.0)
		queue_redraw()

	func _draw() -> void:
		for q in _p:
			var s: float = q[3]
			var k := absf(cos(float(q[5]) * float(q[4])))  # the paper turns on itself
			draw_set_transform(q[0], float(q[5]) * 1.3, Vector2(1.0, 0.25 + 0.75 * k))
			draw_rect(Rect2(-s / 2.0, -s / 3.0, s, s * 0.66), q[2])
		draw_set_transform(Vector2.ZERO)


## Zone wave (EX-200): a shockwave that ripples the picture outward with a faint tint, never a thick circle.
## The width argument now only scales how hard the picture is pushed.
class RingFx:
	extends Node2D
	const SHADER := preload("res://src/render/shaders/shockwave.gdshader")
	var color := Color.WHITE
	var max_radius := 90.0
	var duration := 0.45
	var width := 5.0
	var _t := 0.0
	var _rect: ColorRect
	var _mat: ShaderMaterial
	static var alive := 0

	func _enter_tree() -> void:
		alive += 1

	func _exit_tree() -> void:
		alive -= 1

	func _ready() -> void:
		_mat = ShaderMaterial.new()
		_mat.shader = SHADER
		_mat.set_shader_parameter("tint", color)
		_mat.set_shader_parameter("strength", clampf(4.0 + width * 1.2, 5.0, 16.0))
		_rect = ColorRect.new()
		_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_rect.material = _mat
		_rect.size = Vector2(max_radius * 2.0, max_radius)  # isometric ground ellipse
		_rect.position = -_rect.size / 2.0
		add_child(_rect)

	func _process(delta: float) -> void:
		_t += delta
		if _t >= duration:
			queue_free()
			return
		_mat.set_shader_parameter("progress", _t / duration)


## The light stand-in of the shock wave: a thin ellipse on the ground that widens and fades (no screen copy).
class EllipseFx:
	extends Node2D
	var color := Color.WHITE
	var max_radius := 90.0
	var duration := 0.45
	var _t := 0.0

	func _process(delta: float) -> void:
		_t += delta
		if _t >= duration:
			queue_free()
			return
		queue_redraw()

	func _draw() -> void:
		var u := _t / duration
		draw_set_transform(Vector2.ZERO, 0.0, Vector2(1.0, 0.5))
		draw_arc(Vector2.ZERO, max_radius * (0.35 + 0.65 * u), 0.0, TAU, 40, Color(color.lightened(0.3), 0.45 * (1.0 - u)), 2.0)


class SparkFx:
	extends Node2D
	var color := Color.WHITE
	var velocity := Vector2.ZERO
	var life := 0.7
	var _t := 0.0

	func _ready() -> void:
		z_index = 45

	func _process(delta: float) -> void:
		_t += delta
		if _t >= life:
			queue_free()
			return
		velocity *= 0.95
		position += velocity * delta
		queue_redraw()

	func _draw() -> void:
		var u := _t / life
		var c := color
		c.a = 1.0 - u
		var r := 5.0 * (1.0 - u * 0.6)
		draw_line(Vector2(-r, 0), Vector2(r, 0), c, 2.0, true)
		draw_line(Vector2(0, -r), Vector2(0, r), c, 2.0, true)
		draw_circle(Vector2.ZERO, r * 0.35, Color(1, 1, 1, c.a))
