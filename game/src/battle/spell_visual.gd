class_name SpellVisual
extends Node2D
## Plays the original visual of one spell cast, exactly as described by data/spell_catalog.json,
## and calls `on_impact` at the moment the spell lands (damage and effects are applied there).
##
## Display kinds (from the server's SpriteInfos, see tools/build/spell_catalog.py):
##   none            no clip: impact immediately (glyphs are drawn by the game as cells)
##   at_caster       clip played on the caster          at_target   clip played on the target
##   projectile_line clip carried in a straight line    projectile_arc  carried along an arc
##   from_caster     clip anchored on the caster, oriented toward the target. Clips that read cellFrom/cellTo
##                   compute their own geometry: they are baked with real targets ("a<deg>_d<px>") and
##                   placed according to their measured behaviour (see _play_geometry).
## Every timing comes from the catalogue: impact frame of the clip, or arrival of the projectile.

signal impacted
signal finished

const PIVOT_NATIVE := 50.0  ## spell clips sit 50 client px above the cell (_Y = cellFrom.y - 50)
const CHAR_SCALE := 3.12    ## client px -> layout px for characters and effects (2.4 x SPRITE_SIZE 1.3)
const LAUNCH_HEIGHT := 78.0 ## projectile start above the caster's feet (layout px)
const HIT_HEIGHT := 45.0    ## projectile end above the target's feet
const ARC_HEIGHT := 0.28    ## arc apex as a fraction of the distance

var entry: Dictionary
var atlas: Atlas
var from := Vector2.ZERO
var target: Node2D = null
var target_pos := Vector2.ZERO
var speed := 900.0
var on_impact := Callable()
var show_parts := {"launch": true, "flight": true, "impact": true}  ## preview tool toggles

var _done_impact := false
var _alive := 0  ## sprites still playing
var _flight: Node2D = null
var _flight_t := 0.0
var _flight_dur := 0.0
var _start := Vector2.ZERO
var _watches: Array = []  ## [FlashSprite, impact frame]


static func play(parent: Node, p_entry: Dictionary, p_from: Vector2, p_target: Node2D, p_target_pos: Vector2,
		p_on_impact: Callable, p_speed := 900.0) -> SpellVisual:
	var v := SpellVisual.new()
	v.entry = p_entry
	v.from = p_from
	v.target = p_target
	v.target_pos = p_target_pos if p_target == null else p_target.position
	v.on_impact = p_on_impact
	v.speed = p_speed
	parent.add_child(v)
	v._begin()
	return v


func kind() -> String:
	return String(entry.get("visual", {}).get("kind", "none"))


func _variants() -> Dictionary:
	return entry.get("timing", {}).get("variants", {})


func _begin() -> void:
	var vis: Dictionary = entry.get("visual", {})
	if vis.get("atlas"):
		atlas = DB.fx_atlas(String(vis["atlas"]))
	var k := kind()
	if atlas == null or k == "none":
		_impact()
		_check_end()
		return
	var to := _target_point()
	match k:
		"at_caster":
			_play_at("play", from, 0.0, true)
		"at_target":
			# where the target will be when the clip lands, not where it was when cast: a fast flier had long
			# left the spot where the Sadida's brambles came out (EX-362)
			_play_at("play", _lead(to, "play"), 0.0, true)
		"projectile_line", "projectile_arc":
			# the client carries "move" to the target, then attaches "shoot" where it lands
			_start_flight(to)
		"from_caster":
			var ang := _angle_to(to) if vis.get("rotate") else 0.0
			if atlas.has("duplicate"):
				_beam(to)
			elif not _geometry().is_empty() and _geometry_keys().size() > 0:
				_play_geometry(_lead(to))
			else:
				_play_pivoted("play" if atlas.has("play") else "", from, ang, true)
			if atlas.has("shoot") and show_parts["impact"]:
				_play_at("shoot", to, 0.0, false)
		_:
			# throw_target (Chamrak): the target itself flies (Enemy.knockback); the clip only
			# supplies the landing dust, played by the target when it lands
			_impact()
			_check_end()


## One exported part of a spell clip at a point (e.g. the landing dust of a thrown target).
static func play_part(parent: Node, p_entry: Dictionary, part: String, pos: Vector2) -> void:
	var at := DB.fx_atlas(String(p_entry.get("visual", {}).get("atlas", "")))
	if at == null or not at.has(part):
		return
	var s := FlashSprite.new()
	s.set_atlas(at)
	s.position = pos
	parent.add_child(s)
	s.play(part, true)
	s.frame_event.connect(func(tag: String):
		if tag.begins_with("sound:"):
			Audio.sfx(tag.trim_prefix("sound:"), -6.0))
	s.finished.connect(func(_a): s.queue_free())


func _target_point() -> Vector2:
	if target != null and is_instance_valid(target):
		target_pos = target.position
	return target_pos


