extends Node
## Automatic check of the save file's reliability (EX-229). Launch: godot --headless --path game -- --savetest
## Works on its own file (user://save_selftest.json), never on the player's. Checks: migration of a version 1
## file (and that the old file is kept aside), grouping of the writes of one frame, the backup copy, recovery
## from an unreadable main file, behaviour when nothing is readable, a key of the wrong type, and that the
## Ultimate mode's run and records survive a reload. Exit code 0 when everything passed.

var _fails := 0


func _ready() -> void:
	_run.call_deferred()


func _check(name: String, ok: bool, detail := "") -> void:
	print("[savetest] %s %s %s" % ["PASS" if ok else "FAIL", name, detail])
	if not ok:
		_fails += 1


func _write_raw(path: String, text: String) -> void:
	var f := FileAccess.open(path, FileAccess.WRITE)
	f.store_string(text)
	f.close()


func _reload() -> void:
	Save.data = Save.defaults()
	Save.load_save()


func _run() -> void:
	var path: String = Save.PATH
	_check("fichier de test séparé", path != Save.PLAYER_PATH and path != Save.TEST_PATH, path)
	var base := path.get_basename()
	for p in [path, path + ".bak", path + ".tmp", base + ".v1.json", base + ".illisible.json", base + ".v99.json"]:
		if FileAccess.file_exists(p):
			DirAccess.remove_absolute(ProjectSettings.globalize_path(p))
	# 1. a version 1 file is migrated, its team is read back, the old file is kept aside
	_write_raw(path, JSON.stringify({"version": 1, "maps": {"astrub_fields": {"stars": 3, "best_lives": 20, "wins": 2, "losses": 0, "challenges": {}}},
		"upgrades": {}, "seen_monsters": ["tofu"], "seen_classes": [], "heroes": {}, "last_hero": "", "last_team": ["iop", "cra", "feca", "sram"], "achievements": ["premiere_victoire"]}))
	_reload()
	_check("migration v1 : étoiles conservées", int(Save.map_record("astrub_fields")["stars"]) == 3)
	_check("migration v1 : dernière équipe relue", Save.data["last_team"] == ["iop", "cra", "feca", "sram"], str(Save.data["last_team"]))
	_check("migration v1 : bloc Mode Ultime créé", Save.data["ultimate"] is Dictionary)
	_check("migration v1 : ancien fichier mis de côté", FileAccess.file_exists(base + ".v1.json"))
	# 2. several changes in one frame make one write
	var before := FileAccess.get_modified_time(path)
	Save.record_result("tainela", true, 18, 2)
	Save.unlock_achievement("sans_fuite")
	Save.add_hero_xp("x", 10)
	_check("écritures regroupées : rien d'écrit pendant l'image", FileAccess.get_file_as_string(path).find("tainela") < 0 and FileAccess.get_modified_time(path) == before)
	await get_tree().process_frame
	await get_tree().process_frame
	var text := FileAccess.get_file_as_string(path)
	_check("écritures regroupées : tout est écrit à l'image suivante", text.find("tainela") >= 0 and text.find("sans_fuite") >= 0)
	_check("version écrite = %d" % Save.VERSION, int(JSON.parse_string(text)["version"]) == Save.VERSION)
	_check("copie de secours présente", FileAccess.file_exists(path + ".bak"))
	# 3. the Ultimate run and records survive a reload
	Ultimate.start_run("SAVETEST", ["horde"])
	Ultimate.stats()["best_stage"] = 7
	Save.write()
	Save.flush()
	_reload()
	var st := Ultimate.stats()
	_check("Mode Ultime : course relue", String(st["run"].get("seed", "")) == "SAVETEST" and st["run"].get("pacts", []) == ["horde"], str(st["run"]))
	_check("Mode Ultime : record relu", int(st["best_stage"]) == 7)
	# 3b. the mode opens when the campaign's last playable map is won, stays open, and gives the campaign no star
	Save.data = Save.defaults()
	var gate: String = Ultimate.gate_map()
	_check("Mode Ultime : verrouillé sur une sauvegarde neuve", not Ultimate.unlocked() and not Ultimate.check_unlock())
	Save.record_result(gate, true, 12, 2)
	_check("Mode Ultime : ouvert par la victoire sur %s" % gate, Ultimate.check_unlock() and Ultimate.unlocked())
	var stars := Save.total_stars()
	Ultimate.stats()["best_stage"] = 30
	Ultimate.stats()["stages_cleared"] = 200
	Save.write()
	Save.flush()
	_reload()
	_check("Mode Ultime : déblocage conservé après relecture", Ultimate.unlocked())
	_check("Mode Ultime : aucune étoile de campagne gagnée", Save.total_stars() == stars and Save.available_stars() == stars, "%d ★" % Save.total_stars())
	Save.record_result("tainela", true, 18, 2)
	Save.flush()
	Save.unlock_achievement("sans_fuite")
	Save.flush()  # a second write: the backup now holds the state with Tainéla won
	# 4. an unreadable main file: set aside, the backup takes over (the state of the write before)
	_write_raw(path, "{ ceci n'est pas du JSON")
	_reload()
	_check("fichier illisible : copie de secours chargée", Save.load_note == "backup" and int(Save.map_record("tainela")["stars"]) == 2, Save.load_note)
	_check("fichier illisible : mis de côté", FileAccess.file_exists(base + ".illisible.json"))
	# 5. nothing readable: defaults, and the game can still save
	_write_raw(path, "\u0000\u0001")
	_write_raw(path + ".bak", "[1, 2, 3]")
	_reload()
	_check("rien de lisible : valeurs par défaut", Save.load_note == "reset" and Save.total_stars() == 0, Save.load_note)
	Save.record_result("astrub_fields", true, 20, 3)
	Save.flush()
	_reload()
	_check("rien de lisible : la sauvegarde repart", int(Save.map_record("astrub_fields")["stars"]) == 3)
	# 6. a key of the wrong type keeps its default instead of breaking the game
	_write_raw(path, JSON.stringify({"version": Save.VERSION, "maps": {}, "achievements": {"oups": true}, "upgrades": [], "last_team": "iop"}))
	_reload()
	_check("clé du mauvais type : valeur par défaut gardée", Save.data["achievements"] is Array and Save.data["upgrades"] is Dictionary and Save.data["last_team"] is Array)
	# 6b. achievements the save already earned are caught up when it is read (EX-424); in-battle feats are not
	var six := {}
	for m in ["astrub_fields", "tainela", "calanques_astrub", "foret_amakna", "scarafeuilles", "craqueleurs"]:
		six[m] = {"stars": 3, "best_lives": 20, "wins": 1, "losses": 0, "challenges": {"heroique": m == "tainela"}}
	_write_raw(path, JSON.stringify({"version": Save.VERSION, "maps": six, "boss_kills": 11, "achievements": ["combo_10"],
		"heroes": {"iop_hero": {"xp": 999999, "ranks": {}}}, "ultimate": {"best_stage": 12}}))
	_reload()
	var caught: Array = Save.data["achievements"]
	_check("succès rattrapés au chargement", ["premiere_victoire", "etoiles_15", "boss_1", "boss_10", "heroique_1", "heros_10", "ultime_10"].all(func(a): return caught.has(a)), str(caught))
	_check("succès rattrapés : rien de trop", not caught.has("etoiles_30") and not caught.has("campagne_finie") and not caught.has("toutes_classes") and not caught.has("fer_1") and caught.front() == "combo_10", str(caught))
	# 7. a file written by a newer game is kept intact beside ours
	_write_raw(path, JSON.stringify({"version": 99, "maps": {"astrub_fields": {"stars": 1, "best_lives": 5, "wins": 1, "losses": 0, "challenges": {}}}}))
	_reload()
	_check("version plus récente : fichier conservé à part", FileAccess.file_exists(base + ".v99.json"))
	# 8. GODMODE (EX-262): a wrong code does nothing, the right one unlocks everything, and it can be turned off
	_reload()
	Save.data = Save.defaults()
	var last_map: String = DB.campaign["maps"].back()["id"]
	_check("GODMODE : code faux refusé", not Save.try_code("GODMOD") and not Save.godmode() and not Save.is_unlocked(last_map))
	_check("GODMODE : code accepté (casse, espaces)", Save.try_code("  god mode ") and Save.godmode())
	var heroes_ok := true
	for h in DB.heroes:
		heroes_ok = heroes_ok and Save.hero_unlocked(h) and Save.hero_level(h) == Save.HERO_MAX_LEVEL
	_check("GODMODE : cartes, héros niveau max, Mode Ultime", Save.is_unlocked(last_map) and heroes_ok and Ultimate.unlocked())
	_check("GODMODE : toutes les classes, tout l'arbre, tout le bestiaire", Save.allowed_classes({"classes": ["iop"]}).size() == DB.class_order.size()
		and Save.available_stars() >= Save._tree_cost() and Save.seen_monsters().size() == DB.monsters.size(), "%d ★" % Save.available_stars())
	_check("GODMODE : rien de gagné pour de faux", Save.total_stars() == 0 and (Save.data["achievements"] as Array).is_empty())
	Save.buy_upgrade(DB.progression["upgrades"][0]["id"])
	Save.set_godmode(false)
	_check("GODMODE : désactivé, progression normale (étoiles prêtées rendues)", not Save.godmode() and not Save.is_unlocked(last_map)
		and not Ultimate.unlocked() and Save.spent_stars() == 0)
	# 9. campaign codes (EX-275): one per map, all different, the same for everyone; a code gives back that level
	Save.data = Save.defaults()
	var maps: Array = DB.campaign["maps"]
	var codes := {}
	for m in maps:
		codes[Save._norm_code(Save.campaign_code(String(m["id"])))] = true
	_check("codes : un par carte, tous différents, courts", codes.size() == maps.size() and not codes.has("")
		and codes.keys().all(func(c): return String(c).length() <= 14), str(codes.keys()))
	_check("codes : code inconnu refusé", Save.apply_campaign_code("TOFU-PAS-TOUFFU") == "" and Save.total_stars() == 0)
	var mid_i := 7
	var mid_map := String(maps[mid_i]["id"])
	var got := Save.apply_campaign_code("  " + Save.campaign_code(mid_map).to_lower().replace("-", " ") + " ")
	_check("codes : code saisi (casse, espaces, tirets libres)", got == mid_map, got)
	_check("codes : campagne rétablie jusqu'à cette carte, la suivante ouverte", Save.is_unlocked(String(maps[mid_i + 1]["id"]))
		and not Save.is_unlocked(String(maps[mid_i + 2]["id"])) and Save.total_stars() == (mid_i + 1) * Save.CODE_STARS, "%d ★" % Save.total_stars())
	Save.record_result(String(maps[0]["id"]), true, 20, 3)
	Save.apply_campaign_code(Save.campaign_code(mid_map))
	_check("codes : un meilleur résultat n'est jamais abaissé", int(Save.map_record(String(maps[0]["id"]))["stars"]) == 3)
	# 10. export / import (EX-274): the text goes back to the same progress; a wrong text changes nothing
	Save.data["last_hero"] = "bouftou"
	Save.data["heroes"] = {"bouftou": {"xp": 777, "ranks": {}}}
	var exported := Save.export_text()
	var before_import: Dictionary = Save.data.duplicate(true)
	_check("export : texte d'une ligne avec en-tête", exported.begins_with(Save.EXPORT_TAG) and exported.find("\n") < 0, "%d car." % exported.length())
	Save.data = Save.defaults()
	_check("import : texte quelconque refusé", Save.import_text("bonjour") != "" and Save.total_stars() == 0)
	_check("import : texte abîmé refusé", Save.import_text(exported.substr(0, exported.length() / 2)) != "" and Save.total_stars() == 0)
	var why := Save.import_text(exported)
	_check("import : progression retrouvée", why == "" and Save.total_stars() == (mid_i + 1) * Save.CODE_STARS + 1
		and int(Save.hero_record("bouftou")["xp"]) == 777 and String(Save.data["last_hero"]) == "bouftou", why)
	_check("import : progression d'avant gardée à part", FileAccess.file_exists(base + ".avant_import.json"))
	_check("import : save.json brut accepté", Save.import_text(JSON.stringify(before_import)) == "" and int(Save.hero_record("bouftou")["xp"]) == 777)
	_check("import : version plus récente refusée", Save.import_text(JSON.stringify({"version": 99, "maps": {}})) != "")
	# 8. profiles (EX-337): each one its own file, switching reads it, reset and delete keep a copy aside
	Save.flush()
	var p1_stars := Save.total_stars()
	Save.data["ultimate"]["run"] = {"seed": "P1RUN", "stage": 3, "pacts": [], "lives": 9, "max_lives": 20, "score": 0, "kills": 0, "stages": 2}
	Save.write()
	Save.flush()
	Ultimate.reload_from_save()
	var p2 := Save.create_profile("  Second joueur  ")
	_check("profils : nouveau profil créé et choisi", p2 == 2 and Save.current_profile() == 2 and Save.PATH == base + "_2.json")
	_check("profils : nouveau profil vierge (étoiles, Mode Ultime)", Save.total_stars() == 0 and Ultimate.run.is_empty() and Game.team.is_empty(), "%d ★" % Save.total_stars())
	_check("profils : nom nettoyé", Save.profile_name(2) == "Second joueur" and Save.profile_name(1) == I18n.t("Profil %d") % 1, Save.profile_name(2))
	Save.data["maps"]["astrub_fields"] = {"stars": 2, "best_lives": 5}
	Save.write()
	Save.switch_profile(1)
	_check("profils : retour au premier, sa progression et sa course relues", Save.total_stars() == p1_stars and String(Ultimate.run.get("seed", "")) == "P1RUN")
	_check("profils : le second a gardé la sienne", int(Save.profile_summary(2)["stars"]) == 2 and int(Save.profile_summary(2)["maps"]) == 1)
	var idx: Variant = JSON.parse_string(FileAccess.get_file_as_string(base + "_profiles.json"))
	_check("profils : liste écrite à part, profil courant retenu", idx is Dictionary and int(idx["current"]) == 1 and (idx["list"] as Array).size() == 2)
	Save.rename_profile(2, "Lou")
	Save._load_profiles()
	_check("profils : renommage relu", Save.profile_name(2) == "Lou")
	Save.reset_profile(2)
	_check("profils : réinitialiser un autre profil (copie gardée)", int(Save.profile_summary(2)["stars"]) == 0 and FileAccess.file_exists(base + "_2.avant_reinit.json"))
	Save.switch_profile(2)
	Save.data["maps"]["astrub_fields"] = {"stars": 3, "best_lives": 5}
	Save.write()
	Save.reset_profile(2)
	_reload()
	_check("profils : réinitialiser le profil courant", Save.total_stars() == 0 and Save.current_profile() == 2)
	for i in 4:
		Save.create_profile("")
	_check("profils : %d au plus" % Save.MAX_PROFILES, Save.profile_ids().size() == Save.MAX_PROFILES and Save.create_profile("trop") == 0)
	for id in [5, 4, 3]:
		Save.delete_profile(id)
	Save.switch_profile(2)
	Save.delete_profile(2)
	_check("profils : supprimer le courant revient au premier (copie gardée)", Save.current_profile() == 1 and Save.profile_ids() == [1]
		and FileAccess.file_exists(base + "_2.supprime.json") and not FileAccess.file_exists(base + "_2.json") and Save.total_stars() == p1_stars)
	Save.delete_profile(1)
	_check("profils : le dernier ne se supprime pas", Save.profile_ids() == [1])
	for id in range(2, Save.MAX_PROFILES + 1):
		for suffix in [".json", ".json.bak", ".avant_reinit.json", ".supprime.json", ".json.tmp"]:
			if FileAccess.file_exists(base + "_%d%s" % [id, suffix]):
				DirAccess.remove_absolute(ProjectSettings.globalize_path(base + "_%d%s" % [id, suffix]))
	DirAccess.remove_absolute(ProjectSettings.globalize_path(base + "_profiles.json"))
	for p in [path, path + ".bak", path + ".tmp", base + ".v1.json", base + ".illisible.json", base + ".v99.json", base + ".avant_import.json"]:
		if FileAccess.file_exists(p):
			DirAccess.remove_absolute(ProjectSettings.globalize_path(p))
	Save._dirty = false
	print("[savetest] RESULT %s (%d échec(s))" % ["PASS" if _fails == 0 else "FAIL", _fails])
	get_tree().quit(0 if _fails == 0 else 1)
