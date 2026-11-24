extends Node
## Ultimate mode (EX-231..239, D80): the endless mode unlocked by finishing the campaign.
## A run is a seed, a list of optional pacts and a stage counter; each stage is a battle on a generated map
## (UltimateGen) that the usual Level plays. Lives carry over from stage to stage; the run ends with the
## first defeat. Records and statistics live in their own block of the save (Save.data["ultimate"]), apart
## from the campaign's: nothing earned here makes the towers stronger.

const MAP_ID := "ultimate"
const HISTORY_MAX := 12

var data: Dictionary = {}        ## data/ultimate.json
var run: Dictionary = {}         ## the run in progress: seed, stage, pacts, lives, score, kills, stages
var _stage_map: Dictionary = {}  ## the generated map of run.stage (kept so that a restart replays the same one)
var _stage_started_ms := 0

var dev_chain := 0               ## development: stages left to chain in an automatic run (--chain=N)

signal milestone_unlocked(id: String)

## The Dofus of the Ultimate mode (EX-319, D117): every boss drops one not yet owned, kept to the end of the
## run, a passive for every character. "orig" is the effect in Dofus Retro, rolled in its own range when it
## drops; "fx" turns it into the game's stats ("r0", "r1": the rolls, a number: a set value).
const DOFUS := {
	"emeraude": {"name": "Dofus Émeraude", "orig": "+%d en Vitalité", "rolls": [[51, 100]], "fx": {"hp_flat": "r0"},
		"here": "+%d PV au héros et aux invocations"},
	"pourpre": {"name": "Dofus Pourpre", "orig": "+%d %% aux Dommages", "rolls": [[26, 50]], "fx": {"dmg_pct": "r0"},
		"here": "+%d %% de dégâts pour tous"},
	"turquoise": {"name": "Dofus Turquoise", "orig": "+%d aux Coups Critiques", "rolls": [[11, 20]], "fx": {"crit": "r0"},
		"here": "+%d %% de chances de coup critique pour les tours"},
	"ocre": {"name": "Dofus Ocre", "orig": "+1 PA", "rolls": [], "fx": {"rate_pct": 17},
		"here": "+17 %% de vitesse d'attaque pour tous (une action de plus sur six)"},
	"ivoire": {"name": "Dofus Ivoire", "orig": "+2 à la Portée", "rolls": [], "fx": {"range": 60},
		"here": "+60 de portée pour les tours"},
	"ebene": {"name": "Dofus Ébène", "orig": "+%d aux Dommages", "rolls": [[11, 20]], "fx": {"dmg_flat": "r0"},
		"here": "+%d dégâts par coup des tours"},
	"vulbis": {"name": "Dofus Vulbis", "orig": "+1 PM", "rolls": [], "fx": {"speed_pct": 33},
		"here": "+33 %% de vitesse de déplacement du héros et des invocations"},
	"tachete": {"name": "Dofus Tacheté", "orig": "+%d %% Dommages finaux infligés, +%d %% Dommages finaux reçus", "rolls": [[5, 10], [1, 16]],
		"fx": {"final_pct": "r0", "taken_pct": "r1"}, "here": "+%d %% de dégâts finaux pour tous, +%d %% de dégâts reçus par le héros et les invocations"},
	"kaliptus": {"name": "Dofus Kaliptus", "orig": "+%d en Prospection", "rolls": [[6, 30]], "fx": {"kamas_pct": "r0"},
		"here": "+%d %% de kamas sur les monstres"},
	"cawotte": {"name": "Dofus Cawotte", "orig": "+%d en Sagesse", "rolls": [[6, 50]], "fx": {"xp_pct": "r0"},
		"here": "+%d %% d'expérience pour le héros"},
	"dofawa": {"name": "Dofawa", "orig": "+1 en Vitalité", "rolls": [], "fx": {"hp_flat": 1},
		"here": "+1 PV au héros et aux invocations. Chaque point compte."},
	"jyfus": {"name": "Jyfus", "orig": "Titre « À l'ancienne »", "rolls": [], "fx": {},
		"here": "Titre « À l'ancienne » pour cette course. Et c'est tout : il ne sert à rien."},
}


