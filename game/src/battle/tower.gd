class_name Tower
extends Node2D
## A class character standing on a build slot. Everything it does comes from classes.json/spells.json.

signal changed(tower: Tower)

const TARGET_MODES := ["first", "last", "strongest", "weakest", "closest"]
const TARGET_LABELS := {"first": "Premier", "last": "Dernier", "strongest": "Plus fort", "weakest": "Plus faible", "closest": "Plus proche"}

var level: Level
var class_key := ""
var cdef: Dictionary
var lvl := 0
var branch := ""
var ldef: Dictionary
var invested := 0
var target_mode := "first"
var slot: Node = null

var sprite: FlashSprite
var range_px := 300.0
var rate := 1.0
var dmg_mult := 1.0
var item := ""                  ## equipped item id (one per tower, EX-163)
var skill_ranks: Dictionary = {}  ## level-5 masteries (EX-166): spell key -> rank 1..3
const SKILL_COSTS := [140, 180, 240]


## Masteries offered at level 5: the attack and each secondary spell of the path.
## Every spell of the current level, shown over the tower (EX-325): its attack first, then its other spells,
## passive ones included (a tower with four spells shows four icons).
func shown_spells() -> Array:
	var out: Array = []
	if DB.spells.has(String(ldef.get("attack", ""))):
		out.append(String(ldef["attack"]))
	for k in ldef.get("spells", []):
		if DB.spells.has(String(k)) and not out.has(String(k)):
			out.append(String(k))
	return out


var _spell_cd_full: Dictionary = {}


## Remaining share of a spell's cooldown (1 = just cast, 0 = ready). The attack counts too: it has no cooldown of
## its own but its rhythm (one cast every 1 / rate seconds), shown the same way so that its icon, the leftmost over
## the tower, is seen recharging after each cast instead of looking never used (EX-391).
func spell_cooldown_ratio(key: String) -> float:
	if key == String(ldef.get("attack", "")):
		return clampf(_cd * maxf(rate, 0.05), 0.0, 1.0)
	var full := float(_spell_cd_full.get(key, 0.0))
	return clampf(float(_spell_cd.get(key, 0.0)) / full, 0.0, 1.0) if full > 0.0 else 0.0


func skill_keys() -> Array:
	if lvl < 4:
		return []
	var out: Array = [String(ldef["attack"])]
	for k in ldef.get("spells", []):
		var sp: Dictionary = DB.spells.get(k, {})
		if not sp.is_empty() and String(sp.get("kind", "")) != "passive":
			out.append(String(k))
	return out


func skill_rank(key: String) -> int:
	return int(skill_ranks.get(key, 0))


func next_skill_cost(key: String) -> int:
	var r := skill_rank(key)
	return SKILL_COSTS[r] if r < 3 else -1


func learn_skill(key: String) -> bool:
	var cost := next_skill_cost(key)
	if cost < 0 or level.kamas < cost:
		return false
	level.spend(cost)
	invested += cost
	skill_ranks[key] = skill_rank(key) + 1
	if skill_rank(key) >= 3:
		Save.unlock_achievement("maitrise")
	Juice.ring(level.fx_layer, position, Color(1.0, 0.85, 0.35), 120.0, 0.5, 6.0)
	Juice.sparkles(level.fx_layer, position + Vector2(0, -120), Color("ffd34a"), 22, 80.0)
	Juice.float_text(level.text_layer, position + Vector2(0, -190), I18n.t("Maîtrise %s") % "★".repeat(skill_rank(key)), Color("ffd34a"), 30)
	Audio.event("tower_specialize")
	return true
var item_bonus: Dictionary = {}  ## its tower bonuses (data/items.json "bonus")
var _item_icon: Sprite2D

var _cd := 0.0
var _spell_cd: Dictionary = {}
var _busy := 0.0
var _summons: Array = []  ## [{node, id, respawn_at}]
var _rally := Vector2.ZERO
var _buffs: Dictionary = {}  ## kind -> [value, until]
var _chatiment := 0  ## Sacrieur stacks
var _gamble_low := 0
var selected := false:
	set(v):
		selected = v
		queue_redraw()
		if level and level.range_ring:
			if v:
				level.range_ring.show_for(self)
			else:
				level.range_ring.hide_for(self)
		if _flag:
			_flag.emphasised = v


