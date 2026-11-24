extends Node2D
## Internal tool: inspect how a spell is played, piece by piece, straight from data/spell_catalog.json.
## Launch: godot --path game -- --preview   (click on the stage to move the target)

const VALIDATED := ["cra", "feca", "enutrof", "osamodas"]

var caster: FlashSprite
var target: FlashSprite
var caster_pos := Vector2(1150, 860)
var target_pos := Vector2(1550, 1050)
var entry: Dictionary = {}
var class_key := "cra"
var _class_box: OptionButton
var _list: ItemList
var _info: RichTextLabel
var _used_only: CheckBox
var _ids: Array = []
var _frame_label: Label
var _dot_t := -1.0
var _flight_sample := SpellVisual.new()


func _ready() -> void:
	var ui := CanvasLayer.new()
	add_child(ui)
	var root := Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.theme = UITheme.get_theme()
	ui.add_child(root)

	var side := PanelContainer.new()
	side.position = Vector2(20, 20)
	side.custom_minimum_size = Vector2(620, 1400)
	root.add_child(side)
	var v := VBoxContainer.new()
	side.add_child(v)
	v.add_child(UITheme.label("Catalogue des sorts", 32, UITheme.GOLD))
	_class_box = OptionButton.new()
	var keys: Array = VALIDATED + DB.class_order.filter(func(k): return not VALIDATED.has(k))
	for k in keys:
		_class_box.add_item(("✔ " if VALIDATED.has(k) else "") + String(DB.classes[k]["name"]))
		_class_box.set_item_metadata(_class_box.item_count - 1, k)
	_class_box.item_selected.connect(func(i): class_key = _class_box.get_item_metadata(i); _fill_list())
	v.add_child(_class_box)
	_used_only = CheckBox.new()
	_used_only.text = "Seulement les sorts utilisés par les tours"
	_used_only.button_pressed = true
	_used_only.toggled.connect(func(_b): _fill_list())
	v.add_child(_used_only)
	_list = ItemList.new()
	_list.custom_minimum_size = Vector2(580, 520)
	_list.item_selected.connect(func(i): _select(_ids[i]))
	v.add_child(_list)
	_info = RichTextLabel.new()
	_info.bbcode_enabled = true
	_info.custom_minimum_size = Vector2(580, 640)
	_info.add_theme_font_size_override("normal_font_size", 20)
	v.add_child(_info)

	var bar := HBoxContainer.new()
	bar.position = Vector2(680, 1300)
	bar.add_theme_constant_override("separation", 12)
	root.add_child(bar)
	for b in [["Personnage", _play_caster], ["Projectile", _play_flight], ["Trajectoire", _play_path],
			["Impact", _play_impact], ["Séquence complète", _play_full]]:
		var btn := Button.new()
		btn.text = b[0]
		btn.custom_minimum_size.y = 72
		btn.pressed.connect(b[1])
		bar.add_child(btn)
	var spd := HSlider.new()
	spd.min_value = 0.1
	spd.max_value = 1.0
	spd.step = 0.05
	spd.value = 1.0
	spd.custom_minimum_size = Vector2(260, 60)
	spd.value_changed.connect(func(x): Engine.time_scale = x)
	bar.add_child(UITheme.label("Vitesse", 24))
	bar.add_child(spd)
	_frame_label = UITheme.outlined("", 26)
	_frame_label.position = Vector2(680, 40)
	root.add_child(_frame_label)
	var help := UITheme.outlined("Clic sur la scène : placer la cible", 22, UITheme.PARCHMENT)
	help.position = Vector2(680, 1250)
	root.add_child(help)

	caster = FlashSprite.new()
	caster.position = caster_pos
	add_child(caster)
	target = FlashSprite.new()
	target.enable_effects()
	target.set_atlas(DB.monster_atlas(1558))
	target.play("static_R", true, true)
	add_child(target)
	_fill_list()
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--shots="):
			_autoshots.call_deferred(a.trim_prefix("--shots="))


## Plays the full sequence of every spell used by the four reference classes and captures it.
func _autoshots(dir: String) -> void:
	DirAccess.make_dir_recursive_absolute(dir)
	for ci in _class_box.item_count:
		class_key = _class_box.get_item_metadata(ci)
		if not VALIDATED.has(class_key):
			continue
		_class_box.select(ci)
		_fill_list()
		for i in _ids.size():
			_list.select(i)
			_select(_ids[i])
			target_pos = caster_pos + Vector2(420, 190)
			await get_tree().create_timer(0.3).timeout
			_play_full()
			var launch := float(entry.get("cast", {}).get("launch_frame", 0)) / 60.0
			var elapsed := 0.0
			for step in [["1_lancer", launch * 0.6], ["2_lacher", launch + 0.1], ["3_vol", launch + 0.35], ["4_impact", launch + 0.9]]:
				await get_tree().create_timer(maxf(0.02, step[1] - elapsed)).timeout
				elapsed = maxf(elapsed, step[1])
				await RenderingServer.frame_post_draw
				get_viewport().get_texture().get_image().save_png("%s/%s_%s_%s.png" % [dir, class_key, entry["id"], step[0]])
			await get_tree().create_timer(2.0).timeout
			_clear_visuals()
	get_tree().quit()


