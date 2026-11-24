extends Node
## Automatic check of the Ultimate mode's generator (EX-234, EX-235, EX-238, EX-240).
## Launch: godot --headless --path game -- --ultimatetest[=SEEDS,STAGES]   (defaults: 24 seeds, 40 stages)
## For every seed and stage (plus far stages: 100, 250, 500, 1000, 5000, 100000) it builds the stage and runs
## UltimateGen.validate on it; it also checks that a seed always gives the same stage, that the difficulty
## never decreases and stays finite, and that stage 1 is tougher than the campaign's last map.
## Prints a summary and exits with code 0 when everything passed, 1 otherwise.

const FAR := [100, 250, 500, 1000, 5000, 100000]


func _ready() -> void:
	_run.call_deferred()


func _run() -> void:
	var n_seeds := 24
	var n_stages := 40
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--ultimatetest="):
			var parts := a.trim_prefix("--ultimatetest=").split(",")
			n_seeds = maxi(1, int(parts[0]))
			if parts.size() > 1:
				n_stages = maxi(1, int(parts[1]))
	var data: Dictionary = Ultimate.data
	var fails: Array = []
	var built := 0
	var fallbacks := 0
	var tries_sum := 0
	var tries_max := 0
	var ms_max := 0
	var ms_sum := 0
	var slots_min := 999
	var slots_sum := 0
	var by_arche := {}
	var by_biome := {}
	var by_special := {}
	var by_mod := {}
	var elites := 0
	var t_start := Time.get_ticks_msec()
	var rng := RandomNumberGenerator.new()
	rng.seed = 20261110
	for si in n_seeds:
		var seed_text := ""
		for i in 8:
			seed_text += UltimateGen.ALPHABET[rng.randi() % UltimateGen.ALPHABET.length()]
		var pacts: Array = []
		if si % 4 == 1:
			pacts = ["horde", "celerite"]
		elif si % 4 == 2:
			pacts = data["pacts"].keys()
		var stages: Array = range(1, n_stages + 1)
		if si < 3:
			stages += FAR
		var prev_biome := ""
		for stage in stages:
			var t0 := Time.get_ticks_msec()
			var m := UltimateGen.build_stage(data, DB.monsters, seed_text, stage, pacts)
			var ms := Time.get_ticks_msec() - t0
			ms_max = maxi(ms_max, ms)
			ms_sum += ms
			built += 1
			var u: Dictionary = m["ultimate"]
			for p in UltimateGen.validate(m, DB.monsters, data):
				fails.append("graine %s étape %d (%s, %s) : %s" % [seed_text, stage, u["biome"], u["archetype"], p])
			if stage <= n_stages and String(u["biome"]) == prev_biome:
				fails.append("graine %s étape %d : même biome deux fois de suite (%s)" % [seed_text, stage, prev_biome])
			prev_biome = String(u["biome"]) if stage <= n_stages else ""
			fallbacks += 1 if u["fallback"] else 0
			tries_sum += int(u["tries"])
			tries_max = maxi(tries_max, int(u["tries"]))
			slots_min = mini(slots_min, m["slots"].size())
			slots_sum += m["slots"].size()
			by_arche[u["archetype"]] = int(by_arche.get(u["archetype"], 0)) + 1
			by_biome[u["biome"]] = int(by_biome.get(u["biome"], 0)) + 1
			if String(u["special"]) != "":
				by_special[u["special"]] = int(by_special.get(u["special"], 0)) + 1
			for w in m["waves"]:
				if w.has("label") and not w.get("boss", false):
					by_mod[w["label"]] = int(by_mod.get(w["label"], 0)) + 1
				for g in w["groups"]:
					if g.get("mods", {}).get("elite", false):
						elites += int(g["count"])
			# the same seed and stage must give the same stage, to the last number
			if stage in [1, 7, n_stages] or stage in FAR:
				var again := UltimateGen.build_stage(data, DB.monsters, seed_text, stage, pacts)
				if JSON.stringify(again) != JSON.stringify(m):
					fails.append("graine %s étape %d : génération non reproductible" % [seed_text, stage])
	# how often one draw of each archetype is accepted (the generator draws again until one is)
	var acc := {}
	var arng := RandomNumberGenerator.new()
	arng.seed = 7
	for kind in data["archetypes"]:
		var ok := 0
		for i in 300:
			var size: Array = data["field_sizes"][i % data["field_sizes"].size()]
			if not UltimateGen._layout(arng, String(kind), float(size[0]), float(size[1])).is_empty():
				ok += 1
		acc[kind] = "%d %%" % int(round(ok / 3.0))
		if ok == 0:
			fails.append("tracé %s : aucun tirage accepté sur 300" % kind)
	print("[ultimatetest] tirages acceptés par tracé : %s" % JSON.stringify(acc))
	# a different seed must give a different run
	var a1 := UltimateGen.build_stage(data, DB.monsters, "AAAAAAAA", 1, [])
	var a2 := UltimateGen.build_stage(data, DB.monsters, "AAAAAAAB", 1, [])
	if JSON.stringify(a1["paths"]) == JSON.stringify(a2["paths"]) and JSON.stringify(a1["waves"]) == JSON.stringify(a2["waves"]):
		fails.append("deux graines voisines donnent la même étape")
	# every fallback template is itself a valid layout, at every field size
	for size in data["field_sizes"]:
		for kind in ["serpent", "fourche"]:
			for p in UltimateGen.path_problems(UltimateGen._template(kind, float(size[0]), float(size[1])), float(size[0]), float(size[1])):
				fails.append("gabarit %s %d : %s" % [kind, size[0], p])
	# scaling: never easier, always finite, each axis within its bounds
	var prev := {}
	for stage in range(1, 2001):
		var d := UltimateGen.difficulty(data, stage, [])
		for k in ["total", "count", "speed", "kamas", "bounty"]:
			if not is_finite(float(d[k])) or float(d[k]) <= 0.0:
				fails.append("difficulté étape %d : %s = %s" % [stage, k, d[k]])
			if not prev.is_empty() and float(d[k]) < float(prev[k]) - 0.0001:
				fails.append("difficulté étape %d : %s diminue" % [stage, k])
		for k in ["gap", "interval"]:
			if not prev.is_empty() and float(d[k]) > float(prev[k]) + 0.0001:
				fails.append("difficulté étape %d : %s augmente" % [stage, k])
		prev = d
	for stage in [1000000, 9223372036854775807]:
		var d := UltimateGen.difficulty(data, stage, data["pacts"].keys())
		if not is_finite(float(d["total"])) or float(d["total"]) > float(data["stage"]["hp_mult_max"]) * 1.001:
			fails.append("difficulté non bornée à l'étape %d" % stage)
	# stage 1 against the campaign's last map (EX-232). A stage packs the rise of a whole map into ten waves and
	# pays accordingly, so totals do not compare; what does is the strength of a wave against what the player
	# could afford when it comes: at equal wealth (starting kamas + bounties earned so far), stage 1 sends more.
	var gate := DB._json("maps/%s.json" % Ultimate.gate_map()) as Dictionary
	var camp := UltimateGen.wealth_curve(gate, DB.monsters)
	var ratio_sum := 0.0
	var ratio_n := 0
	var first_sum := 0.0
	var last_sum := 0.0
	for i in 16:
		var cur := UltimateGen.wealth_curve(UltimateGen.build_stage(data, DB.monsters, "REF%05d" % i, 1, []), DB.monsters)
		for pt in cur:
			ratio_sum += float(pt[1]) / UltimateGen.at_wealth(camp, float(pt[0]))
			ratio_n += 1
		first_sum += float(cur[0][1]) / 16.0
		last_sum += float(cur.back()[1]) / 16.0
	var ratio := ratio_sum / maxf(ratio_n, 1.0)
	if ratio < 1.05 or ratio > 1.15:
		fails.append("à richesse égale, l'étape 1 devrait être un peu au-dessus de %s (×%.2f, attendu entre 1,05 et 1,15)" % [Ultimate.gate_map(), ratio])
	if Ultimate.anchor != Ultimate.gate_map():
		fails.append("le Mode Ultime n'est pas calé sur la dernière carte de la campagne (plan de difficulté absent ?)")
	if first_sum <= float(camp[0][1]):
		fails.append("la première vague de l'étape 1 est plus faible que celle de %s" % Ultimate.gate_map())
	print("[ultimatetest] %d étapes générées (%d graines × %d étapes + lointaines) en %.1f s" % [built, n_seeds, n_stages, (Time.get_ticks_msec() - t_start) / 1000.0])
	print("[ultimatetest] génération : %.0f ms en moyenne, %d ms au pire ; %.1f essais en moyenne, %d au pire ; %d gabarit(s) de secours" % [
		float(ms_sum) / maxf(built, 1), ms_max, float(tries_sum) / maxf(built, 1), tries_max, fallbacks])
	print("[ultimatetest] dalles : %d au minimum, %.1f en moyenne ; %d élites au total" % [slots_min, float(slots_sum) / maxf(built, 1), elites])
	print("[ultimatetest] tracés : %s" % JSON.stringify(by_arche))
	print("[ultimatetest] biomes : %s" % JSON.stringify(by_biome))
	print("[ultimatetest] défis : %s" % JSON.stringify(by_special))
	print("[ultimatetest] modificateurs de vague : %s" % JSON.stringify(by_mod))
	print("[ultimatetest] étape 1 contre %s : à richesse égale, vagues ×%.2f ; première vague %.0f contre %.0f, dernière %.0f contre %.0f" % [
		Ultimate.gate_map(), ratio, first_sum, camp[0][1], last_sum, camp.back()[1]])
	for stage in [1, 5, 10, 20, 50, 100, 500, 1000]:
		var d := UltimateGen.difficulty(data, stage, [])
		print("[ultimatetest] étape %4d : robustesse ×%.1f, nombre ×%.2f, vitesse ×%.2f, pause %.1f s, cadence ×%.2f, %d kamas" % [stage, d["total"], d["count"], d["speed"], d["gap"], d["interval"], d["kamas"]])
	_check_dofus(fails)
	_check_challenges(fails)
	_check_daily(fails)
	for f in fails.slice(0, 40):
		print("[ultimatetest] FAIL " + f)
	print("[ultimatetest] %s (%d problème(s))" % ["PASS" if fails.is_empty() else "FAIL", fails.size()])
	get_tree().quit(0 if fails.is_empty() else 1)


