extends Control
## Main menu: a backdrop veiled by drifting clouds, a home page (logo + main choices) and pages for the
## campaign (map choice), the twelve classes, the bestiary. Options open over any page.

const HALF_LIFE := 0.7  ## pointer clearing in the clouds fades with this half-life (s)
const DISCORD_URL := "https://discord.gg/dt4aP5VK4D"
const DISCORD_COLOR := Color("7983f5")  ## Discord's blurple, a little lighter to read on the dark buttons

var _clouds: ColorRect
var _veil: ColorRect  ## darkens the backdrop behind a page so its window reads well (EX-246)
var _wind := 0.0
var _pages: Dictionary = {}
var _current := ""


func _ready() -> void:
	if "--menutime" in OS.get_cmdline_user_args() and Game.leave_t0 == 0:
		Game.leave_t0 = Time.get_ticks_msec()
	if Game.leave_t0 > 0:
		print("[leavetest] menu créé : %d ms" % (Time.get_ticks_msec() - Game.leave_t0))
		(func():
			await get_tree().process_frame
			await get_tree().process_frame
			print("[leavetest] 2e image traitée : %d ms" % (Time.get_ticks_msec() - Game.leave_t0))
			await RenderingServer.frame_post_draw
			print("[leavetest] menu affiché : %d ms" % (Time.get_ticks_msec() - Game.leave_t0))
			get_tree().quit()).call_deferred()
	theme = UITheme.get_theme()
	set_anchors_preset(Control.PRESET_FULL_RECT)
	Audio.play_context("menu")
	_build_backdrop()
	_pages["home"] = _build_home()
	_pages["campagne"] = _build_campaign()
	_pages["classes"] = _build_classes()
	_pages["bestiaire"] = _build_bestiary()
	_pages["objets"] = _build_items()
	_pages["etoiles"] = _build_star_tree()
	_pages["succes"] = _build_achievements()
	_pages["ultime"] = _build_ultimate()
	_pages["profils"] = _build_profiles()
	for p in _pages.values():
		p.visible = false
	Save.godmode_changed.connect(_rebuild_pages)
	Save.progress_changed.connect(_rebuild_pages)
	Save.profile_changed.connect(_rebuild_pages)  # a name, another profile reset or deleted (EX-337)
	var credit := UITheme.outlined(I18n.t("Personnages, monstres, effets, sons et musiques : Dofus Rétro © Ankama. Projet personnel non commercial."), 20)
	add_child(credit)
	credit.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_LEFT, Control.PRESET_MODE_MINSIZE, 20)
	credit.offset_left += 90
	credit.offset_right += 90
	credit.grow_vertical = Control.GROW_DIRECTION_BEGIN
	# version (docs/VERSIONING.md): "Bêta 0.MINEUR.CORRECTIF" until 1.0
	var ver := UITheme.outlined("", 24)
	_ver = ver
	_set_version_text()
	add_child(ver)
	ver.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_RIGHT, Control.PRESET_MODE_MINSIZE, 24)
	ver.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	ver.grow_vertical = Control.GROW_DIRECTION_BEGIN
	show_page("home")
	if UpdateCheck.should_run():  # a newer version on GitHub? (EX-320)
		var uc := UpdateCheck.new()
		# development: the answer of the options' button (EX-406), up to date or not reached, with --updatefeed
		uc.manual = "--updatemanual" in OS.get_cmdline_user_args()
		add_child(uc)
	# coming back from a battle with somewhere to go (next map's preparation, the Ultimate mode's page)
	var req := Game.menu_request
	Game.menu_request = ""
	if req == "options":
		OptionsMenu.open(self)  # the language just changed (EX-278)
	elif req == "ultime":
		_open_page("ultime")
	elif req == "ultime_equipe":
		_open_team_select(Ultimate.MAP_ID)
	elif req.begins_with("equipe:"):
		_open_team_select(req.trim_prefix("equipe:"))
	_dev_shot()


## Development: --page=<name|map id for the preparation screen> --menushot=<png> opens a page, saves a capture, quits.
func _dev_shot() -> void:
	var shot := ""
	if "--menubench" in OS.get_cmdline_user_args():
		var mb: Node = load("res://src/dev/menu_bench.gd").new()
		mb.set("menu", self)
		add_child(mb)
	if "--uiaudit" in OS.get_cmdline_user_args():  # development: the whole interface checked (EX-386)
		var au: Node = load("res://src/dev/ui_audit.gd").new()
		au.set("menu", self)
		add_child(au)
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--page="):
			var p := a.trim_prefix("--page=")
			if p == "options":
				OptionsMenu.open(self)
			elif p == "godmode" or p == "godmode_campagne":
				# development: the code typed in the options' field, through its real controls (EX-262)
				var om := OptionsMenu.open(self)
				await get_tree().process_frame
				(om.find_child("CodeEdit", true, false) as LineEdit).text = "godmode"
				(om.find_child("CodeOk", true, false) as Button).pressed.emit()
				print("[menutest] GODMODE %s" % Save.godmode())
				if p == "godmode_campagne":
					await get_tree().create_timer(0.5).timeout
					om.queue_free()
					show_page("campagne")
			elif p == "ultime_lancer":
				# development: a new run started through the real controls of the page and of the team screen
				_open_page("ultime")
				await get_tree().create_timer(0.6).timeout
				var open_new: Node = _pages["ultime"].find_child("NewRunOpen", true, false)
				if open_new:  # a run is going on: the form is in its own window (EX-380)
					(open_new as Button).pressed.emit()
					await get_tree().create_timer(0.4).timeout
				(_pages["ultime"].find_child("SeedEdit", true, false) as LineEdit).text = I18n.t("menu test")
				(_pages["ultime"].find_child("LaunchRun", true, false) as Button).pressed.emit()
				await get_tree().create_timer(0.6).timeout
				print("[menutest] équipe ouverte pour %s, course %s" % [(_pages["equipe"] as TeamSelect).map_id, Ultimate.run.get("seed", "?")])
				(_pages["equipe"] as TeamSelect)._launch.pressed.emit()
				return
			elif p == "profils_test":
				# development: a profile created, renamed, then the reset dialog opened, through the real controls (EX-337)
				show_page("profils")
				await get_tree().create_timer(0.5).timeout
				(_pages["profils"].find_child("NewProfileName", true, false) as LineEdit).text = "Lou"
				(_pages["profils"].find_child("CreateProfile", true, false) as Button).pressed.emit()
				await get_tree().create_timer(0.3).timeout
				print("[menutest] profil %d « %s », page %s, %d ★" % [Save.current_profile(), Save.profile_name(Save.current_profile()), _current, Save.total_stars()])
				show_page("profils")
				await get_tree().create_timer(0.5).timeout
				var card: Node = _pages["profils"].find_child("Profile_%d" % Save.current_profile(), true, false)
				(card.find_child("Rename", true, false) as Button).pressed.emit()
				await get_tree().process_frame
				(find_child("DialogName", true, false) as LineEdit).text = "Lou la Iop"
				(find_child("DialogOk", true, false) as Button).pressed.emit()
				await get_tree().create_timer(0.3).timeout
				card = _pages["profils"].find_child("Profile_1", true, false)
				(card.find_child("Reset", true, false) as Button).pressed.emit()
				print("[menutest] nom %s, profils %s" % [Save.profile_name(Save.current_profile()), Save.profile_ids()])
			elif p == "etoiles" or p == "succes" or p == "ultime":
				_open_page(p)
			elif p == "icons":
				# development: every pictogram in a disc at a known place, to measure its centring (EX-264)
				var bg := ColorRect.new()
				bg.color = Color(0.1, 0.1, 0.1)
				bg.set_anchors_preset(Control.PRESET_FULL_RECT)
				add_child(bg)
				var names: Array = UITheme.ICON.keys()
				var out := []
				var dsz := 160.0
				for a2 in OS.get_cmdline_user_args():
					if a2.begins_with("--iconsize="):
						dsz = float(a2.trim_prefix("--iconsize="))
				for i in names.size():
					var d := UITheme.disc(String(names[i]), dsz, Color(0.85, 0.85, 0.85))
					d.position = Vector2(100 + (i % 10) * 240, 100 + (i / 10) * 240)
					d.size = Vector2(dsz, dsz)
					add_child(d)
					out.append([names[i], d.position.x + dsz / 2.0, d.position.y + dsz / 2.0, dsz])
				print("[icons] ", JSON.stringify(out))
			elif p == "heroes":
				add_child(HeroPicker.new())
			elif p.begins_with("ultime:"):  # development: the Ultimate page with one of its windows open (EX-379)
				_open_page("ultime")
				await get_tree().create_timer(0.4).timeout
				var ob: Node = _pages["ultime"].find_child(p.trim_prefix("ultime:"), true, false)
				if ob:
					(ob as Button).pressed.emit()
				await get_tree().process_frame
				var md: Node = find_child("UltimateModal", true, false)
				print("[menutest] fenêtre %s : %s" % [p, (md.get_path() if md else "absente")])
			elif p == "profils_saisie":  # development: the new profile's field with the focus, its caret shown (EX-384)
				show_page("profils")
				await get_tree().create_timer(0.5).timeout
				var le := _pages["profils"].find_child("NewProfileName", true, false) as LineEdit
				le.grab_focus()
				le.caret_blink = false
			elif p == "profils_icones":  # development: the choice of a profile's icon (EX-383)
				show_page("profils")
				await get_tree().create_timer(0.5).timeout
				var avb := _pages["profils"].find_child("Avatar", true, false) as Button
				avb.pressed.emit()
			elif p == "ultime_jour":  # development: today's daily challenge, its preparation screen (EX-372)
				Ultimate.start_daily()
				_open_team_select(Ultimate.MAP_ID)
			elif _pages.has(p):
				show_page(p)
			else:
				_open_team_select(p)
		elif a.begins_with("--menushot="):
			shot = a.trim_prefix("--menushot=")
	if shot == "":
		return
	await get_tree().create_timer(1.5).timeout
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--hover="):
			# development: the pointer moved over a point of the page, to capture hover states
			var xy := a.trim_prefix("--hover=").split(",")
			var ev := InputEventMouseMotion.new()
			ev.position = Vector2(float(xy[0]), float(xy[1]))
			ev.global_position = ev.position
			get_viewport().push_input(ev)
			await get_tree().create_timer(0.6).timeout
		elif a.begins_with("--beast="):  # development: a monster's sheet open over the bestiary (EX-370)
			_open_beast_sheet(_pages["bestiaire"], a.trim_prefix("--beast="))
			await get_tree().create_timer(0.5).timeout
		elif a.begins_with("--classsheet="):  # development: a class's sheet open over the classes page (EX-426)
			_open_class_sheet(_pages["classes"], a.trim_prefix("--classsheet="))
			await get_tree().create_timer(0.5).timeout
		elif a == "--backfx":  # development: the way back home, captured at the peak of its wave (EX-361)
			show_page("home", true)
			await get_tree().create_timer(0.16).timeout
	await RenderingServer.frame_post_draw
	print("[menushot] fenêtre %s, vue %s, rendu %s" % [get_tree().root.size, get_viewport().get_visible_rect().size, get_viewport().get_texture().get_size()])
	get_viewport().get_texture().get_image().save_png(shot)
	get_tree().quit()


# ------------------------------------------------------------------ backdrop and clouds
func _build_backdrop() -> void:
	var bg := TextureRect.new()
	# the world map of the campaign is still to come: the first battlefield sets the scene meanwhile
	var bg_path := "res://assets/gen/ui/world_map.png"
	if not ResourceLoader.exists(bg_path):
		bg_path = "res://assets/gen/maps/astrub_fields.png"
	if ResourceLoader.exists(bg_path):
		bg.texture = load(bg_path)
	bg.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	bg.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	bg.modulate = Color(0.72, 0.72, 0.68)
	bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var dm := ShaderMaterial.new()
	dm.shader = preload("res://src/render/shaders/drift.gdshader")
	bg.material = dm
	add_child(bg)
	_bg = bg
	_clouds = ColorRect.new()
	_clouds.set_anchors_preset(Control.PRESET_FULL_RECT)
	_clouds.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var m := ShaderMaterial.new()
	m.shader = preload("res://src/render/shaders/clouds.gdshader")
	_clouds.material = m
	_clouds.visible = Settings.fx(1)  # full-screen noise: left out on low quality (EX-281, D103)
	add_child(_clouds)
	if _clouds.visible:
		# the cloud noise is drawn small, every other frame, then spread over the screen (EX-333): it was three
		# quarters of the menu's GPU time at full size, and made the menu lag on modest PCs
		_cloud_field = SubViewport.new()
		_cloud_field.disable_3d = true
		_cloud_field.render_target_update_mode = SubViewport.UPDATE_ONCE
		var fr := ColorRect.new()
		fr.set_anchors_preset(Control.PRESET_FULL_RECT)
		var fm := ShaderMaterial.new()
		fm.shader = preload("res://src/render/shaders/clouds_field.gdshader")
		fm.set_shader_parameter("time_offset", randf() * 400.0)
		fr.material = fm
		_cloud_field.add_child(fr)
		add_child(_cloud_field)
		m.set_shader_parameter("field", _cloud_field.get_texture())
		_size_cloud_field()
		get_viewport().size_changed.connect(_size_cloud_field)
	_veil = ColorRect.new()
	_veil.set_anchors_preset(Control.PRESET_FULL_RECT)
	_veil.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_veil.color = Color(0.07, 0.05, 0.03, 0.0)
	add_child(_veil)


