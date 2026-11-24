class_name Hero
extends Summon
## The player's hero (EX-159..161): a monster of the client fighting for the player. It walks where the
## player sends it, blocks and fights like a summon, casts its client spells by itself, is drawn larger
## than the monsters with a golden mark, and comes back a few seconds after falling.
## An order to move comes first (EX-191): while marching it ignores the monsters and casts nothing,
## and fights again once at its rally point. No regeneration while fighting (EX-193).
## Data: data/heroes.json ; permanent level and spell ranks: Save (HeroProgress).

const RESPAWN := 24.0  ## doubled (EX-207)
const HERO_AGGRO := 170.0
const HERO_SCALE := 1.3  ## drawn larger than the monsters (EX-160), a little less than before (EX-204)

var hero_id := ""
var hero_level := 1
var ranks: Dictionary = {}       ## spell id -> rank 1..3
var _spell_cd: Dictionary = {}
var _shield_pct := 0.0
var _shield_until2 := 0.0
var kills := 0
var _respawn_at := -1.0
var _mark: Node2D
var show_range := false  ## while the player is sending it somewhere (EX-183)
var marching := false    ## walking to where the player sent it: no fighting on the way
var _spells_row: SpellIconRow  ## its spells over its head with their cooldown clocks (EX-192)
## Special spell (EX-254): cast by the player (HUD button or key), never by itself.
var special_cd := 12.0        ## seconds before it can be cast (a first cast early in the battle)
var _frenzy_until := 0.0
var _frenzy_rate := 1.0
var _invuln_until := 0.0
var bombs: Array = []  ## the Roublard's bombs on the field (EX-417)
signal special_cast(sp: Dictionary)


func attack_range() -> float:
	return float(def.get("ranged", HERO_AGGRO))


func setup_hero(p_level: Level, p_id: String, p_hero_level: int, p_ranks: Dictionary, at: Vector2) -> void:
	hero_id = p_id
	hero_level = p_hero_level
	ranks = p_ranks
	position = at
	setup(p_level, p_id, null, at, 1.0 + 0.08 * (hero_level - 1))
	dmg_mult = 1.0 + 0.08 * (hero_level - 1)
	combat_regen = 0.0
	# always clearly larger than the monsters (EX-160)
	sprite.scale = Vector2.ONE * float(def.get("scale", 1.3)) * HERO_SCALE
	# its own size for every pulse and landing (Juice.bounce / drop_in), never back to 1 (EX-204)
	sprite.set_meta("drop_scale", sprite.scale)
	sprite.set_meta("juice_scale", sprite.scale)
	for sp in def.get("spells", []):
		_spell_cd[sp["id"]] = float(sp["cd"]) * 0.4  # a first cast soon after the battle starts
	_mark = Node2D.new()
	_mark.z_index = -1
	_mark.draw.connect(_draw_mark)
	add_child(_mark)
	move_child(_mark, 0)
	var crest := Label.new()
	crest.text = "♛"
	crest.add_theme_font_size_override("font_size", 40)
	crest.add_theme_color_override("font_color", Color("ffd34a"))
	crest.add_theme_constant_override("outline_size", 10)
	crest.add_theme_color_override("font_outline_color", Color(0.25, 0.12, 0.0))
	crest.position = Vector2(-16, -_top() - 64)
	crest.name = "crest"
	add_child(crest)
	_spells_row = SpellIconRow.new()
	_spells_row.position.y = -_top() - 84.0 - SpellIconRow.ICON  # above the crest, steady whatever the animation
	_spells_row.z_index = 5
	add_child(_spells_row)
	var tw := crest.create_tween().set_loops()
	tw.tween_property(crest, "position:y", crest.position.y - 8, 0.8).set_trans(Tween.TRANS_SINE)
	tw.tween_property(crest, "position:y", crest.position.y, 0.8).set_trans(Tween.TRANS_SINE)


## Height of the sprite's head above the feet (for the crest and the health bar).
func _top() -> float:
	var h := sprite.current_size().y
	return (h if h > 0.0 else 80.0) * sprite.scale.y * 0.85


func move_to(p: Vector2) -> void:
	rally = p
	marching = alive
	_disengage()
	for e: Enemy in level.enemies:
		if is_instance_valid(e) and e.blocked_by == self:
			e.on_blocker_lost()
	Juice.ring(level.fx_layer, p, Color(1.0, 0.85, 0.35, 0.9), 60.0, 0.4, 4.0)


