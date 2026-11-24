class_name Hud
extends CanvasLayer
## Battle interface and pointer interaction. Authored at the 2560x1440 reference scale; the root fills the
## visible area (wider or taller than 16:9 windows included), corner widgets are anchored to its real
## edges, and anything attached to the battlefield goes through _to_ui() (the battlefield is centred).

var level: Level
var root: Control
var _kamas: Label
var _lives: Label
var _wave: Label
var _speed_btn: Button
var _wave_badges: Array = []  ## the wave button (bottom centre)
var _wave_hover := false
var _wait_wave := -2   ## wave index whose countdown _wait_total measures
var _wait_total := 1.0
var _build_ring: RadialMenu
var _ring_slot: BuildSlot
var _panel: PanelContainer
var _selected: Node = null
var _spell_buttons: Dictionary = {}
var _targeting := ""  ## player spell waiting for a click on the map
var _boss_bar: Control
var _item_ui: ItemUI
var _hero_btn: Button
var _hero_mode := false
var _hint_from_mi := false
var _mi_hint: VBoxContainer
var _mi_name: Label
var _mi_desc: Label
var _boss: Enemy
var _tooltip: PanelContainer
var _pause: Control
var _tactical: Control  ## the pause to think (EX-298): veil, banner, Resume and Menu buttons
var _hint: Label


func _ready() -> void:
	layer = 10
	process_mode = Node.PROCESS_MODE_ALWAYS
	root = Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.theme = UITheme.get_theme()
	add_child(root)
	_build_lens()


func bind(p_level: Level) -> void:
	level = p_level
	_build_top_bar()
	_build_speed()
	_build_spells()
	_build_wave_badges()
	_build_hero_button.call_deferred()
	if Ganymede.should_show(level):  # the first map, not yet won: the tutorial's guide explains the rules (EX-299)
		(func(): root.add_child(Ganymede.new())).call_deferred()
		# and again at the first item: pause, then how to equip it and what it is for (EX-318)
		level.item_dropped.connect(func(_iid, _at):
			await get_tree().create_timer(3.3, true, false, true).timeout  # once the card has flown to the bag
			if is_instance_valid(level) and not level.finished:
				var g := Ganymede.new()
				g.pages = Ganymede.ITEM_PAGES
				root.add_child(g), CONNECT_ONE_SHOT)
	Save.achievement_unlocked.connect(_on_achievement)
	if DB.progression.get("challenges", {}).get(Game.challenge, {}).get("no_player_spells", false):
		for id in _spell_buttons:
			(_spell_buttons[id] as Control).visible = false
	_item_ui = ItemUI.new()
	_item_ui.level = level
	_item_ui.hud = self
	root.add_child(_item_ui)
	_build_boss_bar()
	_tooltip = PanelContainer.new()
	_tooltip.visible = false
	_tooltip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_tooltip.z_index = 100
	root.add_child(_tooltip)
	_hint = UITheme.outlined("", 30)
	_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	root.add_child(_hint)
	_hint.set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM, Control.PRESET_MODE_MINSIZE, 140)
	_hint.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_hint.grow_vertical = Control.GROW_DIRECTION_BEGIN
	# a map element under the pointer: its name on top in its colour, what it does below (EX-317)
	_mi_hint = VBoxContainer.new()
	_mi_hint.add_theme_constant_override("separation", 2)
	_mi_hint.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_mi_hint.visible = false
	_mi_name = UITheme.outlined("", 50, UITheme.BRIGHT_GOLD)  # big and near the middle of the screen (EX-363)
	_mi_name.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_mi_hint.add_child(_mi_name)
	_mi_desc = UITheme.outlined("", 36)
	_mi_desc.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_mi_desc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART  # two short lines rather than one across the wave button
	_mi_desc.custom_minimum_size.x = 1150.0
	_mi_hint.add_child(_mi_desc)
	# a soft dark plate behind the two lines: readable over any ground
	var plate := StyleBoxFlat.new()
	plate.bg_color = Color(0.06, 0.04, 0.02, 0.55)
	plate.set_corner_radius_all(26)
	plate.shadow_color = Color(0, 0, 0, 0.25)
	plate.shadow_size = 18
	plate.anti_aliasing = true
	_mi_hint.draw.connect(func(): _mi_hint.draw_style_box(plate, Rect2(Vector2(-36, -16), _mi_hint.size + Vector2(72, 32))))
	root.add_child(_mi_hint)
	_mi_hint.set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM, Control.PRESET_MODE_MINSIZE, 250)
	_mi_hint.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_mi_hint.grow_vertical = Control.GROW_DIRECTION_BEGIN
	# leaving a "the next tap does something" mode without a right click: finger, controller (EX-287)
	_cancel_btn = UITheme.tint_button(Button.new(), UITheme.RED, true)
	_cancel_btn.text = I18n.t("✕  Annuler")
	_cancel_btn.custom_minimum_size = Vector2(260, 76)
	_cancel_btn.add_theme_font_size_override("font_size", 28)
	_cancel_btn.visible = false
	_cancel_btn.pressed.connect(func():
		_targeting = ""
		_cancel_modes())
	root.add_child(_cancel_btn)
	_cancel_btn.set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM, Control.PRESET_MODE_MINSIZE, 40)
	_cancel_btn.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_cancel_btn.grow_vertical = Control.GROW_DIRECTION_BEGIN
	level.kamas_changed.connect(_on_kamas)
	level.early_bonus.connect(_on_early_bonus)
	level.interactive_ready.connect(_on_interactive_ready)
	level.lives_changed.connect(_on_lives)
	level.life_lost.connect(_on_life_lost)
	level.wave_changed.connect(_on_wave)
	level.wave_cleared.connect(_on_wave_cleared)
	level.boss_appeared.connect(_on_boss)
	level.monster_first_seen.connect(_on_first_seen)
	level.ended.connect(_on_end)
	level.framing_changed.connect(_relayout)
	level.kill_streak.connect(_on_kill_streak)
	level.big_kill.connect(func(at: Vector2, n: int): _fly_coins(_to_ui(at + Vector2(0, -40)), n))
	_cursor_tag = UITheme.outlined("", 26)
	_cursor_tag.visible = false
	_cursor_tag.z_index = 90
	_cursor_tag.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(_cursor_tag)
	_flash = ColorRect.new()
	_flash.set_anchors_preset(Control.PRESET_FULL_RECT)
	_flash.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_flash.color = Color(1, 1, 1, 0)
	root.add_child(_flash)
	if level.waiting_player:
		banner.call_deferred(I18n.t("Partie reprise"), I18n.t("Vague %d — lancez-la quand vous êtes prêt") % (level.wave_index + 2), UITheme.BLUE)
	if level.map.has("ultimate"):
		_stage_intro.call_deferred()


var _cursor_tag: Label   ## what the next click on the map will do (rally point, hero, spell), beside the pointer
var _flash: ColorRect    ## brief tint over the whole screen (life lost, special spell)


## A short coloured flash over the screen, in real time.
func screen_flash(col: Color, alpha := 0.22, dur := 0.35) -> void:
	_flash.color = Color(col, alpha)
	var tw := _flash.create_tween().set_ignore_time_scale(true)
	tw.tween_property(_flash, "color:a", 0.0, dur)


## Round numbers of a kill series are announced in the middle of the screen (EX-253).
func _on_kill_streak(n: int) -> void:
	var words := {10: I18n.t("Série"), 20: I18n.t("Massacre"), 30: I18n.t("Carnage"), 40: I18n.t("Hécatombe")}
	var l := UITheme.outlined("%s ×%d !" % [words.get(mini(n, 40), I18n.t("Hécatombe")), n], 64, UITheme.ORANGE.lerp(UITheme.RED, clampf(n / 40.0, 0.0, 1.0)))
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(l)
	l.reset_size()
	l.position = Vector2((_screen().x - l.size.x) / 2.0, 330)
	l.pivot_offset = l.size / 2.0
	l.scale = Vector2.ONE * 2.2
	l.modulate.a = 0.0
	l.rotation = -0.06
	var tw := l.create_tween().set_ignore_time_scale(true)
	tw.tween_property(l, "scale", Vector2.ONE, 0.22).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tw.parallel().tween_property(l, "modulate:a", 1.0, 0.1)
	tw.tween_interval(0.9)
	tw.tween_property(l, "modulate:a", 0.0, 0.3)
	tw.parallel().tween_property(l, "position:y", 300.0, 0.3)
	tw.tween_callback(l.queue_free)


## Kamas leaving a point of the screen for the counter (early call, big kills, sales).
func _fly_coins(from: Vector2, count: int, delay := 0.0) -> void:
	var kama_path := UITheme.SKIN + "KamaSymbol.png"
	if not ResourceLoader.exists(kama_path):
		return
	var kama_tex: Texture2D = load(kama_path)
	var target := _kamas.get_global_rect().get_center()
	for i in count:
		var c := UITheme.icon_rect(kama_tex, 40)
		c.mouse_filter = Control.MOUSE_FILTER_IGNORE
		root.add_child(c)
		c.position = from - Vector2(20, 20)
		c.modulate.a = 0.0
		var ct := c.create_tween().set_ignore_time_scale(true)
		ct.tween_interval(delay + i * 0.035)
		ct.tween_property(c, "modulate:a", 1.0, 0.05)
		ct.tween_property(c, "position", from + Vector2(randf_range(-150, 150), randf_range(-100, 40)), 0.18).set_ease(Tween.EASE_OUT)
		ct.tween_property(c, "position", target - Vector2(20, 20), 0.5).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
		ct.parallel().tween_property(c, "scale", Vector2.ONE * 0.6, 0.55)
		ct.tween_callback(func():
			Juice.bounce(_kamas, 0.15, 0.2)
			c.queue_free())


## Opening of an Ultimate stage: its number, biome, layout and, on special stages, the challenge.
func _stage_intro() -> void:
	var u: Dictionary = level.map["ultimate"]
	var sub := "%s  ·  %s" % [u["biome_name"], u["archetype_name"]]
	if String(u["special"]) != "":
		sub += I18n.t("  ·  Défi : %s — %s") % [u["special_name"], u["special_desc"]]
	banner(I18n.t("Étape %d") % int(u["stage"]), sub, UltimateMenu.ACCENT)


# ------------------------------------------------------------------ targeting lens
## While a player spell waits for its target, a magnifier follows the pointer over the battlefield
## (src/render/shaders/magnify.gdshader) with the spell's real area drawn inside; casting sends a ripple.
const LENS_RADIUS := 170.0  ## HUD px
const LENS_ZOOM := {"dopeul": 0.8, "colere": 1.05}  ## magnification of the lens per spell (EX-312)
const LENS_FOLLOW := 0.25   ## per 60 Hz frame, like the reference component
var _lens: ColorRect
var _lens_label: Label
var _lens_show := 0.0
var _lens_pos := Vector2(-9999, -9999)
var _pinch_seen := false
var _aim := Vector2(-1, -1)  ## touch: where the finger aims the spell (HUD px), the lens follows it (EX-300)
var _ripples: Array = []    ## [hud position, age]
var _lens_warm := 3         ## frames drawn at load time (shader compilation off the battle)


func _build_lens() -> void:
	_lens = ColorRect.new()
	_lens.set_anchors_preset(Control.PRESET_FULL_RECT)
	_lens.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var m := ShaderMaterial.new()
	m.shader = preload("res://src/render/shaders/magnify.gdshader")
	_lens.material = m
	_lens.visible = true  # drawn (invisibly) for the first frames so its shader compiles while loading
	root.add_child(_lens)  # first child: every HUD widget stays above the lens
	_lens_label = UITheme.outlined("", 24, UITheme.GOLD)
	_lens_label.visible = false
	root.add_child(_lens_label)


func _ripple(at: Vector2) -> void:
	_ripples.append([at, 0.0])
	if _ripples.size() > 6:
		_ripples.pop_front()


func _update_lens(delta: float) -> void:
	var real := delta / maxf(Engine.time_scale, 0.01)
	var want := 1.0 if _targeting != "" and not level.finished else 0.0
	_lens_show = move_toward(_lens_show, want, real * 6.0)
	var mouse := _aim if UITheme.is_touch() and _aim.x >= 0.0 else GamepadCursor.pointer(get_viewport())
	if _lens_pos.x < -9000.0:
		_lens_pos = mouse
	_lens_pos = _lens_pos.lerp(mouse, 1.0 - pow(1.0 - LENS_FOLLOW, real * 60.0))
	for r in _ripples:
		r[1] += real
	_ripples = _ripples.filter(func(r): return r[1] < 1.4)
	_lens_warm -= 1
	_lens.visible = _lens_show > 0.001 or not _ripples.is_empty() or _lens_warm > 0
	_lens_label.visible = _lens_show > 0.5
	if not _lens.visible:
		return
	var xf := get_viewport().get_final_transform()
	var k := xf.get_scale().x  # HUD px -> window px
	var m := _lens.material as ShaderMaterial
	m.set_shader_parameter("center", xf * _lens_pos)
	m.set_shader_parameter("radius", LENS_RADIUS * k)
	m.set_shader_parameter("show", ease(_lens_show, 0.4))
	var area := 0.0
	var title := ""
	if _targeting == "colere":
		area = float(level._spell_def["colere"]["radius"])
		title = I18n.t("Colère céleste · zone %d") % int(area)
	elif _targeting == "dopeul":
		area = 55.0
		title = I18n.t("Dopeuls · %d bloqueurs") % int(level._spell_def["dopeul"]["count"])
	m.set_shader_parameter("area_radius", area * level.view_scale() * k)
	if LENS_ZOOM.has(_targeting):
		m.set_shader_parameter("zoom", LENS_ZOOM[_targeting])
	var rp := []
	for i in 6:
		if i < _ripples.size():
			var p: Vector2 = xf * (_ripples[i][0] as Vector2)
			rp.append(Vector4(p.x, p.y, _ripples[i][1], 1.0))
		else:
			rp.append(Vector4(0, 0, 0, 0))
	m.set_shader_parameter("ripples", rp)
	if _lens_label.visible:
		_lens_label.text = title
		_lens_label.reset_size()
		var at := _lens_pos + Vector2(LENS_RADIUS * 0.75, -LENS_RADIUS * 0.95)
		if at.x + _lens_label.size.x > _screen().x - 20.0:  # flips to the left near the right edge
			at.x = _lens_pos.x - LENS_RADIUS * 0.75 - _lens_label.size.x
		_lens_label.position = at


# ------------------------------------------------------------------ feedback
var _shown_kamas := -1
var _shown_lives := -1
var _banner: Control


func _on_kamas(v: int) -> void:
	if _shown_kamas >= 0 and v > _shown_kamas:
		Juice.bounce(_kamas, 0.22, 0.3)
		_kamas.modulate = Color(1.4, 1.3, 0.6)
		_kamas.create_tween().tween_property(_kamas, "modulate", Color.WHITE, 0.35)
	# the counter rolls to its new value instead of jumping (EX-253)
	var from := _shown_kamas if _shown_kamas >= 0 else v
	_shown_kamas = v
	if _kamas_tween and _kamas_tween.is_valid():
		_kamas_tween.kill()
	if from == v:
		_kamas.text = str(v)
	else:
		_kamas_tween = _kamas.create_tween().set_ignore_time_scale(true)
		_kamas_tween.tween_method(func(x: float): _kamas.text = str(roundi(x)), float(from), float(v), 0.28)
	# only the price buttons follow the kamas: rebuilding the whole panel on every gain made it
	# blink (fade-in replayed) during waves
	for b in _cost_buttons:
		if is_instance_valid(b):
			b.disabled = v < int(b.get_meta("cost"))


var _kamas_tween: Tween


## A monster got through (EX-423): the edges of the screen redden, a heart leaves the lives counter, flies toward
## where the monster went out (kept on screen) and breaks there in two halves, with the lives it cost.
var _vignette: TextureRect


func _on_life_lost(at: Vector2, n: int) -> void:
	var low := level.lives <= 5
	_red_vignette(0.75 if low else 0.5, 0.9 if low else 0.6)
	var heart_path := UITheme.SKIN + "Heart.png"
	if not ResourceLoader.exists(heart_path) or n <= 0:
		return
	var tex: Texture2D = load(heart_path)
	var from := _lives_chip.get_global_rect().get_center()
	var scr := _screen()
	var to := _to_ui(at + Vector2(0, -60))
	to = Vector2(clampf(to.x, 120.0, scr.x - 120.0), clampf(to.y, 200.0, scr.y - 160.0))
	if Juice.calm():
		_break_heart(tex, from + Vector2(0, 90), n)
		return
	var h := UITheme.icon_rect(tex, 64)
	h.mouse_filter = Control.MOUSE_FILTER_IGNORE
	h.pivot_offset = Vector2(32, 32)
	root.add_child(h)
	h.position = from - Vector2(32, 32)
	h.scale = Vector2.ONE * 0.6
	var tw := h.create_tween().set_ignore_time_scale(true)
	tw.tween_property(h, "scale", Vector2.ONE * 1.5, 0.12).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	# an arc: up a little first, then down onto the exit
	var mid := (from + to) * 0.5 + Vector2(0, -180)
	tw.tween_method(func(k: float):
		var p := from.lerp(mid, k).lerp(mid.lerp(to, k), k)
		h.position = p - Vector2(32, 32)
		h.rotation = sin(k * TAU * 1.5) * 0.25, 0.0, 1.0, 0.45).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN)
	tw.tween_callback(func():
		h.queue_free()
		_break_heart(tex, to, n))


## The heart cracks: its two halves tilt apart and fall, red sparks, "−n" above.
func _break_heart(tex: Texture2D, at: Vector2, n: int) -> void:
	var sz := 72.0
	for side in 2:
		var half := AtlasTexture.new()
		half.atlas = tex
		var w := tex.get_width() / 2.0
		half.region = Rect2(w * side, 0, w, tex.get_height())
		var r := TextureRect.new()
		r.texture = half
		r.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		r.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		r.size = Vector2(sz / 2.0, sz)
		r.mouse_filter = Control.MOUSE_FILTER_IGNORE
		r.pivot_offset = Vector2(sz / 2.0 if side == 0 else 0.0, sz)
		root.add_child(r)
		r.position = at - Vector2(sz / 2.0, sz / 2.0) + Vector2(sz / 2.0 * side, 0)
		var dir := -1.0 if side == 0 else 1.0
		var tw := r.create_tween().set_ignore_time_scale(true).set_parallel(true)
		tw.tween_property(r, "rotation", dir * 0.9, 0.6).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
		tw.tween_property(r, "position", r.position + Vector2(dir * 60.0, 30.0), 0.25).set_ease(Tween.EASE_OUT)
		tw.chain().tween_property(r, "position:y", r.position.y + 190.0, 0.45).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
		tw.parallel().tween_property(r, "modulate:a", 0.0, 0.45)
		tw.chain().tween_callback(r.queue_free)
	if not Juice.calm():
		for k in 7:
			var s := UITheme.icon("spark", 24, Color("ff5a48"))
			s.mouse_filter = Control.MOUSE_FILTER_IGNORE
			root.add_child(s)
			s.position = at - Vector2(12, 12)
			var a := TAU * k / 7.0 + 0.3
			var st := s.create_tween().set_ignore_time_scale(true).set_parallel(true)
			st.tween_property(s, "position", s.position + Vector2(cos(a), sin(a)) * 80.0, 0.4).set_ease(Tween.EASE_OUT)
			st.tween_property(s, "modulate:a", 0.0, 0.4)
			st.chain().tween_callback(s.queue_free)
	var l := UITheme.outlined("−%d" % n, 44, Color("ff6a5a"))
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(l)
	l.position = at + Vector2(-30, -110)
	var lt := l.create_tween().set_ignore_time_scale(true)
	lt.tween_property(l, "position:y", l.position.y - 50.0, 0.7).set_ease(Tween.EASE_OUT)
	lt.parallel().tween_property(l, "modulate:a", 0.0, 0.7).set_delay(0.3)
	lt.tween_callback(l.queue_free)


