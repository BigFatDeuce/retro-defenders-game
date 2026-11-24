class_name MapInteractive
extends Node2D
## A clickable element of the map (EX-167): Tainéla's bell, the Calanques tide, a tree to fell in the
## forest, fields to harvest... A golden marker pulses over it while ready; a ring shows the cooldown.
## Data: map "interactives": [{id, type, name, desc, x, y | anchor_decor | at_path: [path, share, side px],
## decor: client tile standing there, radius, cd, ...}]. Elements sit by the road where they matter (EX-177).
## Types: stun_all, slow_zone, block, harvest, scare. Each plays the client's matching sounds (EX-190);
## harvests open once the first wave has left and work during waves (EX-189); when an element becomes
## ready again it pings (ring, sound) and the HUD reminds the player (level.interactive_ready).
## No icon (EX-201): a swarm of golden fireflies hovers over the element. While it recharges they gather one by
## one, dim; when it is ready they glow, swirl and the object itself breathes with light; hovering speeds them up
## and draws them in; a click bursts them outward with a shockwave and a bounce.

var level: Level
var data: Dictionary = {}
var ready_at := 0.0
var hovered := false
var _t := 0.0
var _decor: Sprite2D
var _was_ready := false
const FLIES := 12
var _flies: Array = []   ## [phase, orbit radius, speed, bob phase, size]
var _hover_k := 0.0      ## eased hover amount
var target := Vector2.ZERO  ## where the effect lands: the element itself, or the nearest point of a road when it
                            ## stands beside one (EX-243): the whole area then lies on the road
var _ground: Node2D      ## the area drawn on the ground, under the actors (only while hovered or just used)
var _used_k := 0.0       ## fades after an activation: the area stays visible a moment
var in_zone := 0         ## monsters the element would touch right now (while hovered)
const ZONED := ["slow_zone", "block", "scare"]
var _ready_k := 0.0      ## eased ready glow


## The client's object standing where the element is (scarecrow, tree...), in the depth-sorted world.
func _make_decor(sym: String, k: float) -> Sprite2D:
	var path := "res://assets/gen/decor/%s@0.png" % sym
	if not ResourceLoader.exists(path):
		return null
	var meta: Variant = JSON.parse_string(FileAccess.get_file_as_string("res://assets/gen/decor/%s@0.json" % sym))
	var o := Vector2(meta["o"][0], meta["o"][1]) if meta is Dictionary else Vector2.ZERO
	var sp := Sprite2D.new()
	sp.texture = load(path)
	sp.centered = false
	sp.offset = -o
	sp.scale = Vector2.ONE * k / 1.5
	sp.position = position
	level.world.add_child(sp)
	return sp


func setup(p_level: Level, d: Dictionary) -> void:
	level = p_level
	data = d
	z_index = 30
	position = Vector2(float(d.get("x", 0)), float(d.get("y", 0)))
	if d.has("anchor_decor"):
		for dec in level.map.get("compose", {}).get("decor", []):
			if dec["t"] == d["anchor_decor"]:
				position = Vector2(float(dec["x"]), float(dec["y"])) + Vector2(d.get("offset", [0, 0])[0], d.get("offset", [0, 0])[1])
				break
	if d.has("at_path"):
		var ap: Array = d["at_path"]
		var pl: PathLine = level.paths.get(String(ap[0]), level.paths[level.paths.keys()[0]])
		var off := minf(pl.exit_offset, pl.length) * float(ap[1])
		var dir := pl.direction_at(off)
		position = pl.point_at(off) + Vector2(-dir.y, dir.x * 0.5).normalized() * float(ap[2])
	ready_at = float(d.get("first_ready", 0.0))
	for i in FLIES:
		_flies.append([randf() * TAU, randf_range(18.0, 46.0), randf_range(0.7, 1.5) * (1.0 if i % 2 == 0 else -1.0),
			randf() * TAU, randf_range(3.6, 6.0)])
	if d.has("decor"):
		_decor = _make_decor(String(d["decor"]), float(d.get("decor_scale", 1.0)))
	target = position
	if zoned():
		var best := INF
		for pid in level.paths:
			var pl: PathLine = level.paths[pid]
			var off := clampf(pl.closest_offset(position), Level.PATH_RUN_OUT, minf(pl.exit_offset, pl.length))
			var q := pl.point_at(off)
			if q.distance_to(position) < best:
				best = q.distance_to(position)
				target = q
		_ground = Node2D.new()
		_ground.z_index = -2  # on the ground: over the painted map and the road, under slabs and actors
		_ground.position = target
		_ground.draw.connect(_draw_ground)
		level.add_child.call_deferred(_ground)


