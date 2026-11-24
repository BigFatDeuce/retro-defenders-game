class_name Enemy
extends Node2D
## A monster walking a route. Uses its original Dofus sprite and its client resistances.

signal died(enemy: Enemy, killer: Node)
signal leaked(enemy: Enemy)

var level: Level
var id := ""
var def: Dictionary
var path: PathLine
var offset := 0.0  ## distance travelled along the route
var lane := 0.0
var hp := 1.0
var max_hp := 1.0
var res: Array = [0, 0, 0, 0, 0]
var base_speed := 60.0
var flying := false
var _burrow_until := 0.0  ## underground: cannot be hit, moves on faster (fouisseurs)


## Untargetable while burrowed (enemies_in_radius skips it).
func hidden() -> bool:
	return _burrow_until > _now()
var is_boss := false
var alive := true
var blocked_by: Node = null  ## Summon holding this monster

var sprite: FlashSprite
var _hp_bar: Node2D

# statuses
var _slows: Array = []      ## [pct, until]
var _dots: Array = []       ## [dmg_per_s, element, until, source]
var _vuln: Dictionary = {}  ## element -> [pct, until]
var _stun_until := 0.0
var _ap_delay_until := 0.0
var _weaken: Array = [0.0, 0.0]
var _carapace_until := 0.0
var _carapace_pct := 0.0
var _attack_cd := 0.0
var _held := 0.0          ## seconds a boss has been held (decays while it walks)
var _charge_until := -1.0 ## a boss that broke through cannot be blocked until then
var _ability_cd: Dictionary = {}
var _dot_tick := 0.0
var _state_fx: Dictionary = {}  ## state -> FlashSprite looping on the monster (EX-385)
static var _state_fx_live := 0  ## state clips playing on the whole battlefield, capped
var _facing := "R"
var _flip := false
var _time := 0.0
var _hit_cd := 0.0
var hp_scale := 1.0  ## health multiplier it was spawned with; the monsters it summons or splits into inherit it


func setup(p_level: Level, monster_id: String, p_path: PathLine, hp_mult := 1.0) -> void:
	level = p_level
	id = monster_id
	def = DB.monsters[monster_id]
	path = p_path
	hp_scale = hp_mult
	max_hp = float(def["hp"]) * hp_mult
	hp = max_hp
	res = def.get("res", [0, 0, 0, 0, 0])
	base_speed = float(def.get("speed", 66)) * p_level.speed_mult
	flying = bool(def.get("flying", false))

	is_boss = bool(def.get("boss", false))
	lane = randf_range(-0.8, 0.8)
	for ab in def.get("abilities", []):
		_ability_cd[ab["type"]] = float(ab.get("every", 10)) * randf_range(0.6, 1.0)
	sprite = FlashSprite.new()
	sprite.set_atlas(DB.monster_atlas(int(def["gfx"])))
	sprite.enable_effects()
	sprite.scale = Vector2.ONE * float(def.get("scale", 1.0))
	add_child(sprite)
	if flying:
		_setup_flying()
	_hp_bar = Node2D.new()
	_hp_bar.draw.connect(_draw_hp)
	_hp_bar.z_index = 5
	add_child(_hp_bar)
	position = path.lane_point(0.0, lane)
	_play_walk()
	Save.mark_seen("monsters", id)


var _knock: Dictionary = {}  ## running knockback: from, to, t, dur, height, spin, on_land


## Moves the monster back along its path over `dur` instead of teleporting it:
##   default  short hop backwards            lift  raised high then set down (Karcham)
##   flight   thrown in an arc, spinning like the client's thrown-body clip (Chamrak)
func knockback(to_offset: float, e: Dictionary) -> void:
	if e.has("carry") and e.get("carrier") != null and is_instance_valid(e["carrier"]):
		_carry(to_offset, e)
		return
	var style: Dictionary = e.get("flight", e.get("lift", {}))
	_knock = {"from": offset, "to": to_offset, "t": 0.0,
		"dur": maxf(float(style.get("dur", 0.28)), 0.05), "height": float(style.get("height", 26.0)),
		"spin": float(style.get("spin", 0.0)), "land": e.get("land_entry", {})}


