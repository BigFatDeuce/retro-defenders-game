class_name TeamSelect
extends Control
## Battle preparation: the player picks the four classes (Game.TEAM_SIZE) that may be built on the map.
## Left: the twelve class tiles; right: the focused class (animated outfit + sheet); bottom: the map card,
## the four team slots and the launch button. The team is remembered in Save.data["last_team"].

signal back_requested
signal abandoned  ## the battle left on pause was given up: the screen must be rebuilt, free to choose again

## A battle of this map waits on pause, or an Ultimate run has begun: the team and the hero are those of that
## battle and cannot be changed (EX-255). Giving the battle up is the only way to choose again.
var _locked := false
var _paused: Dictionary = {}

var map_id := ""
var _map: Dictionary = {}
var _allowed: Array = []
var _team: Array = []
var _focus := ""
var _tiles: Dictionary = {}       ## class key -> Button
var _slots: Array = []            ## team slot buttons
var _detail: VBoxContainer
var _detail_holder: Control
var _launch: Button
var _count: Label


func _init(p_map_id: String) -> void:
	map_id = p_map_id


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_map = DB.load_map(map_id)
	_allowed = Save.allowed_classes(_map)
	var ultimate := map_id == Ultimate.MAP_ID
	Game.locked_team_size = 0
	_paused = Save.paused_battle("ultimate" if ultimate else "campaign")
	if not ultimate and String(_paused.get("map", "")) != map_id:
		_paused = {}
	if not _paused.is_empty():
		_locked = true
		Game.team = (_paused.get("team", []) as Array).duplicate()
		Game.hero_id = String(_paused.get("hero", Game.hero_id))
		Game.challenge = String(_paused.get("challenge", ""))
	elif ultimate and Ultimate.team_locked():
		_locked = true
		Game.team = (Ultimate.run["team"] as Array).duplicate()
		Game.hero_id = String(Ultimate.run.get("hero", Game.hero_id))
		Game.challenge = String(Ultimate.run.get("challenge", ""))
	if _locked:
		Game.locked_team_size = Game.team.size()
	_team = Game.available_classes(_map)  # last team (or a default one), ready to tweak
	_team = _team.filter(func(k): return _allowed.has(k)).slice(0, Game.team_size())
	var tint: Color = UITheme.accent("ultime" if ultimate else "equipe")

	# a short view (phone, EX-285): thinner margins, the class grid scrolls, the difficulty goes up into the header
	var compact := get_viewport().get_visible_rect().size.y < 1200.0
	var panel := PanelContainer.new()
	add_child(panel)
	panel.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	panel.offset_left = 40 if compact else 90
	panel.offset_right = -panel.offset_left
	panel.offset_top = 16 if compact else 60
	panel.offset_bottom = -16 if compact else -90
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 18)
	panel.add_child(col)

	# header: back, title, team counter
	var bar := PanelContainer.new()
	bar.add_theme_stylebox_override("panel", UITheme.title_bar_box(tint))
	col.add_child(bar)
	var head := HBoxContainer.new()
	head.custom_minimum_size.y = 96  # room for the title and its subtitle inside the band's rims (EX-351)
	bar.add_child(head)
	var back := Button.new()
	back.text = I18n.t("◀  Retour")
	back.custom_minimum_size = Vector2(200, 64)
	back.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	back.pressed.connect(func(): back_requested.emit())
	UITheme.header_button(back)
	head.add_child(back)
	var tv := VBoxContainer.new()
	tv.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	tv.add_theme_constant_override("separation", 2)
	tv.alignment = BoxContainer.ALIGNMENT_CENTER  # title and subtitle as one block, centred in the band (EX-351)
	head.add_child(tv)
	var title := UITheme.heading(I18n.t("Préparation — %s") % String(_map.get("name", map_id)), 44, Color.WHITE)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	tv.add_child(title)
	UITheme.decorate_title_bar(bar, tint, title)
	var sub := UITheme.label(I18n.t("Choisis les %d classes qui défendront cette carte") % Game.team_size(), 21, Color(1, 1, 1, 0.8))
	if _locked:
		sub.text = I18n.t("%s  Partie en cours : l'équipe et le héros ne peuvent plus changer") % UITheme.ICON["lock"]
		if map_id == Ultimate.MAP_ID and Ultimate.is_daily_run():
			sub.text = I18n.t("%s  Défi du jour : héros, équipe et mode Dément imposés") % UITheme.ICON["lock"]
		sub.add_theme_color_override("font_color", UITheme.BRIGHT_GOLD)
	sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	tv.add_child(sub)
	var chal := _challenge_row()
	if compact:
		chal.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		head.add_child(chal)
	else:
		var spacer := Control.new()
		spacer.custom_minimum_size.x = 200
		head.add_child(spacer)

	# body: class grid | focused class
	var body := HBoxContainer.new()
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.add_theme_constant_override("separation", 26)
	col.add_child(body)
	var grid := GridContainer.new()
	grid.columns = 4
	grid.add_theme_constant_override("h_separation", 14)
	grid.add_theme_constant_override("v_separation", 14)
	grid.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	if compact:
		var gs := ScrollContainer.new()
		gs.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
		gs.size_flags_vertical = Control.SIZE_EXPAND_FILL
		gs.custom_minimum_size.y = 200
		gs.add_child(grid)
		body.add_child(gs)
	else:
		body.add_child(grid)
	for key in DB.class_order:
		grid.add_child(_class_tile(key))
	# the sheet of the focused class lives in a plain Control: whatever it holds, its size never reaches the page,
	# so hovering a class with longer texts cannot resize the screen (EX-271)
	_detail_holder = Control.new()
	_detail_holder.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_detail_holder.clip_contents = true
	body.add_child(_detail_holder)
	var detail_card := PanelContainer.new()
	detail_card.add_theme_stylebox_override("panel", UITheme.card_box())
	_detail_holder.add_child(detail_card)
	_detail_holder.resized.connect(_fit_detail)
	_detail = VBoxContainer.new()
	detail_card.add_child(_detail)
	# a class dragged from a team slot and dropped back on the grid leaves the team
	grid.set_drag_forwarding(Callable(), _can_drop_on_grid, _drop_on_grid)

	# footer: map card | team slots | launch
	var foot := HBoxContainer.new()
	foot.add_theme_constant_override("separation", 26)
	col.add_child(foot)
	if get_viewport().get_visible_rect().size.x >= 2400.0:
		foot.add_child(_map_card())  # a narrow view (phone) keeps the map's name in the title only
	var team_box := VBoxContainer.new()
	team_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	team_box.alignment = BoxContainer.ALIGNMENT_CENTER
	foot.add_child(team_box)
	_count = UITheme.label("", 20, UITheme.MUTED)
	_count.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	team_box.add_child(_count)
	var slots := HBoxContainer.new()
	slots.alignment = BoxContainer.ALIGNMENT_CENTER
	slots.add_theme_constant_override("separation", 18)
	team_box.add_child(slots)
	for i in Game.TEAM_SIZE:
		var s := _team_slot(i)
		slots.add_child(s)
		_slots.append(s)
	foot.add_child(_hero_card())
	var right := VBoxContainer.new()
	right.alignment = BoxContainer.ALIGNMENT_CENTER
	right.add_theme_constant_override("separation", 12)
	foot.add_child(right)
	if not compact:
		right.add_child(chal)
	var rnd := Button.new()
	rnd.text = I18n.t("Équipe aléatoire")
	rnd.custom_minimum_size = Vector2(380, 60)
	rnd.pressed.connect(_random_team)
	right.add_child(rnd)
	if _locked:
		rnd.visible = false
		for cb in chal.get_children():  # the run's mode stays lit, the others are out of reach (EX-372)
			(cb as Button).disabled = not (cb as Button).has_meta("chosen")
		var drop := UITheme.tint_button(Button.new(), UITheme.RED)
		drop.text = I18n.t("Abandonner cette partie") if not ultimate else "Abandonner la course"
		drop.custom_minimum_size = Vector2(380, 60)
		drop.tooltip_text = I18n.t("La partie en cours est perdue ; vous pourrez alors composer une autre équipe.")
		drop.pressed.connect(func():
			if ultimate:
				UITheme.confirm_abandon_run(self, func():
					Ultimate.abandon_run()
					back_requested.emit())
			else:
				Save.clear_paused("campaign")
				abandoned.emit())
		right.add_child(drop)
	_launch = UITheme.primary(Button.new())
	_launch.text = I18n.t("Lancer la bataille  ▶")
	if _locked and not _paused.is_empty():
		_launch.text = I18n.t("Reprendre — vague %d  ▶") % (int(_paused.get("wave", 0)) + 1)
	elif _locked:
		_launch.text = I18n.t("Continuer — étape %d  ▶") % int(Ultimate.run.get("stage", 1))
	_launch.custom_minimum_size = Vector2(380, 92)
	_launch.add_theme_font_size_override("font_size", 32)
	_launch.pressed.connect(_start)
	right.add_child(_launch)

	_focus_class(_team[0] if not _team.is_empty() else String(_allowed[0]))
	_refresh()
	if OS.get_cmdline_user_args().has("--teamcheck"):
		_team_check.call_deferred()