func setup(p_level: Level, p_class: String, p_slot: Node) -> void:
	level = p_level
	class_key = p_class
	cdef = DB.classes[p_class]
	slot = p_slot
	position = p_slot.position
	sprite = FlashSprite.new()
	sprite.enable_effects()
	var overlay := TowerOverlay.new(self)  # level aura under the feet, spells and cooldowns over the head
	add_child(overlay)
	add_child(sprite)
	move_child(overlay, 0)
	sprite.finished.connect(_on_anim_finished)
	sprite.frame_event.connect(_on_frame_event)
	_apply_level(0, "")
	invested = int(ldef["cost"])
	_rally = level.rally_point_for(position, range_px)
	Save.mark_seen("classes", class_key)


## What a level of this tower gives here (its slot, items, upgrades and Dofus counted, as _apply_level does):
## {range, rate, hit (average damage of a basic attack), dps}. Used by the upgrade preview (EX-369).
func stats_for(def: Dictionary) -> Dictionary:
	var sb: String = slot.bonus if slot and "bonus" in slot else ""
	var r := float(def["range"]) * level.meta_mult("range", class_key) + float(item_bonus.get("range", 0)) + level.dofus("range")
	if sb == "range":
		r *= 1.2
	var m := float(def.get("dmg_mult", 1.0)) * level.meta_mult("damage", class_key) * (1.15 if sb == "damage" else 1.0)
	var sp: Dictionary = DB.spells.get(String(def.get("attack", "")), {})
	var d: Array = sp.get("dmg", [0, 0])
	var hit := (float(d[0]) + float(d[1])) / 2.0 * m if d.size() >= 2 else 0.0
	return {"range": r, "rate": float(def["rate"]), "hit": hit, "dps": hit * float(def["rate"])}


func _apply_level(p_lvl: int, p_branch: String) -> void:
	lvl = p_lvl
	branch = p_branch
	ldef = DB.tower_level(class_key, lvl, branch)
	range_px = float(ldef["range"]) * level.meta_mult("range", class_key) + float(item_bonus.get("range", 0)) + level.dofus("range")
	var sb: String = slot.bonus if slot and "bonus" in slot else ""
	if sb == "range":
		range_px *= 1.2
	rate = float(ldef["rate"])
	dmg_mult = float(ldef.get("dmg_mult", 1.0)) * level.meta_mult("damage", class_key) * (1.15 if sb == "damage" else 1.0)
	sprite.set_atlas(DB.outfit_atlas(String(ldef["outfit"])))
	_face(Vector2(0, 1))
	_play_idle()
	_sync_summons()
	_sync_flag()
	changed.emit(self)


# ------------------------------------------------------------------ upgrades
func next_cost(p_branch := "") -> int:
	if lvl >= 4:
		return -1
	var b := branch if lvl >= 3 else p_branch
	if lvl == 2 and b == "":
		return -1
	return int(DB.tower_level(class_key, lvl + 1, b)["cost"])


func upgrade(p_branch := "") -> void:
	var b := branch if lvl >= 3 else p_branch
	var cost := next_cost(b)
	invested += cost
	var specialising := lvl == 2
	_apply_level(lvl + 1, b)
	_celebrate()
	if lvl >= 4:
		Save.unlock_achievement("tour_niveau_5")  # EX-345
	_transform_fx(UITheme.ELEMENT_COLORS.get(String(cdef["branches"][b].get("element", "neutre")), Color("ffd34a")) if b != "" else Color("ffd34a"))
	var gold := Color("ffd34a")
	if specialising:
		# a branch is chosen: new look, new spells -> the biggest tower moment
		var br: Dictionary = cdef["branches"][b]
		var col: Color = UITheme.ELEMENT_COLORS.get(String(br.get("element", "neutre")), gold)
		Audio.event("tower_specialize")
		Juice.flash(sprite, 1.0)
		Juice.ring(level.fx_layer, position, col, 150.0, 0.6, 6.0)
		FxSheet.play(level.fx_layer, "VFX_Tower_Upgrade", position, FxSheet.PX_PER_UNIT * 1.2)
		Juice.sparkles(level.fx_layer, position + Vector2(0, -50), col, 18, 55.0)
		Juice.float_text(level.text_layer, position + Vector2(0, -130), String(br["name"]), col, 40)
	else:
		Audio.event("tower_upgrade")
		Juice.flash(sprite, 0.8)
		Juice.ring(level.fx_layer, position, gold, 95.0)
		FxSheet.play(level.fx_layer, "VFX_Tower_Upgrade", position)  # our Effekseer FX (EX-188)
		Juice.float_text(level.text_layer, position + Vector2(0, -120), I18n.t("Niveau %d") % (lvl + 1), gold, 34)


