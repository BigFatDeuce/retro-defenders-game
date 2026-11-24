class_name UltimateMenu
extends RefCounted
## The Ultimate mode's page of the main menu (EX-237..239): what the mode is, the run in progress, the daily
## challenge and a new run (seed to type or draw, optional pacts); the records, the milestones, the last runs and,
## while a run is going on, a new run each open in a window of their own (EX-379, EX-380).
## Its accent is a cold violet, apart from the campaign's gold and orange.

const ACCENT := Color("b48cff")
const ACCENT_DARK := Color("3a2a5c")
const DAILY := Color("ffb347")  ## the daily challenge: a sunrise orange (EX-367)
const NEW_RUN := Color("6fd3ff")  ## a new run: an icy blue beside the violet of the run in progress (EX-360)
## Each pact in the colour of what it hardens (EX-360): more monsters in red, speed in the green of Air, armour in
## steel blue, fewer kamas in gold, a single life's margin in crimson, more elites in the violet of the bosses.
const PACT_COLOURS := {
	"horde": Color("e8664a"), "celerite": Color("7fd36a"), "cuirasse": Color("7ea8d8"),
	"disette": Color("e8b84a"), "fragile": Color("e8507e"), "champions": Color("c58aff"),
}


## Fills the body of the page. `open_team` opens the team screen for the run's stage; `rebuild` redraws the page.
static func fill(body: VBoxContainer, open_team: Callable, rebuild: Callable) -> void:
	var st := Ultimate.stats()
	var intro := UITheme.label(I18n.t("Des étapes sans fin sur des cartes tracées à partir d'une graine : routes, terrain, dalles et vagues changent à chaque étape. Les vies se conservent d'une étape à l'autre ; la course s'arrête à la première défaite."), 22, UITheme.TEXT)
	intro.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	body.add_child(intro)
	if not Ultimate.unlocked() and not Game.dev_mode:
		var gate := DB.load_map(Ultimate.gate_map())
		var lock := _card(Color(0, 0, 0, 0))
		body.add_child(lock)
		var lv := VBoxContainer.new()
		lock.add_child(lv)
		lv.add_child(UITheme.heading(I18n.t("Verrouillé"), 30, UITheme.MUTED))
		lv.add_child(UITheme.label(I18n.t("Terminez la campagne (« %s ») pour ouvrir le Mode Ultime.") % String(gate.get("name", I18n.t("dernière carte"))), 22, UITheme.MUTED))
		return
	if Ultimate.title() != "":
		body.add_child(UITheme.label(I18n.t("Titre : %s") % Ultimate.title(), 24, ACCENT))

	# ---- the run in progress
	if Ultimate.has_run():
		var run: Dictionary = Ultimate.run
		var card := _card(ACCENT)
		body.add_child(card)
		var h := HBoxContainer.new()
		h.add_theme_constant_override("separation", 20)
		card.add_child(h)
		var v := VBoxContainer.new()
		v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		h.add_child(v)
		v.add_child(UITheme.heading((I18n.t("Défi du jour — étape %d") if Ultimate.is_daily_run() else I18n.t("Course en cours — étape %d")) % int(run["stage"]), 30, DAILY if Ultimate.is_daily_run() else ACCENT))
		var biome: Dictionary = Ultimate.data["biomes"][UltimateGen.biome_for(Ultimate.data, String(run["seed"]), int(run["stage"]))]
		var special := UltimateGen.special_for(Ultimate.data, String(run["seed"]), int(run["stage"]))
		var line := I18n.t("Graine %s  ·  %s  ·  %d vies  ·  %d points") % [run["seed"], biome["name"], int(run["lives"]), int(run["score"])]
		v.add_child(UITheme.label(line, 22))
		if special != "":
			v.add_child(UITheme.label(I18n.t("Étape spéciale : %s — %s") % [Ultimate.data["specials"][special]["name"], Ultimate.data["specials"][special]["desc"]], 20, UITheme.ORANGE))
		if not (run["pacts"] as Array).is_empty():
			v.add_child(UITheme.label(I18n.t("Pactes : ") + ", ".join(PackedStringArray((run["pacts"] as Array).map(func(p): return String(Ultimate.data["pacts"][p]["name"])))), 20, UITheme.MUTED))
		if Ultimate.team_locked():
			var team: Array = run["team"]
			var names := ", ".join(PackedStringArray(team.map(func(k): return String(DB.classes.get(String(k), {}).get("name", k)))))
			var hname := String(DB.heroes.get(String(run.get("hero", "")), {}).get("name", ""))
			v.add_child(UITheme.label(I18n.t("%s  Équipe de la course : %s%s") % [UITheme.ICON["lock"], names, (I18n.t("  ·  héros : ") + hname) if hname != "" else ""], 20, UITheme.BRIGHT_GOLD))
		if not Ultimate.dofus_owned().is_empty():
			# the Dofus the bosses gave, passives for the whole run (EX-319)
			var dv := VBoxContainer.new()
			dv.add_theme_constant_override("separation", 4)
			v.add_child(UITheme.label(I18n.t("Dofus de la course :"), 20, Color("e0b8ff")))
			v.add_child(dv)
			var owned := Ultimate.dofus_owned()
			for k in Ultimate.DOFUS:
				if owned.has(k):
					var row := HBoxContainer.new()
					row.add_theme_constant_override("separation", 10)
					row.add_child(UITheme.icon_rect(load("res://assets/gen/icons/dofus/%s.png" % k), 36.0))
					row.add_child(UITheme.label("%s : %s" % [I18n.t(String(Ultimate.DOFUS[k]["name"])), Ultimate.dofus_lines(k, owned[k])[1]], 18, UITheme.TEXT))
					dv.add_child(row)
		var pz := Save.paused_battle("ultimate")
		var go := Button.new()
		go.text = I18n.t("Continuer  ▶") if pz.is_empty() else I18n.t("Reprendre — vague %d  ▶") % (int(pz.get("wave", 0)) + 1)
		go.custom_minimum_size = Vector2(300, 84)
		go.add_theme_font_size_override("font_size", 30)
		UITheme.primary(go)
		go.pressed.connect(func(): open_team.call())
		h.add_child(go)
		var drop := Button.new()
		drop.text = I18n.t("Abandonner")
		drop.custom_minimum_size = Vector2(210, 84)
		drop.add_theme_font_size_override("font_size", 24)
		drop.tooltip_text = I18n.t("Termine la course : elle rejoint l'historique.")
		drop.pressed.connect(func(): UITheme.confirm_abandon_run(UltimateMenu._host(body), func():
			Ultimate.abandon_run()
			rebuild.call()))
		h.add_child(drop)

	# ---- the daily challenge (EX-367): the same seed and pacts for everyone today
	var dc := _card(DAILY)
	dc.name = "DailyCard"
	body.add_child(dc)
	var dh := HBoxContainer.new()
	dh.add_theme_constant_override("separation", 20)
	dc.add_child(dh)
	var dv := VBoxContainer.new()
	dv.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	dv.add_theme_constant_override("separation", 6)
	dh.add_child(dv)
	dv.add_child(UITheme.heading(I18n.t("Défi du jour"), 30, DAILY))
	dv.add_child(UITheme.label(I18n.t("Même graine, mêmes pactes, même héros et même équipe pour tout le monde aujourd'hui, en Dément : graine %s") % Ultimate.daily_seed(), 20, UITheme.TEXT))
	var chips := HBoxContainer.new()
	chips.add_theme_constant_override("separation", 10)
	dv.add_child(chips)
	for pid in Ultimate.daily_pacts():
		var pd: Dictionary = Ultimate.data["pacts"][pid]
		var ch := UITheme.chip("%s  +%d %%" % [pd["name"], int(pd.get("score", 0))], PACT_COLOURS.get(pid, ACCENT), 19)
		ch.tooltip_text = String(pd["desc"])
		ch.mouse_filter = Control.MOUSE_FILTER_PASS
		chips.add_child(ch)
	# today's imposed hero, team and mode (EX-372)
	var setup := Ultimate.daily_setup()
	var imp := HFlowContainer.new()
	imp.add_theme_constant_override("h_separation", 10)
	imp.add_theme_constant_override("v_separation", 8)
	dv.add_child(imp)
	imp.add_child(UITheme.chip("%s %s" % [UITheme.ICON["skull"].repeat(2), I18n.t("Dément")], Color("e0483e"), 19))
	if String(setup["hero"]) != "":
		imp.add_child(UITheme.chip(I18n.t("Héros : %s") % String(DB.heroes[setup["hero"]]["name"]), UITheme.BRIGHT_GOLD, 19))
	for k in setup["team"]:
		imp.add_child(UITheme.chip(String(DB.classes[k]["name"]), UITheme.class_colour(k), 19))
	var db := Ultimate.daily_best()
	var best_txt := I18n.t("Pas encore joué aujourd'hui") if db.is_empty() else I18n.t("Ton meilleur aujourd'hui : %s points, étape %d") % [_num(int(db["score"])), int(db["stage"])]
	dv.add_child(UITheme.label(best_txt, 20, DAILY.lightened(0.3) if not db.is_empty() else UITheme.MUTED))
	var dgo := Button.new()
	dgo.name = "DailyRun"
	dgo.custom_minimum_size = Vector2(340, 84)
	dgo.add_theme_font_size_override("font_size", 28)
	UITheme.tint_button(dgo, DAILY, true)
	if Ultimate.is_daily_run():
		dgo.text = I18n.t("Défi en cours")
		dgo.disabled = true
	else:
		dgo.text = I18n.t("Relever le défi  ▶")
		if Ultimate.has_run():
			dgo.tooltip_text = I18n.t("Remplace la course en cours (elle rejoint l'historique).")
		var daily := func():
			if Ultimate.has_run():
				Ultimate.abandon_run()
			Ultimate.start_daily()
			open_team.call()
		dgo.pressed.connect(func():
			if Ultimate.has_run():
				UITheme.confirm_abandon_run(UltimateMenu._host(body), daily)  # it would end the run in progress
			else:
				daily.call())
	dgo.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	dh.add_child(dgo)

	# ---- a new run (EX-380): the form itself when no run is going on; behind a button when one is, in its own window
	if not Ultimate.has_run():
		var nc := _card(NEW_RUN)
		body.add_child(nc)
		var nv := VBoxContainer.new()
		nv.add_theme_constant_override("separation", 12)
		nc.add_child(nv)
		nv.add_child(UITheme.heading(I18n.t("Nouvelle course"), 30, NEW_RUN))
		_new_run_form(nv, open_team, "", minf(1500.0, body.get_viewport_rect().size.x - 260.0))

	# ---- records, milestones, last runs (and a new run while one is going on): a button each, opening its own
	# window, so the page stays short and readable (EX-379, EX-380)
	var got: Array = st["milestones"]
	var hist: Array = st["history"]
	var row := HFlowContainer.new()
	row.name = "UltimateMore"
	row.add_theme_constant_override("h_separation", 14)
	row.add_theme_constant_override("v_separation", 12)
	body.add_child(row)
	var more := func(id: String, text: String, col: Color, on_press: Callable, enabled: bool) -> void:
		var b := Button.new()
		b.name = id
		b.text = text
		b.custom_minimum_size = Vector2(340, 76)
		b.add_theme_font_size_override("font_size", 24)
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		UITheme.tint_button(b, col)
		b.disabled = not enabled
		b.pressed.connect(on_press)
		row.add_child(b)
	if Ultimate.has_run():
		more.call("NewRunOpen", I18n.t("Nouvelle course…"), NEW_RUN, func(): _open_new_run(body, open_team, ""), true)
	more.call("RecordsOpen", I18n.t("Records"), UITheme.GOLD, func(): _open_records(body), true)
	more.call("MilestonesOpen", I18n.t("Paliers — %d / %d") % [got.size(), (Ultimate.data["milestones"] as Array).size()], ACCENT,
		func(): _open_milestones(body), true)
	more.call("HistoryOpen", I18n.t("Dernières courses") + (("  (%d)" % hist.size()) if not hist.is_empty() else ""), Color("c9b89a"),
		func(): _open_history(body, open_team), not hist.is_empty())