func _ready() -> void:
	data = DB._json("ultimate.json")
	_anchor_on_campaign()
	var st := stats()
	if st.get("run", {}) is Dictionary and not st["run"].is_empty():
		run = st["run"]
	check_unlock()
	var args := OS.get_cmdline_user_args()
	var seed_arg := ""
	var stage_arg := 1
	var pacts_arg: Array = []
	var direct := false
	for a in args:
		if a == "--ultimate" or a.begins_with("--ultimate="):
			direct = true
			seed_arg = a.trim_prefix("--ultimate").trim_prefix("=")
		if a.begins_with("--stage="):
			stage_arg = maxi(1, int(a.trim_prefix("--stage=")))
		if a.begins_with("--chain="):
			dev_chain = int(a.trim_prefix("--chain="))
		if a.begins_with("--pacts="):
			pacts_arg = Array(a.trim_prefix("--pacts=").split(",", false))
	var test := false
	for a in args:
		test = test or a.begins_with("--ultimatetest")
	if test:
		add_child(load("res://src/dev/ultimate_test.gd").new())
	elif direct:
		# development and automated runs: straight into a stage of a given seed
		start_run(seed_arg, pacts_arg, stage_arg)
		play_stage.call_deferred()


## The mode is set a little above the campaign's last map (EX-242): its reference wave strength, starting
## kamas and income are read from the campaign's difficulty plan (data/difficulty_plan.json, written by
## tools/build/difficulty_plan.py) at the row of the last playable map. They follow by themselves when the
## campaign grows. Without the plan, the values of ultimate.json (set on the Plage de Corail) are kept.
func _anchor_on_campaign() -> void:
	if not FileAccess.file_exists("res://data/difficulty_plan.json"):
		return
	var plan: Dictionary = DB._json("difficulty_plan.json")
	var gate := gate_map()
	for row in plan.get("maps", []):
		if String(row["id"]) == gate and row.has("ultimate"):
			var a: Dictionary = row["ultimate"]
			var st: Dictionary = data["stage"]
			var room := float(st["kamas_max"]) - float(st["start_kamas"])
			st["wave_ref_ehp"] = float(a["wave_ref_ehp"])
			st["start_kamas"] = float(a["start_kamas"])
			st["kamas_max"] = float(a["start_kamas"]) + room
			st["bounty_total"] = float(a["bounty_total"])
			anchor = gate
			_calibrate(gate)
			return


## The plan's proportion is only a first guess (maps differ in shape and bestiary): the reference wave
## strength is then set by measure, so that a stage 1 sends `ultimate_margin` (1.10) times what the last
## campaign map sends at equal wealth. Two passes, a few generated stages each: about a third of a second.
func _calibrate(gate: String) -> void:
	var camp: Dictionary = DB._json("maps/%s.json" % gate)
	if camp.is_empty():
		return
	var st: Dictionary = data["stage"]
	var want := float(st.get("ultimate_margin", 1.10))
	for pass_i in 2:
		var ratio := UltimateGen.stage1_ratio(data, DB.monsters, camp, 8)
		if ratio > 0.01:
			st["wave_ref_ehp"] = float(st["wave_ref_ehp"]) * want / ratio
	print("[ultimate] calé sur %s : vague de référence %.0f, %d kamas, primes %d" % [gate, st["wave_ref_ehp"], st["start_kamas"], st["bounty_total"]])


var anchor := ""  ## campaign map the mode is set on ("" when the plan was not found)


# ------------------------------------------------------------------ save block
## Another profile or a reset (EX-337): the run in progress is the save's.
func reload_from_save() -> void:
	var st := stats()
	run = st["run"] if st.get("run") is Dictionary else {}
	_stage_map = {}
	check_unlock()