## Red edges of the screen, fading (a radial gradient: the middle stays clear, the battle readable).
func _red_vignette(alpha: float, dur: float) -> void:
	if _vignette == null:
		var g := Gradient.new()
		g.offsets = PackedFloat32Array([0.0, 0.5, 0.8, 1.0])
		g.colors = PackedColorArray([Color(0.75, 0.05, 0.03, 0.0), Color(0.75, 0.05, 0.03, 0.08), Color(0.7, 0.02, 0.0, 0.5), Color(0.55, 0.0, 0.0, 0.9)])
		var gt := GradientTexture2D.new()
		gt.gradient = g
		gt.fill = GradientTexture2D.FILL_RADIAL
		gt.fill_from = Vector2(0.5, 0.5)
		gt.fill_to = Vector2(1.0, 0.5)  # radius: half the side, the edges' middles redden, the corners most
		gt.width = 256
		gt.height = 256
		_vignette = TextureRect.new()
		_vignette.texture = gt
		_vignette.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		_vignette.stretch_mode = TextureRect.STRETCH_SCALE
		_vignette.set_anchors_preset(Control.PRESET_FULL_RECT)
		_vignette.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_vignette.modulate.a = 0.0
		root.add_child(_vignette)
		root.move_child(_vignette, 0)  # under the HUD's chips and buttons
	_vignette.modulate.a = alpha
	var tw := _vignette.create_tween().set_ignore_time_scale(true)
	tw.tween_property(_vignette, "modulate:a", 0.0, dur).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)


func _on_lives(v: int) -> void:
	if _shown_lives >= 0 and v < _shown_lives:
		screen_flash(UITheme.RED, 0.12, 0.3)
		Juice.bounce(_lives_chip, 0.28, 0.4)
		_lives.modulate = Color(1.6, 0.4, 0.35)
		var tw := _lives.create_tween()
		var x := _lives.position.x
		for i in 4:
			tw.tween_property(_lives, "position:x", x + (8.0 if i % 2 == 0 else -8.0), 0.04)
		tw.tween_property(_lives, "position:x", x, 0.04)
		tw.tween_property(_lives, "modulate", Color.WHITE, 0.4)
	_shown_lives = v
	_lives.text = str(v)
	# the last lives beat like a heart
	if v <= 5 and v > 0 and not level.finished:
		Juice.pulse(_lives_chip, 0.09, 0.7)
	else:
		Juice.stop_pulse(_lives_chip)


func _on_wave(i: int, n: int) -> void:
	_wave.text = I18n.t("Vague %d / %d") % [i, n]
	_wave_shown = -1
	_refresh_wave_strip()
	if i > 0:
		Juice.bounce(_wave, 0.2, 0.35)
		var w: Dictionary = level.waves[i - 1]
		var boss: bool = w.get("boss", false)
		var sub := ""
		var col := UITheme.GOLD if not boss else UITheme.RED
		if boss:
			# the boss is named as it enters (D79): the player knows what is coming before it is in sight
			var who := ""
			for g in w["groups"]:
				if DB.monsters.get(String(g["monster"]), {}).get("boss", false):
					who = String(DB.monsters[g["monster"]]["name"]) + (" ×%d" % int(g["count"]) if int(g.get("count", 1)) > 1 else "")
			sub = (I18n.t("%s approche...") % who) if who != "" else I18n.t("Un boss approche...")
		if w.has("label"):
			# a generated wave with a twist, or a boss variant (Ultimate mode): the player is told what is coming
			sub = ("%s — %s" % [sub.trim_suffix("..."), w["label"]]) if boss else "%s — %s" % [w["label"], w.get("label_desc", "")]
			if not boss:
				col = UltimateMenu.ACCENT
		if w.has("special") and DB.special_waves.get("events", {}).has(String(w["special"])):
			special_announce(String(w["special"]))  # this battle's special wave (EX-416)
		else:
			banner(I18n.t("Vague %d") % i if i < n else I18n.t("Dernière vague !"), sub, col)


var _leaks_at_wave := 0


func _on_wave_cleared(i: int, n: int) -> void:
	var secs := level.seconds_to_next_wave()
	var perfect := level.stat_leaks == _leaks_at_wave
	_leaks_at_wave = level.stat_leaks
	var sub := I18n.t("Prochaine vague dans %d s — appelez-la plus tôt pour des kamas") % ceili(secs) if secs > 0.0 else ""
	banner(I18n.t("Vague %d parfaite !") % i if perfect else I18n.t("Vague %d terminée") % i, sub, UITheme.BRIGHT_GOLD if perfect else UITheme.GREEN)
	if perfect:
		# no monster got through: the lives counter sparkles
		Juice.bounce(_lives_chip, 0.18, 0.4)
		var c := _lives_chip.get_global_rect().get_center()
		for k in 8:
			var s := UITheme.icon("spark", 26, UITheme.BRIGHT_GOLD)
			root.add_child(s)
			s.position = c - Vector2(13, 13)
			var a := TAU * k / 8.0
			var tw := s.create_tween().set_ignore_time_scale(true).set_parallel(true)
			tw.tween_property(s, "position", s.position + Vector2(cos(a), sin(a)) * 90.0, 0.5).set_ease(Tween.EASE_OUT)
			tw.tween_property(s, "modulate:a", 0.0, 0.5)
			tw.chain().tween_callback(s.queue_free)


## Announcement in the upper middle of the screen: pops in, holds, fades. One at a time.
var _first_early_bonus := true


## Early wave call: the bonus pops in the middle of the screen, then its coins fly to the kamas counter (EX-130).
func _on_early_bonus(amount: int) -> void:
	var scr := _screen()
	var box := VBoxContainer.new()
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.alignment = BoxContainer.ALIGNMENT_CENTER
	box.add_theme_constant_override("separation", -6)
	var row := HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_theme_constant_override("separation", 14)
	box.add_child(row)
	var kama_path := UITheme.SKIN + "KamaSymbol.png"
	var kama_tex: Texture2D = load(kama_path) if ResourceLoader.exists(kama_path) else null
	if kama_tex:
		row.add_child(UITheme.icon_rect(kama_tex, 92))
	row.add_child(UITheme.outlined("+%d" % amount, 110, UITheme.BRIGHT_GOLD))
	var sub := UITheme.outlined(I18n.t("Appel anticipé !"), 34)
	sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(sub)
	root.add_child(box)
	box.reset_size()
	box.position = scr / 2.0 - box.size / 2.0 - Vector2(0, 80)
	box.pivot_offset = box.size / 2.0
	box.scale = Vector2.ONE * 0.3
	var tw := box.create_tween()
	tw.tween_property(box, "scale", Vector2.ONE * 1.12, 0.22).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tw.tween_property(box, "scale", Vector2.ONE, 0.12)
	# the first early call of a battle stays three times longer: the player learns the bonus (EX-139)
	tw.tween_interval(3.5 if _first_early_bonus else 0.7)
	_first_early_bonus = false
	tw.tween_property(box, "position:y", box.position.y - 40, 0.35)
	tw.parallel().tween_property(box, "modulate:a", 0.0, 0.35)
	tw.tween_callback(box.queue_free)
	# golden ring burst behind the number
	var ring := Control.new()
	ring.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ring.position = scr / 2.0 - Vector2(0, 80)
	root.add_child(ring)
	root.move_child(ring, box.get_index())
	ring.set_meta("k", 0.0)
	ring.draw.connect(func():
		var k: float = ring.get_meta("k")
		ring.draw_arc(Vector2.ZERO, 60.0 + 260.0 * k, 0.0, TAU, 96, Color(UITheme.BRIGHT_GOLD, 0.8 * (1.0 - k)), 10.0 * (1.0 - k) + 2.0, true)
		ring.draw_circle(Vector2.ZERO, 220.0 * k, Color(1.0, 0.9, 0.5, 0.18 * (1.0 - k))))
	var rt := ring.create_tween()
	rt.tween_method(func(v): ring.set_meta("k", v); ring.queue_redraw(), 0.0, 1.0, 0.6).set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_CUBIC)
	rt.tween_callback(ring.queue_free)
	# coins flying to the counter (hidden until they burst out of the number, so they never cover it)
	_fly_coins(scr / 2.0 - Vector2(0, 80), mini(4 + amount / 6, 14), 0.9)
	Audio.event("reward_kamas")


func banner(title: String, sub: String, color: Color) -> void:
	if _banner and is_instance_valid(_banner):
		_banner.queue_free()
	var box := VBoxContainer.new()
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_theme_constant_override("separation", 2)
	var t := UITheme.outlined(title, 76, color)
	t.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(t)
	if sub != "":
		var s := UITheme.outlined(sub, 28)
		s.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		box.add_child(s)
	root.add_child(box)
	box.reset_size()
	box.set_anchors_and_offsets_preset(Control.PRESET_CENTER_TOP, Control.PRESET_MODE_MINSIZE, 200)
	box.grow_horizontal = Control.GROW_DIRECTION_BOTH
	box.pivot_offset = box.size / 2
	box.scale = Vector2.ONE * 1.6
	box.modulate.a = 0.0
	_banner = box
	var tw := box.create_tween()
	tw.set_parallel(true)
	tw.tween_property(box, "scale", Vector2.ONE, 0.32).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tw.tween_property(box, "modulate:a", 1.0, 0.15)
	tw.chain().tween_interval(1.5)
	tw.chain().tween_property(box, "modulate:a", 0.0, 0.45)
	tw.chain().tween_callback(box.queue_free)


## The announcement of a special wave (EX-416): a band in the event's colour sweeps across the screen over slow rays
## of light, « VAGUE SPÉCIALE » then the event's name drop in with a bounce, its line under them, and the family's
## monsters run in from both sides and hop at the ends of the band; after a few seconds everything slides away.
## Real time; reduced motion keeps only a fade. Nothing in it takes the mouse: the battle goes on under it.
var _special_fx: Control


func special_announce(ev: String, hold := false) -> void:  ## hold: stays on screen (captures on a slow machine)
	var e: Dictionary = DB.special_waves["events"][ev]
	var col := Color(String(e.get("color", "ffd34a")))
	var calm := Juice.calm()
	if _banner and is_instance_valid(_banner):
		_banner.queue_free()
	if _special_fx and is_instance_valid(_special_fx):
		_special_fx.queue_free()
	var view := _screen()
	var layer := Control.new()
	layer.name = "SpecialWave"
	layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layer.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.add_child(layer)
	_special_fx = layer
	var band_y := view.y * 0.30
	var band_h := 300.0
	# slow rays behind the band, from its middle
	var rays := _rays(col, calm)
	rays.set_anchors_preset(Control.PRESET_TOP_LEFT)
	rays.size = Vector2(view.x, band_h * 3.0)
	rays.position = Vector2(0, band_y - band_h * 1.5)
	layer.add_child(rays)
	# the band: the event's colour, fading out at both ends, a bright edge above and below
	var band := Control.new()
	band.mouse_filter = Control.MOUSE_FILTER_IGNORE
	band.position = Vector2(0, band_y - band_h / 2.0)
	band.size = Vector2(view.x, band_h)
	band.pivot_offset = band.size / 2.0
	# one smooth horizontal fade (a gradient texture: no seams), tinted per layer
	var fade := Gradient.new()
	fade.offsets = PackedFloat32Array([0.0, 0.2, 0.8, 1.0])
	fade.colors = PackedColorArray([Color(1, 1, 1, 0), Color(1, 1, 1, 1), Color(1, 1, 1, 1), Color(1, 1, 1, 0)])
	var ftex := GradientTexture1D.new()
	ftex.gradient = fade
	ftex.width = 512
	var dark := UITheme.PANEL.lerp(col, 0.18).darkened(0.25)
	band.draw.connect(func():
		var w := band.size.x
		var h := band.size.y
		band.draw_texture_rect(ftex, Rect2(0, 0, w, h), false, Color(dark, 0.9))
		band.draw_texture_rect(ftex, Rect2(0, 6, w, h * 0.45), false, Color(col, 0.14))
		band.draw_texture_rect(ftex, Rect2(0, 0, w, 6), false, Color(col.lightened(0.3), 0.95))
		band.draw_texture_rect(ftex, Rect2(0, h - 6, w, 6), false, Color(col.lightened(0.3), 0.95)))
	layer.add_child(band)
	# the words
	var words := VBoxContainer.new()
	words.mouse_filter = Control.MOUSE_FILTER_IGNORE
	words.add_theme_constant_override("separation", 0)
	var kicker := UITheme.outlined(I18n.t("VAGUE SPÉCIALE"), 34, UITheme.BRIGHT_GOLD)
	kicker.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	words.add_child(kicker)
	var title := UITheme.outlined(String(e["name"]), 88, col.lightened(0.45))
	title.add_theme_font_override("font", UITheme.title_font(700))
	title.add_theme_constant_override("outline_size", 14)
	title.add_theme_color_override("font_outline_color", Color(col.darkened(0.8), 0.95))
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	words.add_child(title)
	var tag := UITheme.outlined(String(e.get("tagline", "")), 30)
	tag.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	words.add_child(tag)
	layer.add_child(words)
	words.reset_size()
	words.position = Vector2((view.x - words.size.x) / 2.0, band_y - words.size.y / 2.0)
	words.pivot_offset = words.size / 2.0
	# the family's monsters, from both sides, at the ends of the band
	var critters: Array = []
	var fam: Array = (e.get("monsters", []) as Array).filter(func(id): return DB.monsters.has(String(id)) and DB.monsters[id].has("gfx"))
	var room := (view.x - words.size.x) / 2.0 - 60.0
	var per_side := clampi(int(room / 150.0), 1, 3)
	for i in per_side * 2:
		if fam.is_empty():
			break
		var id := String(fam[i % fam.size()])
		var c := CreatureStill.make(int(DB.monsters[id]["gfx"]), Vector2(150, 150))
		var left := i % 2 == 0
		var rank := i / 2
		var x_end := (view.x - words.size.x) / 2.0 - 180.0 - rank * 150.0 if left else (view.x + words.size.x) / 2.0 + 30.0 + rank * 150.0
		x_end = clampf(x_end, 10.0, view.x - 160.0)
		c.position = Vector2(x_end, band_y - 80.0 + (rank % 2) * 16.0)
		c.pivot_offset = Vector2(75, 75)
		if left:
			c.scale.x = -1.0  # they face the middle (the creatures' still pose looks to the left)
		layer.add_child(c)
		critters.append([c, left, x_end, i])
	# everything hidden until it has been drawn once (the portraits may load their sprites): a long first frame
	# must not swallow the animation, whose clocks are real time
	layer.modulate.a = 0.0
	await RenderingServer.frame_post_draw
	await get_tree().process_frame
	if not is_instance_valid(layer):
		return
	Audio.event("boss_appear")
	if calm:
		var ft := layer.create_tween().set_ignore_time_scale(true)
		ft.tween_property(layer, "modulate:a", 1.0, 0.25)
		ft.tween_interval(2.8)
		ft.tween_property(layer, "modulate:a", 0.0, 0.5)
		ft.tween_callback(layer.queue_free)
		return
	layer.modulate.a = 1.0
	band.scale = Vector2(0.0, 1.0)
	var tb := band.create_tween().set_ignore_time_scale(true)
	tb.tween_property(band, "scale", Vector2(1.0, 1.0), 0.32).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	words.scale = Vector2.ONE * 1.9
	words.modulate.a = 0.0
	words.rotation = -0.05
	title.pivot_offset = title.size / 2.0
	var tw := words.create_tween().set_ignore_time_scale(true)
	tw.tween_interval(0.18)
	tw.set_parallel(true)
	tw.tween_property(words, "scale", Vector2.ONE, 0.42).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tw.tween_property(words, "modulate:a", 1.0, 0.16)
	tw.tween_property(words, "rotation", 0.0, 0.5).set_trans(Tween.TRANS_ELASTIC).set_ease(Tween.EASE_OUT)
	# a gentle beat on the title while it holds
	var beat := title.create_tween().set_ignore_time_scale(true)
	beat.tween_interval(0.7)
	beat.tween_property(title, "scale", Vector2.ONE * 1.05, 0.45).set_trans(Tween.TRANS_SINE)
	beat.tween_property(title, "scale", Vector2.ONE, 0.45).set_trans(Tween.TRANS_SINE)
	beat.tween_property(title, "scale", Vector2.ONE * 1.05, 0.45).set_trans(Tween.TRANS_SINE)
	beat.tween_property(title, "scale", Vector2.ONE, 0.45).set_trans(Tween.TRANS_SINE)
	for cr in critters:
		var c: Control = cr[0]
		var left: bool = cr[1]
		var x_end: float = cr[2]
		var y0 := c.position.y
		c.position.x = -200.0 if left else view.x + 50.0
		var ct := c.create_tween().set_ignore_time_scale(true)
		ct.tween_interval(0.35 + int(cr[3]) * 0.09)
		ct.tween_property(c, "position:x", x_end, 0.5).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
		# a few hops, out of step with each other
		ct.tween_interval(int(cr[3]) * 0.05)
		for h in 3:
			ct.tween_property(c, "position:y", y0 - 26.0, 0.16).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
			ct.tween_property(c, "position:y", y0, 0.16).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	# sparkles along the band once it is open
	var sp := layer.create_tween().set_ignore_time_scale(true)
	sp.tween_interval(0.4)
	sp.tween_callback(func():
		for k in 9:
			var s := UITheme.icon("spark", 30, col.lightened(0.5))
			layer.add_child(s)
			var up := k % 2 == 1
			s.position = Vector2(view.x * (0.12 + 0.095 * k), band_y + (band_h * 0.5 - 6.0) * (-1.0 if up else 1.0) - 15.0)
			var st := s.create_tween().set_ignore_time_scale(true).set_parallel(true)
			st.tween_property(s, "position:y", s.position.y + (-46.0 if up else 46.0), 0.8).set_ease(Tween.EASE_OUT)
			st.tween_property(s, "modulate:a", 0.0, 0.8)
			st.chain().tween_callback(s.queue_free))
	# then everything slides away and fades
	if hold:
		return
	var out := layer.create_tween().set_ignore_time_scale(true)
	out.tween_interval(3.4)
	out.set_parallel(true)
	out.tween_property(layer, "modulate:a", 0.0, 0.45)
	out.tween_property(words, "position:x", words.position.x + 160.0, 0.45).set_ease(Tween.EASE_IN)
	out.tween_property(band, "scale", Vector2(1.0, 0.0), 0.45).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN)
	out.chain().tween_callback(layer.queue_free)


## Battlefield point -> HUD point (camera zoom and position included).
func _to_ui(p: Vector2) -> Vector2:
	return level.world_to_screen(p)


## Size of the visible area in HUD units (>= 2560x1440 on one axis, exactly the window's aspect).
func _screen() -> Vector2:
	return get_viewport().get_visible_rect().size


## Re-places what follows the battlefield when the window or the camera changes.
func _relayout() -> void:
	_place_wave_badges()
	if _build_ring and _ring_slot:
		_build_ring.position = _to_ui(_ring_slot.position)


# ------------------------------------------------------------------ top bar
func _build_top_bar() -> void:
	var bar := PanelContainer.new()
	bar.position = Vector2(24, 20)
	bar.scale = Vector2.ONE * TOP_BAR_K  # smaller in battle (EX-314)
	root.add_child(bar)
	var bsb := UITheme.panel_box()
	bsb.set_content_margin_all(12)
	bar.add_theme_stylebox_override("panel", bsb)
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 12)
	bar.add_child(h)
	# each counter in a tag of its own colour: lives red, kamas gold, waves blue (EX-250)
	_lives = _stat(h, "Heart", "♥", Color("e05a4a"))
	_lives_chip = _lives.get_parent().get_parent()
	_kamas = _stat(h, "KamaSymbol", "K", Color("f2c94c"))
	_kamas.custom_minimum_size.x = 96
	var wchip := _stat_chip(UITheme.BLUE)
	var wb := HBoxContainer.new()
	wb.add_theme_constant_override("separation", 10)
	wb.add_child(_skin_icon("SimpleSword", 40))
	var wcol := VBoxContainer.new()
	wcol.add_theme_constant_override("separation", -2)
	_wave = UITheme.label(I18n.t("Vague 0 / 0"), 30)
	wcol.add_child(_wave)
	# how far the running wave is: a gauge and the monsters still to beat (EX-394)
	var prow := HBoxContainer.new()
	prow.add_theme_constant_override("separation", 8)
	_wave_gauge = Control.new()
	_wave_gauge.custom_minimum_size = Vector2(120, 10)
	_wave_gauge.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_wave_gauge.draw.connect(_draw_wave_gauge)
	prow.add_child(_wave_gauge)
	_wave_left = UITheme.label("", 18, UITheme.MUTED)
	prow.add_child(_wave_left)
	wcol.add_child(prow)
	wb.add_child(wcol)
	wchip.add_child(wb)
	h.add_child(wchip)
	if level.map.has("ultimate"):
		# the stage and its seed, always in sight: the seed is what a player notes down to replay or share (EX-238)
		var u: Dictionary = level.map["ultimate"]
		var sv := VBoxContainer.new()
		sv.add_theme_constant_override("separation", -6)
		sv.add_child(UITheme.label(I18n.t("Étape %d") % int(u["stage"]), 28, UltimateMenu.ACCENT))
		sv.add_child(UITheme.label(I18n.t("Graine %s") % String(u["seed"]), 16, UITheme.MUTED))
		h.add_child(sv)
		h.move_child(sv, 0)
		# the run's Dofus, a passive for everyone (EX-319)
		_dofus_row = HBoxContainer.new()
		_dofus_row.add_theme_constant_override("separation", 4)
		h.add_child(_dofus_row)
		_fill_dofus_row()
		level.dofus_dropped.connect(_on_dofus)


