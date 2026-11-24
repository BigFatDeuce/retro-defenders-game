extends Node
## Player options, saved to user://settings.cfg.
## Each kind of change has its own signal: moving a volume slider only touches its bus,
## it never reaches the music players (no restart, no crossfade).

signal volume_changed(bus: String)
signal music_mode_changed
signal display_changed

const PATH := "user://settings.cfg"
const TEST_PATH := "user://settings_test.cfg"  ## where automated tests (--background) save: never the player's file


static func save_path() -> String:
	return TEST_PATH if "--background" in OS.get_cmdline_user_args() else PATH


const BUSES := ["Master", "Music", "SFX", "UI"]
const SAVE_DELAY := 0.6  ## seconds after the last change (sliders save once they settle)

var music_mode := "client"  ## "client" (musiques du jeu) | "hd" (collection CD)
var volume := {"Master": 0.9, "Music": 0.7, "SFX": 0.85, "UI": 0.8}  ## slider positions 0..1
var fullscreen := false
var show_damage_numbers := true
var colorblind := false  ## colour-blind palette (EX-368)
var reduce_motion := false  ## interface entrances and bounces shortened or skipped (EX-401)
var game_speed_default := 1.0
## optional visual effects (EX-114/EX-117/EX-127): vignette and ambient particles on by default
var screen_fx := {"vignette": true, "ambient": true}  ## the glitch bursts are gone (EX-344)
var screen_shake := 1  ## 0 none, 1 reduced (default, EX-343), 2 full (EX-311)
const SHAKE_FACTOR := [0.0, 0.35, 1.0]
## mouse pointer (EX-330): one of the four Dofus-style pointing hands (tools/build/cursor_hands.py) or the arrow
const CURSORS := ["tofu", "gant", "or", "iop", "fleche"]
var cursor := "tofu"
## size of the mouse pointer (EX-342): a factor of the size fitted to the screen
const CURSOR_SCALES := [0.75, 1.0, 1.25, 1.5, 2.0]
var cursor_size := 1
var retro_filter := 0  ## ScreenFx.FILTERS index (0 = none); only one filter at a time
## Performance (EX-281, D103): the resolution the game is drawn at (height in pixels, the width follows the
## window's shape), the quality of the effects (0 low, 1 medium, 2 high) and a frame-rate cap (0 = none).
const RESOLUTIONS := [720, 1080, 1440, 2160]
const WEB_RESOLUTIONS := [720, 1080]  ## the browser version offers these two only
const QUALITIES := ["Basse", "Moyenne", "Élevée"]
const FPS_CAPS := [30, 60, 0]
var resolution := 1080
var quality := 2
var fps_cap := 0

signal performance_changed

