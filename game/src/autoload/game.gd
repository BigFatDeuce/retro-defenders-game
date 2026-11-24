extends Node
## Scene flow and session state.

var current_map := ""
var speed := 1.0
var dev_mode := false  ## enabled with --dev on the command line (debug keys, wave/class selection)
var menu_request := ""  ## page the main menu opens next time it loads: "ultime", "ultime_equipe", "equipe:<map id>"
var scene_queued := false  ## a scene change is already on its way (the boot scene then leaves it be)


## Window shapes the painted scenery can fill (battlefield 2560x1440 + margin 320/160 around it, see
## compose_map.BLEED). Inside this range the view expands (more scenery, HUD on the real edges); beyond it
## the whole layout is letterboxed instead, so nothing is ever cut.
const MIN_ASPECT := 2560.0 / (1440.0 + 320.0)
const MAX_ASPECT := (2560.0 + 640.0) / 1440.0


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	get_window().size_changed.connect(_fit_aspect)
	for a in OS.get_cmdline_user_args():  # development: a phone's shape on a PC (--window=2400x1080 --touch)
		if a.begins_with("--window="):
			var wh := a.trim_prefix("--window=").split("x")
			if wh.size() == 2:
				var want := Vector2i(int(wh[0]), int(wh[1]))
				get_window().size = want
				(func(): get_window().size = want).call_deferred()  # the system may resize it once shown
	if UITheme.is_touch() or DisplayServer.is_touchscreen_available():
		add_child(TouchScroll.new())
	_fit_aspect()
	_camera_keys()
	add_child(GamepadCursor.new())  # the controller drives a pointer (EX-291)
	cursor_fx = CursorFx.new()  # clicks and drags answer under the pointer (EX-425)
	add_child(cursor_fx)
	apply_mouse_cursor()
	# every button of the game answers with the client's click sound
	get_tree().node_added.connect(func(n: Node):
		if n is ScrollContainer:
			n.add_to_group(TouchScroll.GROUP)  # finger scrolling (EX-286)
		if n is Button and UITheme.is_touch():
			_touch_size.call_deferred(n)
		if n is BaseButton:
			var b := n as BaseButton
			b.pressed.connect(func(): Audio.event("ui_click"))
			if b is Button:
				b.button_down.connect(func(): ButtonRipple.spawn(b))  # a soft wave from the finger (EX-357)
			if b is Button and UITheme.is_touch():
				# a finger does not hover: no rise that would stay stuck after the tap (EX-285)
				b.button_down.connect(func(): _button_scale(b, 0.96))
				b.button_up.connect(func(): _button_scale(b, 1.0))
			elif b is Button:
				# modern feel: buttons rise a little under the pointer and sink when pressed
				b.mouse_entered.connect(func(): _button_scale(b, 1.04))
				b.mouse_exited.connect(func(): _button_scale(b, 1.0))
				b.button_down.connect(func(): _button_scale(b, 0.97))
				b.button_up.connect(func(): _button_scale(b, 1.04 if b.is_hovered() else 1.0)))
	var args := OS.get_cmdline_user_args() + OS.get_cmdline_args()
	dev_mode = OS.is_debug_build() or "--dev" in args
	if "--background" in args:
		# automated tests while the player uses the PC: the window never takes the focus and sits off every screen
		# (launch with --position 20000,20000 so it is never seen); it still renders, so captures keep working
		var w := get_window()
		w.set_flag(Window.FLAG_NO_FOCUS, true)
		w.unfocusable = true
		w.position = Vector2i(20000, 20000)
	for a in args:
		if a.begins_with("--displaytest"):
			add_child(load("res://src/dev/display_test.gd").new())
		if a.begins_with("--charcmp"):
			var cmp: Node = load("res://src/dev/char_compare.gd").new()
			(func(): get_tree().root.add_child(cmp); get_tree().current_scene.queue_free()).call_deferred()
	if "--profile" in args:
		add_child(load("res://src/dev/profile_probe.gd").new())
	if "--savetest" in args:
		add_child(load("res://src/dev/save_test.gd").new())
	if "--resumetest" in args:
		add_child(load("res://src/dev/resume_test.gd").new())
	if "--touchtest" in args:
		add_child(load("res://src/dev/touch_test.gd").new())
	if "--padtest" in args:
		add_child(load("res://src/dev/pad_test.gd").new())
	if "--texpackcheck" in args:
		add_child(load("res://src/dev/texpack_check.gd").new())
	if "--clickaudit" in args:
		add_child(load("res://src/dev/click_audit.gd").new())
	if Array(args).any(func(a): return a.begins_with("--mapshots=")):
		add_child(load("res://src/dev/map_shots.gd").new())
	if "--audiotest" in args:
		add_child(load("res://src/dev/audio_test.gd").new())
	if "--preview" in args:
		queue_scene("res://scenes/dev/spell_preview.tscn")
	for a in args:
		if a.begins_with("--hero="):
			hero_id = a.trim_prefix("--hero=")
		if a.begins_with("--classes="):
			team = Array(a.trim_prefix("--classes=").split(",")).slice(0, TEAM_SIZE)
	for a in args:
		if a.begins_with("--map="):
			current_map = a.trim_prefix("--map=")
			scene_queued = true
			start_map.call_deferred(current_map)