## The form of a new run: a seed to type or draw, the pacts, the score multiplier and the launch (EX-380).
static func _new_run_form(nv: VBoxContainer, open_team: Callable, seed_text: String, width: float) -> void:
	var sr := HFlowContainer.new()
	sr.add_theme_constant_override("h_separation", 14)
	sr.add_theme_constant_override("v_separation", 8)
	nv.add_child(sr)
	var sl := UITheme.label(I18n.t("Graine"), 24, NEW_RUN.lightened(0.4))
	sl.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	sr.add_child(sl)
	var seed_edit := LineEdit.new()
	seed_edit.name = "SeedEdit"
	seed_edit.text = seed_text
	seed_edit.placeholder_text = I18n.t("au hasard")
	seed_edit.max_length = 16
	seed_edit.custom_minimum_size = Vector2(360, 60)
	seed_edit.add_theme_font_size_override("font_size", 28)
	seed_edit.add_theme_color_override("font_color", NEW_RUN.lightened(0.55))
	var fb := UITheme.field_box()
	fb.border_color = Color(NEW_RUN, 0.55)
	seed_edit.add_theme_stylebox_override("normal", fb)
	var ff := UITheme.field_box(true)
	ff.border_color = NEW_RUN
	seed_edit.add_theme_stylebox_override("focus", ff)
	seed_edit.tooltip_text = I18n.t("Une même graine donne toujours la même suite de cartes et de vagues : notez-la pour la rejouer ou la partager.")
	sr.add_child(seed_edit)
	var dice := Button.new()
	dice.text = I18n.t("Tirer")
	dice.custom_minimum_size = Vector2(150, 60)
	UITheme.tint_button(dice, NEW_RUN)
	dice.pressed.connect(func(): seed_edit.text = UltimateGen.new_seed())
	sr.add_child(dice)
	var pl := UITheme.label(I18n.t("Pactes (facultatifs) : chacun durcit la course et augmente le score, sans rien donner d'autre."), 20, UITheme.MUTED)
	pl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	pl.custom_minimum_size.x = width
	nv.add_child(pl)
	var grid := GridContainer.new()
	grid.columns = clampi(int(width / 470.0), 1, 3)
	grid.add_theme_constant_override("h_separation", 12)
	grid.add_theme_constant_override("v_separation", 12)
	nv.add_child(grid)
	var chosen: Array = []
	var mult := UITheme.heading(I18n.t("Score ×1,00"), 30, ACCENT)
	var refresh_mult := func():
		var bonus := 0.0
		for p in chosen:
			bonus += float(Ultimate.data["pacts"][p].get("score", 0))
		mult.text = I18n.t("Score ×%s") % ("%.2f" % (1.0 + bonus / 100.0)).replace(".", ",")
		# from the mode's violet to a hot orange as the pacts pile up
		mult.add_theme_color_override("font_color", ACCENT.lerp(UITheme.ORANGE, clampf(bonus / 80.0, 0.0, 1.0)))
	var pw := (width - 12.0 * (grid.columns - 1)) / grid.columns
	for pid in Ultimate.data["pacts"]:
		var p: Dictionary = Ultimate.data["pacts"][pid]
		var b := Button.new()
		b.toggle_mode = true
		b.text = "%s  (+%d %%)\n%s" % [p["name"], int(p.get("score", 0)), p["desc"]]
		b.custom_minimum_size = Vector2(pw, 78)
		b.add_theme_font_size_override("font_size", 20)
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		b.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		var key := String(pid)
		_pact_style(b, PACT_COLOURS.get(key, ACCENT))
		b.toggled.connect(func(on: bool):
			if on and not chosen.has(key):
				chosen.append(key)
			elif not on:
				chosen.erase(key)
			refresh_mult.call())
		grid.add_child(b)
	# the score and the launch on the seed's row, at its right end (EX-412: the page fits a 16:9 screen without
	# scrolling); on a narrow screen the row wraps by itself
	var lr := sr
	var gap := Control.new()
	gap.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	lr.add_child(gap)
	mult.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	lr.add_child(mult)
	var launch := Button.new()
	launch.name = "LaunchRun"
	launch.text = I18n.t("Lancer une nouvelle course  ▶") if not Ultimate.has_run() else I18n.t("Remplacer la course en cours  ▶")
	launch.custom_minimum_size = Vector2(500, 72)
	launch.add_theme_font_size_override("font_size", 28)
	UITheme.primary(launch)
	if Ultimate.has_run():
		launch.tooltip_text = I18n.t("Remplace la course en cours (elle rejoint l'historique).")
	var start := func():
		if Ultimate.has_run():
			Ultimate.abandon_run()
		Ultimate.start_run(seed_edit.text, chosen)
		open_team.call()
	launch.pressed.connect(func():
		if Ultimate.has_run():
			UITheme.confirm_abandon_run(UltimateMenu._host(nv), start)  # it would end the run in progress
		else:
			start.call())
	lr.add_child(launch)