func _draw_mark() -> void:
	var t := Time.get_ticks_msec() / 1000.0
	_mark.draw_set_transform(Vector2.ZERO, 0.0, Vector2(1.0, 0.45))
	_mark.draw_circle(Vector2.ZERO, 62.0, Color(1.0, 0.82, 0.3, 0.18))
	_mark.draw_arc(Vector2.ZERO, 62.0, 0.0, TAU, 64, Color(1.0, 0.85, 0.35, 0.95), 4.0, true)
	for i in 3:
		var a0 := t * 1.2 + TAU * i / 3.0
		_mark.draw_arc(Vector2.ZERO, 74.0, a0, a0 + 0.9, 16, Color(1.0, 0.9, 0.5, 0.75), 3.0, true)
	if show_range:
		var r := attack_range()
		for i in 5:
			var k := float(i + 1) / 5.0
			_mark.draw_circle(Vector2.ZERO, r * k, Color(1.0, 0.85, 0.35, 0.02 * (0.3 + k)))
		_mark.draw_arc(Vector2.ZERO, r, 0.0, TAU, 96, Color(1.0, 0.85, 0.35, 0.9), 3.0, true)
		for i in 24:
			var a0 := t * 0.3 + TAU * i / 24.0
			_mark.draw_arc(Vector2.ZERO, r - 14.0, a0, a0 + TAU / 48.0, 4, Color(1.0, 0.9, 0.5, 0.6), 2.5, true)
	_mark.draw_set_transform(Vector2.ZERO)


func _process(_d: float) -> void:
	if _mark:
		_mark.queue_redraw()
	if _spells_row:
		_update_spells()


func _update_spells() -> void:
	_spells_row.visible = alive
	var icons: Array = []
	var ratios: Array = []
	for sp in def.get("spells", []):
		var hp_icon := "res://assets/gen/icons/spells/h%d.png" % int(sp.get("dofus_spell", 0))
		icons.append(load(hp_icon) if ResourceLoader.exists(hp_icon) else null)
		var full := float(sp["cd"]) * (1.0 - 0.1 * (_rank(sp) - 1))
		ratios.append(clampf(float(_spell_cd.get(sp["id"], 0.0)) / maxf(full, 0.1), 0.0, 1.0))
	if not special().is_empty():  # every spell is shown, the special one last (EX-325)
		icons.append(load(special_icon_path()) if ResourceLoader.exists(special_icon_path()) else null)
		ratios.append(clampf(special_cd / maxf(special_full_cd(), 0.1), 0.0, 1.0))
	_spells_row.set_spells(icons, ratios)


func _disengage() -> void:
	if engaged and is_instance_valid(engaged):
		engaged.on_blocker_lost()
	engaged = null


func _physics_process(delta: float) -> void:
	special_cd = maxf(0.0, special_cd - delta)
	if not alive:
		if _respawn_at > 0.0 and level.time >= _respawn_at:
			_respawn()
		return
	if _frenzy_until > level.time:
		_attack_cd -= delta * (_frenzy_rate - 1.0)  # Chance du Kanigrou: blows come that much faster
	if marching:
		# the player's order first: straight to the rally point, deaf to the monsters on the way
		_regen(delta)
		for sp in def.get("spells", []):
			_spell_cd[sp["id"]] = float(_spell_cd.get(sp["id"], 0.0)) - delta
		if position.distance_to(rally) > 6.0:
			_walk_to(rally, MOVE_SPEED * 1.4 * (0.5 if _slow_until > level.time else 1.0) * (1.0 + level.dofus("speed_pct") / 100.0) * delta)
		else:
			marching = false
			sprite.play("static_R", false)
		return
	# leash: a fight that drifts too far from the rally point is dropped, the hero walks back (EX-205)
	if engaged != null and is_instance_valid(engaged) and engaged.position.distance_to(rally) > attack_range() + 90.0:
		_disengage()
	super(delta)
	if alive:
		_tick_spells(delta)


