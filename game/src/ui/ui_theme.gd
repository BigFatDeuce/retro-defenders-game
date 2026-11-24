class_name UITheme
extends RefCounted
## Interface 0.6, in the spirit of Dofus Unity / Dofus 2 with Dofus Rétro's colours: warm dark translucent
## panels with a bronze rim, light text, orange primary pills and dark bronze secondary pills
## (tools/build/ui_skin.py), Fredoka for titles and Nunito for text (Google Fonts, OFL, assets/fonts),
## rasterised normally at the displayed size (MSDF left holes where outlines overlap, notably in composite
## accented letters: EX-206).

const PANEL := Color("1f1913")        ## panel body
const PANEL_LIGHT := Color("2b231b")  ## cards inside a panel
const RIM := Color("8c6a3c")          ## bronze rim
const RIM_LIGHT := Color("d9aa62")
const BROWN := Color("514a3c")
const BROWN_LIGHT := Color("6b624f")
const WINDOW := PANEL
const WINDOW_DARK := PANEL_LIGHT
const ORANGE := Color("f28a24")
const ORANGE_DARK := Color("b4520c")
const PARCHMENT := Color("e9dcb3")
const PARCHMENT_DARK := Color("b9a98c")  ## secondary text
const GOLD := Color("f2c46b")
const BRIGHT_GOLD := Color("ffd76a")
const INK := Color("f3ead8")             ## main text (light, on dark panels)
const TEXT := Color("f3ead8")
const MUTED := Color("b9a98c")
## Good and bad signals (gains, heals, losses): static so that the colour-blind mode can swap them (EX-368).
static var RED := Color("e0533c")
static var GREEN := Color("8bd15a")
const BLUE := Color("4aa3ff")
const VIOLET := Color("b48cff")
## One accent per section of the game, used the same way everywhere (title strips, discs, chips, borders):
## the player knows where they are by the colour (EX-250).
const SECTION := {
	"campagne": Color("f28a24"), "ultime": Color("b48cff"), "classes": Color("4aa3ff"), "ameliorations": Color("ffd34a"),
	"succes": Color("8bd15a"), "bestiaire": Color("e0533c"), "objets": Color("3fc7b0"), "options": Color("8fb3c9"), "quitter": Color("9a8c7c"),
	"profils": Color("e889c4"),
	"heros": Color("ffd76a"), "equipe": Color("f28a24"),
}
## Pictograms of the game's own symbol font (assets/fonts/RDSymbols.ttf, tools/build/symbol_font.py): usable in
## any text, coloured like it, present on every platform.
const ICON := {
	"sword": "\uE000", "flag": "\uE001", "gear": "\uE002", "trophy": "\uE003", "paw": "\uE004", "shield": "\uE005",
	"infinity": "\uE006", "exit": "\uE007", "target": "\uE008", "coin": "\uE009", "lock": "\uE00A", "bolt": "\uE00C",
	"pause": "\uE00D", "book": "\uE00E", "up": "\uE00F", "skull": "\uE010", "hourglass": "\uE011", "chat": "\uE012", "ring": "\uE013", "person": "\uE014",
	"star": "★", "crown": "♛", "play": "▶", "back": "◀", "heart": "♥", "check": "✓", "spark": "✦",
}
const ELEMENT_NORMAL := {"neutre": Color("e6dcc8"), "terre": Color("d6a35a"), "feu": Color("ff7a3a"), "eau": Color("63b8ff"), "air": Color("8ee07f")}
## Colour-blind palette (EX-368), after Okabe and Ito: earth orange, fire vermilion, water sky blue, air yellow;
## good signals in blue, bad ones in vermilion. Distinct for every common colour blindness.
const ELEMENT_COLORBLIND := {"neutre": Color("e6dcc8"), "terre": Color("e69f00"), "feu": Color("e2551b"), "eau": Color("56b4e9"), "air": Color("f0e442")}
static var ELEMENT_COLORS: Dictionary = ELEMENT_NORMAL.duplicate()
static var colorblind := false


static func set_colorblind(on: bool) -> void:
	colorblind = on
	ELEMENT_COLORS = (ELEMENT_COLORBLIND if on else ELEMENT_NORMAL).duplicate()
	GREEN = Color("4aa8f0") if on else Color("8bd15a")
	RED = Color("e2551b") if on else Color("e0533c")
const SKIN := "res://assets/gen/ui/skin/"

static var _theme: Theme
static var _fonts: Dictionary = {}


## Nunito (text) or Fredoka (titles) at a weight; variable fonts, rendered as MSDF.
static func font(bold := false) -> Font:
	return _font("Nunito", 800 if bold else 600)


