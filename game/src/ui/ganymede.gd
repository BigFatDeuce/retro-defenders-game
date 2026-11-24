class_name Ganymede
extends Control
## Ganymède, the guide of the Dofus tutorial (EX-299, D110): the bird-man of Tainéla (client sprite 9059, "Aigle
## animé", in the client's "Tutorial" and "Tainela" families) explains the rules in a few lines, with a wink at
## the World of Twelve, when the first map is played and not yet won. One bubble at a time, Next / Skip.

const PAGES := [
	"Ah, un nouvel aventurier ! Je suis Ganymède. D'habitude, je fais visiter Incarnam, mais un Bouftou a mangé le panneau. Écoute bien, je ne le répéterai pas… enfin si, tant que tu n'auras pas gagné.",
	"Les monstres suivent le chemin jusqu'au bout de la carte. Chacun qui passe te coûte une vie : à zéro, c'est retour au Zaap le plus proche. En slip.",
	"Choisis une dalle pour y poster un aventurier : chaque classe a ses sorts. Les kamas des monstres vaincus paient les tours et leurs améliorations. Un Enutrof approuverait.",
	"Ton héros va où tu l'envoies, tes sorts (Dopeuls, Foudroiement) se lancent depuis le coin de l'écran, et la pause arrête le temps pour réfléchir. Même Bonta ne s'est pas bâtie en un tour.",
	"Quand tu es prêt, lance la bataille. Et si tu perds, on dira que c'était la faute du Tofu. Bonne chance !",
]

## The first item of the first map: the battle stops again and Ganymède explains the bag (EX-318).
const ITEM_PAGES := [
	"Oh, un objet ! Les mini-boss lâchent parfois une pièce d'équipement. Je l'ai rangée dans ton sac, sur le bord droit de l'écran. Non, je n'ai rien gardé pour moi.",
	"Pour l'équiper, fais-la glisser du sac jusqu'à une tour, ou clique dessus puis sur la tour. Un objet par tour : on n'est pas chez les Enutrofs, pas de Gelano à chaque doigt.",
	"L'objet donne son bonus à la tour qui le porte : dégâts, portée, vitesse, coups critiques, kamas… Lis sa fiche et choisis bien la tour. Une Coiffe du Bouftou ne fera pas d'un Iop un génie, mais elle l'aidera.",
]

signal finished

var pages: Array = PAGES
var _page := 0
var _text: RichTextLabel
var _next: Button
var _face: TextureRect
var _typing: Tween