var _save_timer: Timer


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_save_timer = Timer.new()
	_save_timer.one_shot = true
	_save_timer.wait_time = SAVE_DELAY
	_save_timer.timeout.connect(save)
	if "--colorblind" in OS.get_cmdline_user_args():  # development: captures in the colour-blind palette (EX-368)
		UITheme.set_colorblind(true)
	add_child(_save_timer)
	var cfg := ConfigFile.new()
	if cfg.load(PATH) == OK:
		var m := String(cfg.get_value("audio", "music_mode", music_mode))
		music_mode = m if m in ["client", "hd"] else "client"
		for bus in BUSES:
			volume[bus] = clampf(float(cfg.get_value("audio", bus, volume[bus])), 0.0, 1.0)
		fullscreen = bool(cfg.get_value("display", "fullscreen", fullscreen))
		if "--background" in OS.get_cmdline_user_args():
			fullscreen = false  # automated tests: always windowed, whatever the player chose (kept in their file)
		show_damage_numbers = bool(cfg.get_value("game", "damage_numbers", show_damage_numbers))
		colorblind = bool(cfg.get_value("display", "colorblind", colorblind))
		reduce_motion = bool(cfg.get_value("display", "reduce_motion", reduce_motion))
		UITheme.set_colorblind(colorblind or "--colorblind" in OS.get_cmdline_user_args())
		var rev := int(cfg.get_value("effects", "rev", 0))
		retro_filter = int(cfg.get_value("effects", "filter", 1 if bool(cfg.get_value("effects", "crt", false)) else 0))
		if retro_filter < 0 or retro_filter > 2:
			retro_filter = 0  # a filter no longer offered (Game Boy, sépia, 16 couleurs, Doom): EX-261
		for k in screen_fx:
			if k == "vignette" and rev < 1:
				continue  # 0.6.1: vignette on by default, older saves stored it off
			screen_fx[k] = bool(cfg.get_value("effects", k, screen_fx[k]))
		_performance_defaults()  # a settings file from before 0.27 has no performance section
		resolution = int(cfg.get_value("performance", "resolution", resolution))
		quality = clampi(int(cfg.get_value("performance", "quality", quality)), 0, 2)
		fps_cap = int(cfg.get_value("performance", "fps_cap", fps_cap))
		screen_shake = clampi(int(cfg.get_value("effects", "screen_shake", screen_shake)), 0, 2)
		if rev < 2:
			screen_shake = 1  # 0.32: « Réduits » becomes the default, once for everyone (EX-343)
		cursor = String(cfg.get_value("display", "cursor", cursor))
		if cursor not in CURSORS:
			cursor = "tofu"
		cursor_size = clampi(int(cfg.get_value("display", "cursor_size", cursor_size)), 0, CURSOR_SCALES.size() - 1)
	else:
		_performance_defaults()
	if resolution not in resolutions():
		resolution = 1080
	if fps_cap not in FPS_CAPS:
		fps_cap = 0
	for bus in BUSES:
		_apply_bus(bus)
	_apply_display()
	for a in OS.get_cmdline_user_args():  # development: --fx=1,vignette (not saved)
		if a.begins_with("--fx="):
			for k in a.trim_prefix("--fx=").split(","):
				if k.is_valid_int():
					retro_filter = int(k)
				else:
					screen_fx[k] = true
	for a in OS.get_cmdline_user_args():  # development: resolution and quality of a measure (not saved)
		if a.begins_with("--res="):
			resolution = int(a.trim_prefix("--res="))
		if a.begins_with("--quality="):
			var q := a.trim_prefix("--quality=")
			quality = {"low": 0, "medium": 1, "high": 2}.get(q, int(q) if q.is_valid_int() else quality)
	_apply_fps()
	_apply_web_resolution()  # the saved choice wins over the page's own memory of it
	if "--nofx" in OS.get_cmdline_user_args():  # development: measure without post effects
		screen_fx = {"vignette": false, "ambient": false}
		retro_filter = 0
	add_child(ScreenFx.new())


## Slider position -> bus gain. Perceptual curve (gain = v²): half way is about -12 dB.
## Zero really mutes the bus instead of leaving it at a very low level.
static func slider_to_db(v: float) -> float:
	return linear_to_db(v * v) if v > 0.001 else -80.0


func set_volume(bus: String, v: float) -> void:
	v = clampf(v, 0.0, 1.0)
	if is_equal_approx(float(volume.get(bus, -1.0)), v):
		return
	volume[bus] = v
	_apply_bus(bus)
	volume_changed.emit(bus)
	request_save()


func set_music_mode(mode: String) -> void:
	if mode == music_mode or mode not in ["client", "hd"]:
		return
	music_mode = mode
	music_mode_changed.emit()
	request_save()


func set_fullscreen(on: bool) -> void:
	fullscreen = on
	_apply_display()
	display_changed.emit()
	request_save()


func set_retro_filter(i: int) -> void:
	retro_filter = i
	display_changed.emit()
	request_save()


func set_screen_fx(key: String, on: bool) -> void:
	screen_fx[key] = on
	display_changed.emit()
	request_save()


func set_cursor_size(i: int) -> void:
	cursor_size = clampi(i, 0, CURSOR_SCALES.size() - 1)
	Game.apply_mouse_cursor()
	request_save()


func set_cursor(v: String) -> void:
	if v not in CURSORS:
		return
	cursor = v
	Game.apply_mouse_cursor()
	request_save()


func set_screen_shake(v: int) -> void:
	screen_shake = clampi(v, 0, 2)
	request_save()


func set_damage_numbers(on: bool) -> void:
	show_damage_numbers = on
	request_save()


## Colour-blind palette (EX-368): elements, zones, health bars and good/bad signals. What is built from now on
## takes it; the menu reopens with it.
func set_colorblind(on: bool) -> void:
	colorblind = on
	UITheme.set_colorblind(on)
	display_changed.emit()
	request_save()