static func title_font(weight := 600) -> Font:
	return _font("Fredoka", weight)


## Static instances of the variable fonts, overlaps removed (tools/build/fonts_src, fontTools instancer
## --remove-overlaps): the variable outlines overlap at stroke joints and the MSDF rasteriser drew those
## overlaps as holes in the glyphs (EX-121).
const FONT_FILES := {"Nunito": {600: "Nunito-SemiBold", 800: "Nunito-ExtraBold"}, "Fredoka": {600: "Fredoka-SemiBold", 700: "Fredoka-Bold"}}


static func _font(family: String, weight: int) -> Font:
	var files: Dictionary = FONT_FILES.get(family, {})
	var best := -1
	for w in files:
		if best < 0 or absi(w - weight) < absi(best - weight):
			best = w
	var key := "%s%d" % [family, best]
	if _fonts.has(key):
		return _fonts[key]
	var path := "res://assets/fonts/%s.ttf" % files.get(best, family)
	var f: Font
	if ResourceLoader.exists(path):
		var file: FontFile = load(path)
		# stars, arrows and pictograms come from the game's own symbol font, not from whatever the system has
		var sym := symbols()
		if sym:
			file.fallbacks = [sym]
		# plain rasterisation, re-done at the displayed size: overlapping contours are filled correctly (the MSDF
		# atlas drew them as small holes, EX-206)
		file.multichannel_signed_distance_field = false
		file.antialiasing = TextServer.FONT_ANTIALIASING_GRAY
		file.hinting = TextServer.HINTING_LIGHT
		file.subpixel_positioning = TextServer.SUBPIXEL_POSITIONING_AUTO
		file.oversampling = 0.0
		f = file
	else:
		var sf := SystemFont.new()
		sf.font_names = PackedStringArray(["Segoe UI", "Arial"])
		sf.font_weight = weight
		f = sf
	_fonts[key] = f
	return f


static var _symbols: FontFile


static func symbols() -> FontFile:
	if _symbols == null and ResourceLoader.exists("res://assets/fonts/RDSymbols.ttf"):
		_symbols = load("res://assets/fonts/RDSymbols.ttf")
		_symbols.multichannel_signed_distance_field = false
		_symbols.antialiasing = TextServer.FONT_ANTIALIASING_GRAY
		_symbols.oversampling = 0.0
	return _symbols


## Touch screen (EX-285, D105): a phone or a tablet, the Android version or a browser on one. `--touch` (and
## `--ui-scale=`) let a PC show what a phone shows.
static var _touch := -1
static var _ui_scale := 0.0


static func is_touch() -> bool:
	if _touch < 0:
		var args := OS.get_cmdline_user_args()
		_touch = 1 if (OS.has_feature("mobile") or OS.has_feature("web_android") or OS.has_feature("web_ios") or "--touch" in args) else 0
	return _touch == 1


## How much bigger the interface is drawn than on a PC. The game is laid out for a 2560x1440 view; on a phone
## that view is about 7 cm high and a 64 px button under 4 mm, too small for a finger. A touch screen lays the
## interface out for a smaller view (the window's content scale factor), so every button, text and window is
## that much bigger; the battlefield is not (Level divides its zoom by it). Phones (short side under 4.5 inches)
## get 1.5, tablets 1.15.
static func ui_scale() -> float:
	if _ui_scale > 0.0:
		return _ui_scale
	_ui_scale = PC_SCALE  # a computer too: every button a bit bigger (EX-301)
	if is_touch():
		var scr := Vector2(DisplayServer.screen_get_size())
		var dpi := float(DisplayServer.screen_get_dpi())
		var short_in := minf(scr.x, scr.y) / maxf(dpi, 1.0)
		_ui_scale = TOUCH_SCALE_PHONE if (dpi <= 1.0 or short_in < 4.5 or "--touch" in OS.get_cmdline_user_args()) else TOUCH_SCALE_TABLET
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--ui-scale="):
			_ui_scale = clampf(float(a.trim_prefix("--ui-scale=")), 0.5, 3.0)
	return _ui_scale


const TOUCH_SCALE_PHONE := 1.5  ## 1.4 in 0.27: still small under a thumb (EX-290)
const TOUCH_MIN_BUTTON := 72.0  ## smallest button height on a touch screen, in the game's units
const TOUCH_SCALE_TABLET := 1.15
const PC_SCALE := 1.15  ## 1.0 until 0.28: buttons and texts a little small on a computer (EX-301)