func _input(event: InputEvent) -> void:
	if event is InputEventMouseMotion:
		var mm := event as InputEventMouseMotion
		# window pixels, like the shader's SCREEN_UV space
		var p := get_viewport().get_final_transform() * mm.position
		(_clouds.material as ShaderMaterial).set_shader_parameter("wind_pos", p)
		_wind = minf(0.6, _wind + mm.relative.length() * 0.004)


var _logo: Control
var _bg: Control
var _cloud_field: SubViewport
var _field_frame := 0


## The cloud field: a quarter of the window's pixels, the screen's shape.
func _size_cloud_field() -> void:
	if not is_instance_valid(_cloud_field):
		return
	var win := Vector2(get_viewport().get_final_transform().get_scale()) * get_viewport().get_visible_rect().size
	_cloud_field.size = Vector2i(maxi(64, int(win.x / 4.0)), maxi(36, int(win.y / 4.0)))
	var fr := _cloud_field.get_child(0) as ColorRect
	fr.size = Vector2(_cloud_field.size)
	(fr.material as ShaderMaterial).set_shader_parameter("aspect", float(_cloud_field.size.x) / float(_cloud_field.size.y))
	_cloud_field.render_target_update_mode = SubViewport.UPDATE_ONCE
var _cam_t := 0.0


func _process(delta: float) -> void:
	# slow "camera" drift (EX-148): in UV space through a shader, so it glides below the pixel; moving
	# the nodes made them step by whole pixels (pixel snapping), which read as trembling
	_cam_t += delta
	if _bg and _bg.material:
		var m := _bg.material as ShaderMaterial
		m.set_shader_parameter("zoom", 1.06 + 0.015 * sin(_cam_t * 0.11))
		m.set_shader_parameter("offset", Vector2(sin(_cam_t * 0.07) * 0.012, cos(_cam_t * 0.09) * 0.008))
	if _logo and _logo.material:
		var lm := _logo.material as ShaderMaterial
		lm.set_shader_parameter("zoom", 0.97 + 0.012 * sin(_cam_t * 0.6))
		lm.set_shader_parameter("angle", sin(_cam_t * 0.35) * 0.008)
		lm.set_shader_parameter("offset", Vector2(0.0, sin(_cam_t * 0.5) * 0.006))
	_wind *= pow(0.5, delta / HALF_LIFE)
	_field_frame += 1
	if is_instance_valid(_cloud_field) and _clouds.is_visible_in_tree() and _field_frame % 2 == 0:
		_cloud_field.render_target_update_mode = SubViewport.UPDATE_ONCE  # the clouds drift slowly: 1 frame in 2
	(_clouds.material as ShaderMaterial).set_shader_parameter("wind_strength", _wind)


# ------------------------------------------------------------------ pages
## Escape (or the controller's B) goes back a page (EX-291): the team goes back to its map list, every other page home.
func _unhandled_input(event: InputEvent) -> void:
	if not event.is_action_pressed("ui_cancel") or _current == "home" or _current == "":
		return
	get_viewport().set_input_as_handled()
	if is_instance_valid(_icon_picker):  # the choice of a profile's icon open: Escape closes it first (EX-383)
		_icon_picker.queue_free()
		return
	if is_instance_valid(_beast_sheet):  # a monster's sheet open: Escape closes it first (EX-370)
		_beast_sheet.queue_free()
		return
	if is_instance_valid(_class_sheet):  # a class's sheet, the same (EX-426)
		_class_sheet.queue_free()
		return
	if _current == "equipe" and _pages.get("equipe") is TeamSelect:
		(_pages["equipe"] as TeamSelect).back_requested.emit()
	else:
		show_page("home", true)


## Opens a page. Going back (Retour, Escape) swaps the pages under a short displacement wave, the screen rippling
## like water, instead of the forward fade (EX-361).
func show_page(name: String, back := false) -> void:
	if name == _current:
		return
	var old: Control = _pages.get(_current)
	var page: Control = _pages[name]
	_current = name
	if _veil:
		_veil.create_tween().tween_property(_veil, "color:a", 0.0 if name == "home" else 0.62, 0.25)
	if back and old:
		_displace(func():
			old.visible = false
			old.modulate.a = 1.0
			page.visible = true
			page.modulate.a = 1.0
			page.position.y = 0.0
			if name == "home":
				_home_enter())
		return
	if old:
		var tw := old.create_tween()
		tw.tween_property(old, "modulate:a", 0.0, 0.15)
		tw.tween_callback(func(): old.visible = false)
	page.visible = true
	page.modulate.a = 0.0
	page.position.y = 24.0
	var tw2 := page.create_tween().set_parallel(true)
	tw2.tween_property(page, "modulate:a", 1.0, 0.25).set_delay(0.08)
	tw2.tween_property(page, "position:y", 0.0, 0.3).set_delay(0.08).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	# what the page lists comes in one item after the other (EX-250)
	for list in page.find_children("StaggerList", "", true, false):
		Juice.stagger(list)
	if name == "home":
		_home_enter()


const DISPLACE := """
shader_type canvas_item;
uniform sampler2D screen : hint_screen_texture, filter_linear_mipmap;
uniform float amount = 0.0;
void fragment() {
	vec2 uv = SCREEN_UV;
	float t = TIME * 3.0;
	vec2 d = vec2(sin(uv.y * 23.0 + t * 2.1) + 0.6 * sin((uv.x + uv.y) * 37.0 - t * 3.3),
			cos(uv.x * 19.0 - t * 1.7) + 0.6 * cos((uv.x - uv.y) * 31.0 + t * 2.6));
	COLOR = texture(screen, uv + d * amount * vec2(1.0, 1.6), amount * 60.0);
}
"""
static var _displace_shader: Shader


## The displacement wave of a way back (EX-361): a full-screen veil that bends the picture under it, rising for
## 0.18 s, swapping the pages at its peak, then settling (0.32 s). It exists only while it plays.
func _displace(swap: Callable) -> void:
	if _displace_shader == null:
		_displace_shader = Shader.new()
		_displace_shader.code = DISPLACE
	var fx := ColorRect.new()
	fx.set_anchors_preset(Control.PRESET_FULL_RECT)
	fx.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var m := ShaderMaterial.new()
	m.shader = _displace_shader
	fx.material = m
	# the screen texture is copied once a frame, at its first reader (the backdrop's blur): copied again here, so
	# that the wave bends the pages too
	var copy := BackBufferCopy.new()
	copy.copy_mode = BackBufferCopy.COPY_MODE_VIEWPORT
	add_child(copy)
	add_child(fx)
	var set_amount := func(v: float): m.set_shader_parameter("amount", v)
	var tw := fx.create_tween()
	tw.tween_method(set_amount, 0.0, 0.012, 0.18).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN)
	tw.tween_callback(swap)
	tw.tween_method(set_amount, 0.012, 0.0, 0.32).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
	tw.tween_callback(fx.queue_free)
	tw.tween_callback(copy.queue_free)


func _page_root() -> Control:
	var c := Control.new()
	c.set_anchors_preset(Control.PRESET_FULL_RECT)
	c.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(c)
	return c


## A window with a title bar in its section's colour, a scrolling body and a back button, centred on the screen.
func _window(parent: Control, title: String, width: float, section := "", icon := "") -> VBoxContainer:
	var tint: Color = UITheme.accent(section) if section != "" else Color(0, 0, 0, 0)
	var panel := PanelContainer.new()
	if section != "":
		var psb := UITheme.panel_box()
		psb.border_color = Color(tint, 0.75)
		panel.add_theme_stylebox_override("panel", psb)
	parent.add_child(panel)
	panel.anchor_left = 0.5
	panel.anchor_right = 0.5
	panel.anchor_top = 0.0
	panel.anchor_bottom = 1.0
	panel.offset_left = -width / 2
	panel.offset_right = width / 2
	panel.offset_top = 80
	panel.offset_bottom = -110
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 14)
	panel.add_child(col)
	var bar := PanelContainer.new()
	bar.add_theme_stylebox_override("panel", UITheme.title_bar_box(tint))
	col.add_child(bar)
	var head := HBoxContainer.new()
	bar.add_child(head)
	var back := Button.new()
	back.text = I18n.t("◀  Retour")
	back.custom_minimum_size = Vector2(240, 66)
	back.size_flags_vertical = Control.SIZE_SHRINK_CENTER  # inside the band, not over its rims (EX-356)
	head.custom_minimum_size.y = 84
	back.add_theme_font_size_override("font_size", 30)
	back.pressed.connect(func(): show_page("home", true))
	UITheme.header_button(back)
	head.add_child(back)
	var mid := HBoxContainer.new()
	mid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	mid.alignment = BoxContainer.ALIGNMENT_CENTER
	mid.add_theme_constant_override("separation", 18)
	head.add_child(mid)
	if icon != "":
		# smaller than the band, with as much band above as below it, level with the title (EX-358)
		mid.add_child(UITheme.disc(icon, 54, tint))
	var t := UITheme.heading(title, 46, Color.WHITE)
	t.add_theme_constant_override("outline_size", 8)
	t.add_theme_color_override("font_outline_color", Color(0.08, 0.05, 0.03, 0.7))
	t.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.45))
	t.add_theme_constant_override("shadow_offset_y", 3)
	t.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	t.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	mid.add_child(t)
	UITheme.decorate_title_bar(bar, tint, mid)
	var spacer := Control.new()
	spacer.custom_minimum_size = Vector2(240, 0)
	head.add_child(spacer)
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	col.add_child(scroll)
	var body := VBoxContainer.new()
	body.name = "StaggerList"
	body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	body.add_theme_constant_override("separation", 12)
	scroll.add_child(body)
	return body