## Development (--teamcheck): every class's sheet fits its frame and the page keeps its size (EX-271).
func _team_check() -> void:
	for i in 3:
		await get_tree().process_frame
	var page: Vector2 = (get_child(0) as Control).size
	var bad := 0
	for key in DB.class_order:
		_fill_detail(key)
		for _f in 6:
			await get_tree().process_frame
		var need := (_detail.get_parent() as Control).get_combined_minimum_size() * (_detail.get_parent() as Control).scale
		var room := _detail_holder.size
		var ok := need.x <= room.x + 1.0 and need.y <= room.y + 1.0 and (get_child(0) as Control).size == page
		bad += 0 if ok else 1
		var parts := []
		for ch in (_detail.get_child(2) as Control).get_children():
			parts.append(int((ch as Control).get_combined_minimum_size().x))
		print("[teamcheck] %s %s fiche %s / cadre %s  échelle %.2f  évolution %s" % ["PASS" if ok else "FAIL", key, need, room, (_detail.get_parent() as Control).scale.x, parts])
	print("[teamcheck] RESULT %s" % ("PASS" if bad == 0 else "FAIL"))

# ------------------------------------------------------------------ class tiles
func _class_tile(key: String) -> Button:
	var c: Dictionary = DB.classes[key]
	var ok := _allowed.has(key)
	var b := Button.new()
	b.focus_mode = Control.FOCUS_NONE
	b.toggle_mode = false
	b.custom_minimum_size = Vector2(196, 214)
	b.disabled = not ok
	b.tooltip_text = "" if ok else "Indisponible sur cette carte"
	var col: Color = UITheme.ELEMENT_COLORS.get(String(c.get("element", "neutre")), UITheme.GOLD)
	b.set_meta("accent", col)
	_style_tile(b, false, false)
	var v := VBoxContainer.new()
	v.set_anchors_preset(Control.PRESET_FULL_RECT)
	v.alignment = BoxContainer.ALIGNMENT_CENTER
	v.add_theme_constant_override("separation", 2)
	v.mouse_filter = Control.MOUSE_FILTER_IGNORE
	b.add_child(v)
	var ic := UITheme.icon_rect(DB.class_head(key), 112)
	ic.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	if not ok:
		ic.modulate = Color(0.4, 0.38, 0.36)
	v.add_child(ic)
	var n := UITheme.heading(String(c["name"]), 26, UITheme.TEXT if ok else UITheme.MUTED)
	n.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(n)
	n.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	n.custom_minimum_size.x = 184
	var r := UITheme.label(String(c.get("role", "")), 15, col if ok else UITheme.MUTED)
	r.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	r.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	r.max_lines_visible = 2
	r.custom_minimum_size = Vector2(184, 0)
	r.add_theme_constant_override("line_spacing", -3)
	v.add_child(r)
	# order badge (1..4) once the class is in the team
	var badge := Label.new()
	badge.name = "badge"
	badge.add_theme_font_override("font", UITheme.title_font(700))
	badge.add_theme_font_size_override("font_size", 24)
	badge.add_theme_color_override("font_color", Color("2a1a08"))
	badge.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	badge.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	badge.position = Vector2(150, 8)
	badge.size = Vector2(38, 38)
	badge.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var bsb := StyleBoxFlat.new()
	bsb.bg_color = UITheme.BRIGHT_GOLD
	bsb.set_corner_radius_all(19)
	bsb.anti_aliasing = true
	badge.add_theme_stylebox_override("normal", bsb)
	b.add_child(badge)
	b.mouse_entered.connect(func():
		if ok:
			_focus_class(key)
			_refresh_focus()
			Audio.event("class_hover"))
	b.pressed.connect(func(): _toggle(key))
	if ok:
		b.set_drag_forwarding(func(_at): return _drag_class(key, -1), Callable(), Callable())
	if _locked and not _team.has(key):
		ic.modulate = Color(0.55, 0.52, 0.5)
	_tiles[key] = b
	return b


