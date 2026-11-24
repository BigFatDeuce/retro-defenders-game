class_name CursorFx
extends CanvasLayer
## Clicks and drags answer under the pointer (EX-425, D144), on every screen, drawn above everything:
##   - a click (mouse, finger or the controller's A) sends a small golden ripple from the point;
##   - while the button is held the pointer is pushed in (Game.cursor_images "press");
##   - dragging (a class onto the team, the camera with the right or middle button) shows the closed hand
##     ("grab"); a drop that lands answers with a brighter double ripple and a few sparks, a refused one with a grey
##     ripple.
## Short and thin, never on what is read: the ripple fades in a third of a second.

const RIPPLE_R := 30.0        ## final radius of a click's ripple, in the game's units
const PAN_START := 14.0       ## pixels a right or middle drag moves before the hand closes (the camera pans)

var _held := false
var _dnd := false
var _pan_from := Vector2.INF
var _panning := false
var _draw: Control
var _ripples: Array = []      ## {pos, t, dur, r, col, w}


func _ready() -> void:
	layer = 127  # just under the controller's pointer (128)
	process_mode = Node.PROCESS_MODE_ALWAYS
	_draw = Control.new()
	_draw.set_anchors_preset(Control.PRESET_FULL_RECT)
	_draw.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_draw.draw.connect(_paint)
	add_child(_draw)


func _input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_LEFT:
			if mb.pressed:
				ripple(mb.position)
			_set_held(mb.pressed)
		elif mb.button_index in [MOUSE_BUTTON_RIGHT, MOUSE_BUTTON_MIDDLE]:
			if mb.pressed:
				_pan_from = mb.position
			else:
				_pan_from = Vector2.INF
				_set_panning(false)
	elif event is InputEventMouseMotion and _pan_from != Vector2.INF and not _panning:
		if (event as InputEventMouseMotion).position.distance_to(_pan_from) > PAN_START:
			_set_panning(true)


func _process(delta: float) -> void:
	var dragging := get_viewport().gui_is_dragging()
	if dragging != _dnd:
		_dnd = dragging
		if not dragging:
			# the drop: where the pointer let go
			var at := GamepadCursor.pointer(get_viewport())
			if get_viewport().gui_is_drag_successful():
				drop_burst(at)
			else:
				ripple(at, Color(0.85, 0.85, 0.85, 0.7))
		_apply_shapes()
	if _ripples.is_empty():
		return
	for r in _ripples:
		r["t"] += delta
	_ripples = _ripples.filter(func(r): return r["t"] < r["dur"])
	_draw.queue_redraw()


## A thin ring growing from `at` (the game's units), fading.
func ripple(at: Vector2, col := Color(UITheme.BRIGHT_GOLD, 0.85), radius := RIPPLE_R, dur := 0.32, width := 3.0) -> void:
	if Juice.calm():
		radius *= 0.6  # reduced motion: a short, small answer all the same (the click is still felt)
	_ripples.append({"pos": at, "t": 0.0, "dur": dur, "r": radius, "col": col, "w": width})
	_draw.queue_redraw()


## A drop that landed: two rings and a few sparks.
func drop_burst(at: Vector2) -> void:
	ripple(at, Color(1.0, 0.95, 0.7, 0.95), RIPPLE_R * 1.6, 0.42, 3.5)
	ripple(at, Color(UITheme.BRIGHT_GOLD, 0.8), RIPPLE_R * 0.9, 0.3, 2.5)
	if Juice.calm():
		return
	for k in 6:
		var s := UITheme.icon("spark", 22, UITheme.BRIGHT_GOLD)
		s.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_draw.add_child(s)
		s.position = at - Vector2(11, 11)
		var a := TAU * k / 6.0 + 0.4
		var tw := s.create_tween().set_ignore_time_scale(true).set_parallel(true)
		tw.tween_property(s, "position", s.position + Vector2(cos(a), sin(a)) * 56.0, 0.35).set_ease(Tween.EASE_OUT)
		tw.tween_property(s, "modulate:a", 0.0, 0.35)
		tw.chain().tween_callback(s.queue_free)


func _paint() -> void:
	for r in _ripples:
		var k: float = r["t"] / r["dur"]
		var e := 1.0 - pow(1.0 - k, 3.0)  # eased out
		var col: Color = r["col"]
		col.a *= 1.0 - k
		var rad: float = lerpf(r["r"] * 0.25, r["r"], e)
		_draw.draw_arc(r["pos"], rad, 0.0, TAU, 40, col, r["w"] * (1.0 - k * 0.5), true)


func _set_held(v: bool) -> void:
	if v != _held:
		_held = v
		_apply_shapes()


func _set_panning(v: bool) -> void:
	if v != _panning:
		_panning = v
		_apply_shapes()


## The mouse pointer's images for the moment: pushed in while held, the closed hand while dragging.
func _apply_shapes() -> void:
	if UITheme.is_touch():
		return
	var imgs: Dictionary = Game.cursor_images
	var hot: Vector2 = imgs.get("hot", Vector2.ZERO)
	var grab: Texture2D = imgs.get("grab")
	var press: Texture2D = imgs.get("press")
	if grab:
		for s in [Input.CURSOR_DRAG, Input.CURSOR_CAN_DROP, Input.CURSOR_MOVE]:
			Input.set_custom_mouse_cursor(grab, s, hot)
		Input.set_custom_mouse_cursor(imgs.get("arrow"), Input.CURSOR_FORBIDDEN, hot)
	var arrow: Texture2D = imgs.get("arrow")
	var point: Texture2D = imgs.get("point")
	if _dnd or _panning:
		if grab:
			Input.set_custom_mouse_cursor(grab, Input.CURSOR_ARROW, hot)
			Input.set_custom_mouse_cursor(grab, Input.CURSOR_POINTING_HAND, hot)
	elif _held and press:
		Input.set_custom_mouse_cursor(press, Input.CURSOR_ARROW, hot)
		Input.set_custom_mouse_cursor(press, Input.CURSOR_POINTING_HAND, hot)
	else:
		if arrow:
			Input.set_custom_mouse_cursor(arrow, Input.CURSOR_ARROW, hot)
		if point:
			Input.set_custom_mouse_cursor(point, Input.CURSOR_POINTING_HAND, hot)


## What the controller's pointer should draw now ("grab", "press" or "" for its usual image).
func state() -> String:
	return "grab" if _dnd or _panning else ("press" if _held else "")
