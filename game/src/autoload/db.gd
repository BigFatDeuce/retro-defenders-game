extends Node
## Game data (res://data/*.json) and lazily loaded animation atlases.

const DATA := "res://data/"
const GEN := "res://assets/gen/"

## Element order matches the resistance arrays of the Dofus client.
const ELEMENTS := ["neutre", "terre", "feu", "eau", "air"]
const ELEMENT_COLORS := {
	"neutre": Color("c9c2b2"), "terre": Color("b07a3a"), "feu": Color("e8572a"),
	"eau": Color("3f8fe0"), "air": Color("6cc04a"),
}

var classes: Dictionary = {}
var class_order: Array[String] = []
var spells: Dictionary = {}
var outfits: Dictionary = {}
var monsters: Dictionary = {}
var summons: Dictionary = {}
var critters: Dictionary = {}  ## ambient creatures (no combat)
var items: Dictionary = {}  ## equipment dropped by mini-bosses (data/items.json, tools/build/items.py)
var heroes: Dictionary = {}  ## hero monsters (data/heroes.json)
var progression: Dictionary = {}  ## star tree, challenges, achievements (data/progression.json)
var special_waves: Dictionary = {}  ## the special waves of the campaign maps (data/special_waves.json, EX-416)
var hero_order: Array = []


func item_icon(item_id: String) -> Texture2D:
	var p := GEN + "icons/items/%s.png" % item_id
	return load(p) if ResourceLoader.exists(p) else null
var fx: Dictionary = {}
var music: Dictionary = {}
var campaign: Dictionary = {}
var catalog: Dictionary = {}  ## Dofus spell id (String) -> original visual resources (data/spell_catalog.json)

var _atlases: Dictionary = {}


func _ready() -> void:
	reload()


## Reads the game data (again after a change of language, EX-278).
func reload() -> void:
	class_order.clear()
	classes = _json("classes.json")
	for k in classes:
		if not String(k).begins_with("_"):
			class_order.append(k)
	spells = _json("spells.json")["spells"]
	outfits = _json("outfits.json")["outfits"]
	var m := _json("monsters.json")
	monsters = m["monsters"]
	summons = m["summons"]
	critters = m.get("critters", {})
	items = _json("items.json").get("items", {}) if FileAccess.file_exists("res://data/items.json") else {}
	var hj: Dictionary = _json("heroes.json") if FileAccess.file_exists("res://data/heroes.json") else {}
	heroes = hj.get("heroes", {})
	progression = _json("progression.json") if FileAccess.file_exists("res://data/progression.json") else {}
	hero_order = hj.get("order", heroes.keys())
	fx = _json("fx.json")["fx"]
	music = _json("music.json")
	special_waves = _json("special_waves.json") if FileAccess.file_exists("res://data/special_waves.json") else {}
	campaign = _json("campaign.json")
	catalog = _json("spell_catalog.json").get("spells", {})


func _json(file: String) -> Variant:
	var path := DATA + file
	var text := FileAccess.get_file_as_string(path)
	if text.is_empty():
		push_error("Données manquantes : " + path)
		return {}
	var v: Variant = JSON.parse_string(text)
	if v == null:
		push_error("JSON invalide : " + path)
		return {}
	if file.get_file().get_basename() in SHOWN or file.begins_with("maps/"):
		I18n.localize(v)  # texts shown to the player, in the chosen language
	return v


## Data files with texts shown to the player (translated when read).
const SHOWN := ["classes", "spells", "outfits", "monsters", "items", "heroes", "progression", "campaign", "ultimate", "special_waves"]