func zoned() -> bool:
	return String(data.get("type", "")) in ZONED


## The monsters the element touches now: the very list activate() uses.
func touched() -> Array:
	return level.enemies_in_radius(target, float(data.get("radius", 150))) if zoned() else []


## The area as it is computed (Level.iso_dist: an ellipse flattened by ISO_Y), drawn where it applies: a soft
## fill and a dotted rim, and a dotted line from the object when the area is not under it. It used to be drawn
## around the object, flatter than the real area (0.45 instead of 0.75): it showed neither where nor how far.
func _draw_ground() -> void:
	var k := maxf(_hover_k, _used_k)
	if k <= 0.01:
		return
	var rad := float(data.get("radius", 150))
	var col := Color(String(data.get("color", "ffd34a")))
	var from := position - target
	if from.length() > 40.0:
		var steps := int(from.length() / 22.0)
		for i in range(1, steps):
			var u := float(i) / float(steps)
			_ground.draw_circle(from.lerp(Vector2.ZERO, u) + Vector2(0, -sin(u * PI) * 26.0), 3.0, Color(col, 0.55 * k))
	_ground.draw_set_transform(Vector2.ZERO, 0.0, Vector2(1.0, Level.ISO_Y))
	_ground.draw_circle(Vector2.ZERO, rad, Color(col, 0.2 * k))
	_ground.draw_arc(Vector2.ZERO, rad, 0.0, TAU, 72, Color(col.lightened(0.2), 0.35 * k), 2.0, true)
	for i in 56:
		var a0 := _t * 0.35 + TAU * i / 56.0
		_ground.draw_circle(Vector2(cos(a0), sin(a0)) * rad, 4.2, Color(col.lightened(0.3), (0.5 + 0.3 * sin(_t * 4.0 + i)) * k))
	_ground.draw_set_transform(Vector2.ZERO)


func is_ready() -> bool:
	if data.get("type") == "harvest" and level.wave_index < 0:
		return false  # nothing to farm before the battle starts (EX-189)
	return level.time >= ready_at


func _marker() -> Vector2:
	if _decor and _decor.texture:
		return Vector2(0, -_decor.texture.get_height() * _decor.scale.y * 0.9 - 30.0)
	return Vector2(0, -40)


func contains(p: Vector2) -> bool:
	return p.distance_to(position + _marker()) < 70.0 or (_decor != null and p.distance_to(position + Vector2(0, -40)) < 60.0)


func _process(delta: float) -> void:
	_t += delta
	_hover_k = move_toward(_hover_k, 1.0 if hovered else 0.0, delta * 5.0)
	_ready_k = move_toward(_ready_k, 1.0 if is_ready() else 0.0, delta * 2.5)
	if _decor:
		# the object breathes with light while it can be used, brighter under the cursor
		var glow := _ready_k * (0.10 + 0.08 * sin(_t * 2.6)) + 0.18 * _hover_k
		_decor.modulate = Color(1.0 + glow, 1.0 + glow * 0.85, 1.0 + glow * 0.45, _decor.modulate.a)
	var ready := is_ready()
	if ready and not _was_ready and level.time > 1.0:
		_ping()
	_was_ready = ready
	_used_k = move_toward(_used_k, 0.0, delta * 0.8)
	in_zone = 0
	if hovered and zoned():
		# the monsters that would be touched light up while the cursor is on the element
		var pulse := 0.3 + 0.2 * sin(_t * 9.0)
		for e: Enemy in touched():
			e.sprite.flash = maxf(e.sprite.flash, pulse)
			in_zone += 1
	# the zone on the ground only exists while hovered or just used; the swarm is redrawn at the frame rate of
	# the chosen quality (every frame, 30 or 20 a second: EX-281, D103)
	var k := maxf(_hover_k, _used_k)
	if _ground and (k > 0.01 or _ground_k > 0.01):
		_ground.queue_redraw()
	_ground_k = k
	_redraw_in -= delta
	if _redraw_in <= 0.0:
		_redraw_in = [1.0 / 20.0, 1.0 / 30.0, 0.0][Settings.quality]
		queue_redraw()


