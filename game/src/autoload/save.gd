extends Node
## Campaign progress (stars, unlocked maps, records, permanent upgrades) and the Ultimate mode's records.
## Written to user://save.json: changes of one frame are grouped into one atomic write (temporary file, then
## rename), the previous file is kept as save.json.bak, an unreadable file is set aside and the backup takes
## over, and older versions are migrated (EX-229, D79).

const PLAYER_PATH := "user://save.json"
const TEST_PATH := "user://save_test.json"  ## automated tests never touch the player's progress
var PATH := PLAYER_PATH
const VERSION := 2  ## 2: last_team is kept, Ultimate mode block (0.22)

var data: Dictionary = defaults()


## A fresh, empty save.
func defaults() -> Dictionary:
	return {
		"version": VERSION,
		"maps": {},        ## map_id -> {stars, best_lives, wins, losses, challenges: {}}
		"upgrades": {},    ## upgrade_id -> rank
		"seen_monsters": [],
		"seen_classes": [],
		"seen_items": [],  ## items obtained at least once in a battle (collection, EX-328)
		"boss_kills": 0,  ## bosses defeated, every battle (achievement, EX-345)
		"won_with": [],  ## classes that were in the team of a won campaign map (achievement, EX-345)
		"heroes": {},      ## hero_id -> {xp, ranks: {spell_id: rank}}
		"last_hero": "",
		"last_team": [],   ## classes of the last team chosen (it was written but never read back: D79)
		"achievements": [],  ## unlocked achievement ids, in order
		"ultimate": {},    ## Ultimate mode: records, statistics, milestones, current run (see ultimate.gd)
		"paused": {},      ## battles left on pause (EX-255): "campaign" and "ultimate" -> checkpoint (see Level)
		"godmode": false,  ## code GODMODE entered in the options (EX-262): everything unlocked, records untouched
	}


var load_note := ""  ## "" | "backup" (the main file was unreadable, the backup was loaded) | "reset" (nothing readable)
var _dirty := false

signal achievement_unlocked(id: String)


func _ready() -> void:
	var args := OS.get_cmdline_user_args()
	for flag in ["--autoplay", "--bench", "--uitest", "--audiotest", "--displaytest", "--profile", "--testsave", "--ultimatetest", "--animtest", "--savetest", "--resumetest", "--touchtest", "--padtest", "--mapshots", "--clickaudit", "--texpackcheck", "--menutour", "--uiaudit", "--battleshots"]:
		for a in args:
			if a.begins_with(flag):
				PATH = TEST_PATH
	if "--savetest" in args:
		PATH = "user://save_selftest.json"  # the save's own check works on a file nothing else uses
	# profiles (EX-337): the first one is the file above, so an existing save becomes "Profil 1" untouched
	_base = PATH.get_basename()
	_index_path = "user://profiles.json" if PATH == PLAYER_PATH else _base + "_profiles.json"
	_load_profiles()
	PATH = profile_file(current_profile())
	load_save()


func load_save() -> void:
	load_note = ""
	var v: Variant = _read(PATH)
	if v == null:
		if FileAccess.file_exists(PATH):
			# unreadable: never silently overwritten, it is set aside for a manual rescue
			_set_aside(PATH, "illisible")
			load_note = "reset"
		v = _read(PATH + ".bak")
		if v != null:
			load_note = "backup"
			print("[save] fichier principal absent ou illisible : sauvegarde de secours chargée")
	if v == null:
		return
	var from := int(v.get("version", 0))
	if from > VERSION:
		_set_aside(PATH, "v%d" % from)  # written by a newer game: kept intact beside the one this version writes
	elif from < VERSION:
		_set_aside(PATH, "v%d" % from)
		v = _migrate(v, from)
	for k in data:
		# a key of the wrong type (hand-edited or damaged file) keeps its default instead of crashing later
		if k != "version" and v.has(k) and typeof(v[k]) == typeof(data[k]):
			data[k] = v[k]
		elif k != "version" and v.has(k) and typeof(data[k]) == TYPE_INT and typeof(v[k]) == TYPE_FLOAT:
			data[k] = int(v[k])  # JSON reads every number back as a float: a counter (boss_kills) was reset (EX-424)
	catch_up_achievements()


