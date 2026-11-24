class_name HeroPicker
extends Control
## Hero selection (EX-159..161): the twelve heroes in order of power (locked ones say which map unlocks
## them), and the chosen hero's sheet: level and experience, stats, its client spells with their rank
## (1 to 3) raised with hero points (one per hero level).

signal chosen(hero_id: String)

var _sel := ""
var _grid: GridContainer
var _detail: VBoxContainer


func _ready() -> void:
	theme = UITheme.get_theme()
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	z_index = 150
	var dim := ColorRect.new()
	dim.color = Color(0.03, 0.02, 0.01, 0.65)
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(dim)
	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(center)
	var panel := PanelContainer.new()
	var psb := UITheme.panel_box()
	psb.set_content_margin_all(32)
	psb.set_corner_radius_all(24)
	panel.add_theme_stylebox_override("panel", psb)
	center.add_child(panel)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 20)
	v.custom_minimum_size = Vector2(1900, 0)
	panel.add_child(v)
	var head := HBoxContainer.new()
	v.add_child(head)
	head.add_theme_constant_override("separation", 18)
	head.add_child(UITheme.disc("crown", 66, UITheme.accent("heros")))
	var t := UITheme.heading(I18n.t("Héros"), 52, UITheme.GOLD)
	t.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(t)
	var close := UITheme.primary(Button.new())
	close.text = I18n.t("Valider")
	close.custom_minimum_size = Vector2(240, 72)
	close.add_theme_font_size_override("font_size", 30)
	close.pressed.connect(func():
		chosen.emit(_sel)
		queue_free())
	head.add_child(close)
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 28)
	v.add_child(h)
	_grid = GridContainer.new()
	_grid.columns = 4
	_grid.add_theme_constant_override("h_separation", 12)
	_grid.add_theme_constant_override("v_separation", 12)
	h.add_child(_grid)
	var card := PanelContainer.new()
	card.add_theme_stylebox_override("panel", UITheme.card_box())
	card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	h.add_child(card)
	_detail = VBoxContainer.new()
	_detail.add_theme_constant_override("separation", 14)
	card.add_child(_detail)
	_sel = Game.chosen_hero()
	_build_grid()
	_show(_sel)


func _build_grid() -> void:
	for c in _grid.get_children():
		c.queue_free()
	for hid in DB.hero_order:
		var hd: Dictionary = DB.heroes[hid]
		var ok := Save.hero_unlocked(hid)
		var b := Button.new()
		b.custom_minimum_size = Vector2(170, 190)
		b.focus_mode = Control.FOCUS_NONE
		for st in ["normal", "hover", "pressed", "disabled", "focus"]:
			var sb := UITheme.card_box(UITheme.BRIGHT_GOLD if hid == _sel else Color(0, 0, 0, 0), st == "hover")
			sb.set_border_width_all(3 if hid == _sel else 2)
			if not ok:
				sb.bg_color = Color(0.1, 0.08, 0.07, 0.9)
			b.add_theme_stylebox_override(st, sb)
		var vb := VBoxContainer.new()
		vb.set_anchors_preset(Control.PRESET_FULL_RECT)
		vb.alignment = BoxContainer.ALIGNMENT_CENTER
		vb.mouse_filter = Control.MOUSE_FILTER_IGNORE
		vb.add_theme_constant_override("separation", 0)
		b.add_child(vb)
		# the whole creature from its battle atlas: the client's icons cut tall heroes at the top (EX-271)
		var ic := CreatureStill.make(int(hd["gfx"]), Vector2(150, 104))
		ic.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
		if not ok:
			ic.modulate = Color(0, 0, 0, 0.6)  # silhouette until unlocked
		vb.add_child(ic)
		var n := UITheme.label(String(hd["name"]) if ok else "???", 18, UITheme.TEXT if ok else UITheme.MUTED)
		n.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		n.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		n.max_lines_visible = 2
		n.custom_minimum_size.x = 156
		n.add_theme_constant_override("line_spacing", -4)
		vb.add_child(n)
		if ok:  # the level as a medal in the card's corner (EX-297)
			var badge := LevelBadge.make(Save.hero_level(hid), 50.0)
			badge.position = Vector2(b.custom_minimum_size.x - 56.0, 6.0)
			b.add_child(badge)
		var id: String = hid
		b.pressed.connect(func(): _show(id))
		_grid.add_child(b)


