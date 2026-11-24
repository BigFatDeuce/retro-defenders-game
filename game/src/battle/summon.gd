class_name Summon
extends Node2D
## A creature that blocks monsters on the road: Osamodas pets, Sadida dolls, Sram's Double, player Dopeuls.

signal fell(summon: Summon)

const AGGRO := 120.0
const MOVE_SPEED := 150.0

var level: Level
var owner_tower: Node = null
var id := ""
var def: Dictionary
var hp := 1.0
var max_hp := 1.0
var shield := 0.0
var _shield_until := 0.0
var alive := true
var rally := Vector2.ZERO  ## where it waits
var engaged: Enemy = null
var lifetime := -1.0  ## temporary summons (Dopeuls) vanish after this many seconds
var dmg_mult := 1.0
var _buff_until := 0.0
var _buff_pct := 0.0
var _slow_until := 0.0
var _poison: Array = [0.0, 0.0]
var _attack_cd := 0.0
var _last_hit := -99.0
const REGEN_IDLE := 0.03    ## share of max HP per second, 3 s after the last blow
const REGEN_COMBAT := 0.008 ## share of max HP per second while fighting
var combat_regen := REGEN_COMBAT  ## heroes have none: they must be able to fall (EX-193)
var sprite: FlashSprite
var _bar: Node2D


func setup(p_level: Level, summon_id: String, p_owner: Node, p_rally: Vector2, hp_mult := 1.0) -> void:
	level = p_level
	id = summon_id
	# a hero reads its hero sheet even when a summon has the same id (the Bouftou)
	def = DB.heroes.get(summon_id, {}) if has_method("setup_hero") else DB.summons.get(summon_id, {})
	owner_tower = p_owner
	var ib: Dictionary = p_owner.item_bonus if p_owner is Tower else {}
	max_hp = float(def["hp"]) * hp_mult * (1.0 + float(ib.get("summon_hp_pct", 0)) / 100.0)
	_item_regen = float(ib.get("summon_regen", 0))
	_item_res = float(ib.get("summon_res", 0))
	_item_reflect = float(ib.get("reflect_pct", 0))
	max_hp += level.dofus("hp_flat")  # Dofus Émeraude, Dofawa (EX-319)
	hp = max_hp
	rally = p_rally
	sprite = FlashSprite.new()
	sprite.set_atlas(look_atlas())
	sprite.enable_effects()
	add_child(sprite)
	_bar = Node2D.new()
	_bar.z_index = 5
	_bar.draw.connect(_draw_bar)
	add_child(_bar)
	sprite.play("static_R")
	if def.has("dofus_spell"):
		level.play_spell(level.catalog_entry(int(def["dofus_spell"])), position, null, position, Callable())
	Audio.event("summon")
	Juice.drop_in(self, sprite, 40.0)
	Juice.ring(level.fx_layer, position, Color(0.75, 1.0, 0.75, 0.7), 55.0, 0.35, 3.0)


## Its sprites: the creature's own, except the Sram's Double, dressed like the tower that summons it — hat,
## cape and colours of the tower's current level (EX-256; atlas monsters/double_<outfit>, build step "doubles").
func look_atlas() -> Atlas:
	if id == "double" and owner_tower is Tower and is_instance_valid(owner_tower):
		var name := "double_%s" % String((owner_tower as Tower).ldef.get("outfit", ""))
		if FileAccess.file_exists("%smonsters%s/%s.json" % [DB.GEN, DB.sprite_set, name]):
			return DB.atlas("monsters" + DB.sprite_set, name)
	return DB.monster_atlas(int(def["gfx"]))


## The tower changed level: the Double changes clothes with it.
func refresh_look() -> void:
	if sprite and alive:
		sprite.swap_atlas(look_atlas())


var _item_regen := 0.0    ## flat HP/s (owner tower's item: Soins)
var _item_res := 0.0      ## % damage reduction (item resistances)
var _item_reflect := 0.0  ## % of damage sent back (item: Renvoi)


func _regen(delta: float) -> void:
	if not alive or hp >= max_hp:
		return
	hp = minf(max_hp, hp + _item_regen * delta)
	var idle := level.time - _last_hit > 3.0
	hp = minf(max_hp, hp + max_hp * (REGEN_IDLE if idle else combat_regen) * delta)
	_bar.queue_redraw()


func _physics_process(delta: float) -> void:
	_regen(delta)
	if not alive:
		return
	var now: float = level.time
	if lifetime > 0.0:
		lifetime -= delta
		if lifetime <= 0.0:
			_vanish()
			return
	if _poison[1] > now:
		take_hit(_poison[0] * delta, null, [], false)
		if not alive:
			return
	if engaged != null and (not is_instance_valid(engaged) or not engaged.alive):
		engaged = null
	if engaged == null:
		_find_target()
	var mv := MOVE_SPEED * (0.5 if _slow_until > now else 1.0) * (1.0 + level.dofus("speed_pct") / 100.0) * delta
	if engaged != null:
		var spot := engaged.position + Vector2(36.0 if position.x >= engaged.position.x else -36.0, 4.0)
		if def.has("ranged"):
			spot = position if position.distance_to(engaged.position) <= float(def["ranged"]) else engaged.position
		if position.distance_to(spot) > 6.0:
			_walk_to(spot, mv)
		else:
			_attack(delta, now)
	elif position.distance_to(rally) > 4.0:
		_walk_to(rally, mv)
	elif not sprite.playing or sprite.anim.begins_with("walk"):
		sprite.play("static_R", false)