# ------------------------------------------------------------------ profiles (EX-337)
## Several players on one device: each profile has its own save file (campaign, heroes, upgrades, Ultimate mode,
## collections, battles on pause); the options stay shared. Index in user://profiles.json:
## {"current": id, "list": [{"id", "name"}]}. Profile 1 is user://save.json, profile n user://save_<n>.json.
const MAX_PROFILES := 5
const PROFILE_NAME_MAX := 18
var profiles: Dictionary = {"current": 1, "list": [{"id": 1, "name": ""}]}
var _base := "user://save"
var _index_path := "user://profiles.json"

signal profile_changed


func profile_file(id: int) -> String:
	return _base + (".json" if id == 1 else "_%d.json" % id)


func _load_profiles() -> void:
	var v: Variant = null
	if FileAccess.file_exists(_index_path):
		v = JSON.parse_string(FileAccess.get_file_as_string(_index_path))
	var list: Array = []
	if v is Dictionary and v.get("list") is Array:
		for p in v["list"]:
			if not p is Dictionary:
				continue
			var id := int(p.get("id", 0))
			if id >= 1 and id <= MAX_PROFILES and not list.any(func(q): return q["id"] == id):
				list.append({"id": id, "name": String(p.get("name", "")).left(PROFILE_NAME_MAX), "icon": String(p.get("icon", ""))})
	if list.is_empty():
		list = [{"id": 1, "name": ""}]
	list.sort_custom(func(a, b): return a["id"] < b["id"])
	var cur := int(list[0]["id"])
	if v is Dictionary:
		cur = int(v.get("current", cur))
	if not list.any(func(q): return q["id"] == cur):
		cur = int(list[0]["id"])
	profiles = {"current": cur, "list": list}


func _write_profiles() -> void:
	var f := FileAccess.open(_index_path, FileAccess.WRITE)
	if f:
		f.store_string(JSON.stringify(profiles, "\t"))
		f.close()


func current_profile() -> int:
	return int(profiles["current"])


func profile_ids() -> Array:
	return (profiles["list"] as Array).map(func(p): return int(p["id"]))


## A profile's icon (EX-383): one of the faces of data/profile_icons.json, Ganymède when none was chosen.
func profile_icon(id: int) -> String:
	for p in profiles["list"]:
		if int(p["id"]) == id and UITheme.profile_icon_ids().has(String(p.get("icon", ""))):
			return String(p["icon"])
	return UITheme.default_profile_icon()


func set_profile_icon(id: int, icon: String) -> void:
	for p in profiles["list"]:
		if int(p["id"]) == id:
			p["icon"] = icon
	_write_profiles()
	profile_changed.emit()


func profile_name(id: int) -> String:
	for p in profiles["list"]:
		if int(p["id"]) == id and String(p["name"]).strip_edges() != "":
			return String(p["name"])
	return I18n.t("Profil %d") % id


## What a profile's card shows: stars, maps won, best Ultimate stage. Read from its file (the current one from
## memory); an empty profile gives zeros.
func profile_summary(id: int) -> Dictionary:
	var d: Variant = data if id == current_profile() else _read(profile_file(id))
	var out := {"stars": 0, "maps": 0, "ultimate": 0}
	if not d is Dictionary:
		return out
	for m in (d as Dictionary).get("maps", {}).values():
		if m is Dictionary and int(m.get("stars", 0)) > 0:
			out["maps"] += 1
			out["stars"] += int(m["stars"])
	var u: Variant = (d as Dictionary).get("ultimate", {})
	if u is Dictionary:
		out["ultimate"] = int(u.get("best_stage", 0))
	return out


func _remove(path: String) -> void:
	for f in [path, path + ".bak"]:
		if FileAccess.file_exists(f):
			DirAccess.remove_absolute(ProjectSettings.globalize_path(f))


## A new, empty profile (the first free number), which becomes the current one; 0 when there are already
## MAX_PROFILES.
func create_profile(name: String) -> int:
	var ids := profile_ids()
	if ids.size() >= MAX_PROFILES:
		return 0
	var id := 1
	while ids.has(id):
		id += 1
	_remove(profile_file(id))  # leftovers of a deleted profile (kept aside already)
	(profiles["list"] as Array).append({"id": id, "name": name.strip_edges().left(PROFILE_NAME_MAX)})
	(profiles["list"] as Array).sort_custom(func(a, b): return int(a["id"]) < int(b["id"]))
	switch_profile(id)
	return id


func rename_profile(id: int, name: String) -> void:
	for p in profiles["list"]:
		if int(p["id"]) == id:
			p["name"] = name.strip_edges().left(PROFILE_NAME_MAX)
	_write_profiles()
	profile_changed.emit()