func _build_home() -> Control:
	var page := _page_root()
	var right := VBoxContainer.new()
	right.alignment = BoxContainer.ALIGNMENT_CENTER
	right.add_theme_constant_override("separation", 10)
	right.mouse_filter = Control.MOUSE_FILTER_IGNORE
	page.add_child(right)
	right.anchor_left = 0.36
	right.anchor_right = 1.0
	right.anchor_bottom = 1.0
	var logo := TextureRect.new()
	logo.texture = load("res://assets/brand/logo.png")
	logo.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	logo.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	logo.custom_minimum_size = Vector2(1100, 728)
	logo.mouse_filter = Control.MOUSE_FILTER_IGNORE
	right.add_child(logo)
	var sub := UITheme.outlined(I18n.t("Les douze classes défendent le Monde des Douze"), 38)
	sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	right.add_child(sub)
	# the game's Discord (EX-284): news, patch notes, bugs, ideas
	var gap := Control.new()
	gap.custom_minimum_size = Vector2(0, 18)
	gap.mouse_filter = Control.MOUSE_FILTER_IGNORE
	right.add_child(gap)
	var community := CenterContainer.new()
	community.mouse_filter = Control.MOUSE_FILTER_IGNORE
	right.add_child(community)
	var discord := _home_button(I18n.t("Rejoindre le Discord"), I18n.t("Nouvelles, notes de version, bugs à signaler, idées"), "chat", DISCORD_COLOR, false, false)
	discord.custom_minimum_size.x = 720
	discord.tooltip_text = DISCORD_URL
	discord.pressed.connect(func(): OS.shell_open(DISCORD_URL))
	community.add_child(discord)
	logo.pivot_offset = logo.custom_minimum_size / 2
	logo.scale = Vector2.ONE * 0.85
	logo.modulate.a = 0.0
	var tw := logo.create_tween().set_parallel(true)
	tw.tween_property(logo, "scale", Vector2.ONE, 0.6).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tw.tween_property(logo, "modulate:a", 1.0, 0.35)
	# alive: sparkles and spinning kamas around it, a slow breathing sway (EX-142)
	var fx := LogoFx.new()
	fx.set_anchors_preset(Control.PRESET_FULL_RECT)
	logo.add_child(fx)
	var lm := ShaderMaterial.new()
	lm.shader = preload("res://src/render/shaders/drift.gdshader")
	logo.material = lm
	fx.use_parent_material = false
	_logo = logo

	var menu := VBoxContainer.new()
	menu.add_theme_constant_override("separation", 22)
	menu.alignment = BoxContainer.ALIGNMENT_CENTER
	page.add_child(menu)
	menu.anchor_left = 0.0
	menu.anchor_right = 0.0
	menu.anchor_top = 0.0
	menu.anchor_bottom = 1.0
	menu.offset_left = 170
	menu.offset_right = 170 + 560
	menu.offset_left = 150
	menu.offset_right = 150 + 640
	var paused := Save.paused_battle()
	var done := 0
	var maps: Array = DB.campaign.get("maps", [])
	for m in maps:
		if int(Save.map_record(String(m["id"]))["stars"]) > 0:
			done += 1
	var entries := [
		["campagne", "sword", I18n.t("Campagne"), I18n.t("%d / %d cartes  ·  %d ★") % [done, maps.size(), Save.total_stars()], func(): show_page("campagne")],
		["ultime", "infinity", I18n.t("Mode Ultime"), (I18n.t("Meilleure étape : %d") % int(Ultimate.stats()["best_stage"])) if Ultimate.unlocked() else "Terminez la campagne pour l'ouvrir", func(): _open_page("ultime")],
		["classes", "shield", I18n.t("Classes"), I18n.t("Les douze défenseurs"), func(): show_page("classes")],
		["ameliorations", "star", I18n.t("Améliorations"), I18n.t("%d ★ à dépenser") % Save.available_stars(), func(): _open_page("etoiles")],
		["succes", "trophy", I18n.t("Succès"), I18n.t("%d / %d débloqués") % [Save.data["achievements"].size(), DB.progression.get("achievements", []).size()], func(): _open_page("succes")],
		["bestiaire", "paw", I18n.t("Bestiaire"), I18n.t("%d / %d monstres rencontrés") % [Save.seen_monsters().size(), DB.monsters.size()], func(): show_page("bestiaire")],
		["objets", "ring", I18n.t("Objets"), I18n.t("%d / %d objets trouvés") % [Save.seen_items().size(), DB.items.size()], func(): show_page("objets")],
		["options", "gear", I18n.t("Options"), I18n.t("Son, affichage, effets"), func(): OptionsMenu.open(self)],
		["quitter", "exit", I18n.t("Quitter"), "", func(): get_tree().quit()],
	]
	if not paused.is_empty() and String(paused.get("map", "")) != Ultimate.MAP_ID:
		# a battle left on pause comes first: one click resumes it with its team (EX-255)
		var pm := DB.load_map(String(paused["map"]))
		entries.push_front(["reprendre", "play", I18n.t("Reprendre la partie"), I18n.t("%s  ·  vague %d / %d") % [String(pm.get("name", paused["map"])), int(paused.get("wave", 0)) + 1, (pm.get("waves", []) as Array).size()],
			func(): _open_team_select(String(paused["map"]))])
	if OS.has_feature("web"):
		entries.pop_back()  # a page cannot quit the browser
	_home_buttons.clear()
	for i in entries.size():
		var e: Array = entries[i]
		var locked: bool = e[0] == "ultime" and not Ultimate.unlocked()
		var col: Color = UITheme.accent("campagne" if e[0] == "reprendre" else String(e[0]))
		var b := _home_button(String(e[2]), String(e[3]), String(e[1]) if not locked else "lock", col if not locked else Color("6f6a78"), i == 0, e[0] == "quitter")
		b.pressed.connect(e[4])
		menu.add_child(b)
		_home_buttons.append(b)
	menu.resized.connect(_fit_home.bind(menu))
	# who is playing, top right (EX-337)
	var pill := _profile_pill()
	page.add_child(pill)
	pill.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT, Control.PRESET_MODE_MINSIZE, 28)
	pill.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	return page


var _home_buttons: Array = []


## Every home entry fits above the credit line (a phone with a paused battle shows eleven): buttons and gaps shrink
## when they would not; measured on the menu's real height, known once the window has its size.
func _fit_home(menu: Control) -> void:
	var room := menu.size.y - 150.0
	var sep := 14.0 if menu.size.y >= 1000.0 else 6.0
	var h := 100.0
	var n := _home_buttons.size()
	while h > 64.0 and (n - 1) * (h + sep) + h * 0.74 > room:
		h -= 2.0
		sep = maxf(4.0, sep - 1.0)
	menu.add_theme_constant_override("separation", int(sep))
	for b in _home_buttons:
		if is_instance_valid(b):
			(b as Button).custom_minimum_size.y = roundf(h * (0.74 if (b as Button).get_meta("small", false) else 1.0))


## The home buttons slide in from the left one after the other.
func _home_enter() -> void:
	for i in _home_buttons.size():
		var b: Button = _home_buttons[i]
		if not is_instance_valid(b):
			continue
		var inner: Control = b.get_node("inner")
		inner.modulate.a = 0.0
		inner.position.x = 26.0 - 70.0  # its rest place is offset_left 26 (it once ended at 0: discs over the edge)
		b.self_modulate.a = 0.0
		var tw := b.create_tween().set_parallel(true)
		tw.tween_property(b, "self_modulate:a", 1.0, 0.22).set_delay(0.1 + i * 0.05)
		tw.tween_property(inner, "modulate:a", 1.0, 0.22).set_delay(0.1 + i * 0.05)
		tw.tween_property(inner, "position:x", 26.0, 0.34).set_delay(0.1 + i * 0.05).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)


## A home entry: a disc in the section's colour with its pictogram, the name, what waits behind it.
## The main one is filled with its colour; the others are dark with a coloured edge that lights up under the pointer.
func _home_button(title: String, sub: String, icon: String, col: Color, main: bool, small: bool) -> Button:
	var b := Button.new()
	b.focus_mode = Control.FOCUS_NONE
	b.custom_minimum_size = Vector2(640, 74 if small else 100)
	b.set_meta("small", small)
	for st in ["normal", "hover", "pressed", "focus"]:
		var s := StyleBoxFlat.new()
		s.bg_color = Color("241c15").lerp(col, 0.10)
		s.border_color = Color(col, 0.55)
		if main:
			s.bg_color = col.darkened(0.12)
			s.border_color = col.lightened(0.35)
		if st == "hover":
			s.bg_color = s.bg_color.lightened(0.08).lerp(col, 0.12)
			s.border_color = col.lightened(0.3)
			s.shadow_color = Color(col, 0.35)
			s.shadow_size = 14
		elif st == "pressed":
			s.bg_color = s.bg_color.darkened(0.15)
		else:
			s.shadow_color = Color(0, 0, 0, 0.4)
			s.shadow_size = 8
			s.shadow_offset = Vector2(0, 4)
		s.set_border_width_all(2)
		s.border_width_left = 10
		s.set_corner_radius_all(22)
		s.anti_aliasing = true
		b.add_theme_stylebox_override(st, s if st != "focus" else StyleBoxEmpty.new())
	var inner := HBoxContainer.new()
	inner.name = "inner"
	inner.mouse_filter = Control.MOUSE_FILTER_IGNORE
	inner.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	inner.offset_left = 26
	inner.offset_right = -20
	inner.add_theme_constant_override("separation", 20)
	b.add_child(inner)
	var medal := UITheme.disc(icon, 46 if small else 64, Color.WHITE if main else col)
	inner.add_child(medal)
	var v := VBoxContainer.new()
	v.alignment = BoxContainer.ALIGNMENT_CENTER
	v.add_theme_constant_override("separation", -6)
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	v.mouse_filter = Control.MOUSE_FILTER_IGNORE
	inner.add_child(v)
	var t := UITheme.heading(title, 28 if small else 36, Color.WHITE if main else UITheme.TEXT)
	if main:
		t.add_theme_constant_override("outline_size", 6)
		t.add_theme_color_override("font_outline_color", Color(0.3, 0.12, 0.0, 0.6))
	v.add_child(t)
	if sub != "":
		v.add_child(UITheme.label(sub, 20, Color(1, 1, 1, 0.88) if main else col.lightened(0.35)))
	var arrow := UITheme.icon("play", 22, Color(1, 1, 1, 0.75) if main else Color(col, 0.7))
	arrow.name = "arrow"
	inner.add_child(arrow)
	b.mouse_entered.connect(func():
		arrow.create_tween().tween_property(arrow, "modulate", Color(1.6, 1.6, 1.6), 0.12)
		# the medallion leans and bounces under the pointer (EX-332)
		medal.pivot_offset = medal.size / 2.0
		var tw := medal.create_tween().set_parallel(true).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
		tw.tween_property(medal, "scale", Vector2(1.14, 1.14), 0.22)
		tw.tween_property(medal, "rotation", -0.14, 0.22))
	b.mouse_exited.connect(func():
		arrow.create_tween().tween_property(arrow, "modulate", Color.WHITE, 0.2)
		var tw := medal.create_tween().set_parallel(true).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
		tw.tween_property(medal, "scale", Vector2.ONE, 0.2)
		tw.tween_property(medal, "rotation", 0.0, 0.2))
	return b


func _build_campaign() -> Control:
	var page := _page_root()
	var body := _window(page, I18n.t("Campagne — %d ★") % Save.total_stars(), 1760, "campagne", "sword")
	var maps: Array = DB.campaign.get("maps", [])
	for i in maps.size():
		body.add_child(_map_card(maps[i], i))
	return page


## Every page rebuilt when the GODMODE code changes what is unlocked (EX-262); the page on screen stays.
var _ver: Label


## "<title> · Bêta 0.x.y" at the bottom right: the title is the profile's (EX-337).
func _set_version_text() -> void:
	var title := Save.current_title()
	_ver.text = ("%s  ·  " % title if title != "" else "") + I18n.t("Bêta %s") % String(ProjectSettings.get_setting("application/config/version", "0.0.0"))


func _rebuild_pages() -> void:
	if _ver:
		_set_version_text()
	var builders := {"home": _build_home, "campagne": _build_campaign, "classes": _build_classes, "bestiaire": _build_bestiary, "objets": _build_items,
		"etoiles": _build_star_tree, "succes": _build_achievements, "ultime": _build_ultimate, "profils": _build_profiles}
	for name in builders:
		var old: Control = _pages.get(name)
		if old:
			old.queue_free()
		_pages[name] = (builders[name] as Callable).call()
		_pages[name].visible = name == _current
	if _pages.has(_current):
		move_child(_pages[_current], -1)
		for o in get_children():
			if o is OptionsMenu:
				move_child(o, -1)


## The campaign list and the home page are rebuilt when what they show changed (a paused battle given up).
func _refresh_campaign() -> void:
	for name in ["campagne", "home"]:
		var old: Control = _pages.get(name)
		if old:
			old.queue_free()
	_pages["campagne"] = _build_campaign()
	_pages["campagne"].visible = false
	_pages["home"] = _build_home()
	_pages["home"].visible = false