## Karcham: lifted onto the carrier's hands (where the client attaches the carried creature,
## 105 layout px above its feet), held, then put back on the path further behind.
func _carry(to_offset: float, e: Dictionary) -> void:
	var c: Dictionary = e["carry"]
	var carrier: Node2D = e["carrier"]
	var head := carrier.position + Vector2(0, -float(c.get("height", 105)))
	var hold := float(c.get("hold", 0.6))
	_knock = {"from": offset, "to": offset, "t": 0.0, "dur": 9999.0, "height": 0.0, "spin": 0.0, "land": {}}
	var start := position
	var tw := create_tween()
	z_index = 10  # drawn over the carrier, like the client's carried sprite
	tw.tween_method(func(u: float):
		position = start.lerp(head, u) + Vector2(0, -sin(u * PI) * 40.0), 0.0, 1.0, 0.18)
	tw.tween_interval(hold)
	var back := path.lane_point(to_offset, lane)
	tw.tween_method(func(u: float):
		position = head.lerp(back, u) + Vector2(0, -sin(u * PI) * 60.0)
		offset = to_offset, 0.0, 1.0, 0.28)
	tw.tween_callback(func():
		z_index = 0
		offset = to_offset
		position = back
		_knock = {}
		Audio.event("knock_land"))


func _tick_knockback(delta: float) -> bool:
	if _knock.is_empty():
		return false
	if float(_knock["dur"]) > 9000.0:
		return true  # carried: the tween moves us
	_knock["t"] += delta
	var u := clampf(float(_knock["t"]) / float(_knock["dur"]), 0.0, 1.0)
	var eased := 1.0 - pow(1.0 - u, 2.0)
	offset = lerpf(float(_knock["from"]), float(_knock["to"]), eased)
	position = path.lane_point(offset, lane)
	sprite.position.y = -float(_knock["height"]) * 4.0 * u * (1.0 - u)
	sprite.rotation = deg_to_rad(float(_knock["spin"]) * 60.0 * float(_knock["t"])) * (-1.0 if sprite.flip_h else 1.0)
	if u >= 1.0:
		sprite.position.y = 0.0
		sprite.rotation = 0.0
		var land: Dictionary = _knock["land"]
		_knock = {}
		if not land.is_empty():
			SpellVisual.play_part(level.fx_layer, land, "shoot", position)
		Audio.event("knock_land")
	return true


func _now() -> float:
	return level.time


# ------------------------------------------------------------------ movement
var _haste_until := 0.0
var _haste_pct := 0.0


## After leaking: walks on to the end of the road (off screen), fading, then frees itself.
func _walk_out() -> void:
	var speed := base_speed
	var tw := create_tween()
	var start := offset
	var dist := maxf(path.length - start, 1.0)
	tw.tween_method(func(v: float):
		position = path.lane_point(v, lane), start, path.length, dist / maxf(speed, 1.0))
	tw.parallel().tween_property(self, "modulate:a", 0.0, dist / maxf(speed, 1.0)).set_delay(dist / maxf(speed, 1.0) * 0.5)
	tw.tween_callback(queue_free)


## How high the body is drawn above the monster's ground point: a flier's flying height, else 0. Spell visuals
## aim there (EX-362).
func body_lift() -> float:
	return FLY_HEIGHT if flying else 0.0


const FLY_HEIGHT := 46.0

## Fliers hover above the road with their shadow on the ground (and ignore the summons).
func _setup_flying() -> void:
	sprite.position.y -= FLY_HEIGHT
	var shadow := Node2D.new()
	shadow.z_index = -1
	shadow.draw.connect(func():
		shadow.draw_set_transform(Vector2.ZERO, 0.0, Vector2(1.0, 0.45))
		shadow.draw_circle(Vector2.ZERO, 24.0, Color(0, 0, 0, 0.28))
		shadow.draw_set_transform(Vector2.ZERO))
	add_child(shadow)
	move_child(shadow, 0)


## Group modifiers of a generated wave (Ultimate mode, EX-236): elite affixes, boss variants, wave twists.
## They only reuse what monsters already do: more health, pace, resistances, size, and abilities of the
## existing kinds added to this monster's own list. {hp, speed, res, scale, lives, bounty, abilities, names,
## colors, elite, boss_variant}
var elite := false
var bounty_mult := 1.0


func apply_mods(mods: Dictionary) -> void:
	if mods.is_empty():
		return
	def = def.duplicate(true)  # this monster's own copy: the bestiary entry is never changed
	var k := float(mods.get("hp", 1.0))
	max_hp *= k
	hp = max_hp
	# hp_scale is left alone: what it summons or splits into follows the wave's level, not this monster's own bonus
	base_speed *= float(mods.get("speed", 1.0))
	bounty_mult = float(mods.get("bounty", 1.0))
	if int(mods.get("res", 0)) != 0:
		res = res.duplicate()
		for i in res.size():
			res[i] = mini(int(res[i]) + int(mods["res"]), Combat.RES_MAX)
	if int(mods.get("lives", 0)) != 0:
		def["lives"] = int(def.get("lives", 1)) + int(mods["lives"])
	var sc := float(mods.get("scale", 1.0)) * (1.1 if mods.get("elite", false) else 1.0)
	if sc != 1.0:
		sprite.scale *= sc
		def["scale"] = float(def.get("scale", 1.0)) * sc
	for ab in mods.get("abilities", []):
		def["abilities"] = def.get("abilities", []) + [ab]
		_ability_cd[String(ab["type"])] = float(ab.get("every", 10)) * randf_range(0.6, 1.0)
	var names: Array = mods.get("names", [])
	if mods.get("boss_variant", false) and not names.is_empty():
		def["display_name"] = "%s — %s" % [def["name"], " · ".join(PackedStringArray(names))]
	if mods.get("elite", false):
		elite = true
		_elite_look(mods.get("colors", []))