func start_map(map_id: String) -> void:
	current_map = map_id
	set_speed(1.0)
	get_tree().paused = false
	goto("res://scenes/level.tscn")


var leave_t0 := 0  ## development (--leavetest): when the battle was left, to time the way back to the menu (EX-355)


func to_menu() -> void:
	if "--leavetest" in OS.get_cmdline_user_args():
		leave_t0 = Time.get_ticks_msec()
		print("[leavetest] retour au menu demandé")
	set_speed(1.0)
	get_tree().paused = false
	locked_team_size = 0
	goto("res://scenes/main_menu.tscn")


func set_speed(s: float) -> void:
	speed = s
	Engine.time_scale = s


## Classes the player may build on a map: the map's list if any, else every class whose sprites were built.
const TEAM_SIZE := 4
## The four classes chosen for the battle (team selection screen; --classes=a,b,c,d in development).
var team: Array = []
var hero_id := ""  ## hero chosen for the battle (preparation screen; --hero=id in development)
var challenge := ""  ## "" (normal), "heroique" or "fer" (EX-169)
var resume := false  ## the battle about to load picks up its checkpoint (a battle left on pause, EX-255)


func chosen_hero() -> String:
	if hero_id == "none":  # development: a battle without hero (balance measures, --hero=none)
		return ""
	var dev := Array(OS.get_cmdline_user_args()).any(func(a: String) -> bool: return a == "--autoplay" or a.begins_with("--battleshots="))
	if DB.heroes.has(hero_id) and dev:
		return hero_id  # the bot (balance measures) and the battle captures may play any hero, locked or not
	for h in [hero_id, String(Save.data.get("last_hero", ""))] + DB.hero_order:
		if h != "" and DB.heroes.has(h) and Save.hero_unlocked(h):
			return h
	return ""


var locked_team_size := 0  ## a locked team (a run's, a battle on pause) keeps its own size, whatever the mode (EX-372)


func team_size() -> int:
	if locked_team_size > 0:
		return locked_team_size
	return int(DB.progression.get("challenges", {}).get(challenge, {}).get("team_size", TEAM_SIZE))


func available_classes(map: Dictionary) -> Array:
	var allowed: Array = Save.allowed_classes(map)
	var picked: Array = team if not team.is_empty() else Save.data.get("last_team", [])
	var out: Array = []
	for key in picked:
		if allowed.has(key) and DB.classes.has(key) and out.size() < team_size():
			out.append(key)
	for key in ["cra", "feca", "osamodas", "enutrof"] + allowed:  # default team when none was chosen
		if out.size() >= team_size():
			break
		if allowed.has(key) and not out.has(key):
			out.append(key)
	return out


## Changes the scene. Outside the browser it is drawn by a Stage, at the chosen resolution (EX-281, D103).
## On a touch screen no button is shorter than a thumb can hit (EX-290); set once the button is built.
## A pointer in the game's style instead of the system's (EX-305), sized for the screen; brighter over what can be
## clicked. The Tofu's white glove by default, or another hand or the golden arrow chosen in the options (EX-330).
## Not on a touch screen, which has no pointer.
const HAND_HOT := Vector2(0.089, 0.0685)  ## the fingertip, as a fraction of the size (printed by tools/build/cursor.py)