## The new outfit ripples into place (displacement shader, EX-187), then the usual material comes back.
func _transform_fx(col: Color) -> void:
	var old := sprite.material
	var m := ShaderMaterial.new()
	m.shader = preload("res://src/render/shaders/displace.gdshader")
	m.set_shader_parameter("glow", col.lightened(0.2))
	sprite.material = m
	var tw := create_tween()
	tw.tween_method(func(v: float): m.set_shader_parameter("progress", v), 0.0, 1.0, 0.9).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
	tw.tween_callback(func(): if is_instance_valid(sprite) and sprite.material == m: sprite.material = old)


## The class's own celebration pose (the client's "bonus" animation).
func _celebrate() -> void:
	if sprite.play("bonus_R"):
		_busy = sprite.atlas.duration("bonus_R")


## First appearance on a build slot: dropped in with a squash, ground ring, class signature sound.
func appear() -> void:
	Audio.event("tower_build")
	Audio.event("tower_class", String(Audio.class_flavor.get(class_key, "")))
	Juice.drop_in(self, sprite, 80.0)
	get_tree().create_timer(0.22, false).timeout.connect(func():
		if not is_instance_valid(self):
			return
		Juice.ring(level.fx_layer, position, Color(1.0, 0.92, 0.6, 0.85), 85.0, 0.4)
		Juice.sparkles(level.fx_layer, position + Vector2(0, -20), Color("fff1b0"), 8, 45.0)
		_celebrate())


## Selection feedback (click on the tower).
func pick() -> void:
	Audio.event("tower_select")
	Juice.bounce(sprite, 0.12, 0.28)


func sell_value() -> int:
	return int(invested * 0.6)


func remove() -> void:
	if _flag:
		_flag.queue_free()
	for s in _summons:
		if s["node"] and is_instance_valid(s["node"]):
			s["node"]._vanish()
	queue_free()


func cycle_target_mode() -> void:
	target_mode = TARGET_MODES[(TARGET_MODES.find(target_mode) + 1) % TARGET_MODES.size()]
	changed.emit(self)


var _flag: RallyFlag


## Visible rally point while the tower has summons (see RallyFlag).
func _sync_flag() -> void:
	var need := not _summons.is_empty()
	if need and _flag == null:
		_flag = RallyFlag.new()
		_flag.tower = self
		_flag.color = UITheme.ELEMENT_COLORS.get(String(cdef.get("element", "neutre")), Color("ffcf4a"))
		level.world.add_child(_flag)
	if _flag:
		_flag.visible = need
		_flag.position = _rally
		_flag.emphasised = selected


func set_rally(p: Vector2) -> void:
	_rally = level.rally_point_for(p, range_px, position)
	if _flag:
		_flag.position = _rally
		Juice.ring(level.fx_layer, _rally, Color(1.0, 0.85, 0.4, 0.8), 70.0, 0.4)
	for i in _summons.size():
		var n: Node = _summons[i]["node"]
		if n and is_instance_valid(n) and n.alive:
			n.rally = _rally + _rally_offset(i)


# ------------------------------------------------------------------ main loop
func _physics_process(delta: float) -> void:
	var now: float = level.time
	_tick_summons(now)
	_busy -= delta
	_cd -= delta * rate_mult(now)
	for k in _spell_cd:
		_spell_cd[k] = float(_spell_cd[k]) - delta
	if _busy > 0.0:
		return
	if _buffs.has("silence") and _buffs["silence"][1] > now:
		return  # frozen by a monster (Immobilisation)
	# secondary spells first: they have their own cooldowns
	for key in ldef.get("spells", []):
		var sp: Dictionary = DB.spells.get(key, {})
		if sp.is_empty() or String(sp.get("kind", "")) == "passive":
			continue
		if float(_spell_cd.get(key, 0.0)) > 0.0:
			continue
		if _try_cast(key, sp, true):
			_spell_cd[key] = float(sp.get("cd", 16.7)) * level.meta_mult("cooldown", class_key) * (1.0 - float(item_bonus.get("cooldown_pct", 0)) / 100.0) * (1.0 - 0.15 * skill_rank(key))
			_spell_cd_full[key] = _spell_cd[key]
			return
	if _cd <= 0.0:
		var key := String(ldef["attack"])
		var sp: Dictionary = DB.spells[key]
		if _try_cast(key, sp, false):
			_cd = 1.0 / maxf(rate, 0.05)
			level.debug_attacks[class_key + "/" + key] = int(level.debug_attacks.get(class_key + "/" + key, 0)) + 1


