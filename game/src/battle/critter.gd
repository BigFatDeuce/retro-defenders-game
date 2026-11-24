class_name Critter
extends Node2D
## Ambient creature (EX-107): a Piou, a Tofu or a Bouftou that wanders into the meadow now and then,
## stops to peck or graze, and leaves. Never fights. A scared one (Tofu) bolts away with a "!" when a
## monster comes close; any of them hops away from a monster right next to it.
## Data: monsters.json "critters"; which ones a map shows: maps/*.json "critters".

const GRASS_CLEAR := 85.0   ## stay this far from the road axis
const SLOT_CLEAR := 95.0

var level: Level
var def: Dictionary = {}
var behaviour := "wander"
var sprite: FlashSprite
var _state := "walk"
var _target := Vector2.ZERO
var _speed := 50.0
var _idle := 0.0
var _stops := 0
var _leaving := false
var _check := 0.0
var _calm := 0.0
var _hop := 0.0


static func spawn(p_level: Level, id: String) -> Critter:
	var d: Dictionary = DB.critters.get(id, {})
	if d.is_empty():
		return null
	var c := Critter.new()
	c.level = p_level
	c.def = d
	c.behaviour = String(d.get("behaviour", "wander"))
	c._speed = float(d.get("speed", 50))
	c._stops = randi_range(2, 4)
	c.position = c._edge_point()
	c._target = c._meadow_point(c.position)
	return c


func _ready() -> void:
	sprite = FlashSprite.new()
	sprite.set_atlas(DB.monster_atlas(int(def["gfx"])))
	sprite.scale = Vector2.ONE * float(def.get("scale", 0.85))
	add_child(sprite)
	modulate.a = 0.0
	create_tween().tween_property(self, "modulate:a", 1.0, 0.6)
	_walk_anim()


func _draw() -> void:
	draw_set_transform(Vector2.ZERO, 0.0, Vector2(1.0, 0.45))
	draw_circle(Vector2.ZERO, 20.0, Color(0, 0, 0, 0.22))


func _process(delta: float) -> void:
	_check -= delta
	if _check <= 0.0:
		_check = 0.2
		_watch_monsters()
	var see := 0.45 if _behind_decor() else 1.0
	sprite.modulate.a = move_toward(sprite.modulate.a, see, delta * 4.0)
	if _hop > 0.0:
		_hop = maxf(_hop - delta * 3.0, 0.0)
		sprite.position.y = -sin(_hop * PI) * 18.0
	match _state:
		"walk", "flee":
			var step := _speed * (3.2 if _state == "flee" else 1.0) * delta
			var to := _target - position
			if to.length() <= step:
				position = _target
				_arrived()
			else:
				position += to.normalized() * step
		"idle":
			_idle -= delta
			if _idle <= 0.0:
				_next_leg()
	if _leaving and not level_field().grow(60).has_point(position):
		queue_free()


func _arrived() -> void:
	if _leaving:
		queue_free()
		return
	if _state == "flee":
		_calm = 2.0
	_state = "idle"
	_idle = randf_range(1.5, 4.0) * (1.6 if behaviour == "graze" else 1.0)
	# peck / graze / look around (the client's anim0), else stand still
	if not sprite.play("anim0_R" if randf() < 0.5 else "anim0_L", true, behaviour != "scared"):
		sprite.play("static_R")


func _next_leg() -> void:
	_stops -= 1
	if _stops <= 0:
		_leaving = true
		_target = _edge_point(position)
	else:
		_target = _meadow_point(position)
	_state = "walk"
	_walk_anim()


func _walk_anim() -> void:
	sprite.speed = 2.0 if _state == "flee" else 1.0
	if not sprite.play_facing("walk", _target - position, false):
		sprite.play("static_R", false)