var _ground_k := 0.0
var _redraw_in := 0.0


func _exit_tree() -> void:
	if _ground and is_instance_valid(_ground):
		_ground.queue_free()


## What the HUD adds to the element's description while it is hovered.
func hover_note() -> String:
	if not zoned():
		return ""
	if in_zone == 0:
		return I18n.t("  ·  aucun monstre dans la zone")
	return I18n.t("  ·  %d monstre dans la zone" if in_zone <= 1 else "  ·  %d monstres dans la zone") % in_zone


## After an activation: every monster touched shows it, the total is announced over the area.
func _announce(hit: Array) -> void:
	_used_k = 1.0
	for e: Enemy in hit:
		if is_instance_valid(e):
			e.sprite.flash = 1.0
			Juice.ring(level.fx_layer, e.position, Color(String(data.get("color", "ffd34a")), 0.8), 34.0, 0.35, 3.0)
	var txt := I18n.t("Aucun monstre touché") if hit.is_empty() else I18n.t("%d touché" if hit.size() <= 1 else "%d touchés") % hit.size()
	Juice.float_text(level.text_layer, target + Vector2(0, -70), txt, Color("f08a70") if hit.is_empty() else Color("ffe08a"), 44, 60.0)


## Ready again: a golden ring and a chime here, a reminder in the HUD.
func _ping() -> void:
	Juice.ring(level.fx_layer, position + _marker(), Color(1.0, 0.85, 0.35, 0.9), 120.0, 0.7, 6.0)
	Audio.event("interact_ready")
	level.interactive_ready.emit(self)


## Recharge share 0..1 (1 = ready).
func _charge() -> float:
	if level.wave_index < 0 and data.get("type") == "harvest":
		return 0.0
	if is_ready():
		return 1.0
	return clampf(1.0 - (ready_at - level.time) / maxf(float(data.get("cd", 30)), 1.0), 0.0, 1.0)


func _draw() -> void:
	var c := _marker() + Vector2(0, sin(_t * 1.6) * 5.0)
	var k := _charge()
	var lit := int(ceil(k * FLIES))
	# soft light under the swarm, no outline (EX-200): a few faint layered discs
	var halo := 0.06 + 0.16 * _ready_k + 0.10 * _hover_k
	for i in 4:
		var f := float(i + 1) / 4.0
		draw_circle(c, (30.0 + 26.0 * _ready_k + 10.0 * _hover_k) * f, Color(1.0, 0.82, 0.35, halo * (1.15 - f)))
	var spin := 1.0 + 1.8 * _hover_k
	var pull := 1.0 - 0.35 * _hover_k
	for i in FLIES:
		var fl: Array = _flies[i]
		var on := i < lit
		var a: float = fl[0] + _t * float(fl[2]) * spin
		var rr: float = float(fl[1]) * pull * (1.0 + 0.15 * sin(_t * 2.0 + float(fl[3])))
		var p := c + Vector2(cos(a) * rr, sin(a) * rr * 0.55 + sin(_t * 3.1 + float(fl[3])) * 6.0)
		var tw := 0.6 + 0.4 * sin(_t * 7.0 + float(fl[3]) * 3.0)
		var alpha := (0.25 + 0.75 * _ready_k) * tw if on else 0.10
		var sz: float = float(fl[4]) * (1.0 + 0.4 * _ready_k + 0.3 * _hover_k)
		draw_circle(p, sz * 2.8, Color(1.0, 0.72, 0.2, alpha * 0.28))
		draw_circle(p, sz + 1.5, Color(0.45, 0.2, 0.0, alpha * 0.55))  # warm dark rim: readable on sand and snow
		draw_circle(p, sz, Color(1.0, 0.9, 0.5, alpha))
		draw_circle(p, sz * 0.45, Color(1.0, 1.0, 0.92, alpha))