func stats() -> Dictionary:
	var st: Dictionary = Save.data["ultimate"]
	var defaults := {"unlocked": false, "best_stage": 0, "best_score": 0, "best_seed": "", "best_stage_pacts3": 0,
		"runs": 0, "stages_cleared": 0, "kills": 0, "elite_kills": 0, "boss_kills": 0, "leaks": 0, "specials": 0,
		"playtime": 0.0, "biomes": [], "milestones": [], "history": [], "run": {}, "daily": {}}
	for k in defaults:
		if not st.has(k) or typeof(st[k]) != typeof(defaults[k]):
			# JSON gives numbers back as floats: counters keep working whichever they are
			if st.has(k) and typeof(defaults[k]) in [TYPE_INT, TYPE_FLOAT] and typeof(st[k]) in [TYPE_INT, TYPE_FLOAT]:
				continue
			st[k] = defaults[k]
	return st


func unlocked() -> bool:
	return bool(stats()["unlocked"]) or Save.godmode()


## The last playable map of the campaign, the one whose victory opens the mode.
func gate_map() -> String:
	var last := ""
	for m in DB.campaign.get("maps", []):
		if m.get("playable", false):
			last = String(m["id"])
	return last


## Unlocks the mode once the campaign's last playable map is won. The flag is stored, so it survives the
## campaign growing later. Returns true when it has just been unlocked.
func check_unlock() -> bool:
	var st := stats()
	if st["unlocked"]:
		return false
	var gate := gate_map()
	if gate == "" or int(Save.map_record(gate)["stars"]) <= 0:
		return false
	st["unlocked"] = true
	Save.write()
	return true


# ------------------------------------------------------------------ runs
func active() -> bool:
	return Game.current_map == MAP_ID and not run.is_empty()


func has_run() -> bool:
	return not run.is_empty()


func start_run(seed_text: String, pacts: Array, stage := 1) -> void:
	var s := UltimateGen.normalize_seed(seed_text)
	if s == "":
		s = UltimateGen.new_seed()
	var lives := int(data["stage"]["lives"]) + int(Save.upgrade_value("lives"))
	var clean: Array = []
	for p in pacts:
		if data["pacts"].has(String(p)) and not clean.has(String(p)):
			clean.append(String(p))
			if data["pacts"][String(p)].has("lives"):
				lives = mini(lives, int(data["pacts"][String(p)]["lives"]))
	clean.sort()
	run = {"seed": s, "stage": stage, "pacts": clean, "lives": lives, "max_lives": lives, "score": 0, "kills": 0, "stages": 0}
	_stage_map = {}
	_store_run()


func _store_run() -> void:
	stats()["run"] = run.duplicate(true)
	Save.write()


## The generated map of the stage being played (built once per stage).
func current_map() -> Dictionary:
	if run.is_empty():
		start_run("", [])
	var stage := int(run["stage"])
	if _stage_map.is_empty() or int(_stage_map.get("ultimate", {}).get("stage", -1)) != stage \
			or String(_stage_map.get("ultimate", {}).get("seed", "")) != String(run["seed"]):
		var t0 := Time.get_ticks_msec()
		_stage_map = UltimateGen.build_stage(data, DB.monsters, String(run["seed"]), stage, run["pacts"])
		var u: Dictionary = _stage_map["ultimate"]
		print("[ultimate] graine %s étape %d : %s, %s%s, %d dalles, %d essai(s)%s, %d ms" % [run["seed"], stage, u["biome"], u["archetype"],
			(" + " + String(u["special"])) if String(u["special"]) != "" else "", _stage_map["slots"].size(), u["tries"],
			" (gabarit de secours)" if u["fallback"] else "", Time.get_ticks_msec() - t0])
		if "--dumpwaves" in OS.get_cmdline_user_args():
			for i in _stage_map["waves"].size():
				var w: Dictionary = _stage_map["waves"][i]
				var parts: Array = []
				for g in w["groups"]:
					var md: Dictionary = g.get("mods", {})
					parts.append("%s×%d/%.1fs@%s%s" % [g["monster"], g["count"], g["interval"], g["path"],
						(" [%s pv×%.2f]" % ["+".join(PackedStringArray(md.get("names", []))), float(md.get("hp", 1.0))]) if not md.is_empty() else ""])
				print("[ultimate] vague %d pv×%.2f %s : %s" % [i + 1, float(w.get("hp_mult", 1.0)), w.get("label", ""), ", ".join(PackedStringArray(parts))])
			print("[ultimate] primes ×%.2f, vitesse ×%.2f, %d kamas" % [_stage_map["bounty_mult"], _stage_map["speed_mult"], _stage_map["start_kamas"]])
	var m := _stage_map.duplicate(true)
	m["lives"] = int(run["lives"])
	return m