var _dofus_row: HBoxContainer


func _fill_dofus_row() -> void:
	for c in _dofus_row.get_children():
		c.queue_free()
	var owned := Ultimate.dofus_owned()
	for k in Ultimate.DOFUS:
		if owned.has(k):
			var r := UITheme.icon_rect(load("res://assets/gen/icons/dofus/%s.png" % k), 46.0)
			var lines := Ultimate.dofus_lines(k, owned[k])
			r.tooltip_text = "%s
%s" % [I18n.t(String(Ultimate.DOFUS[k]["name"])), lines[1]]
			r.mouse_filter = Control.MOUSE_FILTER_PASS
			_dofus_row.add_child(r)


## A Dofus's card: its egg, its name, what it does here (its effect in Dofus Retro is not shown, EX-376).
static func dofus_card(key: String, rolls: Array, big: bool) -> PanelContainer:
	var p := PanelContainer.new()
	var sb := UITheme.panel_box()
	sb.border_color = Color("c58cff")
	sb.set_border_width_all(3 if big else 2)
	sb.set_content_margin_all(22 if big else 12)
	p.add_theme_stylebox_override("panel", sb)
	p.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 6)
	p.add_child(v)
	if big:
		var t := UITheme.heading(I18n.t("Dofus obtenu !"), 26, UITheme.ORANGE)
		t.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		v.add_child(t)
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 16)
	v.add_child(h)
	h.add_child(UITheme.icon_rect(load("res://assets/gen/icons/dofus/%s.png" % key), 120.0 if big else 64.0))
	var tv := VBoxContainer.new()
	tv.add_theme_constant_override("separation", 4)
	tv.custom_minimum_size.x = 440.0 if big else 360.0
	h.add_child(tv)
	tv.add_child(UITheme.heading(I18n.t(String(Ultimate.DOFUS[key]["name"])), 32 if big else 24, Color("e0b8ff")))
	var lines := Ultimate.dofus_lines(key, rolls)
	var here := UITheme.label(lines[1], 22 if big else 18, UITheme.GREEN)
	here.autowrap_mode = TextServer.AUTOWRAP_WORD
	here.custom_minimum_size.x = tv.custom_minimum_size.x  # wrapped text measured at its real width (no tall empty card)
	tv.add_child(here)
	if big:
		var keep := UITheme.label(I18n.t("Gardé jusqu'à la fin de la course, pour tous les personnages."), 17, UITheme.MUTED)
		keep.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		v.add_child(keep)
	return p


func _on_dofus(key: String, _at: Vector2) -> void:
	var card := dofus_card(key, Ultimate.dofus_owned()[key], true)
	root.add_child(card)
	card.reset_size()
	card.z_index = 60
	var scr := _screen()
	card.position = scr / 2.0 - card.size / 2.0 - Vector2(0, 80)
	card.pivot_offset = card.size / 2.0
	card.scale = Vector2.ONE * 0.3
	card.modulate.a = 0.0
	var tw := card.create_tween().set_ignore_time_scale(true)
	tw.tween_property(card, "scale", Vector2.ONE * 1.08, 0.25).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tw.parallel().tween_property(card, "modulate:a", 1.0, 0.15)
	tw.tween_property(card, "scale", Vector2.ONE, 0.12)
	tw.tween_interval(3.2)
	# off to the row of Dofus in the top bar
	tw.tween_property(card, "position", Vector2(420, 30), 0.45).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	tw.parallel().tween_property(card, "scale", Vector2.ONE * 0.1, 0.45)
	tw.tween_callback(func():
		card.queue_free()
		_fill_dofus_row())


## Icon from the client's interface (tools/build/ui_skin.py).
func _skin_icon(name: String, size: float) -> Control:
	var path := UITheme.SKIN + name + ".png"
	if not ResourceLoader.exists(path):
		return Control.new()
	var r := UITheme.icon_rect(load(path), size)
	r.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return r


var _lives_chip: Control


var _wave_gauge: Control
var _wave_left: Label
var _wave_k := 0.0       ## share of the running wave already beaten
var _wave_shown := -1    ## monsters left last shown


func _draw_wave_gauge() -> void:
	var sz := _wave_gauge.size
	var bg := StyleBoxFlat.new()
	bg.bg_color = Color(0, 0, 0, 0.45)
	bg.border_color = Color(UITheme.BLUE, 0.45)
	bg.set_border_width_all(1)
	bg.set_corner_radius_all(5)
	bg.anti_aliasing = true
	_wave_gauge.draw_style_box(bg, Rect2(Vector2.ZERO, sz))
	if _wave_k > 0.0:
		var fg := StyleBoxFlat.new()
		fg.bg_color = UITheme.BLUE.lightened(0.15)
		fg.set_corner_radius_all(5)
		fg.anti_aliasing = true
		_wave_gauge.draw_style_box(fg, Rect2(Vector2.ZERO, Vector2(maxf(sz.x * _wave_k, 10.0), sz.y)))


## Read from the level every frame, drawn again only when it changes.
func _update_wave_progress() -> void:
	var left := level.monsters_left()
	if left == _wave_shown and level.wave_index >= 0:
		return
	_wave_shown = left
	if level.wave_index < 0:
		_wave_k = 0.0
		_wave_left.text = I18n.t("en attente")
	else:
		_wave_k = clampf(1.0 - float(left) / maxf(float(level.wave_size), 1.0), 0.0, 1.0)
		_wave_left.text = (I18n.t("%d monstre(s)") % left) if left > 0 else I18n.t("vague nettoyée")
	_wave_gauge.queue_redraw()


func _stat_chip(color: Color) -> PanelContainer:
	var p := PanelContainer.new()
	var s := StyleBoxFlat.new()
	s.bg_color = Color("1a1410").lerp(color, 0.16)
	s.border_color = Color(color, 0.7)
	s.set_border_width_all(2)
	s.set_corner_radius_all(14)
	s.content_margin_left = 14
	s.content_margin_right = 16
	s.content_margin_top = 6
	s.content_margin_bottom = 6
	s.anti_aliasing = true
	p.add_theme_stylebox_override("panel", s)
	return p


func _stat(parent: Control, icon: String, glyph: String, color: Color) -> Label:
	var chip := _stat_chip(color)
	parent.add_child(chip)
	parent = chip
	var box := HBoxContainer.new()
	box.add_theme_constant_override("separation", 10)
	if ResourceLoader.exists(UITheme.SKIN + icon + ".png"):
		box.add_child(_skin_icon(icon, 40))
	else:
		box.add_child(UITheme.outlined(glyph, 34, color))
	var l := UITheme.label("0", 32)
	l.add_theme_font_override("font", UITheme.font(true))
	l.custom_minimum_size.x = 56
	box.add_child(l)
	parent.add_child(box)
	return l


func _build_speed() -> void:
	var box := HBoxContainer.new()
	box.add_theme_constant_override("separation", 12)
	root.add_child(box)
	_speed_btn = UITheme.tint_button(Button.new(), UITheme.BLUE)
	_speed_btn.text = "▶ ×1"
	_speed_btn.tooltip_text = I18n.t("Vitesse du jeu (Espace)")
	_speed_btn.custom_minimum_size = Vector2(150, 74)
	_speed_btn.add_theme_font_size_override("font_size", 28)
	_speed_btn.pressed.connect(_toggle_speed)
	box.add_child(_speed_btn)
	var pause := UITheme.tint_button(Button.new(), UITheme.GOLD)
	pause.text = UITheme.ICON["pause"]
	pause.tooltip_text = I18n.t("Pause : le temps s'arrête, vous pouvez construire et préparer vos coups")
	pause.add_theme_font_size_override("font_size", 30)
	pause.custom_minimum_size = Vector2(90, 74)
	pause.pressed.connect(_toggle_pause)
	box.add_child(pause)
	if UITheme.is_touch():  # the most tapped buttons of a battle, sized for a thumb (EX-285)
		_speed_btn.custom_minimum_size = Vector2(176, 92)
		pause.custom_minimum_size = Vector2(108, 92)
		box.add_theme_constant_override("separation", 18)
	box.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT, Control.PRESET_MODE_MINSIZE, 24)
	box.grow_horizontal = Control.GROW_DIRECTION_BEGIN


func _toggle_speed() -> void:
	# ×0.5 to take one's time (EX-211), then the gentle fast-forwards (EX-172) up to ×3 for the easy waves (EX-366)
	var s: float = {0.5: 1.0, 1.0: 1.5, 1.5: 2.0, 2.0: 3.0, 3.0: 0.5}.get(Game.speed, 1.0)
	Game.set_speed(s)
	_speed_btn.text = "%s ×%s" % ["▶▶" if s > 1.0 else "▶", str(s).trim_suffix(".0").replace(".", ",")]
	UITheme.tint_button(_speed_btn, UITheme.BLUE if s == 1.0 else (UITheme.ORANGE if s > 1.0 else UITheme.GREEN), s != 1.0)
	Juice.bounce(_speed_btn, 0.1, 0.25)


# ------------------------------------------------------------------ waves
## The wave button (EX-259): the biggest action of the screen, bottom right. Three faces, each with its colour:
##   « start »  orange, breathing : the battle (or a resumed one) waits for the player;
##   « call »   green, breathing  : the next wave can be called early, the live bonus written on it;
##   « wait »   dark              : the next wave comes by itself, the time before the early call is shown.
## When the early call opens, the player is told at once: chime, burst, halo, a note above the button and a
## soft glow in the corner of the screen.
const WAVE_BTN_SIZE := Vector2(640, 132)
const WAVE_COL := {"start": Color("f28a24"), "call": Color("5fc94a"), "wait": Color("6f87a3")}
var _wave_state := ""
var _wave_toast: Control
var _wave_corner: TextureRect
var _wave_toasts_shown := 0


func _build_wave_badges() -> void:
	# soft light in the bottom right corner while the early call is open (seen from the corner of the eye)
	_wave_corner = TextureRect.new()
	_wave_corner.name = "wave_corner_glow"
	_wave_corner.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var gt := GradientTexture2D.new()
	gt.fill = GradientTexture2D.FILL_RADIAL
	gt.fill_from = Vector2(1, 1)
	gt.fill_to = Vector2(0.15, 0.0)
	gt.width = 256
	gt.height = 256
	var gr := Gradient.new()
	gr.set_color(0, Color(WAVE_COL["call"], 0.42))
	gr.set_color(1, Color(WAVE_COL["call"], 0.0))
	gt.gradient = gr
	_wave_corner.texture = gt
	_wave_corner.stretch_mode = TextureRect.STRETCH_SCALE
	_wave_corner.modulate.a = 0.0
	root.add_child(_wave_corner)

	var b := Button.new()
	b.name = "wave_badge_main"
	b.text = ""
	b.focus_mode = Control.FOCUS_NONE
	b.custom_minimum_size = WAVE_BTN_SIZE
	b.size = WAVE_BTN_SIZE
	b.tooltip_text = ""
	b.pressed.connect(_on_wave_pressed)
	b.mouse_entered.connect(func():
		_wave_hover = true
		_show_wave_tooltip(b))
	b.mouse_exited.connect(func():
		_wave_hover = false
		_tooltip.visible = false)
	root.add_child(b)
	# halo behind the face: flashes when the call opens, breathes while it stays open
	var halo := _glow(WAVE_COL["call"], WAVE_BTN_SIZE + Vector2(28, 28), 34)
	halo.name = "halo"
	halo.position = Vector2(-14, -14)
	halo.show_behind_parent = true
	b.add_child(halo)
	# round clock on the left: the wait fills it, the early-call window empties it (the bonus melts)
	var ring := Control.new()
	ring.name = "ring"
	ring.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ring.position = Vector2(70, WAVE_BTN_SIZE.y / 2.0)
	ring.draw.connect(func():
		var k: float = ring.get_meta("k", 0.0)
		var col: Color = ring.get_meta("col", UITheme.BRIGHT_GOLD)
		ring.draw_circle(Vector2.ZERO, 50, Color(0.08, 0.06, 0.04, 0.9))
		ring.draw_arc(Vector2.ZERO, 43, 0.0, TAU, 64, Color(col, 0.22), 9.0, true)
		if k > 0.0:
			ring.draw_arc(Vector2.ZERO, 43, -PI / 2, -PI / 2 + TAU * k, 64, col, 9.0, true)
		ring.draw_arc(Vector2.ZERO, 50, 0.0, TAU, 64, col.lightened(0.25), 3.0, true))
	b.add_child(ring)
	var count := UITheme.outlined("", 34)
	count.name = "count"
	count.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	count.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	count.position = Vector2(70 - 50, WAVE_BTN_SIZE.y / 2.0 - 30)
	count.size = Vector2(100, 60)
	count.mouse_filter = Control.MOUSE_FILTER_IGNORE
	b.add_child(count)
	var title := UITheme.outlined("", 46)
	title.name = "title"
	title.add_theme_font_override("font", UITheme.title_font(700))
	title.add_theme_constant_override("outline_size", 10)
	title.position = Vector2(140, 14)
	title.size = Vector2(WAVE_BTN_SIZE.x - 160, 62)
	title.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	title.mouse_filter = Control.MOUSE_FILTER_IGNORE
	b.add_child(title)
	var sub := UITheme.outlined("", 25)
	sub.name = "sub"
	sub.position = Vector2(142, 76)
	sub.size = Vector2(WAVE_BTN_SIZE.x - 170, 38)
	sub.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	sub.mouse_filter = Control.MOUSE_FILTER_IGNORE
	b.add_child(sub)
	var key := _key_tag("N")
	key.position = Vector2(WAVE_BTN_SIZE.x - 40, 8)
	b.add_child(key)
	_wave_badges.append(b)
	_refresh_wave_strip()
	_place_wave_badges()


var _wave_strip: Control


## The next wave's monsters above the wave button (EX-395), built again when a wave starts.
func _refresh_wave_strip() -> void:
	if _wave_strip and is_instance_valid(_wave_strip):
		_wave_strip.queue_free()
	_wave_strip = BattleCards.next_wave_strip(level)
	if _wave_strip == null:
		return
	root.add_child(_wave_strip)
	_wave_strip.reset_size()
	_place_wave_badges()
	Juice.pop_in(_wave_strip, 0.1, 0.85)


func _on_wave_pressed() -> void:
	if not level.can_call_wave():
		Juice.bounce(_wave_badges[0], 0.06, 0.2)
		return
	var b: Control = _wave_badges[0]
	var at := b.global_position + b.size / 2.0
	Juice.ring(root, at, WAVE_COL["call"] if level.wave_index >= 0 else WAVE_COL["start"], 260.0, 0.5, 8.0)
	Juice.bounce(b, 0.12, 0.3)
	if _wave_toast and is_instance_valid(_wave_toast):
		_wave_toast.queue_free()
	level.start_next_wave(true)


## Bottom right corner (EX-184): out of the way of the tower panel (bottom centre) and the spells (left).
func _place_wave_badges(_smooth := false) -> void:
	var scr := _screen()
	for b in _wave_badges:
		b.size = WAVE_BTN_SIZE
		var pos := Vector2(scr.x - WAVE_BTN_SIZE.x - 34.0, scr.y - WAVE_BTN_SIZE.y - 34.0)
		# a tower panel too wide to fit beside it: the button rises above it rather than hide under it
		if _panel and is_instance_valid(_panel) and _panel.visible and Rect2(pos, WAVE_BTN_SIZE).intersects(_visual_rect(_panel)):
			pos.y = _visual_rect(_panel).position.y - WAVE_BTN_SIZE.y - 18.0
		b.position = b.position.lerp(pos, 0.35) if _smooth and b.position != Vector2.ZERO else pos
		b.pivot_offset = WAVE_BTN_SIZE / 2.0
	var top := 0.0  # where what sits above the button starts (the next wave, then the early call's note)
	if not _wave_badges.is_empty():
		top = (_wave_badges[0] as Control).position.y
	if _wave_strip and is_instance_valid(_wave_strip) and not _wave_badges.is_empty():
		var wb: Control = _wave_badges[0]
		_wave_strip.position = Vector2(wb.position.x + wb.size.x - _wave_strip.size.x, wb.position.y - _wave_strip.size.y - 10.0)
		top = _wave_strip.position.y
	if _wave_corner:
		_wave_corner.size = Vector2(1100, 700)
		_wave_corner.position = scr - _wave_corner.size
	if _wave_toast and is_instance_valid(_wave_toast) and not _wave_badges.is_empty():
		var b: Control = _wave_badges[0]
		_wave_toast.position.x = b.position.x + b.size.x - _wave_toast.size.x
		if not _wave_toast.has_meta("moving"):
			_wave_toast.position.y = top - _wave_toast.size.y - 12.0


## The face of the button for a state: its colour on the pill, the halo and the clock.
func _set_wave_face(b: Button, state: String) -> void:
	var col: Color = WAVE_COL[state]
	var strong := state != "wait"
	UITheme.tint_button(b, col, strong)
	for st in ["normal", "hover", "pressed", "disabled"]:
		var s: StyleBoxFlat = (b.get_theme_stylebox(st) as StyleBoxFlat).duplicate()
		if st == "disabled":
			# waiting is not « off »: a calm, readable dark face
			s.bg_color = Color("1f2229")
			s.border_color = Color(col, 0.8)
		s.set_corner_radius_all(30)
		s.set_border_width_all(3)
		s.border_width_bottom = 8
		s.shadow_size = 10 if strong else 5
		s.shadow_color = Color(col.darkened(0.6), 0.55) if strong else Color(0, 0, 0, 0.4)
		b.add_theme_stylebox_override(st, s)
	var ring: Control = b.get_node("ring")
	ring.set_meta("col", UITheme.BRIGHT_GOLD if state == "call" else (col.lightened(0.35) if strong else col.lightened(0.2)))
	(b.get_node("title") as Label).add_theme_color_override("font_color", Color.WHITE if strong else Color("d7dde6"))
	(b.get_node("title") as Label).add_theme_color_override("font_outline_color", Color(col.darkened(0.7), 0.95))
	(b.get_node("sub") as Label).add_theme_color_override("font_color", UITheme.BRIGHT_GOLD if state == "call" else (Color("ffe7c2") if strong else Color("aebacb")))
	var halo: Panel = b.get_node("halo")
	var hs: StyleBoxFlat = (halo.get_theme_stylebox("panel") as StyleBoxFlat).duplicate()
	hs.bg_color = Color(col, 0.18)
	hs.border_color = col.lightened(0.45)
	hs.shadow_color = Color(col, 0.75)
	hs.shadow_size = 26
	halo.add_theme_stylebox_override("panel", hs)


