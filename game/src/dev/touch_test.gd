extends Node
## Development check of the finger controls (EX-286): godot --path game -- --touchtest --touch --window=2400x1080
## Real touch events (press, drag, lift) go through Input, like a phone's: the options list scrolls under a finger that
## starts on a button without pressing it, a tap still presses, one finger drags the battle's camera without opening
## anything, a tap on a slot opens its ring once the finger lifts. Works on the test save.

var _results: Array = []


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_run.call_deferred()


func _check(name: String, ok: bool, detail := "") -> void:
	_results.append(ok)
	print("[touchtest] %s %s %s" % ["PASS" if ok else "FAIL", name, detail])


func _frames(n := 2) -> void:
	for i in n:
		await get_tree().process_frame


## Window position of a point given in a CanvasItem's own canvas.
func _screen(ci: CanvasItem, p: Vector2) -> Vector2:
	return ci.get_viewport().get_screen_transform() * (ci.get_global_transform_with_canvas() * p)


func _touch(at: Vector2, pressed: bool) -> void:
	var e := InputEventScreenTouch.new()
	e.index = 0
	e.position = at
	e.pressed = pressed
	Input.parse_input_event(e)
	await _frames(2)


func _drag(from: Vector2, to: Vector2, steps := 12) -> void:
	await _touch(from, true)
	var last := from
	for i in steps:
		var p := from.lerp(to, float(i + 1) / steps)
		var d := InputEventScreenDrag.new()
		d.index = 0
		d.position = p
		d.relative = p - last
		Input.parse_input_event(d)
		last = p
		await _frames(1)
	await _touch(to, false)


func _tap(at: Vector2) -> void:
	await _touch(at, true)
	await _touch(at, false)


func _run() -> void:
	await _frames(30)
	var menu := Game.scene() as Control
	var om := OptionsMenu.open(menu)
	await _frames(20)
	var sc: ScrollContainer = om._scroll
	var low: Button = null
	for b in sc.find_children("*", "Button", true, false):
		if (b as Button).text == "Basse":
			low = b
	var q0 := Settings.quality
	Settings.quality = 2
	sc.ensure_control_visible(low)  # the bigger phone interface leaves it below the list's view
	await _frames(5)
	var at := _screen(low, low.size / 2.0)
	var s0 := sc.scroll_vertical
	await _drag(at, at - Vector2(0, 260))
	await _frames(20)
	_check("a finger scrolls the options list", sc.scroll_vertical > s0 + 80, "%d -> %d" % [s0, sc.scroll_vertical])
	_check("the button the finger started on is not pressed", Settings.quality == 2)
	sc.ensure_control_visible(low)  # the momentum carried it out of view
	await _frames(5)
	at = _screen(low, low.size / 2.0)
	await _tap(at)
	_check("a tap still presses a button", Settings.quality == 0)
	Settings.set_quality(q0)
	om.queue_free()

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
	var vis := level.get_viewport().get_visible_rect().size
	var mid := level.get_viewport().get_screen_transform() * (vis / 2.0)
	await _drag(mid, mid + Vector2(-300, -160))
	await _frames(10)
	_check("one finger moves the camera", level.cam_center.distance_to(c0) > 40.0, "%s -> %s" % [c0, level.cam_center])
	_check("dragging opens nothing", hud._build_ring == null and hud._panel == null)
	var slot: BuildSlot = null
	for s in level.slots:
		if s.tower == null:
			var sp: Vector2 = level.world_to_screen(s.position)
			if Rect2(Vector2(300, 200), vis - Vector2(700, 500)).has_point(sp):
				slot = s
				break
	_check("a slot in view", slot != null)
	if slot:
		var p := level.get_viewport().get_screen_transform() * level.world_to_screen(slot.position)
		await _touch(p, true)
		_check("the ring waits for the finger to lift", hud._build_ring == null)
		await _touch(p, false)
		await _frames(4)
		_check("a tap on a slot opens its ring", hud._build_ring != null)
	# a spell (EX-300): the button arms it, the finger slides the aim without moving the camera, lifting casts
	hud._toggle_targeting("colere")
	await _frames(4)
	_check("the spell's aim starts mid-screen", hud._targeting == "colere" and hud._aim.distance_to(hud._screen() / 2.0) < 2.0)
	var c1 := level.cam_center
	var from := mid + Vector2(-200, 120)
	var to := mid + Vector2(250, -60)
	await _touch(from, true)
	_check("touching aims, does not cast yet", level.spell_ready("colere") and hud._targeting == "colere")
	var last := from
	for i in 10:
		var p2 := from.lerp(to, float(i + 1) / 10.0)
		var d := InputEventScreenDrag.new()
		d.position = p2
		d.relative = p2 - last
		Input.parse_input_event(d)
		last = p2
		await _frames(1)
	await _frames(2)
	var want := hud.get_viewport().get_screen_transform().affine_inverse() * to
	_check("the aim follows the finger", hud._aim.distance_to(want) < 4.0, "%s vs %s" % [hud._aim, want])
	_check("aiming does not move the camera", level.cam_center.distance_to(c1) < 1.0)
	await _touch(to, false)
	await _frames(4)
	_check("lifting the finger casts the spell", not level.spell_ready("colere") and hud._targeting == "", "ready=%s" % level.spell_ready("colere"))
	var ok := _results.count(true)
	print("[touchtest] RESULT %d/%d passed" % [ok, _results.size()])
	get_tree().quit()
