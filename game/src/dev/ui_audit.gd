extends Node
## Development (--uiaudit, EX-386): walks the whole interface — every page of the main menu, its windows (the
## Ultimate mode's, the choice of a profile's icon, a monster's sheet, the options, the preparation screens) and
## the battle screen (the HUD, the build ring, the pause screen) — and checks on each what the player sees:
##   hors_ecran   a text or a button that goes past the edge of the window (or of the scroll area holding it)
##   deborde      a control past the frame it sits in: the container laying it out, or the panel or button it was
##                placed in (its content does not fit); a caption set under its button on purpose carries the
##                meta "outside_ok"
##   chevauche    two buttons on top of each other
##   texte_coupe  a text cut short ("…" or clipped)
##   curseur      a text field whose caret would not show (too thin or transparent, EX-384)
## One line "[uiaudit] <scene> <kind> <path> <detail>" per problem, then "[uiaudit] RESULT n". Light: no capture
## unless --shots=<dir>, about a second per scene. It first checks itself on a trap page holding one problem of
## each kind ("autotest"). tools/audit/ui_audit.py runs it on the PC, phone and 4:3 shapes at once.
##     godot --path . -- --uiaudit [--touch --window=2400x1080] [--shots=dir]

var menu: Control
var shots_dir := ""
var _issues := 0
var _seen := {}
var _walked := 0


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--shots="):
			shots_dir = a.trim_prefix("--shots=")
			DirAccess.make_dir_recursive_absolute(shots_dir)
	_run.call_deferred()


func _wait(sec: float) -> void:
	await get_tree().create_timer(sec, true, false, true).timeout


