class_name UITest
extends Node
## Clicks through the real battle interface (not the game API) and reports PASS/FAIL.
## Launch: godot --path game -- --map=astrub_fields --uitest

var level: Level
var hud: Hud
var _results: Array = []
var shots_dir := ""


func _shot(name: String) -> void:
	if shots_dir == "" or DisplayServer.get_name() == "headless":
		return
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png("%s/%s.png" % [shots_dir, name])


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--shots="):
			shots_dir = a.trim_prefix("--shots=")
			DirAccess.make_dir_recursive_absolute(shots_dir)
	_run.call_deferred()


func _check(name: String, ok: bool, detail := "") -> void:
	_results.append([name, ok])
	print("[uitest] %s %s %s" % ["PASS" if ok else "FAIL", name, detail])


## Battlefield point -> screen point through the camera, recentring it first when the point is off screen.
func _world(p: Vector2) -> Vector2:
	var vis := get_viewport().get_visible_rect()
	# keep clear of the HUD strips too (top bar, wave button and spell bar at the bottom)
	var safe := Rect2(vis.position + Vector2(260, 160), vis.size - Vector2(520, 420))
	if not safe.has_point(level.world_to_screen(p)):
		level.cam_center = p
		level._apply_camera()
	return level.world_to_screen(p)


func _click(pos: Vector2, button := MOUSE_BUTTON_LEFT) -> void:
	var move := InputEventMouseMotion.new()
	move.position = pos
	get_viewport().push_input(move, true)
	for pressed in [true, false]:
		var ev := InputEventMouseButton.new()
		ev.button_index = button
		ev.pressed = pressed
		ev.position = pos
		get_viewport().push_input(ev, true)
	await get_tree().process_frame
	await get_tree().process_frame