static func _open_new_run(body: Control, open_team: Callable, seed_text: String) -> void:
	var w := _modal(body, I18n.t("Nouvelle course"), NEW_RUN)
	if Ultimate.has_run():
		var warn := UITheme.label(I18n.t("Une course est en cours (étape %d) : en lancer une nouvelle la termine, elle rejoint l'historique.") % int(Ultimate.run["stage"]), 20, UITheme.ORANGE)
		warn.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		warn.custom_minimum_size.x = w.custom_minimum_size.x
		w.add_child(warn)
	_new_run_form(w, open_team, seed_text, w.custom_minimum_size.x)


static func _open_records(body: Control) -> void:
	var st := Ultimate.stats()
	var w := _modal(body, I18n.t("Records"), UITheme.GOLD)
	var rg := GridContainer.new()
	rg.columns = clampi(int(w.custom_minimum_size.x / 290.0), 1, 5)
	rg.add_theme_constant_override("h_separation", 12)
	rg.add_theme_constant_override("v_separation", 12)
	w.add_child(rg)
	var tiles := [
		[I18n.t("Meilleure étape"), str(int(st["best_stage"]))], [I18n.t("Meilleur score"), _num(int(st["best_score"]))],
		[I18n.t("Graine du record"), String(st["best_seed"]) if String(st["best_seed"]) != "" else "—"], [I18n.t("Courses"), str(int(st["runs"]))],
		[I18n.t("Étapes réussies"), _num(int(st["stages_cleared"]))], [I18n.t("Monstres vaincus"), _num(int(st["kills"]))],
		[I18n.t("Élites vaincus"), _num(int(st["elite_kills"]))], [I18n.t("Boss vaincus"), _num(int(st["boss_kills"]))],
		[I18n.t("Défis réussis"), str(int(st["specials"]))], [I18n.t("Temps de jeu"), Ultimate.playtime_text()],
	]
	var cw := (w.custom_minimum_size.x - 12.0 * (rg.columns - 1)) / rg.columns
	for t in tiles:
		var c := _card(Color(0, 0, 0, 0))
		c.custom_minimum_size = Vector2(cw, 0)
		rg.add_child(c)
		var cv := VBoxContainer.new()
		cv.add_theme_constant_override("separation", -2)
		c.add_child(cv)
		cv.add_child(UITheme.label(String(t[0]), 18, UITheme.MUTED))
		cv.add_child(UITheme.heading(String(t[1]), 30, ACCENT))


