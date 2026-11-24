extends Node2D
## Character sharpness comparison (--charcmp=dir): the same outfit from several atlases, drawn on the
## real map at the game's scale, captured in fullscreen. Atlases live in assets/gen/_cmp/.

const ATLASES := ["osa_old", "osa_ss", "osa_d1"]
const LABELS := ["actuel (densité 1,5)", "suréchantillonné 4×4 (densité 1,5)", "suréchantillonné, 1 texel = 1 pixel"]

var shots_dir := ""


func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--charcmp="):
			shots_dir = a.trim_prefix("--charcmp=")
	var bg := Sprite2D.new()
	bg.texture = load("res://assets/gen/maps/astrub_fields.png")
	bg.centered = false
	bg.scale = Vector2.ONE / 1.5
	bg.position = Vector2(-320, -160)
	add_child(bg)
	for i in ATLASES.size():
		var at := Atlas.load_from("res://assets/gen/_cmp/%s.json" % ATLASES[i])
		for j in 2:
			var s := FlashSprite.new()
			s.set_atlas(at)
			s.play("static_R" if j == 0 else "anim1_R", true)
			s.position = Vector2(700 + i * 520 + j * 170, 760)
			add_child(s)
		var l := Label.new()
		l.text = LABELS[i]
		l.position = Vector2(560 + i * 520, 820)
		l.add_theme_font_size_override("font_size", 26)
		add_child(l)
	_run.call_deferred()


func _run() -> void:
	DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_FULLSCREEN)
	await get_tree().create_timer(2.0).timeout
	var img := get_viewport().get_texture().get_image()
	img.save_png(shots_dir + "/charcmp.png")
	get_tree().quit()