func _update_wave_button() -> void:
	_place_wave_badges(true)
	var secs := level.seconds_to_next_wave()
	var can := level.can_call_wave()
	var started := level.wave_index >= 0
	var state := "wait"
	if not started or level.waiting_player:
		state = "start"
	elif can:
		state = "call"
	for b in _wave_badges:
		b.visible = secs >= 0.0 and not level.finished
		if not b.visible:
			Juice.stop_pulse(b)
			continue
		b.disabled = not can
		var ring: Control = b.get_node("ring")
		var count: Label = b.get_node("count")
		var title: Label = b.get_node("title")
		var sub: Label = b.get_node("sub")
		if state != _wave_state:
			var before := _wave_state
			_wave_state = state
			_set_wave_face(b, state)
			if state == "call" and before == "wait":
				_notify_early_call(b)
			elif state != "wait":
				Juice.bounce(b, 0.1, 0.3)
		var next_n := level.wave_index + 2
		var total := level.waves.size()
		var boss: bool = next_n - 1 < total and bool(level.waves[next_n - 1].get("boss", false))
		var tag := I18n.t("  %s BOSS") % UITheme.ICON["skull"] if boss else ""
		var k := 0.0
		match state:
			"start":
				title.text = (I18n.t("Lancer la bataille  ▶") if not started else I18n.t("Reprendre — vague %d  ▶") % next_n)
				sub.text = I18n.t("Vague %d / %d%s · placez vos tours, puis lancez") % [next_n, total, tag] if not started else I18n.t("Vague %d / %d%s · la partie vous attend") % [next_n, total, tag]
				count.text = UITheme.ICON["sword"]
				k = 1.0
			"call":
				var bonus := level.early_call_bonus()
				title.text = I18n.t("Appeler la vague %d  ▶") % next_n
				sub.text = (I18n.t("%s +%d kamas · sorts −%d s%s") % [UITheme.ICON["coin"], bonus, ceili(secs * 0.5), tag]) if bonus > 0 else I18n.t("Vague %d / %d%s") % [next_n, total, tag]
				count.text = _tenths(secs)
				# the window empties: the bonus melts with it
				k = clampf(secs / Level.EARLY_CALL_WINDOW, 0.0, 1.0)
			_:
				title.text = I18n.t("Vague %d dans %d s") % [next_n, ceili(secs)]
				sub.text = I18n.t("Appel anticipé dans %s s%s") % [_tenths(secs - Level.EARLY_CALL_WINDOW), tag]
				count.text = str(ceili(secs))
				if _wait_wave != level.wave_index:
					_wait_wave = level.wave_index
					_wait_total = secs
				_wait_total = maxf(_wait_total, secs)
				var span := maxf(_wait_total - Level.EARLY_CALL_WINDOW, 1.0)
				k = clampf(1.0 - (secs - Level.EARLY_CALL_WINDOW) / span, 0.02, 1.0)
		count.add_theme_font_size_override("font_size", 40 if state == "start" else (30 if count.text.length() > 3 else 36))
		ring.set_meta("k", k)
		ring.queue_redraw()
		var halo: Control = b.get_node("halo")
		if state == "wait":
			Juice.stop_pulse(b)
			halo.modulate.a = move_toward(halo.modulate.a, 0.0, 0.05)
		else:
			Juice.pulse(b, 0.045 if state == "start" else 0.035, 1.1 if state == "start" else 0.8)
			if not b.has_meta("halo_tw"):
				var t := Time.get_ticks_msec() / 1000.0
				halo.modulate.a = maxf(halo.modulate.a - 0.02, 0.35 + 0.3 * sin(t * TAU / 1.1))
	if _wave_corner:
		var want := 1.0 if state == "call" and not level.finished else 0.0
		_wave_corner.modulate.a = move_toward(_wave_corner.modulate.a, want * (0.75 + 0.25 * sin(Time.get_ticks_msec() / 1000.0 * TAU / 1.6)), 0.04)
	var alert := 1.0 if (_wave_hover or (secs >= 0.0 and secs <= Level.EARLY_CALL_WINDOW and started)) else 0.0
	if not started:
		alert = 0.6
	for m in level.path_markers:
		(m as PathMarker).alert_target = 0.0 if (m as PathMarker).exit else alert


## The early call just opened: said loud enough to be noticed in the middle of a fight, once per wave.
func _notify_early_call(b: Button) -> void:
	Audio.event("early_ready")
	var at := b.global_position + b.size / 2.0
	Juice.bounce(b, 0.22, 0.42)
	Juice.ring(root, at, WAVE_COL["call"].lightened(0.3), 300.0, 0.6, 9.0)
	Juice.sparkles(root, at + Vector2(0, -40), UITheme.BRIGHT_GOLD, 16, 240.0)
	var halo: Control = b.get_node("halo")
	halo.modulate.a = 1.0
	b.set_meta("halo_tw", true)
	var htw := halo.create_tween().set_ignore_time_scale(true)
	htw.tween_interval(0.6)
	htw.tween_callback(func(): b.remove_meta("halo_tw"))
	# a note above the button; the first ones of a battle explain the rule, the later ones only call
	if _wave_toast and is_instance_valid(_wave_toast):
		_wave_toast.queue_free()
	var p := PanelContainer.new()
	p.name = "early_call_toast"
	p.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var sb := UITheme.card_box(WAVE_COL["call"])
	sb.bg_color = Color("16200f").lerp(WAVE_COL["call"], 0.12)
	sb.set_border_width_all(3)
	sb.set_corner_radius_all(20)
	sb.shadow_color = Color(WAVE_COL["call"], 0.4)
	sb.shadow_size = 14
	sb.content_margin_left = 22
	sb.content_margin_right = 22
	sb.content_margin_top = 10
	sb.content_margin_bottom = 12
	p.add_theme_stylebox_override("panel", sb)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 0)
	p.add_child(v)
	var h := UITheme.outlined(I18n.t("%s  Appel anticipé disponible !") % UITheme.ICON["bolt"], 34, Color("d9ffc4"))
	h.add_theme_font_override("font", UITheme.title_font(700))
	v.add_child(h)
	if _wave_toasts_shown < 2:
		v.add_child(UITheme.label(I18n.t("Appelez la vague maintenant : kamas en plus et sorts rechargés plus vite."), 21, UITheme.TEXT))
	_wave_toasts_shown += 1
	v.add_child(UITheme.outlined("▼", 26, WAVE_COL["call"].lightened(0.3)))
	(v.get_child(v.get_child_count() - 1) as Label).horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	root.add_child(p)
	p.reset_size()
	_wave_toast = p
	var top := b.position.y
	if _wave_strip and is_instance_valid(_wave_strip):
		top = _wave_strip.position.y
	var y := top - p.size.y - 12.0
	p.position = Vector2(b.position.x + b.size.x - p.size.x, y + 30.0)
	p.modulate.a = 0.0
	p.set_meta("moving", true)
	var tw := p.create_tween().set_ignore_time_scale(true)
	tw.tween_property(p, "position:y", y, 0.28).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tw.parallel().tween_property(p, "modulate:a", 1.0, 0.2)
	# the arrow nods toward the button a few times
	for i in 3:
		tw.tween_property(p, "position:y", y + 8.0, 0.18).set_trans(Tween.TRANS_SINE)
		tw.tween_property(p, "position:y", y, 0.18).set_trans(Tween.TRANS_SINE)
	tw.tween_callback(func(): p.remove_meta("moving"))
	tw.tween_interval(2.6 if _wave_toasts_shown <= 2 else 0.9)
	tw.tween_property(p, "modulate:a", 0.0, 0.4)
	tw.tween_callback(p.queue_free)


func _process(_delta: float) -> void:
	if level == null:
		return
	if get_tree().paused and level.world and level._camera_step(_delta):
		level._apply_camera()  # the battle is paused, not the camera (EX-298)
	_update_lens(_delta)
	_cancel_btn.visible = _rally_mode or _hero_mode or _targeting != ""
	_update_wave_button()
	_update_wave_progress()
	_update_hero_button()
	for e in _panel_cds:
		if not is_instance_valid(e[0]):
			continue
		var tw: Tower = e[3]
		var k: float = tw.spell_cooldown_ratio(e[4])
		var sz: Vector2 = (e[0] as Control).size
		(e[1] as ColorRect).position = Vector2.ZERO
		(e[1] as ColorRect).size = Vector2(sz.x, sz.y * k)
		var left: float = float(tw._spell_cd.get(e[4], 0.0))
		(e[2] as Label).text = str(ceili(left)) if left > 0.0 else ""
		(e[2] as Label).position = sz / 2.0 - Vector2(10, 14)
	for id in _spell_buttons:
		var btn: Button = _spell_buttons[id]
		var ratio := level.spell_cooldown_ratio(id)
		var left: float = float(level._spell_cd.get(id, 0.0))
		btn.disabled = ratio > 0.0
		btn.get_node("cd").scale.y = ratio
		# time left to the tenth of a second, on the icon (EX-251)
		(btn.get_node("secs") as Label).text = _tenths(left) if left > 0.0 else ""
		(btn.get_node("pic") as Control).modulate = Color(0.55, 0.55, 0.6) if left > 0.0 else Color.WHITE
		btn.modulate = Color(1.25, 1.2, 0.8) if _targeting == id else Color.WHITE
		_ready_feedback(btn, left <= 0.0)
	_update_special_button()
	_update_cursor_tag()
	_update_hover()


## "12,3": seconds to the tenth, French decimal comma.
static func _tenths(secs: float) -> String:
	return ("%.1f" % maxf(secs, 0.0)).replace(".", ",")


## An action that comes back says so once: a flash of its rim, a bounce and a soft chime; then it breathes
## slowly while it waits to be used.
func _ready_feedback(btn: Control, is_ready: bool) -> void:
	var was: bool = btn.get_meta("was_ready", true)
	btn.set_meta("was_ready", is_ready)
	if is_ready and not was:
		Juice.bounce(btn, 0.22, 0.4)
		Audio.event("spell_ready")
		var glow := btn.get_node_or_null("glow") as Control
		if glow:
			glow.modulate.a = 1.0
			glow.create_tween().set_ignore_time_scale(true).tween_property(glow, "modulate:a", 0.0, 0.9)


## Beside the pointer: what the next click on the map will do.
func _update_cursor_tag() -> void:
	var txt := ""
	var col := UITheme.BRIGHT_GOLD
	if _rally_mode:
		txt = I18n.t("%s Point de ralliement") % UITheme.ICON["flag"]
		col = UITheme.BLUE.lightened(0.3)
	elif _hero_mode:
		txt = I18n.t("%s Envoyer le héros ici") % UITheme.ICON["crown"]
	elif _targeting == "colere":
		txt = I18n.t("%s Foudroiement") % UITheme.ICON["bolt"]
		col = UITheme.ORANGE.lightened(0.2)
	elif _targeting == "dopeul":
		txt = I18n.t("%s Dopeuls") % UITheme.ICON["shield"]
		col = UITheme.VIOLET.lightened(0.2)
	_cursor_tag.visible = txt != "" and not level.finished
	if not _cursor_tag.visible:
		return
	if _cursor_tag.text != txt:
		_cursor_tag.text = txt
		_cursor_tag.add_theme_color_override("font_color", col)
		_cursor_tag.reset_size()
	var p := GamepadCursor.pointer(get_viewport()) + Vector2(34, 26)
	_cursor_tag.position = p.clamp(Vector2(8, 8), _screen() - _cursor_tag.size - Vector2(8, 8))


## What is coming (EX-168): the next two waves, each monster with its count and what makes it special
## (flying, digging, stealing, shielding...), and the mini-boss carrying an item.
func _show_wave_tooltip(anchor: Control) -> void:
	var first := level.wave_index + 1
	if first >= level.waves.size():
		return
	_clear(_tooltip)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 8)
	_tooltip.add_child(v)
	for wi in range(first, mini(first + 2, level.waves.size())):
		var w: Dictionary = level.waves[wi]
		var title := I18n.t("Prochaine vague") if wi == first else I18n.t("Ensuite")
		if w.get("boss", false):
			title += I18n.t("  —  BOSS")
		v.add_child(UITheme.heading("%s  (%d)" % [title, wi + 1], 26 if wi == first else 22, UITheme.GOLD if wi == first else UITheme.MUTED))
		var counts := {}
		for g in w["groups"]:
			counts[String(g["monster"])] = int(counts.get(String(g["monster"]), 0)) + int(g.get("count", 1))
		var carrier := level.item_carrier(wi)
		for mid in counts:
			var m: Dictionary = DB.monsters[mid]
			var h := HBoxContainer.new()
			h.add_theme_constant_override("separation", 10)
			var icon_path := "res://assets/gen/icons/big/%d.png" % int(m["gfx"])
			if ResourceLoader.exists(icon_path):
				h.add_child(UITheme.icon_rect(load(icon_path), 48 if wi == first else 36))
			h.add_child(UITheme.label("%d × %s" % [counts[mid], m["name"]], 22 if wi == first else 18))
			var tags: Array = BattleCards.monster_tags(m)
			if mid == carrier:
				tags.append("✦ mini-boss : objet")
			if not tags.is_empty():
				h.add_child(UITheme.label("  " + ", ".join(tags), 17, UITheme.ORANGE if mid == carrier else UITheme.PARCHMENT_DARK))
			v.add_child(h)
	_tooltip.reset_size()
	_tooltip.position = (anchor.position + Vector2(anchor.size.x / 2.0 - _tooltip.size.x / 2.0, -_tooltip.size.y - 16)).clamp(Vector2.ZERO, _screen() - _tooltip.size)
	_tooltip.visible = true


# ------------------------------------------------------------------ player spells
func _build_spells() -> void:
	var box := HBoxContainer.new()
	box.add_theme_constant_override("separation", 16)
	root.add_child(box)
	# client icons of the spells they are (EX-199): Invocation de Dopeul, Foudroiement
	_spell_buttons["dopeul"] = _spell_button(box, I18n.t("Dopeuls"), I18n.t("Invocation de Dopeul : deux Dopeuls bloquent le chemin 14 s.  [1]"), DB.spell_icon_by_id(408), UITheme.VIOLET, "1")
	_spell_buttons["colere"] = _spell_button(box, I18n.t("Foudroiement"), I18n.t("La foudre s'abat sur la zone (Feu) et étourdit.  [2]"), DB.spell_icon_by_id(209), UITheme.ORANGE, "2")
	box.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_LEFT, Control.PRESET_MODE_MINSIZE, 24)
	box.grow_vertical = Control.GROW_DIRECTION_BEGIN


## A square action tile: a dark face with a rim in the action's colour.
func _action_tile_styles(b: Button, color: Color, radius := 18) -> void:
	for st in ["normal", "hover", "pressed", "disabled", "focus"]:
		var s := UITheme.spell_tile_box(st == "hover" or st == "pressed")
		s.bg_color = Color("1d1712").lerp(color, 0.16 if st == "normal" or st == "disabled" else 0.28)
		s.border_color = color if st != "disabled" else Color(color.darkened(0.45), 0.9)
		s.set_border_width_all(3)
		s.set_corner_radius_all(radius)
		b.add_theme_stylebox_override(st, s if st != "focus" else StyleBoxEmpty.new())


## The ring that flashes on an action tile when it comes back.
func _glow(color: Color, size: Vector2, radius := 18) -> Panel:
	var g := Panel.new()
	g.name = "glow"
	var s := StyleBoxFlat.new()
	s.bg_color = Color(color, 0.25)
	s.border_color = color.lightened(0.5)
	s.set_border_width_all(5)
	s.set_corner_radius_all(radius)
	s.shadow_color = Color(color, 0.7)
	s.shadow_size = 18
	g.add_theme_stylebox_override("panel", s)
	g.size = size
	g.mouse_filter = Control.MOUSE_FILTER_IGNORE
	g.modulate.a = 0.0
	return g


func _key_tag(key: String) -> Label:
	var k := UITheme.outlined(key, 22, UITheme.TEXT)
	k.name = "key"
	k.position = Vector2(10, 2)
	k.mouse_filter = Control.MOUSE_FILTER_IGNORE
	k.visible = not UITheme.is_touch()  # no keyboard hint on a phone or a tablet (EX-285)
	return k


func _spell_button(parent: Control, title: String, desc: String, icon: Texture2D, color := UITheme.GOLD, key := "") -> Button:
	var b := Button.new()
	b.custom_minimum_size = Vector2(120, 120)
	b.pivot_offset = Vector2(60, 60)
	# the pictogram is a centred child filling the tile (Button.icon sat off-centre beside the text slot)
	var pic := TextureRect.new()
	pic.texture = icon
	pic.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	pic.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	pic.mouse_filter = Control.MOUSE_FILTER_IGNORE
	pic.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	pic.offset_left = 14
	pic.offset_top = 14
	pic.offset_right = -14
	pic.offset_bottom = -14
	pic.name = "pic"
	b.add_child(pic)
	# white client pictogram on a dark tile whose rim is the spell's colour
	_action_tile_styles(b, color)
	b.tooltip_text = title + "\n" + desc
	var cd := ColorRect.new()
	cd.name = "cd"
	cd.color = Color(0, 0, 0, 0.5)
	cd.position = Vector2(4, 4)
	cd.size = Vector2(112, 112)
	cd.pivot_offset = Vector2(0, 112)
	cd.mouse_filter = Control.MOUSE_FILTER_IGNORE
	b.add_child(cd)
	b.add_child(_glow(color, Vector2(120, 120)))
	var secs := UITheme.outlined("", 40, Color.WHITE)
	secs.name = "secs"
	secs.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	secs.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	secs.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	secs.mouse_filter = Control.MOUSE_FILTER_IGNORE
	b.add_child(secs)
	if key != "":
		b.add_child(_key_tag(key))
	var id := "dopeul" if title == I18n.t("Dopeuls") else "colere"
	b.pressed.connect(func(): _toggle_targeting(id))
	parent.add_child(b)
	return b


func _toggle_targeting(id: String) -> void:
	if not _spell_buttons.has(id) or not (_spell_buttons[id] as Control).visible or not level.spell_ready(id):
		return
	_close_menus()
	_cancel_modes()
	_targeting = "" if _targeting == id else id
	if UITheme.is_touch():
		# a finger: the aim starts mid-screen, the player slides it onto the path and lifts to cast (EX-300)
		_aim = _screen() / 2.0
		_lens_pos = _aim
		_hint.text = I18n.t("Glissez le doigt sur le chemin, relâchez pour lancer le sort") if _targeting != "" else ""
	else:
		_hint.text = I18n.t("Cliquez sur le chemin pour lancer le sort (clic droit : annuler)") if _targeting != "" else ""


## Leaves every "the next click does something" mode (rally point, hero, spell).
func _cancel_modes() -> void:
	if _hero_mode and level.hero:
		_hero_mode = false
		level.hero.show_range = false
	if _rally_mode:
		_rally_mode = false
		if _panel:
			_panel.visible = true
	_hint.text = ""


# ------------------------------------------------------------------ boss
func _build_boss_bar() -> void:
	var bb := BossBar.new()
	bb.visible = false
	root.add_child(bb)
	bb.anchor_left = 0.5
	bb.anchor_right = 0.5
	bb.offset_left = -(BossBar.W + 120) / 2.0
	bb.offset_right = (BossBar.W + 120) / 2.0
	bb.offset_top = 96
	_boss_bar = bb


func _on_boss(e: Enemy) -> void:
	_boss = e
	(_boss_bar as BossBar).setup(e)
	_show_card(BattleCards.boss_card(e), false, 5.5)
	screen_flash(BattleCards.BOSS_RED, 0.12, 0.6)


## A special monster entering the battle for the first time (EX-396); the ordinary ones and the bosses (their
## own card) are not introduced.
func _on_first_seen(e: Enemy) -> void:
	if e.is_boss or BattleCards.monster_tags(e.def).is_empty():
		return
	_card_queue.append(e)
	if _card_queue.size() == 1:
		_next_card()


var _card_queue: Array = []


func _next_card() -> void:
	while not _card_queue.is_empty() and not is_instance_valid(_card_queue[0]):
		_card_queue.pop_front()
	if _card_queue.is_empty():
		return
	var c := _show_card(BattleCards.monster_card(_card_queue[0]), true, 3.6)
	c.tree_exited.connect(func():
		if not _card_queue.is_empty():
			_card_queue.pop_front()
		if is_inside_tree():
			_next_card())


## A card slides in at the side of the screen (left for the monsters, right for the bosses), stays, slides out.
## It never takes the pointer: the battle goes on under it.
func _show_card(card: Control, left: bool, hold: float) -> Control:
	root.add_child(card)
	card.reset_size()
	var scr := _screen()
	var y := 210.0 if left else clampf(scr.y * 0.24, 170.0, scr.y - card.size.y - 260.0)
	var x := 30.0 if left else scr.x - card.size.x - 34.0
	var out := -card.size.x - 40.0 if left else scr.x + 40.0
	card.position = Vector2(x, y)
	var tw := card.create_tween()
	if not Juice.calm():
		card.position.x = out
		tw.tween_property(card, "position:x", x, 0.38).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	else:
		card.modulate.a = 0.0
		tw.tween_property(card, "modulate:a", 1.0, 0.15)
	tw.tween_interval(hold)
	if not Juice.calm():
		tw.tween_property(card, "position:x", out, 0.3).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN)
	else:
		tw.tween_property(card, "modulate:a", 0.0, 0.2)
	tw.tween_callback(card.queue_free)
	return card


