class_name OptionsMenu
extends Control
## Options (EX-128): a large, readable window over a dimmed screen. Three cards: Son (music source as a
## segmented choice, four volume sliders with their value), Affichage (fullscreen, damage numbers),
## Effets visuels (filtre rétro : aucun, CRT ou VHS — EX-261 —, particules d'ambiance, vignettage). Toggles are switches, sliders are thick
## pills with a round grabber. Esc or "Fermer" closes it; every change is saved.

const W := 1500.0


static func open(parent: Control) -> OptionsMenu:
	var m := OptionsMenu.new()
	m.process_mode = Node.PROCESS_MODE_ALWAYS
	parent.add_child(m)
	return m


func _ready() -> void:
	theme = UITheme.get_theme()
	z_index = 200
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	var dim := ColorRect.new()
	dim.color = Color(0.03, 0.02, 0.01, 0.62)
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(dim)

	var panel := PanelContainer.new()
	var psb := UITheme.panel_box()
	psb.set_content_margin_all(36)
	psb.set_corner_radius_all(26)
	panel.add_theme_stylebox_override("panel", psb)
	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(center)
	center.add_child(panel)
	var v := VBoxContainer.new()
	v.custom_minimum_size.x = W
	v.add_theme_constant_override("separation", 26)
	panel.add_child(v)

	var head := HBoxContainer.new()
	v.add_child(head)
	head.add_theme_constant_override("separation", 18)
	head.add_child(UITheme.disc("gear", 72, UITheme.accent("options")))
	var t := UITheme.heading(I18n.t("Options"), 60, UITheme.TEXT)
	t.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(t)
	psb.border_color = UITheme.accent("options")
	var close_x := Button.new()
	close_x.text = "✕"
	close_x.custom_minimum_size = Vector2(76, 76)
	close_x.add_theme_font_size_override("font_size", 34)
	close_x.pressed.connect(_close)
	head.add_child(close_x)

	# the cards scroll when they do not fit the screen (more options, larger touch controls: EX-281, EX-283)
	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	v.add_child(scroll)
	_scroll = scroll
	var cols := HBoxContainer.new()
	cols.add_theme_constant_override("separation", 26)
	cols.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(cols)

	var left := VBoxContainer.new()
	left.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	left.add_theme_constant_override("separation", 26)
	cols.add_child(left)
	# --- sound
	var sound := _card(left, I18n.t("Son"), "♪")
	sound.add_child(UITheme.label(I18n.t("Musiques"), 26, UITheme.MUTED))
	var seg := HBoxContainer.new()
	seg.add_theme_constant_override("separation", 10)
	sound.add_child(seg)
	var seg_buttons: Array = []
	for m in [["client", I18n.t("Client Dofus Rétro")], ["hd", I18n.t("HD (collection CD)")]]:
		var b := Button.new()
		b.text = m[1]
		b.custom_minimum_size = Vector2(0, 74)
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.add_theme_font_size_override("font_size", 26)
		if Settings.music_mode == m[0]:
			UITheme.primary(b)
		var mode: String = m[0]
		b.pressed.connect(func():
			Settings.set_music_mode(mode)
			for o in seg_buttons:
				(o as Button).theme_type_variation = "PrimaryButton" if o == b else "")
		seg.add_child(b)
		seg_buttons.append(b)
	for bus in [["Master", I18n.t("Volume général")], ["Music", I18n.t("Musique")], ["SFX", I18n.t("Effets sonores")], ["UI", I18n.t("Interface")]]:
		sound.add_child(_slider_row(bus[0], bus[1]))
	_build_save_card(left)
	_build_version_card(left)

	var right := VBoxContainer.new()
	right.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	right.add_theme_constant_override("separation", 26)
	cols.add_child(right)
	# --- display
	var disp := _card(right, I18n.t("Affichage"), "▣")
	if not UITheme.is_touch():
		disp.add_child(_cursor_row())
	disp.add_child(_language_row())
	if not OS.has_feature("mobile"):  # the Android version is always full screen
		disp.add_child(_switch_row(I18n.t("Plein écran"), "" if UITheme.is_touch() else I18n.t("touche F11"), Settings.fullscreen, func(on): Settings.set_fullscreen(on)))
	disp.add_child(_switch_row(I18n.t("Afficher les dégâts"), "", Settings.show_damage_numbers, func(on): Settings.set_damage_numbers(on)))
	disp.add_child(_switch_row(I18n.t("Animations réduites"), I18n.t("fenêtres, annonces et cartes sans entrées animées"), Settings.reduce_motion, func(on): Settings.reduce_motion = on; Settings.request_save()))
	disp.add_child(_switch_row(I18n.t("Mode daltonien"), I18n.t("éléments, zones et jauges en couleurs distinctes"), Settings.colorblind, func(on): Settings.set_colorblind(on)))
	_build_performance_card(right)
	# --- visual effects (EX-114, EX-117, EX-127)
	var fx := _card(right, I18n.t("Effets visuels"), "✦")
	var frow := HBoxContainer.new()
	frow.add_theme_constant_override("separation", 14)
	var fl := UITheme.label(I18n.t("Filtre rétro"), 27, UITheme.TEXT)
	fl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	frow.add_child(fl)
	var pick := OptionButton.new()
	for i in ScreenFx.FILTERS.size():
		pick.add_item(ScreenFx.FILTERS[i], i)
	pick.selected = Settings.retro_filter
	pick.custom_minimum_size = Vector2(340, 60)
	pick.add_theme_font_size_override("font_size", 24)
	pick.get_popup().add_theme_font_size_override("font_size", 26)
	pick.item_selected.connect(func(i): Settings.set_retro_filter(i))
	frow.add_child(pick)
	fx.add_child(frow)
	fx.add_child(_segment_row(I18n.t("Tremblements de l'écran"), I18n.t("impacts, boss, éléments de la carte"),
		[[0, I18n.t("Aucun")], [1, I18n.t("Réduits")], [2, I18n.t("Normaux")]], Settings.screen_shake, func(v): Settings.set_screen_shake(v)))
	for e in [["ambient", I18n.t("Particules d'ambiance"), ""], ["vignette", I18n.t("Vignettage"), ""]]:
		var key: String = e[0]
		fx.add_child(_switch_row(e[1], e[2], bool(Settings.screen_fx.get(key, false)), func(on): Settings.set_screen_fx(key, on)))

	var foot := HBoxContainer.new()
	foot.add_theme_constant_override("separation", 18)
	v.add_child(foot)
	_build_code(foot)
	var gap := Control.new()
	gap.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	foot.add_child(gap)
	var close := UITheme.primary(Button.new())
	close.text = I18n.t("Fermer")
	close.custom_minimum_size = Vector2(320, 84)
	close.add_theme_font_size_override("font_size", 32)
	close.pressed.connect(_close)
	foot.add_child(close)

	(func():
		_fit_scroll(panel)
		panel.pivot_offset = panel.size / 2.0
		panel.scale = Vector2.ONE * 0.94
		panel.modulate.a = 0.0
		var tw := panel.create_tween().set_parallel(true)
		tw.tween_property(panel, "scale", Vector2.ONE, 0.2).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
		tw.tween_property(panel, "modulate:a", 1.0, 0.14)).call_deferred()