func _style_tile(b: Button, picked: bool, focused: bool) -> void:
	var accent: Color = b.get_meta("accent", UITheme.GOLD)
	for st in ["normal", "hover", "pressed", "disabled", "focus"]:
		var sb := UITheme.card_box(UITheme.BRIGHT_GOLD if picked else Color(0, 0, 0, 0), st == "hover" or focused)
		sb.set_corner_radius_all(18)
		if picked:
			sb.bg_color = Color(accent.darkened(0.72), 0.95)
			sb.set_border_width_all(3)
		if st == "disabled":
			sb.bg_color = Color(0.1, 0.09, 0.08, 0.8)
		b.add_theme_stylebox_override(st, sb)


func _toggle(key: String) -> void:
	if _locked:
		# the sheet can still be read, the team cannot be touched
		Audio.event("ui_error")
		Juice.bounce(_launch, 0.06)
		_focus_class(key)
		_refresh_focus()
		return
	if _team.has(key):
		_team.erase(key)
		Audio.event("ui_click")
	elif _team.size() < Game.team_size():
		_team.append(key)
		Juice.bounce(_tiles[key], 0.12)
		Audio.event("tower_select")
	else:
		Audio.event("ui_error")
		Juice.bounce(_count, 0.2)
		return
	_focus_class(key)
	_refresh()


func _random_team() -> void:
	var pool := _allowed.duplicate()
	pool.shuffle()
	_team = pool.slice(0, Game.team_size())
	for k in _team:
		Juice.bounce(_tiles[k], 0.1)
	_refresh()