## One map of the campaign: a large clickable card with the painted map, its name, region and stars.
func _map_card(m: Dictionary, index := 0) -> Button:
	var rec := Save.map_record(m["id"])
	var stars := int(rec["stars"])
	var available: bool = bool(m.get("playable", false)) and Save.is_unlocked(m["id"])
	var paused: bool = String(Save.paused_battle().get("map", "")) == String(m["id"])
	var b := Button.new()
	b.custom_minimum_size = Vector2(0, 190)
	b.disabled = not available
	for st in ["normal", "hover", "pressed", "disabled", "focus"]:
		var sb := UITheme.card_box(UITheme.ORANGE if (st == "hover" or paused) else (Color(UITheme.GOLD, 0.45) if stars > 0 else Color(0, 0, 0, 0)), st == "hover")
		sb.set_corner_radius_all(20)
		sb.set_content_margin_all(14)
		if st == "disabled":
			sb.bg_color = Color(0.1, 0.08, 0.07, 0.85)
		b.add_theme_stylebox_override(st, sb)
	var h := HBoxContainer.new()
	h.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT, Control.PRESET_MODE_MINSIZE, 14)
	h.add_theme_constant_override("separation", 26)
	h.mouse_filter = Control.MOUSE_FILTER_IGNORE
	b.add_child(h)
	# its number in the campaign, in a disc: orange when open, gold once won, grey with a padlock when locked
	h.add_child(UITheme.disc(str(index + 1) if available else "lock", 68, (UITheme.GOLD if stars > 0 else UITheme.ORANGE) if available else Color("5a5148")))
	var data := DB.load_map(String(m["id"])) if available else {}
	var bg := String(data.get("background", ""))
	var th := TextureRect.new()
	th.custom_minimum_size = Vector2(290, 162)
	th.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	th.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	th.mouse_filter = Control.MOUSE_FILTER_IGNORE
	# a 640x360 thumbnail (tools/build/map_thumbs.py), not the whole ground: eighteen grounds of up to 7104x3936
	# took 4.4 s to load, at start-up and on every way back from a battle (EX-355)
	var thumb := "res://assets/gen/map_thumbs/" + bg.get_file()
	if bg != "" and ResourceLoader.exists(thumb):
		th.texture = load(thumb)
	elif ResourceLoader.exists(bg):
		th.texture = load(bg)
	else:
		th.modulate = Color(0.3, 0.3, 0.3)
	h.add_child(th)
	var v := VBoxContainer.new()
	v.alignment = BoxContainer.ALIGNMENT_CENTER
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	v.mouse_filter = Control.MOUSE_FILTER_IGNORE
	h.add_child(v)
	v.add_theme_constant_override("separation", 6)
	v.add_child(UITheme.heading(String(m["name"]), 40, UITheme.GOLD if available else UITheme.MUTED))
	if not available:
		v.add_child(UITheme.label(I18n.t("En construction") if not m.get("playable", false) else "Terminez la carte précédente pour l'ouvrir", 24, UITheme.MUTED))
	else:
		# what the map holds and what was done on it, at a glance: coloured tags instead of one grey line
		var tags := HBoxContainer.new()
		tags.add_theme_constant_override("separation", 10)
		tags.mouse_filter = Control.MOUSE_FILTER_IGNORE
		v.add_child(tags)
		tags.add_child(UITheme.chip(String(m.get("region", "")), UITheme.accent("classes"), 20))
		tags.add_child(UITheme.chip(I18n.t("%d vagues") % (data.get("waves", []) as Array).size(), UITheme.accent("bestiaire"), 20))
		tags.add_child(UITheme.chip(I18n.t("%d kamas") % int(data.get("start_kamas", 0)), UITheme.GOLD, 20))
		# difficulty of the campaign plan, one to five skulls (the campaign goes crescendo, EX-257)
		var n := (DB.campaign.get("maps", []) as Array).size()
		var skulls := 1 + int(round(4.0 * float(index) / maxf(float(n - 1), 1.0)))
		tags.add_child(UITheme.chip(String(UITheme.ICON["skull"]).repeat(skulls), UITheme.RED.lerp(UITheme.GOLD, 1.0 - float(skulls - 1) / 4.0), 20))
		var line := HBoxContainer.new()
		line.add_theme_constant_override("separation", 10)
		line.mouse_filter = Control.MOUSE_FILTER_IGNORE
		v.add_child(line)
		if paused:
			line.add_child(UITheme.chip(I18n.t("▶  Partie en pause — vague %d") % (int(Save.paused_battle().get("wave", 0)) + 1), UITheme.ORANGE, 20))
		if int(rec["wins"]) > 0:
			line.add_child(UITheme.label(I18n.t("Meilleure partie : %d vies") % int(rec["best_lives"]), 22, UITheme.TEXT))
		elif not paused:
			line.add_child(UITheme.label(I18n.t("Pas encore gagnée"), 22, UITheme.MUTED))
		var done: Dictionary = rec.get("challenges", {})
		for ck in DB.progression.get("challenges", {}):
			if done.get(ck, false):
				line.add_child(UITheme.chip("★ %s" % String(DB.progression["challenges"][ck]["name"]), UITheme.accent("ultime"), 18))
	var st_l := UITheme.outlined("★".repeat(stars) + "☆".repeat(3 - stars), 48, UITheme.BRIGHT_GOLD if stars > 0 else Color(1, 1, 1, 0.3))
	st_l.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	st_l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	h.add_child(st_l)
	var id: String = m["id"]
	b.pressed.connect(func(): _open_team_select(id))
	return b


## Pages whose content changes (stars spent, achievements): rebuilt each time they open.
func _open_page(name: String, back := false) -> void:
	var old: Control = _pages.get(name)
	if old:
		old.queue_free()
	_pages[name] = _build_star_tree() if name == "etoiles" else (_build_ultimate() if name == "ultime" else _build_achievements())
	_pages[name].visible = false
	if _current == name:
		_current = ""
	show_page(name, back)


## Star tree (EX-169, EX-176): permanent upgrades bought with the stars won on the maps. Drawn stars:
## a big one with the stars left, a row of ranks per upgrade, a star button. Buying does not rebuild the
## page (EX-195): the star leaves the button, flies to the rank it fills and lights it, counters update in place.
var _stars_left: StarIcon
var _stars_word: Label
var _star_cards: Dictionary = {}  ## upgrade id -> {card, pips, desc, button, star}


func _build_star_tree() -> Control:
	var page := _page_root()
	var body := _window(page, I18n.t("Améliorations"), 1500, "ameliorations", "star")
	var top := HBoxContainer.new()
	top.alignment = BoxContainer.ALIGNMENT_CENTER
	top.add_theme_constant_override("separation", 14)
	body.add_child(top)
	_stars_left = StarIcon.make(84, true, "")
	top.add_child(_stars_left)
	_stars_word = UITheme.heading("", 34, UITheme.GOLD)
	top.add_child(_stars_word)
	_star_cards.clear()
	for u in DB.progression.get("upgrades", []):
		var id: String = u["id"]
		var n: int = (u["cost"] as Array).size()
		var card := PanelContainer.new()
		body.add_child(card)
		var h := HBoxContainer.new()
		h.add_theme_constant_override("separation", 20)
		card.add_child(h)
		var ip := UITheme.SKIN + "%s.png" % u.get("icon", "Star")
		h.add_child(UITheme.icon_rect(load(ip) if ResourceLoader.exists(ip) else null, 72))
		var v := VBoxContainer.new()
		v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		h.add_child(v)
		var name_row := HBoxContainer.new()
		name_row.add_theme_constant_override("separation", 6)
		v.add_child(name_row)
		name_row.add_child(UITheme.heading(String(u["name"]), 30, UITheme.GOLD))
		var pips := HBoxContainer.new()
		pips.add_theme_constant_override("separation", 2)
		pips.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		name_row.add_child(pips)
		for k in n:
			pips.add_child(StarIcon.make(30, false))
		var desc := UITheme.label("", 22, UITheme.TEXT)
		v.add_child(desc)
		var b := Button.new()
		b.flat = true
		b.custom_minimum_size = Vector2(110, 96)
		for st in ["normal", "hover", "pressed", "disabled", "focus"]:
			b.add_theme_stylebox_override(st, StyleBoxEmpty.new())
		var star := StarIcon.make(92, true, "")
		star.position = Vector2(9, 2)
		b.add_child(star)
		b.mouse_entered.connect(func(): if not b.disabled: Juice.bounce(star, 0.12))
		b.pressed.connect(func(): _buy_upgrade(id, page))
		h.add_child(b)
		_star_cards[id] = {"card": card, "pips": pips, "desc": desc, "button": b, "star": star}
	var reset := Button.new()
	reset.text = I18n.t("Rendre toutes les étoiles")
	reset.custom_minimum_size = Vector2(0, 64)
	reset.pressed.connect(func():
		Save.reset_upgrades()
		_refresh_star_tree())
	body.add_child(reset)
	_refresh_star_tree()
	return page


## Counters, ranks, texts and buttons of the star tree, updated in place.
func _refresh_star_tree() -> void:
	var left := Save.available_stars()
	_stars_left.label = str(left)
	_stars_word.text = I18n.t("étoile à dépenser" if left <= 1 else "étoiles à dépenser")
	for u in DB.progression.get("upgrades", []):
		var refs: Dictionary = _star_cards.get(String(u["id"]), {})
		if refs.is_empty():
			continue
		var r := Save.upgrade_rank(String(u["id"]))
		refs["card"].add_theme_stylebox_override("panel", UITheme.card_box(UITheme.BRIGHT_GOLD if r > 0 else Color(0, 0, 0, 0)))
		for k in refs["pips"].get_child_count():
			refs["pips"].get_child(k).filled = k < r
		refs["desc"].text = String(u["desc"]) % (int(u["per_rank"]) * maxi(r, 1)) + ("" if r > 0 else "  (au premier rang)")
		var cost := Save.next_upgrade_cost(String(u["id"]))
		var b: Button = refs["button"]
		var star: StarIcon = refs["star"]
		b.visible = cost > 0
		b.disabled = cost <= 0 or left < cost
		b.tooltip_text = I18n.t("Améliorer pour %d étoile" if cost <= 1 else "Améliorer pour %d étoiles") % cost
		star.label = str(cost)
		star.modulate = Color(0.55, 0.55, 0.55) if b.disabled else Color.WHITE


## The bought star leaves its button, arcs to the rank it fills and lights it up.
func _buy_upgrade(id: String, page: Control) -> void:
	var rank := Save.upgrade_rank(id)
	if not Save.buy_upgrade(id):
		Audio.event("ui_error")
		return
	var refs: Dictionary = _star_cards[id]
	var from: StarIcon = refs["star"]
	var pips: Control = refs["pips"]
	var pip: StarIcon = pips.get_child(mini(rank, pips.get_child_count() - 1))
	from.burst()
	Audio.event("end_star")
	var fly := StarIcon.make(92, true, "")
	fly.twinkle = false
	fly.top_level = true
	fly.z_index = 20
	page.add_child(fly)
	var a := from.global_position
	var b := pip.global_position + pip.size / 2.0 - fly.size / 2.0
	var ctrl := (a + b) / 2.0 + Vector2(0, -220)
	fly.global_position = a
	fly.pivot_offset = fly.size / 2.0
	var tw := fly.create_tween()
	tw.tween_method(func(k: float):
		var e := ease(k, -1.8)
		fly.global_position = a.lerp(ctrl, e).lerp(ctrl.lerp(b, e), e)
		fly.scale = Vector2.ONE * lerpf(1.0, 30.0 / 92.0, e)
		fly.rotation = e * TAU, 0.0, 1.0, 0.6)
	tw.tween_callback(func():
		fly.queue_free()
		_refresh_star_tree()
		pip.burst()
		Audio.event("reward_kamas"))
	# the counter drops at once, the rank lights up when the star lands
	_stars_left.label = str(Save.available_stars())
	Juice.bounce(_stars_left, 0.15)


## Achievements (EX-169) and the title they give.
func _build_achievements() -> Control:
	var page := _page_root()
	var got: Array = Save.data["achievements"]
	var total: int = DB.progression.get("achievements", []).size()
	var body := _window(page, I18n.t("Succès — %d / %d") % [got.size(), total], 1500, "succes", "trophy")
	var prog := ProgressBar.new()
	prog.max_value = maxi(total, 1)
	prog.value = got.size()
	prog.show_percentage = false
	prog.custom_minimum_size.y = 16
	var pf := StyleBoxFlat.new()
	pf.bg_color = UITheme.accent("succes")
	pf.set_corner_radius_all(8)
	prog.add_theme_stylebox_override("fill", pf)
	var pb := StyleBoxFlat.new()
	pb.bg_color = Color("120e0a")
	pb.set_corner_radius_all(8)
	prog.add_theme_stylebox_override("background", pb)
	body.add_child(prog)
	if Save.current_title() != "":
		body.add_child(UITheme.label(I18n.t("Titre actuel : %s") % Save.current_title(), 26, UITheme.BRIGHT_GOLD))
	var grid := GridContainer.new()
	grid.name = "StaggerList"
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", 14)
	grid.add_theme_constant_override("v_separation", 14)
	body.add_child(grid)
	for a in DB.progression.get("achievements", []):
		var ok: bool = got.has(a["id"])
		var card := PanelContainer.new()
		card.add_theme_stylebox_override("panel", UITheme.card_box(UITheme.accent("succes") if ok else Color(0, 0, 0, 0)))
		card.custom_minimum_size.x = 700
		grid.add_child(card)
		var h := HBoxContainer.new()
		h.add_theme_constant_override("separation", 16)
		card.add_child(h)
		h.add_child(UITheme.disc("trophy" if ok else "lock", 60, UITheme.accent("succes") if ok else Color("4a4238")))
		var v := VBoxContainer.new()
		h.add_child(v)
		v.add_child(UITheme.heading(String(a["name"]), 26, UITheme.GOLD if ok else UITheme.MUTED))
		v.add_child(UITheme.label(String(a["desc"]), 19, UITheme.TEXT if ok else UITheme.MUTED))
		v.add_child(UITheme.label(I18n.t("Titre : %s") % a["title"], 16, UITheme.ORANGE if ok else Color(1, 1, 1, 0.3)))
	return page