## An elite: a thin coloured ring under it and one small diamond per affix over its head, in the affix colour.
func _elite_look(colors: Array) -> void:
	var col := Color(String(colors[0])) if not colors.is_empty() else Color("ffd34a")
	var aura := Node2D.new()
	aura.z_index = -1
	aura.draw.connect(func():
		var t: float = Time.get_ticks_msec() / 1000.0
		aura.draw_set_transform(Vector2.ZERO, 0.0, Vector2(1.0, 0.45))
		aura.draw_circle(Vector2.ZERO, 38.0, Color(col.r, col.g, col.b, 0.12 + 0.05 * sin(t * 3.0)))
		aura.draw_arc(Vector2.ZERO, 38.0, 0.0, TAU, 40, Color(col.r, col.g, col.b, 0.75), 2.5, true)
		aura.draw_set_transform(Vector2.ZERO))
	add_child(aura)
	move_child(aura, 0)
	var tw := aura.create_tween().set_loops()
	tw.tween_callback(aura.queue_redraw).set_delay(0.06)
	var marks := Node2D.new()
	marks.z_index = 6
	marks.position = Vector2(0, -_head_height() - 30.0)
	marks.draw.connect(func():
		var n := colors.size()
		for i in n:
			var c := Vector2((float(i) - float(n - 1) * 0.5) * 20.0, 0.0)
			var pts := PackedVector2Array([c + Vector2(0, -9), c + Vector2(8, 0), c + Vector2(0, 9), c + Vector2(-8, 0)])
			marks.draw_colored_polygon(pts, Color(0.12, 0.08, 0.04, 0.9))
			var inner := PackedVector2Array([c + Vector2(0, -6), c + Vector2(5, 0), c + Vector2(0, 6), c + Vector2(-5, 0)])
			marks.draw_colored_polygon(inner, Color(String(colors[i]))))
	add_child(marks)


## Mini-boss carrying an item: tougher, bigger, a golden aura and a chest icon over its head.
var carrier := false


func make_carrier() -> void:
	carrier = true
	max_hp *= 1.8
	hp = max_hp
	sprite.scale *= 1.25
	var aura := Node2D.new()
	aura.z_index = -1
	aura.set_meta("t", 0.0)
	aura.draw.connect(func():
		var t: float = Time.get_ticks_msec() / 1000.0
		aura.draw_set_transform(Vector2.ZERO, 0.0, Vector2(1.0, 0.45))
		aura.draw_circle(Vector2.ZERO, 46.0, Color(1.0, 0.8, 0.25, 0.22 + 0.08 * sin(t * 4.0)))
		aura.draw_arc(Vector2.ZERO, 46.0, 0.0, TAU, 48, Color(1.0, 0.85, 0.35, 0.8), 3.0, true)
		aura.draw_set_transform(Vector2.ZERO))
	add_child(aura)
	move_child(aura, 0)
	var tw := aura.create_tween().set_loops()
	tw.tween_callback(aura.queue_redraw).set_delay(0.05)
	var chest := Label.new()
	chest.text = "✦"
	chest.add_theme_font_size_override("font_size", 34)
	chest.add_theme_color_override("font_color", Color("ffd34a"))
	chest.add_theme_constant_override("outline_size", 8)
	chest.add_theme_color_override("font_outline_color", Color(0.3, 0.15, 0.0))
	chest.position = Vector2(-12, -_head_height() - 64)
	add_child(chest)


func speed_mult() -> float:
	var m := 1.0
	var now := _now()
	for s in _slows:
		if s[1] > now:
			m = minf(m, 1.0 - float(s[0]) / 100.0)
	if _haste_until > now:
		m *= 1.0 + _haste_pct / 100.0
	return maxf(m, 0.15)


## Fureur du Bouftou: temporary speed boost (red tint while it lasts).
func haste(pct: float, dur: float) -> void:
	_haste_pct = maxf(pct, _haste_pct if _haste_until > _now() else 0.0)
	_haste_until = _now() + dur
	sprite.set_tint(Color(1.0, 0.25, 0.15, 0.3))
	get_tree().create_timer(dur, false).timeout.connect(func():
		if is_instance_valid(self) and _haste_until <= _now() + 0.01:
			sprite.set_tint(Color(1, 1, 1, 0)))