## Targets are sought around the rally point, never around wherever the last fight dragged the hero (EX-205).
func _find_target() -> void:
	var best: Enemy = null
	var reach := float(def.get("ranged", 0.0)) if def.has("ranged") else HERO_AGGRO
	var best_d := reach
	for e: Enemy in level.enemies_in_radius(rally, reach + 40.0):
		if e.flying and not def.has("ranged"):
			continue
		if not def.has("ranged") and e.blocked_by != null and is_instance_valid(e.blocked_by) and e.blocked_by != self:
			continue
		if not def.has("ranged") and not e.flying and not e.can_be_blocked():
			continue  # a boss charging through (EX-288)
		var d := e.position.distance_to(rally)
		if d < best_d:
			best_d = d
			best = e
	if best != null:
		engaged = best
		if not best.flying and not def.has("ranged"):
			best.blocked_by = self


func take_hit(amount: float, attacker: Node, effects: Array, show := true) -> void:
	if _invuln_until > level.time:
		sprite.flash = 0.4  # Cœur de Craqueleur: the blow lands on stone
		return
	if _shield_until2 > level.time:
		amount *= 1.0 - _shield_pct / 100.0
	super(amount, attacker, effects, show)


# ------------------------------------------------------------------ spells (client spells, auto-cast)
func _rank(sp: Dictionary) -> int:
	return clampi(int(ranks.get(sp["id"], 1)), 1, 3)


func _tick_spells(delta: float) -> void:
	for sp in def.get("spells", []):
		var id: String = sp["id"]
		_spell_cd[id] = float(_spell_cd.get(id, 0.0)) - delta
		if _spell_cd[id] > 0.0:
			continue
		if _try_spell(sp):
			_spell_cd[id] = float(sp["cd"]) * (1.0 - 0.1 * (_rank(sp) - 1))
			return  # one spell at a time


func _spell_dmg(sp: Dictionary) -> float:
	var k := dmg_mult * (1.0 + 0.3 * (_rank(sp) - 1)) * level.dofus_dmg_k()
	if sp.has("dmg"):
		return Combat.roll(sp["dmg"]) * k
	return Combat.roll(def["dmg"]) * float(sp.get("mult", 1.0)) * k