func _fill_list() -> void:
	_list.clear()
	_ids.clear()
	var used := _used_ids(class_key)
	var ids: Array = []
	for sid in DB.catalog:
		var e: Dictionary = DB.catalog[sid]
		if e.get("class") == class_key and (not _used_only.button_pressed or used.has(int(sid))):
			ids.append(sid)
	ids.sort_custom(func(a, b): return String(DB.catalog[a]["name"]) < String(DB.catalog[b]["name"]))
	for sid in ids:
		var e: Dictionary = DB.catalog[sid]
		_list.add_item("%s  ·  %s" % [e["name"], e.get("visual", {}).get("kind", "?")])
		_ids.append(sid)
	caster.set_atlas(DB.outfit_atlas(String(DB.classes[class_key]["levels"][0]["outfit"])))
	caster.play("static_R", true, true)
	if not _ids.is_empty():
		_list.select(0)
		_select(_ids[0])


func _used_ids(key: String) -> Dictionary:
	var out := {}
	var c: Dictionary = DB.classes[key]
	var levels: Array = c["levels"] + c["branches"]["A"]["levels"] + c["branches"]["B"]["levels"]
	for lv in levels:
		for sk in [lv["attack"]] + Array(lv.get("spells", [])):
			out[int(DB.spells[sk].get("dofus", -1))] = true
	return out


func _select(sid: String) -> void:
	entry = DB.catalog[sid]
	var vis: Dictionary = entry.get("visual", {})
	var cast: Dictionary = entry.get("cast", {})
	var t := ""
	t += "[b][color=#e8c070]%s[/color][/b] — %s\n" % [entry["name"], entry["class_name"]]
	t += "Sort Dofus n° %s · éléments %s\n\n" % [entry["id"], ", ".join(entry.get("elements", []))]
	t += "[color=#e8c070]Lancement[/color]\n  animation [b]%s[/b] (%s)\n  lâcher à l'image %s / %s — %s\n\n" % [
		cast.get("anim"), cast.get("source", ""), cast.get("launch_frame"), cast.get("frames"), cast.get("launch_source", "")]
	t += "[color=#e8c070]Visuel[/color]\n  type [b]%s[/b]%s (SpriteInfos %s)\n  clip %s · lit cellFrom/cellTo : %s\n" % [
		vis.get("kind"), " orienté" if vis.get("rotate") else "", vis.get("raw"), vis.get("swf"), vis.get("clip_reads_cells")]
	var variants: Dictionary = entry.get("timing", {}).get("variants", {})
	var geo: Array = []
	for k in variants:
		if String(k).begins_with("_"):
			continue
		var vv: Dictionary = variants[k]
		if vv.has("target"):
			geo.append(k)
			if geo.size() > 1:
				continue
			t += "  · %d variantes direction × distance (le clip calcule sa géométrie), ex. %s : %s images, impact %s, sons %s\n" % [
				variants.keys().filter(func(x): return variants[x] is Dictionary and variants[x].has("target")).size(),
				k, vv.get("frames"), vv.get("impact_frame"), vv.get("sounds")]
			continue
		t += "  · %s : %s images, impact %s, fin naturelle %s, sons %s\n" % [k, vv.get("frames"), vv.get("impact_frame"), vv.get("ends"), vv.get("sounds")]
	t += "  pièces attachées par le client : %s\n\n" % [variants.get("_parts", [])]
	t += "[color=#e8c070]Ressources[/color]\n"
	for k in entry.get("resources", {}):
		t += "  %s : %s\n" % [k, entry["resources"][k]]
	if entry.has("override_reason"):
		t += "\n[color=#ff9070]Correction manuelle : %s[/color]\n" % entry["override_reason"]
	_info.text = t
	queue_redraw()


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		var p: Vector2 = (make_input_local(event) as InputEventMouseButton).position
		if p.x > 660:
			target_pos = p
			queue_redraw()