func _unlock_text(hid: String) -> String:
	var after := int(DB.heroes[hid].get("unlock_after", 0))
	var maps: Array = DB.campaign.get("maps", [])
	if after < 0 or after >= maps.size():
		return ""
	if DB.heroes[hid].get("secret", false):  # EX-417: who it is stays hidden until then
		return I18n.t("Personnage secret : terminez toute la campagne pour le démasquer.")
	return I18n.t("Se débloque en terminant : %s") % maps[after]["name"]


func _show(hid: String) -> void:
	if hid == "" or not DB.heroes.has(hid):
		return
	var ok := Save.hero_unlocked(hid)
	if ok:
		_sel = hid
	_build_grid()
	for c in _detail.get_children():
		c.queue_free()
	var hd: Dictionary = DB.heroes[hid]
	var top := HBoxContainer.new()
	top.add_theme_constant_override("separation", 20)
	_detail.add_child(top)
	top.add_child(CreatureStill.make(int(hd["gfx"]), Vector2(200, 190)))
	var tv := VBoxContainer.new()
	tv.add_theme_constant_override("separation", 4)
	tv.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top.add_child(tv)
	tv.add_child(UITheme.heading(String(hd["name"]), 40, UITheme.GOLD))
	tv.add_child(UITheme.label(String(hd.get("title", "")), 20, UITheme.ORANGE))
	var d := UITheme.label(String(hd.get("desc", "")), 20, UITheme.TEXT)
	d.autowrap_mode = TextServer.AUTOWRAP_WORD
	d.custom_minimum_size.x = 700
	tv.add_child(d)
	if not ok:
		tv.add_child(UITheme.label(_unlock_text(hid), 22, Color("f08a70")))
	var lvl := Save.hero_level(hid)
	var stats := UITheme.label(I18n.t("Niveau %d  ·  PV %d  ·  Dégâts %d–%d %s  ·  %s") % [lvl,
		roundi(float(hd["hp"]) * (1.0 + 0.08 * (lvl - 1))), roundi(float(hd["dmg"][0]) * (1.0 + 0.08 * (lvl - 1))),
		roundi(float(hd["dmg"][1]) * (1.0 + 0.08 * (lvl - 1))), UITheme.element_name(String(hd.get("el", "neutre"))),
		I18n.t("à distance") if hd.has("ranged") else "au contact"], 20, UITheme.MUTED)
	tv.add_child(stats)
	if ok:
		var xb := Save.hero_xp_bounds(hid)
		var xp := int(Save.hero_record(hid)["xp"])
		var bar := ProgressBar.new()
		bar.min_value = xb.x
		bar.max_value = xb.y
		bar.value = xp
		var at_max := Save.hero_level(hid) >= Save.HERO_MAX_LEVEL
		if at_max:
			bar.min_value = 0
			bar.max_value = 1
			bar.value = 1
		bar.show_percentage = false
		bar.custom_minimum_size = Vector2(600, 18)
		tv.add_child(bar)
		var pts := Save.hero_points(hid)
		var xp_txt := I18n.t("Niveau maximum") if at_max else "Expérience %d / %d" % [xp, xb.y]
		tv.add_child(UITheme.label(I18n.t("%s   ·   %d point de héros à dépenser" if pts <= 1 else "%s   ·   %d points de héros à dépenser") % [xp_txt, pts], 18, UITheme.BRIGHT_GOLD if pts > 0 else UITheme.MUTED))
	# the special spell, cast by the player (EX-254): set apart from the spells the hero casts by itself
	var spx: Dictionary = hd.get("special", {})
	if not spx.is_empty():
		var scol := Color(String(spx.get("color", "ffd34a")))
		var scard := PanelContainer.new()
		scard.add_theme_stylebox_override("panel", UITheme.card_box(scol))
		_detail.add_child(scard)
		var srow := HBoxContainer.new()
		srow.add_theme_constant_override("separation", 16)
		scard.add_child(srow)
		srow.add_child(UITheme.disc("spark", 64, scol))
		var sv2 := VBoxContainer.new()
		sv2.add_theme_constant_override("separation", 0)
		sv2.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		srow.add_child(sv2)
		sv2.add_child(UITheme.label(I18n.t("SORT SPÉCIAL  ·  déclenché par vous (bouton près du portrait, touche F)"), 16, scol.lightened(0.35)))
		sv2.add_child(UITheme.heading(String(spx["name"]), 28, UITheme.BRIGHT_GOLD))
		var sd := UITheme.label(I18n.t("%s  Recharge %d s.") % [String(spx.get("desc", "")), int(spx.get("cd", 45))], 19, UITheme.TEXT)
		sd.autowrap_mode = TextServer.AUTOWRAP_WORD
		sd.custom_minimum_size.x = 760
		sv2.add_child(sd)
	_detail.add_child(UITheme.heading(I18n.t("Sorts automatiques"), 28, UITheme.GOLD))
	var ranks: Dictionary = Save.hero_record(hid)["ranks"]
	for sp in hd["spells"]:
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 14)
		_detail.add_child(row)
		var icon_tex: Texture2D = null
		var ent: Dictionary = DB.catalog.get(str(sp["dofus_spell"]), {})
		var drawn := "res://assets/gen/icons/spells/h%d.png" % int(sp["dofus_spell"])
		if sp.get("drawn_icon", false) and ResourceLoader.exists(drawn):  # the Roublard's bombs (EX-417)
			icon_tex = load(drawn)
		elif ent.get("icon"):
			icon_tex = DB.spell_icon_by_id(int(ent["icon"]))
		if icon_tex == null:  # monster spells have no icon in the client: the caster's portrait
			var ip := "res://assets/gen/icons/big/%d.png" % int(hd["gfx"])
			icon_tex = load(ip) if ResourceLoader.exists(ip) else null
		row.add_child(UITheme.spell_icon_rect(icon_tex, 60))
		var sv := VBoxContainer.new()
		sv.add_theme_constant_override("separation", 0)
		sv.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(sv)
		var r := int(ranks.get(sp["id"], 1))
		sv.add_child(UITheme.label("%s   %s" % [sp["name"], "★".repeat(r) + "☆".repeat(3 - r)], 22, UITheme.TEXT))
		sv.add_child(UITheme.label(_spell_summary(sp, r), 17, UITheme.MUTED))
		if ok and r < 3:
			var up := UITheme.primary(Button.new())
			up.text = I18n.t("+1 rang")
			up.disabled = Save.hero_points(hid) <= 0
			var sid: String = sp["id"]
			up.pressed.connect(func():
				if Save.raise_hero_spell(hid, sid):
					Audio.event("tower_upgrade")
					_show(hid))
			row.add_child(up)


