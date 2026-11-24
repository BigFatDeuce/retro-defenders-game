class_name ItemUI
extends Control
## Equipment from mini-bosses (EX-162..164): the drop is shown in the middle of the screen during a
## slow motion with chromatic aberration, then flies to the bag on the right edge. The player drags an
## item from the bag and drops it on a tower to equip it (one item per tower, EX-180). EX-203: the drag starts on
## the press itself, the target is the tower's whole silhouette (nearest tower as a fallback), the ghost snaps
## over the aimed tower, and a plain click (no drag) selects the item for a click on a tower.

const BONUS_TEXT := {
	"dmg_terre": "+%d %% dégâts Terre", "dmg_feu": "+%d %% dégâts Feu", "dmg_eau": "+%d %% dégâts Eau",
	"dmg_air": "+%d %% dégâts Air", "dmg_neutre": "+%d %% dégâts Neutre", "dmg_pct": "+%d %% dégâts",
	"dmg_flat": "+%d dégâts par coup", "rate_pct": "+%d %% vitesse d'attaque", "range": "+%d portée",
	"crit": "+%d %% coups critiques", "kamas_pct": "+%d %% kamas sur ses éliminations",
	"cooldown_pct": "−%d %% recharge des sorts", "summon_hp_pct": "+%d %% PV des invocations",
	"summon_regen": "+%d PV/s aux invocations", "summons": "+%d invocation", "reflect_pct": "invocations : renvoient %d %% des dégâts",
	"summon_res": "+%d %% résistance des invocations",
}
## client characteristics (items.json "stats" codes) as shown in Dofus
const STAT_NAMES := {
	"c1": "PA", "c10": "Force", "c11": "Vitalité", "c12": "Sagesse", "c13": "Chance", "c14": "Agilité",
	"c15": "Intelligence", "c17": "% Dommages", "c18": "Coups critiques", "c19": "Portée", "c23": "PM",
	"c26": "Invocation", "c33": "% Résistance Terre", "c34": "% Résistance Feu", "c35": "% Résistance Eau",
	"c36": "% Résistance Air", "c37": "% Résistance Neutre", "c44": "Initiative", "c48": "Prospection",
	"c49": "Soins", "c50": "Renvoi de dommages", "c80": "Dommages",
}

var level: Level
var hud: Node
var pending := ""   ## item chosen in the bag, waiting for a tower
var dragging := ""  ## item being dragged from the bag
var _ghost: TextureRect
var _bag_box: VBoxContainer
var _hint: Label
var _aberration: ColorRect
var _press_at := Vector2.ZERO  ## where the drag started (a release close to it is a click, not a drop)
var _aimed: Tower


func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_aberration = ColorRect.new()
	_aberration.set_anchors_preset(Control.PRESET_FULL_RECT)
	_aberration.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var m := ShaderMaterial.new()
	m.shader = load("res://src/render/shaders/aberration.gdshader")
	_aberration.material = m
	_aberration.visible = false
	add_child(_aberration)
	_bag_box = VBoxContainer.new()
	_bag_box.add_theme_constant_override("separation", 12)
	add_child(_bag_box)
	_hint = UITheme.outlined("Déposez l'objet sur une tour pour l'équiper", 30, UITheme.BRIGHT_GOLD)
	_hint.visible = false
	add_child(_hint)
	level.item_dropped.connect(_on_drop)
	level.bag_changed.connect(_rebuild_bag)


func _process(_d: float) -> void:
	var scr := get_viewport().get_visible_rect().size
	if _aberration.visible:
		_aberration.global_position = Vector2.ZERO
		_aberration.size = scr
	_bag_box.position = Vector2(scr.x - 128, 150)
	_hint.position = Vector2(scr.x / 2.0 - _hint.size.x / 2.0, 150)


func _input(event: InputEvent) -> void:
	if dragging == "":
		return
	if event is InputEventMouseMotion:
		_highlight_target(event.position)
		_place_ghost(event.position)
		get_viewport().set_input_as_handled()
	elif event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and not event.pressed:
		var t := _tower_under_mouse(event.position)
		var id := dragging
		var was_click: bool = event.position.distance_to(_press_at) < 14.0
		_end_drag()
		if t != null:
			if t.item != "":
				Juice.float_text(level.text_layer, t.position + Vector2(0, -170), "Déjà équipée", Color("f08a70"), 26, 40.0)
				Audio.event("ui_error")
			else:
				level.equip_item(id, t)
		elif was_click:
			# a click without dragging: the item stays selected, the next click on a tower equips it
			pending = id
			_hint.text = "Cliquez sur une tour pour l'équiper (clic droit : annuler)"
			_hint.visible = true
			_rebuild_bag()
		get_viewport().set_input_as_handled()