func _refresh() -> void:
	for key in _tiles:
		var b: Button = _tiles[key]
		var i := _team.find(key)
		_style_tile(b, i >= 0, key == _focus)
		var badge: Label = b.get_node("badge")
		badge.visible = i >= 0
		badge.text = str(i + 1)
	for i in _slots.size():
		_fill_slot(_slots[i], _team[i] if i < _team.size() else "")
		(_slots[i] as Control).visible = i < Game.team_size()
	var need := mini(Game.team_size(), _allowed.size())
	_count.text = I18n.t("Équipe  %d / %d") % [_team.size(), need]
	_count.add_theme_color_override("font_color", UITheme.GREEN if _team.size() == need else UITheme.MUTED)
	_launch.disabled = _team.size() < need


# ------------------------------------------------------------------ focused class
func _focus_class(key: String) -> void:
	if key == _focus and _detail.get_child_count() > 0:
		return
	UITheme.min_text = 17  # the evolution sheet is dense: its notes stay a little smaller than elsewhere
	_fill_detail(key)
	UITheme.min_text = UITheme.MIN_TEXT


func _fill_detail(key: String) -> void:
	_focus = key
	for ch in _detail.get_children():
		ch.queue_free()
	var c: Dictionary = DB.classes[key]
	var col: Color = UITheme.ELEMENT_COLORS.get(String(c.get("element", "neutre")), UITheme.GOLD)
	_detail.add_theme_constant_override("separation", 10)
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 24)
	_detail.add_child(h)
	# the outfit, crisp (3x portrait), on a soft element-coloured disc
	var stage := Control.new()
	stage.custom_minimum_size = Vector2(260, 326)
	stage.draw.connect(func():
		stage.draw_set_transform(Vector2(130, 278), 0.0, Vector2(1.0, 0.42))
		stage.draw_circle(Vector2.ZERO, 104, Color(col, 0.16))
		stage.draw_arc(Vector2.ZERO, 104, 0.0, TAU, 64, Color(col, 0.65), 3.0, true)
		stage.draw_arc(Vector2.ZERO, 82, 0.0, TAU, 64, Color(col, 0.25), 2.0, true)
		stage.draw_set_transform(Vector2.ZERO))
	h.add_child(stage)
	var pt := Portrait.make(String(c["levels"][0]["outfit"]), 330, false)
	pt.emotes = true  # no breathing: an emote of the original game now and then (EX-340)
	pt.position = Vector2(130 - pt.custom_minimum_size.x / 2.0, 282 - pt.custom_minimum_size.y)
	pt.size = pt.custom_minimum_size
	stage.add_child(pt)
	var right := VBoxContainer.new()
	right.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	right.add_theme_constant_override("separation", 12)
	h.add_child(right)
	right.add_child(Hud.class_card(key, 700))

	# evolution: levels 1-3, then the two paths (levels 4-5), with what each step brings
	var ev_head := HBoxContainer.new()
	ev_head.add_theme_constant_override("separation", 12)
	_detail.add_child(ev_head)
	ev_head.add_child(UITheme.heading(I18n.t("Évolution"), 28, UITheme.GOLD))
	var hint := UITheme.label(I18n.t("niveaux 1 à 3, puis une voie au choix (niveaux 4 et 5)"), 17, UITheme.MUTED)
	hint.size_flags_vertical = Control.SIZE_SHRINK_END
	ev_head.add_child(hint)
	var ev := HBoxContainer.new()
	ev.add_theme_constant_override("separation", 6)
	ev.alignment = BoxContainer.ALIGNMENT_CENTER  # the row sits in the middle of the sheet (EX-350)
	_detail.add_child(ev)
	var prev: Dictionary = {}
	for i in c["levels"].size():
		var lv: Dictionary = c["levels"][i]
		ev.add_child(_level_card(I18n.t("Niveau %d") % (i + 1), lv, prev, UITheme.GOLD))
		prev = lv
		ev.add_child(_arrow())
	for br in ["A", "B"]:
		ev.add_child(_branch_card(c["branches"][br], prev))
	_detail.modulate.a = 0.0
	_detail.create_tween().tween_property(_detail, "modulate:a", 1.0, 0.18)
	if _tiles.has(key):
		_refresh_focus()
	_fit_detail.call_deferred()


## The sheet is drawn at the scale that lets it fit its frame whole (EX-339): the evolution row (three levels and
## two paths) was cut on the right on PC and on both sides on a phone.
## Measured at the width it will really have (EX-350, D129): measured at no width, every wrapped text folded word by
## word, the sheet looked three times taller than it is and was shrunk to a postage stamp. So the sheet gets the
## frame's width, its layout settles for a frame, and only what still overflows is scaled away (a few passes:
## a narrower scale gives the texts more room, so they get shorter).
var _fit_token := 0