var _scroll: ScrollContainer


## The scrolling part takes the height its cards need, up to what the screen leaves around the title and the foot.
func _fit_scroll(panel: Control) -> void:
	var cards := _scroll.get_child(0) as Control
	var free := get_viewport_rect().size.y - (panel.size.y - _scroll.size.y) - 60.0
	_scroll.custom_minimum_size.y = minf(cards.get_combined_minimum_size().y, maxf(free, 300.0))


## Performance (EX-281, D103): the resolution the game is drawn at, the quality of the effects, a frame-rate cap.
## Each setting acts at once (no restart) and is really lighter: fewer pixels drawn, fewer effects, fewer frames.
func _build_performance_card(parent: Control) -> void:
	var card := _card(parent, I18n.t("Performances"), "✦")
	var res_items: Array = []
	for h in Settings.resolutions():
		res_items.append([h, "4K" if h == 2160 else "%dp" % h])
	card.add_child(_segment_row(I18n.t("Résolution"), I18n.t("plus basse : plus fluide, moins nette"), res_items,
		Settings.resolution, func(v): Settings.set_resolution(v)))
	var q_items: Array = []
	for i in Settings.QUALITIES.size():
		q_items.append([i, I18n.t(Settings.QUALITIES[i])])
	card.add_child(_segment_row(I18n.t("Qualité des effets"), I18n.t("Basse : sans particules d'ambiance, vignettage ni animaux"), q_items,
		Settings.quality, func(v): Settings.set_quality(v)))
	var f_items: Array = []
	for c in Settings.FPS_CAPS:
		f_items.append([c, I18n.t("Max") if c == 0 else str(c)])
	card.add_child(_segment_row(I18n.t("Images par seconde"), I18n.t("30 : économise la batterie"), f_items,
		Settings.fps_cap, func(v): Settings.set_fps_cap(v)))