func _angle_to(to: Vector2) -> float:
	return (to - from).angle()


func _geometry() -> Dictionary:
	var g: Variant = _variants().get("_geometry", {})
	return g if g is Dictionary else {}


func _geometry_keys() -> Array:
	var out: Array = []
	for key in _variants():
		if String(key).begins_with("a") and atlas.has(String(key)) and _variants()[key].has("target"):
			out.append(String(key))
	return out


func _baked_target(key: String) -> Vector2:
	var t: Array = _variants()[key]["target"]
	return Vector2(float(t[0]), float(t[1]))


## Where a moving target will be when the clip lands (the clips cannot be re-aimed once baked).
func _lead(to: Vector2, key := "") -> Vector2:
	if target != null and is_instance_valid(target) and target.has_method("predict_position"):
		if key == "":
			var keys := _geometry_keys()
			key = keys[0] if not keys.is_empty() else ""
		var fps := float(entry.get("timing", {}).get("fps", 60.0))
		if key != "" and _impact_frame(key) > 0:
			return target.predict_position(_impact_frame(key) / fps / play_speed())
	return to


## How fast the clip plays: 1, or the spell's "fx_speed" (data/spells.json) for a clip too slow for the game's
## pace, e.g. Ronces Agressives (EX-362). The impact frame comes sooner by as much.
func play_speed() -> float:
	return maxf(float(entry.get("fx_speed", 1.0)), 0.1)


## A projectile ends in the target's body: above a flier's shadow by its flying height (EX-362).
func _hit_height() -> float:
	var lift := 0.0
	if target != null and is_instance_valid(target) and target.has_method("body_lift"):
		lift = target.body_lift()
	return HIT_HEIGHT + lift


## Clips that read cellFrom/cellTo, by the behaviour measured at build time (build_assets.classify_geometry):
##   fixed   ignores the target                 -> played on the caster as baked
##   target  moves with the target              -> translated so that the baked target lands on the real one
##   rotate  turns around a pivot above the caster -> nearest distance, rotated and scaled around that pivot
##   grid    anything else (e.g. Bulle: vertical rise, then a jet toward the target) -> nearest of the
##           direction x distance grid, mirrored on the left, small remaining gap closed by rotation + scale
func _play_geometry(to: Vector2) -> void:
	var geo := _geometry()
	var mode := String(geo.get("mode", "grid"))
	var v := to - from
	if v.length() < 1.0:
		v = Vector2(1, 0)
	match mode:
		"fixed":
			_play_at("a0_d380", from, 0.0, true)
			return
		"target":
			_play_at("a0_d380", to - _baked_target("a0_d380"), 0.0, true)
			return
		"rotate":
			var best := ""
			var best_cost := INF
			for key in _geometry_keys():
				var c := absf(log(v.length() / maxf(_baked_target(key).length(), 1.0)))
				if c < best_cost:
					best_cost = c
					best = key
			var t := _baked_target(best)
			var pivot := Vector2(0, -float(geo.get("pivot", 0.0)))
			var holder := Node2D.new()
			holder.position = from + pivot
			holder.rotation = v.angle() - t.angle()
			holder.scale = Vector2.ONE * clampf(v.length() / maxf(t.length(), 1.0), 0.55, 1.6)
			add_child(holder)
			var rs := _sprite(best)
			rs.position = -pivot
			rs.visible = show_parts["impact"]
			holder.add_child(rs)
			_impact_at_frame(rs, _impact_frame(best))
			return
	var mirror := v.x < 0.0
	var vm := Vector2(absf(v.x), v.y)
	var best := ""
	var best_cost := INF
	var best_t := Vector2.ZERO
	for key in _geometry_keys():
		var t := _baked_target(key)
		var da := absf(angle_difference(t.angle(), vm.angle())) / deg_to_rad(30.0)
		var dd := absf(log(vm.length() / maxf(t.length(), 1.0))) / log(1.42)
		var cost := da * da + dd * dd
		if cost < best_cost:
			best_cost = cost
			best = key
			best_t = t
	var holder := Node2D.new()
	holder.position = from
	holder.scale = Vector2(-1.0 if mirror else 1.0, 1.0)
	add_child(holder)
	var inner := Node2D.new()
	inner.rotation = angle_difference(best_t.angle(), vm.angle())
	inner.scale = Vector2.ONE * clampf(vm.length() / maxf(best_t.length(), 1.0), 0.55, 1.6)
	holder.add_child(inner)
	var s := _sprite(best)
	s.visible = show_parts["impact"]
	inner.add_child(s)
	_impact_at_frame(s, _impact_frame(best))


func _impact_frame(key: String) -> int:
	var v: Dictionary = _variants().get(key, {})
	if v.get("impact_frame") != null:
		return int(v["impact_frame"])
	if v.get("first_sound_frame") != null:
		return int(v["first_sound_frame"])
	return 0