func play_stage() -> void:
	Game.challenge = String(run.get("challenge", ""))  # chosen with the team at the first stage (EX-331)
	# the team and the hero of a run are set at its first stage and kept to its end (EX-255)
	if run.get("team") is Array and not (run["team"] as Array).is_empty():
		Game.team = (run["team"] as Array).duplicate()
		Game.hero_id = String(run.get("hero", Game.hero_id))
		Game.locked_team_size = Game.team.size()
	Game.start_map(MAP_ID)


## True once the run has played a stage: its team can no longer change.
func team_locked() -> bool:
	return not run.is_empty() and run.get("team") is Array and not (run["team"] as Array).is_empty()


## Called by the Level when a stage's battle loads (play time is counted from here).
func stage_begun() -> void:
	_stage_started_ms = Time.get_ticks_msec()
	if run.is_empty():
		Game.challenge = ""
	elif not team_locked():
		# Heroic and Demented are open from the start in this mode (EX-331): the challenge picked with the team holds
		# for the whole run; Heroic's single life is the run's
		run["team"] = Game.available_classes(_stage_map)
		run["hero"] = Game.chosen_hero()
		run["challenge"] = Game.challenge
		var ch: Dictionary = DB.progression.get("challenges", {}).get(Game.challenge, {})
		if ch.has("lives"):
			run["lives"] = mini(int(run["lives"]), int(ch["lives"]))
			run["max_lives"] = int(run["lives"])
		_store_run()
	else:
		Game.challenge = String(run.get("challenge", ""))


## Called by the Level when a stage ends. Updates the run, the records and the statistics, and returns what
## the end screen shows: {stage, score_gain, score, lives, lives_back, record, milestones, over}.
func stage_result(level: Level, won: bool) -> Dictionary:
	var st := stats()
	var stage := int(run["stage"])
	var u: Dictionary = level.map.get("ultimate", {})
	st["kills"] = int(st["kills"]) + level.stat_kills
	st["elite_kills"] = int(st["elite_kills"]) + level.stat_elites
	st["boss_kills"] = int(st["boss_kills"]) + level.stat_bosses
	st["leaks"] = int(st["leaks"]) + level.stat_leaks
	st["playtime"] = float(st["playtime"]) + maxf(0.0, float(Time.get_ticks_msec() - _stage_started_ms) / 1000.0)
	run["kills"] = int(run["kills"]) + level.stat_kills
	var out := {"stage": stage, "won": won, "score_gain": 0, "record": false, "lives_back": 0, "milestones": [], "over": not won}
	if won:
		var gain := UltimateGen.stage_score(data, stage, run["pacts"])
		run["score"] = int(run["score"]) + gain
		run["stages"] = int(run["stages"]) + 1
		out["score_gain"] = gain
		st["stages_cleared"] = int(st["stages_cleared"]) + 1
		if String(u.get("special", "")) != "":
			st["specials"] = int(st["specials"]) + 1
		if not st["biomes"].has(String(u.get("biome", ""))):
			st["biomes"].append(String(u.get("biome", "")))
		if stage > int(st["best_stage"]):
			st["best_stage"] = stage
		if stage >= 10:
			Save.unlock_achievement("ultime_10")
			st["best_seed"] = String(run["seed"])
			out["record"] = true
		if run["pacts"].size() >= 3:
			st["best_stage_pacts3"] = maxi(int(st["best_stage_pacts3"]), stage)
		st["best_score"] = maxi(int(st["best_score"]), int(run["score"]))
		_note_daily()
		# lives come back a little between stages (none under the "fragile" pact)
		var back := int(data["stage"]["lives_back_special" if String(u.get("special", "")) != "" else "lives_back"])
		for p in run["pacts"]:
			if data["pacts"][p].get("no_lives_back", false):
				back = 0
		var lives := mini(level.lives + back, int(run["max_lives"]))
		out["lives_back"] = lives - level.lives
		run["lives"] = lives
		run["stage"] = stage + 1
		_stage_map = {}
		_store_run()
	else:
		_end_run()
	out["score"] = int(run.get("score", 0)) if won else int(st["history"][0]["score"]) if not st["history"].is_empty() else 0
	out["lives"] = int(run.get("lives", 0))
	out["milestones"] = _check_milestones()
	Save.write()
	return out