# ------------------------------------------------------------------ pointer
func _unhandled_input(event: InputEvent) -> void:
	if level == null or level.finished:
		return
	if event.is_action_pressed("speed_toggle"):
		_toggle_speed()
	elif event.is_action_pressed("pause_menu") and event is InputEventJoypadButton:
		_toggle_pause()  # the controller's Start is the pause button (EX-298)
	elif event.is_action_pressed("pause_menu"):
		if _targeting != "" or _build_ring or _panel or _rally_mode or _hero_mode:
			_targeting = ""
			_cancel_modes()
			_close_menus()
		elif _pause or _tactical:
			_resume_all()  # Escape backs out of the menu and of the pause
		else:
			_open_menu()
	elif event.is_action_pressed("spell_1"):
		_toggle_targeting("dopeul")
	elif event.is_action_pressed("spell_2"):
		_toggle_targeting("colere")
	elif event.is_action_pressed("hero_special"):
		_cast_special()
	elif event.is_action_pressed("call_wave"):
		_on_wave_pressed()
	elif event.is_action_pressed("hero_move") and level.hero and level.hero.alive:
		_toggle_hero_mode()
	elif event is InputEventKey and event.pressed and not event.echo and (event as InputEventKey).physical_keycode == KEY_R \
			and _selected is Tower and _has_summons(_selected as Tower):
		_start_rally()
	if _camera_input(event):
		return
	if not (event is InputEventMouseButton and event.pressed):
		return
	_click(event as InputEventMouseButton)


## A click (or a tap, once the finger lifts without having dragged) on the battlefield.
func _click(mb: InputEventMouseButton) -> void:
	# use the click's own position, converted to battlefield coordinates (stretch-independent)
	var pos: Vector2 = (level.make_input_local(mb) as InputEventMouseButton).position
	if mb.button_index == MOUSE_BUTTON_RIGHT:
		return  # handled on release by _camera_input (cancel unless it was a drag)
	if mb.button_index != MOUSE_BUTTON_LEFT:
		return
	if _rally_mode and _selected is Tower and is_instance_valid(_selected):
		# the rally point comes before what lies under the tap: it is often on the path, by the hero (EX-287)
		(_selected as Tower).set_rally(pos)
		_rally_mode = false
		_hint.text = ""
		if _panel:
			_panel.visible = true
		get_viewport().set_input_as_handled()
		return
	if _hero_mode and level.hero:
		# sending the hero comes before anything else under the click (EX-183)
		level.hero.move_to(pos)
		_toggle_hero_mode()
		get_viewport().set_input_as_handled()
		return
	if _targeting != "":
		# an armed spell is cast where the click lands, even on the hero or a map element (EX-313)
		if level.cast_player_spell(_targeting, pos):
			_ripple(GamepadCursor.pointer(get_viewport()))
			_targeting = ""
			_hint.text = ""
		get_viewport().set_input_as_handled()
		return
	for mi in level.interactives:
		if mi.contains(pos):
			if mi.activate():
				_ripple(GamepadCursor.pointer(get_viewport()))
			get_viewport().set_input_as_handled()
			return
	if level.hero and level.hero.alive and level.hero.position.distance_to(pos + Vector2(0, 50)) < 70:
		_toggle_hero_mode()
		get_viewport().set_input_as_handled()
		return
	for t in level.towers:
		if t.position.distance_to(pos + Vector2(0, 40)) < 70 or t.slot.contains(pos):
			_select(t)
			get_viewport().set_input_as_handled()
			return
	for s in level.slots:
		if s.tower == null and s.contains(pos):
			_open_build_ring(s)
			get_viewport().set_input_as_handled()
			return
	_close_menus()


var _rally_mode := false
var _cancel_btn: Button
var _drag_button := 0
var _tap_event: InputEventMouseButton
var _drag_from := Vector2.ZERO
var _dragged := false


## Mouse wheel zooms toward the cursor; right or middle drag pans; a right click that did not move
## cancels the current action as before. Returns true when the event was used by the camera.
var _touches: Dictionary = {}  ## finger index -> position (touch screens)
var _pinch_dist := -1.0
var _pinch_mid := Vector2.ZERO


func _camera_input(event: InputEvent) -> bool:
	# touch screens: two fingers pan the battlefield and pinch to zoom (one finger is a click) (EX-258)
	if event is InputEventScreenTouch:
		var st := event as InputEventScreenTouch
		if st.pressed:
			_touches[st.index] = st.position
			if _touches.size() >= 2:
				_dragged = true  # two fingers: never a tap
				_pinch_seen = true  # nor a spell cast
		else:
			_touches.erase(st.index)
		_pinch_dist = -1.0
		return _touches.size() >= 2
	if event is InputEventScreenDrag:
		var sd := event as InputEventScreenDrag
		_touches[sd.index] = sd.position
		if _touches.size() >= 2:
			var pts: Array = _touches.values()
			var mid: Vector2 = ((pts[0] as Vector2) + (pts[1] as Vector2)) / 2.0
			var d: float = (pts[0] as Vector2).distance_to(pts[1])
			if _pinch_dist > 0.0:
				if absf(d - _pinch_dist) > 1.0:
					level.zoom_at(mid, d / _pinch_dist)
				level.pan(mid - _pinch_mid)
			_pinch_dist = d
			_pinch_mid = mid
			return true
		return false
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_LEFT and mb.device == InputEvent.DEVICE_ID_EMULATION:
			# a finger (EX-286): dragging moves the camera, a tap acts when the finger lifts
			# while a spell is aimed (EX-300), the finger moves the aim instead of the camera and lifting it casts
			if mb.pressed:
				_drag_button = MOUSE_BUTTON_LEFT
				_drag_from = mb.position
				_dragged = _touches.size() >= 2
				_pinch_seen = _dragged
				_tap_event = mb.duplicate()
				if _targeting != "":
					_aim = mb.position
			elif _drag_button == MOUSE_BUTTON_LEFT:
				_drag_button = 0
				if _targeting != "" and not _pinch_seen:
					_aim = mb.position
					_click(mb)
				elif not _dragged and _tap_event:
					_click(_tap_event)
			return true
		if mb.pressed and mb.button_index in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN]:
			level.zoom_at(mb.position, 1.12 if mb.button_index == MOUSE_BUTTON_WHEEL_UP else 1.0 / 1.12)
			return true
		if mb.button_index in [MOUSE_BUTTON_RIGHT, MOUSE_BUTTON_MIDDLE]:
			if mb.pressed:
				_drag_button = mb.button_index
				_drag_from = mb.position
				_dragged = false
			else:
				if mb.button_index == MOUSE_BUTTON_RIGHT and not _dragged:
					_targeting = ""
					if _rally_mode:
						_cancel_modes()  # back to the tower's panel
					else:
						_cancel_modes()
						_close_menus()
				_drag_button = 0
			return true
	elif event is InputEventMouseMotion and _drag_button != 0:
		var mm := event as InputEventMouseMotion
		var finger := _drag_button == MOUSE_BUTTON_LEFT
		if not _dragged and mm.position.distance_to(_drag_from) > (22.0 if finger else 8.0):
			_dragged = true
		if finger and _targeting != "" and _touches.size() < 2:
			_aim = mm.position  # aiming a spell: the lens follows the finger, the camera stays (EX-300)
		elif _dragged and not (finger and _touches.size() >= 2):  # two fingers: the pinch moves the camera
			level.pan(mm.relative)
		return true
	elif event.is_action_pressed("cam_zoom_in"):
		level.zoom_at(_screen() / 2.0, 1.25)
		return true
	elif event.is_action_pressed("cam_zoom_out"):
		level.zoom_at(_screen() / 2.0, 0.8)
		return true
	elif event.is_action_pressed("cam_reset"):
		level.reset_camera()
		return true
	return false


var _mouse := Vector2(-1000, -1000)


func _input(event: InputEvent) -> void:
	if event is InputEventMouseMotion and level:
		_mouse = (level.make_input_local(event) as InputEventMouseMotion).position


func _update_hover() -> void:
	if level == null:
		return
	var pos := _mouse
	for s in level.slots:
		s.hovered = s.tower == null and s.contains(pos)
	var over_mi: MapInteractive = null
	for mi in level.interactives:
		mi.hovered = mi.contains(pos)
		if mi.hovered:
			over_mi = mi
	for sl in level.slots:
		if sl.hovered and sl.bonus != "" and over_mi == null:
			_hint.text = I18n.t("Pierre runique : %s") % (I18n.t("+20 % de portée pour la tour posée ici") if sl.bonus == "range" else I18n.t("+15 % de dégâts pour la tour posée ici"))
			_hint_from_mi = true
			_mi_hint.visible = false
	if over_mi:
		_hint.text = ""
		_mi_name.text = String(over_mi.data.get("name", ""))
		var c := Color(String(over_mi.data.get("color", "ffd34a")))
		_mi_name.add_theme_color_override("font_color", c.lerp(Color.WHITE, 0.25) if c.get_luminance() < 0.75 else c)
		_mi_desc.text = String(over_mi.data.get("desc", "")) + over_mi.hover_note().replace("  ·  ", " · ")
		_mi_hint.visible = true
		_mi_hint.reset_size()
		# its middle a little below the screen's (60 % of its height): seen at once, clear of the bottom bar (EX-363)
		var room := (_mi_hint.get_parent() as Control).size
		_mi_hint.position = Vector2((room.x - _mi_hint.size.x) / 2.0, room.y * 0.6 - _mi_hint.size.y / 2.0)
		_hint_from_mi = true
	elif _hint_from_mi:
		_hint.text = ""
		_mi_hint.visible = false
		_hint_from_mi = false


func _close_menus() -> void:
	_build_choice = ""
	_clear_build_ghost()
	if level and level.range_ring:
		level.range_ring.hide_preview()
	if _build_ring:
		_build_ring.queue_free()
		_build_ring = null
	if _panel:
		_panel.queue_free()
		_panel = null
	if _selected is Tower and is_instance_valid(_selected):
		(_selected as Tower).selected = false
	_selected = null
	_tooltip.visible = false


# ------------------------------------------------------------------ build ring
func _open_build_ring(slot: BuildSlot) -> void:
	_close_menus()
	_ring_slot = slot
	Audio.event("ring_open")
	Juice.ring(level.fx_layer, slot.position, Color(1.0, 0.95, 0.7, 0.6), 60.0, 0.3, 3.0)
	var items: Array = []
	_build_choice = ""
	for key in Game.available_classes(level.map):  # the four classes of the team
		var c: Dictionary = DB.classes[key]
		var cost := int(c["levels"][0]["cost"])
		var k: String = key
		var idx := items.size()
		items.append({
			"icon": DB.class_head(k), "cost": cost, "enabled": level.kamas >= cost,
			"pressed": func():
				# two steps (EX-197): the first click shows the tower and its range, the second builds it
				if _build_choice != k:
					_preview_build(k, idx)
					return
				var t := level.build_tower(_ring_slot, k)
				_close_menus()
				if t:
					_select(t),
			"hovered": func(b: Control):
				_show_class_tooltip(k, b)
				Audio.event("class_hover"),
			"exited": func(): _tooltip.visible = false,
		})
	var ring := RadialMenu.new()
	ring.items = items
	ring.position = _to_ui(slot.position)
	root.add_child(ring)
	_build_ring = ring
	if slot.bonus != "":
		# rune stone: say what it gives (EX-178)
		# centred on the clicked stone, under the ring, or over it when the stone is low on the screen (EX-194)
		var rl := UITheme.outlined(_rune_text(slot.bonus), 26, Color("8fc8ff") if slot.bonus == "range" else Color("ff9a6a"))
		rl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		ring.add_child(rl)
		rl.reset_size()
		var lw := maxf(rl.size.x, rl.get_combined_minimum_size().x)
		var lh := maxf(rl.size.y, 36.0)
		var below := ring.position.y + 210.0 + lh < _screen().y - 24.0
		var ly := 210.0 if below else -210.0 - lh
		var lx := clampf(ring.position.x - lw / 2.0, 24.0, _screen().x - lw - 24.0) - ring.position.x
		rl.position = Vector2(lx, ly)
	for b in ring.get_children():
		if b is Button:
			var bb: Button = b
			bb.gui_input.connect(func(ev: InputEvent):
				if bb.disabled and ev is InputEventMouseButton and ev.pressed and ev.button_index == MOUSE_BUTTON_LEFT:
					Audio.event("ui_error")
					Juice.bounce(bb, 0.15, 0.25))


var _build_choice := ""     ## class chosen once in the build ring, waiting for the confirming click
var _build_ghost: FlashSprite


func _preview_build(k: String, idx: int) -> void:
	_build_choice = k
	if _build_ring:
		_build_ring.selected = idx
	Audio.event("tower_select")
	var ldef := DB.tower_level(k, 0, "")
	var r := float(ldef["range"]) * level.meta_mult("range", k) * (1.2 if _ring_slot.bonus == "range" else 1.0)
	var el := String(DB.classes[k].get("element", "neutre"))
	var col: Color = UITheme.GOLD if el == "neutre" else UITheme.ELEMENT_COLORS.get(el, UITheme.GOLD).lerp(UITheme.GOLD, 0.2)
	level.range_ring.show_preview(_ring_slot.position, r, col)
	_clear_build_ghost()
	_build_ghost = FlashSprite.new()
	_build_ghost.set_atlas(DB.outfit_atlas(String(ldef["outfit"])))
	_build_ghost.position = _ring_slot.position
	_build_ghost.modulate = Color(1, 1, 1, 0.55)
	level.world.add_child(_build_ghost)
	_build_ghost.play("static_R", false)


func _clear_build_ghost() -> void:
	if is_instance_valid(_build_ghost):
		_build_ghost.queue_free()
	_build_ghost = null


func _show_class_tooltip(key: String, anchor: Control) -> void:
	_clear(_tooltip)
	var card := class_card(key, 760)  # wider: the paths' texts no longer fold word by word (EX-353)
	card.add_child(_evolution_summary(key))
	_tooltip.add_child(card)
	_tooltip.visible = true
	# fit the frame to its content once the wrapped texts are measured (the frame kept the height of
	# the first, unwrapped layout: a large empty area under the sheet, EX-140)
	_tooltip.size = Vector2.ZERO
	_tooltip.modulate.a = 0.0
	(func():
		if not is_instance_valid(anchor):
			return
		_tooltip.reset_size()
		var p := anchor.global_position + Vector2(anchor.size.x + 24, -60)
		if p.x + _tooltip.size.x > _screen().x - 16:
			p.x = anchor.global_position.x - _tooltip.size.x - 24
		_tooltip.position = p.clamp(Vector2.ZERO, _screen() - _tooltip.size)
		_tooltip.modulate.a = 1.0).call_deferred()


## The class's two paths at a glance: element, level-5 outfit, attack and damage.
func _evolution_summary(key: String) -> Control:
	var c: Dictionary = DB.classes[key]
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 6)
	v.add_child(UITheme.heading(I18n.t("Évolutions au niveau 5"), 22, UITheme.GOLD))
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 12)
	v.add_child(h)
	for br in ["A", "B"]:
		var bd: Dictionary = c["branches"][br]
		var lv: Dictionary = bd["levels"][bd["levels"].size() - 1]
		var el := String(bd.get("element", "neutre"))
		var col: Color = UITheme.ELEMENT_COLORS.get(el, UITheme.GOLD)
		var card := PanelContainer.new()
		var sb := UITheme.card_box(Color(col, 0.7))
		sb.set_content_margin_all(8)
		card.add_theme_stylebox_override("panel", sb)
		card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		h.add_child(card)
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 8)
		card.add_child(row)
		# the portrait keeps its own size: stretched to the height of the text beside it, it grew with it and
		# covered that text (EX-353)
		var pt := Portrait.make(String(lv["outfit"]), 120, false)
		pt.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		pt.custom_minimum_size.x = 96  # capes and weapons stay off the text
		row.add_child(pt)
		var tv := VBoxContainer.new()
		tv.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		tv.add_theme_constant_override("separation", 0)
		row.add_child(tv)
		tv.add_child(UITheme.heading(String(bd["name"]), 19, col))
		tv.add_child(UITheme.label(I18n.t("Voie ") + UITheme.element_name(el), 14, UITheme.MUTED))
		var dsc := UITheme.label(String(bd.get("desc", "")), 14, UITheme.TEXT)  # what the path is for (EX-149)
		dsc.autowrap_mode = TextServer.AUTOWRAP_WORD
		dsc.custom_minimum_size.x = 210
		tv.add_child(dsc)
		var sp: Dictionary = DB.spells.get(String(lv["attack"]), {})
		tv.add_child(UITheme.label(String(sp.get("name", "")), 15, UITheme.TEXT))
		if sp.has("dmg"):
			var k := float(lv.get("dmg_mult", 1.0))
			tv.add_child(UITheme.label(I18n.t("%d–%d · portée %d") % [roundi(float(sp["dmg"][0]) * k), roundi(float(sp["dmg"][1]) * k), int(lv["range"])], 14, UITheme.MUTED))
	return v


## Class sheet used by the build ring tooltip and the team selection screen.
static func class_card(key: String, width := 560.0) -> Control:
	var c: Dictionary = DB.classes[key]
	var l0: Dictionary = c["levels"][0]
	var sp: Dictionary = DB.spells[l0["attack"]]
	var col: Color = UITheme.ELEMENT_COLORS.get(String(c.get("element", "neutre")), UITheme.GOLD)
	var v := VBoxContainer.new()
	v.custom_minimum_size.x = width
	v.add_theme_constant_override("separation", 8)
	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 14)
	v.add_child(head)
	head.add_child(UITheme.icon_rect(DB.class_head(key), 72))
	var tv := VBoxContainer.new()
	tv.add_theme_constant_override("separation", 0)
	head.add_child(tv)
	tv.add_child(UITheme.heading(String(c["name"]), 34, UITheme.GOLD))
	tv.add_child(UITheme.label(String(c.get("role", "")).to_upper(), 17, col))
	var desc := UITheme.label(String(c["tagline"]), 21, UITheme.TEXT)
	desc.autowrap_mode = TextServer.AUTOWRAP_WORD
	v.add_child(desc)
	var stats := HBoxContainer.new()
	stats.add_theme_constant_override("separation", 22)
	v.add_child(stats)
	for pair in [[I18n.t("Coût"), str(int(l0["cost"]))], [I18n.t("Portée"), str(int(l0["range"]))], [I18n.t("Attaque"), "%s (%s)" % [sp["name"], UITheme.element_name(String(sp.get("el", "neutre")))]]]:
		var sv := VBoxContainer.new()
		sv.add_theme_constant_override("separation", -2)
		sv.add_child(UITheme.label(String(pair[0]).to_upper(), 15, UITheme.MUTED))
		var val := UITheme.label(String(pair[1]), 21, UITheme.TEXT)
		val.add_theme_font_override("font", UITheme.font(true))
		sv.add_child(val)
		stats.add_child(sv)
	for row in [["+", c.get("strengths", []), UITheme.GREEN], ["−", c.get("weaknesses", []), Color("f08a70")]]:
		if (row[1] as Array).is_empty():
			continue
		var l := UITheme.label("%s  %s" % [row[0], ", ".join(row[1])], 19, row[2])
		l.autowrap_mode = TextServer.AUTOWRAP_WORD
		v.add_child(l)
	var br := UITheme.label(I18n.t("Voies : %s  ·  %s") % [c["branches"]["A"]["name"], c["branches"]["B"]["name"]], 18, UITheme.MUTED)
	v.add_child(br)
	return v


# ------------------------------------------------------------------ tower panel
func _rune_text(bonus: String) -> String:
	return I18n.t("◎ Pierre runique : +20 % de portée") if bonus == "range" else I18n.t("✶ Pierre runique : +15 % de dégâts")


## Every evolution of a class (EX-182): the preparation screen's sheet in a window over the battle.
func _show_evolutions(class_key: String) -> void:
	get_tree().paused = true
	var dim := ColorRect.new()
	dim.color = Color(0.03, 0.02, 0.01, 0.7)
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	dim.mouse_filter = Control.MOUSE_FILTER_STOP
	dim.process_mode = Node.PROCESS_MODE_ALWAYS
	dim.z_index = 120
	root.add_child(dim)
	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	dim.add_child(center)
	var panel := PanelContainer.new()
	var psb := UITheme.panel_box()
	psb.set_content_margin_all(28)
	panel.add_theme_stylebox_override("panel", psb)
	center.add_child(panel)
	var v := VBoxContainer.new()
	v.custom_minimum_size.x = 1600
	v.add_theme_constant_override("separation", 12)
	panel.add_child(v)
	var close := UITheme.primary(Button.new())
	close.text = I18n.t("Fermer")
	close.custom_minimum_size = Vector2(220, 64)
	close.size_flags_horizontal = Control.SIZE_SHRINK_END
	close.pressed.connect(func():
		get_tree().paused = false
		dim.queue_free())
	v.add_child(close)
	var detail := VBoxContainer.new()
	v.add_child(detail)
	var ts := TeamSelect.new(level.map_id)
	ts._detail = detail
	ts._focus_class(class_key)
	dim.tree_exited.connect(ts.free)