func _run() -> void:
	await get_tree().create_timer(0.5).timeout
	hud = null
	for c in level.get_children():
		if c is Hud:
			hud = c
	_check("hud present", hud != null)
	_check("battle waits for the player", level.wave_index == -1 and level.enemies.is_empty())

	# slots must be drawn above the background
	await _shot("1_start")
	var slot: BuildSlot = level.slots[4]
	_check("slots drawn above background", slot.z_index > level.background.z_index, "slot z=%d bg z=%d" % [slot.z_index, level.background.z_index])

	# 1. click a slot -> class ring
	await _click(_world(slot.position))
	var ring: Control = hud._build_ring
	_check("click on slot opens class ring", ring != null)
	if ring == null:
		return _finish()
	await _shot("2_build_ring")
	var buttons := ring.get_children().filter(func(n): return n is Button)
	_check("ring shows the classes", buttons.size() >= 4, "%d buttons" % buttons.size())
	var enabled := buttons.filter(func(b): return not b.disabled)
	_check("affordable classes are clickable", enabled.size() > 0, "%d enabled with %d kamas" % [enabled.size(), level.kamas])

	# 2. pick the first affordable class
	var kamas_before := level.kamas
	(enabled[0] as Button).pressed.emit()
	await get_tree().process_frame
	_check("first click previews the tower (range shown, nothing built)", level.towers.is_empty() and level.kamas == kamas_before
		and level.range_ring.visible and hud._build_ghost != null)
	await _shot("2b_build_preview")
	(enabled[0] as Button).pressed.emit()
	await get_tree().process_frame
	_check("tower built from the ring", level.towers.size() == 1 and level.kamas < kamas_before)
	_check("tower panel opens after building", hud._panel != null)

	# 3. start the battle from the wave badge
	var badge: Button = null
	for c in hud.root.get_children():
		if c is Button and String(c.name).begins_with("wave_badge_"):
			badge = c
	_check("wave badge visible before the first wave", badge != null and badge.visible and (badge.get_node("title") as Label).text.begins_with("Lancer"),
		(badge.get_node("title") as Label).text if badge else "")
	_check("wave badge is the biggest action (at least 600 px wide)", badge != null and badge.size.x >= 600.0, str(badge.size) if badge else "")
	if badge:
		badge.pressed.emit()
	await get_tree().process_frame
	_check("first wave starts on click", level.wave_index == 0)
	await get_tree().process_frame
	_check("early call locked outside the last %ds" % int(Level.EARLY_CALL_WINDOW), badge == null or (badge.disabled == (level.seconds_to_next_wave() > Level.EARLY_CALL_WINDOW)), "%.1fs" % level.seconds_to_next_wave())
	var idx := level.wave_index
	level.start_next_wave(true)
	_check("start_next_wave(early) refused outside the window", level.seconds_to_next_wave() <= Level.EARLY_CALL_WINDOW or level.wave_index == idx)
	await _shot("2b_wave_button")
	# the early call opens: the button turns green, shows the live bonus, and the player is told (EX-259)
	if badge and level.wave_index + 1 < level.waves.size():
		level._next_wave_at = level.time + Level.EARLY_CALL_WINDOW - 0.4
		await get_tree().process_frame
		await get_tree().process_frame
		var toast := hud.root.get_node_or_null("early_call_toast")
		var sub: String = (badge.get_node("sub") as Label).text
		_check("early call opening is notified (toast, green face, live bonus)", toast != null and not badge.disabled and hud._wave_state == "call"
			and sub.contains("kamas") and level.early_call_bonus() > 0, sub)
		await get_tree().create_timer(0.5, true, false, true).timeout
		await _shot("2b_wave_call")
	hud._on_early_bonus(42)
	await get_tree().create_timer(0.35).timeout
	await _shot("2c_early_bonus")
	# item drop, bag and equipment (EX-162..164)
	# a mini-boss's drop goes to the bag and into the item collection of the main menu (EX-328)
	var seen_before: int = (Save.data["seen_items"] as Array).size()
	var dropper := Enemy.new()
	dropper.id = "__none__"
	dropper.position = level.towers[0].position
	level._drop_item(dropper)
	dropper.free()
	var iid: String = String(level.bag.back()) if not level.bag.is_empty() else ""
	_check("a dropped item joins the bag and the collection", iid != "" and Save.data["seen_items"].has(iid), "%s (%d -> %d)" % [iid, seen_before, (Save.data["seen_items"] as Array).size()])
	await get_tree().create_timer(0.5, true, false, true).timeout
	await _shot("2d_item_drop")
	await get_tree().create_timer(3.5, true, false, true).timeout
	await _shot("2e_bag")
	# drag the item from the bag and drop it on the tower (EX-180)
	var drop_at := _world(level.towers[0].position + Vector2(0, -170))  # on the character's body, not its feet (EX-203)
	get_viewport().warp_mouse(drop_at)
	hud._item_ui._start_drag(iid)
	await get_tree().process_frame
	var rel := InputEventMouseButton.new()
	rel.button_index = MOUSE_BUTTON_LEFT
	rel.pressed = false
	rel.position = drop_at
	get_viewport().push_input(rel, true)
	await get_tree().process_frame
	_check("item equipped from the bag", level.towers[0].item == iid and not level.bag.has(iid), iid)
	await get_tree().create_timer(0.6).timeout
	await _shot("2f_item_on_tower")

	# 4. select the tower, upgrade it twice, then the branch choice appears
	hud._close_menus()
	level.kamas = 5000
	var t: Tower = level.towers[0]
	await _click(_world(t.position))
	_check("click on tower opens panel", hud._panel != null)
	for step in 2:
		var up := _find_button(hud._panel, "Améliorer")
		if up:
			up.pressed.emit()
			await get_tree().process_frame
	_check("tower upgraded to level 2", t.lvl == 2, "lvl=%d" % t.lvl)
	var choices := _find_buttons(hud._panel, "Améliorer")
	_check("branch comparison shows two choices at level 2", choices.size() == 2, "%d" % choices.size())
	await _shot("3_branch_choice")
	# level 5 and its masteries (EX-166)
	level.upgrade_tower(t, "A")
	level.upgrade_tower(t, "A")
	var sk: Array = t.skill_keys()
	if not sk.is_empty():
		t.learn_skill(String(sk[0]))
	hud._refresh_panel()
	await get_tree().create_timer(0.4).timeout
	_check("level 5 masteries offered and learnable", t.lvl == 4 and not sk.is_empty() and t.skill_rank(String(sk[0])) == 1, "%d" % sk.size())
	await _shot("3b_skills")
	# whole battlefield: road markers (entries, exit)
	hud._close_menus()
	level.zoom_target = level.zoom_min()
	await get_tree().create_timer(1.2).timeout
	await _shot("4_overview")
	# 5b. a wounded monster up close: its health pill must be coloured, never a white dash (EX-210)
	if not level.finished and level.wave_index < level.waves.size() - 1 and level.enemies.is_empty():
		level.start_next_wave()
	for i in 60:
		if level.enemies.any(func(e): return is_instance_valid(e) and e.alive and e.on_field()):
			break
		await get_tree().create_timer(0.25).timeout
	for e in level.enemies:
		if is_instance_valid(e) and e.alive:
			e.take_damage(e.max_hp * 0.35, "neutre", null)
	var hurt: Enemy = null
	for e in level.enemies:
		if is_instance_valid(e) and e.alive and e.on_field():
			hurt = e
			break
	if hurt:
		level.zoom_target = 2.0
		level.zoom = 2.0
		level.cam_center = hurt.position
		await get_tree().create_timer(0.4).timeout
		await _shot("4b_wounded")
		# 5c. the states shown on the monsters by the client's clips (EX-385): one state per monster in view
		var states := [[{"type": "slow", "pct": 30, "dur": 20}], [{"type": "dot", "dmg": 1, "dur": 20}],
			[{"type": "stun", "dur": 20}], [{"type": "vuln", "pct": 10, "dur": 20, "el": "all"}], [{"type": "dot", "dmg": 1, "dur": 20}]]
		var els := ["neutre", "feu", "neutre", "neutre", "terre"]
		for i in 24:  # enough monsters out for one state each
			if level.enemies.filter(func(e): return is_instance_valid(e) and e.alive and e.on_field()).size() >= 5:
				break
			await get_tree().create_timer(0.25).timeout
		var marked := 0
		var centre := Vector2.ZERO
		for e in level.enemies:
			if is_instance_valid(e) and e.alive and e.on_field() and marked < states.size():
				e.def["dodge_mp"] = 0
				e.apply_effects(states[marked], null, els[marked])
				centre += e.position
				marked += 1
		var shown := 0
		for e in level.enemies:
			if is_instance_valid(e):
				shown += e._state_fx.size()
		# the attack's icon (leftmost over the tower) shows it recharging after each cast (EX-391)
		var peak := 0.0
		var tw0: Tower = null
		for i in 40:  # a tower with monsters in its range
			for tt in level.towers:
				if not level.enemies_in_radius(tt.position, tt.range_px).is_empty():
					tw0 = tt
			if tw0:
				break
			await get_tree().create_timer(0.1).timeout
		if tw0:
			for i in 60:
				peak = maxf(peak, tw0.spell_cooldown_ratio(String(tw0.ldef["attack"])))
				await get_tree().create_timer(0.05).timeout
		_check("attack icon shows its recharge", tw0 == null or peak > 0.2, "pic %.2f" % peak)
		_check("monster states shown by their clips", marked == 0 or shown >= marked, "%d états, %d clips" % [marked, shown])
		if marked > 0:
			level.cam_center = centre / marked
		level.zoom_target = 2.6
		level.zoom = 2.6
		await get_tree().create_timer(0.7).timeout
		await _shot("4c_states")
	# 6. a map element, forced ready: it activates and plays its effect (EX-167, EX-188)
	if not level.interactives.is_empty():
		var mi: MapInteractive = level.interactives[0]
		level.zoom_target = 1.0
		level.cam_center = mi.position
		mi.ready_at = 0.0
		await get_tree().create_timer(0.8).timeout
		await _shot("5_marker_ready")
		# three monsters walk into its area; the cursor goes on the element: they light up and are counted
		if mi.zoned():
			level.cam_center = mi.target
			level._apply_camera()
			for pid in level.paths:
				var pl: PathLine = level.paths[pid]
				var off := pl.closest_offset(mi.target)
				if pl.point_at(off).distance_to(mi.target) < 2.0:
					for k in 3:
						level.spawn_enemy(String(level.waves[0]["groups"][0]["monster"]), pl, off - 60.0 + 50.0 * k, 200.0)  # sturdy: the towers must not kill them before the count
					break
		hud._mouse = mi.position + mi._marker()
		await get_tree().create_timer(0.5).timeout
		await _shot("5_marker_hover")
		if mi.zoned():
			_check("map element: hovered, it counts the monsters in its area", mi.hovered and mi.in_zone >= 3 and hud._mi_hint.visible and hud._mi_desc.text.contains("dans la zone"), "%d : %s" % [mi.in_zone, hud._mi_desc.text.right(28)])
		hud._mouse = Vector2(-1000, -1000)
		await get_tree().process_frame
		if mi.zoned():
			# its area is centred on a road, close to the object, and what it lights up is what it will touch
			var off_road := INF
			for pid in level.paths:
				var pl: PathLine = level.paths[pid]
				off_road = minf(off_road, pl.point_at(pl.closest_offset(mi.target)).distance_to(mi.target))
			_check("map element: its area is centred on a road, near the object", off_road < 2.0 and mi.target.distance_to(mi.position) <= 320.0,
				"%d px de la route, objet a %d px" % [off_road, mi.target.distance_to(mi.position)])
			_check("map element: area drawn on the ground", mi._ground != null and mi._ground.is_inside_tree() and mi._ground.z_index < 0)
		_check("map element activates", mi.activate(), String(mi.data.get("id", "")))
		await get_tree().create_timer(0.25).timeout
		await _shot("5_interactive_a")
		await get_tree().create_timer(0.35).timeout
		await _shot("5_interactive_b")
	# player spells: the time left shows on the icon to the tenth of a second (EX-251)
	if (hud._spell_buttons["colere"] as Control).visible:
		level._spell_cd["colere"] = 12.34
		await get_tree().process_frame
		await get_tree().process_frame
		var secs: String = (hud._spell_buttons["colere"].get_node("secs") as Label).text
		_check("spell icon shows tenths of a second", secs.length() >= 4 and secs.contains(",") and secs.begins_with("12"), secs)
		level._spell_cd["colere"] = 0.0
	# the hero's special spell has its button, casts, and shows its recharge (EX-254)
	if level.hero:
		_check("hero special button present", hud._special_btn != null and not level.hero.special().is_empty(), String(level.hero.special().get("name", "")))
		if hud._special_btn:
			level.hero.special_cd = 0.0
			hud._cast_special()
			await get_tree().process_frame
			await get_tree().process_frame
			var left: String = (hud._special_btn.get_node("secs") as Label).text
			_check("hero special casts from its button and shows tenths", level.hero.special_cd > 1.0 and left.contains(","), left)
			await get_tree().create_timer(0.45).timeout
			await _shot("5c_special")
	# the pause to think (EX-298): the pause button stops the battle under a veil, building still works
	hud._close_menus()
	hud._toggle_pause()
	await get_tree().process_frame
	await get_tree().process_frame
	_check("pause button: battle stopped, veil and menu button, no menu yet", get_tree().paused and hud._tactical != null and hud._pause == null
		and _find_buttons(hud._tactical, I18n.t("Menu")).size() == 1)
	var t_before := level.time
	var free_slot: BuildSlot = null
	for s2 in level.slots:
		if s2.tower == null:
			var sp: Vector2 = _world(s2.position)
			if Rect2(Vector2(300, 300), get_viewport().get_visible_rect().size - Vector2(700, 600)).has_point(sp):
				free_slot = s2
				break
	if free_slot:
		await _click(_world(free_slot.position))
		var pring: Control = hud._build_ring
		var ring_ok := pring != null
		var pbtn: Array = pring.get_children().filter(func(n): return n is Button and not n.disabled) if pring else []
		var n_towers := level.towers.size()
		if not pbtn.is_empty():
			(pbtn[0] as Button).pressed.emit()
			await get_tree().process_frame
			(pbtn[0] as Button).pressed.emit()
			await get_tree().process_frame
		_check("a tower can be built during the pause", ring_ok and level.towers.size() == n_towers + 1, "%d -> %d" % [n_towers, level.towers.size()])
		await get_tree().create_timer(0.3, true, false, true).timeout
		await _shot("6a_tactical_pause")
	_check("the battle stays still during the pause", is_equal_approx(level.time, t_before))
	_find_buttons(hud._tactical, I18n.t("Menu"))[0].pressed.emit()
	await get_tree().process_frame
	await get_tree().process_frame
	var labels: Array = _find_buttons(hud._pause, "").map(func(b): return String((b as Button).get_meta("label", (b as Button).text)))
	var endless := level.map.has("ultimate")
	_check("pause screen opens and stops the game", get_tree().paused and labels.size() >= 4 and labels.has("Reprendre")
		and (labels.has("Abandonner la course") if endless else labels.has("Recommencer la carte")), ", ".join(PackedStringArray(labels)))
	if not endless:
		# a battle under way can be left and picked up later; one that has not started has nothing to keep (EX-255)
		_check("pause screen offers to leave and resume later", labels.has("Quitter (reprendre plus tard)") == level.can_resume_later())
	await _shot("6_pause")
	hud._toggle_pause()
	await get_tree().process_frame
	_check("pause screen closes", not get_tree().paused and hud._pause == null)
	await _item_guide_and_dofus()
	_finish()


