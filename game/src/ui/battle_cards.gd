class_name BattleCards
extends RefCounted
## How the battle introduces its monsters (EX-395 to EX-397, D135): round portrait medals, the strip of the next
## wave above the wave button, the card of a special monster met for the first time, the card of a boss as it
## enters. Everything here is read from the level and the monster data (no game rule lives in the interface) and
## nothing blocks the battle: the cards slide in at the side and leave by themselves.

const BOSS_RED := Color("e0483a")
const CARRIER := Color("f28a24")

## What a monster does, in a few words (the wave tooltip, the cards).
const ABILITY_TAGS := {"burrow": "s'enfouit", "steal": "vole des kamas", "shield_allies": "protège", "split": "se divise",
	"silence": "immobilise une tour", "heal_allies": "soigne", "summon": "invoque", "sand": "ralentit les tours",
	"fury": "accélère", "charge": "charge", "regen": "se régénère", "carapace": "carapace"}


static func monster_tags(m: Dictionary) -> Array:
	var tags: Array = []
	if m.get("flying", false):
		tags.append(I18n.t("volant"))
	for ab in m.get("abilities", []):
		var tag := String(ABILITY_TAGS.get(String(ab.get("type", "")), ""))
		if tag != "" and not tags.has(I18n.t(tag)):
			tags.append(I18n.t(tag))
	return tags


static func _icon(m: Dictionary) -> Texture2D:
	var path := "res://assets/gen/icons/big/%d.png" % int(m.get("gfx", 0))
	return load(path) if ResourceLoader.exists(path) else null


## A round medal: a dark well lit from above, the monster inside it cut to the circle (nothing passes over the
## rim), framed on its upper half like a portrait — a tall figure fills the width and shows its head, a wide one
## stays whole — and a ring in the colour of what it is (boss red, item carrier orange, else bronze).
static func portrait(m: Dictionary, size: float, ring := UITheme.RIM_LIGHT) -> Control:
	var c := Control.new()
	c.custom_minimum_size = Vector2(size, size)
	c.size = Vector2(size, size)
	c.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var r := size / 2.0
	var o := Vector2(r, r)
	var rim := size * 0.07
	c.draw.connect(func():
		c.draw_circle(o + Vector2(0, size * 0.04), r, Color(0, 0, 0, 0.35)))  # drop shadow
	# the well, which also cuts the figure: what its children draw outside it is not shown
	var well := Control.new()
	well.mouse_filter = Control.MOUSE_FILTER_IGNORE
	well.size = Vector2(size, size)
	well.clip_children = CanvasItem.CLIP_CHILDREN_AND_DRAW
	well.draw.connect(func():
		well.draw_circle(o, r - rim * 0.5, ring.darkened(0.78))
		well.draw_circle(o - Vector2(0, r * 0.18), r * 0.74, Color(ring.darkened(0.55), 0.55)))  # light from above
	c.add_child(well)
	var tex := _icon(m)
	if tex:
		var ts := tex.get_size()
		var inner := size - rim * 2.0
		# fill the width, but never so much that a squat figure loses its sides
		var k := minf(inner * 1.05 / ts.x, inner * 1.5 / ts.y)
		var d := ts * k
		var pic := TextureRect.new()
		pic.texture = tex
		pic.mouse_filter = Control.MOUSE_FILTER_IGNORE
		pic.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		pic.stretch_mode = TextureRect.STRETCH_SCALE
		pic.size = d
		# a figure taller than the well shows its top (the head), a smaller one sits in the middle
		pic.position = Vector2(r - d.x / 2.0, rim * 1.2 if d.y > inner else r - d.y / 2.0)
		well.add_child(pic)
	var front := Control.new()
	front.mouse_filter = Control.MOUSE_FILTER_IGNORE
	front.size = Vector2(size, size)
	front.draw.connect(func():
		front.draw_arc(o, r - rim * 0.5, 0.0, TAU, 72, ring, rim, true)
		front.draw_arc(o, r - rim * 0.5, PI * 1.1, PI * 1.9, 32, Color(ring.lightened(0.5), 0.8), size * 0.025, true)
		front.draw_arc(o, r - rim, 0.0, TAU, 72, Color(0, 0, 0, 0.35), size * 0.012, true))  # inner shadow line
	c.add_child(front)
	return c