func _end_run() -> void:
	if run.is_empty():
		return
	var st := stats()
	st["runs"] = int(st["runs"]) + 1
	st["best_score"] = maxi(int(st["best_score"]), int(run["score"]))
	_note_daily()
	st["history"].push_front({"seed": String(run["seed"]), "stage": int(run["stage"]), "cleared": int(run["stages"]), "score": int(run["score"]),
		"pacts": run["pacts"].duplicate(), "date": Time.get_date_string_from_system()})
	while st["history"].size() > HISTORY_MAX:
		st["history"].pop_back()
	run = {}
	_stage_map = {}
	st["run"] = {}
	Save.clear_paused("ultimate")
	Save.write()


# ------------------------------------------------------------------ daily challenge (EX-367)
## The day, in universal time: everyone plays the same challenge on the same day, wherever they are.
func daily_date() -> String:
	return Time.get_date_string_from_system(true)


## Today's seed: "JOUR" and the date (JOUR20261116).
func daily_seed() -> String:
	return "JOUR" + daily_date().replace("-", "")


## Today's two pacts, drawn from the date: the same for everyone.
func daily_pacts() -> Array:
	var ids: Array = data["pacts"].keys()
	ids.sort()
	var out: Array = []
	var i := 0
	while out.size() < mini(2, ids.size()):
		var k: String = ids[absi(UltimateGen.seed_value(daily_seed(), 0, "daily%d" % i)) % ids.size()]
		if not out.has(k):
			out.append(k)
		i += 1
	return out


## Today's hero, team (2 to 4 classes) and mode, drawn from the date like the pacts (EX-372): the same for everyone,
## and always Demented.
const DAILY_CHALLENGE := "fer"


func daily_setup() -> Dictionary:
	var seed := daily_seed()
	var heroes: Array = DB.hero_order.filter(func(h): return DB.heroes.has(h))
	var hero: String = heroes[absi(UltimateGen.seed_value(seed, 0, "dailyhero")) % heroes.size()] if not heroes.is_empty() else ""
	var pool: Array = DB.class_order.duplicate()
	var count := mini(2 + absi(UltimateGen.seed_value(seed, 0, "dailycount")) % 3, pool.size())
	var team: Array = []
	var i := 0
	while team.size() < count:
		var k: String = pool[absi(UltimateGen.seed_value(seed, 0, "dailyclass%d" % i)) % pool.size()]
		if not team.has(k):
			team.append(k)
		i += 1
	return {"hero": hero, "team": team, "challenge": DAILY_CHALLENGE}


func start_daily() -> void:
	start_run(daily_seed(), daily_pacts())
	run["daily"] = daily_date()
	# hero, team and Demented are imposed: the run's team is locked from its first stage (EX-372)
	var setup := daily_setup()
	run["hero"] = setup["hero"]
	run["team"] = setup["team"]
	run["challenge"] = setup["challenge"]
	var ch: Dictionary = DB.progression.get("challenges", {}).get(setup["challenge"], {})
	if ch.has("lives"):
		run["lives"] = mini(int(run["lives"]), int(ch["lives"]))
		run["max_lives"] = int(run["lives"])
	_store_run()


func is_daily_run() -> bool:
	return String(run.get("daily", "")) == daily_date()