const CURSOR_PX := [24, 32, 40, 48, 56, 64, 80, 96, 128]  ## sizes of the pointer images (tools/build/cursor.py)


## The pointer's images, also drawn by the controller's pointer (EX-371): {"arrow": tex, "point": tex, "hot": px}.
var cursor_images := {}
var cursor_fx: CursorFx


func apply_mouse_cursor() -> void:
	var h := DisplayServer.screen_get_size().y
	var base := 64 if h >= 2000 else (48 if h >= 1300 else 32)
	# the size chosen in the options (EX-342), drawn at the nearest size baked by tools/build/cursor.py
	var want: float = base * float(Settings.CURSOR_SCALES[Settings.cursor_size])
	var px := 32
	for s in CURSOR_PX:
		if absf(s - want) < absf(px - want):
			px = s
	var style := Settings.cursor
	var hot := Vector2(2, 2) * px / 32.0 if style == "fleche" else (HAND_HOT * px).round()
	var prefix := "" if style == "fleche" else style + "_"
	cursor_images = {"hot": hot}
	for pair in [["arrow", Input.CURSOR_ARROW], ["point", Input.CURSOR_POINTING_HAND]]:
		var tex := load("res://assets/gen/ui/cursor/%s%s_%d.png" % [prefix, pair[0], px]) as Texture2D
		if tex:
			cursor_images[pair[0]] = tex
			if not UITheme.is_touch():  # a touch screen has no mouse pointer (the controller's is still drawn)
				Input.set_custom_mouse_cursor(tex, pair[1], hot)
	# pushed in while the button is held, the closed hand of a drag (EX-425; the arrow borrows the glove's fist)
	var press := load("res://assets/gen/ui/cursor/%spress_%d.png" % [prefix, px]) as Texture2D
	var grab := load("res://assets/gen/ui/cursor/%s_grab_%d.png" % ["gant" if style == "fleche" else style, px]) as Texture2D
	if press:
		cursor_images["press"] = press
	if grab:
		cursor_images["grab"] = grab
	if cursor_fx:
		cursor_fx._apply_shapes()


func _touch_size(b: Button) -> void:
	if not is_instance_valid(b):
		return
	if b.custom_minimum_size.y < UITheme.TOUCH_MIN_BUTTON:
		b.custom_minimum_size.y = UITheme.TOUCH_MIN_BUTTON
	if b.text.length() <= 2 and b.custom_minimum_size.x < UITheme.TOUCH_MIN_BUTTON:
		b.custom_minimum_size.x = UITheme.TOUCH_MIN_BUTTON  # a pictogram alone (close, pause)


func goto(path: String) -> void:
	scene_queued = true
	if OS.has_feature("web") or "--nostage" in OS.get_cmdline_user_args():
		get_tree().change_scene_to_file(path)
		return
	var packed: PackedScene = load(path)
	get_tree().change_scene_to_node(Stage.new(packed.instantiate()))


func queue_scene(path: String) -> void:
	scene_queued = true
	goto.call_deferred(path)


## The scene being played (menu, battle), inside its Stage or not.
func scene() -> Node:
	var cs := get_tree().current_scene
	return (cs as Stage).scene if cs is Stage else cs


## The current scene again (language changed).
func reload_scene() -> void:
	var cs := scene()
	if cs and cs.scene_file_path != "":
		goto(cs.scene_file_path)


func _fit_aspect() -> void:
	var w := get_window()
	var aspect := float(w.size.x) / maxf(float(w.size.y), 1.0)
	var mode := Window.CONTENT_SCALE_ASPECT_EXPAND
	if aspect < MIN_ASPECT - 0.001 or aspect > MAX_ASPECT + 0.001:
		mode = Window.CONTENT_SCALE_ASPECT_KEEP
	# a bigger interface (touch screen EX-285, computer EX-301) through a smaller base size, only while the view
	# expands: letterboxed ("keep", 4:3 browsers and tablets) with a base other than the project's 2560x1440,
	# the browser drew the page stretched over the whole canvas but read clicks as if it had bands, so no
	# button could be pressed (EX-308, D115). Letterboxed screens keep the plain 2560x1440 layout.
	var ui := UITheme.ui_scale() if mode == Window.CONTENT_SCALE_ASPECT_EXPAND else 1.0
	var base := Vector2i(roundi(2560.0 / ui), roundi(1440.0 / ui))
	if w.content_scale_size == base and w.content_scale_aspect == mode:
		return
	w.content_scale_size = base
	w.content_scale_aspect = mode
	if OS.has_feature("web"):
		# the browser applies a change made while the page is being resized with the old frame (drawn without its
		# bands, clicks read with them: EX-308); the same settings again a frame later put both right
		await get_tree().process_frame
		await get_tree().process_frame
		w.content_scale_size = w.content_scale_size
		w.content_scale_aspect = w.content_scale_aspect


