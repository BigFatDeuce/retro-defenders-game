class_name RadialMenu
extends Control
## Build ring: a translucent disc around the build slot with up to four round portraits (N, E, S, W),
## a price chip under each, a golden halo on hover, an opening animation. Items:
## {icon: Texture2D, cost: int, enabled: bool, pressed: Callable, hovered: Callable(Control), exited: Callable}

const RADIUS := 128.0
const ITEM := 104.0

var items: Array = []
var _t := 0.0
var _buttons: Array = []
var _hover := -1
var selected := -1  ## item chosen once, waiting for the confirming click (two-step build, EX-197)


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	scale = Vector2.ONE * 0.6
	modulate.a = 0.0
	var tw := create_tween().set_parallel(true)
	tw.tween_property(self, "scale", Vector2.ONE, 0.22).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tw.tween_property(self, "modulate:a", 1.0, 0.12)
	var n := items.size()
	for i in n:
		var it: Dictionary = items[i]
		var a := -PI / 2 + TAU * i / maxi(n, 1)
		var c := Vector2(cos(a), sin(a) * 0.82) * RADIUS
		var b := Button.new()
		b.flat = true
		b.focus_mode = Control.FOCUS_NONE
		b.custom_minimum_size = Vector2(ITEM, ITEM)
		b.size = b.custom_minimum_size
		b.position = c - b.size / 2
		b.disabled = not it.get("enabled", true)
		for st in ["normal", "hover", "pressed", "disabled", "focus"]:
			b.add_theme_stylebox_override(st, StyleBoxEmpty.new())
		var pic := TextureRect.new()
		pic.texture = it.get("icon")
		pic.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		pic.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		pic.mouse_filter = Control.MOUSE_FILTER_IGNORE
		pic.set_anchors_preset(Control.PRESET_FULL_RECT)
		pic.offset_left = 12
		pic.offset_top = 10
		pic.offset_right = -12
		pic.offset_bottom = -14
		if b.disabled:
			pic.modulate = Color(0.45, 0.42, 0.4)
		b.add_child(pic)
		var chip := _price_chip(int(it.get("cost", 0)), not b.disabled)
		chip.position = Vector2(ITEM / 2 - chip.size.x / 2, ITEM - 14)
		b.add_child(chip)
		var idx := i
		b.pressed.connect(func(): (it["pressed"] as Callable).call())
		b.mouse_entered.connect(func():
			_hover = idx
			queue_redraw()
			if it.has("hovered"):
				(it["hovered"] as Callable).call(b))
		b.mouse_exited.connect(func():
			_hover = -1
			queue_redraw()
			if it.has("exited"):
				(it["exited"] as Callable).call())
		add_child(b)
		_buttons.append([b, c])


func _price_chip(cost: int, ok: bool) -> PanelContainer:
	var p := PanelContainer.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color("1a140f") if ok else Color("2a2420")
	sb.border_color = UITheme.RIM_LIGHT if ok else Color("5a5048")
	sb.set_border_width_all(2)
	sb.set_corner_radius_all(12)
	sb.content_margin_left = 8
	sb.content_margin_right = 10
	sb.content_margin_top = 1
	sb.content_margin_bottom = 1
	p.add_theme_stylebox_override("panel", sb)
	p.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 4)
	p.add_child(h)
	var kama := UITheme.SKIN + "KamaSymbol.png"
	if ResourceLoader.exists(kama):
		h.add_child(UITheme.icon_rect(load(kama), 20))
	var l := UITheme.label(str(cost), 19, UITheme.GOLD if ok else Color("8a7c6a"))
	l.add_theme_font_override("font", UITheme.font(true))
	h.add_child(l)
	p.reset_size()
	return p


func _process(delta: float) -> void:
	_t += delta
	queue_redraw()


func _draw() -> void:
	# backdrop disc (isometric-ish ellipse) with a bronze rim and a slow rotating highlight
	draw_set_transform(Vector2.ZERO, 0.0, Vector2(1.0, 0.82))
	draw_circle(Vector2.ZERO, RADIUS + ITEM * 0.62, Color(0.08, 0.06, 0.04, 0.55))
	draw_arc(Vector2.ZERO, RADIUS + ITEM * 0.62, 0.0, TAU, 96, Color(UITheme.RIM, 0.8), 3.0, true)
	draw_arc(Vector2.ZERO, RADIUS + ITEM * 0.62, _t * 0.8, _t * 0.8 + 0.9, 32, Color(UITheme.RIM_LIGHT, 0.9), 4.0, true)
	draw_arc(Vector2.ZERO, RADIUS * 0.35, 0.0, TAU, 48, Color(UITheme.RIM, 0.45), 2.0, true)
	draw_set_transform(Vector2.ZERO)
	for i in _buttons.size():
		var c: Vector2 = _buttons[i][1]
		var b: Button = _buttons[i][0]
		var hov := i == _hover and not b.disabled
		var r := ITEM * 0.5 + (4.0 if hov else 0.0)
		if hov:
			draw_circle(c, r + 10.0, Color(UITheme.BRIGHT_GOLD, 0.18 + 0.08 * sin(_t * 8.0)))
		draw_circle(c, r, Color("2b2219") if not b.disabled else Color("1f1a16"))
		draw_arc(c, r, 0.0, TAU, 48, UITheme.RIM_LIGHT if hov else (UITheme.RIM if not b.disabled else Color("4a4038")), 3.0 if hov else 2.0, true)
		if i == selected:
			# chosen: pulsing golden halo and a check badge, click again to confirm
			draw_arc(c, r + 8.0, 0.0, TAU, 48, Color(UITheme.BRIGHT_GOLD, 0.7 + 0.3 * sin(_t * 6.0)), 4.0, true)
			var bc := c + Vector2(r * 0.72, -r * 0.72)
			draw_circle(bc, 19.0, Color("3c8a2e"))
			draw_arc(bc, 19.0, 0.0, TAU, 32, UITheme.BRIGHT_GOLD, 2.5, true)
			draw_polyline(PackedVector2Array([bc + Vector2(-9, 0), bc + Vector2(-3, 7), bc + Vector2(10, -8)]), Color.WHITE, 4.0, true)