## Level 5 (EX-166): masteries of the path's attack and spells, three ranks each, bought with kamas.
func _skills_card(t: Tower) -> PanelContainer:
	var card := PanelContainer.new()
	var el := String(t.cdef["branches"][t.branch].get("element", "neutre"))
	card.add_theme_stylebox_override("panel", UITheme.card_box(UITheme.ELEMENT_COLORS.get(el, UITheme.GOLD)))
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 8)
	v.custom_minimum_size.x = 430
	card.add_child(v)
	var hd := HBoxContainer.new()
	hd.add_theme_constant_override("separation", 8)
	v.add_child(hd)
	hd.add_child(_skin_icon("Star", 34))
	hd.add_child(UITheme.heading(I18n.t("Compétences"), 26, UITheme.GOLD))
	for key in t.skill_keys():
		var sp: Dictionary = DB.spells[key]
		var r := t.skill_rank(key)
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 10)
		v.add_child(row)
		var ic := UITheme.spell_icon_rect(DB.spell_icon(key), 50)
		ic.tooltip_text = "%s
%s" % [sp["name"], _spell_text(sp)]
		ic.mouse_filter = Control.MOUSE_FILTER_STOP
		row.add_child(ic)
		var tv := VBoxContainer.new()
		tv.add_theme_constant_override("separation", -2)
		tv.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(tv)
		tv.add_child(UITheme.label("%s  %s" % [sp["name"], "★".repeat(r) + "☆".repeat(3 - r)], 18, UITheme.TEXT))
		var is_attack: bool = key == String(t.ldef["attack"])
		tv.add_child(UITheme.label((I18n.t("+25 % dégâts, +10 % vitesse d'attaque par rang") if is_attack else I18n.t("+25 % dégâts, −15 % recharge par rang")), 14, UITheme.MUTED))
		var cost := t.next_skill_cost(key)
		if cost > 0:
			var b := UITheme.primary(Button.new())
			b.text = "%d" % cost
			var kama := UITheme.SKIN + "KamaSymbol.png"
			if ResourceLoader.exists(kama):
				b.icon = load(kama)
				b.add_theme_constant_override("icon_max_width", 22)
			b.disabled = level.kamas < cost
			b.set_meta("cost", cost)
			_cost_buttons.append(b)
			var k: String = key
			b.pressed.connect(func():
				if t.learn_skill(k):
					_refresh_panel())
			row.add_child(b)
	return card


## Achievement unlocked (EX-169): a trophy card slides in at the top right for a few seconds.
## Reminder that a map element is usable again (EX-189); elements ready together share one toast.
var _ready_toast: PanelContainer
func _on_interactive_ready(it: Node) -> void:
	if is_instance_valid(_ready_toast):
		return
	var p := PanelContainer.new()
	var sb := UITheme.panel_box()
	sb.border_color = UITheme.BRIGHT_GOLD
	sb.set_border_width_all(2)
	p.add_theme_stylebox_override("panel", sb)
	p.z_index = 70
	p.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 12)
	p.add_child(h)
	h.add_child(UITheme.heading(String(it.data.get("glyph", "!")), 34, UITheme.BRIGHT_GOLD))
	h.add_child(UITheme.label(I18n.t("%s disponible !") % it.data.get("name", ""), 24, UITheme.BRIGHT_GOLD))
	root.add_child(p)
	_ready_toast = p
	p.reset_size()
	var scr := _screen()
	p.position = Vector2((scr.x - p.size.x) / 2.0, -p.size.y)
	var tw := p.create_tween().set_ignore_time_scale(true)
	tw.tween_property(p, "position:y", 150.0, 0.3).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tw.tween_interval(2.4)
	tw.tween_property(p, "modulate:a", 0.0, 0.4)
	tw.tween_callback(p.queue_free)


func _on_achievement(id: String) -> void:
	var a := Save.achievement_def(id)
	var p := PanelContainer.new()
	var sb := UITheme.panel_box()
	sb.border_color = UITheme.BRIGHT_GOLD
	sb.set_border_width_all(3)
	p.add_theme_stylebox_override("panel", sb)
	p.z_index = 70
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 14)
	p.add_child(h)
	h.add_child(_skin_icon("Star", 56))
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 0)
	h.add_child(v)
	v.add_child(UITheme.label(I18n.t("SUCCÈS DÉBLOQUÉ"), 16, UITheme.ORANGE))
	v.add_child(UITheme.heading(String(a.get("name", id)), 28, UITheme.BRIGHT_GOLD))
	v.add_child(UITheme.label(I18n.t("%s  ·  titre « %s »") % [a.get("desc", ""), a.get("title", "")], 17, UITheme.MUTED))
	root.add_child(p)
	p.reset_size()
	var scr := _screen()
	p.position = Vector2(scr.x + 20, 130)
	var tw := p.create_tween().set_ignore_time_scale(true)
	tw.tween_property(p, "position:x", scr.x - p.size.x - 24, 0.35).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tw.tween_interval(3.5)
	tw.tween_property(p, "position:x", scr.x + 20, 0.3)
	tw.tween_callback(p.queue_free)
	Audio.event("end_star")


# ------------------------------------------------------------------ hero (EX-159)
## Round portrait above the spell bar: health ring, respawn countdown, level; click then click the
## battlefield to send the hero there (or click the hero itself).
func _build_hero_button() -> void:
	if level.hero == null:
		return
	var h := level.hero
	_hero_btn = Button.new()
	_hero_btn.flat = true
	_hero_btn.focus_mode = Control.FOCUS_NONE
	_hero_btn.custom_minimum_size = Vector2(132, 132)
	_hero_btn.size = _hero_btn.custom_minimum_size
	_hero_btn.tooltip_text = I18n.t("%s — niveau %d
Cliquez puis cliquez sur la carte pour le déplacer.") % [h.def["name"], h.hero_level]
	for st in ["normal", "hover", "pressed", "focus"]:
		_hero_btn.add_theme_stylebox_override(st, StyleBoxEmpty.new())
	var pic := TextureRect.new()
	var ip := "res://assets/gen/icons/big/%d.png" % int(h.def["gfx"])
	pic.texture = load(ip) if ResourceLoader.exists(ip) else null
	pic.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	pic.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	# inside the health ring (radius 56 inside), centred on the circle: it went over the ring at the bottom
	pic.position = Vector2(66 - 42, 66 - 42)
	pic.size = Vector2(84, 84)
	pic.mouse_filter = Control.MOUSE_FILTER_IGNORE
	pic.name = "pic"
	_hero_btn.draw.connect(func():
		var c := Vector2(66, 66)
		_hero_btn.draw_circle(c, 62, Color(0.1, 0.07, 0.05, 0.92))
		var k: float = h.hp / h.max_hp if h.alive else 0.0
		_hero_btn.draw_arc(c, 60, -PI / 2, -PI / 2 + TAU * k, 64, UITheme.GREEN, 7.0, true)
		_hero_btn.draw_arc(c, 64, 0.0, TAU, 64, UITheme.BRIGHT_GOLD if _hero_mode else UITheme.RIM_LIGHT, 3.0, true))
	_hero_btn.add_child(pic)
	# while the hero is down: a dark clock sector over its portrait, shrinking until it comes back (EX-207)
	var clock := Control.new()
	clock.size = Vector2(132, 132)
	clock.mouse_filter = Control.MOUSE_FILTER_IGNORE
	clock.draw.connect(func():
		var left := h.respawn_left()
		if left <= 0.0:
			return
		var k := clampf(left / Hero.RESPAWN, 0.0, 1.0)
		var pts := PackedVector2Array([Vector2(66, 66)])
		var a0 := -PI / 2.0 + TAU * (1.0 - k)
		for i in 49:
			var a := lerpf(a0, -PI / 2.0 + TAU, i / 48.0)
			pts.append(Vector2(66, 66) + Vector2(cos(a), sin(a)) * 58.0)
		clock.draw_colored_polygon(pts, Color(0, 0, 0, 0.55))
		clock.draw_line(Vector2(66, 66), Vector2(66, 66) + Vector2(cos(a0), sin(a0)) * 58.0, Color(1.0, 0.85, 0.4, 0.9), 3.0, true))
	clock.name = "clock"
	_hero_btn.add_child(clock)
	var lvl := LevelBadge.make(h.hero_level, 58.0)  # the hero's level, made to be seen (EX-297)
	lvl.position = Vector2(86, -10)
	_hero_btn.add_child(lvl)
	var timer := UITheme.outlined("", 52)
	timer.name = "timer"
	timer.size = Vector2(132, 132)
	timer.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	timer.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_hero_btn.add_child(timer)
	_hero_btn.pressed.connect(_toggle_hero_mode)
	root.add_child(_hero_btn)
	var mv := UITheme.outlined(I18n.t("Déplacer"), 20, UITheme.BRIGHT_GOLD)
	mv.name = "move"
	mv.set_meta("outside_ok", true)  # a caption under its round button, on purpose (ui_audit, EX-386)
	mv.size = Vector2(132, 26)
	mv.position = Vector2(0, 128)
	mv.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	mv.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hero_btn.add_child(mv)
	_build_special_button()


# ------------------------------------------------------------------ hero's special spell (EX-254)
var _special_btn: Button


## A round button beside the hero's portrait: the special spell, cast where the hero stands. Its clock and the
## seconds left (to the tenth) while it recharges; it flashes and breathes when it is ready.
func _build_special_button() -> void:
	var h := level.hero
	var sp := h.special()
	if sp.is_empty():
		return
	var col := h.special_color()
	var b := Button.new()
	b.focus_mode = Control.FOCUS_NONE
	b.custom_minimum_size = Vector2(116, 116)
	b.size = b.custom_minimum_size
	b.pivot_offset = b.size / 2.0
	_action_tile_styles(b, col, 58)
	b.tooltip_text = I18n.t("%s — sort spécial de %s  [F]\n%s\nRecharge : %d s") % [sp["name"], h.def["name"], sp.get("desc", ""), roundi(h.special_full_cd())]
	var ip := h.special_icon_path()
	if ResourceLoader.exists(ip):
		var pic := UITheme.icon_rect(load(ip), 70)
		pic.name = "pic"
		pic.position = Vector2(23, 23)
		pic.size = Vector2(70, 70)
		pic.mouse_filter = Control.MOUSE_FILTER_IGNORE
		b.add_child(pic)
	else:
		# this spell has no icon in the client: the game's own mark, in the spell's colour
		var mark := UITheme.icon("spark", 64, col.lightened(0.35))
		mark.name = "pic"
		mark.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		b.add_child(mark)
	var clock := Control.new()
	clock.name = "clock"
	clock.size = b.size
	clock.mouse_filter = Control.MOUSE_FILTER_IGNORE
	clock.draw.connect(func():
		var k := clampf(h.special_cd / maxf(h.special_full_cd(), 0.1), 0.0, 1.0)
		if k <= 0.0 and h.alive:
			return
		var c := b.size / 2.0
		var pts := PackedVector2Array([c])
		var a0 := -PI / 2.0 + TAU * (1.0 - (k if h.alive else 1.0))
		for i in 49:
			var a := lerpf(a0, -PI / 2.0 + TAU, i / 48.0)
			pts.append(c + Vector2(cos(a), sin(a)) * 52.0)
		if pts.size() >= 4:
			clock.draw_colored_polygon(pts, Color(0, 0, 0, 0.6)))
	b.add_child(clock)
	b.add_child(_glow(col, b.size, 58))
	var secs := UITheme.outlined("", 36, Color.WHITE)
	secs.name = "secs"
	secs.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	secs.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	secs.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	secs.mouse_filter = Control.MOUSE_FILTER_IGNORE
	b.add_child(secs)
	var kt := _key_tag("F")
	kt.position = Vector2(84, 80)
	b.add_child(kt)
	var nm := UITheme.outlined(String(sp["name"]), 20, col.lightened(0.4))
	nm.name = "name"
	nm.set_meta("outside_ok", true)  # a caption under its round button, on purpose (ui_audit, EX-386)
	nm.mouse_filter = Control.MOUSE_FILTER_IGNORE
	b.add_child(nm)
	nm.reset_size()
	nm.position = Vector2(0, 118)
	b.pressed.connect(_cast_special)
	h.special_cast.connect(func(_s): screen_flash(col, 0.2, 0.4))
	root.add_child(b)
	_special_btn = b


func _cast_special() -> void:
	if level.hero == null or _special_btn == null:
		return
	if not level.hero.cast_special():
		Audio.event("ui_error")
		Juice.bounce(_special_btn, 0.1, 0.25)
		return
	_ripple(_to_ui(level.hero.position))
	Juice.bounce(_special_btn, 0.25, 0.4)


func _update_special_button() -> void:
	if _special_btn == null or level.hero == null:
		return
	var h := level.hero
	_special_btn.position = Vector2(24 + 140, _screen().y - 316)
	var left := h.special_cd
	(_special_btn.get_node("secs") as Label).text = _tenths(left) if left > 0.0 else ""
	(_special_btn.get_node("pic") as Control).modulate = Color(0.5, 0.5, 0.55) if (left > 0.0 or not h.alive) else Color.WHITE
	_special_btn.get_node("clock").queue_redraw()
	var is_ready := h.special_ready()
	_ready_feedback(_special_btn, is_ready)
	if is_ready and not level.enemies.is_empty():
		Juice.pulse(_special_btn, 0.05, 1.0)
	else:
		Juice.stop_pulse(_special_btn)


func _toggle_hero_mode() -> void:
	_hero_mode = not _hero_mode
	if _hero_mode:
		_targeting = ""
		if _rally_mode:
			_rally_mode = false
			if _panel:
				_panel.visible = true
	level.hero.show_range = _hero_mode
	_hint.text = I18n.t("Cliquez sur la carte pour envoyer %s") % level.hero.def["name"] if _hero_mode else ""
	if _hero_mode:
		Juice.bounce(level.hero.sprite, 0.15)


func _update_hero_button() -> void:
	if _hero_btn == null or level.hero == null:
		return
	_hero_btn.position = Vector2(24, _screen().y - 322)
	var left := level.hero.respawn_left()
	(_hero_btn.get_node("timer") as Label).text = str(ceili(left)) if left > 0.0 else ""
	(_hero_btn.get_node("move") as Label).text = I18n.t("Cliquez la carte") if _hero_mode else (I18n.t("Déplacer") if left <= 0.0 else "")
	(_hero_btn.get_node("pic") as Control).modulate = Color(0.4, 0.4, 0.4) if left > 0.0 else Color.WHITE
	_hero_btn.get_node("clock").queue_redraw()
	_hero_btn.queue_redraw()


func _select(t: Tower) -> void:
	if _item_ui and _item_ui.try_equip(t):  # an item from the bag was waiting for a tower
		return
	_close_menus()
	_selected = t
	t.selected = true
	t.pick()
	_build_panel()


var _cost_buttons: Array = []  ## panel buttons enabled by the kamas (meta "cost")
var _panel_cds: Array = []     ## [icon, sweep, label, tower, spell key] of the open panel


## Rebuilds the panel in place (after an upgrade, a target change): no entrance animation.
func _refresh_panel() -> void:
	if _panel and _selected is Tower and is_instance_valid(_selected):
		_panel.queue_free()
		_panel = null
		_build_panel(false)


func _build_panel(animate := true) -> void:
	var t := _selected as Tower
	_cost_buttons.clear()
	_panel_cds.clear()
	_panel = PanelContainer.new()
	root.add_child(_panel)
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 22)
	_panel.add_child(h)
	# portrait: the tower's own animated outfit on a dark card
	var pc := PanelContainer.new()
	pc.add_theme_stylebox_override("panel", UITheme.card_box())
	pc.add_child(_outfit_preview(String(t.ldef["outfit"]), 1.1))
	h.add_child(pc)
	var info := VBoxContainer.new()
	info.custom_minimum_size.x = 540
	info.add_theme_constant_override("separation", 10)
	h.add_child(info)
	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 14)
	info.add_child(head)
	head.add_child(UITheme.heading(String(t.cdef["name"]), 38, UITheme.GOLD))
	head.add_child(_level_pips(t.lvl))
	var set_name: Variant = DB.outfits[t.ldef["outfit"]].get("set")
	var sub := String(set_name) if set_name else I18n.t("Tenue de base")
	if t.branch != "":
		sub = "%s  ·  %s" % [String(t.cdef["branches"][t.branch]["name"]), sub]
	info.add_child(UITheme.label(sub, 20, UITheme.MUTED))
	if t.slot and t.slot.bonus != "":
		info.add_child(UITheme.label(_rune_text(t.slot.bonus), 19, Color("8fc8ff") if t.slot.bonus == "range" else Color("ff9a6a")))
	var atk: Dictionary = DB.spells[t.ldef["attack"]]
	var dmg: Array = atk.get("dmg", [0, 0])
	var stats := HBoxContainer.new()
	stats.add_theme_constant_override("separation", 8)
	info.add_child(stats)
	# each figure on a tile with its pictogram (EX-400); the damage per second is the tower's own (stats_for), the
	# same figure as the upgrade card's
	var el := String(atk.get("el", "neutre"))
	var lo := roundi(dmg[0] * t.dmg_mult)
	var hi := roundi(dmg[1] * t.dmg_mult)
	var el_icon: String = {"neutre": "IconNeutral", "terre": "IconEarth", "feu": "IconFire", "eau": "IconWater", "air": "IconAir"}.get(el, "IconNeutral")
	stats.add_child(_stat_block(I18n.t("Dégâts"), "%d–%d" % [lo, hi], el_icon, UITheme.ELEMENT_COLORS.get(el, UITheme.TEXT),
		I18n.t("Élément : %s") % UITheme.element_name(el)))
	stats.add_child(_stat_block(I18n.t("Par seconde"), "%.0f" % float(t.stats_for(t.ldef)["dps"]), "sword", UITheme.ORANGE,
		I18n.t("Dégâts moyens par seconde de l'attaque")))
	stats.add_child(_stat_block(I18n.t("Cadence"), ("%.2f/s" % t.rate).replace(".", ","), "hourglass", UITheme.GOLD,
		I18n.t("Attaques par seconde")))
	stats.add_child(_stat_block(I18n.t("Portée"), str(roundi(t.range_px)), "target", Color("8fc8ff"),
		I18n.t("Rayon dans lequel la tour vise")))
	var spells := HBoxContainer.new()
	spells.add_theme_constant_override("separation", 8)
	for key in [t.ldef["attack"]] + Array(t.ldef.get("spells", [])):
		var sp: Dictionary = DB.spells[key]
		var ic := UITheme.spell_icon_rect(DB.spell_icon(key), 62)
		ic.tooltip_text = "%s
%s" % [sp["name"], _spell_text(sp)]
		ic.mouse_filter = Control.MOUSE_FILTER_STOP
		spells.add_child(ic)
		if key != t.ldef["attack"]:
			# live cooldown sweep and seconds left (EX-179)
			var cd := ColorRect.new()
			cd.color = Color(0, 0, 0, 0.6)
			cd.mouse_filter = Control.MOUSE_FILTER_IGNORE
			ic.add_child(cd)
			var sec := UITheme.outlined("", 20)
			sec.mouse_filter = Control.MOUSE_FILTER_IGNORE
			ic.add_child(sec)
			_panel_cds.append([ic, cd, sec, t, String(key)])
	if t.item != "":
		# the equipped item, its bonuses in the tooltip (EX-163)
		var it_ic := UITheme.icon_rect(DB.item_icon(t.item), 62)
		var it: Dictionary = DB.items.get(t.item, {})
		var lines: Array = [String(it.get("name", ""))]
		for k in it.get("bonus", {}):
			if ItemUI.BONUS_TEXT.has(k):
				lines.append(I18n.t(ItemUI.BONUS_TEXT[k]) % int(it["bonus"][k]))
		it_ic.tooltip_text = "