func rate_mult(now: float) -> float:
	var m := 1.0
	if _buffs.has("rate") and _buffs["rate"][1] > now:
		m += float(_buffs["rate"][0]) / 100.0
	m *= 1.0 + float(item_bonus.get("rate_pct", 0)) / 100.0 + 0.1 * skill_rank(String(ldef.get("attack", "")))
	m *= 1.0 + level.dofus("rate_pct") / 100.0  # Dofus Ocre (EX-319)
	if _buffs.has("blind") and _buffs["blind"][1] > now:  # sand in the eyes: slower attacks
		m *= 1.0 - float(_buffs["blind"][0]) / 100.0
	return m


func add_buff(kind: String, value: float, dur: float) -> void:
	_buffs[kind] = [value, level.time + dur]


# ------------------------------------------------------------------ casting
## Every visual of a cast comes from data/spell_catalog.json through the spell's "dofus" id:
## caster animation, launch frame, effect clip, trajectory and impact timing.
## This script only decides who is targeted and what the spell does in the tower defense.
func _try_cast(key: String, sp: Dictionary, _secondary: bool) -> bool:
	var ok := _try_cast_inner(key, sp)
	if ok:
		level.spell_cast.emit(self, key)
	return ok


func _try_cast_inner(key: String, sp: Dictionary) -> bool:
	var entry := DB.spell_entry(key)
	var kind := String(sp.get("kind", "instant"))
	var dur := float(sp.get("dur", 5))
	match kind:
		"buff_self":
			if level.enemies_in_radius(position, range_px).is_empty():
				return false
			_cast(entry, null, position, func():
				for e in sp.get("effects", []):
					add_buff(String(e["type"]), float(e.get("pct", e.get("chance", 0))), dur)
					if e["type"] == "crit":
						_buffs["crit_mult"] = [float(e.get("mult", 1.5)), level.time + dur])
			return true
		"buff_towers":
			if level.enemies_in_radius(position, range_px * 1.5).is_empty():
				return false
			var towers: Array = level.towers_in_radius(position, float(sp.get("radius", 300)))
			_cast(entry, null, position, func():
				for t in towers:
					if not is_instance_valid(t):
						continue
					for e in sp.get("effects", []):
						if e["type"] == "rate_buff":
							t.add_buff("rate", float(e["pct"]), dur)
						elif e["type"] == "random_buff":
							var pool: Array = e.get("pool", ["rate"])
							t.add_buff(String(pool[randi() % pool.size()]), 25.0, dur))
			return true
		"heal_allies", "shield_allies", "buff_summons":
			var needy: Array = []
			for s in level.summons_in_radius(position, float(sp.get("radius", 300))):
				if (kind == "heal_allies" and s.hp < s.max_hp * 0.8) or (kind != "heal_allies" and s.engaged != null):
					needy.append(s)
			if needy.is_empty():
				return false
			var apply := func(s: Summon):
				if not is_instance_valid(s) or not s.alive:
					return
				for e in sp.get("effects", []):
					match String(e["type"]):
						"heal": s.heal(float(e["amount"]) * level.meta_mult("heal", class_key))
						"shield": s.add_shield(float(e["amount"]), float(e["dur"]))
						"summon_dmg": s.buff_damage(float(e["pct"]), dur)
			_cast(entry, needy[0], needy[0].position, func():
				apply.call(needy[0])
				for i in range(1, needy.size()):
					level.play_spell(entry, position, needy[i], needy[i].position, apply.bind(needy[i]), 0.0, true))
			return true

	var target: Enemy = _pick_target(String(sp.get("target", target_mode)))
	if target == null:
		return false
	var payload := {"spell": sp, "source": self, "dmg_mult": dmg_mult * _buff_dmg_mult() * (1.0 + 0.25 * skill_rank(key))}
	var aim := target.position
	if kind in ["aoe", "debuff_aoe"] and sp.get("target", "") == "densest":
		aim = level.densest_point(target.position, float(sp.get("radius", 100)))
	var targets: Array = [target]
	for i in range(1, int(sp.get("multishot", 1))):
		var pool: Array = level.enemies_in_radius(position, range_px)
		if not pool.is_empty():
			targets.append(pool[randi() % pool.size()])
	var follow: bool = kind in ["aoe", "debuff_aoe"] and sp.get("target", "") != "densest"
	_cast(entry, target, aim, func():
		# an area cast on one monster lands where that monster is now, as its visual does (SpellVisual._lead):
		# not on the spot it left while the clip played (EX-362)
		var at := target.position if follow and is_instance_valid(target) and target.alive else aim
		_impact(kind, sp, payload, target, at), float(sp.get("speed", 0)), targets.slice(1),
		func(t: Enemy): _impact(kind, sp, payload, t, t.position))
	return true