## Each class's own colour, for what tells the classes apart at a glance (the end-of-battle report, EX-365).
const CLASS_COLOURS := {
	"feca": Color("6fb7e8"), "osamodas": Color("8bc34a"), "enutrof": Color("e0b04a"), "sram": Color("9e8cff"),
	"xelor": Color("5d8fe0"), "ecaflip": Color("f08a4b"), "eniripsa": Color("f27aa8"), "iop": Color("e8564a"),
	"cra": Color("d8a24a"), "sadida": Color("5fbf6a"), "sacrieur": Color("c8323c"), "pandawa": Color("4ec2b0"),
}


static func class_colour(key: String) -> Color:
	return CLASS_COLOURS.get(key, GOLD)


static func accent(section: String) -> Color:
	return SECTION.get(section, GOLD)


static func get_theme() -> Theme:
	if _theme:
		return _theme
	var t := Theme.new()
	t.default_font = font()
	t.default_font_size = 24
	t.set_stylebox("panel", "PanelContainer", panel_box())
	t.set_stylebox("panel", "Panel", panel_box())
	# default buttons: dark bronze pills; main actions use the "PrimaryButton" variation (orange)
	_button_styles(t, "Button", "Secondary")
	t.set_type_variation("PrimaryButton", "Button")
	_button_styles(t, "PrimaryButton", "Primary")
	t.set_font("font", "Button", font(true))
	t.set_font_size("font_size", "Button", 24)
	t.set_color("font_color", "Button", TEXT)
	t.set_color("font_hover_color", "Button", Color.WHITE)
	t.set_color("font_pressed_color", "Button", GOLD)
	t.set_color("font_disabled_color", "Button", Color("7d7163"))
	t.set_constant("outline_size", "Button", 0)
	t.set_color("font_color", "PrimaryButton", Color.WHITE)
	t.set_color("font_hover_color", "PrimaryButton", Color.WHITE)
	t.set_color("font_pressed_color", "PrimaryButton", Color("fff0dc"))
	t.set_color("font_outline_color", "PrimaryButton", Color(0.45, 0.16, 0.0, 0.55))
	t.set_constant("outline_size", "PrimaryButton", 3)
	for cls in ["OptionButton", "CheckButton", "CheckBox"]:
		t.set_color("font_color", cls, TEXT)
		t.set_color("font_hover_color", cls, Color.WHITE)
		t.set_color("font_pressed_color", cls, GOLD)
	t.set_stylebox("normal", "OptionButton", field_box())
	t.set_stylebox("hover", "OptionButton", field_box(true))
	t.set_stylebox("pressed", "OptionButton", field_box(true))
	for st in ["normal", "hover", "pressed", "hover_pressed"]:
		t.set_stylebox(st, "CheckButton", StyleBoxEmpty.new())
	t.set_color("font_color", "Label", TEXT)
	t.set_constant("outline_size", "Label", 0)
	# text fields (EX-384): the game's field style everywhere, and a caret that shows as soon as the field has the
	# focus, empty or not: 3 px wide and bright (the engine's 1 px caret vanished once the view was scaled down)
	for cls in ["LineEdit", "TextEdit"]:
		t.set_stylebox("normal", cls, field_box())
		t.set_stylebox("focus", cls, field_box(true))
		t.set_stylebox("read_only", cls, field_box())
		t.set_color("font_color", cls, Color("fff4e0"))
		t.set_color("font_placeholder_color", cls, Color(TEXT, 0.45))
		t.set_color("caret_color", cls, Color("fff4e0"))
		t.set_color("selection_color", cls, Color(ORANGE, 0.45))
		t.set_constant("caret_width", cls, 3)
	t.set_stylebox("panel", "TooltipPanel", tooltip_box())
	t.set_color("font_color", "TooltipLabel", TEXT)
	t.set_font_size("font_size", "TooltipLabel", 21)
	var track := StyleBoxFlat.new()
	track.bg_color = Color("120e0a")
	track.set_corner_radius_all(8)
	track.content_margin_top = 7
	track.content_margin_bottom = 7
	t.set_stylebox("slider", "HSlider", track)
	var fill := StyleBoxFlat.new()
	fill.bg_color = ORANGE
	fill.set_corner_radius_all(8)
	t.set_stylebox("grabber_area", "HSlider", fill)
	t.set_stylebox("grabber_area_highlight", "HSlider", fill)
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(RIM, 0.6)
	sb.set_corner_radius_all(6)
	t.set_stylebox("grabber", "VScrollBar", sb)
	t.set_stylebox("grabber_highlight", "VScrollBar", sb)
	var sbg := StyleBoxFlat.new()
	sbg.bg_color = Color(0, 0, 0, 0.25)
	sbg.set_corner_radius_all(6)
	sbg.content_margin_left = 6
	t.set_stylebox("scroll", "VScrollBar", sbg)
	_theme = t
	return t