## The next wave in a glance (EX-395): its monsters as small medals with their count, the boss in red, the item
## carrier in orange. Built again by the HUD whenever a wave starts; empty (null) when no wave is left.
static func next_wave_strip(level: Level) -> PanelContainer:
	var wi := level.wave_index + 1
	if wi >= level.waves.size():
		return null
	var w: Dictionary = level.waves[wi]
	var counts := {}
	var order: Array = []
	for g in w["groups"]:
		var mid := String(g["monster"])
		if not counts.has(mid):
			order.append(mid)
		counts[mid] = int(counts.get(mid, 0)) + int(g.get("count", 1))
	var carrier := level.item_carrier(wi)
	var p := PanelContainer.new()
	p.name = "next_wave_strip"
	p.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var s := UITheme.panel_box(Color("16120e"), 0.82)
	s.set_corner_radius_all(40)
	s.content_margin_left = 22
	s.content_margin_right = 14
	s.content_margin_top = 8
	s.content_margin_bottom = 8
	s.shadow_size = 8
	if w.get("boss", false):
		s.border_color = Color(BOSS_RED, 0.9)
	p.add_theme_stylebox_override("panel", s)
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 10)
	h.mouse_filter = Control.MOUSE_FILTER_IGNORE
	p.add_child(h)
	var head := VBoxContainer.new()
	head.alignment = BoxContainer.ALIGNMENT_CENTER
	head.add_theme_constant_override("separation", -4)
	var t1 := UITheme.label(I18n.t("Vague %d") % (wi + 1), 22, BOSS_RED.lightened(0.3) if w.get("boss", false) else UITheme.GOLD)
	t1.add_theme_font_override("font", UITheme.title_font(700))
	head.add_child(t1)
	head.add_child(UITheme.label(I18n.t("BOSS") if w.get("boss", false) else I18n.t("à venir"), 20, UITheme.MUTED))
	h.add_child(head)
	for i in mini(order.size(), 6):
		var mid: String = order[i]
		var m: Dictionary = DB.monsters.get(mid, {})
		var ring := BOSS_RED if m.get("boss", false) else (CARRIER if mid == carrier else UITheme.RIM_LIGHT)
		var cell := Control.new()
		cell.custom_minimum_size = Vector2(76, 76)
		cell.mouse_filter = Control.MOUSE_FILTER_IGNORE
		cell.add_child(portrait(m, 76, ring))
		# the count on a small tag astride the ring, clear of the face
		var n := UITheme.chip("×%d" % int(counts[mid]), ring, 15)
		cell.add_child(n)
		n.anchor_left = 1.0
		n.anchor_right = 1.0
		n.anchor_top = 1.0
		n.anchor_bottom = 1.0
		n.grow_horizontal = Control.GROW_DIRECTION_BEGIN
		n.grow_vertical = Control.GROW_DIRECTION_BEGIN
		n.offset_right = 4
		n.offset_bottom = -2  # over the medal's lower right, in front of it
		n.z_index = 1
		if not monster_tags(m).is_empty() or mid == carrier:
			# something to know about it: a small mark, the detail is in the tooltip
			var mark := UITheme.outlined("✦" if mid == carrier else "!", 22, CARRIER if mid == carrier else UITheme.BRIGHT_GOLD)
			mark.position = Vector2(2, -6)
			cell.add_child(mark)
		h.add_child(cell)
	if order.size() > 6:
		h.add_child(UITheme.outlined("+%d" % (order.size() - 6), 24))
	return p