## Plays the caster animation from the catalogue, then launches the original visual at the launch frame.
## on_impact runs when the visual lands (projectile arrival or the clip's own impact frame).
func _cast(entry: Dictionary, target_node: Node2D, aim: Vector2, on_impact: Callable, proj_speed := 0.0,
		extra_targets: Array = [], extra_impact := Callable()) -> void:
	var cast: Dictionary = entry.get("cast", {})
	var dir := aim - position if aim != position else Vector2(0, 1)
	var launch := 0.0
	var anim := String(cast.get("anim", ""))
	if anim != "" and cast.get("exists", false):
		launch = _play_cast_anim(anim, dir, int(cast.get("launch_frame", 0)), float(cast.get("hold", 0.0)))
	elif not entry.is_empty() and anim != "":
		push_warning("Animation %s absente pour %s" % [anim, entry.get("name")])
	var fire := func():
		if not is_instance_valid(self):
			return
		level.play_spell(entry, position, target_node, aim, on_impact, proj_speed)
		for t in extra_targets:
			if is_instance_valid(t) and t.alive:
				level.play_spell(entry, position, t, t.position, extra_impact.bind(t), proj_speed)
	if launch > 0.0:
		get_tree().create_timer(launch, false).timeout.connect(fire)
	else:
		fire.call()


## Game effect of a spell at the moment its visual lands.
func _impact(kind: String, sp: Dictionary, payload: Dictionary, target: Enemy, aim: Vector2) -> void:
	var alive := is_instance_valid(target) and target.alive
	var at: Vector2 = target.position if alive else aim
	match kind:
		"projectile", "instant", "push":
			if alive:
				var entry: Dictionary = DB.catalog.get(str(int(sp.get("dofus", 0))), {})
				if kind == "push" and String(entry.get("visual", {}).get("kind", "")) == "throw_target":
					payload = payload.duplicate()
					payload["land_entry"] = entry
				level.apply_spell_hit(payload, target)
			elif float(sp.get("radius", 0)) > 0.0:
				level.apply_spell_area(payload, at)
		"aoe", "debuff_aoe":
			level.apply_spell_area(payload, aim)
		"line":
			level.apply_spell_line(payload, position, (at - position).normalized(), float(sp.get("length", 250)), float(sp.get("width", 70)))
		"self_aoe":
			level.apply_spell_area(payload, position, float(sp.get("radius", 200)))
		"glyph":
			level.spawn_zone(sp, self, level.zone_point(at, target if alive else null), "glyph", payload["dmg_mult"])
		"trap":
			if level.count_zones(self, "trap") < int(sp.get("max", 2)):
				level.spawn_zone(sp, self, level.trap_point(position, range_px), "trap", payload["dmg_mult"])


func _buff_dmg_mult() -> float:
	var m := 1.0
	var now: float = level.time
	if _buffs.has("dmg") and _buffs["dmg"][1] > now:
		m += float(_buffs["dmg"][0]) / 100.0
	if _buffs.has("dmg_buff") and _buffs["dmg_buff"][1] > now:
		m += float(_buffs["dmg_buff"][0]) / 100.0
	if ldef.get("passive", "") == "chatiment":
		m += 0.04 * _chatiment
	return m