func _try_spell(sp: Dictionary) -> bool:
	var kind := String(sp["type"])
	var el := String(def.get("el", "neutre"))
	var reach := float(def.get("ranged", HERO_AGGRO))
	match kind:
		"strike":
			if engaged == null or not is_instance_valid(engaged):
				return false
			var tgt := engaged
			_cast(sp, tgt, func(): if is_instance_valid(tgt) and tgt.alive: _hit(tgt, _spell_dmg(sp), el, sp))
		"bolt":
			var far: Enemy = null
			for e: Enemy in level.enemies_in_radius(position, maxf(reach, 300.0)):
				if far == null or e.path_progress() > far.path_progress():
					far = e
			if far == null:
				return false
			var tgt2 := far
			_cast(sp, tgt2, func(): if is_instance_valid(tgt2) and tgt2.alive: _hit(tgt2, _spell_dmg(sp), el, sp))
		"aoe":
			var around := level.enemies_in_radius(position, float(sp["radius"]))
			if around.size() < 2 and not (engaged and is_instance_valid(engaged)):
				return false
			_cast(sp, self, func():
				for e: Enemy in level.enemies_in_radius(position, float(sp["radius"])):
					_hit(e, _spell_dmg(sp), el, sp)
				Juice.ring(level.fx_layer, position, Color(1.0, 0.85, 0.5, 0.8), float(sp["radius"]))
				level.shake(3.0, 0.15))
		"aoe_target":
			var tgt3: Enemy = engaged if engaged and is_instance_valid(engaged) else null
			if tgt3 == null:
				var cands := level.enemies_in_radius(position, maxf(reach, 300.0))
				if cands.is_empty():
					return false
				tgt3 = cands[0]
			var at := tgt3.position
			_cast(sp, tgt3, func():
				for e: Enemy in level.enemies_in_radius(at, float(sp["radius"])):
					_hit(e, _spell_dmg(sp), el, sp)
				Juice.ring(level.fx_layer, at, Color(1.0, 0.7, 0.4, 0.8), float(sp["radius"])))
		"leap":
			var cands2 := level.enemies_in_radius(position, float(sp.get("range", 400)))
			if cands2.is_empty():
				return false
			var tgt4: Enemy = cands2[0]
			var dest := tgt4.position + Vector2(-40, 10)
			var tw := create_tween()
			tw.tween_method(func(k: float): position = position.lerp(dest, k) - Vector2(0, sin(k * PI) * 60.0), 0.0, 1.0, 0.35)
			tw.tween_callback(func():
				for e: Enemy in level.enemies_in_radius(position, float(sp["radius"])):
					_hit(e, _spell_dmg(sp), el, sp)
				Juice.ring(level.fx_layer, position, Color(1.0, 0.85, 0.5), float(sp["radius"]))
				level.shake(5.0, 0.2))  # the rally point stays where the player put it (EX-205)
			_cast(sp, tgt4, Callable())
		"heal_self":
			if hp > max_hp * 0.6:
				return false
			_cast(sp, self, func(): heal(max_hp * float(sp["pct"]) * (1.0 + 0.3 * (_rank(sp) - 1)) / 100.0))
		"heal_allies":
			var hurt := hp < max_hp * 0.8
			for s in level.summons_in_radius(position, float(sp["radius"])):
				if s.hp < s.max_hp * 0.8:
					hurt = true
			if not hurt:
				return false
			_cast(sp, self, func():
				var pct := float(sp["pct"]) * (1.0 + 0.3 * (_rank(sp) - 1)) / 100.0
				heal(max_hp * pct)
				for s in level.summons_in_radius(position, float(sp["radius"])):
					s.heal(s.max_hp * pct)
				Juice.sparkles(level.fx_layer, position + Vector2(0, -60), Color("9ef0a0"), 16, float(sp["radius"]) * 0.4))
		"shield_self":
			if level.enemies_in_radius(position, HERO_AGGRO).is_empty():
				return false
			_cast(sp, self, func():
				_shield_pct = float(sp["pct"]) + 10.0 * (_rank(sp) - 1)
				_shield_until2 = level.time + float(sp["dur"])
				sprite.set_tint(Color(0.8, 0.7, 0.5, 0.35))
				get_tree().create_timer(float(sp["dur"]), false).timeout.connect(func(): if is_instance_valid(self): sprite.set_tint(Color(1, 1, 1, 0))))
		"bomb":
			# thrown on the road where the thickest group of monsters will be when the wick burns out
			var spot := _bomb_spot(maxf(reach, 300.0) + 60.0, float(sp.get("fuse", 2.2)) + 0.42)
			if spot == Vector2.INF:
				return false
			_cast(sp, self, Callable())
			get_tree().create_timer(0.22, false).timeout.connect(func():
				if is_instance_valid(self) and alive:
					throw_bomb(sp, spot))
		"summon":
			if level.enemies_in_radius(position, 400.0).is_empty():
				return false
			_cast(sp, self, func():
				for i in int(sp.get("count", 1)) + (_rank(sp) - 1):
					var s := level.spawn_summon(String(sp["creature"]), self, position + Vector2(randf_range(-60, 60), randf_range(-20, 30)), position)
					if s:
						s.lifetime = 14.0)
		_:
			return false
	Juice.float_text(level.text_layer, position + Vector2(0, -_top() - 100), String(sp["name"]), Color("ffd34a"), 26, 50.0)
	return true


## Caster animation of the client (catalog "cast"), the spell's own effect if it has one, then the impact.
func _cast(sp: Dictionary, target: Node2D, on_impact: Callable) -> void:
	var entry: Dictionary = level.catalog_entry(int(sp.get("dofus_spell", 0)))
	var anim := String(entry.get("cast", {}).get("anim", "anim0"))
	var dir := (target.position - position) if target != self else Vector2(1, 0.3)
	if not sprite.play_facing(anim, dir, true, 0.0):
		sprite.play_facing("anim0", dir, true, 0.0)
	sprite.finished.connect(func(_a): if alive: sprite.play("static_R", false), CONNECT_ONE_SHOT)
	if entry.get("visual", {}).get("atlas"):
		level.play_spell(entry, position, target if target != self else null, target.position, on_impact)
	elif on_impact.is_valid():
		get_tree().create_timer(0.25, false).timeout.connect(on_impact)


func _hit(e: Enemy, dmg: float, el: String, sp: Dictionary) -> void:
	var dealt := e.take_damage(dmg, el, self)
	if sp.has("effects"):
		var fx: Array = sp["effects"].duplicate(true)
		for f in fx:
			if f.has("dur"):
				f["dur"] = float(f["dur"]) * (1.0 + 0.15 * (_rank(sp) - 1))
		e.apply_effects(fx, self, el, dealt)