func _physics_process(delta: float) -> void:
	if not alive:
		return
	_time += delta
	var now := _now()
	_tick_statuses(delta, now)
	if not alive:
		return
	_tick_abilities(delta, now)
	if _tick_knockback(delta):
		return
	if now < _stun_until:
		return
	if blocked_by != null and is_instance_valid(blocked_by) and blocked_by.alive:
		if is_boss:
			_held += delta
			if _held >= Combat.BOSS_HOLD:
				_break_through(now)
				return
		_fight(delta)
		return
	blocked_by = null
	_held = maxf(0.0, _held - delta * 0.5)
	var prev := position
	offset += base_speed * speed_mult() * delta * (2.4 if hidden() else 1.0)
	if offset >= minf(path.exit_offset, path.length):
		# out of the battlefield: the life is lost, then the monster keeps walking off screen
		alive = false
		_hp_bar.visible = false
		leaked.emit(self)
		_walk_out()
		return
	position = path.lane_point(offset, lane)
	_update_facing(position - prev)


func _update_facing(v: Vector2) -> void:
	if v.length_squared() < 0.0001:
		return
	# _facing: drawing to use (R = south-east, L = north-west); _flip: moving west
	var facing := FlashSprite.facing_suffix(v)
	var flip := v.x < 0.0
	if facing != _facing or flip != _flip:
		_facing = facing
		_flip = flip
		_play_walk()


func _play_walk() -> void:
	var v := Vector2(-1.0 if _flip else 1.0, -1.0 if _facing == "L" else 1.0)
	if not sprite.play_facing("walk", v, false):
		sprite.flip_h = _flip
		sprite.play("static_R", false)


## Position after `seconds` if the monster keeps walking (used to aim clips that land later).
func predict_position(seconds: float) -> Vector2:
	if not alive or path == null or (blocked_by != null and is_instance_valid(blocked_by)) or _now() < _stun_until:
		return position
	return path.lane_point(minf(offset + base_speed * speed_mult() * seconds, path.length), lane)


func path_progress() -> float:
	return offset / maxf(path.length, 1.0)


# ------------------------------------------------------------------ combat
func _fight(delta: float) -> void:
	_attack_cd -= delta
	var target: Node = blocked_by
	var v: Vector2 = target.position - position
	if _attack_cd <= 0.0:
		var atk: Dictionary = def.get("attack", {"dmg": [3.8, 7.6], "rate": 0.7})
		_attack_cd = 1.0 / maxf(float(atk.get("rate", 0.7)), 0.1)
		if not sprite.play_facing("anim0", v, true, 0.0):
			sprite.flip_h = v.x < 0.0
			sprite.play("static_R")
		var dmg := Combat.roll(atk["dmg"]) * (1.0 - weaken_pct()) 			* pow(maxf(hp_scale, 0.1), Combat.MONSTER_DMG_HP_EXP)
		target.take_hit(dmg, self, atk.get("effects", []))
		if is_boss:
			# a boss's blow sweeps every blocker around it: a crowd of summons no longer holds it (EX-288)
			var others: Array = level.summons.duplicate()
			if level.hero and not others.has(level.hero):
				others.append(level.hero)
			for o in others:
				if o != target and is_instance_valid(o) and o.alive and o.position.distance_to(position) < Combat.BOSS_CLEAVE:
					o.take_hit(dmg * 0.6, self, [])
		Audio.sfx(Audio.short(_sound_name("Anim0")), -6.0, "World", "attak_m")
	elif not sprite.playing:
		sprite.play("static_R", false)


## A boss held too long shoves its blocker aside and charges on, unblockable for a moment (EX-288).
func _break_through(now: float) -> void:
	_held = 0.0
	_charge_until = now + Combat.BOSS_CHARGE
	if blocked_by and is_instance_valid(blocked_by):
		blocked_by.release(self)
	blocked_by = null
	Juice.ring(level.fx_layer, position, Color(1.0, 0.35, 0.2, 0.9), 120.0, 0.45)
	haste(40.0, Combat.BOSS_CHARGE)
	_play_walk()


## Summons and the hero may hold this monster (not a boss in its charge).
func can_be_blocked() -> bool:
	return _charge_until <= _now()


func weaken_pct() -> float:
	return float(_weaken[0]) / 100.0 if _weaken[1] > _now() else 0.0


func on_blocker_lost() -> void:
	blocked_by = null
	_play_walk()