## A label and a row of buttons, one per choice, the current one lit (easier to hit than a list, on a phone too).
## The mouse pointer (EX-330): the four hands and the arrow, each shown as it looks; applied at once.
func _cursor_row() -> Control:
	var box := VBoxContainer.new()
	box.name = "CursorRow"
	box.add_theme_constant_override("separation", 8)
	box.add_child(UITheme.label(I18n.t("Curseur"), 27, UITheme.TEXT))
	var seg := HBoxContainer.new()
	seg.add_theme_constant_override("separation", 8)
	box.add_child(seg)
	var names := {"tofu": I18n.t("Tofu"), "gant": I18n.t("Aventurier"), "or": I18n.t("Doré"), "iop": I18n.t("Iop"), "fleche": I18n.t("Flèche")}
	var buttons: Array = []
	for key in Settings.CURSORS:
		var b := Button.new()
		b.name = "Cursor_" + key
		b.tooltip_text = String(names[key])
		b.custom_minimum_size = Vector2(0, 76)
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var path := "res://assets/gen/ui/cursor/%s_48.png" % ("arrow" if key == "fleche" else key + "_arrow")
		if ResourceLoader.exists(path):
			b.icon = load(path)
			b.expand_icon = false
			b.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
		else:
			b.text = String(names[key])
		if key == Settings.cursor:
			UITheme.primary(b)
		var value: String = key
		b.pressed.connect(func():
			Settings.set_cursor(value)
			for o in buttons:
				(o as Button).theme_type_variation = "PrimaryButton" if o == b else "")
		seg.add_child(b)
		buttons.append(b)
	# its size (EX-342): applied at once, the pointer shows it
	var size_row := _segment_row(I18n.t("Taille du curseur"), "",
		[[0, I18n.t("Petit")], [1, I18n.t("Normal")], [2, I18n.t("Grand")], [3, I18n.t("Très grand")], [4, I18n.t("Énorme")]],
		Settings.cursor_size, func(v): Settings.set_cursor_size(int(v)))
	size_row.name = "CursorSizeRow"
	box.add_child(size_row)
	return box


func _segment_row(label: String, hint: String, items: Array, current: Variant, changed: Callable) -> Control:
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 8)
	var tv := VBoxContainer.new()
	tv.add_theme_constant_override("separation", -4)
	tv.add_child(UITheme.label(label, 27, UITheme.TEXT))
	if hint != "":
		tv.add_child(UITheme.label(hint, 19, UITheme.MUTED))
	box.add_child(tv)
	var seg := HBoxContainer.new()
	seg.add_theme_constant_override("separation", 8)
	box.add_child(seg)
	var buttons: Array = []
	for it in items:
		var b := Button.new()
		b.text = String(it[1])
		b.custom_minimum_size = Vector2(0, 64)
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.add_theme_font_size_override("font_size", 25)
		if it[0] == current:
			UITheme.primary(b)
		var value: Variant = it[0]
		b.pressed.connect(func():
			changed.call(value)
			for o in buttons:
				(o as Button).theme_type_variation = "PrimaryButton" if o == b else "")
		seg.add_child(b)
		buttons.append(b)
	return box