static func _open_milestones(body: Control) -> void:
	var got: Array = Ultimate.stats()["milestones"]
	var w := _modal(body, I18n.t("Paliers — %d / %d") % [got.size(), (Ultimate.data["milestones"] as Array).size()], ACCENT)
	var mg := GridContainer.new()
	mg.columns = 2 if w.custom_minimum_size.x >= 1300.0 else 1
	mg.add_theme_constant_override("h_separation", 12)
	mg.add_theme_constant_override("v_separation", 10)
	w.add_child(mg)
	var cw := (w.custom_minimum_size.x - 12.0 * (mg.columns - 1)) / mg.columns
	for m in Ultimate.data["milestones"]:
		var ok := got.has(m["id"])
		var c := _card(ACCENT if ok else Color(0, 0, 0, 0))
		c.custom_minimum_size = Vector2(cw, 0)
		mg.add_child(c)
		var mh := HBoxContainer.new()
		mh.add_theme_constant_override("separation", 14)
		c.add_child(mh)
		var mv := VBoxContainer.new()
		mv.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		mv.add_theme_constant_override("separation", -2)
		mh.add_child(mv)
		mv.add_child(UITheme.heading(String(m["name"]), 24, ACCENT if ok else UITheme.MUTED))
		var d := UITheme.label(String(m["desc"]) + ((I18n.t("  ·  Titre : %s") % m["title"]) if m.has("title") else ""), 18, UITheme.TEXT if ok else UITheme.MUTED)
		d.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		d.custom_minimum_size.x = cw - 220.0
		mv.add_child(d)
		var prog := UITheme.label("%s / %s" % [_num(mini(Ultimate.milestone_value(m), int(m["value"]))), _num(int(m["value"]))], 22, UITheme.GREEN if ok else UITheme.MUTED)
		prog.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		mh.add_child(prog)