static func should_show(level: Level) -> bool:
	var first: String = String(DB.campaign.get("maps", [{}])[0].get("id", ""))
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--ganymede"):
			return true  # development: shown anyway (--ganymede, --ganymedeshot=<png>)
		if a in ["--uitest", "--autoplay", "--padtest", "--touchtest", "--resumetest", "--clickaudit", "--uiaudit"] or a.begins_with("--mapshots") or a.begins_with("--bench"):
			return false
	return level.map_id == first and not level.map.has("ultimate") and int(Save.map_record(first).get("stars", 0)) == 0


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	process_mode = Node.PROCESS_MODE_ALWAYS
	get_tree().paused = true  # the battle waits for the explanation
	var box := Control.new()
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(box)
	var place := func():
		var view := get_viewport().get_visible_rect().size
		position = Vector2.ZERO
		size = view
		box.position = Vector2(view.x / 2.0, view.y)
	place.call()
	get_viewport().size_changed.connect(place)
	_face = TextureRect.new()
	_face.texture = load("res://assets/gen/portraits/ganymede.png")
	_face.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_face.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT
	_face.size = Vector2(230, 380)
	_face.position = Vector2(-700, -440)
	_face.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_child(_face)
	var bubble := PanelContainer.new()
	var sb := UITheme.panel_box(Color("fbf1d8"), 0.97)
	sb.border_color = Color("8c6a3c")
	sb.set_border_width_all(4)
	sb.set_corner_radius_all(28)
	sb.set_content_margin_all(26)
	sb.shadow_color = Color(0, 0, 0, 0.45)
	sb.shadow_size = 18
	bubble.add_theme_stylebox_override("panel", sb)
	bubble.mouse_filter = Control.MOUSE_FILTER_STOP
	bubble.position = Vector2(-470, -400)
	bubble.custom_minimum_size = Vector2(1060, 0)
	box.add_child(bubble)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 14)
	bubble.add_child(v)
	var who := UITheme.heading("Ganymède", 30, Color("8a4b12"))
	v.add_child(who)
	_text = RichTextLabel.new()
	_text.fit_content = true
	_text.bbcode_enabled = false
	_text.custom_minimum_size = Vector2(1000, 150)
	_text.add_theme_font_override("normal_font", UITheme.font(false))
	_text.add_theme_font_size_override("normal_font_size", 28)
	_text.add_theme_color_override("default_color", Color("3a2410"))
	_text.mouse_filter = Control.MOUSE_FILTER_IGNORE
	v.add_child(_text)
	var row := HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_END
	row.add_theme_constant_override("separation", 16)
	v.add_child(row)
	var skip := UITheme.tint_button(Button.new(), UITheme.RIM)
	skip.text = I18n.t("Passer")
	skip.custom_minimum_size = Vector2(200, 72)
	skip.pressed.connect(_close)
	row.add_child(skip)
	_next = UITheme.tint_button(Button.new(), UITheme.ORANGE)
	_next.custom_minimum_size = Vector2(240, 72)
	_next.pressed.connect(_advance)
	row.add_child(_next)
	for b in [skip, _next]:
		b.add_theme_font_size_override("font_size", 28)
		b.focus_mode = Control.FOCUS_NONE
	# Ganymède lands from the top of the screen, then breathes
	_face.position.y -= 500.0
	modulate.a = 0.0
	var tw := create_tween().set_parallel(true)
	tw.tween_property(self, "modulate:a", 1.0, 0.25)
	tw.tween_property(_face, "position:y", -440.0, 0.55).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	var bob := _face.create_tween().set_loops()
	bob.tween_property(_face, "rotation", 0.025, 1.2).set_trans(Tween.TRANS_SINE)
	bob.tween_property(_face, "rotation", -0.025, 1.2).set_trans(Tween.TRANS_SINE)
	_face.pivot_offset = Vector2(115, 380)
	Audio.event("ui_click")
	_show_page()
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--ganymedeshot="):  # development: a picture of the second bubble, then quit
			await get_tree().create_timer(1.0, true, false, true).timeout
			_advance()
			_advance()
			await get_tree().create_timer(0.3, true, false, true).timeout
			_advance()
			await get_tree().create_timer(0.3, true, false, true).timeout
			await RenderingServer.frame_post_draw
			get_viewport().get_texture().get_image().save_png(a.trim_prefix("--ganymedeshot="))
			get_tree().quit()


func _show_page() -> void:
	_text.text = I18n.t(pages[_page])
	_text.visible_ratio = 0.0
	if _typing:
		_typing.kill()
	_typing = create_tween()
	_typing.tween_property(_text, "visible_ratio", 1.0, 0.018 * _text.text.length())
	_next.text = (I18n.t("À l'attaque !") if _page == pages.size() - 1 else I18n.t("Suivant") + "  ›")
	Juice.bounce(_face, 0.06, 0.25)


func _advance() -> void:
	if _text.visible_ratio < 1.0:
		_typing.kill()
		_text.visible_ratio = 1.0  # a first click shows the whole line
		return
	_page += 1
	if _page >= pages.size():
		_close()
	else:
		Audio.event("ui_click")
		_show_page()


func _close() -> void:
	var tw := create_tween()
	tw.tween_property(self, "modulate:a", 0.0, 0.2)
	tw.tween_callback(func():
		get_tree().paused = false
		finished.emit()
		queue_free())