## Language (EX-278): French, English, Spanish, German, Portuguese, each written in its own language. Changed from
## the main menu only (a battle keeps the language it was started in): the menu is rebuilt in the new language and
## the options open again over it.
func _language_row() -> HBoxContainer:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 14)
	var l := UITheme.label(I18n.t("Langue"), 27, UITheme.TEXT)
	l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(l)
	var pick := OptionButton.new()
	pick.name = "LanguagePick"
	pick.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED  # each language keeps its own name
	pick.get_popup().auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	for i in I18n.ORDER.size():
		pick.add_item(I18n.LANGUAGES[I18n.ORDER[i]], i)
	pick.selected = I18n.ORDER.find(I18n.lang)
	pick.custom_minimum_size = Vector2(340, 60)
	pick.add_theme_font_size_override("font_size", 24)
	pick.get_popup().add_theme_font_size_override("font_size", 26)
	var in_menu := get_parent() != null and get_parent().has_method("_rebuild_pages")
	pick.disabled = not in_menu
	if not in_menu:
		pick.tooltip_text = I18n.t("Depuis le menu principal")
	pick.item_selected.connect(func(i):
		I18n.set_language(I18n.ORDER[i])
		Game.menu_request = "options"
		Game.reload_scene.call_deferred())
	row.add_child(pick)
	return row


## Code field (EX-262): GODMODE unlocks everything; once on, a button turns it off again.
var _code_edit: LineEdit
var _code_note: Label


func _build_code(parent: Control) -> void:
	var box := HBoxContainer.new()
	box.add_theme_constant_override("separation", 12)
	parent.add_child(box)
	box.add_child(UITheme.heading(UITheme.ICON["lock"], 34, UITheme.accent("options")))
	_code_edit = LineEdit.new()
	_code_edit.name = "CodeEdit"
	_code_edit.placeholder_text = I18n.t("Code")
	_code_edit.custom_minimum_size = Vector2(300, 70)
	_code_edit.add_theme_font_size_override("font_size", 28)
	_code_edit.max_length = 24
	_code_edit.text_submitted.connect(func(_t): _submit_code())
	box.add_child(_code_edit)
	var ok := UITheme.tint_button(Button.new(), UITheme.accent("options"))
	ok.name = "CodeOk"
	ok.text = I18n.t("Valider")
	ok.custom_minimum_size = Vector2(170, 70)
	ok.add_theme_font_size_override("font_size", 26)
	ok.pressed.connect(_submit_code)
	box.add_child(ok)
	var col := VBoxContainer.new()
	col.alignment = BoxContainer.ALIGNMENT_CENTER
	col.add_theme_constant_override("separation", 2)
	box.add_child(col)
	_code_note = UITheme.label("", 22, UITheme.MUTED)
	_code_note.name = "CodeNote"
	col.add_child(_code_note)
	var off := UITheme.tint_button(Button.new(), UITheme.RED)
	off.name = "GodOff"
	off.text = I18n.t("Revenir à la progression normale")
	off.add_theme_font_size_override("font_size", 20)
	off.pressed.connect(func():
		Save.set_godmode(false)
		_show_code_state())
	col.add_child(off)
	_show_code_state()


func _show_code_state() -> void:
	var on := Save.godmode()
	_code_note.text = I18n.t("%s  Mode Dieu : tout est débloqué") % UITheme.ICON["check"] if on else I18n.t("Un code ?")
	_code_note.add_theme_color_override("font_color", UITheme.GREEN if on else UITheme.MUTED)
	(_code_note.get_parent().get_node("GodOff") as Button).visible = on


func _submit_code() -> void:
	var t := _code_edit.text
	if t.strip_edges() == "":
		return
	var reached := Save.apply_campaign_code(t)
	if reached != "":
		# a campaign code (EX-275): the campaign is back to that map
		_code_edit.text = ""
		_code_note.text = I18n.t("%s  Campagne rétablie jusqu'à : %s") % [UITheme.ICON["check"], DB.map_name(reached)]
		_code_note.add_theme_color_override("font_color", UITheme.GREEN)
		Audio.event("streak")
		Juice.bounce(_code_note, 0.25, 0.4)
	elif Save.try_code(t) or (Save.godmode() and t.strip_edges().to_upper() == Save.GOD_CODE):
		_code_edit.text = ""
		_show_code_state()
		Audio.event("streak")
		Juice.bounce(_code_note, 0.25, 0.4)
	else:
		_code_note.text = I18n.t("Code inconnu")
		_code_note.add_theme_color_override("font_color", UITheme.RED)
		_code_edit.select_all()
		var x := _code_edit.position.x
		var tw := _code_edit.create_tween()
		for i in 3:
			tw.tween_property(_code_edit, "position:x", x + 10, 0.04)
			tw.tween_property(_code_edit, "position:x", x - 10, 0.04)
		tw.tween_property(_code_edit, "position:x", x, 0.04)