## A special monster met for the first time (EX-396): what it is and what it does, in a card at the side.
static func monster_card(e: Enemy) -> PanelContainer:
	var m: Dictionary = e.def
	var p := PanelContainer.new()
	p.name = "monster_card"
	p.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var s := UITheme.panel_box(Color("16120e"), 0.94)
	s.border_color = Color(UITheme.BRIGHT_GOLD, 0.75)
	s.set_corner_radius_all(18)
	s.content_margin_left = 16
	s.content_margin_right = 26
	s.content_margin_top = 12
	s.content_margin_bottom = 14
	p.add_theme_stylebox_override("panel", s)
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 16)
	p.add_child(h)
	h.add_child(portrait(m, 112, UITheme.BRIGHT_GOLD))
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 4)
	v.alignment = BoxContainer.ALIGNMENT_CENTER
	h.add_child(v)
	v.add_child(UITheme.label(I18n.t("NOUVEAU MONSTRE"), 20, UITheme.BRIGHT_GOLD))
	var name := UITheme.heading(String(m.get("display_name", m.get("name", ""))), 34, UITheme.TEXT)
	v.add_child(name)
	var tags := HBoxContainer.new()
	tags.add_theme_constant_override("separation", 6)
	for t in monster_tags(m):
		tags.add_child(UITheme.chip(t, UITheme.GOLD, 20))
	v.add_child(tags)
	v.add_child(UITheme.label(I18n.t("%s PV  ·  vitesse %d") % [_thousands(int(e.max_hp)), int(round(e.base_speed))], 20, UITheme.MUTED))
	return p


## A boss enters (EX-397): a red ribbon, its portrait large, its name, its health and its abilities. Its health
## bar (BossBar) stays at the top for the rest of the fight; this card only introduces it.
static func boss_card(e: Enemy) -> Control:
	var m: Dictionary = e.def
	var p := PanelContainer.new()
	p.name = "boss_card"
	p.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var s := UITheme.panel_box(Color("1a0f0c"), 0.95)
	s.border_color = BOSS_RED
	s.set_border_width_all(3)
	s.set_corner_radius_all(22)
	s.shadow_color = Color(BOSS_RED.darkened(0.5), 0.55)
	s.shadow_size = 26
	s.content_margin_left = 22
	s.content_margin_right = 30
	s.content_margin_top = 18
	s.content_margin_bottom = 20
	p.add_theme_stylebox_override("panel", s)
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 22)
	p.add_child(h)
	var pic := portrait(m, 190, BOSS_RED)
	h.add_child(pic)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 6)
	v.alignment = BoxContainer.ALIGNMENT_CENTER
	v.custom_minimum_size.x = 420
	h.add_child(v)
	var ribbon := UITheme.chip(I18n.t("BOSS"), BOSS_RED, 22)
	ribbon.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	v.add_child(ribbon)
	var name := UITheme.outlined(String(m.get("display_name", m.get("name", ""))), 50, UITheme.GOLD)
	name.add_theme_font_override("font", UITheme.title_font(700))
	v.add_child(name)
	var lives := int(m.get("lives", 1))
	v.add_child(UITheme.label(I18n.t("%s PV  ·  vitesse %d  ·  %d vies s'il passe") % [_thousands(int(e.max_hp)), int(round(e.base_speed)), lives], 22, UITheme.PARCHMENT))
	for ab in m.get("abilities", []):
		if String(ab.get("name", "")) == "":
			continue
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 8)
		row.add_child(UITheme.label("✦", 20, BOSS_RED.lightened(0.3)))
		var txt := String(ab["name"])
		var tag := String(ABILITY_TAGS.get(String(ab.get("type", "")), ""))
		if tag != "":
			txt += "  —  " + I18n.t(tag)
		row.add_child(UITheme.label(txt, 21, UITheme.TEXT))
		v.add_child(row)
	return p


static func _thousands(n: int) -> String:
	var s := str(absi(n))
	var out := ""
	while s.length() > 3:
		out = " " + s.substr(s.length() - 3) + out
		s = s.substr(0, s.length() - 3)
	return s + out