func _run() -> void:
	await _wait(1.6)
	var vp := get_viewport().get_visible_rect().size
	print("[uiaudit] vue %s, fenêtre %s" % [vp, get_tree().root.size])
	await _selftest(vp)
	# ---- the pages of the main menu
	for p in ["home", "campagne", "classes", "bestiaire", "objets", "etoiles", "succes", "ultime", "profils"]:
		if p in ["etoiles", "succes", "ultime"]:
			menu.call("_open_page", p)
		else:
			menu.call("show_page", p)
		await _wait(1.1)
		await _scene("page_" + p, menu.get("_pages")[p])
	# ---- the Ultimate page with no run going on: its form is in the page, the buttons at the bottom (records,
	# milestones, last runs) must show without scrolling (EX-412)
	var kept_run: Dictionary = Ultimate.run
	Ultimate.run = {}
	menu.call("_open_page", "ultime")
	await _wait(1.1)
	var up: Node = menu.get("_pages")["ultime"]
	await _scene("page_ultime_sans_course", up)
	var more := up.find_child("UltimateMore", true, false) as Control
	if more and not UITheme.is_touch():  # a phone scrolls with the thumb; a 16:9 or 4:3 screen must not have to
		var sc: Node = more.get_parent()
		while sc and not (sc is ScrollContainer):
			sc = sc.get_parent()
		var shown := (sc as Control).get_global_rect() if sc else get_viewport().get_visible_rect()
		if not shown.grow(2.0).encloses(more.get_global_rect()):
			_report("page_ultime_sans_course", "sous_le_pli", "UltimateMore", "%s hors de %s : il faut défiler" % [_rect(more.get_global_rect()), _rect(shown)])
	Ultimate.run = kept_run
	# ---- the confirmation before giving up a run (EX-411): Cancel leaves the run as it was
	var stage_before := int(Ultimate.run.get("stage", 0))
	var cd := UITheme.confirm_abandon_run(menu, func(): _report("confirmation_abandon", "abandon", "ConfirmOk", "l'action a eu lieu sans confirmation"))
	await _wait(0.6)
	await _scene("confirmation_abandon", cd)
	(cd.find_child("ConfirmCancel", true, false) as Button).pressed.emit()
	await _wait(0.2)
	if is_instance_valid(cd) and not cd.is_queued_for_deletion() or int(Ultimate.run.get("stage", 0)) != stage_before:
		_report("confirmation_abandon", "annuler", "ConfirmCancel", "Annuler n'a pas refermé la fenêtre ou a touché la course")
	# ---- the Ultimate mode's windows (EX-379, EX-380)
	menu.call("_open_page", "ultime")
	await _wait(0.9)
	for b in ["RecordsOpen", "MilestonesOpen", "HistoryOpen", "NewRunOpen"]:
		var ob := (menu.get("_pages")["ultime"] as Node).find_child(b, true, false) as Button
		if ob == null or ob.disabled:
			continue
		ob.pressed.emit()
		await _wait(0.7)
		var md := menu.find_child("UltimateModal", true, false) as Control
		if md:
			await _scene("ultime_" + b, md)
			md.queue_free()
			await _wait(0.2)
	# ---- a profile's icons (EX-383)
	menu.call("show_page", "profils")
	await _wait(0.9)
	var avb := (menu.get("_pages")["profils"] as Node).find_child("Avatar", true, false) as Button
	if avb:
		avb.pressed.emit()
		await _wait(0.6)
		var ip: Control = menu.get("_icon_picker")
		if is_instance_valid(ip):
			await _scene("profil_icones", ip)
			ip.queue_free()
	# ---- a monster's sheet (EX-370)
	menu.call("show_page", "bestiaire")
	await _wait(0.9)
	var beast := String(DB.monsters.keys()[0]) if not DB.monsters.is_empty() else ""
	if beast != "":
		menu.call("_open_beast_sheet", menu.get("_pages")["bestiaire"], beast)
		await _wait(0.6)
		var bs: Control = menu.get("_beast_sheet")
		if is_instance_valid(bs):
			await _scene("fiche_monstre", bs)
			bs.queue_free()
	# ---- a class's sheet (EX-426): a summoner and a class with a passive, the two fullest
	menu.call("show_page", "classes")
	await _wait(0.9)
	for ck in ["osamodas", "sacrieur"]:
		menu.call("_open_class_sheet", menu.get("_pages")["classes"], ck)
		await _wait(0.6)
		var cs: Control = menu.get("_class_sheet")
		if is_instance_valid(cs):
			await _scene("fiche_classe_" + ck, cs)
			cs.queue_free()
	# ---- the options
	var om := OptionsMenu.open(menu)
	await _wait(0.7)
	await _scene("options", om)
	om.queue_free()
	# ---- the preparation screens: a campaign map, the Ultimate mode's
	for id in ["astrub_fields", Ultimate.MAP_ID]:
		menu.call("_open_team_select", id)
		await _wait(1.1)
		await _scene("equipe_" + id, menu.get("_pages")["equipe"])
	# ---- the battle screen
	reparent(get_tree().root)  # the menu goes away with the battle: this audit stays
	Game.start_map("astrub_fields")
	var level: Node = null
	for i in 60:
		await _wait(0.25)
		level = Game.scene() if Game.scene() is Level else null
		if level and level.is_node_ready():
			break
	if level == null:
		_report("combat", "absent", "", "la carte ne s'est pas ouverte")
		return _finish()
	await _wait(1.5)
	var hud: Hud = null
	for c in level.get_children():
		if c is Hud:
			hud = c
	await _scene("combat_hud", hud)
	hud.call("_open_build_ring", level.get("slots")[4])
	await _wait(0.5)
	await _scene("combat_anneau", hud)
	hud.call("_close_menus")
	hud.call("_open_menu")
	await _wait(0.6)
	await _scene("combat_pause", hud)
	_finish()