## The Ultimate mode's page (EX-239): rebuilt every time it opens, its records change after each stage.
func _build_ultimate() -> Control:
	var page := _page_root()
	var body := _window(page, I18n.t("Mode Ultime"), 1500, "ultime", "infinity")
	UltimateMenu.fill(body, func(): _open_team_select(Ultimate.MAP_ID), func(): _open_page("ultime"))
	return page


## Battle preparation (team of Game.TEAM_SIZE classes) before every map.
func _open_team_select(id: String) -> void:
	var old: Control = _pages.get("equipe")
	if old:
		old.queue_free()
	var ts := TeamSelect.new(id)
	add_child(ts)
	ts.visible = false
	ts.back_requested.connect(func(): _open_page("ultime", true) if id == Ultimate.MAP_ID else show_page("campagne", true))
	ts.abandoned.connect(func():
		# the paused battle is gone: the campaign list and the home page no longer offer it
		_refresh_campaign()
		_open_team_select(id))
	_pages["equipe"] = ts
	_current = "" if _current == "equipe" else _current
	show_page("equipe")


func _build_classes() -> Control:
	var page := _page_root()
	var body := _window(page, I18n.t("Les douze classes"), 1900, "classes", "shield")
	var grid := GridContainer.new()
	grid.name = "StaggerList"
	grid.columns = 3
	grid.add_theme_constant_override("h_separation", 16)
	grid.add_theme_constant_override("v_separation", 16)
	body.add_child(grid)
	for key in DB.class_order:
		var c: Dictionary = DB.classes[key]
		var el := _class_element(key)
		var ecol: Color = UITheme.ELEMENT_COLORS.get(el, UITheme.GOLD)
		var card := PanelContainer.new()
		var csb := UITheme.card_box(Color(ecol, 0.8))
		csb.border_width_left = 8
		card.add_theme_stylebox_override("panel", csb)
		card.custom_minimum_size = Vector2(590, 0)
		grid.add_child(card)
		var h := HBoxContainer.new()
		h.add_theme_constant_override("separation", 16)
		card.add_child(h)
		h.add_child(UITheme.icon_rect(DB.class_head(key), 120))
		var v := VBoxContainer.new()
		v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		h.add_child(v)
		v.add_child(UITheme.heading(String(c["name"]), 30, UITheme.GOLD))
		var chips := HBoxContainer.new()
		chips.add_theme_constant_override("separation", 8)
		v.add_child(chips)
		chips.add_child(UITheme.chip(String(c.get("role", "")), ecol, 18))
		chips.add_child(UITheme.chip(UITheme.element_name(el), ecol, 18))
		var tag := UITheme.label(String(c.get("tagline", "")), 20)
		tag.autowrap_mode = TextServer.AUTOWRAP_WORD
		v.add_child(tag)
		var ways := HBoxContainer.new()
		ways.add_theme_constant_override("separation", 8)
		v.add_child(ways)
		for br in ["A", "B"]:
			var bd: Dictionary = c["branches"][br]
			ways.add_child(UITheme.chip(String(bd["name"]), UITheme.ELEMENT_COLORS.get(String(bd.get("element", "neutre")), UITheme.GOLD), 17))
		# its sheet, like the bestiary's (EX-426)
		card.mouse_filter = Control.MOUSE_FILTER_STOP
		card.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		card.tooltip_text = I18n.t("Voir sa fiche")
		var ck := String(key)
		card.gui_input.connect(func(ev: InputEvent):
			if ev is InputEventMouseButton and ev.pressed and ev.button_index == MOUSE_BUTTON_LEFT:
				Audio.event("ui_click")
				_open_class_sheet(page, ck))
	return page


## The element of a class: that of its first attack (classes.json has no element of its own).
func _class_element(key: String) -> String:
	var l0: Dictionary = DB.classes[key]["levels"][0]
	return String(DB.spells.get(String(l0["attack"]), {}).get("el", "neutre"))


var _class_sheet: Control


## A class's sheet over the classes page (EX-426), as much as the game knows of it: role, strengths and weaknesses,
## every level of both paths with its cost, damage, damage per second, attack speed and range, every spell explained
## with the level it comes at, summons, the paths, level-5 masteries and outfits. A click outside, the cross or
## Escape closes it; it scrolls when it is taller than the screen.
func _open_class_sheet(page: Control, key: String) -> void:
	if is_instance_valid(_class_sheet):
		_class_sheet.queue_free()
	var c: Dictionary = DB.classes[key]
	var el := _class_element(key)
	var ecol: Color = UITheme.ELEMENT_COLORS.get(el, UITheme.GOLD)
	var dim := ColorRect.new()
	dim.name = "ClassSheet"
	dim.color = Color(0, 0, 0, 0.55)
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	dim.mouse_filter = Control.MOUSE_FILTER_STOP
	page.add_child(dim)
	_class_sheet = dim
	dim.gui_input.connect(func(ev: InputEvent):
		if ev is InputEventMouseButton and ev.pressed and ev.button_index == MOUSE_BUTTON_LEFT:
			dim.queue_free())
	var p := PanelContainer.new()
	var psb := UITheme.panel_box()
	psb.set_content_margin_all(30)
	psb.set_corner_radius_all(24)
	psb.border_color = ecol
	psb.set_border_width_all(3)
	p.add_theme_stylebox_override("panel", psb)
	p.mouse_filter = Control.MOUSE_FILTER_STOP
	dim.add_child(p)
	var outer := VBoxContainer.new()
	outer.add_theme_constant_override("separation", 14)
	p.add_child(outer)
	# head: portrait, name, role, tagline, close (stays while the rest scrolls)
	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 22)
	outer.add_child(head)
	head.add_child(UITheme.icon_rect(DB.class_head(key), 150))
	var hv := VBoxContainer.new()
	hv.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hv.add_theme_constant_override("separation", 6)
	head.add_child(hv)
	hv.add_child(UITheme.heading(String(c["name"]), 44, UITheme.GOLD))
	var chips := HBoxContainer.new()
	chips.add_theme_constant_override("separation", 8)
	hv.add_child(chips)
	chips.add_child(UITheme.chip(String(c.get("role", "")), ecol, 19))
	chips.add_child(UITheme.chip(I18n.t("Élément : %s") % UITheme.element_name(el), ecol, 19))
	var tag := UITheme.label(String(c.get("tagline", "")), 22, UITheme.TEXT)
	tag.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	tag.custom_minimum_size.x = 1100
	hv.add_child(tag)
	var close := UITheme.header_button(Button.new())
	close.text = "✕"
	close.custom_minimum_size = Vector2(64, 64)
	close.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	close.pressed.connect(dim.queue_free)
	head.add_child(close)
	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.name = "ClassSheetScroll"
	outer.add_child(scroll)
	var col := VBoxContainer.new()
	col.custom_minimum_size.x = 1460
	col.add_theme_constant_override("separation", 14)
	scroll.add_child(col)
	for row in [["+", c.get("strengths", []), UITheme.GREEN, I18n.t("Points forts")], ["−", c.get("weaknesses", []), Color("f08a70"), I18n.t("Points faibles")]]:
		if (row[1] as Array).is_empty():
			continue
		var l := UITheme.label("%s  %s : %s" % [row[0], row[3], ", ".join(row[1])], 21, row[2])
		l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		l.custom_minimum_size.x = 1400
		col.add_child(l)
	# every level: the three common ones, then each path's two
	col.add_child(UITheme.heading(I18n.t("Niveaux et caractéristiques"), 28, UITheme.GOLD))
	var grid := GridContainer.new()
	grid.columns = 8
	grid.add_theme_constant_override("h_separation", 22)
	grid.add_theme_constant_override("v_separation", 6)
	col.add_child(grid)
	for h in [I18n.t("Niveau"), I18n.t("Coût"), I18n.t("Total"), I18n.t("Dégâts"), I18n.t("Dégâts/s"), I18n.t("Cadence"), I18n.t("Portée"), I18n.t("Nouveautés")]:
		grid.add_child(UITheme.label(String(h).to_upper(), 16, UITheme.MUTED))
	var rows: Array = []  # [name, level, total cost, colour, the level before it]
	var total := 0
	var before: Dictionary = {}
	for i in c["levels"].size():
		total += int(c["levels"][i]["cost"])
		rows.append([I18n.t("Niveau %d") % (i + 1), c["levels"][i], total, UITheme.GOLD, before])
		before = c["levels"][i]
	var common_total := total
	var common_last := before
	for br in ["A", "B"]:
		var bd: Dictionary = c["branches"][br]
		total = common_total
		before = common_last  # each path starts again from the last common level
		for i in bd["levels"].size():
			total += int(bd["levels"][i]["cost"])
			rows.append(["%s %d" % [String(bd["name"]), i + 4], bd["levels"][i], total, UITheme.ELEMENT_COLORS.get(String(bd.get("element", "neutre")), UITheme.GOLD), before])
			before = bd["levels"][i]
	for r in rows:
		var ld: Dictionary = r[1]
		var prev: Dictionary = r[4]
		var prev_attack := String(prev.get("attack", ""))
		var prev_spells: Array = prev.get("spells", [])
		var atk: Dictionary = DB.spells.get(String(ld["attack"]), {})
		var d: Array = atk.get("dmg", [0, 0])
		var m := float(ld.get("dmg_mult", 1.0))
		var lo := roundi(float(d[0]) * m)
		var hi := roundi(float(d[1]) * m)
		var dps := (lo + hi) / 2.0 * float(ld["rate"])
		var news: Array = []
		if String(ld["attack"]) != prev_attack:
			news.append(I18n.t("attaque %s") % String(atk.get("name", ld["attack"])))
		for s in ld.get("spells", []):
			if not prev_spells.has(s):
				news.append(String(DB.spells.get(s, {}).get("name", s)))
		if ld.has("summon") and JSON.stringify(ld["summon"]) != JSON.stringify(prev.get("summon", {})):
			news.append(_summon_text(ld["summon"]))
		if ld.has("passive") and not prev.has("passive"):
			news.append(I18n.t("passif %s") % _passive_name(String(ld["passive"])))
		var name_l := UITheme.label(String(r[0]), 20, r[3])
		name_l.add_theme_font_override("font", UITheme.font(true))
		grid.add_child(name_l)
		grid.add_child(UITheme.label("%d K" % int(ld["cost"]), 20, UITheme.BRIGHT_GOLD))
		grid.add_child(UITheme.label("%d K" % int(r[2]), 20, UITheme.MUTED))
		grid.add_child(UITheme.label("%d–%d %s" % [lo, hi, UITheme.element_name(String(atk.get("el", "neutre")))], 20, UITheme.ELEMENT_COLORS.get(String(atk.get("el", "neutre")), UITheme.TEXT)))
		grid.add_child(UITheme.label("%.0f" % dps, 20, UITheme.ORANGE))
		grid.add_child(UITheme.label(I18n.t("%s/s (1 toutes les %s s)") % [_rate(float(ld["rate"])), _num(1.0 / maxf(float(ld["rate"]), 0.01))], 20, UITheme.TEXT))
		grid.add_child(UITheme.label(str(int(ld["range"])), 20, Color("8fc8ff")))
		var nl := UITheme.label(", ".join(news) if not news.is_empty() else "—", 19, UITheme.TEXT)
		nl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		nl.custom_minimum_size.x = 430
		grid.add_child(nl)
	col.add_child(UITheme.label(I18n.t("Dégâts/s : dégâts moyens de l'attaque de base par seconde, hors sorts, objets, runes et arbre d'étoiles. Portée en unités de la carte."), 17, UITheme.MUTED))
	# the paths
	col.add_child(UITheme.heading(I18n.t("Voies (au niveau 4)"), 28, UITheme.GOLD))
	var ways := HBoxContainer.new()
	ways.add_theme_constant_override("separation", 14)
	col.add_child(ways)
	for br in ["A", "B"]:
		var bd: Dictionary = c["branches"][br]
		var bcol: Color = UITheme.ELEMENT_COLORS.get(String(bd.get("element", "neutre")), UITheme.GOLD)
		var cell := PanelContainer.new()
		cell.add_theme_stylebox_override("panel", UITheme.card_box(bcol))
		cell.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		ways.add_child(cell)
		var cv := VBoxContainer.new()
		cv.add_theme_constant_override("separation", 4)
		cell.add_child(cv)
		var bh := HBoxContainer.new()
		bh.add_theme_constant_override("separation", 10)
		cv.add_child(bh)
		bh.add_child(UITheme.heading(String(bd["name"]), 26, bcol.lightened(0.25)))
		bh.add_child(UITheme.chip(UITheme.element_name(String(bd.get("element", "neutre"))), bcol, 17))
		var bdesc := UITheme.label(String(bd.get("desc", "")), 19, UITheme.TEXT)
		bdesc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		bdesc.custom_minimum_size.x = 660
		cv.add_child(bdesc)
		var last: Dictionary = bd["levels"][-1]
		var atk: Dictionary = DB.spells.get(String(last["attack"]), {})
		cv.add_child(UITheme.label(I18n.t("Au niveau 5 : %s, portée %d, %s attaques/s") % [String(atk.get("name", "")), int(last["range"]), _rate(float(last["rate"]))], 18, UITheme.MUTED))
	# every spell, in the order they come
	col.add_child(UITheme.heading(I18n.t("Sorts"), 28, UITheme.GOLD))
	var order: Array = []  # [spell key, where it comes]
	var where := {}
	var steps: Array = []
	for i in c["levels"].size():
		steps.append([I18n.t("niveau %d") % (i + 1), c["levels"][i]])
	for br in ["A", "B"]:
		for i in c["branches"][br]["levels"].size():
			steps.append(["%s, %s" % [String(c["branches"][br]["name"]), I18n.t("niveau %d") % (i + 4)], c["branches"][br]["levels"][i]])
	for st in steps:
		var ld: Dictionary = st[1]
		for s in [String(ld["attack"])] + Array(ld.get("spells", [])):
			if not where.has(s):
				where[s] = []
				order.append(s)
			if (where[s] as Array).is_empty():
				where[s].append(String(st[0]))
	for s in order:
		var sp: Dictionary = DB.spells.get(s, {})
		if sp.is_empty():
			continue
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 14)
		col.add_child(row)
		row.add_child(UITheme.spell_icon_rect(DB.spell_icon(s), 64))
		var sv := VBoxContainer.new()
		sv.add_theme_constant_override("separation", 0)
		sv.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(sv)
		var top := HBoxContainer.new()
		top.add_theme_constant_override("separation", 10)
		sv.add_child(top)
		top.add_child(UITheme.label(String(sp.get("name", s)), 22, UITheme.BRIGHT_GOLD))
		var is_attack := false
		for st in steps:
			if String(st[1]["attack"]) == s:
				is_attack = true
		top.add_child(UITheme.label(("%s  ·  %s" % [I18n.t("attaque de base") if is_attack else SpellText.kind_text(sp), I18n.t("dès %s") % ", ".join(where[s])]), 18, UITheme.MUTED))
		var txt := SpellText.spell_text(sp)
		if is_attack and txt != "":
			txt = SpellText.kind_text(sp) + "  ·  " + txt
		var dl := UITheme.label(txt if txt != "" else "—", 19, UITheme.TEXT)
		dl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		dl.custom_minimum_size.x = 1300
		sv.add_child(dl)
	# summons
	var summons := {}
	for st in steps:
		if st[1].has("summon"):
			var sm: Dictionary = st[1]["summon"]
			for cr in [String(sm.get("creature", "")), String(sm.get("extra", ""))]:
				if cr != "" and not summons.has(cr):
					summons[cr] = String(st[0])
	if not summons.is_empty():
		col.add_child(UITheme.heading(I18n.t("Invocations"), 28, UITheme.GOLD))
		var flow := HFlowContainer.new()
		flow.add_theme_constant_override("h_separation", 12)
		flow.add_theme_constant_override("v_separation", 10)
		col.add_child(flow)
		var defs: Dictionary = DB.summons
		for cr in summons:
			var sd: Dictionary = defs.get(cr, {})
			var cell := PanelContainer.new()
			cell.add_theme_stylebox_override("panel", UITheme.card_box(Color(UITheme.RIM_LIGHT, 0.5)))
			flow.add_child(cell)
			var ch := HBoxContainer.new()
			ch.add_theme_constant_override("separation", 10)
			cell.add_child(ch)
			var ipath := "res://assets/gen/icons/big/%d.png" % int(sd.get("gfx", 0))
			if ResourceLoader.exists(ipath):
				ch.add_child(UITheme.icon_rect(load(ipath), 72))
			var cv := VBoxContainer.new()
			cv.add_theme_constant_override("separation", 0)
			ch.add_child(cv)
			cv.add_child(UITheme.label(String(sd.get("name", cr)), 21, UITheme.BRIGHT_GOLD))
			var dd: Array = sd.get("dmg", [0, 0])
			var bits: Array = ["%s %d PV" % [UITheme.ICON["heart"], int(sd.get("hp", 0))]]
			if dd.size() >= 2 and float(dd[1]) > 0:
				bits.append(I18n.t("%d–%d dégâts") % [roundi(float(dd[0])), roundi(float(dd[1]))])
			if float(sd.get("rate", 0)) > 0:
				bits.append(I18n.t("%s coups/s") % _num(float(sd["rate"])))
			if float(sd.get("respawn", 0)) > 0:
				bits.append(I18n.t("revient en %d s") % int(sd["respawn"]))
			cv.add_child(UITheme.label("  ·  ".join(bits), 18, UITheme.TEXT))
			cv.add_child(UITheme.label(I18n.t("dès %s") % String(summons[cr]), 17, UITheme.MUTED))
	# the class's own passive
	var passive := ""
	var passive_at := ""
	for st in steps:
		if st[1].has("passive") and passive == "":
			passive = String(st[1]["passive"])
			passive_at = String(st[0])
	if passive != "":
		col.add_child(UITheme.heading(I18n.t("Passif : %s") % _passive_name(passive), 28, UITheme.GOLD))
		var pl := UITheme.label("%s  (%s)" % [_passive_desc(passive), I18n.t("dès %s") % passive_at], 19, UITheme.TEXT)
		pl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		pl.custom_minimum_size.x = 1400
		col.add_child(pl)
	# masteries at level 5
	col.add_child(UITheme.heading(I18n.t("Maîtrises (niveau 5)"), 28, UITheme.GOLD))
	var mt := UITheme.label(I18n.t("Au niveau 5, chaque sort se maîtrise en 3 rangs (%d, %d puis %d kamas) : +10 %% de cadence par rang pour l'attaque de base ; pour les autres sorts, +25 %% de dégâts et 15 %% de recharge en moins par rang.") % Tower.SKILL_COSTS, 19, UITheme.TEXT)
	mt.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	mt.custom_minimum_size.x = 1400
	col.add_child(mt)
	# outfits: the set worn at each level
	var sets: Array = []
	for st in steps:
		var od: Dictionary = DB.outfits.get(String(st[1].get("outfit", "")), {})
		var sn: Variant = od.get("set")
		var nm := String(sn) if sn else I18n.t("Tenue de base")
		if not sets.has(nm):
			sets.append(nm)
	col.add_child(UITheme.heading(I18n.t("Panoplies portées"), 28, UITheme.GOLD))
	var of := HFlowContainer.new()
	of.add_theme_constant_override("h_separation", 8)
	of.add_theme_constant_override("v_separation", 8)
	col.add_child(of)
	for nm in sets:
		of.add_child(UITheme.chip(String(nm), UITheme.accent("classes"), 18))
	# fits the screen: the list scrolls under the head when it is taller
	p.reset_size()
	var scr := get_viewport().get_visible_rect().size
	scroll.custom_minimum_size = Vector2(col.get_combined_minimum_size().x + 24, minf(col.get_combined_minimum_size().y, scr.y - head.get_combined_minimum_size().y - 200.0))
	p.reset_size()
	p.set_anchors_and_offsets_preset(Control.PRESET_CENTER, Control.PRESET_MODE_MINSIZE)
	p.grow_horizontal = Control.GROW_DIRECTION_BOTH
	p.grow_vertical = Control.GROW_DIRECTION_BOTH
	p.pivot_offset = p.size / 2.0
	p.scale = Vector2.ONE * 0.92
	p.modulate.a = 0.0
	var tw := p.create_tween().set_parallel(true)
	tw.tween_property(p, "scale", Vector2.ONE, 0.2).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tw.tween_property(p, "modulate:a", 1.0, 0.15)