## Plays on another profile: the current one is written, the other one read; everything that showed the progress
## is rebuilt (progress_changed).
func switch_profile(id: int) -> void:
	if not profile_ids().has(id):
		return
	flush()
	profiles["current"] = id
	_write_profiles()
	PATH = profile_file(id)
	data = defaults()
	load_save()
	_after_new_data()


## Starts a profile over: its progress is erased (a copy is kept beside it, <file>.avant_reinit.json).
func reset_profile(id: int) -> void:
	if not profile_ids().has(id):
		return
	if id == current_profile():
		flush()
	_set_aside(profile_file(id), "avant_reinit")
	_remove(profile_file(id))
	if id == current_profile():
		data = defaults()
		_dirty = true
		flush()
		_after_new_data()
	else:
		profile_changed.emit()


## Removes a profile (never the last one); its file is kept aside (<file>.supprime.json). Deleting the current
## profile moves to the first remaining one.
func delete_profile(id: int) -> void:
	var ids := profile_ids()
	if ids.size() <= 1 or not ids.has(id):
		return
	if id == current_profile():
		switch_profile(ids[0] if ids[0] != id else ids[1])
	_set_aside(profile_file(id), "supprime")
	_remove(profile_file(id))
	profiles["list"] = (profiles["list"] as Array).filter(func(p): return int(p["id"]) != id)
	_write_profiles()
	profile_changed.emit()


## Whatever kept a copy of the progress in memory reads it again (the Ultimate run, the hero and team picked).
func _after_new_data() -> void:
	Game.hero_id = ""
	Game.team = []
	Ultimate.reload_from_save()
	progress_changed.emit()  # the menus are rebuilt with it (profile_changed only tells a name or another profile changed)


func _read(path: String) -> Variant:
	if not FileAccess.file_exists(path):
		return null
	var json := JSON.new()
	if json.parse(FileAccess.get_file_as_string(path)) != OK:
		return null
	var v: Variant = json.data
	return v if v is Dictionary and v.has("version") and v.get("maps") is Dictionary else null


func _set_aside(path: String, tag: String) -> void:
	if FileAccess.file_exists(path):
		DirAccess.copy_absolute(ProjectSettings.globalize_path(path), ProjectSettings.globalize_path("%s.%s.json" % [path.get_basename(), tag]))


## Brings an older save to the current layout. Version 1 had every campaign key already; "last_team" was
## written without being declared and the Ultimate block did not exist: both are taken or created here.
func _migrate(v: Dictionary, from: int) -> Dictionary:
	if from < 2:
		if not v.get("last_team") is Array:
			v["last_team"] = []
		if not v.get("ultimate") is Dictionary:
			v["ultimate"] = {}
	print("[save] sauvegarde migrée de la version %d à la version %d" % [from, VERSION])
	return v


## Asks for a save: every change of the same frame ends up in one write (a battle's end made up to six).
func write() -> void:
	if _dirty:
		return
	_dirty = true
	flush.call_deferred()


## Writes now if something changed (also called when the game closes).
func flush() -> void:
	if not _dirty:
		return
	_dirty = false
	data["version"] = VERSION
	var tmp := PATH + ".tmp"
	var f := FileAccess.open(tmp, FileAccess.WRITE)
	if f == null:
		push_error("Sauvegarde impossible : %s" % FileAccess.get_open_error())
		return
	f.store_string(JSON.stringify(data, "\t"))
	var err := f.get_error()
	f.close()
	if err != OK:
		push_error("Sauvegarde incomplète (%d) : l'ancienne est conservée" % err)
		return
	var abs_path := ProjectSettings.globalize_path(PATH)
	if FileAccess.file_exists(PATH) and _read(PATH) != null:
		DirAccess.rename_absolute(abs_path, abs_path + ".bak")  # the last good file stays as the backup
	DirAccess.rename_absolute(ProjectSettings.globalize_path(tmp), abs_path)


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST or what == NOTIFICATION_PREDELETE or what == NOTIFICATION_EXIT_TREE:
		flush()