func _start_drag(item_id: String, at = null) -> void:
	dragging = item_id
	pending = ""
	_aimed = null
	_press_at = GamepadCursor.pointer(get_viewport()) if at == null else at
	_hide_tip()
	_ghost = TextureRect.new()
	_ghost.texture = DB.item_icon(item_id)
	_ghost.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_ghost.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_ghost.size = Vector2(96, 96)
	_ghost.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_ghost.modulate = Color(1, 1, 1, 0.9)
	_ghost.z_index = 80
	add_child(_ghost)
	_ghost.pivot_offset = _ghost.size / 2.0
	_ghost.global_position = _press_at - _ghost.size / 2.0
	_hint.text = "Déposez l'objet sur une tour pour l'équiper"
	_hint.visible = true
	Audio.event("ui_click")


func _end_drag() -> void:
	dragging = ""
	if _ghost:
		_ghost.queue_free()
		_ghost = null
	_hint.visible = false
	for t in level.towers:
		t.sprite.modulate = Color.WHITE


## screen_pos: the pointer from the input event (the OS cursor is not followed by a test window in the background).
## The whole silhouette counts (feet to head, about 220 px tall), then the nearest tower within reach.
func _tower_under_mouse(screen_pos = null) -> Tower:
	var p: Vector2 = level.get_local_mouse_position() if screen_pos == null else 		level.get_global_transform_with_canvas().affine_inverse() * (screen_pos as Vector2)
	var best: Tower = null
	var best_d := 150.0
	for t in level.towers:
		var body := Rect2(t.position + Vector2(-75, -220), Vector2(150, 260))
		if body.has_point(p) or t.slot.contains(p):
			return t
		var d := p.distance_to(t.position + Vector2(0, -90))
		if d < best_d:
			best_d = d
			best = t
	return best


## The ghost follows the pointer, or snaps over the head of the aimed tower.
func _place_ghost(screen_pos: Vector2) -> void:
	if _ghost == null:
		return
	var target := screen_pos
	if _aimed != null and _aimed.item == "":
		target = level.world_to_screen(_aimed.position + Vector2(0, -250))
		target = screen_pos.lerp(target, 0.75)
	_ghost.global_position = target - _ghost.size / 2.0
	_ghost.scale = Vector2.ONE * (1.15 if _aimed != null and _aimed.item == "" else 1.0)


func _highlight_target(screen_pos = null) -> void:
	var over := _tower_under_mouse(screen_pos)
	if over != _aimed:
		_aimed = over
		if over != null:
			Juice.bounce(over.sprite, 0.12, 0.25)
			Audio.event("tower_select" if over.item == "" else "ui_error")
	for t in level.towers:
		t.sprite.modulate = Color(1.35, 1.25, 0.8) if t == over and t.item == "" else (Color(0.7, 0.7, 0.7) if t.item != "" else Color.WHITE)


func _unhandled_input(event: InputEvent) -> void:
	if pending != "" and (event.is_action_pressed("ui_cancel") or (event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_RIGHT)):
		cancel()
		get_viewport().set_input_as_handled()


func cancel() -> void:
	pending = ""
	_hint.visible = false
	_rebuild_bag()


## Called by the HUD when a tower is clicked while an item is pending. Returns true when it was used.
func try_equip(t: Tower) -> bool:
	if pending == "":
		return false
	if t.item != "":
		Juice.float_text(level.text_layer, t.position + Vector2(0, -170), "Déjà équipée", Color("f08a70"), 26, 40.0)
		Audio.event("ui_error")
		return true
	level.equip_item(pending, t)
	cancel()
	return true


# ------------------------------------------------------------------ drop presentation
func _on_drop(item_id: String, _at: Vector2) -> void:
	level.slowmo(0.25, 2.2)
	# no more colour split over the screen: it read as a glitch (EX-344); the slow motion stays
	Audio.event("boss_kill")
	var card := item_card(item_id, 520.0, true)
	add_child(card)
	card.reset_size()
	card.size = card.get_combined_minimum_size()
	card.z_index = 60  # over any other centre banner (early-call bonus)
	var scr := get_viewport().get_visible_rect().size
	card.position = scr / 2.0 - card.size / 2.0 - Vector2(0, 60)
	card.pivot_offset = card.size / 2.0
	card.scale = Vector2.ONE * 0.3
	card.modulate.a = 0.0
	var tw := card.create_tween().set_ignore_time_scale(true)
	tw.tween_property(card, "scale", Vector2.ONE * 1.08, 0.25).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tw.parallel().tween_property(card, "modulate:a", 1.0, 0.15)
	tw.tween_property(card, "scale", Vector2.ONE, 0.12)
	tw.tween_interval(2.4)
	# off to the bag on the right
	tw.tween_property(card, "position", Vector2(scr.x - 140, 150 + 112 * maxi(level.bag.size() - 1, 0)), 0.45).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	tw.parallel().tween_property(card, "scale", Vector2.ONE * 0.15, 0.45)
	tw.tween_callback(card.queue_free)