static func _open_history(body: Control, open_team: Callable) -> void:
	var w := _modal(body, I18n.t("Dernières courses"), UITheme.GOLD)
	for r in Ultimate.stats()["history"]:
		var c := _card(Color(0, 0, 0, 0))
		w.add_child(c)
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 18)
		c.add_child(row)
		var pacts: Array = r.get("pacts", [])
		var names := ", ".join(PackedStringArray(pacts.map(func(p): return String(Ultimate.data["pacts"].get(p, {}).get("name", p)))))
		var tv := VBoxContainer.new()
		tv.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		tv.add_theme_constant_override("separation", 0)
		row.add_child(tv)
		tv.add_child(UITheme.heading(I18n.t("Étape %d  ·  %s points") % [int(r.get("stage", 0)), _num(int(r.get("score", 0)))], 24, ACCENT))
		var sub := UITheme.label(I18n.t("%s  ·  graine %s%s") % [r.get("date", ""), r.get("seed", ""), ("  ·  " + names) if names != "" else ""], 18, UITheme.MUTED)
		sub.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		sub.custom_minimum_size.x = w.custom_minimum_size.x - 380.0
		tv.add_child(sub)
		var again := Button.new()
		again.text = I18n.t("Rejouer cette graine")
		again.custom_minimum_size = Vector2(300, 56)
		again.add_theme_font_size_override("font_size", 20)
		again.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		UITheme.tint_button(again, NEW_RUN)
		var sd := String(r.get("seed", ""))
		again.pressed.connect(func(): _open_new_run(body, open_team, sd))
		row.add_child(again)


