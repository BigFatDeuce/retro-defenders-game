class_name GamepadCursor
extends CanvasLayer
## Playing with a controller (EX-291, D107). Every screen of the game is built for a pointer; rather than a second
## way through each of them, the controller drives a pointer of its own, drawn on top of everything:
##   left stick / D-pad   move the pointer (faster the further the stick goes)
##   A                    click            B          back (menus) / cancel (battle, like a right click)
##   right stick          scrolls a list under the pointer; in battle, moves the camera
##   LT / RT              zoom out / in toward the pointer (battle)
## The battle's own actions have buttons too (Game._camera_keys): X calls the wave, Y the hero's special spell,
## LB / RB the two player spells, L3 sends the hero, R3 recentres the camera, Start pauses, Select changes the speed.
## The pointer shows up with the first touch of the controller and hides when the mouse moves.

const DEVICE := 77            ## device id of the pointer's own mouse events (told apart from the real mouse)
const SPEED := 1500.0         ## pointer speed at full tilt, in the game's units per second
const DEADZONE := 0.18
const PAN_SPEED := 1300.0
const WHEEL_EVERY := 0.07     ## seconds between two scroll steps at full tilt

var pos := Vector2(1280, 720) ## in the root's view (the game's units)
var active := false
var _draw_node: Control
var _wheel_t := 0.0
var _buttons := 0             ## mouse buttons held through the controller (mask)
var _shape := Input.CURSOR_ARROW  ## the pointer's shape under it (a hand over what can be clicked)
static var _instance: GamepadCursor


## Where the player points, in the root's view: the controller's pointer while it is in use, else the mouse.
## (Viewport.get_mouse_position() reads the real mouse, parked while the controller plays: the aiming lens stayed
## in the middle of the screen, EX-329.)
static func pointer(vp: Viewport) -> Vector2:
	if _instance and is_instance_valid(_instance) and _instance.active:
		return _instance.pos
	return vp.get_mouse_position()


func _ready() -> void:
	_instance = self
	layer = 128
	process_mode = Node.PROCESS_MODE_ALWAYS
	_draw_node = Control.new()
	_draw_node.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_draw_node.draw.connect(_draw_pointer)
	add_child(_draw_node)
	visible = false


func _input(event: InputEvent) -> void:
	if event is InputEventMouseMotion and event.device != DEVICE:
		if active and (event as InputEventMouseMotion).relative.length() > 2.0:
			_set_active(false)
		return
	if event is InputEventJoypadMotion:
		if absf((event as InputEventJoypadMotion).axis_value) > 0.5:
			_set_active(true)
		return
	if not (event is InputEventJoypadButton):
		return
	var jb := event as InputEventJoypadButton
	_set_active(true)
	match jb.button_index:
		JOY_BUTTON_A:
			_mouse_button(MOUSE_BUTTON_LEFT, jb.pressed)
			get_viewport().set_input_as_handled()
		JOY_BUTTON_B:
			if _in_battle():
				_mouse_button(MOUSE_BUTTON_RIGHT, jb.pressed)
			elif jb.pressed:
				_key(KEY_ESCAPE)
			get_viewport().set_input_as_handled()
		JOY_BUTTON_DPAD_UP, JOY_BUTTON_DPAD_DOWN, JOY_BUTTON_DPAD_LEFT, JOY_BUTTON_DPAD_RIGHT:
			get_viewport().set_input_as_handled()  # the D-pad moves the pointer (_process), not the focus


func _process(delta: float) -> void:
	if Input.get_connected_joypads().is_empty() and not active:
		return
	if active:
		_process_shape()
	var real := delta / maxf(Engine.time_scale, 0.01)  # the battle's speed does not speed the pointer up
	var stick := _stick(JOY_AXIS_LEFT_X, JOY_AXIS_LEFT_Y)
	var dpad := Vector2(
		float(Input.is_joy_button_pressed(0, JOY_BUTTON_DPAD_RIGHT)) - float(Input.is_joy_button_pressed(0, JOY_BUTTON_DPAD_LEFT)),
		float(Input.is_joy_button_pressed(0, JOY_BUTTON_DPAD_DOWN)) - float(Input.is_joy_button_pressed(0, JOY_BUTTON_DPAD_UP)))
	var move := stick * pow(stick.length(), 0.8) * SPEED + dpad * SPEED * 0.35
	if move != Vector2.ZERO:
		_set_active(true)
		var view := get_viewport().get_visible_rect().size
		pos = (pos + move * real).clamp(Vector2.ZERO, view - Vector2.ONE)
		_motion(move * real)
		_draw_node.queue_redraw()
	var right := _stick(JOY_AXIS_RIGHT_X, JOY_AXIS_RIGHT_Y)
	var level := _level()
	if right != Vector2.ZERO:
		_set_active(true)
		if level and not get_tree().paused:
			level.pan(-right * PAN_SPEED * real)
		else:
			_wheel_t -= real * absf(right.y)
			if _wheel_t <= 0.0 and absf(right.y) > 0.3:
				_wheel_t = WHEEL_EVERY
				_wheel(MOUSE_BUTTON_WHEEL_DOWN if right.y > 0.0 else MOUSE_BUTTON_WHEEL_UP)
	var zoom := Input.get_joy_axis(0, JOY_AXIS_TRIGGER_RIGHT) - Input.get_joy_axis(0, JOY_AXIS_TRIGGER_LEFT)
	if level and absf(zoom) > 0.15 and not get_tree().paused:
		_set_active(true)
		level.zoom_at(pos, pow(1.8, zoom * real))