func _spell_summary(sp: Dictionary, r: int) -> String:
	var k := 1.0 + 0.3 * (r - 1)
	var cd := float(sp["cd"]) * (1.0 - 0.1 * (r - 1))
	var what := ""
	match String(sp["type"]):
		"strike": what = I18n.t("coup puissant ×%.1f sur la cible") % (float(sp["mult"]) * k)
		"bolt": what = I18n.t("frappe à distance ×%.1f le monstre le plus avancé") % (float(sp["mult"]) * k)
		"aoe": what = I18n.t("%d–%d dégâts autour de lui") % [roundi(sp["dmg"][0] * k), roundi(sp["dmg"][1] * k)]
		"aoe_target": what = I18n.t("%d–%d dégâts en zone sur la cible") % [roundi(sp["dmg"][0] * k), roundi(sp["dmg"][1] * k)]
		"leap": what = I18n.t("bondit sur un monstre : %d–%d en zone") % [roundi(sp["dmg"][0] * k), roundi(sp["dmg"][1] * k)]
		"heal_self": what = I18n.t("se soigne de %d %%") % roundi(float(sp["pct"]) * k)
		"heal_allies": what = I18n.t("soigne de %d %% lui et les invocations proches") % roundi(float(sp["pct"]) * k)
		"shield_self": what = I18n.t("réduit les dégâts reçus de %d %% pendant %d s") % [int(sp["pct"]) + 10 * (r - 1), int(sp["dur"])]
		"bomb": what = I18n.t("lance une bombe : %d–%d dégâts en zone quand elle explose") % [roundi(sp["dmg"][0] * k), roundi(sp["dmg"][1] * k)]
		"summon": what = I18n.t("invoque %d créature" if int(sp.get("count", 1)) + r - 1 <= 1 else "invoque %d créatures") % (int(sp.get("count", 1)) + r - 1)
	for e in sp.get("effects", []):
		match String(e["type"]):
			"stun": what += I18n.t(", étourdit")
			"slow": what += I18n.t(", ralentit")
			"dot": what += I18n.t(", brûle")
			"push": what += I18n.t(", repousse")
	return I18n.t("%s  ·  recharge %d s") % [what, roundi(cd)]
