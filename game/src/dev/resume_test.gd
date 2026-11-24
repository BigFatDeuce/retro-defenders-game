extends Node
## Development check of the pause-and-resume flow (EX-255, EX-254, EX-256):
##   godot --path game --headless -- --resumetest --speed=10
## The bot plays a few waves with a team that summons (Sram, Osamodas), the battle is left through its
## checkpoint, the preparation screen must come back locked on that team, the resumed battle must hold the same
## towers, kamas, lives and wave, and giving it up must free the choice again. The hero's special spell and the
## Sram's dressed Double are checked on the way. Works on the test save, never on the player's.

const MAP := "astrub_fields"
const TEAM := ["sram", "osamodas", "cra", "feca"]

var _results: Array = []


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_run.call_deferred()


func _check(name: String, ok: bool, detail := "") -> void:
	_results.append(ok)
	print("[resumetest] %s %s %s" % ["PASS" if ok else "FAIL", name, detail])


func _level() -> Level:
	for i in 600:
		await get_tree().process_frame
		var sc := Game.scene()
		if sc is Level and (sc as Level).world != null:
			return sc
	return null


func _towers_key(list: Array) -> Array:
	var out: Array = []
	for d in list:
		out.append("%d:%s:%d%s:%s" % [int(d["slot"]), d["class"], int(d["lvl"]), d["branch"], d["item"]])
	out.sort()
	return out


func _run() -> void:
	Save.clear_paused("campaign")
	Game.team = TEAM.duplicate()
	Game.challenge = ""
	Game.start_map(MAP)
	var level := await _level()
	_check("battle loads", level != null)
	if level == null:
		return _finish()
	var bot := AutoPlayer.new()
	bot.level = level
	bot.classes = TEAM.duplicate()
	level.add_child(bot)
	_check("nothing to resume before the first wave", not level.can_resume_later())
	var guard := 0
	while level.wave_index < 4 and not level.finished and guard < 200000:
		guard += 1
		await get_tree().physics_frame
		# the bot's Sram reaches its Double: checked as soon as one stands on the field
		if not _results_has_double:
			for s in level.summons:
				if is_instance_valid(s) and s.id == "double" and s.owner_tower is Tower:
					_results_has_double = true
					_check("the Sram's Double wears its tower's outfit", s.sprite.atlas != null and s.sprite.atlas.name.begins_with("double_"),
						s.sprite.atlas.name if s.sprite.atlas else "aucun atlas")
	_check("the bot reached wave 5", level.wave_index >= 4 and not level.finished, "vague %d" % (level.wave_index + 1))
	# hero's special spell (EX-254): ready, cast, on cooldown
	if level.hero:
		level.hero.special_cd = 0.0
		var had := not level.hero.special().is_empty()
		var cast := level.hero.cast_special()
		_check("hero special spell casts and goes on cooldown", had and cast and level.hero.special_cd > 1.0 and not level.hero.special_ready(),
			"%s, recharge %.1f s" % [level.hero.special().get("name", "?"), level.hero.special_cd])
	var cp: Dictionary = level._checkpoint.duplicate(true)
	_check("checkpoint taken at the wave's start", int(cp.get("wave", -1)) == level.wave_index and not (cp.get("towers", []) as Array).is_empty(),
		"vague %d, %d tours" % [int(cp.get("wave", -1)) + 1, (cp.get("towers", []) as Array).size()])
	level.save_checkpoint()
	Save.flush()
	bot.queue_free()
	var stored := Save.paused_battle("campaign")
	_check("leaving stores the battle", String(stored.get("map", "")) == MAP)
	# what is written is what comes back: through JSON, like a game closed and opened again
	var round_trip: Variant = JSON.parse_string(JSON.stringify(stored))
	Save.data["paused"]["campaign"] = round_trip
	Game.to_menu()
	await get_tree().process_frame
	await get_tree().process_frame
	# the preparation screen comes back locked on the battle's team
	Game.team = ["iop", "xelor", "ecaflip", "pandawa"]  # whatever the player touched in between
	var ts := TeamSelect.new(MAP)
	get_tree().root.add_child(ts)
	await get_tree().process_frame
	_check("preparation screen is locked on the battle's team", ts._locked and ts._team == TEAM and ts._launch.text.begins_with("Reprendre"),
		"%s / %s" % [ts._team, ts._launch.text])
	ts._toggle("iop")
	_check("a locked team cannot be changed", ts._team == TEAM)
	ts._start()
	ts.queue_free()
	var level2 := await _level()
	_check("resumed battle loads", level2 != null and level2 != level)
	if level2 == null:
		return _finish()
	await get_tree().process_frame
	var now: Array = []
	for t in level2.towers:
		now.append({"slot": t.slot.index, "class": t.class_key, "lvl": t.lvl, "branch": t.branch, "item": t.item})
	_check("same towers (slot, class, level, path, item)", _towers_key(now) == _towers_key(cp["towers"]), "%d tours" % now.size())
	_check("same kamas, lives and wave", level2.kamas == int(cp["kamas"]) and level2.lives == int(cp["lives"]) and level2.wave_index == int(cp["wave"]) - 1,
		"%d kamas, %d vies, vague %d" % [level2.kamas, level2.lives, level2.wave_index + 2])
	_check("the resumed battle waits for the player", level2.waiting_player and level2.can_call_wave() and level2.enemies.is_empty())
	_check("same team in battle", Game.available_classes(level2.map) == TEAM, str(Game.available_classes(level2.map)))
	var invested_ok := true
	for t in level2.towers:
		for d in cp["towers"]:
			if int(d["slot"]) == t.slot.index and int(d["invested"]) != t.invested:
				invested_ok = false
	_check("towers keep what was invested in them", invested_ok)
	level2.start_next_wave(true)
	_check("the wave starts again where it was", level2.wave_index == int(cp["wave"]) and not level2.waiting_player)
	# giving the battle up frees the choice
	level2.drop_checkpoint()
	_check("giving up clears the stored battle", Save.paused_battle("campaign").is_empty())
	var ts2 := TeamSelect.new(MAP)
	get_tree().root.add_child(ts2)
	await get_tree().process_frame
	_check("preparation screen is free again", not ts2._locked)
	ts2.queue_free()
	_finish()


var _results_has_double := false


func _finish() -> void:
	var ok := _results.count(true)
	print("[resumetest] RESULT %d/%d passed" % [ok, _results.size()])
	Save.clear_paused("campaign")
	Save.flush()
	get_tree().quit(0 if ok == _results.size() else 1)