## Catalogue entry of the original spell a tower spell is based on (spells.json "dofus" id).
func spell_entry(spell_key: String) -> Dictionary:
	var sp: Dictionary = spells.get(spell_key, {})
	var e: Dictionary = catalog.get(str(int(sp.get("dofus", -1))), {})
	if sp.has("fx_speed") and not e.is_empty():
		# the clip played faster for this spell (EX-362): its own copy of the entry, made once
		if not _fast_entries.has(spell_key):
			var c := e.duplicate()
			c["fx_speed"] = float(sp["fx_speed"])
			_fast_entries[spell_key] = c
		return _fast_entries[spell_key]
	return e


var _fast_entries := {}


func load_map(map_id: String) -> Dictionary:
	if map_id == Ultimate.MAP_ID:
		return Ultimate.current_map()  # generated from the run's seed, not read from a file (EX-233)
	return _json("maps/%s.json" % map_id)


func map_name(map_id: String) -> String:
	return String(load_map(map_id).get("name", map_id))


## kind: "characters" | "monsters" | "fx"
var atlas_load_ms: Dictionary = {}  ## key -> load time (perf diagnostics)
var _prefetched: Dictionary = {}  ## atlas key -> {gen, pages} once its pages were requested on a loader thread
var _atlas_gen: Dictionary = {}  ## atlas key -> generation (battle count) of its last use
var _gen := 0


## Called when a battle loads. Atlases nobody asked for during the last two battles leave the cache, and
## prefetched pages never picked up are released: a long session over many maps (the Ultimate mode changes
## bestiary at every stage) no longer keeps every monster and outfit in memory (EX-230, D79).
## Sprites still on screen keep their own reference, so nothing visible is ever unloaded.
func begin_generation() -> int:
	_gen += 1
	var dropped := 0
	for key in _atlases.keys():
		if int(_atlas_gen.get(key, 0)) < _gen - 1:
			_atlases.erase(key)
			_atlas_gen.erase(key)
			atlas_load_ms.erase(key)
			dropped += 1
	for key in _prefetched.keys():
		if _atlases.has(key) or int(_prefetched[key]["gen"]) >= _gen - 1:
			continue
		for p in _prefetched[key]["pages"]:
			if TexPack.has(p):
				TexPack.discard(p)
			elif ResourceLoader.load_threaded_get_status(p) != ResourceLoader.THREAD_LOAD_INVALID_RESOURCE:
				ResourceLoader.load_threaded_get(p)  # hands the finished load over, which frees it
		_prefetched.erase(key)
	return dropped



## Quitting: no page unpacking may still run while the engine shuts down (EX-349).
func _exit_tree() -> void:
	TexPack.drain()

func cached_atlases() -> int:
	return _atlases.size()


## Starts loading an atlas's texture pages on background threads; DB.atlas() later picks them up
## (waiting only if a page is not finished yet), so the first use does not freeze the game.
func prefetch(kind: String, name: String) -> void:
	var key := kind + "/" + name
	if name == "" or _atlases.has(key) or _prefetched.has(key):
		return
	var requested: Array = []
	_prefetched[key] = {"gen": _gen, "pages": requested}
	var path := GEN + key + ".json"
	if not FileAccess.file_exists(path):
		return
	var data: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	if data is Dictionary:
		for page in data.get("pages", []):
			var tex_path: String = path.get_base_dir().path_join(str(page))
			if TexPack.has(tex_path):
				TexPack.request(tex_path)  # the PC build's compressed pages (EX-306)
				requested.append(tex_path)
			elif TexPack.missing(tex_path):
				continue  # the PC build without its optional 4K pack: that set is not there
			elif not ResourceLoader.has_cached(tex_path):
				ResourceLoader.load_threaded_request(tex_path, "", false)
				requested.append(tex_path)


func atlas(kind: String, name: String) -> Atlas:
	var key := kind + "/" + name
	if not _atlases.has(key):
		var path := GEN + key + ".json"
		var t0 := Time.get_ticks_usec()
		_atlases[key] = Atlas.load_from(path) if FileAccess.file_exists(path) else null
		atlas_load_ms[key] = (Time.get_ticks_usec() - t0) / 1000.0
	_atlas_gen[key] = _gen
	return _atlases[key]