## First launch: lighter defaults where the device is weaker (browser, phone).
func _performance_defaults() -> void:
	resolution = 720 if OS.has_feature("mobile") else 1080
	quality = 1 if (OS.has_feature("web") or OS.has_feature("mobile")) else 2
	fps_cap = 60 if OS.has_feature("mobile") else 0


func resolutions() -> Array:
	return WEB_RESOLUTIONS if OS.has_feature("web") else RESOLUTIONS


## The size the game is drawn at: the chosen height, the shape of the game's view (the window's, or 16:9
## when it is letterboxed).
func render_size() -> Vector2i:
	var v := get_tree().root.get_visible_rect().size if is_inside_tree() else Vector2(16, 9)
	var aspect := v.x / maxf(v.y, 1.0)
	return Vector2i(roundi(resolution * aspect), resolution)


func quality_name() -> String:
	return ["low", "medium", "high"][quality]


## Quality of the effects at least q (1 medium, 2 high).
func fx(q: int) -> bool:
	return quality >= q


func set_resolution(h: int) -> void:
	if h == resolution or h not in resolutions():
		return
	resolution = h
	_apply_web_resolution()
	performance_changed.emit()
	request_save()


## The browser version draws its canvas at the chosen size: the page does it (export_game.py, RES_SHIM).
func _apply_web_resolution() -> void:
	if OS.has_feature("web"):
		JavaScriptBridge.eval("window.rdSetResolution && window.rdSetResolution(%d)" % resolution)


func set_quality(q: int) -> void:
	q = clampi(q, 0, 2)
	if q == quality:
		return
	quality = q
	performance_changed.emit()
	request_save()


func set_fps_cap(v: int) -> void:
	if v == fps_cap or v not in FPS_CAPS:
		return
	fps_cap = v
	_apply_fps()
	request_save()


func _apply_fps() -> void:
	Engine.max_fps = fps_cap


func _apply_bus(bus: String) -> void:
	var idx := AudioServer.get_bus_index(bus)
	if idx < 0:
		return
	var v := float(volume[bus])
	AudioServer.set_bus_volume_db(idx, slider_to_db(v))
	AudioServer.set_bus_mute(idx, v <= 0.001)


func _apply_display() -> void:
	if OS.has_feature("mobile") or Array(OS.get_cmdline_user_args()).any(func(x): return String(x).begins_with("--window=")):
		return  # a phone, or a test showing a phone's shape (Game, --window=)
	var mode := DisplayServer.WINDOW_MODE_FULLSCREEN if fullscreen else DisplayServer.WINDOW_MODE_WINDOWED
	if DisplayServer.window_get_mode() != mode:
		DisplayServer.window_set_mode(mode)


## Saves shortly after the last change (one write per slider gesture, keyboard and wheel included).
func request_save() -> void:
	if _save_timer != null and _save_timer.is_inside_tree():
		_save_timer.start()
	else:
		save()


func save() -> void:
	if _save_timer != null:
		_save_timer.stop()
	var cfg := ConfigFile.new()
	cfg.set_value("audio", "music_mode", music_mode)
	for bus in BUSES:
		cfg.set_value("audio", bus, volume[bus])
	cfg.set_value("display", "fullscreen", fullscreen)
	cfg.set_value("display", "language", I18n.lang)  # chosen in the options (I18n writes it too)
	cfg.set_value("game", "damage_numbers", show_damage_numbers)
	cfg.set_value("display", "colorblind", colorblind)
	cfg.set_value("display", "reduce_motion", reduce_motion)
	for k in screen_fx:
		cfg.set_value("effects", k, screen_fx[k])
	cfg.set_value("effects", "rev", 2)
	cfg.set_value("effects", "filter", retro_filter)
	cfg.set_value("effects", "screen_shake", screen_shake)
	cfg.set_value("display", "cursor", cursor)
	cfg.set_value("display", "cursor_size", cursor_size)
	cfg.set_value("performance", "resolution", resolution)
	cfg.set_value("performance", "quality", quality)
	cfg.set_value("performance", "fps_cap", fps_cap)
	cfg.save(save_path())


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST and _save_timer != null and not _save_timer.is_stopped():
		save()