func _sprite(key: String) -> FlashSprite:
	var s := FlashSprite.new()
	s.set_atlas(atlas)
	s.speed = play_speed()
	s.play(key, true, false)
	s.frame_event.connect(func(tag: String):
		if tag.begins_with("sound:"):
			Audio.sfx(tag.trim_prefix("sound:"), -3.0))
	_alive += 1
	s.finished.connect(func(_a):
		s.queue_free()
		_alive -= 1
		_check_end())
	return s


func _play_at(key: String, pos: Vector2, ang: float, carries_impact: bool) -> void:
	if key == "" or not atlas.has(key):
		if carries_impact:
			_impact()
		return
	var visible_part: bool = show_parts["impact"] if carries_impact else show_parts["launch"]
	var s := _sprite(key)
	s.position = pos
	s.rotation = ang
	s.visible = visible_part
	add_child(s)
	if carries_impact:
		_impact_at_frame(s, _impact_frame(key))


## from_caster clips rotate around their registration point, 50 client px above the cell.
func _play_pivoted(key: String, pos: Vector2, ang: float, carries_impact: bool) -> void:
	if key == "":
		_impact()
		return
	var pivot := Node2D.new()
	var h := PIVOT_NATIVE * CHAR_SCALE
	pivot.position = pos + Vector2(0, -h)
	pivot.rotation = ang
	add_child(pivot)
	var s := _sprite(key)
	s.position = Vector2(0, h)
	s.visible = show_parts["impact"]
	pivot.add_child(s)
	if carries_impact:
		_impact_at_frame(s, _impact_frame(key))


func _impact_at_frame(s: FlashSprite, frame: int) -> void:
	if frame <= 0:
		_impact()
		return
	_watches.append([s, frame])
	set_process(true)


func _beam(to: Vector2) -> void:
	# "duplicate" segments are laid end to end from the caster to the target, as the client does.
	var seg: float = atlas.anims["duplicate"]["frames"][0]["rect"].size.x / atlas.density
	seg = maxf(seg * 0.8, 30.0)
	var dist := from.distance_to(to)
	var n := clampi(int(dist / seg), 1, 24)
	var ang := _angle_to(to)
	for i in n:
		var p := from.lerp(to, (i + 0.5) / n) + Vector2(0, -LAUNCH_HEIGHT * 0.6)
		_play_at("duplicate", p, ang, false)
	_impact()


func _start_flight(to: Vector2) -> void:
	var key := "move" if atlas.has("move") else "play"
	_start = from + Vector2(0, -LAUNCH_HEIGHT)
	var end := to + Vector2(0, -_hit_height())
	_flight_dur = maxf(_start.distance_to(end) / maxf(speed, 50.0), 0.12)
	_flight_t = 0.0
	_flight = _sprite(key)
	_flight.loop = true
	_flight.visible = show_parts["flight"]
	_flight.position = _start
	add_child(_flight)
	set_process(true)


## Position along the trajectory for t in [0, 1] (used by the game and drawn by the preview tool).
func path_point(t: float, start: Vector2, end: Vector2) -> Vector2:
	var p := start.lerp(end, t)
	if kind() == "projectile_arc":
		p.y -= sin(t * PI) * start.distance_to(end) * ARC_HEIGHT
	return p


func _process(delta: float) -> void:
	for w in _watches:
		if not _done_impact and (not is_instance_valid(w[0]) or w[0].frame >= int(w[1])):
			_impact()
	if _flight == null:
		return
	_flight_t += delta
	var end := _target_point() + Vector2(0, -_hit_height())
	var t := clampf(_flight_t / _flight_dur, 0.0, 1.0)
	var p := path_point(t, _start, end)
	if entry.get("visual", {}).get("rotate"):
		var ahead := path_point(minf(t + 0.02, 1.0), _start, end)
		if ahead != p:
			_flight.rotation = (ahead - p).angle()
	_flight.position = p
	if t >= 1.0:
		var f := _flight
		_flight = null
		f.queue_free()
		_alive -= 1
		_impact()
		# impact parts are never rotated: their scripts reset _rotation (shoot of Lancer de Pelle bounces upward)
		# and they sit on the ground of the target cell (their scripts bounce on _Y = 0)
		for part in ["shoot", "effet"]:
			if atlas.has(part) and show_parts["impact"]:
				_play_at(part, _target_point(), 0.0, false)
		_check_end()


func _impact() -> void:
	if _done_impact:
		return
	_done_impact = true
	impacted.emit()
	if on_impact.is_valid():
		on_impact.call()


func _check_end() -> void:
	if _alive <= 0 and _flight == null:
		if not _done_impact:
			_impact()
		finished.emit()
		queue_free()