## A trap page the audit must catch (one problem of each kind), so that a silent audit means a sound interface.
func _selftest(vp: Vector2) -> void:
	var trap := Control.new()
	trap.name = "Piege"
	trap.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	menu.add_child(trap)
	var cut := Label.new()
	cut.text = "Un texte bien trop long pour sa place"
	cut.clip_text = true
	cut.position = Vector2(100, 100)
	cut.size = Vector2(60, 40)
	trap.add_child(cut)
	var off := Button.new()
	off.text = "Dehors"
	off.position = Vector2(vp.x - 40, 300)
	trap.add_child(off)
	for i in 2:
		var b := Button.new()
		b.text = "Dessus %d" % i
		b.position = Vector2(400 + i * 10, 400)
		b.size = Vector2(200, 60)
		trap.add_child(b)
	var box := Panel.new()
	box.position = Vector2(100, 600)
	box.size = Vector2(80, 50)
	trap.add_child(box)
	var wide := Label.new()
	wide.text = "Un libellé qui dépasse sa boîte"
	box.add_child(wide)
	var le := LineEdit.new()
	le.position = Vector2(100, 800)
	le.size = Vector2(300, 50)
	le.add_theme_constant_override("caret_width", 1)
	trap.add_child(le)
	await get_tree().process_frame
	var before := _issues
	var kinds := {}
	var seen := _seen.duplicate()
	await _scene("autotest", trap)
	for k in _seen:
		if not seen.has(k):
			kinds[String(k).split("|")[1]] = true
	var want := ["texte_coupe", "hors_ecran", "chevauche", "deborde", "curseur"]
	var missed := want.filter(func(w): return not kinds.has(w))
	print("[uiaudit] autotest %s %s" % ["PASS" if missed.is_empty() else "FAIL, non vus :", ", ".join(missed)])
	_issues = before + (1 if not missed.is_empty() else 0)
	trap.queue_free()


func _finish() -> void:
	print("[uiaudit] RESULT %d" % _issues)
	get_tree().paused = false
	get_tree().quit(1 if _issues > 0 else 0)


func _report(scene: String, kind: String, path: String, detail: String) -> void:
	var key := "%s|%s|%s" % [scene, kind, path]
	if _seen.has(key):
		return
	_seen[key] = true
	_issues += 1
	print("[uiaudit] %s %s %s %s" % [scene, kind, path, detail])


# ------------------------------------------------------------------ the checks
func _scene(scene: String, root: Node) -> void:
	if root == null or not is_instance_valid(root):
		_report(scene, "absent", "", "")
		return
	await RenderingServer.frame_post_draw
	if shots_dir != "":
		get_viewport().get_texture().get_image().save_png("%s/%s.png" % [shots_dir, scene])
	var view := get_viewport().get_visible_rect().grow(2.0)
	var buttons: Array = []  # [BaseButton, visible rect]
	_walked = 0
	var before := _issues
	_walk(scene, root, root, Rect2(-1e6, -1e6, 2e6, 2e6), view, buttons)
	for i in buttons.size():
		for j in range(i + 1, buttons.size()):
			var a: Array = buttons[i]
			var b: Array = buttons[j]
			var ra: Rect2 = a[1]
			var rb: Rect2 = b[1]
			if not ra.intersects(rb):
				continue
			if (a[0] as Node).is_ancestor_of(b[0]) or (b[0] as Node).is_ancestor_of(a[0]):
				continue
			var inter := ra.intersection(rb).get_area()
			if inter > 40.0 and inter > 0.08 * minf(ra.get_area(), rb.get_area()):
				_report(scene, "chevauche", _path(root, a[0]), "avec %s (%d px²)" % [_path(root, b[0]), int(inter)])
	print("[uiaudit] — %s : %d contrôles vus, %d boutons, %d problème(s)" % [scene, _walked, buttons.size(), _issues - before])