func monster_atlas(gfx: int) -> Atlas:
	return atlas("monsters" + sprite_set, "m%d" % gfx)


func outfit_atlas(outfit_id: String) -> Atlas:
	return atlas("characters" + sprite_set, outfit_id)


## Characters and monsters exist at two texel densities (tools/build/build_assets.SPRITE_DENSITIES):
## "_1x" = one texel per screen pixel on a 2560x1440 window, "" = 4K. Like Flash, which rasterises its
## vectors at the screen's resolution, the set closest to the real pixel scale is drawn (no 1.5x
## minification blur on 1440p/1080p screens, no upscale on 4K).
var sprite_set := "_1x"


## Picks the sprite set for the current window (called when a map loads).
func choose_sprite_set() -> void:
	var w := Settings.render_size()  # the resolution the game is drawn at, not the window (EX-281)
	var px_scale := minf(float(w.x) / 2560.0, float(w.y) / 1440.0)
	var want := "" if px_scale > 1.2 else "_1x"
	if not has_sprite_set(want):
		want = "_1x" if want == "" else ""  # a build may ship one set only (the lighter builds have no 4K set)
	sprite_set = want


## True when the sprites of a density ("" = 4K, "_1x") are in this build. Asked through a file, not a folder:
## folders cannot be listed reliably inside an exported game.
func has_sprite_set(suffix: String) -> bool:
	var json := "%scharacters%s/%s.json" % [GEN, suffix, String(classes.get("cra", {}).get("levels", [{}])[0].get("outfit", "cra_0"))]
	if not FileAccess.file_exists(json):
		return false
	if TexPack.active():
		# the PC build: the 4K set is an optional download (EX-306), its pages may be missing beside the game
		var data: Variant = JSON.parse_string(FileAccess.get_file_as_string(json))
		var pages: Array = data.get("pages", []) if data is Dictionary else []
		return not pages.is_empty() and TexPack.has(json.get_base_dir().path_join(str(pages[0])))
	return true


func fx_atlas(fx_key: String) -> Atlas:
	return atlas("fx", fx_key) if fx_key != "" else null


func element_index(el: String) -> int:
	return maxi(0, ELEMENTS.find(el))


func spell_icon(spell_key: String) -> Texture2D:
	var sp: Dictionary = spells.get(spell_key, {})
	if not sp.has("icon"):
		return null
	var path := GEN + "icons/spells/%d.png" % int(sp["icon"])
	return load(path) if ResourceLoader.exists(path) else null


func spell_icon_by_id(icon_id: int) -> Texture2D:
	var path := GEN + "icons/spells/%d.png" % icon_id
	return load(path) if ResourceLoader.exists(path) else null


func class_icon(class_key: String) -> Texture2D:
	var c: Dictionary = classes.get(class_key, {})
	var path := GEN + "icons/classes/%d.png" % int(c.get("symbol", 0))
	return load(path) if ResourceLoader.exists(path) else null


## Classic Dofus class head (artworks/mini): the most recognisable class picture at small sizes.
func class_head(class_key: String) -> Texture2D:
	var c: Dictionary = classes.get(class_key, {})
	var path := GEN + "icons/mini/%d.png" % int(c.get("gfx", 0))
	return load(path) if ResourceLoader.exists(path) else class_icon(class_key)


func class_face(class_key: String) -> Texture2D:
	var c: Dictionary = classes.get(class_key, {})
	var path := GEN + "icons/faces/%d.png" % int(c.get("gfx", 0))
	return load(path) if ResourceLoader.exists(path) else null


## Level definition for a tower: index 0..4, branch "" for levels 0-2.
func tower_level(class_key: String, level: int, branch: String) -> Dictionary:
	var c: Dictionary = classes[class_key]
	if level < 3:
		return c["levels"][level]
	return c["branches"][branch]["levels"][level - 3]