## Damage roll for a hit coming from this tower (crit, Écaflip gambles, executes).
func roll_damage(sp: Dictionary, target: Enemy, mult: float) -> Dictionary:
	var el := String(sp.get("el", "neutre"))
	# the item's damage bonuses apply to the roll itself (they were computed after it and lost: D79)
	mult *= 1.0 + (float(item_bonus.get("dmg_pct", 0)) + float(item_bonus.get("dmg_" + el, 0))) / 100.0
	mult *= level.dofus_dmg_k()  # Dofus Pourpre, Tacheté (EX-319)
	var dmg := Combat.roll(sp.get("dmg", [0, 0])) * mult
	var crit_chance := 0.05 + (float(item_bonus.get("crit", 0)) + level.dofus("crit")) / 100.0
	var crit_mult := 1.5
	var now: float = level.time
	if _buffs.has("crit") and _buffs["crit"][1] > now:
		crit_chance += float(_buffs["crit"][0]) / 100.0
		crit_mult = float(_buffs.get("crit_mult", [1.5, 0])[0])
	if class_key == "ecaflip":
		crit_mult = 2.0
	for e in sp.get("effects", []):
		match String(e.get("type", "")):
			"gamble":
				var lo := float(e["min"])
				var hi := float(e["max"])
				var r := randf_range(lo, hi)
				if _gamble_low >= 2:  # never three bad rolls in a row
					r = randf_range((lo + hi) * 0.5, hi)
				_gamble_low = _gamble_low + 1 if r < 1.0 else 0
				dmg *= r
			"execute":
				if target and target.hp < target.max_hp * float(e["below"]) / 100.0:
					dmg *= float(e["mult"])
	if dmg > 0.0:
		dmg += float(item_bonus.get("dmg_flat", 0)) + level.dofus("dmg_flat")
	var crit := randf() < crit_chance
	if crit:
		dmg *= crit_mult
	return {"dmg": dmg, "crit": crit}


func on_kill_nearby(enemy: Enemy) -> void:
	for key in ldef.get("spells", []):
		var sp: Dictionary = DB.spells.get(key, {})
		if String(sp.get("kind", "")) == "passive" and position.distance_to(enemy.position) <= float(sp.get("radius", range_px)):
			for e in sp.get("effects", []):
				if e["type"] == "gold":
					level.add_kamas(int(e["amount"]), enemy.position)
	if ldef.get("passive", "") == "chatiment" and position.distance_to(enemy.position) <= range_px * 1.3:
		_chatiment = mini(_chatiment + 1, 15)


func on_lifesteal(amount: float) -> void:
	for s in level.summons_in_radius(position, range_px):
		s.heal(amount)


# ------------------------------------------------------------------ targeting
func _pick_target(mode: String) -> Enemy:
	var cands: Array = level.enemies_in_radius(position, range_px)
	if cands.is_empty():
		return null
	var best: Enemy = null
	var best_v := -INF
	for e in cands:
		var v := 0.0
		match mode:
			"first", "path_ahead", "densest": v = e.offset
			"last": v = -e.offset
			"strongest": v = e.hp
			"weakest": v = -e.hp
			"closest": v = -position.distance_squared_to(e.position)
			"fastest": v = e.base_speed * e.speed_mult()
			_: v = e.offset
		if e.is_boss and mode == "strongest":
			v += 1e6
		if v > best_v:
			best_v = v
			best = e
	return best


# ------------------------------------------------------------------ animation
## Plays `anim` (e.g. "anim2") facing `dir`; returns seconds until the spell leaves the caster.
func _play_cast_anim(anim: String, dir: Vector2, launch_frame: int, hold := 0.0) -> float:
	var suffix := FlashSprite.facing_suffix(dir, 0.2)
	if not sprite.atlas or not sprite.atlas.has(anim + "_" + suffix):
		suffix = "R"
	var key := anim + "_" + suffix
	sprite.flip_h = FlashSprite.facing_flip(dir, suffix) if absf(dir.x) > 1.0 or suffix == "L" else sprite.flip_h
	if hold > 0.0:
		# a held posture (Karcham: carrying the target over the head) rather than a timed animation
		if not sprite.play(key, true, true):
			return 0.0
		_busy = hold
		get_tree().create_timer(hold, false).timeout.connect(func():
			if is_instance_valid(self) and sprite.anim == key:
				_play_idle())
		return 0.0
	if not sprite.play(key):
		return 0.0
	var dur := sprite.atlas.duration(key)
	_busy = minf(dur, 1.0 / maxf(rate, 0.05) * 0.95)
	return clampf(float(launch_frame) / sprite.atlas.fps, 0.0, dur)