## The Dofus of a run (EX-319): twelve different ones then none, rolls inside the original ranges, the same
## seed gives the same Dofus, the stats add up, and every card reads without a leftover marker.
func _check_dofus(fails: Array) -> void:
	var keep: Dictionary = Ultimate.run.duplicate(true)
	var seqs: Array = []
	for attempt in 2:
		Ultimate.start_run("DOFUSTST", [])
		var got: Array = []
		for i in Ultimate.DOFUS.size() + 1:
			Ultimate.run["stage"] = i + 1
			got.append(Ultimate.drop_dofus())
		seqs.append(got)
		if got.back() != "":
			fails.append("Dofus : un treizième Dofus tombe alors que les douze sont obtenus")
		var keys: Array = got.slice(0, Ultimate.DOFUS.size())
		for k in Ultimate.DOFUS:
			if keys.count(k) != 1:
				fails.append("Dofus : %s obtenu %d fois sur une course" % [k, keys.count(k)])
		var owned := Ultimate.dofus_owned()
		var want := {}
		for k in owned:
			var d: Dictionary = Ultimate.DOFUS[k]
			for ri in d["rolls"].size():
				var v := int(owned[k][ri])
				if v < int(d["rolls"][ri][0]) or v > int(d["rolls"][ri][1]):
					fails.append("Dofus : jet de %s hors de sa fourchette (%d)" % [k, v])
			for stat in d["fx"]:
				var fx: Variant = d["fx"][stat]
				want[stat] = float(want.get(stat, 0.0)) + (float(owned[k][int(String(fx).trim_prefix("r"))]) if fx is String else float(fx))
			for line in Ultimate.dofus_lines(k, owned[k]):
				if "%" in String(line).replace(" %", "").replace("%%", "") or "%d" in String(line) or "%%" in String(line):
					fails.append("Dofus : texte mal formé pour %s : %s" % [k, line])
		for stat in want:
			if absf(Ultimate.dofus_stat(stat) - float(want[stat])) > 0.01:
				fails.append("Dofus : total faux pour %s" % stat)
		if not Ultimate.title().begins_with(I18n.t("À l'ancienne")):
			fails.append("Dofus : le Jyfus ne donne pas le titre « À l'ancienne »")
	if seqs[0] != seqs[1]:
		fails.append("Dofus : la même graine ne donne pas les mêmes Dofus")
	print("[ultimatetest] Dofus d'une course : %s" % ", ".join(seqs[0].slice(0, 12)))
	Ultimate.run = keep