static func _button_styles(t: Theme, type: String, skin: String) -> void:
	t.set_stylebox("normal", type, button_skin(skin + "Normal"))
	t.set_stylebox("hover", type, button_skin(skin + "Hover"))
	t.set_stylebox("pressed", type, button_skin(skin + "Pressed"))
	t.set_stylebox("disabled", type, button_skin(skin + "Disabled"))
	t.set_stylebox("focus", type, StyleBoxEmpty.new())


## Marks a button as a main action (orange pill).
static func primary(b: Button) -> Button:
	b.theme_type_variation = "PrimaryButton"
	return b


## A pill from tools/build/ui_skin.py as a 9-slice (96x70: 22 px corners, 6 px drop shadow).
static func button_skin(name: String, tint := Color.WHITE) -> StyleBox:
	var path := SKIN + name + ".png"
	if not ResourceLoader.exists(path):
		return button_box(ORANGE)
	var sb := StyleBoxTexture.new()
	sb.texture = load(path)
	sb.texture_margin_left = 24
	sb.texture_margin_right = 24
	sb.texture_margin_top = 24
	sb.texture_margin_bottom = 30
	sb.expand_margin_bottom = 6
	sb.content_margin_left = 26
	sb.content_margin_right = 26
	sb.content_margin_top = 10
	sb.content_margin_bottom = 12
	sb.modulate_color = tint
	return sb


## Panel: warm dark glass, bronze rim, soft shadow.
static func panel_box(bg := PANEL, alpha := 0.94) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = Color(bg, alpha)
	s.border_color = Color(RIM, 0.9)
	s.set_border_width_all(2)
	s.set_corner_radius_all(16)
	s.set_content_margin_all(20)
	s.shadow_color = Color(0, 0, 0, 0.45)
	s.shadow_size = 18
	s.shadow_offset = Vector2(0, 6)
	s.anti_aliasing = true
	return s


## Card inside a panel (class cards, upgrade choices).
static func card_box(accent := Color(0, 0, 0, 0), hover := false) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = Color(PANEL_LIGHT, 0.96) if not hover else Color("3a2e23")
	s.border_color = accent if accent.a > 0.0 else Color(RIM, 0.55)
	if accent.a > 0.0:
		# a card with an accent leans a little toward its colour: sections tell apart at a glance (EX-250)
		s.bg_color = s.bg_color.lerp(Color(accent, 1.0), 0.07 if not hover else 0.14)
	if hover:
		s.shadow_color = Color(accent if accent.a > 0.0 else RIM_LIGHT, 0.3)
		s.shadow_size = 10
	s.set_border_width_all(2)
	s.set_corner_radius_all(14)
	s.set_content_margin_all(16)
	s.anti_aliasing = true
	return s


static func tooltip_box() -> StyleBoxFlat:
	var s := panel_box(Color("16120e"), 0.97)
	s.set_corner_radius_all(12)
	s.set_content_margin_all(14)
	s.shadow_size = 10
	return s


static func field_box(hover := false) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = Color("120e0a") if not hover else Color("1c1610")
	s.border_color = Color(RIM, 0.8) if not hover else RIM_LIGHT
	s.set_border_width_all(2)
	s.set_corner_radius_all(10)
	s.content_margin_left = 14
	s.content_margin_right = 14
	s.content_margin_top = 8
	s.content_margin_bottom = 8
	return s


static func button_box(bg: Color, alpha := 1.0) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = Color(bg, alpha)
	s.set_corner_radius_all(18)
	s.content_margin_left = 18
	s.content_margin_right = 18
	s.content_margin_top = 8
	s.content_margin_bottom = 8
	return s


static func _on_window(c: Color) -> Color:
	return c


## Text inside a panel.
static func label(text: String, size := 24, color := TEXT) -> Label:
	var l := Label.new()
	l.text = text
	# nothing under 20 layout px (15 px on a 1080p screen): the smallest notes were unreadable (EX-246)
	l.add_theme_font_size_override("font_size", maxi(size, min_text))
	l.add_theme_color_override("font_color", color)
	return l


const MIN_TEXT := 20
static var min_text := MIN_TEXT  ## a dense screen may lower it while it builds (the preparation screen: 17)