# ------------------------------------------------------------------ special spell (EX-254)
func special() -> Dictionary:
	return def.get("special", {})


func special_full_cd() -> float:
	return float(special().get("cd", 45.0)) * level.meta_mult("spell", "")


func special_ready() -> bool:
	return alive and special_cd <= 0.0 and not special().is_empty() and not level.finished


## The special spell's icon: a client spell's (its own, or one lending only its icon: "icon_spell").
func special_icon_path() -> String:
	return "res://assets/gen/icons/spells/h%d.png" % int(special().get("icon_spell", special().get("dofus_spell", 0)))


func special_color() -> Color:
	return Color(String(special().get("color", "ffd34a")))


## The player's order: the hero stops what it does and casts its special spell where it stands.
func cast_special() -> bool:
	if not special_ready():
		return false
	var sp := special()
	var el := String(def.get("el", "neutre"))
	var col := special_color()
	special_cd = special_full_cd()
	marching = false
	var radius := float(sp.get("radius", 200))
	var anim := String(sp.get("anim", "anim0"))
	if not sprite.play_facing(anim, Vector2(1, 0.3), true, 0.0):
		sprite.play_facing("anim0", Vector2(1, 0.3), true, 0.0)
	sprite.finished.connect(func(_a): if alive: sprite.play("static_R", false), CONNECT_ONE_SHOT)
	Juice.bounce(sprite, 0.3, 0.45)
	Juice.flash(sprite, 1.0)
	Juice.ring(level.fx_layer, position, Color(col, 0.9), 120.0, 0.35, 7.0)
	Juice.sparkles(level.fx_layer, position + Vector2(0, -_top() * 0.5), col, 22, 90.0)
	Juice.float_text(level.text_layer, position + Vector2(0, -_top() - 120), String(sp["name"]) + " !", col.lightened(0.25), 44, 80.0)
	Audio.event("hero_special")
	level.slowmo(0.35, 0.5)
	var impact := func():
		if not is_instance_valid(self) or not alive:
			return
		match String(sp["type"]):
			"nova":
				var n := 0
				for e: Enemy in level.enemies_in_radius(position, radius):
					_hit(e, _spell_dmg(sp), el, sp)
					Juice.flash(e.sprite, 0.9)
					n += 1
				Juice.ring(level.fx_layer, position, Color(col, 0.85), radius, 0.6, 9.0)
				Juice.ring(level.fx_layer, position, Color(1, 1, 1, 0.6), radius * 0.6, 0.4, 5.0)
				level.shake(9.0, 0.35)
				level.special_impact(position, col, n)
			"volley":
				var all: Array = level.enemies.filter(func(e: Enemy): return e.alive and not e.hidden() and level.is_on_field(e.position))
				all.sort_custom(func(a: Enemy, b: Enemy): return a.path_progress() > b.path_progress())
				all = all.slice(0, int(sp.get("count", 6)))
				for i in all.size():
					var tgt: Enemy = all[i]
					get_tree().create_timer(0.07 * i, false).timeout.connect(func():
						if is_instance_valid(tgt) and tgt.alive and is_instance_valid(self):
							Juice.streak(level.fx_layer, position + Vector2(0, -_top() * 0.6), tgt.position + Vector2(0, -40), col)
							_hit(tgt, _spell_dmg(sp), el, sp)
							Juice.flash(tgt.sprite, 1.0)
							Juice.ring(level.fx_layer, tgt.position, Color(col, 0.8), 60.0, 0.3, 5.0))
				level.shake(5.0, 0.25)
				level.special_impact(position, col, all.size())
			"flurry":
				for i in int(sp.get("hits", 8)):
					get_tree().create_timer(0.11 * i, false).timeout.connect(func():
						if not is_instance_valid(self) or not alive:
							return
						var cands := level.enemies_in_radius(position, radius)
						if cands.is_empty():
							return
						var tgt: Enemy = cands.pick_random()
						Juice.streak(level.fx_layer, position + Vector2(0, -_top() * 0.5), tgt.position + Vector2(0, -40), col)
						_hit(tgt, _spell_dmg(sp), el, sp)
						Juice.flash(tgt.sprite, 0.9)
						sprite.flash = 0.5)
				level.shake(4.0, 0.9)
			"frenzy":
				_frenzy_rate = float(sp.get("rate", 2.0))
				_frenzy_until = level.time + float(sp["dur"])
				buff_damage(float(sp.get("dmg_pct", 0)), float(sp["dur"]))
				_aura(col, float(sp["dur"]))
			"rally":
				for i in int(sp.get("count", 3)):
					var at := position + Vector2(randf_range(-90, 90), randf_range(-30, 40))
					var s := level.spawn_summon(String(sp["creature"]), self, at, at)
					if s:
						s.lifetime = float(sp["dur"])
				var pct := float(sp.get("pct", 100)) / 100.0
				heal(max_hp * pct)
				for s2 in level.summons_in_radius(position, radius):
					s2.heal(s2.max_hp * pct)
				Juice.ring(level.fx_layer, position, Color(col, 0.8), radius, 0.6, 7.0)
				Juice.sparkles(level.fx_layer, position + Vector2(0, -60), Color("9ef0a0"), 24, radius * 0.4)
			"detonate":
				_detonate(sp)
			"bulwark":
				heal(max_hp * float(sp.get("pct", 100)) / 100.0)
				_invuln_until = level.time + float(sp["dur"])
				_aura(col, float(sp["dur"]))
				for e: Enemy in level.enemies_in_radius(position, radius):
					e.apply_effects(sp.get("effects", []), self, el, 0.0)
					Juice.flash(e.sprite, 0.9)
				Juice.ring(level.fx_layer, position, Color(col, 0.85), radius, 0.5, 8.0)
				level.shake(7.0, 0.3)
	get_tree().create_timer(0.28, false).timeout.connect(impact)
	special_cast.emit(sp)
	return true