## Heroic and Demented in the Ultimate mode (EX-331): open from the start, chosen with the team, held by the run.
func _check_challenges(fails: Array) -> void:
	var keep: Dictionary = Ultimate.run.duplicate(true)
	Ultimate.start_run("CHALLTST", [])
	Ultimate.current_map()
	Game.challenge = "heroique"
	Ultimate.stage_begun()
	if String(Ultimate.run.get("challenge", "")) != "heroique":
		fails.append("Ultime : le défi Héroïque choisi n'est pas retenu par la course")
	if int(Ultimate.run.get("lives", 0)) != 1:
		fails.append("Ultime : Héroïque ne donne pas une seule vie à la course (%d)" % int(Ultimate.run.get("lives", 0)))
	Game.challenge = ""
	Ultimate.stage_begun()  # a later stage: the team is locked, the challenge comes back from the run
	if Game.challenge != "heroique":
		fails.append("Ultime : le défi est perdu à l'étape suivante")
	print("[ultimatetest] défi d'une course : %s, %d vie(s)" % [Game.challenge, int(Ultimate.run.get("lives", 0))])
	Ultimate.run = keep
	Game.challenge = ""


## The daily challenge (EX-367, EX-372): its hero, its team of 2 to 4 classes and Demented are imposed and held.
func _check_daily(fails: Array) -> void:
	var keep: Dictionary = Ultimate.run.duplicate(true)
	var setup := Ultimate.daily_setup()
	if setup != Ultimate.daily_setup():
		fails.append("défi du jour : le tirage du héros et de l'équipe n'est pas reproductible")
	Ultimate.start_daily()
	var team: Array = Ultimate.run.get("team", [])
	if team.size() < 2 or team.size() > 4:
		fails.append("défi du jour : équipe de %d classes (attendu 2 à 4)" % team.size())
	if String(Ultimate.run.get("challenge", "")) != "fer" or not Ultimate.team_locked() or not DB.heroes.has(String(Ultimate.run.get("hero", ""))):
		fails.append("défi du jour : héros, équipe ou mode Dément non imposés (%s)" % JSON.stringify(Ultimate.run))
	Game.team = team.duplicate()
	Game.challenge = "fer"
	Game.locked_team_size = team.size()
	if Game.available_classes(Ultimate.current_map()) != team:
		fails.append("défi du jour : l'équipe en combat n'est pas l'équipe imposée (%s / %s)" % [Game.available_classes(Ultimate.current_map()), team])
	Game.challenge = ""
	Ultimate.stage_begun()
	if Game.challenge != "fer":
		fails.append("défi du jour : le mode Dément est perdu au combat")
	print("[ultimatetest] défi du jour : %s, héros %s, équipe %s" % [Ultimate.run["challenge"], Ultimate.run["hero"], ", ".join(PackedStringArray(team))])
	Game.locked_team_size = 0
	Game.challenge = ""
	Ultimate.run = keep