## Title strip of a window, in the client's manner: a band with a light rim, the title in white. With an
## accent the band takes the section's colour (EX-250).
## A page's title bar dressed as a banner (EX-341): the band itself is drawn by TitleBarDeco, behind the bar's
## content (added first), the style box only keeps the margins and a drop shadow. title: the block it frames.
static func decorate_title_bar(bar: PanelContainer, tint: Color, title: Control) -> void:
	var s := StyleBoxFlat.new()
	s.bg_color = Color(0, 0, 0, 0)
	s.set_corner_radius_all(12)
	s.set_content_margin_all(12)
	s.content_margin_top = 4
	s.content_margin_bottom = 24  # clear of the gold rim drawn along the bottom; centred between the band's top and that rim (EX-351, EX-358)
	s.shadow_color = Color(0, 0, 0, 0.45)
	s.shadow_size = 10
	s.shadow_offset = Vector2(0, 4)
	bar.add_theme_stylebox_override("panel", s)
	var deco := TitleBarDeco.new()
	deco.tint = tint if tint.a > 0.0 else BROWN_LIGHT
	deco.title = title
	bar.add_child(deco)
	bar.move_child(deco, 0)


static func title_bar_box(tint := Color(0, 0, 0, 0)) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = BROWN if tint.a <= 0.0 else Color("2a231c").lerp(tint, 0.42)
	s.border_color = BROWN_LIGHT if tint.a <= 0.0 else tint.lightened(0.15)
	s.border_width_bottom = 3 if tint.a <= 0.0 else 4
	s.border_width_top = 1
	s.set_corner_radius_all(12)
	s.set_content_margin_all(10)
	s.anti_aliasing = true
	return s


## Title inside a panel (Fredoka).
static func heading(text: String, size := 34, color := GOLD) -> Label:
	var l := label(text, size, color)
	l.add_theme_font_override("font", title_font(600))
	return l


## Text over the battlefield or the menu backdrop: Fredoka, light, soft dark outline and shadow.
static func outlined(text: String, size := 30, color := Color.WHITE) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_override("font", title_font(600))
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", BRIGHT_GOLD if color == GOLD else (Color.WHITE if color == TEXT else color))
	l.add_theme_constant_override("outline_size", maxi(6, size / 5))
	l.add_theme_color_override("font_outline_color", Color(0.12, 0.07, 0.03, 0.9))
	l.add_theme_constant_override("shadow_offset_y", maxi(2, size / 14))
	l.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.45))
	return l


## A pictogram of the symbol font as a label.
static func icon(name: String, size := 28, color := TEXT) -> Label:
	var l := Label.new()
	l.text = String(ICON.get(name, name))
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return l


## A round badge in a section's colour holding a pictogram (or a short text, a number): a medallion with a bevelled
## golden rim and four rivets, a face shaded from its colour, a gloss on top and the pictogram engraved (EX-332).
static func disc(icon_name: String, diameter := 64.0, color := GOLD, dark_glyph := true) -> PanelContainer:
	var p := PanelContainer.new()
	p.add_theme_stylebox_override("panel", StyleBoxEmpty.new())
	p.custom_minimum_size = Vector2(diameter, diameter)
	p.mouse_filter = Control.MOUSE_FILTER_IGNORE
	p.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var art := Control.new()
	art.name = "medal"
	art.mouse_filter = Control.MOUSE_FILTER_IGNORE
	art.draw.connect(func(): _draw_medal(art, color))
	p.add_child(art)
	var l := icon(icon_name, int(diameter * 0.54), Color(0.16, 0.09, 0.03) if dark_glyph else Color.WHITE)
	l.add_theme_font_override("font", title_font(700))
	# engraved: a light edge under the dark pictogram (or a dark one under a white pictogram)
	l.add_theme_color_override("font_shadow_color", Color(1, 0.97, 0.88, 0.55) if dark_glyph else Color(0.1, 0.05, 0.0, 0.6))
	l.add_theme_constant_override("shadow_offset_x", 0)
	l.add_theme_constant_override("shadow_offset_y", maxi(1, int(diameter / 40.0)))
	p.add_child(l)
	return p


## Profile icons (EX-383): the faces listed in data/profile_icons.json, drawn by tools/build/npc_faces.py.
static var _profile_icons: Dictionary = {}


static func _load_profile_icons() -> void:
	if not _profile_icons.is_empty():
		return
	var v: Variant = JSON.parse_string(FileAccess.get_file_as_string("res://data/profile_icons.json"))
	_profile_icons = v if v is Dictionary else {"default": "", "faces": []}


static func profile_icon_ids() -> Array:
	_load_profile_icons()
	return (_profile_icons.get("faces", []) as Array).map(func(f): return String(f["id"]))