".join(lines)
		it_ic.mouse_filter = Control.MOUSE_FILTER_STOP
		spells.add_child(UITheme.label(I18n.t("  Objet"), 18, UITheme.MUTED))
		spells.add_child(it_ic)
	info.add_child(spells)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	info.add_child(row)
	# each action has its colour and its pictogram, the same everywhere (EX-252): rally in blue and first when
	# the tower has summons, targeting in gold, the class sheet in grey-blue, selling in red at the far end
	if _has_summons(t):
		var rb := UITheme.tint_button(Button.new(), UITheme.BLUE, true)
		rb.text = I18n.t("%s  Ralliement") % UITheme.ICON["flag"]
		rb.tooltip_text = I18n.t("Choisir où se postent les invocations de cette tour  [R]")
		rb.add_theme_font_size_override("font_size", 26)
		rb.custom_minimum_size.y = 62
		rb.pressed.connect(_start_rally)
		row.add_child(rb)
		if not _rally_shown:
			# the first time a summoner's panel opens, the action draws the eye
			_rally_shown = true
			Juice.pulse(rb, 0.06, 0.8)
			get_tree().create_timer(4.0, true, false, true).timeout.connect(func():
				if is_instance_valid(rb):
					Juice.stop_pulse(rb))
	var tgt := UITheme.tint_button(Button.new(), UITheme.GOLD)
	tgt.text = I18n.t("%s  Cible : %s") % [UITheme.ICON["target"], I18n.t(Tower.TARGET_LABELS[t.target_mode])]
	tgt.tooltip_text = I18n.t("Quel monstre cette tour vise en premier")
	tgt.pressed.connect(func(): t.cycle_target_mode(); _refresh_panel())
	row.add_child(tgt)
	var evo := UITheme.tint_button(Button.new(), UITheme.accent("options"))
	evo.text = I18n.t("%s  Évolutions") % UITheme.ICON["book"]
	evo.tooltip_text = I18n.t("Toutes les évolutions possibles de cette classe")
	evo.pressed.connect(func(): _show_evolutions(t.class_key))
	row.add_child(evo)
	var gap := Control.new()
	gap.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(gap)
	var sell := UITheme.tint_button(Button.new(), UITheme.RED)
	sell.text = I18n.t("%s  Vendre  +%d") % [UITheme.ICON["coin"], t.sell_value()]
	sell.tooltip_text = I18n.t("Retire la tour et rend 60 % des kamas investis")
	sell.pressed.connect(func():
		var at := _to_ui(t.position + Vector2(0, -60))
		var n := clampi(t.sell_value() / 40, 3, 10)
		level.sell_tower(t)
		_close_menus()
		_fly_coins(at, n))
	row.add_child(sell)
	if UITheme.is_touch():  # taller for a finger (EX-285)
		for c in row.get_children():
			if c is Button:
				(c as Button).custom_minimum_size.y = 66
	# upgrades
	if t.lvl < 2 or (t.lvl == 3):
		h.add_child(_upgrade_card(t, t.branch))
	elif t.lvl == 2:
		h.add_child(_upgrade_card(t, "A"))
		h.add_child(_upgrade_card(t, "B"))
	else:
		h.add_child(_skills_card(t))
	_keep_buttons(_panel, PANEL_K)
	_panel.reset_size()
	_panel.set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM, Control.PRESET_MODE_MINSIZE, 20)
	_panel.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_panel.grow_vertical = Control.GROW_DIRECTION_BEGIN
	# drawn smaller than it is laid out, its buttons kept at their size (EX-314); shrinks toward the bottom
	_panel.pivot_offset = Vector2(_panel.size.x / 2.0, _panel.size.y)
	_panel.scale = Vector2.ONE * PANEL_K
	# kept between the hero and spells (left) and the wave button (right) when there is room (EX-259)
	var free_l := 350.0
	var free_r := _screen().x - WAVE_BTN_SIZE.x - 34.0 - 20.0
	var vis := _visual_rect(_panel)
	if vis.size.x <= free_r - free_l:
		_panel.position.x += clampf(vis.position.x, free_l, free_r - vis.size.x) - vis.position.x
	if not animate:
		return
	_panel.modulate.a = 0.0
	_panel.position.y += 30
	var tw := _panel.create_tween().set_parallel(true)
	tw.tween_property(_panel, "modulate:a", 1.0, 0.14)
	tw.tween_property(_panel, "position:y", _panel.position.y - 30, 0.2).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)


## In battle the panels and counters are drawn smaller than the rest of the interface (EX-314): the game is
## easier to see, the buttons inside keep the size of every other button of the game.
const PANEL_K := 0.82
const TOP_BAR_K := 0.85


## Where a scaled control really shows on screen.
func _visual_rect(c: Control) -> Rect2:
	return Rect2(c.position + c.pivot_offset * (Vector2.ONE - c.scale), c.size * c.scale)


## Grows every button of a control that will be drawn at scale k, so that on screen it keeps its size.
func _keep_buttons(node: Node, k: float) -> void:
	for c in node.get_children():
		if c is Button:
			var b := c as Button
			var fs := b.get_theme_font_size("font_size")
			b.add_theme_font_size_override("font_size", roundi(fs / k))
			var ms := b.get_combined_minimum_size()
			b.custom_minimum_size = Vector2(maxf(b.custom_minimum_size.x / k, 0.0), maxf(b.custom_minimum_size.y, ms.y) / k)
			var im := b.get_theme_constant("icon_max_width")
			if im > 0:
				b.add_theme_constant_override("icon_max_width", roundi(im / k))
		_keep_buttons(c, k)


## Level 0..4 as five pips (gold = reached).
func _level_pips(lvl: int) -> Control:
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 6)
	h.alignment = BoxContainer.ALIGNMENT_CENTER
	for i in 5:
		var pip := Panel.new()
		pip.custom_minimum_size = Vector2(16, 16)
		var sb := StyleBoxFlat.new()
		sb.set_corner_radius_all(8)
		sb.bg_color = UITheme.GOLD if i <= lvl else Color("3a3027")
		sb.border_color = UITheme.RIM
		sb.set_border_width_all(2)
		pip.add_theme_stylebox_override("panel", sb)
		h.add_child(pip)
	return h


## A figure of the tower's panel (EX-400): a dark tile, its pictogram (a symbol, or a skin image such as the
## element's) in its colour, the name small above the value.
func _stat_block(title: String, value: String, icon := "", color := UITheme.TEXT, tip := "") -> Control:
	var p := PanelContainer.new()
	var s := StyleBoxFlat.new()
	s.bg_color = Color(0, 0, 0, 0.28)
	s.border_color = Color(color, 0.35)
	s.border_width_bottom = 2
	s.set_corner_radius_all(10)
	s.content_margin_left = 10
	s.content_margin_right = 14
	s.content_margin_top = 5
	s.content_margin_bottom = 6
	s.anti_aliasing = true
	p.add_theme_stylebox_override("panel", s)
	p.tooltip_text = tip
	p.mouse_filter = Control.MOUSE_FILTER_STOP if tip != "" else Control.MOUSE_FILTER_IGNORE
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 8)
	h.mouse_filter = Control.MOUSE_FILTER_IGNORE
	p.add_child(h)
	if icon != "":
		if UITheme.ICON.has(icon):
			var ic := UITheme.icon(icon, 26, color)
			ic.custom_minimum_size = Vector2(30, 30)
			h.add_child(ic)
		else:
			h.add_child(_skin_icon(icon, 30))
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", -4)
	v.mouse_filter = Control.MOUSE_FILTER_IGNORE
	v.add_child(UITheme.label(title.to_upper(), 14, UITheme.MUTED))
	var l := UITheme.label(value, 23, color.lerp(UITheme.TEXT, 0.4))
	l.add_theme_font_override("font", UITheme.font(true))
	v.add_child(l)
	h.add_child(v)
	return p


func _any_summon(t: Tower) -> bool:
	return DB.tower_level(t.class_key, t.lvl, t.branch).has("summon")


var _rally_shown := false


func _has_summons(t: Tower) -> bool:
	return is_instance_valid(t) and (t.ldef.has("summon") or (t.lvl < 4 and _any_summon(t)))


## The next click on the map sets where the selected tower's summons stand.
func _start_rally() -> void:
	if not (_selected is Tower):
		return
	_targeting = ""
	if _hero_mode:
		_toggle_hero_mode()
	_rally_mode = true
	_hint.text = I18n.t("Cliquez sur le chemin, dans la portée de la tour, pour y poster ses invocations (clic droit : annuler)")
	if _panel:
		_panel.visible = false  # the rally point may be under the panel


func _upgrade_card(t: Tower, b: String) -> Control:
	var next := DB.tower_level(t.class_key, t.lvl + 1, b)
	var accent := Color(0, 0, 0, 0)
	var head := I18n.t("Niveau %d") % (t.lvl + 1)
	if t.lvl == 2:
		var br: Dictionary = t.cdef["branches"][b]
		head = String(br["name"])
		accent = UITheme.ELEMENT_COLORS.get(String(br.get("element", "neutre")), UITheme.RIM)
	var card := PanelContainer.new()
	card.add_theme_stylebox_override("panel", UITheme.card_box(accent))
	var v := VBoxContainer.new()
	v.custom_minimum_size.x = 330
	v.add_theme_constant_override("separation", 6)
	card.add_child(v)
	v.add_child(UITheme.heading(head, 27, UITheme.GOLD if accent.a == 0.0 else accent))
	if t.lvl == 2:
		v.add_child(UITheme.label(I18n.t("Voie ") + UITheme.element_name(String(t.cdef["branches"][b].get("element", "neutre"))), 16, UITheme.MUTED))
	var hb := HBoxContainer.new()
	hb.add_child(_outfit_preview(String(next["outfit"]), 0.78))
	var stats := VBoxContainer.new()
	stats.add_theme_constant_override("separation", 4)
	var sp: Dictionary = DB.spells[next["attack"]]
	stats.add_child(UITheme.label(String(sp["name"]), 21, UITheme.TEXT))
	# before → after (EX-369): what this tower has now, what the level gives, here (slot, items, upgrades)
	var now := t.stats_for(t.ldef)
	var after := t.stats_for(next)
	for row in [[I18n.t("Dégâts"), now["hit"], after["hit"], "%d"], [I18n.t("Dégâts/s"), now["dps"], after["dps"], "%.0f"],
			[I18n.t("Cadence"), now["rate"], after["rate"], "%.2f"], [I18n.t("Portée"), now["range"], after["range"], "%d"]]:
		var a: float = row[1]
		var z: float = row[2]
		var col := UITheme.MUTED if absf(z - a) < 0.005 else (UITheme.GREEN if z > a else UITheme.RED)
		var pct := ("  (%+d %%)" % roundi((z - a) * 100.0 / a)) if a > 0.0 and absf(z - a) >= 0.005 else ""
		var fmt: String = row[3]
		stats.add_child(UITheme.label("%s  %s → %s%s" % [row[0], (fmt % a).replace(".", ","), (fmt % z).replace(".", ","), pct], 18, col))
	var icons := HBoxContainer.new()
	icons.add_theme_constant_override("separation", 6)
	for key in next.get("spells", []):
		var ic := UITheme.spell_icon_rect(DB.spell_icon(key), 50)
		ic.tooltip_text = "%s
%s" % [DB.spells[key]["name"], _spell_text(DB.spells[key])]
		ic.mouse_filter = Control.MOUSE_FILTER_STOP
		icons.add_child(ic)
	stats.add_child(icons)
	hb.add_child(stats)
	v.add_child(hb)
	if t.lvl == 2:
		var d := UITheme.label(String(t.cdef["branches"][b]["desc"]), 18, UITheme.TEXT)
		d.autowrap_mode = TextServer.AUTOWRAP_WORD
		d.custom_minimum_size.x = 320
		v.add_child(d)
	var set_name: Variant = DB.outfits[next["outfit"]].get("set")
	if set_name:
		v.add_child(UITheme.label(String(set_name), 16, UITheme.MUTED))
	var btn := UITheme.primary(Button.new())
	var cost := int(next["cost"])
	btn.text = I18n.t("Améliorer   %d") % cost
	var kama := UITheme.SKIN + "KamaSymbol.png"
	if ResourceLoader.exists(kama):
		btn.icon = load(kama)
		btn.expand_icon = false
		btn.add_theme_constant_override("icon_max_width", 26)
	btn.disabled = level.kamas < cost
	btn.set_meta("cost", cost)
	if UITheme.is_touch():
		btn.custom_minimum_size.y = 66
	_cost_buttons.append(btn)
	# the button always sits at the bottom of its card, whatever the text above (EX-185)
	var spacer := Control.new()
	spacer.size_flags_vertical = Control.SIZE_EXPAND_FILL
	v.add_child(spacer)
	btn.pressed.connect(func():
		level.range_ring.upgrade_r = 0.0
		if level.upgrade_tower(t, b):
			_refresh_panel())
	v.add_child(btn)
	# hovering the card draws the next range on the ground, around the tower's own (EX-369)
	var next_r: float = after["range"]
	for c: Control in [card, btn]:
		c.mouse_entered.connect(func(): level.range_ring.upgrade_r = next_r)
		c.mouse_exited.connect(func():
			if not card.get_global_rect().has_point(card.get_global_mouse_position()):
				level.range_ring.upgrade_r = 0.0)
	card.tree_exiting.connect(func(): if is_instance_valid(level) and level.range_ring: level.range_ring.upgrade_r = 0.0)
	return card


## Small live preview of an outfit (idle loop) for panels and branch comparison.
func _outfit_preview(outfit_id: String, sc: float) -> Control:
	# crisp 3x still (assets/gen/portraits): the upscaled battlefield atlas looked pixelated
	return Portrait.make(outfit_id, 260.0 * sc)


func _spell_text(sp: Dictionary) -> String:
	return SpellText.spell_text(sp)


# ------------------------------------------------------------------ pause / end
## The pause button (and the controller's Start): a pause to think (EX-298, D109). The battle stops under a light
## veil, the player still builds, upgrades, sends the hero, places rally points and aims spells (they go off when
## the battle resumes); the menu is one button away.
func _toggle_pause() -> void:
	if _pause or _tactical:
		_resume_all()
	else:
		_start_tactical()


func _resume_all() -> void:
	if _pause:
		_pause.queue_free()
		_pause = null
	if _tactical:
		var t := _tactical
		_tactical = null
		var tw := t.create_tween()
		tw.tween_property(t, "modulate:a", 0.0, 0.15)
		tw.tween_callback(t.queue_free)
	get_tree().paused = false


func _start_tactical() -> void:
	get_tree().paused = true
	Audio.event("ui_click")
	_tactical = Control.new()
	_tactical.set_anchors_preset(Control.PRESET_FULL_RECT)
	_tactical.mouse_filter = Control.MOUSE_FILTER_IGNORE  # the battlefield stays in reach
	var veil := ColorRect.new()
	veil.set_anchors_preset(Control.PRESET_FULL_RECT)
	veil.mouse_filter = Control.MOUSE_FILTER_IGNORE
	veil.color = Color(0.02, 0.03, 0.08, 0.0)
	_tactical.add_child(veil)
	veil.create_tween().tween_property(veil, "color:a", 0.3, 0.2)
	var col := VBoxContainer.new()
	col.mouse_filter = Control.MOUSE_FILTER_IGNORE
	col.add_theme_constant_override("separation", 10)
	col.set_anchors_and_offsets_preset(Control.PRESET_CENTER_TOP)
	col.position.y = 150.0
	_tactical.add_child(col)
	var t := UITheme.heading(I18n.t("Pause"), 64, Color("9cc8ff"))
	t.add_theme_font_override("font", UITheme.title_font(700))
	t.add_theme_constant_override("outline_size", 10)
	t.add_theme_color_override("font_outline_color", Color(0.03, 0.05, 0.12, 0.9))
	t.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	col.add_child(t)
	var hint := UITheme.outlined(I18n.t("Placez vos tours, déplacez vos personnages, préparez vos sorts"), 26, UITheme.TEXT)
	hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	col.add_child(hint)
	var row := HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_theme_constant_override("separation", 20)
	col.add_child(row)
	var go := UITheme.tint_button(Button.new(), UITheme.GREEN)
	go.text = UITheme.ICON["play"] + "  " + I18n.t("Reprendre")
	go.pressed.connect(_resume_all)
	var menu := UITheme.tint_button(Button.new(), UITheme.BLUE)
	menu.text = I18n.t("Menu")
	menu.pressed.connect(_open_menu)
	for b in [go, menu]:
		b.custom_minimum_size = Vector2(280, 96 if UITheme.is_touch() else 82)
		b.add_theme_font_size_override("font_size", 30)
		b.focus_mode = Control.FOCUS_NONE
		row.add_child(b)
	root.add_child(_tactical)
	root.move_child(_tactical, 0)  # under the HUD: its buttons, rings and panels stay on top
	col.reset_size()
	col.position.x = (root.size.x - col.size.x) / 2.0


## The battle's menu (Escape, or the pause's Menu button): resume, options, restart, leave.
func _open_menu() -> void:
	if _pause:
		return
	_close_menus()
	get_tree().paused = true
	if _tactical:
		_tactical.visible = false  # its banner showed through the window (EX-399)
	if level.map.has("ultimate"):
		var u: Dictionary = level.map["ultimate"]
		var box := _modal(I18n.t("Pause"), [
			[I18n.t("Reprendre"), _toggle_pause, "play"],
			[I18n.t("Options"), func(): OptionsMenu.open(root), "gear"],
			[I18n.t("Quitter (reprendre cette étape plus tard)"), func(): level.save_checkpoint(); Game.menu_request = "ultime"; Game.to_menu(), "exit"],
			[I18n.t("Abandonner la course"), func(): UITheme.confirm_abandon_run(root, func(): Ultimate.abandon_run(); Game.menu_request = "ultime"; Game.to_menu()), "skull"],
		], UITheme.VIOLET)
		var info := UITheme.label(I18n.t("Étape %d  ·  %s  ·  graine %s") % [int(u["stage"]), u["biome_name"], u["seed"]], 26, UltimateMenu.ACCENT)
		info.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		box.get_child(0).add_child(info)
		box.get_child(0).move_child(info, 1)
		box.reset_size()
		_pause = box.get_parent()
		return
	var entries: Array = [
		[I18n.t("Reprendre"), _toggle_pause, "play"],
		[I18n.t("Options"), func(): OptionsMenu.open(root), "gear"],
		[I18n.t("Recommencer la carte"), func(): level.drop_checkpoint(); Game.start_map(level.map_id), "flag"],
	]
	if level.can_resume_later():
		# leaving keeps the battle: it resumes at the start of this wave, with the same team (EX-255)
		entries.append([I18n.t("Quitter (reprendre plus tard)"), func(): level.save_checkpoint(); Game.to_menu(), "exit"])
		entries.append([I18n.t("Abandonner la partie"), func(): level.drop_checkpoint(); Game.to_menu(), "skull"])
	else:
		entries.append([I18n.t("Quitter la carte"), func(): level.drop_checkpoint(); Game.to_menu(), "exit"])
	var pm := _modal(I18n.t("Pause"), entries, UITheme.BLUE)
	if level.can_resume_later():
		var note := UITheme.label(I18n.t("En quittant, la partie reprendra au début de la vague %d, avec la même équipe.") % (level.wave_index + 1), 22, UITheme.MUTED)
		note.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		pm.get_child(0).add_child(note)  # under the choices it is about
		pm.reset_size()
	_pause = pm.get_parent()