# ------------------------------------------------------------------ battles left on pause (EX-255)
## The checkpoint of the battle left on pause in a mode ("campaign" or "ultimate"), {} when there is none or
## when it no longer matches the game's data (map removed, another run).
func paused_battle(mode := "campaign") -> Dictionary:
	var cp: Variant = data["paused"].get(mode, {})
	if not cp is Dictionary or (cp as Dictionary).is_empty():
		return {}
	if mode == "campaign":
		for m in DB.campaign.get("maps", []):
			if String(m["id"]) == String(cp.get("map", "")) and m.get("playable", false):
				return cp
		return {}
	var run: Dictionary = data["ultimate"].get("run", {}) if data["ultimate"].get("run", {}) is Dictionary else {}
	if run.is_empty() or String(run.get("seed", "")) != String(cp.get("seed", "")) or int(run.get("stage", 0)) != int(cp.get("stage", -1)):
		return {}
	return cp


func set_paused(mode: String, cp: Dictionary) -> void:
	data["paused"][mode] = cp
	write()


func clear_paused(mode := "campaign") -> void:
	if data["paused"].has(mode):
		data["paused"].erase(mode)
		write()


# ------------------------------------------------------------------ GODMODE (EX-262)
## Entering the code GODMODE in the options unlocks everything: every map, every hero at its highest level, the
## Ultimate mode, the challenges, every class on every map, enough stars for the whole tree, the full bestiary.
## It is a flag read by each lock, not fake wins: records, stars won and achievements stay the player's own, and
## the options can turn it off again.
signal godmode_changed
signal progress_changed  ## the progress was replaced or extended at once (campaign code, imported save)
const GOD_CODE := "GODMODE"


func godmode() -> bool:
	return bool(data.get("godmode", false))


## Returns true when the code is right (spaces and case do not matter).
func try_code(code: String) -> bool:
	if code.strip_edges().to_upper().replace(" ", "") != GOD_CODE:
		return false
	set_godmode(true)
	return true


func set_godmode(on: bool) -> void:
	if godmode() == on:
		return
	data["godmode"] = on
	if not on and spent_stars() > total_stars():
		data["upgrades"] = {}  # stars bought with the code's stars are given back to the tree
	write()
	godmode_changed.emit()


## Stars the whole tree costs: what the code adds, so that every upgrade can be bought.
func _tree_cost() -> int:
	var n := 0
	for u in DB.progression.get("upgrades", []):
		for c in u.get("cost", []):
			n += int(c)
	return n


# ------------------------------------------------------------------ campaign codes (EX-275, D100)
## Retro-game passwords: after a win on a campaign map, its code is shown; typed in the options' Code field it gives
## back that level of the campaign (every map up to it won, the next one open). The same for every player, short,
## a wink at Dofus. Spaces, dashes and case do not matter.
const CAMPAIGN_CODES := {
	"astrub_fields": "TOFU-TOUFFU",
	"tainela": "PIOU-PIOU",
	"calanques_astrub": "CRABE-A-KAMAS",
	"foret_amakna": "BOUFTOU-ZEN",
	"scarafeuilles": "SCARABOOGIE",
	"craqueleurs": "CRAQUE-BOULE",
	"cimetiere_amakna": "CHAFER-RIGOLO",
	"abraknydes": "ABRAKA-DABRA",
	"lande_sidimote": "BWORK-BWORK",
	"plage_corail": "KWAK-PLOUF",
	"foret_pandala": "PANDA-PICOLE",
	"kitsounes": "KITSOU-BISOU",
	"jungle_obscure": "MOSKITO-GLOUP",
	"cimetiere_tortures": "IOP-SANS-TETE",
	"antre_peki_garou": "PEKI-WOUF",
	"sanctuaire_pandala": "GROBE-LOBE",
	"sanctuaire_kutan": "DEMON-DODO",
	"belvedere": "DOFUS-OCRE",
}
const CODE_STARS := 2  ## a code cannot know how well each map went: a plain win, never lowering a better record


func campaign_code(map_id: String) -> String:
	return String(CAMPAIGN_CODES.get(map_id, ""))


static func _norm_code(c: String) -> String:
	var out := ""
	for ch in c.to_upper():
		if (ch >= "A" and ch <= "Z") or (ch >= "0" and ch <= "9"):
			out += ch
	return out


## Applies a campaign code: returns the id of the last map it marks as won, "" when the code is not one.
func apply_campaign_code(code: String) -> String:
	var n := _norm_code(code)
	if n == "":
		return ""
	var maps: Array = DB.campaign.get("maps", [])
	for i in maps.size():
		if _norm_code(campaign_code(String(maps[i]["id"]))) != n:
			continue
		for j in i + 1:
			var mid := String(maps[j]["id"])
			var r := map_record(mid)
			if int(r["stars"]) <= 0:
				r["stars"] = CODE_STARS
				r["wins"] = maxi(1, int(r["wins"]))
				data["maps"][mid] = r
		write()
		progress_changed.emit()
		return String(maps[i]["id"])
	return ""