# ------------------------------------------------------------------ the Roublard's bombs (EX-417)
## Where a bomb does the most: the monster within reach with the most others around it, at the place it will
## have reached when the bomb goes off (on the road, ahead of it). INF when no monster is in reach.
func _bomb_spot(reach: float, ahead: float) -> Vector2:
	var best: Enemy = null
	var best_n := -1
	for e: Enemy in level.enemies_in_radius(rally, reach):
		if e.hidden() or e.flying:
			continue
		var n := level.enemies_in_radius(e.position, 130.0).size()
		if n > best_n or (n == best_n and e.path_progress() > best.path_progress()):
			best_n = n
			best = e
	if best == null:
		return Vector2.INF
	return best.predict_position(ahead)


func throw_bomb(sp: Dictionary, at: Vector2) -> RoublardBomb:
	var b := RoublardBomb.new()
	var bsp := sp.duplicate(true)
	bsp["fuse"] = float(sp.get("fuse", 2.2))
	b.setup(self, bsp, position + Vector2(18, -_top() * 0.7), at)
	level.world.add_child(b)
	bombs = bombs.filter(func(x): return is_instance_valid(x) and not x.exploded)
	bombs.append(b)
	return b


## A bomb's blast on one monster: the spell's damage (ranks and hero level count) times `mult`, its element's effect.
func bomb_hit(e: Enemy, sp: Dictionary, mult: float) -> void:
	if not is_instance_valid(e) or not e.alive:
		return
	_hit(e, _spell_dmg(sp) * mult, String(sp.get("el", def.get("el", "neutre"))), sp)


## Détonateur: a bomb of each element lands among the monsters, then every bomb on the field goes off at once,
## stronger, and the bombs close to one another are joined by walls of fire that burn whatever crosses them.
func _detonate(sp: Dictionary) -> void:
	var mult := float(sp.get("mult", 1.8))
	var reach := maxf(attack_range(), 300.0) + 120.0
	var by_el := {}
	for s in def.get("spells", []):
		if String(s["type"]) == "bomb":
			by_el[String(s.get("el", "feu"))] = s
	var spot := _bomb_spot(reach, 0.5)
	if spot != Vector2.INF:
		var i := 0
		for el in by_el:
			var a := TAU * i / maxf(by_el.size(), 1.0) + 0.4
			throw_bomb(by_el[el], spot + Vector2(cos(a) * 70.0, sin(a) * 35.0))
			i += 1
	get_tree().create_timer(0.55, false).timeout.connect(func():
		if not is_instance_valid(self):
			return
		var live: Array = bombs.filter(func(x): return is_instance_valid(x) and not x.exploded)
		var link := float(sp.get("link", 320))
		for a in live.size():
			for b in range(a + 1, live.size()):
				if live[a].position.distance_to(live[b].position) <= link:
					_fire_wall(live[a].position, live[b].position, sp)
		var n := 0
		for bm in live:
			n += level.enemies_in_radius(bm.position, bm.radius).size()
			bm.explode(mult)
		bombs.clear()
		level.shake(9.0, 0.35)
		level.special_impact(position, special_color(), n))