## Item sheet: icon, name, slot and level, the bonuses on the towers.
static func item_card(item_id: String, width: float, big := false) -> PanelContainer:
	var it: Dictionary = DB.items.get(item_id, {})
	var p := PanelContainer.new()
	var sb := UITheme.panel_box()
	sb.border_color = UITheme.BRIGHT_GOLD
	sb.set_border_width_all(3 if big else 2)
	sb.set_content_margin_all(22 if big else 14)
	p.add_theme_stylebox_override("panel", sb)
	p.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var v := VBoxContainer.new()
	v.custom_minimum_size.x = width
	v.add_theme_constant_override("separation", 6)
	p.add_child(v)
	if big:
		var t := UITheme.heading("Objet obtenu !", 26, UITheme.ORANGE)
		t.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		v.add_child(t)
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 16)
	v.add_child(h)
	h.add_child(UITheme.icon_rect(DB.item_icon(item_id), 120.0 if big else 72.0))
	var tv := VBoxContainer.new()
	tv.add_theme_constant_override("separation", 0)
	tv.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	h.add_child(tv)
	var n := UITheme.heading(String(it.get("name", "?")), 32 if big else 24, UITheme.BRIGHT_GOLD)
	n.autowrap_mode = TextServer.AUTOWRAP_WORD
	n.custom_minimum_size.x = width - (150.0 if big else 100.0)  # known width: wrapped height measured right
	tv.add_child(n)
	tv.add_child(UITheme.label(I18n.t("%s  ·  niveau %d") % [it.get("slot", ""), int(it.get("level", 1))], 18, UITheme.MUTED))
	for k in it.get("bonus", {}):
		if BONUS_TEXT.has(k):
			var l := UITheme.label(I18n.t(BONUS_TEXT[k]) % int(it["bonus"][k]), 22 if big else 18, UITheme.GREEN)
			l.add_theme_font_override("font", UITheme.font(true))
			v.add_child(l)
	return p  # the item's stats in Dofus Retro are not shown (EX-376)


# ------------------------------------------------------------------ bag
func _rebuild_bag() -> void:
	for c in _bag_box.get_children():
		c.queue_free()
	_pending_btn = null
	for iid in level.bag:
		var b := Button.new()
		b.custom_minimum_size = Vector2(100, 100)
		b.focus_mode = Control.FOCUS_NONE
		var sb := StyleBoxFlat.new()
		sb.bg_color = Color(0.12, 0.09, 0.06, 0.92)
		sb.border_color = UITheme.BRIGHT_GOLD if iid == pending else UITheme.RIM
		sb.set_border_width_all(4 if iid == pending else 2)
		sb.set_corner_radius_all(18)
		sb.anti_aliasing = true
		for st in ["normal", "hover", "pressed", "focus"]:
			b.add_theme_stylebox_override(st, sb)
		var ic := UITheme.icon_rect(DB.item_icon(iid), 80)
		ic.position = Vector2(10, 10)
		ic.mouse_filter = Control.MOUSE_FILTER_IGNORE
		b.add_child(ic)
		var id: String = iid
		# the press itself starts the drag (the breathing button's own press was missed now and then)
		b.gui_input.connect(func(ev: InputEvent):
			if ev is InputEventMouseButton and ev.pressed and ev.button_index == MOUSE_BUTTON_LEFT and dragging == "":
				_start_drag(id, b.get_global_transform_with_canvas() * ev.position)
				b.accept_event())
		b.mouse_entered.connect(func(): _show_tip(id, b))
		b.mouse_exited.connect(_pin_tip)
		_bag_box.add_child(b)
		if iid == pending:
			_pending_btn = b
		# breathing glow so the player notices it is waiting
		b.pivot_offset = Vector2(50, 50)
		var tw := b.create_tween().set_loops()
		tw.tween_property(b, "scale", Vector2.ONE * 1.06, 0.7).set_trans(Tween.TRANS_SINE)
		tw.tween_property(b, "scale", Vector2.ONE, 0.7).set_trans(Tween.TRANS_SINE)
	_pin_tip.call_deferred()  # once the new buttons are laid out


var _tip: Control
var _pending_btn: Button  ## the selected item's button: its card stays open (EX-296)


## The selected item keeps its card (name and bonuses) open beside the bag: a touch screen has no hover, the card
## was the only place its bonuses were written (EX-296).
func _pin_tip() -> void:
	if pending != "" and _pending_btn and is_instance_valid(_pending_btn):
		_show_tip(pending, _pending_btn)
	else:
		_hide_tip()


func _show_tip(item_id: String, anchor: Control) -> void:
	_hide_tip()
	_tip = item_card(item_id, 380.0)
	add_child(_tip)
	_tip.reset_size()
	_tip.position = anchor.global_position - Vector2(_tip.size.x + 16, 0)


func _hide_tip() -> void:
	if _tip and is_instance_valid(_tip):
		_tip.queue_free()
	_tip = null