# ------------------------------------------------------------------ export / import (EX-274, D100)
## The whole save as one line of text (gzip + base64), the same in a file or pasted: it goes from PC to phone to
## browser. A raw save.json is accepted too.
const EXPORT_TAG := "RDSAVE1:"


func export_text() -> String:
	var raw := JSON.stringify(data).to_utf8_buffer()
	return EXPORT_TAG + Marshalls.raw_to_base64(raw.compress(FileAccess.COMPRESSION_GZIP))


## Replaces the progress with an exported save. Returns "" when done, else why it was refused; the current save
## is kept beside it first (save.avant_import.json).
func import_text(text: String) -> String:
	var t := text.strip_edges()
	var json_text := ""
	if t.begins_with(EXPORT_TAG):
		var z := Marshalls.base64_to_raw(t.trim_prefix(EXPORT_TAG).strip_edges())
		if z.is_empty():
			return I18n.t("texte de sauvegarde abîmé")
		var raw := z.decompress_dynamic(32 * 1024 * 1024, FileAccess.COMPRESSION_GZIP)
		if raw.is_empty():
			return I18n.t("texte de sauvegarde abîmé")
		json_text = raw.get_string_from_utf8()
	elif t.begins_with("{"):
		json_text = t
	else:
		return I18n.t("ce n'est pas une sauvegarde de Retro Defenders")
	var v: Variant = JSON.parse_string(json_text)
	if not (v is Dictionary and v.has("version") and v.get("maps") is Dictionary):
		return I18n.t("ce n'est pas une sauvegarde de Retro Defenders")
	var from := int(v.get("version", 0))
	if from > VERSION:
		return I18n.t("sauvegarde d'une version plus récente du jeu")
	if from < VERSION:
		v = _migrate(v, from)
	flush()
	_set_aside(PATH, "avant_import")
	var fresh := defaults()
	for k in fresh:
		if k != "version" and v.has(k) and typeof(v[k]) == typeof(fresh[k]):
			fresh[k] = v[k]
		elif k != "version" and v.has(k) and typeof(fresh[k]) == TYPE_INT and typeof(v[k]) == TYPE_FLOAT:
			fresh[k] = int(v[k])
	data = fresh
	catch_up_achievements()
	write()
	flush()
	Ultimate.reload_from_save()  # the run in progress is the imported one
	progress_changed.emit()  # every lock is read again
	return ""


func map_record(map_id: String) -> Dictionary:
	return data["maps"].get(map_id, {"stars": 0, "best_lives": 0, "wins": 0, "losses": 0, "challenges": {}})


func record_result(map_id: String, won: bool, lives: int, stars: int) -> void:
	var r := map_record(map_id)
	if won:
		r["wins"] = int(r["wins"]) + 1
		r["stars"] = maxi(int(r["stars"]), stars)
		r["best_lives"] = maxi(int(r["best_lives"]), lives)
	else:
		r["losses"] = int(r["losses"]) + 1
	data["maps"][map_id] = r
	write()


# ------------------------------------------------------------------ heroes (EX-159..161)
const HERO_MAX_LEVEL := 10


func hero_unlocked(hero_id: String) -> bool:
	if godmode():
		return DB.heroes.has(hero_id)
	var h: Dictionary = DB.heroes.get(hero_id, {})
	var after := int(h.get("unlock_after", 0))
	if after < 0:
		return true
	var maps: Array = DB.campaign.get("maps", [])
	return after < maps.size() and int(map_record(maps[after]["id"])["stars"]) > 0


func hero_record(hero_id: String) -> Dictionary:
	return data["heroes"].get(hero_id, {"xp": 0, "ranks": {}})


## Hero level from its experience: level n needs 120 * (n - 1) * n / 2 xp (120, 360, 720...).
func hero_level(hero_id: String) -> int:
	if godmode():
		return HERO_MAX_LEVEL
	var xp := int(hero_record(hero_id)["xp"])
	var lv := 1
	while lv < HERO_MAX_LEVEL and xp >= 60 * lv * (lv + 1):
		lv += 1
	return lv