func _fit_detail() -> void:
	if not is_instance_valid(_detail_holder):
		return
	_fit_token += 1
	var token := _fit_token
	var card := _detail.get_parent() as Control
	var k := 1.0
	for _pass in 4:
		var room := _detail_holder.size
		if room.x < 10.0 or room.y < 10.0:
			return
		card.scale = Vector2(k, k)
		card.position = Vector2.ZERO
		card.size = Vector2(room.x / k, 0.0)
		await get_tree().process_frame
		if token != _fit_token or not is_instance_valid(card):
			return  # another class was shown meanwhile: its own fit carries on
		var need := card.get_combined_minimum_size()
		var over := maxf(need.x * k / room.x, need.y * k / room.y)
		if over <= 1.001:
			break
		k = clampf(k / over, 0.45, 1.0)
	var room2 := _detail_holder.size
	card.size = room2 / k
	card.position = Vector2.ZERO

func _arrow() -> Label:
	var a := UITheme.label("›", 26, Color(UITheme.RIM_LIGHT, 0.8))
	a.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	return a


## Attack damage of a level (spell damage x level multiplier), "9–13 Feu".
func _damage_text(lv: Dictionary) -> String:
	var sp: Dictionary = DB.spells.get(String(lv["attack"]), {})
	if not sp.has("dmg") or float(sp["dmg"][1]) <= 0.0:
		return "—"
	var k := float(lv.get("dmg_mult", 1.0))
	return "%d–%d %s" % [roundi(float(sp["dmg"][0]) * k), roundi(float(sp["dmg"][1]) * k), UITheme.element_name(String(sp.get("el", "neutre")))]


## The spells a level adds (its attack when it changes, its new secondary spells), as icon tiles.
func _new_spells(lv: Dictionary, prev: Dictionary) -> Array:
	var keys: Array = []
	if prev.is_empty() or String(lv["attack"]) != String(prev.get("attack", "")):
		keys.append(String(lv["attack"]))
	for sk in lv.get("spells", []):
		if not (prev.get("spells", []) as Array).has(sk):
			keys.append(String(sk))
	var out: Array = []
	for sk in keys:
		if not DB.spells.has(sk):
			continue
		var sp: Dictionary = DB.spells[sk]
		var tile := UITheme.spell_icon_rect(DB.spell_icon(sk), 44)
		var tip := String(sp["name"])
		if sp.has("desc"):
			tip += "\n" + String(sp["desc"])
		tile.tooltip_text = tip
		tile.mouse_filter = Control.MOUSE_FILTER_STOP
		out.append(tile)
	return out


func _stat_line(parent: Control, label: String, value: String, up := false) -> void:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 6)
	parent.add_child(row)
	var l := UITheme.label(label, 15, UITheme.MUTED)
	l.custom_minimum_size.x = 70
	row.add_child(l)
	var v := UITheme.label(value + (" ▲" if up else ""), 17, UITheme.GREEN if up else UITheme.TEXT)
	v.add_theme_font_override("font", UITheme.font(true))
	row.add_child(v)


func _level_card(title: String, lv: Dictionary, prev: Dictionary, accent: Color) -> PanelContainer:
	var card := PanelContainer.new()
	var sb := UITheme.card_box()
	sb.set_content_margin_all(10)
	card.add_theme_stylebox_override("panel", sb)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 2)
	v.custom_minimum_size.x = 150
	card.add_child(v)
	var top := HBoxContainer.new()
	v.add_child(top)
	top.add_child(Portrait.make(String(lv["outfit"]), 132, false))
	var tv := VBoxContainer.new()
	tv.add_theme_constant_override("separation", 0)
	top.add_child(tv)
	tv.add_child(UITheme.heading(title, 19, accent))
	tv.add_child(_cost_label(int(lv["cost"])))
	var set_name: Variant = DB.outfits.get(lv["outfit"], {}).get("set")
	if set_name:
		# under the portrait, on the card's whole width ("du Koalak" was cut word by word in a narrow column)
		var sl := UITheme.label(String(set_name), 13, UITheme.MUTED)
		sl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		sl.max_lines_visible = 2
		sl.custom_minimum_size.x = 140
		v.add_child(sl)
	_stat_line(v, I18n.t("Dégâts"), _damage_text(lv), not prev.is_empty() and _damage_text(lv) != _damage_text(prev))
	_stat_line(v, I18n.t("Cadence"), "%.2f/s" % float(lv["rate"]), not prev.is_empty() and float(lv["rate"]) > float(prev["rate"]))
	_stat_line(v, I18n.t("Portée"), str(int(lv["range"])), not prev.is_empty() and int(lv["range"]) > int(prev["range"]))
	var icons := HBoxContainer.new()
	icons.add_theme_constant_override("separation", 4)
	for t in _new_spells(lv, prev):
		icons.add_child(t)
	v.add_child(icons)
	return card