static func default_profile_icon() -> String:
	_load_profile_icons()
	return String(_profile_icons.get("default", ""))


const AVATAR_MASK := """
shader_type canvas_item;
void fragment() {
	float d = length(UV - vec2(0.5)) * 2.0;
	COLOR.a *= 1.0 - smoothstep(0.97, 1.0, d);
}
"""
static var _avatar_mask: Shader


## A profile's face in a round gold frame (EX-383), the size of a medal (disc()).
static func avatar(icon_id: String, diameter := 64.0) -> PanelContainer:
	var p := PanelContainer.new()
	p.add_theme_stylebox_override("panel", StyleBoxEmpty.new())
	p.custom_minimum_size = Vector2(diameter, diameter)
	p.mouse_filter = Control.MOUSE_FILTER_IGNORE
	p.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var art := Control.new()
	art.mouse_filter = Control.MOUSE_FILTER_IGNORE
	art.draw.connect(func(): _draw_medal(art, GOLD))
	p.add_child(art)
	var path := "res://assets/gen/profile_icons/%s.png" % icon_id
	if ResourceLoader.exists(path):
		if _avatar_mask == null:
			_avatar_mask = Shader.new()
			_avatar_mask.code = AVATAR_MASK
		var face := TextureRect.new()
		face.texture = load(path)
		face.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		face.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		face.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var m := ShaderMaterial.new()
		m.shader = _avatar_mask
		face.material = m
		# inside the gold rim (the medal's rim is 15 % of the radius)
		var inset := MarginContainer.new()
		inset.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var k := int(round(diameter * 0.085))
		for side in ["left", "right", "top", "bottom"]:
			inset.add_theme_constant_override("margin_" + side, k)
		var back := Panel.new()
		var bs := StyleBoxFlat.new()
		bs.bg_color = Color("3a2c22")
		bs.set_corner_radius_all(int(diameter))
		bs.anti_aliasing = true
		back.add_theme_stylebox_override("panel", bs)
		back.mouse_filter = Control.MOUSE_FILTER_IGNORE
		inset.add_child(back)
		inset.add_child(face)
		p.add_child(inset)
	return p


static func _draw_medal(c: Control, color: Color) -> void:
	var r := minf(c.size.x, c.size.y) / 2.0
	if r <= 1.0:
		return
	var o := c.size / 2.0
	var rim := maxf(2.5, r * 0.15)
	c.draw_circle(o + Vector2(0, r * 0.035), r * 1.03, Color(0, 0, 0, 0.28), true, -1.0, true)  # soft shadow, barely low: the medal reads centred (EX-358)
	c.draw_circle(o, r, Color(0.2, 0.1, 0.03), true, -1.0, true)  # dark outer edge
	# golden rim: light from the top, dark at the bottom. A gradient polygon has hard, stair-stepped edges, so its
	# outline is drawn again antialiased in the same colours, with enough sides for the size (EX-352). No rivets:
	# a few pixels each, they read as noise on screen.
	var rr := r - maxf(1.0, r * 0.05)
	var sides := clampi(int(r * 2.0), 48, 180)
	var pts := PackedVector2Array()
	var cols := PackedColorArray()
	for i in sides:
		var a := TAU * i / sides
		var v := Vector2(cos(a), sin(a))
		pts.append(o + v * rr)
		cols.append(Color("ffe9a6").lerp(Color("9a5a16"), (v.y + 1.0) / 2.0))
	c.draw_polygon(pts, cols)
	var ring := pts.duplicate()
	ring.append(pts[0])
	var ring_cols := cols.duplicate()
	ring_cols.append(cols[0])
	c.draw_polyline_colors(ring, ring_cols, 1.4, true)
	# a fine bevel: a light line inside the top of the rim, a darker one at its bottom
	c.draw_arc(o, rr - rim * 0.35, PI * 1.08, PI * 1.92, 48, Color(1, 0.98, 0.85, 0.55), maxf(1.0, rim * 0.18), true)
	c.draw_arc(o, rr - rim * 0.35, PI * 0.12, PI * 0.88, 48, Color(0.35, 0.18, 0.04, 0.5), maxf(1.0, rim * 0.18), true)
	# face: the section's colour, darker at the edge (stepped radial shading), with an inner shadow ring
	var fr := rr - rim
	c.draw_circle(o, fr + 1.0, Color(0.2, 0.1, 0.03, 0.85), true, -1.0, true)
	var steps := 7
	for s in steps:
		var t := float(s) / float(steps - 1)
		var col := color.darkened(0.32 * (1.0 - t)).lightened(0.12 * t)
		c.draw_circle(o + Vector2(0, -fr * 0.12 * t), fr * (1.0 - 0.55 * t), col, true, -1.0, true)
	# gloss on the upper part of the face
	c.draw_set_transform(o + Vector2(0, -fr * 0.48), 0.0, Vector2(1.0, 0.55))
	c.draw_circle(Vector2.ZERO, fr * 0.66, Color(1, 1, 1, 0.22), true, -1.0, true)
	c.draw_set_transform(Vector2.ZERO)