func hero_xp_bounds(hero_id: String) -> Vector2i:
	var lv := hero_level(hero_id)
	return Vector2i(60 * (lv - 1) * lv, 60 * lv * (lv + 1))


## Hero points: one per level above 1; each spell rank above 1 costs one.
func hero_points(hero_id: String) -> int:
	var spent := 0
	for r in hero_record(hero_id)["ranks"].values():
		spent += int(r) - 1
	return hero_level(hero_id) - 1 - spent


func raise_hero_spell(hero_id: String, spell_id: String) -> bool:
	var rec := hero_record(hero_id)
	var r := int(rec["ranks"].get(spell_id, 1))
	if r >= 3 or hero_points(hero_id) <= 0:
		return false
	rec["ranks"][spell_id] = r + 1
	data["heroes"][hero_id] = rec
	write()
	return true


func add_hero_xp(hero_id: String, xp: int) -> int:
	var before := hero_level(hero_id)
	var rec := hero_record(hero_id)
	rec["xp"] = int(rec["xp"]) + xp
	data["heroes"][hero_id] = rec
	write()
	if hero_level(hero_id) >= HERO_MAX_LEVEL and not godmode():
		unlock_achievement("heros_10")  # campaign or Ultimate mode alike (EX-424)
	return hero_level(hero_id) - before


func total_stars() -> int:
	var n := 0
	for m in data["maps"].values():
		n += int(m.get("stars", 0))
		for c in m.get("challenges", {}).values():
			n += 1 if c else 0
	return n


func spent_stars() -> int:
	var n := 0
	for id in data["upgrades"]:
		n += int(data["upgrades"][id].get("spent", 0)) if data["upgrades"][id] is Dictionary else 0
	return n


# ------------------------------------------------------------------ star tree (EX-169)
func available_stars() -> int:
	return total_stars() + (_tree_cost() if godmode() else 0) - spent_stars()


func upgrade_def(id: String) -> Dictionary:
	for u in DB.progression.get("upgrades", []):
		if u["id"] == id:
			return u
	return {}


func upgrade_rank(id: String) -> int:
	var u: Variant = data["upgrades"].get(id, {})
	return int(u.get("rank", 0)) if u is Dictionary else 0


func next_upgrade_cost(id: String) -> int:
	var costs: Array = upgrade_def(id).get("cost", [])
	var r := upgrade_rank(id)
	return int(costs[r]) if r < costs.size() else -1


func buy_upgrade(id: String) -> bool:
	var cost := next_upgrade_cost(id)
	if cost < 0 or available_stars() < cost:
		return false
	data["upgrades"][id] = {"rank": upgrade_rank(id) + 1, "spent": int(data["upgrades"].get(id, {}).get("spent", 0)) + cost}
	write()
	return true


func reset_upgrades() -> void:
	data["upgrades"] = {}
	write()


## Total effect of the tree on one stat ("damage", "range", "cooldown", "summon_hp", "start_kamas", "lives", "spell").
func upgrade_value(stat: String) -> float:
	var v := 0.0
	for u in DB.progression.get("upgrades", []):
		if u["stat"] == stat:
			v += float(u["per_rank"]) * upgrade_rank(u["id"])
	return v


# ------------------------------------------------------------------ achievements and challenges
func unlock_achievement(id: String) -> void:
	if data["achievements"].has(id):
		return
	data["achievements"].append(id)
	write()
	achievement_unlocked.emit(id)


## A boss down (EX-345): the first one, then ten over every battle.
func count_boss_kill() -> void:
	data["boss_kills"] = int(data["boss_kills"]) + 1
	unlock_achievement("boss_1")
	if int(data["boss_kills"]) >= 10:
		unlock_achievement("boss_10")
	write()


## After a campaign map is won (EX-345): the whole campaign, its stars, the twelve classes.
func check_campaign_achievements(team: Array) -> void:
	var maps: Array = DB.campaign.get("maps", [])
	var won := 0
	var full := 0
	for m in maps:
		var s := int(map_record(String(m["id"]))["stars"])
		won += 1 if s > 0 else 0
		full += 1 if s >= 3 else 0
	if not maps.is_empty() and won == maps.size():
		unlock_achievement("campagne_finie")
	if not maps.is_empty() and full == maps.size():
		unlock_achievement("etoiles_max")
	if total_stars() >= 30:
		unlock_achievement("etoiles_30")
	for k in team:
		if not data["won_with"].has(String(k)):
			data["won_with"].append(String(k))
	if DB.class_order.all(func(k): return data["won_with"].has(k)):
		unlock_achievement("toutes_classes")
	write()