func take_damage(amount: float, element: String, source: Node = null, show := true) -> float:
	if not alive:
		return 0.0
	var vuln := {}
	var now := _now()
	for el in _vuln:
		if _vuln[el][1] > now:
			vuln[el] = _vuln[el][0]
	var dmg := Combat.resolve(amount, element, res, vuln) / level.monster_res_mult
	if now < _carapace_until:
		dmg *= 1.0 - _carapace_pct / 100.0
	level.record_hit(source, minf(dmg, maxf(hp, 0.0)), hp - dmg <= 0.0)  # the end-of-battle report (EX-365)
	hp -= dmg
	_play_hit()
	if is_boss and source is Tower:
		var k: String = (source as Tower).class_key
		level.debug_boss_dmg[k] = float(level.debug_boss_dmg.get(k, 0.0)) + dmg
	sprite.flash = 0.8
	if show:
		level.damage_text(position + Vector2(randf_range(-14, 14), -_head_height()), dmg, element)
	if hp <= 0.0:
		_die(source)
	return dmg


## Original "hit" animation of the monster when a spell lands (it resumes walking afterwards).
func _play_hit() -> void:
	if not alive or sprite.anim.begins_with("hit") or sprite.anim.begins_with("anim0") or _hit_cd > _time:
		return
	_hit_cd = _time + 0.6
	if sprite.play("hit_R"):
		sprite.flip_h = _flip
		sprite.finished.connect(func(_a): if alive: _play_walk(), CONNECT_ONE_SHOT)


const MAX_HEALS := 3  ## a monster (not a boss) is healed at most 3 times: the Calanques sponges dragged on (EX-213)
var _heals := 0


func heal(amount: float) -> void:
	if alive:
		if not is_boss:
			if _heals >= MAX_HEALS or hp >= max_hp:
				return
			_heals += 1
		hp = minf(max_hp, hp + amount)
		level.damage_text(position + Vector2(0, -_head_height()), amount, "heal")


func apply_effects(effects: Array, source: Node, element := "neutre", dealt := 0.0) -> void:
	var now := _now()
	for e in effects:
		match String(e.get("type", "")):
			"slow":
				if randf() >= Combat.resist_chance(float(def.get("dodge_mp", 0))):
					_slows.append([float(e["pct"]), now + float(e["dur"])])
					sprite.set_tint(Color(0.55, 0.75, 1.0, 0.25))
			"dot":
				_dots.append([float(e["dmg"]), element, now + float(e["dur"]), source])
			"vuln":
				var el := String(e.get("el", "all"))
				if el == "auto":
					el = Combat.best_resist_element(res)
				_vuln[el] = [float(e["pct"]), now + float(e["dur"])]
			"stun":
				var dur := float(e["dur"]) * (0.35 if is_boss else 1.0)
				_stun_until = maxf(_stun_until, now + dur)
			"ap_delay":
				if randf() >= Combat.resist_chance(float(def.get("dodge_ap", 0))):
					_ap_delay_until = maxf(_ap_delay_until, now + float(e["dur"]))
			"weaken":
				_weaken = [float(e["pct"]), now + float(e["dur"])]
			"push":
				if not is_boss:
					knockback(maxf(0.0, offset - float(e["dist"])), e)
			"lifesteal":
				if source and source.has_method("on_lifesteal"):
					source.on_lifesteal(dealt * float(e["pct"]) / 100.0)
	_update_state_fx(now)


func _tick_statuses(delta: float, now: float) -> void:
	_dot_tick += delta
	if _dot_tick >= 0.5:
		var dt := _dot_tick
		_dot_tick = 0.0
		var keep: Array = []
		for d in _dots:
			if d[2] > now:
				keep.append(d)
				take_damage(float(d[0]) * dt, String(d[1]), d[3], false)
				if not alive:
					return
		_dots = keep
		var slowed := false
		for s in _slows:
			if s[1] > now:
				slowed = true
		if not slowed:
			_slows.clear()
			sprite.set_tint(Color(0.45, 0.85, 0.3, 0.22) if not _dots.is_empty() else Color(1, 1, 1, 0))
		elif not _dots.is_empty():
			sprite.set_tint(Color(0.45, 0.85, 0.3, 0.22))
		_update_state_fx(now)


## The states a monster is under, each shown by a clip of the Dofus Retro client looping on it while it lasts
## (EX-385): Xélor's Ralentissement turning at its feet when slowed, the flames of the Flamme (a fire creature of the client, data/fx.json) when it burns (a Fire
## damage over time), the Sadida's Poisoned Wind when it is poisoned (any other element), the Féca's Aveuglement
## over its head when stunned, the Pandawa's Souillure when it is made vulnerable or weakened. The clips are drawn
## smaller and lighter than the spells, at the monster's size; left out in low quality and past STATE_FX_MAX.
const STATE_FX := {
	"slow": {"atlas": "spell_503", "at": "feet", "scale": 0.42, "alpha": 0.75, "behind": true},
	"burn": {"atlas": "etat_brulure", "at": "feet", "scale": 0.36, "alpha": 0.95},
	"poison": {"atlas": "spell_1011", "at": "body", "scale": 0.6, "alpha": 1.0, "tint": "7dff52"},
	"stun": {"atlas": "feca_aveuglement", "at": "head", "scale": 0.55, "alpha": 1.0},
	"vuln": {"atlas": "spell_1212", "at": "feet", "scale": 0.4, "alpha": 0.7, "behind": true},
}
const STATE_FX_MAX := 48