func _on_end(won: bool, stars: int) -> void:
	_close_menus()
	if level.map.has("ultimate"):
		_on_end_ultimate(won)
		return
	var title := I18n.t("Victoire !") if won else I18n.t("Défaite...")
	var buttons: Array = [
		[I18n.t("Rejouer"), func(): Game.start_map(level.map_id), "flag"],
		[I18n.t("Carte du monde"), Game.to_menu, "back"],
	]
	if won:
		# straight to the next map's preparation, without going back through the world map (D79)
		var next := _next_map()
		if next != "":
			buttons.push_front([I18n.t("Carte suivante"), func(): Game.menu_request = "equipe:" + next; Game.to_menu(), "play"])
		if level.ultimate_unlocked:
			buttons.insert(1 if next != "" else 0, [I18n.t("Découvrir le Mode Ultime"), func(): Game.menu_request = "ultime"; Game.to_menu(), "infinity"])
	var box := _modal(title, buttons, UITheme.GOLD if won else UITheme.RED, won)
	if not won:
		var st := _end_stats(false)
		box.get_child(0).add_child(st)
		box.get_child(0).move_child(st, 1)
	if won:
		Juice.confetti(root, 110)
		root.move_child(root.get_child(root.get_child_count() - 1), box.get_parent().get_index())  # behind the window
	if won and level.ultimate_unlocked:
		var ul := UITheme.label(I18n.t("Campagne terminée : le Mode Ultime est ouvert !"), 30, UltimateMenu.ACCENT)
		ul.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		box.get_child(0).add_child(ul)
		box.get_child(0).move_child(ul, 1)
	if won:
		for hid in level.secret_unlocked:  # EX-417: the secret character steps out of the shadows
			var reveal := _secret_reveal(String(hid))
			box.get_child(0).add_child(reveal)
			box.get_child(0).move_child(reveal, 1)
	if won:
		var row := HBoxContainer.new()
		row.alignment = BoxContainer.ALIGNMENT_CENTER
		row.add_theme_constant_override("separation", 18)
		box.get_child(0).add_child(row)
		box.get_child(0).move_child(row, 1)
		for i in 3:
			var s: Control = _skin_icon("Star", 110)
			if i >= stars:
				s.modulate = Color(0.35, 0.32, 0.28, 0.8)  # the star not earned, greyed
			row.add_child(s)
			s.pivot_offset = Vector2(55, 55)
			s.scale = Vector2.ZERO
			var tw := s.create_tween().set_ignore_time_scale(true)
			tw.tween_interval(0.9 + i * 0.45)
			if i < stars:
				tw.tween_callback(func(): Audio.event("end_star"))
			tw.tween_property(s, "scale", Vector2.ONE * 1.35, 0.16).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
			tw.tween_property(s, "scale", Vector2.ONE, 0.22).set_trans(Tween.TRANS_ELASTIC).set_ease(Tween.EASE_OUT)
		var lv := _end_stats(true)
		box.get_child(0).add_child(lv)
		box.get_child(0).move_child(lv, 2)
		# the campaign's password (EX-275): optional, the progress is saved anyway
		var code := Save.campaign_code(level.map_id)
		if code != "":
			var cv := VBoxContainer.new()
			cv.name = "CampaignCode"
			cv.add_theme_constant_override("separation", 2)
			var cl := UITheme.label(I18n.t("Code de campagne : %s") % code, 30, UITheme.BRIGHT_GOLD)
			cl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
			cv.add_child(cl)
			var ch := UITheme.label(I18n.t("Note-le si tu veux : saisi dans Options → Code, il rétablit ta campagne jusqu'ici. Ce n'est pas nécessaire, ta progression est sauvegardée."), 20, UITheme.MUTED)
			ch.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
			ch.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			ch.custom_minimum_size.x = 640
			cv.add_child(ch)
			box.get_child(0).add_child(cv)
			box.get_child(0).move_child(cv, 3)
	_battle_report(box)


## The next playable map of the campaign after this one, "" when there is none or it is still locked.
func _next_map() -> String:
	var maps: Array = DB.campaign.get("maps", [])
	for i in maps.size() - 1:
		if String(maps[i]["id"]) == level.map_id:
			var nx: Dictionary = maps[i + 1]
			return String(nx["id"]) if nx.get("playable", false) and Save.is_unlocked(String(nx["id"])) else ""
	return ""


## End of an Ultimate stage (EX-239): a cleared stage chains to the next one without the menu; a defeat closes
## the run and shows what it reached.
## The secret hero unlocked by this victory (EX-417): its portrait out of a black silhouette, its name, how to take it.
func _secret_reveal(hid: String) -> Control:
	var hd: Dictionary = DB.heroes.get(hid, {})
	var card := PanelContainer.new()
	card.name = "SecretHero"
	card.add_theme_stylebox_override("panel", UITheme.card_box(Color("ff9a3a")))
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 16)
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	card.add_child(row)
	var pic := CreatureStill.make(int(hd.get("gfx", 0)), Vector2(120, 110))
	pic.modulate = Color(0, 0, 0, 1)
	row.add_child(pic)
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 0)
	row.add_child(col)
	col.add_child(UITheme.label(I18n.t("PERSONNAGE SECRET DÉBLOQUÉ"), 18, Color("ffc27a")))
	col.add_child(UITheme.heading("%s, %s" % [String(hd.get("name", "")), _lower_first(String(hd.get("title", "")))], 32, UITheme.BRIGHT_GOLD))
	col.add_child(UITheme.label(I18n.t("À choisir parmi les héros avant une bataille."), 18, UITheme.TEXT))
	var tw := pic.create_tween().set_ignore_time_scale(true)
	tw.tween_interval(1.4)
	tw.tween_callback(func(): Audio.event("boss_appear"))
	tw.tween_property(pic, "modulate", Color(1, 1, 1, 1), 0.9).set_trans(Tween.TRANS_SINE)
	return card


static func _lower_first(s: String) -> String:
	return s.left(1).to_lower() + s.substr(1)


func _on_end_ultimate(won: bool) -> void:
	var r: Dictionary = level.ultimate_result
	var u: Dictionary = level.map["ultimate"]
	var stage := int(r.get("stage", u["stage"]))
	var lines: Array = []  # [text, colour]
	var box: PanelContainer
	if won:
		box = _modal(I18n.t("Étape %d réussie !") % stage, [
			[I18n.t("Étape suivante"), Ultimate.next_stage, "play"],
			[I18n.t("Quitter (la course est gardée)"), func(): Game.menu_request = "ultime"; Game.to_menu(), "exit"],
		], UITheme.VIOLET, true)
		Juice.confetti(root, 70, [UITheme.VIOLET, Color("e0d0ff"), UITheme.GOLD])
		root.move_child(root.get_child(root.get_child_count() - 1), box.get_parent().get_index())
		if r.get("record", false):
			lines.append([I18n.t("Nouveau record : étape %d !") % stage, UITheme.BRIGHT_GOLD])
		lines.append([I18n.t("+%d points  ·  %d au total") % [int(r.get("score_gain", 0)), int(r.get("score", 0))], UITheme.TEXT])
		var back := int(r.get("lives_back", 0))
		lines.append([I18n.t("Vies : %d%s") % [int(r.get("lives", level.lives)), (I18n.t("  (+%d regagnées)") % back) if back > 0 else ""], UITheme.TEXT])
		var seed_text := String(u["seed"])
		var nb: Dictionary = Ultimate.data["biomes"][UltimateGen.biome_for(Ultimate.data, seed_text, stage + 1)]
		var nsp := UltimateGen.special_for(Ultimate.data, seed_text, stage + 1)
		lines.append([I18n.t("Étape %d : %s%s") % [stage + 1, nb["name"], (I18n.t("  ·  Défi : %s") % Ultimate.data["specials"][nsp]["name"]) if nsp != "" else ""], UltimateMenu.ACCENT])
	else:
		box = _modal(I18n.t("Course terminée"), [
			[I18n.t("Nouvelle course"), func(): Game.menu_request = "ultime"; Game.to_menu(), "infinity"],
			[I18n.t("Menu principal"), Game.to_menu, "back"],
		], UITheme.RED)
		lines.append([I18n.t("Tombé à l'étape %d  ·  %d étape(s) réussie(s)") % [stage, stage - 1 if stage > 1 else 0], UITheme.TEXT])
		lines.append([I18n.t("Score : %d  ·  graine %s") % [int(r.get("score", 0)), u["seed"]], UITheme.TEXT])
		lines.append([I18n.t("Meilleure étape : %d") % int(Ultimate.stats()["best_stage"]), UltimateMenu.ACCENT])
	for m in r.get("milestones", []):
		lines.append([I18n.t("Palier atteint : %s%s") % [m["name"], (I18n.t("  ·  titre « %s »") % m["title"]) if m.has("title") else ""], UITheme.BRIGHT_GOLD])
	var at := 1
	for l in lines:
		var lb := UITheme.label(String(l[0]), 28, l[1])
		lb.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		box.get_child(0).add_child(lb)
		box.get_child(0).move_child(lb, at)
		at += 1
	_battle_report(box)
	box.reset_size()


## The end-of-battle report (EX-365, EX-414): for each class placed (its summons and zones counted with it) with
## how many of it were placed, « Iop (3) », the hero and the rest (player spells, map elements), the damage really
## dealt, its share and the monsters finished off, strongest first, as bars; a class placed that dealt no damage (a
## support) is listed too. Under the title, the battle in figures: towers placed, upgrades, sales, kamas spent,
## elites and bosses beaten, monsters let through. Placed above the window's buttons.
func _battle_report(box: PanelContainer) -> void:
	var rows: Array = []
	var total := 0.0
	for k in level.report:
		total += float(level.report[k]["dmg"])
	var keys: Array = level.report.keys()
	for k in level.placed:
		if not keys.has(k):
			keys.append(k)
	if total < 1.0 and level.placed.is_empty():
		return
	for k in keys:
		var r: Dictionary = level.report.get(k, {"dmg": 0.0, "kills": 0})
		var n_placed := int(level.placed.get(k, 0))
		if float(r["dmg"]) < 1.0 and int(r["kills"]) == 0 and n_placed == 0:
			continue
		var name := I18n.t("Sorts et décor")
		var col := UITheme.MUTED
		if k == "hero":
			name = String(DB.heroes.get(level.hero.hero_id, {}).get("name", I18n.t("Héros"))) if level.hero else I18n.t("Héros")
			col = UITheme.BRIGHT_GOLD
		elif DB.classes.has(k):
			name = String(DB.classes[k]["name"])
			col = UITheme.class_colour(k)
		if n_placed > 0:
			name += " (%d)" % n_placed
		rows.append([name, float(r["dmg"]), int(r["kills"]), col])
	rows.sort_custom(func(a, b): return a[1] > b[1])
	var v: VBoxContainer = box.get_child(0)
	var wrap := VBoxContainer.new()
	wrap.name = "BattleReport"
	wrap.add_theme_constant_override("separation", 6)
	var head := UITheme.label(I18n.t("Bilan du combat"), 24, UITheme.GOLD)
	head.add_theme_font_override("font", UITheme.title_font(700))
	wrap.add_child(head)
	var towers_n := 0
	for k in level.placed:
		towers_n += int(level.placed[k])
	var facts: Array = [
		[UITheme.ICON["flag"], I18n.t("%d tours posées") % towers_n],
		[UITheme.ICON["star"], I18n.t("%d améliorations") % level.stat_upgrades],
		[UITheme.ICON["coin"], I18n.t("%s kamas dépensés") % _thousands(level.stat_spent)],
	]
	if level.stat_sold > 0:
		facts.append([UITheme.ICON["coin"], I18n.t("%d revendues") % level.stat_sold])
	if level.stat_elites > 0:
		facts.append([UITheme.ICON["skull"], I18n.t("%d élites") % level.stat_elites])
	if level.stat_bosses > 0:
		facts.append([UITheme.ICON["skull"], I18n.t("%d boss") % level.stat_bosses])
	facts.append([UITheme.ICON["heart"], I18n.t("%d fuite(s)") % level.stat_leaks])
	var fl := HFlowContainer.new()
	fl.name = "ReportFacts"
	fl.add_theme_constant_override("h_separation", 8)
	fl.add_theme_constant_override("v_separation", 6)
	fl.custom_minimum_size.x = 700
	for f in facts:
		fl.add_child(UITheme.chip("%s  %s" % [f[0], f[1]], UITheme.PARCHMENT, 19))
	wrap.add_child(fl)
	rows.sort_custom(func(a, b): return a[1] > b[1])
	if rows.is_empty():
		v.add_child(wrap)
		return
	var best: float = maxf(rows[0][1], 1.0)
	for r in rows:
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 12)
		var n := UITheme.label(String(r[0]), 21, Color(r[3]).lerp(Color.WHITE, 0.35))
		n.custom_minimum_size.x = 200
		n.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		row.add_child(n)
		var bar := Control.new()
		bar.custom_minimum_size = Vector2(240, 22)
		bar.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		var k: float = float(r[1]) / maxf(best, 1.0)
		var c: Color = r[3]
		bar.draw.connect(func():
			bar.draw_rect(Rect2(Vector2.ZERO, bar.size), Color(0, 0, 0, 0.35))
			bar.draw_rect(Rect2(Vector2.ZERO, Vector2(bar.size.x * k, bar.size.y)), c.darkened(0.1)))
		row.add_child(bar)
		var txt := UITheme.label(I18n.t("%s  ·  %d %%  ·  %d achevé(s)") % [_thousands(int(r[1])), roundi(float(r[1]) * 100.0 / maxf(total, 1.0)), int(r[2])], 20, UITheme.TEXT)
		row.add_child(txt)
		wrap.add_child(row)
	v.add_child(wrap)
	# above the buttons: they are the window's last children
	var first_button := v.get_child_count() - 1
	for i in v.get_child_count():
		if v.get_child(i) is Button:
			first_button = i
			break
	v.move_child(wrap, first_button)
	_fit_modal.call_deferred(box)


## A window taller than the screen (the report under a victory, on a phone) is shrunk until it fits (EX-365).
func _fit_modal(p: PanelContainer) -> void:
	await get_tree().process_frame
	await get_tree().process_frame
	if not is_instance_valid(p):
		return
	p.reset_size()
	var k := minf(1.0, (_screen().y - 40.0) / maxf(p.size.y, 1.0))
	p.pivot_offset = p.size / 2.0
	if k < 1.0:
		await get_tree().create_timer(0.32, true, false, true).timeout  # after its pop-in
		if is_instance_valid(p):
			p.create_tween().set_ignore_time_scale(true).tween_property(p, "scale", Vector2.ONE * k, 0.15)


static func _thousands(n: int) -> String:
	var s := str(absi(n))
	var out := ""
	while s.length() > 3:
		out = " " + s.substr(s.length() - 3) + out
		s = s.substr(0, s.length() - 3)
	return s + out


## A window over the dimmed battle (EX-398): a cloth band in the colour of what happened (victory gold, defeat red,
## pause blue, Ultimate violet) carrying the title, the main choice first and large in orange, the others two by
## two under it with their pictogram, the choices that give something up in red. A victory has slow rays of light
## behind the window. It pops in (unless motion is reduced); everything runs in real time (the game may be paused).
func _modal(title: String, buttons: Array, accent := UITheme.GOLD, rays := false) -> PanelContainer:
	var calm := Juice.calm()
	var dim := ColorRect.new()
	dim.color = Color(0.02, 0.015, 0.01, 0.62 if calm else 0.0)
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.add_child(dim)
	if not calm:
		dim.create_tween().set_ignore_time_scale(true).tween_property(dim, "color:a", 0.62, 0.2)
	if rays:
		dim.add_child(_rays(accent, calm))
	var p := PanelContainer.new()
	var psb := UITheme.panel_box()
	psb.content_margin_left = 34
	psb.content_margin_right = 34
	psb.content_margin_top = 22
	psb.content_margin_bottom = 30
	psb.set_corner_radius_all(26)
	psb.border_color = accent
	psb.set_border_width_all(3)
	psb.shadow_color = Color(accent.darkened(0.6), 0.6)
	psb.shadow_size = 30
	p.add_theme_stylebox_override("panel", psb)
	dim.add_child(p)
	var v := VBoxContainer.new()
	v.custom_minimum_size.x = 780
	v.add_theme_constant_override("separation", 18)
	p.add_child(v)
	var bar := PanelContainer.new()
	bar.custom_minimum_size.y = 104
	var t := UITheme.outlined(title, 60, accent.lightened(0.6))
	t.add_theme_font_override("font", UITheme.title_font(700))
	t.add_theme_constant_override("outline_size", 12)
	t.add_theme_color_override("font_outline_color", Color(accent.darkened(0.8), 0.95))
	t.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	t.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	bar.add_child(t)
	UITheme.decorate_title_bar(bar, accent.darkened(0.15), t)
	v.add_child(bar)
	var row: HBoxContainer = null
	for i in buttons.size():
		var b: Array = buttons[i]
		var btn := Button.new()
		var ic := String(b[2]) if b.size() > 2 else ""
		btn.text = ((String(UITheme.ICON.get(ic, ic)) + "   ") if ic != "" else "") + String(b[0])
		btn.set_meta("label", String(b[0]))  # the choice without its pictogram (tests)
		btn.pressed.connect(b[1])
		if i == 0:
			btn.custom_minimum_size.y = 100
			btn.add_theme_font_size_override("font_size", 36)
			UITheme.primary(btn)
			v.add_child(btn)
		else:
			# the other choices two by two; one left alone takes the whole row
			if row == null or row.get_child_count() == 2:
				row = HBoxContainer.new()
				row.add_theme_constant_override("separation", 16)
				v.add_child(row)
			btn.custom_minimum_size.y = 82
			btn.add_theme_font_size_override("font_size", 27)
			btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			if ic == "skull" or String(b[0]).begins_with("Abandonner"):
				UITheme.tint_button(btn, UITheme.RED)
			row.add_child(btn)
		if not calm:
			btn.modulate.a = 0.0
			btn.create_tween().set_ignore_time_scale(true).tween_property(btn, "modulate:a", 1.0, 0.2).set_delay(0.12 + i * 0.05)
	p.reset_size()
	p.set_anchors_and_offsets_preset(Control.PRESET_CENTER, Control.PRESET_MODE_MINSIZE)
	p.grow_horizontal = Control.GROW_DIRECTION_BOTH
	p.grow_vertical = Control.GROW_DIRECTION_BOTH
	p.pivot_offset = p.size / 2.0
	if not calm:
		p.scale = Vector2.ONE * 0.8
		p.modulate.a = 0.0
		var tw := p.create_tween().set_ignore_time_scale(true).set_parallel(true)
		tw.tween_property(p, "scale", Vector2.ONE, 0.3).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
		tw.tween_property(p, "modulate:a", 1.0, 0.15)
	return p


## Slow rays of light from the middle of the screen, behind a victory's window: soft, they turn by themselves.
func _rays(col: Color, still: bool) -> Control:
	var c := Control.new()
	c.name = "rays"
	c.set_anchors_preset(Control.PRESET_FULL_RECT)
	c.mouse_filter = Control.MOUSE_FILTER_IGNORE
	c.set_meta("a", 0.0)
	c.draw.connect(func():
		var o := c.size / 2.0
		var reach := c.size.length()
		var a0: float = c.get_meta("a")
		for i in 14:
			var a := a0 + TAU * i / 14.0
			c.draw_polygon(PackedVector2Array([o, o + Vector2.from_angle(a - 0.075) * reach, o + Vector2.from_angle(a + 0.075) * reach]),
				PackedColorArray([Color(col.lightened(0.3), 0.16), Color(col, 0.0), Color(col, 0.0)]))
		for k in 6:
			c.draw_circle(o, 520.0 - k * 80.0, Color(col.lightened(0.4), 0.025)))
	c.modulate.a = 0.0
	var tw := c.create_tween().set_ignore_time_scale(true)
	tw.tween_property(c, "modulate:a", 1.0, 0.6)
	if not still:
		var spin := c.create_tween().set_ignore_time_scale(true).set_loops()
		spin.tween_method(func(x: float): c.set_meta("a", x); c.queue_redraw(), 0.0, TAU / 14.0, 6.0)
	return c


## The battle in a few figures under the end window's title (EX-398): lives kept, monsters beaten, length of the
## battle, kamas in the purse; a defeat says how far it went.
func _end_stats(won: bool) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.name = "EndStats"
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_theme_constant_override("separation", 12)
	var secs := int(level.time)
	var items: Array = []
	if won:
		items.append([UITheme.ICON["heart"], "%d / %d" % [level.lives, level.max_lives], Color("e05a4a")])
	else:
		items.append([UITheme.ICON["flag"], I18n.t("vague %d / %d") % [maxi(level.wave_index + 1, 0), level.waves.size()], UITheme.BLUE])
	items.append([UITheme.ICON["skull"], I18n.t("%d vaincus") % level.stat_kills, UITheme.PARCHMENT])
	items.append([UITheme.ICON["hourglass"], "%d:%02d" % [secs / 60, secs % 60], UITheme.PARCHMENT])
	if won:
		items.append([UITheme.ICON["coin"], _thousands(level.kamas), UITheme.GOLD])
	for it in items:
		row.add_child(UITheme.chip("%s  %s" % [it[0], it[1]], it[2], 24))
	return row


func _clear(n: Node) -> void:
	for c in n.get_children():
		# out of the tree at once: a frame measured right after (reset_size) must not count the old content,
		# or a tooltip keeps the height of what it showed before (seen in the browser build)
		n.remove_child(c)
		c.queue_free()