func _cost_label(cost: int) -> HBoxContainer:
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 4)
	var kama := UITheme.SKIN + "KamaSymbol.png"
	if ResourceLoader.exists(kama):
		h.add_child(UITheme.icon_rect(load(kama), 18))
	var l := UITheme.label(str(cost), 17, UITheme.GOLD)
	l.add_theme_font_override("font", UITheme.font(true))
	h.add_child(l)
	return h


func _branch_card(bd: Dictionary, prev: Dictionary) -> PanelContainer:
	var el := String(bd.get("element", "neutre"))
	var col: Color = UITheme.ELEMENT_COLORS.get(el, UITheme.GOLD)
	var card := PanelContainer.new()
	var sb := UITheme.card_box(Color(col, 0.8))
	sb.set_content_margin_all(12)
	card.add_theme_stylebox_override("panel", sb)
	card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 6)
	card.add_child(v)
	v.add_child(UITheme.heading(String(bd["name"]), 22, col))
	v.add_child(UITheme.label(I18n.t("Voie ") + UITheme.element_name(el), 15, UITheme.MUTED))
	var d := UITheme.label(String(bd.get("desc", "")), 16, UITheme.TEXT)
	d.autowrap_mode = TextServer.AUTOWRAP_WORD
	d.custom_minimum_size.x = 270
	v.add_child(d)
	var p := prev
	for i in bd["levels"].size():
		var lv: Dictionary = bd["levels"][i]
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 4)
		v.add_child(row)
		row.add_child(Portrait.make(String(lv["outfit"]), 108, false))
		var sv := VBoxContainer.new()
		sv.add_theme_constant_override("separation", 0)
		row.add_child(sv)
		var hl := HBoxContainer.new()
		hl.add_theme_constant_override("separation", 10)
		sv.add_child(hl)
		hl.add_child(UITheme.heading(I18n.t("Niveau %d") % (4 + i), 17, col))
		hl.add_child(_cost_label(int(lv["cost"])))
		# two short lines rather than one long one: the sheet keeps its width in every language (EX-271)
		sv.add_child(UITheme.label(_damage_text(lv), 15, UITheme.TEXT))
		sv.add_child(UITheme.label(I18n.t("%.2f/s  ·  portée %d") % [float(lv["rate"]), int(lv["range"])], 15, UITheme.MUTED))
		var icons := HBoxContainer.new()
		icons.add_theme_constant_override("separation", 4)
		for t in _new_spells(lv, p):
			icons.add_child(t)
		sv.add_child(icons)
		p = lv
	return card


func _refresh_focus() -> void:
	for key in _tiles:
		_style_tile(_tiles[key], _team.has(key), key == _focus)


# ------------------------------------------------------------------ footer
func _team_slot(i: int) -> Button:
	var b := Button.new()
	b.focus_mode = Control.FOCUS_NONE
	b.custom_minimum_size = Vector2(124, 124)
	for st in ["normal", "hover", "pressed", "disabled", "focus"]:
		var sb := StyleBoxFlat.new()
		sb.bg_color = Color(0.08, 0.06, 0.05, 0.85)
		sb.border_color = UITheme.RIM_LIGHT if st == "hover" else UITheme.RIM
		sb.set_border_width_all(3)
		sb.set_corner_radius_all(62)
		sb.anti_aliasing = true
		b.add_theme_stylebox_override(st, sb)
	var ic := TextureRect.new()
	ic.name = "icon"
	ic.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	ic.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	ic.set_anchors_preset(Control.PRESET_FULL_RECT)
	ic.offset_left = 12
	ic.offset_top = 12
	ic.offset_right = -12
	ic.offset_bottom = -12
	ic.mouse_filter = Control.MOUSE_FILTER_IGNORE
	b.add_child(ic)
	var n := UITheme.label(str(i + 1), 40, Color(1, 1, 1, 0.18))
	n.name = "num"
	n.add_theme_font_override("font", UITheme.title_font(700))
	n.set_anchors_preset(Control.PRESET_FULL_RECT)
	n.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	n.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	n.mouse_filter = Control.MOUSE_FILTER_IGNORE
	b.add_child(n)
	b.pressed.connect(func():
		if i < _team.size():
			_toggle(String(_team[i])))
	b.set_drag_forwarding(func(_at): return _drag_class(String(_team[i]), i) if i < _team.size() else null,
		func(_at, data): return _can_drop_on_slot(data),
		func(_at, data): _drop_on_slot(i, data))
	return b


# ------------------------------------------------------------------ drag and drop (EX-271)
## Drag data of a class: from the grid (slot -1) or from a team slot. The preview is its head.
func _drag_class(key: String, from_slot: int) -> Variant:
	if _locked or key == "":
		return null
	var pv := TextureRect.new()
	pv.texture = DB.class_head(key)
	pv.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	pv.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	pv.size = Vector2(110, 110)
	pv.position = -pv.size / 2.0
	pv.modulate = Color(1, 1, 1, 0.9)
	var holder := Control.new()
	holder.add_child(pv)
	set_drag_preview(holder)
	_focus_class(key)
	return {"rd_class": key, "from_slot": from_slot}