## Save card (EX-274): export the whole progress (a file on PC and Android, a download + the clipboard in the
## browser), import it back (a file, or the text pasted).
var _save_note: Label
var _js_cb: Variant  ## keeps the browser's file-picker callback alive


## Version (EX-406): the one installed, and a look for a newer one at any time; the Tofu's letter then offers to
## install it (Windows: download, install and restart by itself).
func _build_version_card(parent: Control) -> void:
	var card := _card(parent, I18n.t("Version"), "✦")
	# the game's icon beside the version (EX-427): the same as on the desktop, the phone and the browser tab
	var vrow := HBoxContainer.new()
	vrow.add_theme_constant_override("separation", 16)
	card.add_child(vrow)
	if ResourceLoader.exists("res://assets/brand/icon_192.png"):
		vrow.add_child(UITheme.icon_rect(load("res://assets/brand/icon_192.png"), 72))
	var vl := UITheme.label(I18n.t("Bêta %s installée") % UpdateCheck.current_version(), 24, UITheme.TEXT)
	vl.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	vrow.add_child(vl)
	# the licence of the game's own code (EX-429, D145); Ankama's assets are not covered (main menu's credit line)
	var lic := UITheme.label(I18n.t("Logiciel libre : le code du jeu est sous licence GPL-3.0. Sources : github.com/BigFatDeuce/retro-defenders-game"), 18, UITheme.MUTED)
	lic.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	card.add_child(lic)
	if not UpdateCheck.can_check():
		card.add_child(UITheme.label(I18n.t("Le jeu en ligne est toujours à la dernière version."), 20, UITheme.MUTED))
		return
	var btn := UITheme.tint_button(Button.new(), UITheme.ORANGE)
	btn.name = "CheckUpdate"
	btn.text = I18n.t("Rechercher une mise à jour")
	btn.custom_minimum_size = Vector2(0, 70)
	btn.add_theme_font_size_override("font_size", 26)
	btn.pressed.connect(func():
		var uc := UpdateCheck.new()
		uc.manual = true
		add_child(uc))
	card.add_child(btn)


func _build_save_card(parent: Control) -> void:
	var card := _card(parent, I18n.t("Sauvegarde"), "⤓")
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 14)
	card.add_child(row)
	for b in [[I18n.t("Exporter"), "SaveExport", _export_save], [I18n.t("Importer"), "SaveImport", _open_import]]:
		var btn := UITheme.tint_button(Button.new(), UITheme.accent("options"))
		btn.name = b[1]
		btn.text = b[0]
		btn.custom_minimum_size = Vector2(0, 70)
		btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		btn.add_theme_font_size_override("font_size", 26)
		btn.pressed.connect(b[2])
		row.add_child(btn)
	_save_note = UITheme.label(I18n.t("Ta progression dans un fichier, pour la garder ou la reprendre ailleurs."), 20, UITheme.MUTED)
	_save_note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_save_note.custom_minimum_size.x = 400
	card.add_child(_save_note)


func _note(text: String, col: Color) -> void:
	_save_note.text = text
	_save_note.add_theme_color_override("font_color", col)
	Juice.bounce(_save_note, 0.15, 0.3)


const SAVE_FILE := "retro-defenders.rdsave"


func _export_save() -> void:
	var text := Save.export_text()
	if OS.has_feature("web"):
		JavaScriptBridge.download_buffer(text.to_utf8_buffer(), SAVE_FILE, "text/plain")
		DisplayServer.clipboard_set(text)
		_note(I18n.t("Fichier téléchargé (et copié dans le presse-papiers)."), UITheme.GREEN)
	elif DisplayServer.has_feature(DisplayServer.FEATURE_NATIVE_DIALOG_FILE):
		DisplayServer.file_dialog_show(I18n.t("Exporter la sauvegarde"), OS.get_system_dir(OS.SYSTEM_DIR_DOCUMENTS), SAVE_FILE, false,
			DisplayServer.FILE_DIALOG_MODE_SAVE_FILE, PackedStringArray(["*.rdsave ; Retro Defenders"]),
			func(ok: bool, paths: PackedStringArray, _f: int):
				if ok and not paths.is_empty():
					_write_export(paths[0], text))
	else:
		_write_export(OS.get_system_dir(OS.SYSTEM_DIR_DOCUMENTS).path_join(SAVE_FILE), text)