## Monsters nearby: the scared ones run off the map, the others hop aside.
func _watch_monsters() -> void:
	if _state == "flee":
		return
	var near: Enemy = null
	var best := 1e9
	for e in level.enemies:
		if is_instance_valid(e) and e.alive:
			var d := e.position.distance_to(position)
			if d < best:
				best = d
				near = e
	if near == null:
		return
	var radius := 280.0 if behaviour == "scared" else 120.0
	if best > radius:
		return
	var away := (position - near.position).normalized()
	if away == Vector2.ZERO:
		away = Vector2.RIGHT
	_hop = 1.0
	if behaviour == "scared":
		_emote("!")
		_leaving = true
		_target = position + away * 1400.0
	else:
		_target = (position + away * 220.0).clamp(level_field().position - Vector2(80, 80), level_field().end + Vector2(80, 80))
	_state = "flee"
	_walk_anim()


func _emote(t: String) -> void:
	var l := UITheme.outlined(t, 34, UITheme.BRIGHT_GOLD)
	l.position = Vector2(-8, -96)
	add_child(l)
	l.scale = Vector2.ONE * 0.3
	var tw := l.create_tween()
	tw.tween_property(l, "scale", Vector2.ONE, 0.18).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tw.tween_interval(0.7)
	tw.tween_property(l, "modulate:a", 0.0, 0.3)
	tw.tween_callback(l.queue_free)


# ------------------------------------------------------------------ places
## Standing map elements (trees, rocks, houses...): [x0, y0, x1, y1, base_y] from the map composer.
## Their foot is the bottom quarter of the image box: a critter never stands or walks there (EX-144).
func _blocked(p: Vector2) -> bool:
	for o in level.map.get("obstacles", []):
		var foot_top: float = lerpf(float(o[1]), float(o[4]), 0.75)
		if p.x > float(o[0]) + 10.0 and p.x < float(o[2]) - 10.0 and p.y > foot_top and p.y < float(o[4]) + 12.0:
			return true
	return false


## True when the critter is behind an element's image (above its base, inside its box): drawn see-through.
func _behind_decor() -> bool:
	for o in level.map.get("obstacles", []):
		if position.x > float(o[0]) + 6.0 and position.x < float(o[2]) - 6.0 and position.y > float(o[1]) + 20.0 and position.y < float(o[4]) - 4.0:
			return true
	return false


func _clear_leg(a: Vector2, b: Vector2) -> bool:
	for i in 13:
		if _blocked(a.lerp(b, i / 12.0)):
			return false
	return true


func level_field() -> Rect2:
	return Rect2(Vector2.ZERO, level.field)


func _grass(p: Vector2) -> bool:
	if _blocked(p):
		return false
	for pid in level.paths:
		var pl: PathLine = level.paths[pid]
		if pl.point_at(pl.closest_offset(p)).distance_to(p) < GRASS_CLEAR:
			return false
	for s in level.slots:
		if (s as Node2D).position.distance_to(p) < SLOT_CLEAR:
			return false
	return true


func _meadow_point(from: Vector2) -> Vector2:
	for i in 40:
		var p := from + Vector2(randf_range(-420, 420), randf_range(-240, 240))
		if level_field().grow(-120).has_point(p) and _grass(p) and _clear_leg(from, p):
			return p
	return from


## A point just outside the battlefield, on the side nearest to `near` (or a random side).
func _edge_point(near := Vector2(-1, -1)) -> Vector2:
	for i in 40:
		var side := randi() % 4
		if near.x >= 0.0:
			var d := [near.x, level_field().end.x - near.x, near.y, level_field().end.y - near.y]
			side = d.find(d.min()) if i < 20 else side
		var p: Vector2
		match side:
			0: p = Vector2(-50, randf_range(200, level.field.y - 140))
			1: p = Vector2(level_field().end.x + 50, randf_range(200, level.field.y - 140))
			2: p = Vector2(randf_range(150, level.field.x - 160), -50)
			_: p = Vector2(randf_range(150, level.field.x - 160), level_field().end.y + 50)
		if _grass(p) and (near.x < 0.0 or _clear_leg(near, p) or i > 30):
			return p
	return Vector2(-50, 700)