func _can_drop_on_slot(data: Variant) -> bool:
	return not _locked and data is Dictionary and (data as Dictionary).has("rd_class")


## Dropped on slot i: the class takes that place. Coming from another slot, the two swap; coming from the grid,
## it replaces what was there (or is added at the end when the slot is still free).
func _drop_on_slot(i: int, data: Dictionary) -> void:
	var key := String(data["rd_class"])
	var from := int(data.get("from_slot", -1))
	var need := Game.team_size()
	if i >= need:
		return
	if from >= 0:
		if from == i or from >= _team.size():
			return
		if i < _team.size():
			var other: String = _team[i]
			_team[i] = key
			_team[from] = other
		else:
			_team.remove_at(from)
			_team.append(key)
	else:
		var at := _team.find(key)
		if i < _team.size():
			if at >= 0:
				_team[at] = _team[i]
			_team[i] = key
		elif at < 0:
			_team.append(key)
		else:
			return
	Audio.event("tower_select")
	Juice.bounce(_slots[mini(i, _team.size() - 1)], 0.2)
	_focus_class(key)
	_refresh()


func _can_drop_on_grid(_at: Vector2, data: Variant) -> bool:
	return not _locked and data is Dictionary and int((data as Dictionary).get("from_slot", -1)) >= 0


func _drop_on_grid(_at: Vector2, data: Dictionary) -> void:
	_team.erase(String(data["rd_class"]))
	Audio.event("ui_click")
	_refresh()


func _fill_slot(b: Button, key: String) -> void:
	var ic: TextureRect = b.get_node("icon")
	var had := ic.texture != null
	ic.texture = DB.class_head(key) if key != "" else null
	(b.get_node("num") as Label).visible = key == ""
	b.tooltip_text = I18n.t("%s — clic pour retirer") % DB.classes[key]["name"] if key != "" else "Emplacement libre"
	if key != "" and not had:
		Juice.bounce(b, 0.2)


func _map_card() -> Control:
	var card := PanelContainer.new()
	card.add_theme_stylebox_override("panel", UITheme.card_box())
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 16)
	card.add_child(h)
	var bg := String(_map.get("background", ""))
	if ResourceLoader.exists(bg):
		var th := TextureRect.new()
		th.texture = load(bg)
		th.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		th.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
		th.custom_minimum_size = Vector2(240, 135)
		h.add_child(th)
	var v := VBoxContainer.new()
	v.custom_minimum_size.x = 420
	v.add_theme_constant_override("separation", 4)
	h.add_child(v)
	v.add_child(UITheme.heading(String(_map.get("region", "")), 24, UITheme.GOLD))
	var info := UITheme.label(I18n.t("%d vagues  ·  %d vies  ·  %d kamas") % [(_map.get("waves", []) as Array).size(), int(_map.get("lives", 20)), int(_map.get("start_kamas", 0))], 18, UITheme.MUTED)
	v.add_child(info)
	# monsters met on this map
	var mons := HBoxContainer.new()
	mons.add_theme_constant_override("separation", 4)
	v.add_child(mons)
	var seen: Array = []
	var all: Dictionary = DB.monsters
	for w in _map.get("waves", []):
		for g in w.get("groups", []):
			var id := String(g.get("monster", ""))
			if seen.has(id) or not all.has(id) or seen.size() >= 7:
				continue
			seen.append(id)
			var p := "res://assets/gen/icons/big/%d.png" % int(all[id].get("gfx", 0))
			if ResourceLoader.exists(p):
				var ic := UITheme.icon_rect(load(p), 52)
				ic.tooltip_text = String(all[id]["name"])
				ic.mouse_filter = Control.MOUSE_FILTER_PASS
				mons.add_child(ic)
	return card


## The hero of the battle: portrait, name and level; click to choose another one or raise its spells.
var _hero_btn: Button


func _hero_card() -> Button:
	_hero_btn = Button.new()
	_hero_btn.custom_minimum_size = Vector2(360, 150)
	_hero_btn.clip_contents = true
	_hero_btn.focus_mode = Control.FOCUS_NONE
	for st in ["normal", "hover", "pressed", "focus"]:
		var sb := UITheme.card_box(UITheme.BRIGHT_GOLD, st == "hover")
		sb.set_corner_radius_all(20)
		_hero_btn.add_theme_stylebox_override(st, sb)
	_hero_btn.pressed.connect(func():
		if _locked:
			Audio.event("ui_error")
			return
		var picker := HeroPicker.new()
		picker.chosen.connect(func(hid):
			Game.hero_id = hid
			_fill_hero_card())
		get_parent().add_child(picker))
	_fill_hero_card()
	return _hero_btn