## Ganymède's pages on the first item (EX-318) and the card of an Ultimate Dofus (EX-319), shown directly.
func _item_guide_and_dofus() -> void:
	var g := Ganymede.new()
	g.pages = Ganymede.ITEM_PAGES
	hud.root.add_child(g)
	await get_tree().create_timer(2.5, true, false, true).timeout
	await _shot("7_ganymede_item")
	_check("Ganymède explains the first item and pauses the battle", get_tree().paused and g.pages == Ganymede.ITEM_PAGES)
	g._close()
	await get_tree().create_timer(0.8, true, false, true).timeout
	get_tree().paused = false
	var keep: Dictionary = Ultimate.run.duplicate(true)
	Ultimate.start_run("UITESTDF", [])
	var key := Ultimate.drop_dofus()
	hud._on_dofus(key, Vector2.ZERO)
	await get_tree().create_timer(0.6, true, false, true).timeout
	await _shot("7_dofus_card")
	_check("an Ultimate boss's Dofus shows its card", key != "")
	Ultimate.run = keep


func _find_button(root: Node, prefix: String) -> Button:
	var all := _find_buttons(root, prefix)
	return all[0] if not all.is_empty() else null


func _find_buttons(root: Node, prefix: String) -> Array:
	var out: Array = []
	if root == null:
		return out
	for n in root.find_children("*", "Button", true, false):
		if (n as Button).text.begins_with(prefix):
			out.append(n)
	return out


func _finish() -> void:
	var failed := _results.filter(func(r): return not r[1]).size()
	print("[uitest] RESULT %d/%d passed" % [_results.size() - failed, _results.size()])
	get_tree().quit(1 if failed else 0)