func _face(dir: Vector2) -> void:
	sprite.flip_h = FlashSprite.facing_flip(dir, "R")


## Idle stance: the "_R" drawing (facing the viewer), keeping the side the tower last looked at.
func _play_idle() -> void:
	if sprite.anim.ends_with("_L"):
		sprite.flip_h = not sprite.flip_h
	sprite.play("static_R", false)


func _on_anim_finished(_a: String) -> void:
	_play_idle()


func _on_frame_event(tag: String) -> void:
	if tag.begins_with("sound:"):
		Audio.sfx(tag.trim_prefix("sound:"), -4.0)


# ------------------------------------------------------------------ summons
func _rally_offset(i: int) -> Vector2:
	return [Vector2(-34, -10), Vector2(34, 6), Vector2(0, 22), Vector2(-20, 30)][i % 4]


## Equips an item: its bonuses apply at once, a small icon floats over the tower (EX-163).
func equip(item_id: String) -> void:
	item = item_id
	item_bonus = DB.items.get(item_id, {}).get("bonus", {})
	_apply_level(lvl, branch)
	if _item_icon == null:
		_item_icon = Sprite2D.new()
		add_child(_item_icon)
	_item_icon.texture = DB.item_icon(item_id)
	var tex_h: float = _item_icon.texture.get_height() if _item_icon.texture else 64.0
	_item_icon.scale = Vector2.ONE * 66.0 / maxf(tex_h, 1.0)  # ×1.5 (EX-192)
	_item_icon.position = Vector2(0, TowerOverlay.ITEM_Y)
	_item_icon.z_index = 5
	var base_y := _item_icon.position.y
	var tw := _item_icon.create_tween().set_loops()
	tw.tween_property(_item_icon, "position:y", base_y - 6.0, 0.9).set_trans(Tween.TRANS_SINE)
	tw.tween_property(_item_icon, "position:y", base_y, 0.9).set_trans(Tween.TRANS_SINE)
	Juice.ring(level.fx_layer, position, Color(1.0, 0.85, 0.35), 110.0, 0.5, 5.0)
	Juice.sparkles(level.fx_layer, position + Vector2(0, -120), Color("ffd34a"), 18, 70.0)
	Juice.bounce(sprite, 0.2)
	Audio.event("tower_upgrade")


func _sync_summons() -> void:
	var sdef: Dictionary = ldef.get("summon", {})
	var want: Array = []
	if not sdef.is_empty():
		for i in int(sdef.get("count", 1)) + int(item_bonus.get("summons", 0)):
			want.append(String(sdef["creature"]))
		if sdef.has("extra"):
			want.append(String(sdef["extra"]))
	# replace creatures whose species changed on upgrade
	for i in _summons.size():
		var s: Dictionary = _summons[i]
		if i >= want.size() or s["id"] != want[i]:
			if s["node"] and is_instance_valid(s["node"]):
				s["node"]._vanish()
	var keep: Array = []
	for i in want.size():
		if i < _summons.size() and _summons[i]["id"] == want[i] and _summons[i]["node"] and is_instance_valid(_summons[i]["node"]):
			keep.append(_summons[i])
			(_summons[i]["node"] as Summon).refresh_look()  # the Double follows its Sram's new outfit (EX-256)
		else:
			keep.append({"id": want[i], "node": null, "respawn_at": 0.0})
	_summons = keep


func _tick_summons(now: float) -> void:
	for i in _summons.size():
		var s: Dictionary = _summons[i]
		var n: Node = s["node"]
		if n != null and is_instance_valid(n) and n.alive:
			continue
		if n != null:
			s["node"] = null
			s["respawn_at"] = now + float(DB.summons[s["id"]].get("respawn", 10))
			continue
		if now >= float(s["respawn_at"]):
			s["node"] = level.spawn_summon(String(s["id"]), self, _rally + _rally_offset(i), position + Vector2(0, 20))


# ------------------------------------------------------------------ drawing
func _draw() -> void:
	if not selected:
		return
	# the range is drawn on the ground by level.range_ring (RangeRing, isometric like the targeting)