## Today's best: {date, score, stage}, or empty when today's challenge was not played yet.
func daily_best() -> Dictionary:
	var d: Dictionary = stats()["daily"]
	return d if String(d.get("date", "")) == daily_date() else {}


func _note_daily() -> void:
	if not is_daily_run():
		return
	var best := daily_best()
	if best.is_empty() or int(run["score"]) > int(best.get("score", -1)):
		stats()["daily"] = {"date": daily_date(), "score": int(run["score"]), "stage": int(run["stage"])}


## The player gives the run up from the menu or the pause screen: it is closed and kept in the history.
func abandon_run() -> void:
	_end_run()


func next_stage() -> void:
	if not run.is_empty():
		play_stage()


func milestone_value(m: Dictionary) -> int:
	var st := stats()
	var stat := String(m["stat"])
	if stat == "biomes":
		return (st["biomes"] as Array).size()
	return int(st.get(stat, 0))


func _check_milestones() -> Array:
	var st := stats()
	var fresh: Array = []
	for m in data.get("milestones", []):
		if st["milestones"].has(m["id"]):
			continue
		if milestone_value(m) >= int(m["value"]):
			st["milestones"].append(m["id"])
			fresh.append(m)
			milestone_unlocked.emit(String(m["id"]))
	return fresh


# ------------------------------------------------------------------ Dofus (EX-319)
## Dofus owned by the run in progress: key -> its rolls.
func dofus_owned() -> Dictionary:
	return run.get("dofus", {}) if not run.is_empty() else {}


## A boss of the stage fell: a Dofus not yet owned, its rolls drawn from the run's seed (same seed, same Dofus).
## "" once all twelve are owned.
func drop_dofus() -> String:
	if run.is_empty():
		return ""
	var owned := dofus_owned()
	var left: Array = DOFUS.keys().filter(func(k): return not owned.has(k))
	if left.is_empty():
		return ""
	var rng := RandomNumberGenerator.new()
	rng.seed = hash("%s/dofus/%d/%d" % [run["seed"], int(run["stage"]), owned.size()])
	var key: String = left[rng.randi() % left.size()]
	var rolls: Array = []
	for r in DOFUS[key]["rolls"]:
		rolls.append(rng.randi_range(int(r[0]), int(r[1])))
	owned = owned.duplicate()
	owned[key] = rolls
	run["dofus"] = owned
	_store_run()
	return key


## Sum of one game stat over the Dofus of the run (hp_flat, dmg_pct, crit, rate_pct, range, dmg_flat,
## speed_pct, final_pct, taken_pct, kamas_pct, xp_pct).
func dofus_stat(stat: String) -> float:
	var total := 0.0
	var owned := dofus_owned()
	for k in owned:
		var fx: Dictionary = DOFUS[k]["fx"]
		if fx.has(stat):
			var v: Variant = fx[stat]
			total += float((owned[k] as Array)[int(String(v).trim_prefix("r"))]) if v is String else float(v)
	return total


## The two lines of a Dofus's card: its effect in Dofus Retro, then here (with the run's rolls).
func dofus_lines(key: String, rolls: Array) -> Array:
	var d: Dictionary = DOFUS[key]
	var orig := I18n.t(String(d["orig"]))
	var here := I18n.t(String(d["here"]))
	if rolls.size() == 1:
		orig = orig % rolls[0]
		here = here % rolls[0]
	elif rolls.size() == 2:
		orig = orig % rolls
		here = here % rolls
	else:
		here = here.replace("%%", "%")
	return [orig, here]


## Title of the highest stage milestone reached (shown in the mode's page), "" when none.
func title() -> String:
	var st := stats()
	var best := ""
	for m in data.get("milestones", []):
		if st["milestones"].has(m["id"]) and m.has("title"):
			best = String(m["title"])
	if dofus_owned().has("jyfus"):
		best = I18n.t("À l'ancienne") + ((" · " + best) if best != "" else "")
	return best


func playtime_text() -> String:
	var s := int(float(stats()["playtime"]))
	return I18n.t("%d h %02d min") % [s / 3600, (s % 3600) / 60] if s >= 3600 else I18n.t("%d min") % (s / 60)
