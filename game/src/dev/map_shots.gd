extends Node
## Development: a picture of every campaign map, the whole battlefield without the interface (EX-292).
## godot --path game -- --mapshots=<folder> [--window=2560x1440]

var _dir := ""


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--mapshots="):
			_dir = a.trim_prefix("--mapshots=")
	DirAccess.make_dir_recursive_absolute(_dir)
	_run.call_deferred()


func _run() -> void:
	await get_tree().create_timer(1.0).timeout
	var maps: Array = []
	for m in DB.campaign.get("maps", []):
		if m.get("playable", false):
			maps.append(m["id"])
	var i := 0
	for id in maps:
		i += 1
		Game.start_map(id)
		var level: Level = null
		for f in 900:
			await get_tree().process_frame
			if Game.scene() is Level and (Game.scene() as Level).world != null and (Game.scene() as Level).map_id == id:
				level = Game.scene()
				break
		if level == null:
			print("[mapshots] %s : pas chargée" % id)
			continue
		for hud in level.find_children("*", "Hud", true, false):
			(hud as CanvasLayer).visible = false
		for f in 90:
			await get_tree().process_frame
		# the whole painted battlefield, even where the camera never goes (the game crops it to the screen's shape)
		var vis := level.get_viewport().get_visible_rect().size
		var full: Rect2 = level._painted_rect()
		var k := minf(vis.x / full.size.x, vis.y / full.size.y)
		level.get_viewport().canvas_transform = Transform2D(0.0, Vector2.ONE * k, 0.0, vis / 2.0 - full.get_center() * k)
		for f in 3:
			await get_tree().process_frame
		await RenderingServer.frame_post_draw
		var path := _dir.path_join("%02d_%s.png" % [i, id])
		get_viewport().get_texture().get_image().save_png(path)
		print("[mapshots] %s" % path)
	get_tree().quit()