func _fill_hero_card() -> void:
	for c in _hero_btn.get_children():
		c.queue_free()
	var hid := Game.chosen_hero()
	var h := HBoxContainer.new()
	h.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT, Control.PRESET_MODE_MINSIZE, 12)
	h.add_theme_constant_override("separation", 12)
	h.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hero_btn.add_child(h)
	if hid == "":
		h.add_child(UITheme.label(I18n.t("Aucun héros"), 22, UITheme.MUTED))
		return
	var hd: Dictionary = DB.heroes[hid]
	var face := Control.new()
	face.custom_minimum_size = Vector2(130, 126)
	face.mouse_filter = Control.MOUSE_FILTER_IGNORE
	face.add_child(CreatureStill.make(int(hd["gfx"]), Vector2(130, 126)))
	var badge := LevelBadge.make(Save.hero_level(hid), 60.0)  # EX-297
	badge.position = Vector2(76, 70)
	face.add_child(badge)
	h.add_child(face)
	var v := VBoxContainer.new()
	v.alignment = BoxContainer.ALIGNMENT_CENTER
	v.mouse_filter = Control.MOUSE_FILTER_IGNORE
	h.add_child(v)
	v.add_child(UITheme.label(I18n.t("HÉROS"), 15, UITheme.ORANGE))
	var hn := UITheme.heading(String(hd["name"]), 26, UITheme.GOLD)
	hn.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	hn.custom_minimum_size.x = 190
	v.add_child(hn)
	var pts := Save.hero_points(hid)
	v.add_child(UITheme.label(I18n.t("niveau %d%s") % [Save.hero_level(hid), (I18n.t("  ·  %d point !" if pts <= 1 else "  ·  %d points !") % pts) if pts > 0 else ""], 17, UITheme.BRIGHT_GOLD if pts > 0 else UITheme.MUTED))
	v.add_child(UITheme.label((I18n.t("%s verrouillé") % UITheme.ICON["lock"]) if _locked else "Changer ›", 16, UITheme.MUTED))


## Mode of the battle (EX-169): normal, or a challenge once the map is won (one more star each).
func _challenge_row() -> HBoxContainer:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 6)
	# Ultimate mode: Heroic and Demented open from the start (EX-331)
	var won := int(Save.map_record(map_id)["stars"]) > 0 or Save.godmode() or map_id == Ultimate.MAP_ID
	var done: Dictionary = Save.map_record(map_id).get("challenges", {})
	var modes := [["", "Normal", I18n.t("La carte telle quelle.")]]
	var looks := {"": [Color("6fbf5a"), "shield"], "heroique": [Color("f0922e"), "skull"], "fer": [Color("e0483e"), "skull2"]}
	for k in DB.progression.get("challenges", {}):
		var c: Dictionary = DB.progression["challenges"][k]
		modes.append([k, String(c["name"]) + (" ★" if done.get(k, false) else ""), String(c["desc"])])
	if not won and Game.challenge != "":
		Game.challenge = ""
	var buttons: Array = []
	for m in modes:
		var b := Button.new()
		var look: Array = looks.get(m[0], [UITheme.GOLD, "star"])
		var glyph := String(UITheme.ICON["skull"]).repeat(2) if look[1] == "skull2" else String(UITheme.ICON[look[1]])
		b.text = "%s %s" % [glyph, m[1]]
		b.custom_minimum_size = Vector2(124, 52)
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.add_theme_font_size_override("font_size", 19)
		b.tooltip_text = m[2] if (won or m[0] == "") else "Gagnez d'abord la carte pour débloquer ce défi."
		b.disabled = (not won and m[0] != "") or (_locked and m[0] != Game.challenge)  # a locked run keeps its mode
		b.set_meta("look", look[0])
		var key: String = m[0]
		b.pressed.connect(func():
			Game.challenge = key
			for o in buttons:
				_style_mode(o, o == b)
			_team = _team.slice(0, Game.team_size())
			_refresh())
		row.add_child(b)
		buttons.append(b)
		_style_mode(b, Game.challenge == m[0])
		if Game.challenge == m[0]:
			b.set_meta("chosen", true)
	return row


## A mode button in its own colour (EX-270): dim when not chosen, lit and bordered when chosen.
func _style_mode(b: Button, chosen: bool) -> void:
	UITheme.tint_button(b, b.get_meta("look"), chosen)
	for st in ["normal", "hover", "pressed"]:
		var sb := b.get_theme_stylebox(st) as StyleBoxFlat
		sb.content_margin_left = 10
		sb.content_margin_right = 10
		if chosen:
			sb.set_border_width_all(3)
			sb.border_width_bottom = 6
			sb.border_color = (b.get_meta("look") as Color).lightened(0.45)
			sb.shadow_color = Color(b.get_meta("look"), 0.45)
			sb.shadow_size = 10


func _start() -> void:
	Game.team = _team.duplicate()
	Game.resume = _locked and not _paused.is_empty()
	if not _locked:
		Save.data["last_team"] = _team.duplicate()
		Save.data["last_hero"] = Game.chosen_hero()
		Save.write()
	Audio.event("wave_start")
	Game.start_map(map_id)