## A small coloured tag ("Feu", "Boss", "12 vagues"): tinted fill, coloured rim, light text.
static func chip(text: String, color := GOLD, size := 18) -> PanelContainer:
	var p := PanelContainer.new()
	var s := StyleBoxFlat.new()
	s.bg_color = Color(color.darkened(0.55), 0.92)
	s.border_color = Color(color, 0.85)
	s.set_border_width_all(2)
	s.set_corner_radius_all(int(size * 0.9))
	s.content_margin_left = size * 0.7
	s.content_margin_right = size * 0.7
	s.content_margin_top = 2
	s.content_margin_bottom = 3
	s.anti_aliasing = true
	p.add_theme_stylebox_override("panel", s)
	p.mouse_filter = Control.MOUSE_FILTER_IGNORE
	p.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var l := label(text, size, color.lightened(0.55))
	l.add_theme_font_override("font", font(true))
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	p.add_child(l)
	return p


## A button set on a page's title band (Retour…): a light glass pill in the band's own colours, never the dark
## pill of the menus, which looked like a hole through the band when pressed (EX-356).
static func header_button(b: Button) -> Button:
	var looks := {
		"normal": [Color(0, 0, 0, 0.16), Color(GOLD, 0.45)],
		"hover": [Color(1, 1, 1, 0.10), Color(GOLD, 0.85)],
		"pressed": [Color(1, 1, 1, 0.16), BRIGHT_GOLD],
		"disabled": [Color(0, 0, 0, 0.08), Color(GOLD, 0.2)],
	}
	for st in looks:
		var s := StyleBoxFlat.new()
		s.bg_color = looks[st][0]
		s.border_color = looks[st][1]
		s.set_border_width_all(2)
		s.set_corner_radius_all(16)
		s.anti_aliasing = true
		s.content_margin_left = 22
		s.content_margin_right = 22
		s.content_margin_top = 8
		s.content_margin_bottom = 8
		b.add_theme_stylebox_override(st, s)
	b.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	b.set_meta("no_grow", true)  # it would leave the banner when growing under the pointer (EX-377)
	b.add_theme_color_override("font_color", Color(1, 0.97, 0.9))
	b.add_theme_color_override("font_hover_color", Color.WHITE)
	b.add_theme_color_override("font_pressed_color", BRIGHT_GOLD)
	b.add_theme_color_override("font_outline_color", Color(0.1, 0.06, 0.02, 0.6))
	b.add_theme_constant_override("outline_size", 4)
	return b


## An action button in its own colour (rally in blue, sell in red...): a tinted pill, readable in every state,
## the same recipe for every action of the game (EX-252).
static func tint_button(b: Button, color: Color, strong := false) -> Button:
	for st in ["normal", "hover", "pressed", "disabled", "focus"]:
		var s := StyleBoxFlat.new()
		var base := color.darkened(0.25 if strong else 0.58)
		s.bg_color = base
		s.border_color = color
		if st == "hover":
			s.bg_color = base.lightened(0.16)
			s.border_color = color.lightened(0.3)
		elif st == "pressed":
			s.bg_color = base.darkened(0.2)
		elif st == "disabled":
			s.bg_color = Color("2a2520")
			s.border_color = Color("4a4238")
		s.set_border_width_all(2)
		s.border_width_bottom = 5
		s.set_corner_radius_all(18)
		s.content_margin_left = 22
		s.content_margin_right = 22
		s.content_margin_top = 9
		s.content_margin_bottom = 11
		s.shadow_color = Color(0, 0, 0, 0.35)
		s.shadow_size = 4
		s.shadow_offset = Vector2(0, 3)
		s.anti_aliasing = true
		b.add_theme_stylebox_override(st, s if st != "focus" else StyleBoxEmpty.new())
	var txt := Color.WHITE if strong else color.lightened(0.6)
	b.add_theme_color_override("font_color", txt)
	b.add_theme_color_override("font_hover_color", Color.WHITE)
	b.add_theme_color_override("font_pressed_color", txt)
	b.add_theme_color_override("font_disabled_color", Color("7d7163"))
	return b