func _rate(v: float) -> String:
	return str(snappedf(v, 0.01)).trim_suffix(".0").replace(".", ",")


func _passive_name(id: String) -> String:
	return I18n.t("Châtiment") if id == "chatiment" else id


func _passive_desc(id: String) -> String:
	if id == "chatiment":
		return I18n.t("Chaque monstre vaincu près de lui ajoute +4 % de dégâts, jusqu'à 15 fois (+60 %).")
	return ""


func _summon_text(sm: Dictionary) -> String:
	var defs: Dictionary = DB.summons
	var n := String(defs.get(String(sm.get("creature", "")), {}).get("name", sm.get("creature", "")))
	var t := I18n.t("invoque %d %s") % [int(sm.get("count", 1)), n]
	if String(sm.get("extra", "")) != "":
		t += " + " + String(defs.get(String(sm["extra"]), {}).get("name", sm["extra"]))
	return t


## Collection of items (EX-328): every item found at least once in a battle, the others hidden until then.
func _build_items() -> Control:
	var page := _page_root()
	var seen: Array = Save.seen_items()
	var ids: Array = DB.items.keys()
	ids.sort_custom(func(a, b): return int(DB.items[a].get("level", 1)) < int(DB.items[b].get("level", 1)))
	var body := _window(page, I18n.t("Objets — %d / %d") % [seen.size(), ids.size()], 1900, "objets", "ring")
	var grid := GridContainer.new()
	grid.name = "StaggerList"
	grid.columns = 3
	grid.add_theme_constant_override("h_separation", 14)
	grid.add_theme_constant_override("v_separation", 14)
	body.add_child(grid)
	for id in ids:
		var it: Dictionary = DB.items[id]
		var known := seen.has(id)
		var card := PanelContainer.new()
		card.add_theme_stylebox_override("panel", UITheme.card_box(Color(UITheme.accent("objets"), 0.6) if known else Color(0, 0, 0, 0)))
		card.custom_minimum_size = Vector2(590, 150)
		grid.add_child(card)
		var h := HBoxContainer.new()
		h.add_theme_constant_override("separation", 14)
		card.add_child(h)
		var ic := UITheme.icon_rect(DB.item_icon(id), 96)
		if not known:
			ic.modulate = Color(0, 0, 0, 0.55)  # silhouette until found
		h.add_child(ic)
		var v := VBoxContainer.new()
		v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		v.add_theme_constant_override("separation", 2)
		h.add_child(v)
		var n := UITheme.heading(String(it.get("name", "?")) if known else "???", 26, UITheme.GOLD)
		n.autowrap_mode = TextServer.AUTOWRAP_WORD
		n.custom_minimum_size.x = 440
		v.add_child(n)
		v.add_child(UITheme.label(I18n.t("%s  ·  niveau %d") % [it.get("slot", ""), int(it.get("level", 1))], 17, UITheme.MUTED))
		if known:
			for k in it.get("bonus", {}):
				if ItemUI.BONUS_TEXT.has(k):
					var l := UITheme.label(I18n.t(ItemUI.BONUS_TEXT[k]) % int(it["bonus"][k]), 19, UITheme.GREEN)
					l.add_theme_font_override("font", UITheme.font(true))
					v.add_child(l)
		else:
			v.add_child(UITheme.label(I18n.t("Pas encore trouvé"), 19, UITheme.PARCHMENT_DARK))
	return page