## Click feedback: the swarm bursts outward and gathers again from nothing.
func _burst() -> void:
	var c := position + _marker()
	Juice.sparkles(level.fx_layer, c, Color("ffd34a"), 26, 90.0)
	Juice.ring(level.fx_layer, c, Color(1.0, 0.85, 0.4, 0.8), 160.0, 0.5, 6.0)
	if _decor:
		Juice.bounce(_decor, 0.14, 0.4)
	level.shake(4.0, 0.15)
	for fl in _flies:
		fl[0] = randf() * TAU


## Player click. Returns false (with feedback) when it cannot be used now.
func activate() -> bool:
	if not is_ready():
		Audio.event("ui_error")
		var why := I18n.t("Après la 1re vague") if level.wave_index < 0 and data.get("type") == "harvest" 			else I18n.t("Pas encore prêt (%d s)") % ceili(ready_at - level.time)
		Juice.float_text(level.text_layer, position + _marker() + Vector2(0, -50), why, Color("f08a70"), 26)
		return false
	var kind := String(data["type"])
	var r := float(data.get("radius", 150))
	match kind:
		"stun_all":
			# the bell rings: golden sound waves roll over the whole map, every monster is stunned
			for e in level.enemies:
				if is_instance_valid(e) and e.alive:
					e.apply_effects([{"type": "stun", "dur": float(data.get("dur", 2.0))}], null)
					Juice.float_text(level.text_layer, e.position + Vector2(0, -110), "♪", Color("ffd34a"), 30, 40.0)
			level.shake(9.0, 0.5)
			FxSheet.play(level.fx_layer, "VFX_Bell_Toll", position + _marker(), 120.0)  # our Effekseer FX (EX-188)
			for i in 4:
				get_tree().create_timer(0.18 * i, false).timeout.connect(func():
					Juice.ring(level.fx_layer, position + _marker(), Color(1.0, 0.85, 0.4, 0.85), 900.0, 1.1, 10.0))
			Juice.float_text(level.text_layer, position + _marker() + Vector2(0, -40), I18n.t("DONG !"), Color("ffe08a"), 56, 70.0)
			if _decor:
				Juice.bounce(_decor, 0.08, 0.6)
			Audio.event("interact_bell")
		"slow_zone":
			# a zone that holds the monsters back: the Calanques tide (default), the Abraknydes' roots... each map
			# gives its colour, its own effect sheet ("fx", "" for none) and its client sounds ("sound")
			var slowed := touched()
			for e in slowed:
				e.apply_effects([{"type": "slow", "pct": float(data.get("pct", 60)), "dur": float(data.get("dur", 5))}], null)
			_announce(slowed)
			var zc := Color(String(data.get("color", "8ce6ff")))
			for i in 3:
				get_tree().create_timer(0.25 * i, false).timeout.connect(func():
					Juice.ring(level.fx_layer, target, Color(zc, 0.85), r * (0.6 + 0.2 * i), 0.9, 12.0))
			Juice.sparkles(level.fx_layer, target, zc.lightened(0.5), 40, r * 0.7)
			var zfx := String(data.get("fx", "VFX_Tide_Splash"))
			if zfx != "":
				FxSheet.play(level.fx_layer, zfx, target, r / 2.4)  # its wave front reaches the zone's edge
			Audio.event(String(data.get("sound", "interact_tide")))
			if _decor:
				Juice.bounce(_decor, 0.1, 0.5)
		"block":
			# the tree falls across the road: stuns and hurts the monsters under it, lies there a while
			Audio.event(String(data.get("sound_start", "interact_chop")))  # axe on a tree, a cracking rock piton...
			if _decor:
				var tw := _decor.create_tween()
				var rolls := String(data.get("fall", "")) == "roll"  # logs roll down onto the road (EX-302)
				var home := _decor.position
				if rolls:
					tw.tween_property(_decor, "position", target, 0.55).set_trans(Tween.TRANS_BOUNCE).set_ease(Tween.EASE_OUT)
				else:
					tw.tween_property(_decor, "rotation", 1.35 * (1.0 if randf() < 0.5 else -1.0), 0.5).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
				tw.tween_callback(func():
					level.shake(12.0, 0.4)
					Audio.event(String(data.get("sound_land", "interact_tree_fall")))
					Juice.ring(level.fx_layer, target, Color(0.6, 0.45, 0.25, 0.95), r, 0.6, 12.0)
					Juice.sparkles(level.fx_layer, target, Color("c8a878"), 30, r * 0.8)
					var crushed := touched()
					for e in crushed:
						e.apply_effects([{"type": "stun", "dur": float(data.get("dur", 4))}], null)
						e.take_damage(float(data.get("dmg", 60)), "terre", null)
					_announce(crushed))
				tw.tween_interval(float(data.get("dur", 4)))
				tw.tween_property(_decor, "modulate:a", 0.0, 0.5)
				tw.tween_callback(func():
					_decor.rotation = 0.0
					_decor.position = home)
				tw.tween_interval(maxf(float(data.get("cd", 40)) - float(data.get("dur", 4)) - 2.0, 1.0))
				tw.tween_property(_decor, "modulate:a", 1.0, 0.8)  # a new tree has grown, new logs are stacked
		"harvest":
			Audio.event("interact_harvest")
			FxSheet.play(level.fx_layer, "VFX_Harvest_Burst", position)
			level.add_kamas(int(data.get("kamas", 40)), position + Vector2(0, -60))
			Save.unlock_achievement("recolte")
			Juice.sparkles(level.fx_layer, position + Vector2(0, -30), Color("ffd34a"), 36, 120.0)
			for i in 6:
				level._coin_hop(position + Vector2(randf_range(-60, 60), -20))
		"scare":
			# the scarecrow: crows burst out, monsters around flee back with a "!"
			var scared := touched()
			for e in scared:
				e.apply_effects([{"type": "push", "dist": float(data.get("dist", 120))}, {"type": "slow", "pct": 40, "dur": 2}], null)
				Juice.float_text(level.text_layer, e.position + Vector2(0, -110), "!", Color("ffd34a"), 34, 40.0)
			_announce(scared)
			Juice.ring(level.fx_layer, target, Color(1.0, 0.6, 0.3, 0.9), r)
			Audio.event("interact_scare")
			for i in 8:
				var crow := Label.new()
				crow.text = "ᵥ"
				crow.add_theme_font_size_override("font_size", 40)
				crow.add_theme_color_override("font_color", Color(0.1, 0.08, 0.08))
				crow.position = position + Vector2(-10, -140)
				level.fx_layer.add_child(crow)
				var dest := crow.position + Vector2(randf_range(-260, 260), randf_range(-260, -120))
				var ct := crow.create_tween()
				ct.tween_property(crow, "position", dest, 0.9).set_trans(Tween.TRANS_SINE)
				ct.parallel().tween_property(crow, "modulate:a", 0.0, 0.9).set_delay(0.4)
				ct.tween_callback(crow.queue_free)
			if _decor:
				Juice.bounce(_decor, 0.15, 0.4)
	Juice.float_text(level.text_layer, position + Vector2(0, -130), String(data.get("name", "")), Color("ffd34a"), 54, 80.0)  # big (EX-363)
	_burst()
	ready_at = level.time + float(data.get("cd", 40))
	return true