func _write_export(path: String, text: String) -> void:
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		DisplayServer.clipboard_set(text)
		_note(I18n.t("Écriture impossible : la sauvegarde est copiée dans le presse-papiers."), UITheme.RED)
		return
	f.store_string(text)
	f.close()
	_note(I18n.t("Sauvegarde exportée : %s") % path.get_file(), UITheme.GREEN)


## Import window: paste the text, or pick the file; the current progress is replaced (a copy is kept).
func _open_import() -> void:
	var dim := ColorRect.new()
	dim.name = "ImportWindow"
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
	psb.border_color = UITheme.accent("options")
	panel.add_theme_stylebox_override("panel", psb)
	center.add_child(panel)
	var v := VBoxContainer.new()
	v.custom_minimum_size.x = 1100
	v.add_theme_constant_override("separation", 18)
	panel.add_child(v)
	v.add_child(UITheme.heading(I18n.t("Importer une sauvegarde"), 40, UITheme.GOLD))
	var warn := UITheme.label(I18n.t("Elle remplace ta progression actuelle (une copie de celle-ci est gardée). Colle le texte exporté ou choisis le fichier."), 22, UITheme.MUTED)
	warn.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	v.add_child(warn)
	var te := TextEdit.new()
	te.name = "ImportText"
	te.custom_minimum_size = Vector2(0, 200)
	te.wrap_mode = TextEdit.LINE_WRAPPING_BOUNDARY
	te.placeholder_text = Save.EXPORT_TAG + "…"
	te.add_theme_font_size_override("font_size", 20)
	v.add_child(te)
	var err := UITheme.label("", 22, UITheme.RED)
	err.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	v.add_child(err)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 14)
	v.add_child(row)
	var apply := func(text: String):
		var why := Save.import_text(text)
		if why != "":
			err.text = I18n.t("Import refusé : %s.") % why
			return
		dim.queue_free()
		_show_code_state()
		_note(I18n.t("%s  Sauvegarde importée.") % UITheme.ICON["check"], UITheme.GREEN)
		Audio.event("streak")
	var pick := UITheme.tint_button(Button.new(), UITheme.accent("options"))
	pick.text = I18n.t("Choisir un fichier…")
	pick.custom_minimum_size = Vector2(0, 66)
	pick.add_theme_font_size_override("font_size", 24)
	pick.pressed.connect(func(): _pick_file(func(t: String):
		te.text = t
		apply.call(t)))
	row.add_child(pick)
	var gap := Control.new()
	gap.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(gap)
	var cancel := Button.new()
	cancel.text = I18n.t("Annuler")
	cancel.custom_minimum_size = Vector2(200, 66)
	cancel.add_theme_font_size_override("font_size", 24)
	cancel.pressed.connect(dim.queue_free)
	row.add_child(cancel)
	var ok := UITheme.primary(Button.new())
	ok.name = "ImportOk"
	ok.text = I18n.t("Importer")
	ok.custom_minimum_size = Vector2(240, 66)
	ok.add_theme_font_size_override("font_size", 26)
	ok.pressed.connect(func(): apply.call(te.text))
	row.add_child(ok)


const _JS_PICK := "(function(){var i=document.createElement('input');i.type='file';i.accept='.rdsave,.json,.txt';" \
	+ "i.onchange=function(){var f=i.files[0];if(f){f.text().then(function(t){window.rdImportCb(t);});}};i.click();})()"


func _pick_file(done: Callable) -> void:
	if OS.has_feature("web"):
		_js_cb = JavaScriptBridge.create_callback(func(args: Array): done.call(String(args[0])))
		JavaScriptBridge.get_interface("window").rdImportCb = _js_cb
		JavaScriptBridge.eval(_JS_PICK, true)
	elif DisplayServer.has_feature(DisplayServer.FEATURE_NATIVE_DIALOG_FILE):
		DisplayServer.file_dialog_show(I18n.t("Importer une sauvegarde"), OS.get_system_dir(OS.SYSTEM_DIR_DOCUMENTS), "", false,
			DisplayServer.FILE_DIALOG_MODE_OPEN_FILE, PackedStringArray(["*.rdsave, *.json ; Retro Defenders"]),
			func(ok: bool, paths: PackedStringArray, _f: int):
				if ok and not paths.is_empty():
					done.call(FileAccess.get_file_as_string(paths[0])))


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel"):
		_close()
		get_viewport().set_input_as_handled()