## A window over the page (EX-379): a title in its colour, a close cross, its content in a scroll that stays inside
## the screen. Escape, the cross or a click outside closes it.
class Modal extends ColorRect:
	func _unhandled_input(event: InputEvent) -> void:
		if event.is_action_pressed("ui_cancel"):
			get_viewport().set_input_as_handled()
			queue_free()


## The page that holds the body (its first ancestor that is not a container): the windows go over it, outside
## its scroll and its columns.
static func _host(c: Control) -> Control:
	var n: Node = c
	while n is Container and n.get_parent() is Control:
		n = n.get_parent()
	return n as Control


static func _close_modal(body: Control) -> void:
	for m in _host(body).get_children():
		if m is Modal:
			m.queue_free()


## Opens a window and returns the column to fill, its width set (custom_minimum_size.x).
static func _modal(body: Control, title: String, accent: Color, width := 1500.0) -> VBoxContainer:
	_close_modal(body)
	var host := _host(body)
	var view := host.get_viewport_rect().size
	width = minf(width, view.x - 220.0)
	var dim := Modal.new()
	dim.name = "UltimateModal"
	dim.color = Color(0, 0, 0, 0.6)
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	dim.mouse_filter = Control.MOUSE_FILTER_STOP
	host.add_child(dim)
	dim.gui_input.connect(func(ev: InputEvent):
		if ev is InputEventMouseButton and ev.pressed and ev.button_index == MOUSE_BUTTON_LEFT:
			dim.queue_free())
	var p := PanelContainer.new()
	var psb := UITheme.panel_box()
	psb.set_content_margin_all(30)
	psb.set_corner_radius_all(24)
	psb.border_color = accent
	psb.set_border_width_all(3)
	p.add_theme_stylebox_override("panel", psb)
	p.mouse_filter = Control.MOUSE_FILTER_STOP
	dim.add_child(p)
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 18)
	p.add_child(col)
	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 16)
	col.add_child(head)
	var t := UITheme.heading(title, 38, accent)
	t.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	t.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	head.add_child(t)
	var close := UITheme.header_button(Button.new())
	close.name = "ModalClose"
	close.text = "✕"
	close.custom_minimum_size = Vector2(64, 64)
	close.pressed.connect(dim.queue_free)
	head.add_child(close)
	var sc := ScrollContainer.new()
	sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	col.add_child(sc)
	var w := VBoxContainer.new()
	w.custom_minimum_size.x = width
	w.add_theme_constant_override("separation", 14)
	sc.add_child(w)
	# as tall as its content, never taller than the screen, centred; fitted again whenever its content grows (wrapped
	# texts and buttons settle their height a frame later); a short pop the first time
	var fit := func():
		if not is_instance_valid(p):
			return
		var h := minf(w.get_combined_minimum_size().y, view.y - 300.0)
		sc.custom_minimum_size = Vector2(width + 16.0, h)
		p.reset_size()
		p.position = ((view - p.size) / 2.0).round()
		p.pivot_offset = p.size / 2.0
	w.minimum_size_changed.connect(fit)
	p.scale = Vector2.ONE * 0.94
	p.modulate.a = 0.0
	var pop := func():
		fit.call()
		var tw := p.create_tween().set_parallel(true)
		tw.tween_property(p, "scale", Vector2.ONE, 0.18).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
		tw.tween_property(p, "modulate:a", 1.0, 0.14)
	pop.call_deferred()
	return w