## Achievements whose condition the save already meets (EX-424): progress made before an achievement existed, or
## in a mode that did not check it, unlocks it when the save is read. Only lasting records count (stars, maps,
## challenges, bosses, collections, heroes, classes, Ultimate stage); the in-battle feats cannot be rebuilt.
func catch_up_achievements() -> void:
	var before: int = data["achievements"].size()
	var met: Array = []
	var maps: Array = DB.campaign.get("maps", [])
	var won := 0
	var full := 0
	for m in maps:
		var r: Dictionary = data["maps"].get(String(m["id"]), {})
		won += 1 if int(r.get("stars", 0)) > 0 else 0
		full += 1 if int(r.get("stars", 0)) >= 3 else 0
	for r in data["maps"].values():
		if r is Dictionary:
			var ch: Dictionary = r.get("challenges", {})
			if ch.get("heroique", false):
				met.append("heroique_1")
			if ch.get("fer", false):
				met.append("fer_1")
	if won > 0:
		met.append("premiere_victoire")
	if not maps.is_empty() and won == maps.size():
		met.append("campagne_finie")
	if not maps.is_empty() and full == maps.size():
		met.append("etoiles_max")
	var stars := total_stars()
	if stars >= 15:
		met.append("etoiles_15")
	if stars >= 30:
		met.append("etoiles_30")
	if int(data["boss_kills"]) >= 1:
		met.append("boss_1")
	if int(data["boss_kills"]) >= 10:
		met.append("boss_10")
	if data["seen_items"].size() >= 25:
		met.append("objets_25")
	if data["seen_monsters"].size() >= 100:
		met.append("bestiaire_100")
	for h in data["heroes"]:
		# the level from the experience itself (hero_level() says 10 with the GODMODE code: nothing earned for show)
		if int(hero_record(String(h)).get("xp", 0)) >= 60 * (HERO_MAX_LEVEL - 1) * HERO_MAX_LEVEL:
			met.append("heros_10")
	if not DB.class_order.is_empty() and DB.class_order.all(func(k): return data["won_with"].has(k)):
		met.append("toutes_classes")
	var u: Variant = data.get("ultimate", {})
	if u is Dictionary and int(u.get("best_stage", 0)) >= 10:
		met.append("ultime_10")
	for id in met:
		if not data["achievements"].has(id):
			data["achievements"].append(id)
	if data["achievements"].size() != before:
		print("[save] succès rattrapés : %s" % ", ".join(data["achievements"].slice(before)))
		write()


func achievement_def(id: String) -> Dictionary:
	for a in DB.progression.get("achievements", []):
		if a["id"] == id:
			return a
	return {}


func current_title() -> String:
	var ach: Array = data["achievements"]
	return String(achievement_def(ach.back()).get("title", "")) if not ach.is_empty() else ""


func record_challenge(map_id: String, challenge: String) -> void:
	var r := map_record(map_id)
	var ch: Dictionary = r.get("challenges", {})
	ch[challenge] = true
	r["challenges"] = ch
	data["maps"][map_id] = r
	write()


func is_unlocked(map_id: String) -> bool:
	var maps: Array = DB.campaign.get("maps", [])
	if godmode():
		return maps.any(func(m): return m["id"] == map_id)
	for i in maps.size():
		if maps[i]["id"] == map_id:
			return i == 0 or int(map_record(maps[i - 1]["id"])["stars"]) > 0
	return false


## Classes that may defend a map: the map's own list, or all twelve with GODMODE.
func allowed_classes(map: Dictionary) -> Array:
	return DB.class_order if godmode() else map.get("classes", DB.class_order)


## Monsters shown in the bestiary: those met, or all of them with GODMODE.
func seen_monsters() -> Array:
	return DB.monsters.keys() if godmode() else data.get("seen_monsters", [])


func seen_items() -> Array:
	return DB.items.keys() if godmode() else data.get("seen_items", [])


func mark_seen(kind: String, id: String) -> void:
	var key := "seen_" + kind
	if not data[key].has(id):
		data[key].append(id)
		# collections (EX-345)
		if kind == "items" and data[key].size() >= 25:
			unlock_achievement("objets_25")
		elif kind == "monsters" and data[key].size() >= 100:
			unlock_achievement("bestiaire_100")
