extends Node
## Development check of the controller (EX-291): godot --path game -- --padtest
## Controller events go through Input, like a real pad's: the left stick brings the pointer onto the Campaign
## button, A opens it, B comes back home; the right stick scrolls the options list; in battle the right stick moves
## the camera, the triggers zoom, A on a slot opens its ring, B closes it, X starts the battle, Start pauses and B
## resumes. Works on the test save.

var _results: Array = []
var _cursor: GamepadCursor


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_run.call_deferred()


func _check(name: String, ok: bool, detail := "") -> void:
	_results.append(ok)
	print("[padtest] %s %s %s" % ["PASS" if ok else "FAIL", name, detail])


func _frames(n := 2) -> void:
	for i in n:
		await get_tree().process_frame


func _axis(axis: JoyAxis, v: float) -> void:
	var e := InputEventJoypadMotion.new()
	e.device = 0
	e.axis = axis
	e.axis_value = v
	Input.parse_input_event(e)


func _button(b: JoyButton) -> void:
	for pressed in [true, false]:
		var e := InputEventJoypadButton.new()
		e.device = 0
		e.button_index = b
		e.pressed = pressed
		e.pressure = 1.0 if pressed else 0.0
		Input.parse_input_event(e)
		await _frames(3)


## The left stick, tilted toward the point until the pointer is on it (root's view coordinates).
func _point_at(target: Vector2) -> void:
	for i in 400:
		var d := target - _cursor.pos
		if d.length() < 5.0:
			break
		var v := d.normalized() * clampf(d.length() / 300.0, 0.25, 1.0)
		_axis(JOY_AXIS_LEFT_X, v.x)
		_axis(JOY_AXIS_LEFT_Y, v.y)
		await _frames(1)
	_axis(JOY_AXIS_LEFT_X, 0.0)
	_axis(JOY_AXIS_LEFT_Y, 0.0)
	await _frames(3)


## --padshot=<folder>: a picture of the window (pointer included) at a step.
func _shot(tag: String) -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--padshot="):
			await RenderingServer.frame_post_draw
			get_viewport().get_texture().get_image().save_png(a.trim_prefix("--padshot=").path_join("pad_%s.png" % tag))


func _centre(c: Control) -> Vector2:
	return c.get_global_transform_with_canvas() * (c.size / 2.0)


func _hold(axis: JoyAxis, v: float, frames: int) -> void:
	_axis(axis, v)
	await _frames(frames)
	_axis(axis, 0.0)
	await _frames(3)


func _run() -> void:
	await _frames(40)
	_cursor = Game.find_children("*", "GamepadCursor", true, false)[0]
	var menu: Control = Game.scene()
	var camp: Button = null
	for b in menu.find_children("*", "Button", true, false):
		if (b as Button).is_visible_in_tree() and (b as Button).text.begins_with("Campagne"):
			camp = b
	if camp == null:  # the home buttons hold their title in a label
		for l in menu.find_children("*", "Label", true, false):
			if (l as Label).text == "Campagne" and l.is_visible_in_tree():
				var p := l.get_parent()
				while p and not (p is BaseButton):
					p = p.get_parent()
				camp = p
				break
	_check("the Campaign button is found", camp != null)
	await _point_at(_centre(camp))
	await _shot("menu")
	_check("the stick brings the pointer onto it", _cursor.active and _cursor.pos.distance_to(_centre(camp)) < 8.0)
	_check("it draws the mouse's own pointer (EX-371)", Game.cursor_images.get("arrow") is Texture2D and Game.cursor_images.get("point") is Texture2D, Settings.cursor)
	await _button(JOY_BUTTON_A)
	await _frames(10)
	_check("A clicks it", menu._current == "campagne", menu._current)
	await _button(JOY_BUTTON_B)
	await _frames(10)
	_check("B goes back home", menu._current == "home", menu._current)

	var om := OptionsMenu.open(menu)
	await _frames(20)
	var sc: ScrollContainer = om._scroll
	await _point_at(_centre(sc))
	var s0 := sc.scroll_vertical
	await _hold(JOY_AXIS_RIGHT_Y, 1.0, 30)
	_check("the right stick scrolls a list", sc.scroll_vertical > s0 + 60, "%d -> %d" % [s0, sc.scroll_vertical])
	await _button(JOY_BUTTON_B)
	await _frames(5)
	_check("B closes the options", not is_instance_valid(om))

	Game.start_map("astrub_fields")
	var level: Level = null
	for i in 600:
		await get_tree().process_frame
		if Game.scene() is Level and (Game.scene() as Level).world != null:
			level = Game.scene()
			break
	await _frames(30)
	var hud: Hud = level.find_children("*", "Hud", true, false)[0]
	var c0 := level.cam_center
	await _hold(JOY_AXIS_RIGHT_X, 1.0, 20)
	_check("the right stick moves the camera", level.cam_center.distance_to(c0) > 40.0, "%s -> %s" % [c0, level.cam_center])
	var z0 := level.zoom
	await _hold(JOY_AXIS_TRIGGER_RIGHT, 1.0, 20)
	_check("RT zooms in", level.zoom > z0 * 1.05, "%.2f -> %.2f" % [z0, level.zoom])
	await _hold(JOY_AXIS_TRIGGER_LEFT, 1.0, 20)
	var vis := level.get_viewport().get_visible_rect().size
	var slot: BuildSlot = null
	for s in level.slots:
		if s.tower == null and Rect2(Vector2(300, 250), vis - Vector2(700, 550)).has_point(level.world_to_screen(s.position)):
			slot = s
			break
	_check("a slot in view", slot != null)
	if slot:
		await _point_at(level.world_to_screen(slot.position))
		await _button(JOY_BUTTON_A)
		await _frames(5)
		_check("A on a slot opens its ring", hud._build_ring != null)
		await _shot("ring")
		await _button(JOY_BUTTON_B)
		await _frames(5)
		_check("B closes it", hud._build_ring == null)
	var w0 := level.wave_index
	await _button(JOY_BUTTON_X)
	await _frames(10)
	_check("X starts the battle", level.wave_index > w0, "%d -> %d" % [w0, level.wave_index])
	await _button(JOY_BUTTON_START)
	await _frames(5)
	_check("Start pauses", get_tree().paused)
	_check("the battle stands still while paused", not level.can_process())
	await _button(JOY_BUTTON_B)
	await _frames(5)
	_check("B resumes", not get_tree().paused)
	# EX-329: an armed spell's magnifier follows the controller's pointer, not the parked mouse
	await _button(JOY_BUTTON_LEFT_SHOULDER)
	await _frames(3)
	if hud._targeting != "":
		await _point_at(vis * Vector2(0.3, 0.35))
		await _frames(40)
		_check("the aiming lens follows the pointer", hud._lens_pos.distance_to(_cursor.pos) < 12.0, "%s / %s" % [hud._lens_pos, _cursor.pos])
		await _shot("lens")
		await _button(JOY_BUTTON_B)
		await _frames(3)
	else:
		_check("LB arms the first spell", false, "nothing armed")
	var ok := _results.count(true)
	print("[padtest] RESULT %d/%d passed" % [ok, _results.size()])
	get_tree().quit()