func _walk(scene: String, root: Node, n: Node, clip: Rect2, view: Rect2, buttons: Array) -> void:
	if n is CanvasItem and (not (n as CanvasItem).visible or (n as CanvasItem).modulate.a < 0.05):
		return
	if (n is CanvasLayer or n is Window) and n != root:
		return
	var child_clip := clip
	if n is Control:
		var c := n as Control
		var r := c.get_global_rect()
		if r.size.x < 1.0 or r.size.y < 1.0:
			return
		var seen_r := r.intersection(clip)
		_walked += 1
		var shown := seen_r.get_area() > 1.0
		var texty := c is BaseButton or c is Label or c is LineEdit or c is RichTextLabel
		if shown and texty and c.mouse_filter != Control.MOUSE_FILTER_IGNORE or shown and (c is Label or c is RichTextLabel):
			if not view.encloses(seen_r) and r.size.x < view.size.x and r.size.y < view.size.y:
				_report(scene, "hors_ecran", _path(root, c), "%s hors de %s" % [_rect(seen_r), _rect(view)])
		# past the frame drawn around it: a container that lays it out, or a panel / button it was placed in by hand
		var p := c.get_parent() as Control
		var framed := p != null and not c.has_meta("outside_ok") and ((p is Container and not (p is ScrollContainer)) or p is Panel or p is PanelContainer or p is BaseButton)
		if shown and framed and c.scale.is_equal_approx(Vector2.ONE) and not c.top_level and c.mouse_filter != Control.MOUSE_FILTER_IGNORE or shown and framed and (c is Label or c is BaseButton) and c.scale.is_equal_approx(Vector2.ONE):
			if not p.get_global_rect().grow(3.0).encloses(r) and p.size.x > 1.0:
				_report(scene, "deborde", _path(root, c), "%s dans %s" % [_rect(r), _rect(p.get_global_rect())])
		if shown:
			_text_checks(scene, root, c)
			if c is BaseButton and not (c as BaseButton).disabled:
				buttons.append([c, seen_r])
		if c.clip_contents or c is ScrollContainer:
			child_clip = clip.intersection(r)
	for ch in n.get_children():
		_walk(scene, root, ch, child_clip, view, buttons)


func _text_checks(scene: String, root: Node, c: Control) -> void:
	if c is LineEdit:
		var le := c as LineEdit
		var cw := le.get_theme_constant("caret_width")
		var cc := le.get_theme_color("caret_color")
		if cw < 2 or cc.a < 0.6:
			_report(scene, "curseur", _path(root, c), "épaisseur %d, couleur %s" % [cw, cc.to_html()])
		return
	var text := ""
	var cut := false
	var avail := c.size.x
	if c is Label:
		var l := c as Label
		text = l.text
		if l.autowrap_mode != TextServer.AUTOWRAP_OFF:
			if l.max_lines_visible > 0 and l.get_line_count() > l.max_lines_visible:
				_report(scene, "texte_coupe", _path(root, c), "« %s » : %d lignes sur %d" % [text.left(40), l.get_line_count(), l.max_lines_visible])
			return
		cut = l.clip_text or l.text_overrun_behavior != TextServer.OVERRUN_NO_TRIMMING
		var sb := l.get_theme_stylebox("normal")
		if sb:
			avail -= sb.get_margin(SIDE_LEFT) + sb.get_margin(SIDE_RIGHT)
	elif c is Button:
		var b := c as Button
		text = b.text
		cut = b.clip_text or b.text_overrun_behavior != TextServer.OVERRUN_NO_TRIMMING
		var sb := b.get_theme_stylebox("normal")
		if sb:
			avail -= sb.get_margin(SIDE_LEFT) + sb.get_margin(SIDE_RIGHT)
		if b.icon:
			avail -= b.get_theme_constant("h_separation") + float(b.icon.get_width()) * minf(1.0, b.size.y / maxf(1.0, float(b.icon.get_height())))
	if not cut or text.strip_edges() == "":
		return
	var font := c.get_theme_font("font")
	var fs := c.get_theme_font_size("font_size")
	var w := 0.0
	for line in text.split("\n"):
		w = maxf(w, font.get_string_size(line, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x)
	if w > avail + 1.5:
		_report(scene, "texte_coupe", _path(root, c), "« %s » : %d px pour %d" % [text.left(40), int(w), int(avail)])


func _path(root: Node, n: Node) -> String:
	var parts: Array = []
	var x := n
	while x and x != root and parts.size() < 6:
		parts.push_front(String(x.name) if not String(x.name).begins_with("@") else x.get_class())
		x = x.get_parent()
	return "/".join(parts) if not parts.is_empty() else String(root.name)


func _rect(r: Rect2) -> String:
	return "(%d,%d %dx%d)" % [r.position.x, r.position.y, r.size.x, r.size.y]