func _close() -> void:
	Settings.save()
	queue_free()


func _card(parent: Control, title: String, glyph: String) -> VBoxContainer:
	var card := PanelContainer.new()
	var sb := UITheme.card_box()
	sb.set_content_margin_all(28)
	sb.set_corner_radius_all(20)
	card.add_theme_stylebox_override("panel", sb)
	card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	parent.add_child(card)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 18)
	card.add_child(v)
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 14)
	v.add_child(h)
	h.add_child(UITheme.heading(glyph, 34, UITheme.accent("options")))
	h.add_child(UITheme.heading(title, 36, UITheme.GOLD))
	return v


func _slider_row(bus: String, label: String) -> Control:
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 4)
	var top := HBoxContainer.new()
	v.add_child(top)
	var l := UITheme.label(label, 27, UITheme.TEXT)
	l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top.add_child(l)
	var val := UITheme.label("", 26, UITheme.GOLD)
	val.add_theme_font_override("font", UITheme.font(true))
	top.add_child(val)
	var s := HSlider.new()
	s.min_value = 0.0
	s.max_value = 1.0
	s.step = 0.01
	s.value = Settings.volume[bus]
	s.custom_minimum_size = Vector2(0, 64 if UITheme.is_touch() else 46)
	_style_slider(s)
	val.text = "%d %%" % roundi(s.value * 100.0)
	# only the bus volume changes: the music keeps playing; saved once the slider settles
	s.value_changed.connect(func(x):
		Settings.set_volume(bus, x)
		val.text = "%d %%" % roundi(x * 100.0))
	v.add_child(s)
	return v


func _switch_row(label: String, hint: String, on: bool, changed: Callable) -> Control:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 14)
	var tv := VBoxContainer.new()
	tv.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	tv.add_theme_constant_override("separation", -4)
	row.add_child(tv)
	tv.add_child(UITheme.label(label, 27, UITheme.TEXT))
	if hint != "":
		tv.add_child(UITheme.label(hint, 19, UITheme.MUTED))
	var sw := ToggleSwitch.new()
	sw.button_pressed = on
	sw.toggled.connect(changed)
	row.add_child(sw)
	return row


static var _grab: Texture2D


## Thick rounded track, orange filled part, round cream grabber.
static func _style_slider(s: HSlider) -> void:
	var track := StyleBoxFlat.new()
	track.bg_color = Color(0.08, 0.06, 0.04, 0.9)
	track.border_color = Color(UITheme.RIM, 0.7)
	track.set_border_width_all(2)
	track.set_corner_radius_all(12)
	track.content_margin_top = 10
	track.content_margin_bottom = 10
	var fill := StyleBoxFlat.new()
	fill.bg_color = UITheme.ORANGE
	fill.set_corner_radius_all(12)
	fill.content_margin_top = 10
	fill.content_margin_bottom = 10
	var fill_hi: StyleBoxFlat = fill.duplicate()
	fill_hi.bg_color = UITheme.ORANGE.lightened(0.15)
	s.add_theme_stylebox_override("slider", track)
	s.add_theme_stylebox_override("grabber_area", fill)
	s.add_theme_stylebox_override("grabber_area_highlight", fill_hi)
	if _grab == null:
		var n := 40
		var img := Image.create(n, n, false, Image.FORMAT_RGBA8)
		for y in n:
			for x in n:
				var d := Vector2(x + 0.5 - n / 2.0, y + 0.5 - n / 2.0).length()
				var a := clampf(n / 2.0 - 1.0 - d, 0.0, 1.0)
				var rim := clampf(d - (n / 2.0 - 5.0), 0.0, 1.0)
				var c := Color("fff3d6").lerp(UITheme.RIM, rim)
				img.set_pixel(x, y, Color(c, a))
		_grab = ImageTexture.create_from_image(img)
	s.add_theme_icon_override("grabber", _grab)
	s.add_theme_icon_override("grabber_highlight", _grab)