func _states(now: float) -> Dictionary:
	var on := {}
	for s in _slows:
		if s[1] > now:
			on["slow"] = true
	for d in _dots:
		if d[2] > now:
			on["burn" if String(d[1]) == "feu" else "poison"] = true
	if now < _stun_until:
		on["stun"] = true
	for el in _vuln:
		if _vuln[el][1] > now:
			on["vuln"] = true
	if _weaken[1] > now and float(_weaken[0]) > 0.0:
		on["vuln"] = true
	return on


func _update_state_fx(now: float) -> void:
	var on := _states(now) if alive else {}
	for k in _state_fx.keys():
		if not on.has(k):
			_drop_state_fx(k)
	if not Settings.fx(1):
		return
	for k in on:
		if _state_fx.has(k) or _state_fx_live >= STATE_FX_MAX:
			continue
		var spec: Dictionary = STATE_FX[k]
		var at := DB.fx_atlas(String(spec["atlas"]))
		if at == null or not at.has("play"):
			continue
		var s := FlashSprite.new()
		s.set_atlas(at)
		var size := clampf(float(def.get("scale", 1.0)) * (1.4 if is_boss else 1.0), 0.7, 1.8)
		s.scale = Vector2.ONE * float(spec["scale"]) * size
		s.modulate = Color(String(spec.get("tint", "ffffff")))
		s.modulate.a = float(spec["alpha"])
		var h := _head_height()
		match String(spec["at"]):
			"body":
				s.position = Vector2(0, -h * 0.45)
			"head":
				s.position = Vector2(0, -h * 0.9)
		if spec.get("behind", false):
			s.z_index = -1
			s.show_behind_parent = true
		add_child(s)
		s.play("play", true, true)
		_state_fx[k] = s
		_state_fx_live += 1


## Freed without dying (it reached the goal, the battle was left): its clips leave the count with it.
func _exit_tree() -> void:
	for k in _state_fx:
		if is_instance_valid(_state_fx[k]):
			_state_fx_live -= 1
	_state_fx.clear()


func _drop_state_fx(k: String) -> void:
	var s: Node = _state_fx.get(k)
	_state_fx.erase(k)
	if is_instance_valid(s):
		_state_fx_live -= 1
		var tw := s.create_tween()
		tw.tween_property(s, "modulate:a", 0.0, 0.25)
		tw.tween_callback(s.queue_free)


func _die(killer: Node) -> void:
	alive = false
	_update_state_fx(0.0)
	for ab in def.get("abilities", []):
		if String(ab["type"]) == "split":
			# splits when it dies: smaller monsters carry on from here
			for i in int(ab.get("count", 2)):
				level.spawn_enemy.call_deferred(String(ab["creature"]), path, maxf(0.0, offset - i * 20.0), hp_scale)
			Juice.ring(level.fx_layer, position, Color(1.0, 0.9, 0.6), 70.0)
	if blocked_by and is_instance_valid(blocked_by):
		blocked_by.release(self)
	_hp_bar.visible = false
	died.emit(self, killer)
	Audio.death(_sound_name("Die"))
	set_physics_process(false)
	if sprite.play("die_R"):
		sprite.flip_h = _flip
		sprite.finished.connect(func(_a): _fade_out(), CONNECT_ONE_SHOT)
	else:
		_fade_out()


func _fade_out() -> void:
	var tw := create_tween()
	tw.tween_property(self, "modulate:a", 0.0, 0.5)
	tw.tween_callback(queue_free)


func _sound_name(suffix: String) -> String:
	# effects.swf names monster sounds "<Monstre>_Anim0|Hit|Die" (spaces -> underscores, no accents)
	var n := String(def["name"]).replace(" ", "_").replace("'", "_")
	return n + "_" + suffix


func _head_height() -> float:
	return 91.0 * float(def.get("scale", 1.0)) * (1.6 if is_boss else 1.0) + (46.0 if flying else 0.0)  # sprites are drawn 1.3x