## Camera keys, by physical position (W/A/S/D = Z/Q/S/D on an AZERTY keyboard) and arrows.
func _camera_keys() -> void:
	var keys := {
		"cam_left": [KEY_A, KEY_LEFT], "cam_right": [KEY_D, KEY_RIGHT],
		"cam_up": [KEY_W, KEY_UP], "cam_down": [KEY_S, KEY_DOWN],
		"cam_zoom_in": [KEY_KP_ADD, KEY_EQUAL, KEY_PAGEUP], "cam_zoom_out": [KEY_KP_SUBTRACT, KEY_MINUS, KEY_PAGEDOWN],
		"cam_reset": [KEY_HOME],
		# actions of the battle (EX-252): player spells, the hero's special spell, sending the hero
		"spell_1": [KEY_1, KEY_KP_1], "spell_2": [KEY_2, KEY_KP_2], "hero_special": [KEY_F, KEY_3, KEY_KP_3], "hero_move": [KEY_H],
		"call_wave": [KEY_N],  # start the battle / call the next wave (EX-259)
	}
	for action in keys:
		if InputMap.has_action(action):
			continue
		InputMap.add_action(action)
		for k in keys[action]:
			var ev := InputEventKey.new()
			ev.physical_keycode = k
			InputMap.action_add_event(action, ev)
	# the controller's buttons (EX-291, D107); A, B, the sticks and the D-pad belong to its pointer (GamepadCursor)
	var pad := {
		"call_wave": JOY_BUTTON_X, "hero_special": JOY_BUTTON_Y,
		"spell_1": JOY_BUTTON_LEFT_SHOULDER, "spell_2": JOY_BUTTON_RIGHT_SHOULDER,
		"pause_menu": JOY_BUTTON_START, "speed_toggle": JOY_BUTTON_BACK,
		"hero_move": JOY_BUTTON_LEFT_STICK, "cam_reset": JOY_BUTTON_RIGHT_STICK,
	}
	for action in pad:
		var jb := InputEventJoypadButton.new()
		jb.device = -1
		jb.button_index = pad[action]
		InputMap.action_add_event(action, jb)
	# Godot's own menu actions (focus moves, accept, cancel) answer to the controller too: they would act twice
	# (and on an invisible focus), the pointer already clicks and goes back
	for action in InputMap.get_actions():
		if String(action).begins_with("ui_"):
			for ev in InputMap.action_get_events(action):
				if ev is InputEventJoypadButton or ev is InputEventJoypadMotion:
					InputMap.action_erase_event(action, ev)


## F11 toggles fullscreen anywhere (menus, battle, paused) (EX-129).
func _input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_F11:
		Settings.set_fullscreen(not Settings.fullscreen)
		get_viewport().set_input_as_handled()


func _button_scale(b: Button, k: float) -> void:
	if b.disabled and k > 1.0:
		return
	if k > 1.0 and b.has_meta("no_grow"):
		return  # a header's button stays inside its banner: its hover style lights it instead (EX-377)
	if k > 1.0:
		# a button in a scrolling list fills its width: growing would push it out of the list (EX-273), its
		# hover style is enough; a wide button grows by a few pixels at most, not 4 % of its width
		var p := b.get_parent()
		while p:
			if p is ScrollContainer:
				k = 1.0
				break
			p = p.get_parent()
		k = 1.0 + (k - 1.0) * minf(1.0, 360.0 / maxf(b.size.x, 1.0))
	b.pivot_offset = b.size / 2.0
	var prev: Variant = b.get_meta("scale_tween") if b.has_meta("scale_tween") else null
	if prev is Tween and (prev as Tween).is_valid():
		(prev as Tween).kill()
	var tw := b.create_tween()
	tw.tween_property(b, "scale", Vector2.ONE * k, 0.12).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	b.set_meta("scale_tween", tw)
