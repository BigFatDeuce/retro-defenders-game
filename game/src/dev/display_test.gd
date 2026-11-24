extends Node
## Display framing test (--displaytest[=dir]): windowed, maximized and fullscreen in turn.
## For each mode prints the screen, window and visible-rect sizes, checks that the whole 2560x1440 layout
## and every HUD control are inside the visible area, and saves a screenshot.

var shots_dir := ""
var _fails := 0


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--displaytest="):
			shots_dir = a.trim_prefix("--displaytest=")
			DirAccess.make_dir_recursive_absolute(shots_dir)
	_run.call_deferred()


func _run() -> void:
	var scr := DisplayServer.window_get_current_screen()
	print("[display] écran %s, zone utilisable %s, échelle %.2f, dpi %d" % [DisplayServer.screen_get_size(scr),
		DisplayServer.screen_get_usable_rect(scr).size, DisplayServer.screen_get_scale(scr), DisplayServer.screen_get_dpi(scr)])
	await _wait(3.0)  # the first menu page slides in (a capture during the slide saw it 14 px low)
	var lv0 := Game.scene() as Level
	if lv0:  # framing is checked at zoom 1 (the default view is zoomed in on purpose)
		lv0.zoom = 1.0
		lv0.zoom_target = 1.0
		lv0.cam_center = Level.LAYOUT / 2.0
		lv0._apply_camera()
	var modes := [["fenetre", DisplayServer.WINDOW_MODE_WINDOWED], ["maximise", DisplayServer.WINDOW_MODE_MAXIMIZED],
			["plein_ecran", DisplayServer.WINDOW_MODE_FULLSCREEN], ["fenetre_retour", DisplayServer.WINDOW_MODE_WINDOWED]]
	if "--background" in OS.get_cmdline_user_args() + OS.get_cmdline_args():
		# run while the player uses the PC (EX-202): maximized and fullscreen would take a screen over, so only
		# window sizes are tried, off screen; the two other modes need a run without --background
		modes = [["fenetre", DisplayServer.WINDOW_MODE_WINDOWED]]
		print("[display] arrière-plan : modes maximisé et plein écran non essayés")
	for mode in modes:
		DisplayServer.window_set_mode(mode[1])
		await _wait(1.5)
		_report(mode[0])
	for size in [Vector2i(1280, 720), Vector2i(1600, 1200), Vector2i(2400, 900), Vector2i(1920, 1080), Vector2i(1366, 768), Vector2i(2560, 1080)]:
		DisplayServer.window_set_size(size)
		await _wait(1.0)
		_report("fenetre_%dx%d" % [size.x, size.y])
	print("[display] %s" % ("OK" if _fails == 0 else "%d ECHEC(S)" % _fails))
	get_tree().quit(1 if _fails > 0 else 0)


func _wait(sec: float) -> void:
	await get_tree().create_timer(sec, true, false, true).timeout


func _report(name: String) -> void:
	var win := DisplayServer.window_get_size()
	var pos := DisplayServer.window_get_position()
	var usable := DisplayServer.screen_get_usable_rect(DisplayServer.window_get_current_screen())
	var vis := get_viewport().get_visible_rect()
	var ok_layout := vis.encloses(Rect2(Vector2.ZERO, Vector2(2560, 1440) / UITheme.ui_scale())) or _layout_fits(vis)
	var outside: Array = []
	for c in get_tree().root.find_children("*", "Control", true, false):
		var ctl := c as Control
		if not ctl.is_visible_in_tree() or ctl.size == Vector2.ZERO or ctl.get_parent() is Container:
			continue
		var r := ctl.get_global_rect()
		if not vis.grow(1.0).encloses(r):
			outside.append("%s %s" % [ctl.name, r])
	# (in a background run the window is parked off every screen on purpose: the criterion does not apply)
	var parked := "--background" in OS.get_cmdline_user_args() + OS.get_cmdline_args()
	var on_screen := parked or Rect2i(pos, win).intersection(usable).size == win or name == "plein_ecran" or name.begins_with("fenetre_")
	# battlefield fully visible and scenery covering the whole window (no empty band)
	var lv := Game.scene() as Level
	var field_ok := true
	var bg_cover := 1.0
	if lv != null:
		var field := Rect2(lv.view_offset, Level.LAYOUT)
		field_ok = vis.grow(0.5).encloses(field)
		if lv.background.texture:
			var bg := Rect2(lv.background.position + lv.view_offset, lv.background.texture.get_size() * lv.background.scale)
			bg_cover = bg.intersection(vis).get_area() / vis.get_area()
		if get_window().content_scale_aspect == Window.CONTENT_SCALE_ASPECT_KEEP:
			print("[display]   (format hors plage : bandes noires, mise en page 2560x1440 entière)")
		ok_layout = ok_layout and field_ok and bg_cover > 0.999
	print("[display] %s : fenêtre %s, visible %s, champ de bataille visible %s, décor couvrant %.1f %%, contrôles hors champ %d %s, fenêtre dans l'écran %s" % [
		name, win, vis.size, field_ok, bg_cover * 100.0, outside.size(), outside.slice(0, 4), on_screen])
	if not ok_layout or not outside.is_empty() or not on_screen:
		_fails += 1
	if shots_dir != "":
		var img := get_viewport().get_texture().get_image()
		img.save_png("%s/%s.png" % [shots_dir, name])


## The visible rect may be wider or taller than 2560x1440 ("expand"), never smaller in either axis.
func _layout_fits(vis: Rect2) -> bool:
	# the interface's scale (x1.15 on a computer, more on a touch screen) shrinks the root's view by as much
	var need := Vector2(2560, 1440) / UITheme.ui_scale() - Vector2.ONE
	return vis.size.x >= need.x and vis.size.y >= need.y and vis.position.x <= 0.5 and vis.position.y <= 0.5