# ------------------------------------------------------------------ abilities (Dofus spells)
func _tick_abilities(delta: float, now: float) -> void:
	if now < _ap_delay_until:
		return  # AP removed: the monster cannot cast
	for ab in def.get("abilities", []):
		var t := String(ab["type"])
		_ability_cd[t] = float(_ability_cd.get(t, 0.0)) - delta
		if _ability_cd[t] > 0.0:
			continue
		_ability_cd[t] = float(ab.get("every", 10))
		match t:
			"heal_allies":
				for e: Enemy in level.enemies_in_radius(position, float(ab.get("radius", 200))):
					if e != self:  # Soin Feuillu heals the boss's allies, not the boss itself
						e.heal(e.max_hp * float(ab.get("heal_pct", 10)) / 100.0)
				if ab.has("self_pct"):  # Guérison Bouftou also mends the king a little
					heal(max_hp * float(ab["self_pct"]) / 100.0)
				_ability_visual(ab)
				_cast_anim()
			"summon":
				for i in int(ab.get("count", 1)):
					level.spawn_enemy(String(ab["creature"]), path, maxf(0.0, offset - 30.0 - i * 25.0), hp_scale)
				_ability_visual(ab)
				_cast_anim()
			"carapace":
				_ability_visual(ab)
				_carapace_until = now + float(ab.get("dur", 3))
				_carapace_pct = float(ab.get("reduce_pct", 50))
				sprite.set_tint(Color(1.0, 0.8, 0.3, 0.35))
				get_tree().create_timer(float(ab.get("dur", 3)), false).timeout.connect(
					func(): if is_instance_valid(self): sprite.set_tint(Color(1, 1, 1, 0)))
			"fury":
				# Fureur du Bouftou: the chief and the herd around it rush forward
				for e: Enemy in level.enemies_in_radius(position, float(ab.get("radius", 200))):
					e.haste(float(ab.get("speed_pct", 50)), float(ab.get("dur", 4)))
				Juice.ring(level.fx_layer, position, Color(1.0, 0.35, 0.2), float(ab.get("radius", 200)))
				Juice.float_text(level.fx_layer, position + Vector2(0, -_head_height() - 30), String(ab.get("name", "")), Color(1.0, 0.5, 0.3))
				_cast_anim()
			"charge":
				_charge(ab)
			"burrow":
				# digs underground, travels hidden and fast, comes out further on
				if blocked_by and is_instance_valid(blocked_by):
					blocked_by.release(self)
					blocked_by = null
				_burrow_until = now + float(ab.get("dur", 2.0))
				Juice.ring(level.fx_layer, position, Color(0.55, 0.42, 0.28, 0.9), 50.0)
				var tw0 := create_tween()
				tw0.tween_property(sprite, "modulate:a", 0.15, 0.2)
				tw0.tween_interval(float(ab.get("dur", 2.0)) - 0.4)
				tw0.tween_callback(func(): if is_instance_valid(self): Juice.ring(level.fx_layer, position, Color(0.55, 0.42, 0.28, 0.9), 60.0); level.shake(2.0, 0.1))
				tw0.tween_property(sprite, "modulate:a", 1.0, 0.2)
			"shield_allies":
				# protects the monsters around it: they take less damage for a while
				var r := float(ab.get("radius", 220))
				for e: Enemy in level.enemies_in_radius(position, r):
					e._carapace_until = now + float(ab.get("dur", 4))
					e._carapace_pct = float(ab.get("reduce_pct", 40))
					e.sprite.set_tint(Color(0.5, 0.8, 1.0, 0.3))
					var tgt := e
					get_tree().create_timer(float(ab.get("dur", 4)), false).timeout.connect(func(): if is_instance_valid(tgt): tgt.sprite.set_tint(Color(1, 1, 1, 0)))
				Juice.ring(level.fx_layer, position, Color(0.5, 0.8, 1.0, 0.9), r)
				Juice.float_text(level.text_layer, position + Vector2(0, -_head_height() - 30), String(ab.get("name", "")), Color("8fc8ff"))
				_ability_visual(ab)
				_cast_anim()
			"steal":
				# a thief: kamas vanish from the player's purse while it is alive
				var n := mini(int(ab.get("amount", 5)), level.kamas)
				if n > 0:
					level.spend(n)
					Juice.float_text(level.text_layer, position + Vector2(0, -_head_height() - 30), I18n.t("−%d kamas") % n, Color("f08a70"), 28)
			"silence":
				# freezes the nearest tower: it cannot attack for a few seconds
				var best: Tower = null
				for tt in level.towers_in_radius(position, float(ab.get("radius", 300))):
					if best == null or tt.position.distance_to(position) < best.position.distance_to(position):
						best = tt
				if best:
					best.add_buff("silence", 1.0, float(ab.get("dur", 2.5)))
					best.sprite.set_tint(Color(0.6, 0.5, 0.9, 0.45))
					var tb := best
					get_tree().create_timer(float(ab.get("dur", 2.5)), false).timeout.connect(func(): if is_instance_valid(tb): tb.sprite.set_tint(Color(1, 1, 1, 0)))
					Juice.float_text(level.text_layer, best.position + Vector2(0, -170), String(ab.get("label", I18n.t("Immobilisé !"))), Color("b48cff"), 28)
					Juice.ring(level.fx_layer, best.position, Color(0.7, 0.55, 1.0), 80.0)
					_ability_visual(ab)
					_cast_anim()
			"sand":
				# Dispersion sablée: towers around are blinded, their attacks slow down
				var r := float(ab.get("radius", 260))
				for tw in level.towers_in_radius(position, r):
					tw.add_buff("blind", float(ab.get("slow_pct", 40)), float(ab.get("dur", 4)))
					Juice.float_text(level.text_layer, tw.position + Vector2(0, -150), String(ab.get("label", I18n.t("Ensablé !"))), Color(ab.get("color", "e8c87a")), 26, 50.0)
				Juice.ring(level.fx_layer, position, Color(ab.get("color", "e8c87a")), r)
				Juice.sparkles(level.fx_layer, position + Vector2(0, -40), Color(ab.get("color", "e8c87a")), 18, r * 0.5)
				_cast_anim()
			"regen":
				# Régénération Spontanée: the sponge mends itself
				heal(max_hp * float(ab.get("heal_pct", 8)) / 100.0)
				Juice.sparkles(level.fx_layer, position + Vector2(0, -50), Color("9ef0a0"), 8, 40.0)
			"devour":
				if blocked_by and is_instance_valid(blocked_by):
					var gain: float = blocked_by.hp
					blocked_by.take_hit(9999.0, self, [])
					heal(gain)
					_cast_anim()