func _build_bestiary() -> Control:
	var page := _page_root()
	var seen: Array = Save.seen_monsters()
	var mons: Dictionary = DB.monsters
	var body := _window(page, I18n.t("Bestiaire — %d / %d") % [seen.size(), mons.size()], 1900, "bestiaire", "paw")
	var grid := GridContainer.new()
	grid.name = "StaggerList"
	grid.columns = 4
	grid.add_theme_constant_override("h_separation", 14)
	grid.add_theme_constant_override("v_separation", 14)
	body.add_child(grid)
	for id in mons:
		var m: Dictionary = mons[id]
		var known := seen.has(id)
		var card := PanelContainer.new()
		var boss: bool = known and m.get("boss", false)
		card.add_theme_stylebox_override("panel", UITheme.card_box(UITheme.accent("bestiaire") if boss else (Color(UITheme.RIM_LIGHT, 0.5) if known else Color(0, 0, 0, 0))))
		card.custom_minimum_size = Vector2(440, 150)
		grid.add_child(card)
		var h := HBoxContainer.new()
		h.add_theme_constant_override("separation", 12)
		card.add_child(h)
		var icon_path := "res://assets/gen/icons/big/%d.png" % int(m.get("gfx", 0))
		var ic := UITheme.icon_rect(load(icon_path) if ResourceLoader.exists(icon_path) else null, 110)
		if not known:
			ic.modulate = Color(0, 0, 0, 0.55)  # silhouette until met
		h.add_child(ic)
		var v := VBoxContainer.new()
		v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		h.add_child(v)
		v.add_child(UITheme.heading(String(m["name"]) if known else "???", 28, UITheme.GOLD))
		if known:
			var chips := HBoxContainer.new()
			chips.add_theme_constant_override("separation", 6)
			v.add_child(chips)
			if boss:
				chips.add_child(UITheme.chip(I18n.t("Boss"), UITheme.accent("bestiaire"), 17))
			chips.add_child(UITheme.chip("%s %d" % [UITheme.ICON["heart"], int(m.get("hp", 0))], UITheme.RED, 17))
			if m.get("flying", false):
				chips.add_child(UITheme.chip(I18n.t("Volant"), UITheme.accent("classes"), 17))
			# its weakest element at a glance (EX-370)
			var res: Array = m.get("res", [])
			var weak := -1
			for i in res.size():
				if float(res[i]) < 0.0 and (weak < 0 or float(res[i]) < float(res[weak])):
					weak = i
			if weak >= 0 and weak < DB.ELEMENTS.size():
				var el: String = DB.ELEMENTS[weak]
				chips.add_child(UITheme.chip(I18n.t("Faible : %s") % UITheme.element_name(el), UITheme.ELEMENT_COLORS.get(el, UITheme.GOLD), 17))
			var info := UITheme.label(String(m.get("role", "")), 19)
			info.autowrap_mode = TextServer.AUTOWRAP_WORD
			v.add_child(info)
			# the whole card opens its sheet (EX-370)
			card.mouse_filter = Control.MOUSE_FILTER_STOP
			card.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
			card.tooltip_text = I18n.t("Voir sa fiche")
			var mid := String(id)
			card.gui_input.connect(func(ev: InputEvent):
				if ev is InputEventMouseButton and ev.pressed and ev.button_index == MOUSE_BUTTON_LEFT:
					Audio.event("ui_click")
					_open_beast_sheet(page, mid))
		else:
			v.add_child(UITheme.label(I18n.t("Pas encore rencontré"), 19, UITheme.PARCHMENT_DARK))
	return page


var _beast_sheet: Control
var _beast_maps := {}  ## monster id -> names of the campaign maps where it comes (built once)


## Where each monster comes in the campaign: its waves, and the creatures that monsters summon or split into.
func _monster_maps() -> Dictionary:
	if not _beast_maps.is_empty():
		return _beast_maps
	for entry in DB.campaign.get("maps", []):
		if not entry.get("playable", false):
			continue
		var md := DB.load_map(String(entry["id"]))
		var found := {}
		for w in md.get("waves", []):
			for g in w.get("groups", []):
				found[String(g["monster"])] = true
		for mid in found.keys():
			for ab in DB.monsters.get(mid, {}).get("abilities", []):
				if ab.has("creature"):
					found[String(ab["creature"])] = true
		for mid in found:
			if not _beast_maps.has(mid):
				_beast_maps[mid] = []
			_beast_maps[mid].append(String(md.get("name", entry["id"])))
	return _beast_maps


## What one of a monster's abilities does, in a sentence, from its own figures (EX-370).
func _ability_text(ab: Dictionary) -> String:
	if ab.has("desc"):
		return String(ab["desc"])
	var every := int(ab.get("every", 0))
	var t := ""
	var creature := String(DB.monsters.get(String(ab.get("creature", "")), {}).get("name", ab.get("creature", "")))
	match String(ab["type"]):
		"burrow": t = I18n.t("S'enfouit %s s : il ne peut pas être touché.") % _num(ab.get("dur", 0))
		"carapace": t = I18n.t("Se couvre d'une carapace : %d %% de dégâts en moins pendant %s s.") % [int(ab.get("reduce_pct", 0)), _num(ab.get("dur", 0))]
		"heal_allies": t = I18n.t("Soigne les monstres proches de %d %% de leurs PV.") % int(ab.get("heal_pct", 0))
		"summon": t = I18n.t("Invoque %d %s.") % [int(ab.get("count", 1)), creature]
		"split": t = I18n.t("En mourant, se divise en %d %s.") % [int(ab.get("count", 1)), creature]
		"regen": t = I18n.t("Se régénère de %d %% de ses PV.") % int(ab.get("heal_pct", 0))
		"shield_allies": t = I18n.t("Protège les monstres proches : %d %% de dégâts en moins pendant %s s.") % [int(ab.get("reduce_pct", 0)), _num(ab.get("dur", 0))]
		"sand": t = I18n.t("Jette du sable : les tours proches tirent %d %% moins vite pendant %s s.") % [int(ab.get("slow_pct", 0)), _num(ab.get("dur", 0))]
		"steal": t = I18n.t("Vole %d kamas en passant.") % int(ab.get("amount", 0))
		"silence": t = I18n.t("Immobilise une tour proche pendant %s s.") % _num(ab.get("dur", 0))
		_: t = String(ab.get("name", ""))
	if every > 0:
		t += I18n.t("  (toutes les %d s)") % every
	return t


func _num(v: Variant) -> String:
	return str(snappedf(float(v), 0.1)).trim_suffix(".0").replace(".", ",")


## A monster's sheet over the bestiary (EX-370): its figures, its resistances and weaknesses by element, its
## abilities explained and the campaign maps where it comes. A click outside, the cross or Escape closes it.
func _open_beast_sheet(page: Control, id: String) -> void:
	if is_instance_valid(_beast_sheet):
		_beast_sheet.queue_free()
	var m: Dictionary = DB.monsters[id]
	var dim := ColorRect.new()
	dim.name = "BeastSheet"
	dim.color = Color(0, 0, 0, 0.55)
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	dim.mouse_filter = Control.MOUSE_FILTER_STOP
	page.add_child(dim)
	_beast_sheet = dim
	dim.gui_input.connect(func(ev: InputEvent):
		if ev is InputEventMouseButton and ev.pressed:
			dim.queue_free())
	var p := PanelContainer.new()
	var psb := UITheme.panel_box()
	psb.set_content_margin_all(34)
	psb.set_corner_radius_all(24)
	psb.border_color = UITheme.accent("bestiaire")
	psb.set_border_width_all(3)
	p.add_theme_stylebox_override("panel", psb)
	p.mouse_filter = Control.MOUSE_FILTER_STOP
	dim.add_child(p)
	var col := VBoxContainer.new()
	col.custom_minimum_size.x = 1100
	col.add_theme_constant_override("separation", 16)
	p.add_child(col)
	# head: portrait, name, family, description, close
	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 22)
	col.add_child(head)
	var icon_path := "res://assets/gen/icons/big/%d.png" % int(m.get("gfx", 0))
	if ResourceLoader.exists(icon_path):
		head.add_child(UITheme.icon_rect(load(icon_path), 170))
	var hv := VBoxContainer.new()
	hv.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hv.add_theme_constant_override("separation", 6)
	head.add_child(hv)
	hv.add_child(UITheme.heading(String(m["name"]), 44, UITheme.GOLD))
	hv.add_child(UITheme.label("%s  ·  %s" % [m.get("family", ""), m.get("role", "")], 21, UITheme.MUTED))
	if m.has("desc"):
		var d := UITheme.label(String(m["desc"]), 22, UITheme.TEXT)
		d.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		d.custom_minimum_size.x = 760  # a wrapped text measured without a width folds word by word
		hv.add_child(d)
	var close := UITheme.header_button(Button.new())
	close.text = "✕"
	close.custom_minimum_size = Vector2(64, 64)
	close.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	close.pressed.connect(dim.queue_free)
	head.add_child(close)
	# figures
	var figs := HFlowContainer.new()
	figs.add_theme_constant_override("h_separation", 10)
	figs.add_theme_constant_override("v_separation", 8)
	col.add_child(figs)
	figs.add_child(UITheme.chip("%s %d PV" % [UITheme.ICON["heart"], int(m.get("hp", 0))], UITheme.RED, 20))
	figs.add_child(UITheme.chip(I18n.t("Vitesse %d") % int(m.get("speed", 0)), UITheme.accent("classes"), 20))
	figs.add_child(UITheme.chip(I18n.t("Prime %d kamas") % int(m.get("bounty", 0)), UITheme.BRIGHT_GOLD, 20))
	figs.add_child(UITheme.chip(I18n.t("Coûte %d vie(s)") % int(m.get("lives", 1)), UITheme.ORANGE, 20))
	if m.get("flying", false):
		figs.add_child(UITheme.chip(I18n.t("Volant : passe au-dessus des invocations"), UITheme.accent("classes"), 20))
	if m.get("boss", false):
		figs.add_child(UITheme.chip(I18n.t("Boss"), UITheme.accent("bestiaire"), 20))
	# resistances by element: red for a resistance, green (blue when colour-blind) for a weakness
	col.add_child(UITheme.heading(I18n.t("Résistances"), 28, UITheme.GOLD))
	var rg := HBoxContainer.new()
	rg.add_theme_constant_override("separation", 14)
	col.add_child(rg)
	var res: Array = m.get("res", [0, 0, 0, 0, 0])
	for i in mini(res.size(), DB.ELEMENTS.size()):
		var el: String = DB.ELEMENTS[i]
		var r := float(res[i])
		var ecol: Color = UITheme.ELEMENT_COLORS.get(el, UITheme.GOLD)
		var cell := PanelContainer.new()
		cell.add_theme_stylebox_override("panel", UITheme.card_box(ecol))
		cell.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		rg.add_child(cell)
		var cv := VBoxContainer.new()
		cv.alignment = BoxContainer.ALIGNMENT_CENTER
		cell.add_child(cv)
		var en := UITheme.label(UITheme.element_name(el), 20, ecol.lightened(0.3))
		en.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		cv.add_child(en)
		var rv := UITheme.heading(("%+d %%" % int(r)) if r != 0.0 else "0 %", 30, UITheme.RED if r > 0.0 else (UITheme.GREEN if r < 0.0 else UITheme.MUTED))
		rv.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		cv.add_child(rv)
		var word := I18n.t("résiste") if r > 0.0 else (I18n.t("faiblesse") if r < 0.0 else I18n.t("normal"))
		var wl := UITheme.label(word, 17, UITheme.MUTED)
		wl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		cv.add_child(wl)
	# abilities
	var abilities: Array = m.get("abilities", [])
	if not abilities.is_empty():
		col.add_child(UITheme.heading(I18n.t("Capacités"), 28, UITheme.GOLD))
		for ab in abilities:
			var row := HBoxContainer.new()
			row.add_theme_constant_override("separation", 12)
			col.add_child(row)
			var an := UITheme.label(String(ab.get("name", "")), 22, UITheme.BRIGHT_GOLD)
			an.custom_minimum_size.x = 260
			row.add_child(an)
			var at := UITheme.label(_ability_text(ab), 21, UITheme.TEXT)
			at.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			at.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			at.custom_minimum_size.x = 780
			row.add_child(at)
	# where it comes
	var maps: Array = _monster_maps().get(id, [])
	col.add_child(UITheme.heading(I18n.t("Où le croiser"), 28, UITheme.GOLD))
	if maps.is_empty():
		col.add_child(UITheme.label(I18n.t("Hors campagne : Mode Ultime ou invocations."), 21, UITheme.MUTED))
	else:
		var flow := HFlowContainer.new()
		flow.add_theme_constant_override("h_separation", 8)
		flow.add_theme_constant_override("v_separation", 8)
		col.add_child(flow)
		for n in maps:
			flow.add_child(UITheme.chip(String(n), UITheme.accent("campagne"), 19))
	p.reset_size()
	p.set_anchors_and_offsets_preset(Control.PRESET_CENTER, Control.PRESET_MODE_MINSIZE)
	p.grow_horizontal = Control.GROW_DIRECTION_BOTH
	p.grow_vertical = Control.GROW_DIRECTION_BOTH
	p.pivot_offset = p.size / 2.0
	p.scale = Vector2.ONE * 0.92
	p.modulate.a = 0.0
	var tw := p.create_tween().set_parallel(true)
	tw.tween_property(p, "scale", Vector2.ONE, 0.2).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tw.tween_property(p, "modulate:a", 1.0, 0.15)

