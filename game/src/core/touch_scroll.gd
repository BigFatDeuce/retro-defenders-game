class_name TouchScroll
extends Node
## Scrolling with a finger (EX-286, D106). Godot's ScrollContainer follows a finger only when the touch lands on
## the container itself; the menus are covered with buttons, which take the touch, so nothing scrolled on a phone.
## Here a finger that moves more than a few pixels over a scrolling list scrolls it (and keeps a little momentum
## when it lifts), and the button it started on is let go without being pressed.

const START := 18.0     ## pixels (in the list's own units) before a touch becomes a scroll
const FRICTION := 5.0   ## momentum decay per second

var _sc: ScrollContainer
var _start_mouse := 0.0
var _start_scroll := 0.0
var _active := false
var _last_y := 0.0
var _velocity := 0.0
var _fling: ScrollContainer


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS


func _input(event: InputEvent) -> void:
	if event is InputEventScreenTouch and (event as InputEventScreenTouch).index == 0:
		if event.pressed:
			_fling = null
			_sc = _scroll_under_finger(event.position)
			_active = false
			_velocity = 0.0
			if _sc:
				_start_mouse = _local_y(_sc, event.position)
				_start_scroll = _sc.scroll_vertical
				_last_y = _start_mouse
		else:
			if _active and _sc and is_instance_valid(_sc):
				_fling = _sc
			_sc = null
			_active = false
	elif (event is InputEventScreenDrag and (event as InputEventScreenDrag).index == 0) \
			or (event is InputEventMouseMotion and event.device == InputEvent.DEVICE_ID_EMULATION):
		if _sc == null or not is_instance_valid(_sc) or not _sc.is_visible_in_tree():
			return
		var y := _sc.get_global_mouse_position().y
		if not _active and absf(y - _start_mouse) > START:
			_active = true
			_let_go_of_button()
		if _active:
			var dt := maxf(get_process_delta_time(), 0.001)
			_velocity = lerpf(_velocity, (_last_y - y) / dt, 0.5)
			_last_y = y
			_sc.scroll_vertical = int(_start_scroll - (y - _start_mouse))
			get_viewport().set_input_as_handled()  # the list moves, the buttons under the finger stay still
	elif event is InputEventMouseMotion and event.device == InputEvent.DEVICE_ID_EMULATION and _active:
		get_viewport().set_input_as_handled()


func _process(delta: float) -> void:
	if _fling == null:
		return
	if not is_instance_valid(_fling) or absf(_velocity) < 30.0:
		_fling = null
		return
	_fling.scroll_vertical += int(_velocity * delta)
	_velocity *= exp(-FRICTION * delta)


## The innermost visible list under the finger that can scroll vertically.
## A finger's position (the root's view: the scenes, in their Stage or not, share its coordinates) in the list's own.
func _local_y(sc: ScrollContainer, p: Vector2) -> float:
	return (sc.get_global_transform_with_canvas().affine_inverse() * p).y


func _scroll_under_finger(p: Vector2) -> ScrollContainer:
	var best: ScrollContainer = null
	for n in get_tree().get_nodes_in_group(GROUP):
		var sc := n as ScrollContainer
		if sc == null or not sc.is_visible_in_tree() or sc.vertical_scroll_mode == ScrollContainer.SCROLL_MODE_DISABLED:
			continue
		var bar := sc.get_v_scroll_bar()
		if bar == null or bar.max_value - bar.page <= 1.0:
			continue  # nothing to scroll
		if not Rect2(Vector2.ZERO, sc.size).has_point(sc.get_global_transform_with_canvas().affine_inverse() * p):
			continue
		if best == null or best.is_ancestor_of(sc):
			best = sc
	return best


## The press that began on a button ends away from it: no click once the finger scrolled.
func _let_go_of_button() -> void:
	# a button decides on the pointer's last move, not on where the release happens: move away first
	var away := InputEventMouseMotion.new()
	away.position = Vector2(-100000, -100000)
	away.global_position = away.position
	away.button_mask = MOUSE_BUTTON_MASK_LEFT
	Input.parse_input_event(away)
	var ev := InputEventMouseButton.new()
	ev.button_index = MOUSE_BUTTON_LEFT
	ev.pressed = false
	ev.position = Vector2(-100000, -100000)
	ev.global_position = ev.position
	Input.parse_input_event(ev)


const GROUP := "rd_scroll"