## Abolissement: a short charge forward along the path; every summon in its way is crushed.
func _charge(ab: Dictionary) -> void:
	var dist := float(ab.get("distance", 160))
	var radius := float(ab.get("radius", 160))
	Juice.float_text(level.fx_layer, position + Vector2(0, -_head_height() - 40), String(ab.get("name", "")), Color(1.0, 0.45, 0.3))
	var start := offset
	var tw := create_tween()
	tw.tween_method(func(v: float):
		if not alive:
			return
		offset = v
		position = path.lane_point(offset, lane)
		if ab.get("crush", true):
			for sm in level.summons_in_radius(position, radius * 0.6):
				if is_instance_valid(sm) and sm.alive:
					sm.take_hit(99999.0, self, [])
		, start, minf(start + dist, path.length - 1.0), 0.45).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	tw.tween_callback(func():
		if not alive:
			return
		level.shake(9.0, 0.3)
		Juice.ring(level.fx_layer, position, Color(0.85, 0.7, 0.5), radius)
		if ab.get("crush", true):
			for sm in level.summons_in_radius(position, radius):
				if is_instance_valid(sm) and sm.alive:
					sm.take_hit(99999.0, self, []))
	if blocked_by and is_instance_valid(blocked_by):
		blocked_by.release(self)
		blocked_by = null
	_cast_anim()


func _ability_visual(ab: Dictionary) -> void:
	if ab.has("dofus_spell"):
		level.play_spell(level.catalog_entry(int(ab["dofus_spell"])), position, null, position, Callable())


func _cast_anim() -> void:
	if not sprite.play("anim0_R"):
		return
	sprite.finished.connect(func(_a): if alive: _play_walk(), CONNECT_ONE_SHOT)


# ------------------------------------------------------------------ hp bar
var _hp_trail := 1.0
var _hp_drawn := 1.0


func on_field() -> bool:
	return level.is_on_field(position)


## Rounded health pill, coloured by remaining health, with a white trail that catches up.
func _draw_hp() -> void:
	# at 0 HP but not dead yet (death delayed by an ability), the empty pill with its damage trail read as a
	# stray cream dash over the monsters (EX-210)
	if not alive or is_boss or hp >= max_hp or hp <= 0.0:
		return
	HealthPill.draw(_hp_bar, Vector2(0, -_head_height() - 10.0), 50.0, hp / max_hp, _hp_trail)


var _was_on_field := false


func _process(delta: float) -> void:
	# invulnerable outside the battlefield: pale and see-through, solid with a small flash once inside (EX-212)
	if alive and sprite:
		var inside := on_field()
		var want := Color(0.72, 0.8, 1.0, 0.45) if not inside else Color.WHITE
		sprite.self_modulate = sprite.self_modulate.lerp(want, minf(1.0, delta * 8.0))
		if inside and not _was_on_field and level.time > 0.5:
			sprite.flash = 0.6
		_was_on_field = inside
	if alive and hp < max_hp:
		# redrawn only while the pill really changes (it was redrawn every frame for every wounded monster: D79)
		var ratio := hp / max_hp
		var trail := move_toward(_hp_trail, ratio, delta * 1.8) if _hp_trail > ratio else ratio
		if trail != _hp_trail or ratio != _hp_drawn:
			_hp_trail = trail
			_hp_drawn = ratio
			_hp_bar.queue_redraw()
	elif _hp_drawn < 1.0:
		_hp_drawn = 1.0
		_hp_trail = 1.0
		_hp_bar.queue_redraw()