## A pact as a toggle in its own colour: dim with a coloured rim while left out, lit and glowing once taken.
static func _pact_style(b: Button, col: Color) -> void:
	for st in ["normal", "hover", "pressed", "hover_pressed", "disabled"]:
		var on: bool = st == "pressed" or st == "hover_pressed"
		var s := StyleBoxFlat.new()
		s.bg_color = col.darkened(0.42) if on else Color("1f1914").lerp(col, 0.07)
		s.border_color = col.lightened(0.25) if on else Color(col, 0.5)
		if st == "hover":
			s.bg_color = Color("1f1914").lerp(col, 0.16)
			s.border_color = col
		elif st == "hover_pressed":
			s.bg_color = col.darkened(0.32)
		s.set_border_width_all(2)
		s.border_width_left = 7  # a strip of the pact's colour on its left
		s.set_corner_radius_all(14)
		s.content_margin_left = 20
		s.content_margin_right = 16
		s.content_margin_top = 8
		s.content_margin_bottom = 8
		s.anti_aliasing = true
		if on:
			s.shadow_color = Color(col, 0.35)
			s.shadow_size = 8
		b.add_theme_stylebox_override(st, s)
	b.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	b.add_theme_color_override("font_color", col.lightened(0.55))
	b.add_theme_color_override("font_hover_color", Color.WHITE)
	b.add_theme_color_override("font_pressed_color", Color.WHITE)
	b.add_theme_color_override("font_hover_pressed_color", Color.WHITE)


static func _card(accent: Color) -> PanelContainer:
	var c := PanelContainer.new()
	c.add_theme_stylebox_override("panel", UITheme.card_box(accent))
	return c


## 12345 -> "12 345" (French thousands).
static func _num(n: int) -> String:
	var s := str(absi(n))
	var out := ""
	while s.length() > 3:
		out = " " + s.substr(s.length() - 3) + out
		s = s.substr(0, s.length() - 3)
	return ("-" if n < 0 else "") + s + out