# ------------------------------------------------------------------ profiles (EX-337)
## The choice of a profile's icon (EX-383): the thirty faces in a grid, the chosen one ringed; a click picks it.
func _open_icon_picker(page: Control, id: int) -> void:
	var dim := ColorRect.new()
	dim.name = "IconPicker"
	dim.color = Color(0, 0, 0, 0.6)
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	dim.mouse_filter = Control.MOUSE_FILTER_STOP
	page.add_child(dim)
	_icon_picker = dim
	dim.gui_input.connect(func(ev: InputEvent):
		if ev is InputEventMouseButton and ev.pressed:
			dim.queue_free())
	var p := PanelContainer.new()
	var psb := UITheme.panel_box()
	psb.set_content_margin_all(30)
	psb.set_corner_radius_all(24)
	psb.border_color = UITheme.accent("profils")
	psb.set_border_width_all(3)
	p.add_theme_stylebox_override("panel", psb)
	p.mouse_filter = Control.MOUSE_FILTER_STOP
	dim.add_child(p)
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 18)
	p.add_child(col)
	var head := HBoxContainer.new()
	col.add_child(head)
	var t := UITheme.heading(I18n.t("Icône de « %s »") % Save.profile_name(id), 36, UITheme.accent("profils").lightened(0.3))
	t.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(t)
	var close := UITheme.header_button(Button.new())
	close.text = "✕"
	close.custom_minimum_size = Vector2(64, 64)
	close.pressed.connect(dim.queue_free)
	head.add_child(close)
	var view := page.get_viewport_rect().size
	var grid := GridContainer.new()
	grid.columns = 10 if view.x >= 1700.0 else 6
	grid.add_theme_constant_override("h_separation", 12)
	grid.add_theme_constant_override("v_separation", 12)
	col.add_child(grid)
	var cur := Save.profile_icon(id)
	var size := 112.0 if view.x >= 1700.0 else 96.0
	for ic in UITheme.profile_icon_ids():
		var b := Button.new()
		b.name = "Icon_" + String(ic)
		b.custom_minimum_size = Vector2(size + 12, size + 12)
		b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		var ring := StyleBoxFlat.new()
		ring.bg_color = Color(0, 0, 0, 0)
		ring.set_corner_radius_all(int(size))
		ring.anti_aliasing = true
		ring.set_border_width_all(4)
		ring.border_color = UITheme.BRIGHT_GOLD if ic == cur else Color(0, 0, 0, 0)
		var hover := ring.duplicate() as StyleBoxFlat
		hover.border_color = Color(1, 1, 1, 0.7) if ic != cur else UITheme.BRIGHT_GOLD
		b.add_theme_stylebox_override("normal", ring)
		b.add_theme_stylebox_override("hover", hover)
		b.add_theme_stylebox_override("pressed", hover)
		b.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
		var av := UITheme.avatar(String(ic), size)
		b.add_child(av)
		av.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		av.offset_left = 6
		av.offset_top = 6
		av.offset_right = -6
		av.offset_bottom = -6
		var key := String(ic)
		b.pressed.connect(func():
			Save.set_profile_icon(id, key)
			dim.queue_free()
			show_page("profils"))
		grid.add_child(b)
	var fit := func():
		if is_instance_valid(p):
			p.reset_size()
			p.position = ((view - p.size) / 2.0).round()
	fit.call_deferred()


var _icon_picker: Control


## The home's top-right corner: who is playing; a click opens the profiles page.
func _profile_pill() -> Button:
	var col: Color = UITheme.accent("profils")
	var b := UITheme.tint_button(Button.new(), col)
	b.name = "ProfilePill"
	b.focus_mode = Control.FOCUS_NONE
	b.tooltip_text = I18n.t("Changer de profil")
	var h := HBoxContainer.new()
	h.mouse_filter = Control.MOUSE_FILTER_IGNORE
	h.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	h.offset_left = 12
	h.offset_right = -22
	h.add_theme_constant_override("separation", 14)
	b.add_child(h)
	h.add_child(UITheme.avatar(Save.profile_icon(Save.current_profile()), 60))  # the profile's face (EX-383)
	var v := VBoxContainer.new()
	v.alignment = BoxContainer.ALIGNMENT_CENTER
	v.add_theme_constant_override("separation", -6)
	v.mouse_filter = Control.MOUSE_FILTER_IGNORE
	h.add_child(v)
	var name_l := UITheme.heading(Save.profile_name(Save.current_profile()), 30, UITheme.TEXT)
	v.add_child(name_l)
	v.add_child(UITheme.label(I18n.t("Changer de profil"), 18, col.lightened(0.35)))
	# the button is as wide as what it holds
	b.custom_minimum_size = Vector2(12 + 60 + 14 + maxf(name_l.get_minimum_size().x, 200.0) + 22, 84)
	b.pressed.connect(func(): show_page("profils"))
	return b


func _build_profiles() -> Control:
	var page := _page_root()
	var ids: Array = Save.profile_ids()
	var body := _window(page, I18n.t("Profils"), 1500, "profils", "person")
	var intro := UITheme.label(I18n.t("Chaque profil a sa propre progression : campagne, améliorations, Mode Ultime, collections et partie en pause. Les options sont communes à tous."), 22, UITheme.MUTED)
	intro.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	body.add_child(intro)
	var col: Color = UITheme.accent("profils")
	var n_maps: int = (DB.campaign.get("maps", []) as Array).size()
	for id in ids:
		var cur: bool = id == Save.current_profile()
		var card := PanelContainer.new()
		card.name = "Profile_%d" % id
		card.add_theme_stylebox_override("panel", UITheme.card_box(Color(col, 0.85) if cur else Color(0, 0, 0, 0)))
		body.add_child(card)
		var h := HBoxContainer.new()
		h.add_theme_constant_override("separation", 18)
		card.add_child(h)
		# its face; a click on it opens the choice of icons (EX-383)
		var face_b := Button.new()
		face_b.name = "Avatar"
		face_b.flat = true
		face_b.custom_minimum_size = Vector2(86, 86)
		face_b.tooltip_text = I18n.t("Changer d'icône")
		face_b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		for st in ["normal", "hover", "pressed", "focus"]:
			face_b.add_theme_stylebox_override(st, StyleBoxEmpty.new())
		var av := UITheme.avatar(Save.profile_icon(id), 86)
		av.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		face_b.add_child(av)
		var pid: int = id
		face_b.pressed.connect(func(): _open_icon_picker(page, pid))
		h.add_child(face_b)
		var v := VBoxContainer.new()
		v.alignment = BoxContainer.ALIGNMENT_CENTER
		v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		v.add_theme_constant_override("separation", 0)
		h.add_child(v)
		var top := HBoxContainer.new()
		top.add_theme_constant_override("separation", 14)
		v.add_child(top)
		top.add_child(UITheme.heading(Save.profile_name(id), 32, UITheme.GOLD))
		if cur:
			top.add_child(UITheme.label(I18n.t("%s  En cours") % UITheme.ICON["check"], 22, UITheme.GREEN))
		var sm: Dictionary = Save.profile_summary(id)
		var line := I18n.t("%d ★  ·  %d / %d cartes") % [sm["stars"], sm["maps"], n_maps]
		if int(sm["ultimate"]) > 0:
			line += "  ·  " + I18n.t("Ultime : étape %d") % int(sm["ultimate"])
		if int(sm["maps"]) == 0 and int(sm["stars"]) == 0:
			line = I18n.t("Nouvelle partie")
		v.add_child(UITheme.label(line, 21, col.lightened(0.3)))
		var acts := HBoxContainer.new()
		acts.add_theme_constant_override("separation", 10)
		h.add_child(acts)
		if not cur:
			var play := UITheme.primary(Button.new())
			play.name = "Play"
			play.text = I18n.t("Jouer")
			_profile_button(play, 170)
			play.pressed.connect(func():
				Save.switch_profile(id)
				Audio.event("streak")
				show_page("home"))
			acts.add_child(play)
		var ren := Button.new()
		ren.name = "Rename"
		ren.text = I18n.t("Renommer")
		_profile_button(ren, 190)
		ren.pressed.connect(func(): _profile_dialog(I18n.t("Renommer le profil"), "", I18n.t("Renommer"), false, Save.profile_name(id),
			func(t: String): Save.rename_profile(id, t)))
		acts.add_child(ren)
		var reset := Button.new()
		reset.name = "Reset"
		reset.text = I18n.t("Réinitialiser")
		_profile_button(reset, 220)
		reset.pressed.connect(func(): _profile_dialog(I18n.t("Réinitialiser « %s » ?") % Save.profile_name(id),
			I18n.t("Toute sa progression est effacée : cartes, étoiles, améliorations, Mode Ultime, succès, collections. Une copie de secours est gardée dans le dossier de sauvegarde."),
			I18n.t("Réinitialiser"), true, null, func(_t: String): Save.reset_profile(id)))
		acts.add_child(reset)
		var del := Button.new()
		del.name = "Delete"
		del.text = I18n.t("Supprimer")
		_profile_button(del, 200)
		del.disabled = ids.size() <= 1
		if del.disabled:
			del.tooltip_text = I18n.t("Il faut toujours au moins un profil")
		del.pressed.connect(func(): _profile_dialog(I18n.t("Supprimer « %s » ?") % Save.profile_name(id),
			I18n.t("Le profil et sa progression disparaissent de la liste. Une copie de secours est gardée dans le dossier de sauvegarde."),
			I18n.t("Supprimer"), true, null, func(_t: String): Save.delete_profile(id)))
		acts.add_child(del)
	# a new profile: a name, then it is created and played at once
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 14)
	body.add_child(row)
	var full: bool = ids.size() >= Save.MAX_PROFILES
	var edit := LineEdit.new()
	edit.name = "NewProfileName"
	edit.placeholder_text = I18n.t("Nom du nouveau profil")
	edit.max_length = Save.PROFILE_NAME_MAX
	edit.custom_minimum_size = Vector2(0, 72)
	edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	edit.add_theme_font_size_override("font_size", 26)
	edit.editable = not full
	row.add_child(edit)
	var add := UITheme.tint_button(Button.new(), col, true)
	add.name = "CreateProfile"
	add.text = I18n.t("Créer et jouer") if not full else I18n.t("%d profils au plus") % Save.MAX_PROFILES
	_profile_button(add, 300)
	add.disabled = full
	var create := func(_t = ""):
		if Save.profile_ids().size() >= Save.MAX_PROFILES:
			return
		Save.create_profile(edit.text)
		Audio.event("streak")
		show_page("home")
	add.pressed.connect(create)
	edit.text_submitted.connect(create)
	row.add_child(add)
	body.add_child(UITheme.label(I18n.t("%d / %d profils") % [ids.size(), Save.MAX_PROFILES], 20, UITheme.MUTED))
	return page


func _profile_button(b: Button, w: float) -> void:
	b.custom_minimum_size = Vector2(w, 72)
	b.add_theme_font_size_override("font_size", 24)
	b.size_flags_vertical = Control.SIZE_SHRINK_CENTER


## A confirm window over the menu; with an initial text (not null) it holds a name field. ok receives the text.
func _profile_dialog(title: String, text: String, ok_label: String, danger: bool, initial: Variant, ok: Callable) -> void:
	var dim := ColorRect.new()
	dim.name = "ProfileDialog"
	dim.color = Color(0, 0, 0, 0.55)
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	dim.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(dim)
	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	dim.add_child(center)
	var panel := PanelContainer.new()
	var psb := UITheme.panel_box()
	psb.set_content_margin_all(32)
	psb.set_corner_radius_all(22)
	psb.border_color = UITheme.RED if danger else UITheme.accent("profils")
	panel.add_theme_stylebox_override("panel", psb)
	center.add_child(panel)
	var v := VBoxContainer.new()
	v.custom_minimum_size.x = 900
	v.add_theme_constant_override("separation", 18)
	panel.add_child(v)
	var head := UITheme.heading(title, 38, UITheme.GOLD)
	head.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	v.add_child(head)
	if text != "":
		var l := UITheme.label(text, 22, UITheme.MUTED)
		l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		v.add_child(l)
	var edit: LineEdit = null
	if initial != null:
		edit = LineEdit.new()
		edit.name = "DialogName"
		edit.text = String(initial)
		edit.max_length = Save.PROFILE_NAME_MAX
		edit.custom_minimum_size = Vector2(0, 72)
		edit.add_theme_font_size_override("font_size", 26)
		v.add_child(edit)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 14)
	row.alignment = BoxContainer.ALIGNMENT_END
	v.add_child(row)
	var cancel := Button.new()
	cancel.name = "DialogCancel"
	cancel.text = I18n.t("Annuler")
	_profile_button(cancel, 200)
	cancel.pressed.connect(dim.queue_free)
	row.add_child(cancel)
	var yes := UITheme.tint_button(Button.new(), UITheme.RED, true) if danger else UITheme.primary(Button.new())
	yes.name = "DialogOk"
	yes.text = ok_label
	_profile_button(yes, 240)
	var go := func(_t = ""):
		dim.queue_free()
		ok.call(edit.text if edit else "")
	yes.pressed.connect(go)
	if edit:
		edit.text_submitted.connect(go)
		edit.grab_focus.call_deferred()
		edit.select_all.call_deferred()
	row.add_child(yes)