func _walk_to(target: Vector2, step: float) -> void:
	var v := target - position
	position += v.limit_length(step)
	sprite.play_facing("walk", v, false)


func _find_target() -> void:
	var best: Enemy = null
	var best_d := AGGRO
	for e: Enemy in level.enemies_in_radius(rally, AGGRO + 40.0):
		if e.flying and not def.has("ranged"):
			continue
		if e.blocked_by != null and is_instance_valid(e.blocked_by) and e.blocked_by != self:
			continue
		if not def.has("ranged") and not e.flying and not e.can_be_blocked():
			continue  # a boss charging through (EX-288)
		var d := e.position.distance_to(rally)
		if d < best_d:
			best_d = d
			best = e
	if best != null:
		engaged = best
		if not best.flying:
			best.blocked_by = self


func _attack(delta: float, now: float) -> void:
	sprite.flip_h = engaged.position.x < position.x
	_attack_cd -= delta * (0.6 if _slow_until > now else 1.0)
	if _attack_cd > 0.0 or float(def.get("rate", 1.0)) <= 0.0:
		if not sprite.playing:
			sprite.play("static_R", false)
		return
	_attack_cd = 1.0 / (float(def["rate"]) * (1.0 + level.dofus("rate_pct") / 100.0))
	sprite.play_facing("anim0", engaged.position - position, true, 0.0)
	var mult := dmg_mult * (1.0 + (_buff_pct / 100.0 if _buff_until > now else 0.0)) * level.dofus_dmg_k()
	var dmg := Combat.roll(def["dmg"]) * mult
	engaged.take_damage(dmg, String(def.get("el", "neutre")), self)


func take_hit(amount: float, attacker: Node, effects: Array, show := true) -> void:
	_last_hit = level.time
	if not alive:
		return
	var now: float = level.time
	var dmg := Combat.resolve(amount, "neutre", def.get("res", [0, 0, 0, 0, 0]), {}) * (1.0 - minf(_item_res, 60.0) / 100.0)
	dmg *= 1.0 + level.dofus("taken_pct") / 100.0  # Dofus Tacheté's drawback (EX-319)
	if _item_reflect > 0.0 and attacker is Enemy and is_instance_valid(attacker) and attacker.alive:
		attacker.take_damage(dmg * _item_reflect / 100.0, "neutre", self)
	if shield > 0.0 and _shield_until > now:
		var absorbed := minf(shield, dmg)
		shield -= absorbed
		dmg -= absorbed
	hp -= dmg
	sprite.flash = 0.7
	if show and dmg >= 1.0:
		level.damage_text(position + Vector2(0, -70), dmg, "neutre")
	if def.has("thorns") and attacker is Enemy:
		(attacker as Enemy).take_damage(float(def["thorns"]), "terre", self, false)
	for e in effects:
		match String(e.get("type", "")):
			"slow_blocker":
				_slow_until = now + float(e["dur"])
			"poison_blocker":
				_poison = [float(e["dps"]), now + float(e["dur"])]
	_bar.queue_redraw()
	if hp <= 0.0:
		_fall()


func heal(amount: float) -> void:
	if alive:
		hp = minf(max_hp, hp + amount)
		_bar.queue_redraw()


func add_shield(amount: float, dur: float) -> void:
	shield = maxf(shield, amount)
	_shield_until = level.time + dur
	_bar.queue_redraw()


func buff_damage(pct: float, dur: float) -> void:
	_buff_pct = pct
	_buff_until = level.time + dur


func release(enemy: Enemy) -> void:
	if engaged == enemy:
		engaged = null


func _fall() -> void:
	alive = false
	if engaged and is_instance_valid(engaged):
		engaged.on_blocker_lost()
	engaged = null
	fell.emit(self)
	if not sprite.play("die_R"):
		_vanish()
		return
	sprite.finished.connect(func(_a): _vanish(), CONNECT_ONE_SHOT)


func _vanish() -> void:
	alive = false
	if engaged and is_instance_valid(engaged):
		engaged.on_blocker_lost()
	var tw := create_tween()
	tw.tween_property(self, "modulate:a", 0.0, 0.4)
	tw.tween_callback(queue_free)


func _draw_bar() -> void:
	if not alive or hp >= max_hp and shield <= 0.0:
		return
	HealthPill.draw(_bar, Vector2(0, -104), 44.0, hp / max_hp, hp / max_hp, true)
	if shield > 0.0 and _shield_until > level.time:
		HealthPill.draw(_bar, Vector2(0, -112), 44.0, shield / max_hp, 0.0, false, Color("8fc8ff"))
