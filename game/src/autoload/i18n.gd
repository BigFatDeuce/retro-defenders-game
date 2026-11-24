extends Node
## Languages (EX-278, D102): French (the source), English, Spanish, German, Portuguese.
## The French text is the key. res://i18n/<lang>.json maps it to the translation (tools/build/i18n.py builds it:
## names of classes, spells, monsters, zones, items and sets from the client's official language files, the
## game's own texts translated by hand). Labels, buttons and tooltips translate a text that is exactly a key by
## themselves (Godot's auto-translation); formatted texts go through I18n.t(template) % values; game data is
## translated once when it is read (DB), so names inside formatted texts come out translated as well.
## Loaded before DB: the data must be read in the chosen language.

const LANGUAGES := {"fr": "Français", "en": "English", "es": "Español", "de": "Deutsch", "pt": "Português"}
const ORDER := ["fr", "en", "es", "de", "pt"]
const CFG := "user://settings.cfg"
## data keys whose text is shown to the player
const DATA_KEYS := ["name", "desc", "role", "title", "label", "tagline", "region", "strengths", "weaknesses", "family", "set"]

var lang := "fr"
var _table: Dictionary = {}
var _tr: Translation

signal language_changed


func _ready() -> void:
	var cfg := ConfigFile.new()
	var chosen := ""
	if cfg.load(CFG) == OK:
		chosen = String(cfg.get_value("display", "language", ""))
	for a in OS.get_cmdline_user_args():
		# automated tests click buttons by their French text: French unless a language is asked for
		if a.begins_with("--") and a.trim_prefix("--").get_slice("=", 0) in ["autoplay", "uitest", "audiotest", "displaytest", "profile", "bench", "testsave", "ultimatetest", "animtest", "savetest", "resumetest", "touchtest", "padtest", "mapshots", "clickaudit", "texpackcheck", "menutour", "uiaudit", "battleshots"]:
			chosen = "fr"
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--lang="):
			chosen = a.trim_prefix("--lang=")
	if chosen == "":
		chosen = OS.get_locale_language()  # first launch: the system's language when the game has it
	_apply(chosen if LANGUAGES.has(chosen) else "fr")


func _apply(l: String) -> void:
	lang = l
	_table = {}
	if _tr:
		TranslationServer.remove_translation(_tr)
		_tr = null
	if l != "fr":
		var path := "res://i18n/%s.json" % l
		var v: Variant = JSON.parse_string(FileAccess.get_file_as_string(path)) if FileAccess.file_exists(path) else null
		if v is Dictionary:
			_table = v
			_tr = Translation.new()
			_tr.locale = l
			for k in _table:
				_tr.add_message(k, String(_table[k]))
			TranslationServer.add_translation(_tr)
		else:
			push_error("Traduction absente : " + path)
	TranslationServer.set_locale(l)


## Changes the language: saved, game data read again, the current screen rebuilt.
func set_language(l: String) -> void:
	if not LANGUAGES.has(l) or l == lang:
		return
	var cfg := ConfigFile.new()
	cfg.load(CFG)
	cfg.set_value("display", "language", l)
	cfg.save(CFG)
	_apply(l)
	DB.reload()
	Ultimate.data = DB._json("ultimate.json")
	Ultimate._anchor_on_campaign()
	language_changed.emit()


## The translation of a French text (itself when there is none).
func t(fr: String) -> String:
	return String(_table.get(fr, fr)) if not _table.is_empty() else fr


## Game data in the chosen language: every shown text of a JSON block (DATA_KEYS), arrays of texts included.
func localize(v: Variant) -> Variant:
	if _table.is_empty():
		return v
	if v is Dictionary:
		for k in v:
			var x: Variant = v[k]
			if x is String and k in DATA_KEYS:
				v[k] = t(x)
			elif x is Array and k in DATA_KEYS:
				for i in (x as Array).size():
					if x[i] is String:
						x[i] = t(x[i])
			elif x is Dictionary or x is Array:
				localize(x)
	elif v is Array:
		for x in v:
			if x is Dictionary or x is Array:
				localize(x)
	return v