func _process(delta: float) -> void:
	target.position = target_pos
	var dir := target_pos - caster_pos
	caster.flip_h = dir.x < 0
	if caster.atlas and caster.anim != "":
		_frame_label.text = "%s  image %d / %d" % [caster.anim, caster.frame + 1, caster.atlas.frame_count(caster.anim)]
	if _dot_t >= 0.0:
		_dot_t += delta / 1.2
		if _dot_t > 1.0:
			_dot_t = -1.0
		queue_redraw()


func _cast_key() -> String:
	var a := String(entry.get("cast", {}).get("anim", ""))
	var suffix := "R" if (target_pos - caster_pos).y >= -absf((target_pos - caster_pos).x) * 0.2 else "L"
	var key := a + "_" + suffix
	return key if caster.atlas and caster.atlas.has(key) else a + "_R"


func _play_caster() -> void:
	if entry.get("cast", {}).get("anim"):
		caster.play(_cast_key(), true, false)
		caster.finished.connect(func(_a): caster.play("static_R", true, true), CONNECT_ONE_SHOT)


func _clear_visuals() -> void:
	for c in get_children():
		if c is SpellVisual:
			c.queue_free()


func _visual(parts: Dictionary, on_impact := Callable()) -> void:
	var v := SpellVisual.new()
	v.entry = entry
	v.from = caster_pos
	v.target_pos = target_pos
	v.show_parts = parts
	v.on_impact = on_impact
	v.speed = 900.0
	add_child(v)
	v._begin()


func _play_flight() -> void:
	_visual({"launch": true, "flight": true, "impact": false})


func _play_impact() -> void:
	_visual({"launch": false, "flight": false, "impact": true}, _hit_target)


func _play_path() -> void:
	_dot_t = 0.0


func _play_full() -> void:
	_clear_visuals()
	var cast: Dictionary = entry.get("cast", {})
	if not cast.get("anim"):
		_visual({"launch": true, "flight": true, "impact": true}, _hit_target)
		return
	var key := _cast_key()
	caster.play(key, true, false)
	var launch := int(cast.get("launch_frame", 0))
	var fired := [false]
	var tick := func():
		if not fired[0] and caster.anim == key and caster.frame >= launch:
			fired[0] = true
			_visual({"launch": true, "flight": true, "impact": true}, _hit_target)
	var timer := Timer.new()
	timer.wait_time = 1.0 / 120.0
	timer.timeout.connect(tick)
	add_child(timer)
	timer.start()
	caster.finished.connect(func(_a):
		if not fired[0]:
			fired[0] = true
			_visual({"launch": true, "flight": true, "impact": true}, _hit_target)
		timer.queue_free()
		caster.play("static_R", true, true), CONNECT_ONE_SHOT)


func _hit_target() -> void:
	target.flash = 0.9
	if target.play("hit_R", true, false):
		target.finished.connect(func(_a): target.play("static_R", true, true), CONNECT_ONE_SHOT)


func _draw() -> void:
	draw_rect(Rect2(660, 0, 1900, 1440), Color("4d6b3a"))
	# isometric grid as a size reference (Dofus cell 53x27 client px at the 2.4 layout scale)
	for i in range(-12, 13):
		var o := Vector2(1600, 720)
		draw_line(o + Vector2(i * 63.6, i * 32.4) + Vector2(-800, 408), o + Vector2(i * 63.6, i * 32.4) + Vector2(800, -408), Color(1, 1, 1, 0.06), 1.0)
		draw_line(o + Vector2(i * 63.6, -i * 32.4) + Vector2(-800, -408), o + Vector2(i * 63.6, -i * 32.4) + Vector2(800, 408), Color(1, 1, 1, 0.06), 1.0)
	if entry.is_empty():
		return
	_flight_sample.entry = entry
	var start := caster_pos + Vector2(0, -SpellVisual.LAUNCH_HEIGHT)
	var end := target_pos + Vector2(0, -SpellVisual.HIT_HEIGHT)
	var k := String(entry.get("visual", {}).get("kind", "none"))
	if k.begins_with("projectile"):
		var pts := PackedVector2Array()
		for i in 41:
			pts.append(_flight_sample.path_point(i / 40.0, start, end))
		draw_polyline(pts, Color(1, 0.85, 0.3, 0.8), 3.0, true)
		if _dot_t >= 0.0:
			draw_circle(_flight_sample.path_point(_dot_t, start, end), 9, Color(1, 0.3, 0.2))
	elif k == "from_caster":
		draw_line(caster_pos, target_pos, Color(0.4, 0.8, 1, 0.7), 3.0)
	draw_circle(start, 6, Color(0.3, 1, 0.4))
	draw_circle(end, 6, Color(1, 0.3, 0.3))
