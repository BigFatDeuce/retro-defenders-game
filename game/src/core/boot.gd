extends Node
## First scene of the game (EX-281, D103): opens the main menu through Game.goto, so that it is drawn at the
## chosen resolution like every other scene (the engine would put run/main_scene straight in the root).
## Loading screen (EX-346, D127): while the menu loads on a thread, a Tofu runs along the bar, chased by a
## Bouftou (the game's own sprites), with a funny line; the browser shows the same chase while it downloads
## (tools/build/web_shell.html). Tests (any argument) and the browser go straight to the menu.

const MENU := "res://scenes/main_menu.tscn"
const MIN_TIME := 1.8  ## seconds the chase lasts at least: long enough to be seen, short enough not to wait
const TIPS := [
	"Le Tofu court chercher le jeu…",
	"Le Bouftou n'a pas compris qu'il ne le rattrapera jamais.",
	"Affûtage des flèches de Crâ…",
	"Ouverture des portes d'Astrub…",
	"Les Iops chargent. Sans réfléchir, comme d'habitude.",
	"On recompte les kamas, au cas où…",
	"Le Tofu ne s'arrête jamais. Jamais.",
]

var _t := 0.0
var _shown := 0.0
var _done := false
var _layer: CanvasLayer
var _root: Control
var _track: Panel
var _fill: Panel
var _tofu: FlashSprite
var _bouf: FlashSprite
var _pct: Label
var _menu: Resource  ## the loaded menu, held so that Game.goto finds it in the cache


func _ready() -> void:
	# checked when it runs, not now: a test started in Game._ready (--resumetest) may open its battle first
	var args := OS.get_cmdline_user_args()
	var skip := not args.is_empty() and not "--bootanim" in args  # --bootanim: the chase, for its captures
	if OS.has_feature("web") or skip or DB.atlas("loading", "m1558") == null:
		(func():
			if not Game.scene_queued:
				Game.goto(MENU)).call_deferred()
		return
	ResourceLoader.load_threaded_request(MENU)
	_build()


func _build() -> void:
	_layer = CanvasLayer.new()
	add_child(_layer)
	_root = Control.new()
	_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	_layer.add_child(_root)
	var bg := TextureRect.new()
	var g := GradientTexture2D.new()
	g.fill = GradientTexture2D.FILL_RADIAL
	g.fill_from = Vector2(0.5, 0.38)
	g.fill_to = Vector2(1.1, 1.0)
	g.gradient = Gradient.new()
	g.gradient.set_color(0, Color("3a2b1c"))
	g.gradient.set_color(1, Color("0f0b08"))
	bg.texture = g
	bg.stretch_mode = TextureRect.STRETCH_SCALE
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	_root.add_child(bg)
	var logo := TextureRect.new()
	logo.texture = load("res://assets/brand/logo.png")
	logo.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	logo.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	logo.name = "Logo"
	_root.add_child(logo)
	_track = Panel.new()
	_track.add_theme_stylebox_override("panel", _box(Color("1a120b"), Color("7a5428"), 4))
	_track.clip_contents = true
	_root.add_child(_track)
	_fill = Panel.new()
	_fill.add_theme_stylebox_override("panel", _box(Color("e9a93a"), Color("ffe08a"), 0))
	_track.add_child(_fill)
	_bouf = _runner(1566, 2.1)
	_tofu = _runner(1558, 2.4)
	_pct = _text("0 %", 40, UITheme.BRIGHT_GOLD)
	var tip := _text(tr(TIPS[randi() % TIPS.size()]), 32, UITheme.PARCHMENT)
	tip.name = "Tip"
	_root.resized.connect(_layout)
	_layout.call_deferred()


func _box(c: Color, rim: Color, w: int) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = c
	s.border_color = rim
	s.set_border_width_all(w)
	s.set_corner_radius_all(18)
	return s


func _runner(gfx: int, k: float) -> FlashSprite:
	var s := FlashSprite.new()
	s.set_atlas(DB.atlas("loading", "m%d" % gfx))  # baked at x4: never enlarged on screen (EX-354)
	s.play("walk_R", true, true)
	s.scale = Vector2(k, k)
	_root.add_child(s)
	return s


func _text(t: String, size: int, c: Color) -> Label:
	var l := Label.new()
	l.text = t
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.add_theme_font_override("font", UITheme.title_font(700))
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", c)
	l.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.8))
	l.add_theme_constant_override("outline_size", 8)
	_root.add_child(l)
	return l


func _layout() -> void:
	var s := _root.size
	var logo := _root.get_node("Logo") as Control
	logo.size = Vector2(minf(s.x * 0.5, 900.0), s.y * 0.4)
	logo.position = Vector2((s.x - logo.size.x) / 2.0, s.y * 0.1)
	var w := minf(s.x * 0.62, 1300.0)
	_track.size = Vector2(w, 34)
	_track.position = Vector2((s.x - w) / 2.0, s.y * 0.7)
	_pct.size = Vector2(s.x, 50)
	_pct.position = Vector2(0, _track.position.y + 52)
	var tip := _root.get_node("Tip") as Control
	tip.size = Vector2(s.x, 50)
	tip.position = Vector2(0, _track.position.y + 108)
	_place()


func _place() -> void:
	var w := _track.size.x
	_fill.size = Vector2(maxf(w * _shown, 0.0), _track.size.y)
	var x := _track.position.x + w * _shown
	var y := _track.position.y + 2.0
	var phase := fmod(_t, 2.6)  # a hop every 2.6 s, like the browser's
	var hop := sin((phase - 2.0) / 0.6 * PI) if phase > 2.0 else 0.0
	_tofu.position = Vector2(x, y - 46.0 * hop)
	_bouf.position = Vector2(x - 260.0 + 40.0 * sin(_t * 1.8), y)


func _process(delta: float) -> void:
	if _layer == null or _done:
		return
	_t += delta
	var real := 0.0
	var prog := []
	var st := ResourceLoader.load_threaded_get_status(MENU, prog)
	if st == ResourceLoader.THREAD_LOAD_LOADED:
		real = 1.0
	elif not prog.is_empty():
		real = float(prog[0])
	if st == ResourceLoader.THREAD_LOAD_FAILED or st == ResourceLoader.THREAD_LOAD_INVALID_RESOURCE:
		_leave()  # Game.goto loads it the usual way and reports the error
		return
	var goal := minf(real, _t / MIN_TIME)
	_shown = move_toward(_shown, goal, delta * 1.6)
	_pct.text = "%d %%" % int(_shown * 100.0)
	_place()
	if st == ResourceLoader.THREAD_LOAD_LOADED and _shown >= 0.999:
		_menu = ResourceLoader.load_threaded_get(MENU)
		_leave()


func _leave() -> void:
	_done = true
	if not Game.scene_queued:
		Game.goto(MENU)