func _stick(ax: JoyAxis, ay: JoyAxis) -> Vector2:
	var v := Vector2(Input.get_joy_axis(0, ax), Input.get_joy_axis(0, ay))
	if v.length() < DEADZONE:
		return Vector2.ZERO
	return v.normalized() * inverse_lerp(DEADZONE, 1.0, minf(v.length(), 1.0))


func _set_active(on: bool) -> void:
	if on == active:
		return
	active = on
	visible = on
	if not DisplayServer.is_touchscreen_available() or not UITheme.is_touch():
		Input.mouse_mode = Input.MOUSE_MODE_HIDDEN if on else Input.MOUSE_MODE_VISIBLE
	if on:
		_motion(Vector2.ZERO)
	_draw_node.queue_redraw()


func _level() -> Level:
	var s := Game.scene()
	return s as Level if s is Level else null


func _in_battle() -> bool:
	return _level() != null and not get_tree().paused


## The root's view -> the window's pixels (the coordinates input events arrive in).
func _window_pos() -> Vector2:
	return get_tree().root.get_final_transform() * pos


func _motion(rel: Vector2) -> void:
	var ev := InputEventMouseMotion.new()
	ev.device = DEVICE
	ev.position = _window_pos()
	ev.global_position = ev.position
	ev.relative = rel
	ev.button_mask = _buttons
	Input.parse_input_event(ev)


func _mouse_button(button: MouseButton, pressed: bool) -> void:
	var bit := 1 << (button - 1)
	_buttons = (_buttons | bit) if pressed else (_buttons & ~bit)
	var ev := InputEventMouseButton.new()
	ev.device = DEVICE
	ev.button_index = button
	ev.pressed = pressed
	ev.position = _window_pos()
	ev.global_position = ev.position
	ev.button_mask = _buttons
	Input.parse_input_event.call_deferred(ev)


func _wheel(button: MouseButton) -> void:
	for pressed in [true, false]:
		var ev := InputEventMouseButton.new()
		ev.device = DEVICE
		ev.button_index = button
		ev.pressed = pressed
		ev.factor = 1.0
		ev.position = _window_pos()
		ev.global_position = ev.position
		Input.parse_input_event(ev)


func _key(k: Key) -> void:
	for pressed in [true, false]:
		var ev := InputEventKey.new()
		ev.keycode = k
		ev.physical_keycode = k
		ev.pressed = pressed
		Input.parse_input_event.call_deferred(ev)


func _process_shape() -> void:
	var shape := Input.get_current_cursor_shape()
	if shape != _shape:
		_shape = shape
		_draw_node.queue_redraw()


## The mouse's own pointer (EX-371): the hand or arrow chosen in the options, at its size, the pointing hand over
## what can be clicked; a ring while A is held. The golden arrow drawn by hand when the images are missing.
func _draw_pointer() -> void:
	var imgs: Dictionary = Game.cursor_images
	var tex: Texture2D = imgs.get("point" if _shape == Input.CURSOR_POINTING_HAND else "arrow", imgs.get("arrow"))
	var fx_state := Game.cursor_fx.state() if Game.cursor_fx else ""
	if fx_state != "" and imgs.has(fx_state):
		tex = imgs[fx_state]  # pushed in while A is held, the closed hand of a drag (EX-425)
	if tex:
		# the images are sized in the window's pixels; this layer draws in the root's view
		var k := 1.0 / maxf(get_tree().root.get_final_transform().get_scale().x, 0.01)
		var hot: Vector2 = imgs.get("hot", Vector2.ZERO)
		_draw_node.draw_texture_rect(tex, Rect2(pos - hot * k, tex.get_size() * k), false)
		if _buttons & 1:
			_draw_node.draw_arc(pos, tex.get_size().x * k * 0.35, 0.0, TAU, 32, Color(UITheme.BRIGHT_GOLD, 0.8), 3.0, true)
		return
	var s := 1.5  # the root's view: already bigger on a touch screen
	var tip := pos
	var pts := PackedVector2Array([Vector2(0, 0), Vector2(0, 46), Vector2(12, 35), Vector2(21, 54), Vector2(30, 50), Vector2(21, 31), Vector2(37, 31)])
	var poly := PackedVector2Array()
	for p in pts:
		poly.append(tip + p * s)
	var outline := poly.duplicate()
	outline.append(poly[0])
	_draw_node.draw_colored_polygon(poly, UITheme.BRIGHT_GOLD)
	_draw_node.draw_polyline(outline, Color(0.15, 0.08, 0.02), 4.0 * s, true)
	if _buttons & 1:
		_draw_node.draw_arc(tip, 22.0 * s, 0.0, TAU, 32, Color(UITheme.BRIGHT_GOLD, 0.8), 4.0 * s, true)