## A wall of fire between two bombs: flames along the segment for a few seconds, burning the monsters on it.
func _fire_wall(a: Vector2, b: Vector2, sp: Dictionary) -> void:
	var dur := float(sp.get("wall_dur", 4.0))
	var burn := float(sp.get("wall_dot", 30.0)) * dmg_mult * (1.0 + 0.3 * (_rank(sp) - 1))
	var wall := Node2D.new()
	wall.position = a.lerp(b, 0.5)  # sorted with the units by its middle
	level.world.add_child(wall)
	var wa := a - wall.position
	var wb := b - wall.position
	var t0 := level.time
	var col := Color("ff8a2a")
	wall.draw.connect(func():
		var age := level.time - t0
		var fade := clampf(minf(age * 4.0, (dur - age) * 2.0), 0.0, 1.0)
		var n := int(wa.distance_to(wb) / 18.0) + 2
		wall.draw_line(wa, wb, Color(col, 0.35 * fade), 16.0, true)
		for i in n:
			var p := wa.lerp(wb, float(i) / float(n - 1))
			var h := 26.0 + 14.0 * sin(age * 11.0 + i * 1.3)
			wall.draw_colored_polygon(PackedVector2Array([p + Vector2(-9, 0), p + Vector2(0, -h), p + Vector2(9, 0)]), Color(1.0, 0.55 + 0.25 * sin(i + age * 7.0), 0.15, 0.8 * fade))
			wall.draw_colored_polygon(PackedVector2Array([p + Vector2(-4, 0), p + Vector2(0, -h * 0.55), p + Vector2(4, 0)]), Color(1.0, 0.95, 0.6, 0.9 * fade)))
	var st := {"tick": 0.0}  # a lambda captures by value: its state lives in a dictionary
	var tw := wall.create_tween()
	tw.tween_method(func(age: float):
		wall.queue_redraw()
		if age - float(st["tick"]) < 0.5:
			return
		st["tick"] = age
		for e: Enemy in level.enemies_in_radius(a.lerp(b, 0.5), a.distance_to(b) * 0.5 + 30.0):
			if Geometry2D.get_closest_point_to_segment(e.position, a, b).distance_to(e.position) <= 34.0:
				e.take_damage(burn * 0.5, "feu", self), 0.0, dur, dur)
	tw.tween_callback(wall.queue_free)


## A coloured tint for as long as a buff of the special spell lasts.
func _aura(col: Color, dur: float) -> void:
	sprite.set_tint(Color(col, 0.38))
	get_tree().create_timer(dur, false).timeout.connect(func():
		if is_instance_valid(self):
			sprite.set_tint(Color(1, 1, 1, 0)))


# ------------------------------------------------------------------ fall and comeback
func _fall() -> void:
	alive = false
	if engaged and is_instance_valid(engaged):
		engaged.on_blocker_lost()
	engaged = null
	marching = false
	fell.emit(self)
	_respawn_at = level.time + RESPAWN
	sprite.play("die_R")
	var tw := create_tween()
	tw.tween_property(self, "modulate:a", 0.25, 0.6)


func _respawn() -> void:
	_respawn_at = -1.0
	hp = max_hp
	alive = true
	position = rally
	modulate.a = 1.0
	Juice.drop_in(self, sprite, 90.0)
	Juice.ring(level.fx_layer, position, Color(1.0, 0.85, 0.35), 90.0)
	_bar.queue_redraw()


func _draw_bar() -> void:
	if not alive:
		return
	HealthPill.draw(_bar, Vector2(0, -_top() - 26.0), 76.0, hp / max_hp, hp / max_hp, true)


func respawn_left() -> float:
	return maxf(_respawn_at - level.time, 0.0) if not alive else 0.0