static func icon_rect(tex: Texture2D, size := 64.0) -> TextureRect:
	var r := TextureRect.new()
	r.texture = tex
	r.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	r.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	r.custom_minimum_size = Vector2(size, size)
	return r


## The client's spell icons are white pictograms: dark rounded tile with a bronze rim.
static func spell_tile_box(hover := false) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = Color("2a2119") if not hover else Color("3e3123")
	s.border_color = RIM if not hover else RIM_LIGHT
	s.set_border_width_all(2)
	s.set_corner_radius_all(14)
	s.set_content_margin_all(6)
	s.shadow_color = Color(0, 0, 0, 0.4)
	s.shadow_size = 6
	s.anti_aliasing = true
	return s


static func spell_icon_rect(tex: Texture2D, size := 64.0) -> PanelContainer:
	var p := PanelContainer.new()
	p.add_theme_stylebox_override("panel", spell_tile_box())
	var r := icon_rect(tex, size - 12.0)
	r.mouse_filter = Control.MOUSE_FILTER_IGNORE
	p.add_child(r)
	return p


static func element_name(el: String) -> String:
	return I18n.t({"neutre": "Neutre", "terre": "Terre", "feu": "Feu", "eau": "Eau", "air": "Air"}.get(el, el.capitalize()))


## A confirm window over `host` for an action that cannot be undone (EX-411): title, explanation, Cancel and a red
## confirm button. Works over a paused battle. `ok` runs only on confirmation; Cancel, Escape or a click on the veil
## leave everything as it was.
static func confirm(host: Node, title: String, text: String, ok_label: String, ok: Callable) -> Control:
	var dim := ColorRect.new()
	dim.name = "ConfirmDialog"
	dim.color = Color(0, 0, 0, 0.62)
	dim.process_mode = Node.PROCESS_MODE_ALWAYS
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	dim.mouse_filter = Control.MOUSE_FILTER_STOP
	dim.z_index = 100
	host.add_child(dim)
	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	dim.add_child(center)
	var panel := PanelContainer.new()
	var psb := panel_box()
	psb.set_content_margin_all(32)
	psb.set_corner_radius_all(22)
	psb.border_color = RED
	psb.set_border_width_all(3)
	panel.add_theme_stylebox_override("panel", psb)
	panel.mouse_filter = Control.MOUSE_FILTER_STOP
	center.add_child(panel)
	var v := VBoxContainer.new()
	v.custom_minimum_size.x = minf(900.0, host.get_viewport().get_visible_rect().size.x - 160.0)
	v.add_theme_constant_override("separation", 18)
	panel.add_child(v)
	var head := heading(title, 38, GOLD)
	head.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	v.add_child(head)
	if text != "":
		var l := label(text, 22, MUTED)
		l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		v.add_child(l)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 14)
	row.alignment = BoxContainer.ALIGNMENT_END
	v.add_child(row)
	var cancel := Button.new()
	cancel.name = "ConfirmCancel"
	cancel.text = I18n.t("Annuler")
	cancel.custom_minimum_size = Vector2(220, 72)
	cancel.add_theme_font_size_override("font_size", 24)
	cancel.pressed.connect(dim.queue_free)
	row.add_child(cancel)
	var yes := tint_button(Button.new(), RED, true)
	yes.name = "ConfirmOk"
	yes.text = ok_label
	yes.custom_minimum_size = Vector2(260, 72)
	yes.add_theme_font_size_override("font_size", 24)
	yes.pressed.connect(func():
		dim.queue_free()
		ok.call())
	row.add_child(yes)
	dim.gui_input.connect(func(ev: InputEvent):
		if ev is InputEventMouseButton and ev.pressed and ev.button_index == MOUSE_BUTTON_LEFT:
			dim.queue_free())
	cancel.grab_focus.call_deferred()  # the safe choice under the gamepad and keyboard
	panel.scale = Vector2.ONE * 0.94
	panel.modulate.a = 0.0
	var pop := func():
		panel.pivot_offset = panel.size / 2.0
		var tw := panel.create_tween().set_parallel(true)
		tw.tween_property(panel, "scale", Vector2.ONE, 0.18).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
		tw.tween_property(panel, "modulate:a", 1.0, 0.14)
	pop.call_deferred()
	return dim


## The confirmation before giving up an Ultimate run (EX-411).
static func confirm_abandon_run(host: Node, ok: Callable) -> Control:
	return confirm(host, I18n.t("Abandonner la course ?"),
		I18n.t("La course s'arrête ici (étape %d) et rejoint l'historique. Cette action est définitive.") % int(Ultimate.run.get("stage", 1)),
		I18n.t("Abandonner"), ok)
