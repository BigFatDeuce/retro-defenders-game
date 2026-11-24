class_name UltimateGen
extends RefCounted
## Ultimate mode (EX-232..238, D80): builds one stage — battlefield layout, terrain, build slots, map elements
## and waves — from a seed and a stage number. Pure functions of (data, seed, stage, pacts): the same inputs
## always give the same stage (a local RandomNumberGenerator, never the global one), so a seed can be shared.
## The result has the shape of a campaign map file (data/maps/*.json) and is played by the same Level.
##
## Layout: roads follow the isometric diagonals like the campaign's (slope 1/2), enter and leave off screen,
## and come in five archetypes that change how a stage is defended (one long road, two entries merging, two
## separate fronts, a crossing, one entry splitting toward two exits). Every layout goes through
## path_problems(); a rejected one is drawn again, and after MAX_TRIES a template known to be valid is used,
## so a stage always exists.

const CELL := Vector2(127.2, 64.8)   ## isometric ground cell, layout px (compose_map CELL_W / CELL_H)
const ROAD_HALF := 70.0              ## a cell is road when its centre is closer than this to a path
const EDGE := 120.0                  ## paths start and end this far outside the battlefield
const BLEED := Vector2(320, 160)     ## painted scenery around the battlefield
const DENSITY := 1.5                 ## ground texels per layout px
const MIN_SEP := 330.0               ## two stretches of road never run closer than this (room for the slabs)
const SLOT_OFFSET := 165.0
const MAX_TRIES := 400
const STAGE_MAX := 100000            ## scaling is computed up to here; later stages reuse these (capped) values
const ALPHABET := "ABCDEFGHJKLMNPQRSTUVWXYZ23456789"  ## seeds: no I, O, 0, 1 (easy to read aloud and to type)
const ALL_CLASSES := ["cra", "feca", "osamodas", "enutrof", "iop", "sram", "xelor", "ecaflip", "eniripsa", "sadida", "sacrieur", "pandawa"]


# ------------------------------------------------------------------ seeds
static func new_seed() -> String:
	var s := ""
	for i in 8:
		s += ALPHABET[randi() % ALPHABET.length()]
	return s


## Whatever the player typed, as a seed: upper case letters and digits, 16 at most ("" when nothing is left).
static func normalize_seed(text: String) -> String:
	var out := ""
	for ch in text.to_upper():
		if (ch >= "A" and ch <= "Z") or (ch >= "0" and ch <= "9"):
			out += ch
	return out.substr(0, 16)


## FNV-1a over "seed:stage:salt" (64-bit integers wrap, which is what the hash wants): the same on every machine.
static func seed_value(seed_text: String, stage: int, salt: String) -> int:
	var h := 1469598103934665603
	for b in ("%s:%d:%s" % [seed_text, stage, salt]).to_utf8_buffer():
		h = (h ^ int(b)) * 1099511628211
	return h


static func rng_for(seed_text: String, stage: int, salt: String) -> RandomNumberGenerator:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value(seed_text, stage, salt)
	return rng


static func _pick(rng: RandomNumberGenerator, list: Array) -> Variant:
	return list[rng.randi() % list.size()]


static func _shuffle(rng: RandomNumberGenerator, list: Array) -> Array:
	var out := list.duplicate()
	for i in range(out.size() - 1, 0, -1):
		var j := rng.randi() % (i + 1)
		var t: Variant = out[i]
		out[i] = out[j]
		out[j] = t
	return out


## Weighted choice among {id: {weight}} entries allowed at this stage.
static func _weighted(rng: RandomNumberGenerator, table: Dictionary, ids: Array) -> String:
	var total := 0.0
	for id in ids:
		total += float(table[id].get("weight", 1))
	var r := rng.randf() * total
	for id in ids:
		r -= float(table[id].get("weight", 1))
		if r <= 0.0:
			return String(id)
	return String(ids.back())


# ------------------------------------------------------------------ stage identity
## Biome of a stage: every biome comes once per cycle, in an order drawn from the seed; never twice in a row.
static func biome_for(data: Dictionary, seed_text: String, stage: int) -> String:
	var ids: Array = data["biomes"].keys()
	var n := ids.size()
	var cycle := (stage - 1) / n
	var order := _shuffle(rng_for(seed_text, cycle, "biomes"), ids)
	if cycle > 0:
		var prev := _shuffle(rng_for(seed_text, cycle - 1, "biomes"), ids)
		if order[0] == prev[n - 1]:
			var t: Variant = order[0]
			order[0] = order[1]
			order[1] = t
	return String(order[(stage - 1) % n])


static func special_for(data: Dictionary, seed_text: String, stage: int) -> String:
	var every := int(data["stage"].get("special_every", 5))
	if every <= 0 or stage % every != 0:
		return ""
	return String(_pick(rng_for(seed_text, stage, "special"), data["specials"].keys()))


## Everything that scales with the stage, each on its own axis and each bounded (EX-235): total toughness
## (split between monster count and health), speed, pause between waves, spawn cadence, starting kamas and
## bounties. Health carries what the other axes cannot, up to hp_mult_max.
static func difficulty(data: Dictionary, stage: int, pacts: Array) -> Dictionary:
	var st: Dictionary = data["stage"]
	var s := float(clampi(stage, 1, STAGE_MAX) - 1)
	var cap := float(st["hp_mult_max"])
	var total := minf(float(st["difficulty_start"]) * (1.0 + float(st["difficulty_per_stage"]) * s) * pow(float(st["difficulty_growth"]), s), cap)
	var d := {
		"total": total,
		"count": minf(1.0 + float(st["count_per_stage"]) * s, float(st["count_max"])),
		"speed": minf(1.0 + float(st["speed_per_stage"]) * s, float(st["speed_max"])),
		"gap": maxf(float(st["gap_start"]) - float(st["gap_per_stage"]) * s, float(st["gap_min"])),
		"interval": maxf(1.0 - float(st["interval_per_stage"]) * s, float(st["interval_min"])),
		"kamas": minf(float(st["start_kamas"]) + float(st["kamas_per_stage"]) * s, float(st["kamas_max"])),
		"bounty": float(st["bounty_total"]) * minf(1.0 + float(st["bounty_per_stage"]) * s, float(st["bounty_max"])),
		"hp_cap": cap,
		"elites_add": 0, "affix_add": 0, "score": 0.0,
	}
	for pid in pacts:
		var p: Dictionary = data["pacts"].get(String(pid), {})
		d["count"] = float(d["count"]) * float(p.get("count", 1.0))
		d["total"] = minf(float(d["total"]) * float(p.get("count", 1.0)) * float(p.get("hp", 1.0)), cap)
		d["speed"] = float(d["speed"]) * float(p.get("speed", 1.0))
		d["kamas"] = float(d["kamas"]) * float(p.get("kamas", 1.0))
		d["elites_add"] = int(d["elites_add"]) + int(p.get("elites_add", 0))
		d["affix_add"] = int(d["affix_add"]) + int(p.get("affix_add", 0))
		d["score"] = float(d["score"]) + float(p.get("score", 0))
	return d


## Points earned by clearing a stage: later stages and pacts are worth more.
static func stage_score(data: Dictionary, stage: int, pacts: Array) -> int:
	return int(round(100.0 * float(mini(stage, STAGE_MAX)) * (1.0 + float(difficulty(data, 1, pacts)["score"]) / 100.0)))


# ------------------------------------------------------------------ geometry
static func _seg_dist(p: Vector2, a: Vector2, b: Vector2) -> float:
	var ab := b - a
	var t := clampf((p - a).dot(ab) / maxf(ab.length_squared(), 0.000001), 0.0, 1.0)
	return p.distance_to(a + ab * t)


static func _segments_cross(a: Vector2, b: Vector2, c: Vector2, d: Vector2) -> Variant:
	var r := b - a
	var s := d - c
	var den := r.cross(s)
	if absf(den) < 0.0001:
		return null
	var t := (c - a).cross(s) / den
	var u := (c - a).cross(r) / den
	if t <= 0.0 or t >= 1.0 or u <= 0.0 or u >= 1.0:
		return null
	return a + r * t


static func _seg_seg_dist(a: Vector2, b: Vector2, c: Vector2, d: Vector2) -> float:
	return minf(minf(_seg_dist(a, c, d), _seg_dist(b, c, d)), minf(_seg_dist(c, a, b), _seg_dist(d, a, b)))


static func _length(pts: PackedVector2Array) -> float:
	var l := 0.0
	for i in range(1, pts.size()):
		l += pts[i - 1].distance_to(pts[i])
	return l


## Distinct road segments of a set of paths (shared stretches counted once), optionally run on past both ends
## as the painted road does.
static func unique_segments(paths: Array, extend := 0.0) -> Array:
	var out: Array = []
	var seen := {}
	for p in paths:
		var pts: PackedVector2Array = p["points"]
		if extend > 0.0 and pts.size() >= 2:
			pts = pts.duplicate()
			var d0 := (pts[0] - pts[1]).normalized()
			var d1 := (pts[pts.size() - 1] - pts[pts.size() - 2]).normalized()
			pts.insert(0, pts[0] + d0 * extend)
			pts.append(pts[pts.size() - 1] + d1 * extend)
		for i in range(1, pts.size()):
			var a := pts[i - 1].round()
			var b := pts[i].round()
			var key := "%d,%d,%d,%d" % ([a.x, a.y, b.x, b.y] if (a.x < b.x or (a.x == b.x and a.y <= b.y)) else [b.x, b.y, a.x, a.y])
			if not seen.has(key):
				seen[key] = true
				out.append([pts[i - 1], pts[i]])
	return out


static func path_dist(p: Vector2, segs: Array) -> float:
	var best := INF
	for s in segs:
		best = minf(best, _seg_dist(p, s[0], s[1]))
	return best


## Geometric rules every layout obeys (EX-234). Returns the list of problems, empty when the layout is valid.
static func path_problems(paths: Array, w: float, h: float) -> Array:
	var out: Array = []
	if paths.is_empty():
		return ["aucun chemin"]
	for p in paths:
		var pts: PackedVector2Array = p["points"]
		var id := String(p["id"])
		if pts.size() < 2:
			out.append("%s : moins de deux points" % id)
			continue
		for end in [pts[0], pts[pts.size() - 1]]:
			if end.x > -EDGE + 1.0 and end.x < w + EDGE - 1.0:
				out.append("%s : une extrémité est dans le champ (%d, %d)" % [id, end.x, end.y])
			if end.y < 60.0 or end.y > h - 60.0:
				out.append("%s : une extrémité sort par le haut ou le bas (%d, %d)" % [id, end.x, end.y])
		for i in range(1, pts.size() - 1):
			if pts[i].x < 150.0 or pts[i].x > w - 150.0 or pts[i].y < 200.0 or pts[i].y > h - 230.0:
				out.append("%s : virage hors des marges (%d, %d)" % [id, pts[i].x, pts[i].y])
		for i in range(1, pts.size()):
			var d := pts[i] - pts[i - 1]
			if d.length() < 330.0:
				out.append("%s : tronçon trop court (%d px)" % [id, d.length()])
			if absf(d.x) < 1.0 or absf(absf(d.y / d.x) - 0.5) > 0.03:
				out.append("%s : tronçon hors des diagonales isométriques" % id)
		if _length(pts) < 2600.0:
			out.append("%s : chemin trop court (%d px)" % [id, _length(pts)])
		if _length(pts) > 11000.0:
			out.append("%s : chemin trop long (%d px)" % [id, _length(pts)])
	var segs := unique_segments(paths)
	for i in segs.size():
		for j in range(i + 1, segs.size()):
			var a: Vector2 = segs[i][0]
			var b: Vector2 = segs[i][1]
			var c: Vector2 = segs[j][0]
			var d: Vector2 = segs[j][1]
			var shared := Vector2.INF
			for e in [a, b]:
				for f in [c, d]:
					if e.distance_to(f) < 1.5:
						shared = e
			if shared != Vector2.INF:
				# two segments leaving the same corner (a bend, a junction): they must open, not overlap
				var r0 := ((b if a.distance_to(shared) < 1.5 else a) - shared).normalized()
				var r1 := ((d if c.distance_to(shared) < 1.5 else c) - shared).normalized()
				if r0.dot(r1) > cos(deg_to_rad(40.0)):
					out.append("deux tronçons se chevauchent à (%d, %d)" % [shared.x, shared.y])
				continue
			var x: Variant = _segments_cross(a, b, c, d)
			if x != null:
				var q: Vector2 = x
				if minf(minf(q.distance_to(a), q.distance_to(b)), minf(q.distance_to(c), q.distance_to(d))) < 400.0:
					out.append("croisement trop près d'un virage à (%d, %d)" % [q.x, q.y])
				continue
			if _seg_seg_dist(a, b, c, d) < MIN_SEP:
				out.append("deux tronçons trop proches (%d px)" % _seg_seg_dist(a, b, c, d))
	return out


static func crossings(paths: Array) -> int:
	var n := 0
	var segs := unique_segments(paths)
	for i in segs.size():
		for j in range(i + 1, segs.size()):
			if _segments_cross(segs[i][0], segs[i][1], segs[j][0], segs[j][1]) != null:
				n += 1
	return n


# ------------------------------------------------------------------ roads
## A road from `start` to x = x_end inside the band [top, bottom], made of isometric diagonals: plain bends
## and, when there is room, Z-shaped switchbacks (a stretch going back while it keeps climbing or descending).
## dir: +1 heads down the screen, -1 up. Returns an empty array when it runs out of room.
static func _zigzag(rng: RandomNumberGenerator, start: Vector2, x_end: float, top: float, bottom: float,
		dir0: int, switch_p: float) -> PackedVector2Array:
	var sx := signf(x_end - start.x)
	var pts := PackedVector2Array([start])
	var p := start
	var dir := dir0
	for guard in 40:
		var remaining := absf(x_end - p.x)
		var room := (bottom - p.y) if dir > 0 else (p.y - top)
		if room < 190.0:
			dir = -dir
			room = (bottom - p.y) if dir > 0 else (p.y - top)
		if remaining <= 1050.0:
			# last leg: straight out of the battlefield when it stays inside the band
			var y_end := p.y + dir * remaining * 0.5
			if y_end < top - 40.0 or y_end > bottom + 40.0:
				dir = -dir
				room = (bottom - p.y) if dir > 0 else (p.y - top)
				y_end = p.y + dir * remaining * 0.5
			if y_end >= top - 40.0 and y_end <= bottom + 40.0 and remaining >= 360.0:
				pts.append(Vector2(x_end, y_end))
				return pts
		var leg := minf(minf(rng.randf_range(460.0, 920.0), room * 2.0), remaining - 420.0)
		if leg < 360.0:
			return PackedVector2Array()
		p += Vector2(sx * leg, dir * leg * 0.5)
		pts.append(p)
		var room2 := (bottom - p.y) if dir > 0 else (p.y - top)
		if rng.randf() < switch_p and room2 >= 470.0 and absf(p.x - start.x) > 620.0:
			var back := rng.randf_range(420.0, minf(640.0, (room2 - 235.0) * 2.0))
			p += Vector2(-sx * back, dir * back * 0.5)
			pts.append(p)
		else:
			dir = -dir
	return PackedVector2Array()


static func _reversed(pts: PackedVector2Array) -> PackedVector2Array:
	var out := pts.duplicate()
	out.reverse()
	return out


## One attempt at an archetype; [] when the draw did not work out (the caller draws again).
static func _layout(rng: RandomNumberGenerator, arche: String, w: float, h: float) -> Array:
	var top := 230.0
	var bottom := h - 270.0
	var down := 1 if rng.randf() < 0.5 else -1
	var paths: Array = []
	match arche:
		"serpent":
			var pts := _zigzag(rng, Vector2(-EDGE, rng.randf_range(top + 40.0, bottom - 40.0)), w + EDGE, top, bottom, down, 0.6)
			if pts.is_empty() or _length(pts) < w * 1.7:
				return []
			paths = [{"id": "route", "points": pts}]
		"fourche", "delta":
			# the main road keeps to the upper part; the second one comes up from below and joins it at a low bend
			var main_bottom := bottom - 400.0
			var main := _zigzag(rng, Vector2(-EDGE, rng.randf_range(top + 40.0, main_bottom - 40.0)), w + EDGE, top, main_bottom, down, 0.3)
			if main.is_empty():
				return []
			var bends: Array = []
			for i in range(1, main.size() - 1):
				if main[i].y > main[i - 1].y and main[i].y > main[i + 1].y and main[i - 1].x < main[i].x and main[i + 1].x > main[i].x \
						and main[i].x > w * 0.3 and main[i].x < w * 0.64 and bottom - main[i].y >= 330.0:
					bends.append(i)
			if bends.is_empty():
				return []
			var at: int = _pick(rng, bends)
			var back := _zigzag(rng, main[at], -EDGE, main[at].y, bottom, 1, 0.15)
			if back.is_empty():
				return []
			var branch := _reversed(back)
			for i in range(at + 1, main.size()):
				branch.append(main[i])
			if arche == "fourche":
				paths = [{"id": "sentier", "points": main}, {"id": "raccourci", "points": branch}]
			else:
				paths = [{"id": "amont", "points": _reversed(main)}, {"id": "aval", "points": _reversed(branch)}]
		"double":
			var mid := (top + bottom) * 0.5
			var a := _zigzag(rng, Vector2(-EDGE, rng.randf_range(top + 30.0, mid - 240.0)), w + EDGE, top, mid - 200.0, down, 0.1)
			var b := _zigzag(rng, Vector2(-EDGE, rng.randf_range(mid + 240.0, bottom - 30.0)), w + EDGE, mid + 200.0, bottom, -down, 0.1)
			if a.is_empty() or b.is_empty():
				return []
			paths = [{"id": "nord", "points": a}, {"id": "sud", "points": b}]
		"croisement":
			# two roads drawn through each other: the northern one climbs then runs down across the field, the
			# southern one does the opposite, so they cross twice (a lozenge, then an X); one of them may bend
			# once more after the second crossing. Each crossing stays far from any bend.
			var a := rng.randf_range(400.0, 600.0)
			var c := rng.randf_range(400.0, 600.0)
			var cy := h * 0.5 + rng.randf_range(-40.0, 40.0)
			var lo := maxf(w - h + 300.0, 250.0 + a + c)
			var hi := minf(w - 560.0, h - 300.0 + a + c)
			if hi < lo:
				return []
			var cx := rng.randf_range(lo, hi)
			var pa := Vector2(cx - a, cy - a * 0.5)   # where the first road turns down
			var pb := Vector2(cx - c, cy + c * 0.5)   # where the second road turns up
			var ra := PackedVector2Array([Vector2(-EDGE, pa.y + (pa.x + EDGE) * 0.5), pa])
			var rb := PackedVector2Array([Vector2(-EDGE, pb.y - (pb.x + EDGE) * 0.5), pb])
			var bend := rng.randi() % 3
			var run := rng.randf_range(430.0, 620.0)
			if bend == 1 and cx + run < w - 420.0:
				var q := Vector2(cx + run, cy + run * 0.5)
				ra.append(q)
				ra.append(Vector2(w + EDGE, q.y - (w + EDGE - q.x) * 0.5))
			else:
				ra.append(Vector2(w + EDGE, cy + (w + EDGE - cx) * 0.5))
			if bend == 2 and cx + run < w - 420.0:
				var q := Vector2(cx + run, cy - run * 0.5)
				rb.append(q)
				rb.append(Vector2(w + EDGE, q.y + (w + EDGE - q.x) * 0.5))
			else:
				rb.append(Vector2(w + EDGE, cy - (w + EDGE - cx) * 0.5))
			paths = [{"id": "nord", "points": rb}, {"id": "sud", "points": ra}]
			if crossings(paths) < 1:
				return []
		_:
			return []
	# mirrors: the same shapes entering from the right, or upside down
	var flip_x := rng.randf() < 0.5
	var flip_y := rng.randf() < 0.5
	for p in paths:
		var pts: PackedVector2Array = p["points"]
		for i in pts.size():
			var q := pts[i]
			if flip_x:
				q.x = w - q.x
			if flip_y:
				q.y = top + bottom - q.y
			pts[i] = q.round()
		p["points"] = pts
	return paths if path_problems(paths, w, h).is_empty() else []


## Layouts valid at every field size, the last resort when no draw was accepted: a plain zigzag, and the
## same with a second road joining it at its first low bend. Drawn for the smallest field, centred vertically
## on taller ones; the last leg simply runs on to the right edge.
static func _template(arche: String, w: float, h: float) -> Array:
	var dy := (h - 1656.0) * 0.5
	var main := PackedVector2Array([Vector2(-EDGE, 500 + dy), Vector2(680, 900 + dy), Vector2(1400, 540 + dy), Vector2(2200, 940 + dy)])
	main.append(Vector2(w + EDGE, 940 + dy - (w + EDGE - 2200.0) * 0.5))
	if arche == "serpent":
		return [{"id": "route", "points": main}]
	var side := PackedVector2Array([Vector2(-EDGE, 1300 + dy)])
	for i in range(1, main.size()):
		side.append(main[i])
	return [{"id": "sentier", "points": main}, {"id": "raccourci", "points": side}]


## Chooses and draws the layout of a stage. Returns {archetype, paths, tries, fallback}.
static func layout(rng: RandomNumberGenerator, data: Dictionary, stage: int, w: float, h: float, forced := "") -> Dictionary:
	var allowed: Array = []
	for id in data["archetypes"]:
		if stage >= int(data["archetypes"][id].get("from_stage", 1)):
			allowed.append(id)
	var arche := forced if forced != "" else _weighted(rng, data["archetypes"], allowed)
	for i in MAX_TRIES:
		var paths := _layout(rng, arche, w, h)
		if not paths.is_empty():
			return {"archetype": arche, "paths": paths, "tries": i + 1, "fallback": false}
	var kind := "serpent" if arche == "serpent" else "fourche"
	return {"archetype": kind, "paths": _template(kind, w, h), "tries": MAX_TRIES, "fallback": true}


# ------------------------------------------------------------------ road cells and build slots
static func cell_center(c: Vector2i) -> Vector2:
	return Vector2(float(c.x - c.y) * CELL.x * 0.5, float(c.x + c.y) * CELL.y * 0.5)


static func to_lattice(p: Vector2) -> Vector2:
	return Vector2(p.x / CELL.x + p.y / CELL.y, p.y / CELL.y - p.x / CELL.x)


## Road cells on the isometric lattice (cell (u, v) is the unit square around integer lattice coordinates):
## the composer's rule, a cell is road when its centre is within ROAD_HALF of a path. Returns {Vector2i: true}.
static func road_cells(paths: Array, w: float, h: float) -> Dictionary:
	var segs := unique_segments(paths, 900.0)
	var lo := Vector2(-BLEED.x - 140.0, -BLEED.y - 80.0)
	var hi := Vector2(w + BLEED.x + 140.0, h + BLEED.y + 80.0)
	var corners := [to_lattice(lo), to_lattice(hi), to_lattice(Vector2(lo.x, hi.y)), to_lattice(Vector2(hi.x, lo.y))]
	var u0 := 1 << 30
	var u1 := -(1 << 30)
	var v0 := 1 << 30
	var v1 := -(1 << 30)
	for c in corners:
		u0 = mini(u0, floori(c.x))
		u1 = maxi(u1, ceili(c.x))
		v0 = mini(v0, floori(c.y))
		v1 = maxi(v1, ceili(c.y))
	var out := {}
	for s in segs:
		# only the cells around each segment are tested
		var a: Vector2 = s[0]
		var b: Vector2 = s[1]
		var la := to_lattice(a)
		var lb := to_lattice(b)
		for u in range(maxi(u0, floori(minf(la.x, lb.x)) - 2), mini(u1, ceili(maxf(la.x, lb.x)) + 2) + 1):
			for v in range(maxi(v0, floori(minf(la.y, lb.y)) - 2), mini(v1, ceili(maxf(la.y, lb.y)) + 2) + 1):
				var c := Vector2i(u, v)
				if out.has(c):
					continue
				var p := cell_center(c)
				if p.x < lo.x or p.x > hi.x or p.y < lo.y or p.y > hi.y:
					continue
				if _seg_dist(p, a, b) < ROAD_HALF:
					out[c] = true
	return out


const SLAB_HALF := 0.71   ## slab top face half side, lattice units (compose_map SLAB_HALF_ISO)
const CELL_HALF := 0.51
const SLOT_GAP := 0.32    ## grass between a slab and the road, lattice units (EX-120)


static func _slab_gap_at(p: Vector2, cells: Array) -> float:
	var l := to_lattice(p)
	var s := SLAB_HALF + CELL_HALF
	var best := INF
	for c: Vector2i in cells:
		var du := absf(l.x - float(c.x)) - s
		var dv := absf(l.y - float(c.y)) - s
		var d := maxf(du, dv) if (du <= 0.0 and dv <= 0.0) else Vector2(maxf(du, 0.0), maxf(dv, 0.0)).length()
		best = minf(best, d)
	return best


## Edge-to-edge distance between a slab (top face and plinth) and the road, lattice units.
static func slab_gap(p: Vector2, cells: Array) -> float:
	return minf(_slab_gap_at(p, cells), _slab_gap_at(p + Vector2(0, 20), cells))


static func _faces_road(p: Vector2, cells: Array, gap: float) -> bool:
	var s := SLAB_HALF + CELL_HALF
	for q in [p, p + Vector2(0, 20)]:
		var l := to_lattice(q)
		for c: Vector2i in cells:
			var du := absf(l.x - float(c.x)) - s
			var dv := absf(l.y - float(c.y)) - s
			if minf(du, dv) <= 0.0 and maxf(du, dv) <= gap + 0.04:
				return true
	return false


static func slot_in_bounds(p: Vector2, w: float, h: float) -> bool:
	if p.x <= 140.0 or p.x >= w - 120.0 or p.y <= 190.0 or p.y >= h - 120.0:
		return false
	return not (p.x < 330.0 and p.y > h - 260.0)  # the spell bar's corner stays clear


## Build slots on both sides of every stretch of road (the composer's auto_slots), then each one is moved to
## the nearest spot standing at the standard gap from the road, facing one of its straight edges.
static func build_slots(paths: Array, cells_dict: Dictionary, w: float, h: float, spacing: float) -> Array:
	var segs := unique_segments(paths)
	var cands: Array = []
	for s in segs:
		var a: Vector2 = s[0]
		var b: Vector2 = s[1]
		var length := a.distance_to(b)
		var n := (b - a) / length
		var normal := Vector2(-n.y, n.x)
		var k := maxi(1, int(length / 300.0))
		for j in k:
			var q := a.lerp(b, (float(j) + 0.5) / float(k))
			for side in [-1.0, 1.0]:
				cands.append(q + Vector2(normal.x * SLOT_OFFSET * side, normal.y * SLOT_OFFSET * side * 0.8))
	var rough: Array = []
	for c: Vector2 in cands:
		if not slot_in_bounds(c, w, h) or path_dist(c, segs) < SLOT_OFFSET * 0.78:
			continue
		var free := true
		for o: Vector2 in rough:
			if o.distance_to(c) < spacing:
				free = false
				break
		if free:
			rough.append(c)
	var all_cells: Array = cells_dict.keys()
	var out: Array = []
	for i in rough.size():
		var s0: Vector2 = rough[i]
		var l0 := to_lattice(s0)
		var near: Array = []
		for c: Vector2i in all_cells:
			if absf(float(c.x) - l0.x) < 5.5 and absf(float(c.y) - l0.y) < 5.5:
				near.append(c)
		var others: Array = out + rough.slice(i + 1)
		var best := Vector2.INF
		for r in range(0, 241, 6):
			var ring: Array = [s0]
			if r > 0:
				ring = []
				for k in 40:
					ring.append(s0 + Vector2(cos(k * TAU / 40.0) * r, sin(k * TAU / 40.0) * r * 0.5))
			var scored: Array = []
			for q: Vector2 in ring:
				var g := slab_gap(q, near)
				if absf(g - SLOT_GAP) <= 0.02:
					scored.append([absf(g - SLOT_GAP), q, g])
			scored.sort_custom(func(x, y): return x[0] < y[0])
			for sc in scored:
				var q: Vector2 = (sc[1] as Vector2).round()
				if not slot_in_bounds(q, w, h) or not _faces_road(q, near, float(sc[2])):
					continue
				var clear := true
				for o: Vector2 in others:
					if o.distance_to(q) < spacing * 0.75:
						clear = false
						break
				if clear:
					best = q
					break
			if best != Vector2.INF:
				break
		if best != Vector2.INF:
			out.append(best.round())
	return out


# ------------------------------------------------------------------ scenery
## Scatters the biome's trees, rocks, bushes and props (standing, depth-sorted) and its ground details, never on
## a road, a slab or a map element. Returns {decor: [...], details: [...]} with {t, x, y, flip, cat[, scale]}.
static func scatter(rng: RandomNumberGenerator, biome: Dictionary, paths: Array, slots: Array, keep_clear: Array, w: float, h: float) -> Dictionary:
	var segs := unique_segments(paths, 900.0)
	var area := (w * h) / (3200.0 * 1800.0)
	var decor: Array = []
	var taken: Array = []  # [position, radius]
	for s: Vector2 in slots:
		taken.append([s, 150.0])
	for k: Vector2 in keep_clear:
		taken.append([k, 170.0])
	for cat in ["trees", "props", "rocks", "bushes"]:
		var def: Dictionary = biome["decor"].get(cat, {})
		var tiles: Array = def.get("tiles", [])
		if tiles.is_empty():
			continue
		var want := int(round(float(def.get("count", 0)) * area))
		var rad := float(def.get("radius", 80))
		var placed := 0
		for attempt in want * 40:
			if placed >= want:
				break
			var p := Vector2(rng.randf_range(-BLEED.x + 30.0, w + BLEED.x - 30.0), rng.randf_range(-BLEED.y + 90.0, h + BLEED.y - 10.0))
			if path_dist(p, segs) < float(def.get("clear", 200)):
				continue
			var free := true
			for t in taken:
				var o: Vector2 = t[0]
				if Vector2(p.x - o.x, (p.y - o.y) * 1.6).length() < float(t[1]) + rad * 0.6:
					free = false
					break
			if not free:
				continue
			var d := {"t": String(_pick(rng, tiles)), "x": roundf(p.x), "y": roundf(p.y), "flip": rng.randf() < 0.5, "cat": cat}
			if def.has("scale"):
				d["scale"] = rng.randf_range(float(def["scale"][0]), float(def["scale"][1]))
			decor.append(d)
			taken.append([p, rad * 0.6])
			placed += 1
	var details: Array = []
	var ddef: Dictionary = biome["decor"].get("details", {})
	var dtiles: Array = ddef.get("tiles", [])
	if not dtiles.is_empty():
		for i in int(round(float(ddef.get("count", 0)) * area)) * 2:
			if details.size() >= int(round(float(ddef.get("count", 0)) * area)):
				break
			var p := Vector2(rng.randf_range(-BLEED.x, w + BLEED.x), rng.randf_range(-BLEED.y, h + BLEED.y))
			if path_dist(p, segs) < float(ddef.get("clear", 130)):
				continue
			var on_slab := false
			for s: Vector2 in slots:
				if Vector2(p.x - s.x, (p.y - s.y) * 1.6).length() < 135.0:
					on_slab = true
					break
			if not on_slab:
				details.append({"t": String(_pick(rng, dtiles)), "x": roundf(p.x), "y": roundf(p.y), "flip": rng.randf() < 0.5, "cat": "details"})
	return {"decor": decor, "details": details}


# ------------------------------------------------------------------ waves
static func ehp(m: Dictionary) -> float:
	var res: Array = m.get("res", [0, 0, 0, 0, 0])
	var mean := 0.0
	for r in res:
		mean += float(r)
	mean /= maxf(float(res.size()), 1.0)
	return float(m["hp"]) / (1.0 - clampf(mean, -50.0, 60.0) / 100.0)


## The biome's monsters by role: swarm (frail or fast), line, heavy, flying.
static func roles(biome: Dictionary, monsters: Dictionary) -> Dictionary:
	var out := {"swarm": [], "line": [], "heavy": [], "flying": []}
	var by_ehp: Array = []
	for id in biome["monsters"]:
		var m: Dictionary = monsters[id]
		var e := ehp(m)
		by_ehp.append([e, id])
		if m.get("flying", false):
			out["flying"].append(id)
		if e < 160.0 or float(m.get("speed", 60)) >= 95.0:
			out["swarm"].append(id)
		elif e >= 430.0:
			out["heavy"].append(id)
		else:
			out["line"].append(id)
	by_ehp.sort_custom(func(a, b): return a[0] < b[0])
	# stand-ins for a missing role are taken among the monsters that call no one, when there are any
	var quiet: Array = by_ehp.filter(func(e): return not _summons(monsters[e[1]]))
	if quiet.size() >= 2:
		by_ehp = quiet
	if out["swarm"].is_empty():
		out["swarm"] = [by_ehp[0][1], by_ehp[mini(1, by_ehp.size() - 1)][1]]
	if out["heavy"].is_empty():
		out["heavy"] = [by_ehp[by_ehp.size() - 1][1], by_ehp[maxi(0, by_ehp.size() - 2)][1]]
	if out["line"].is_empty():
		for e in by_ehp:
			out["line"].append(e[1])
	return out


const SUMMONERS_MAX := 3


static func _summons(m: Dictionary) -> bool:
	for ab in m.get("abilities", []):
		if String(ab["type"]) == "summon":
			return true
	return false


const ROLE_COUNT := {"swarm": 1.6, "line": 1.0, "heavy": 0.55, "flying": 1.3}
const ROLE_INTERVAL := {"swarm": 0.55, "line": 1.1, "heavy": 2.0, "flying": 0.8}
## Roles of the groups of each regular wave ("mini" = one of the biome's mini-bosses).
const WAVE_PLAN := [
	["swarm"], ["line", "swarm"], ["line", "line"], ["heavy", "swarm"], ["mini", "line", "swarm"],
	["heavy", "line"], ["swarm", "heavy", "swarm"], ["mini", "heavy", "line"], ["heavy", "line", "swarm"],
]


static func _path_for(rng: RandomNumberGenerator, arche: String, ids: Array, role: String, gi: int, first: int) -> String:
	if ids.size() < 2:
		return String(ids[0])
	if arche == "fourche":
		# as in the campaign: the heavy ones keep to the long road, the light ones take the shortcut
		if role in ["heavy", "mini", "boss"]:
			return String(ids[0])
		if role in ["swarm", "flying"]:
			return String(ids[1]) if rng.randf() < 0.5 else String(ids[0])
		return String(ids[1]) if rng.randf() < 0.3 else String(ids[0])
	return String(ids[(gi + first) % ids.size()])


## Elite affixes for one monster: distinct, never an ability the monster already has.
static func _draw_affixes(rng: RandomNumberGenerator, data: Dictionary, m: Dictionary, n: int) -> Array:
	var have := {}
	for ab in m.get("abilities", []):
		have[String(ab["type"])] = true
	var pool: Array = []
	for id in data["affixes"]:
		var a: Dictionary = data["affixes"][id]
		if a.get("ground_only", false) and m.get("flying", false):
			continue
		if a.has("ability") and have.has(String(a["ability"]["type"])):
			continue
		pool.append(id)
	pool = _shuffle(rng, pool)
	var out: Array = []
	for id in pool:
		if out.size() >= n:
			break
		var a: Dictionary = data["affixes"][id]
		if a.has("ability"):
			var t := String(a["ability"]["type"])
			if have.has(t):
				continue
			have[t] = true
		out.append(id)
	return out


## The group modifiers ("mods") of an elite or a boss variant: what Enemy.apply_mods reads.
static func mods_for(data: Dictionary, table: String, ids: Array, swarm_id: String) -> Dictionary:
	var mods := {"hp": 1.0, "speed": 1.0, "res": 0, "scale": 1.0, "lives": 0, "abilities": [], "names": [], "colors": []}
	for id in ids:
		var a: Dictionary = data[table][id]
		mods["hp"] = float(mods["hp"]) * float(a.get("hp", 1.0))
		mods["speed"] = float(mods["speed"]) * float(a.get("speed", 1.0))
		mods["res"] = int(mods["res"]) + int(a.get("res", 0))
		mods["scale"] = float(mods["scale"]) * float(a.get("scale", 1.0))
		mods["lives"] = int(mods["lives"]) + int(a.get("lives", 0))
		mods["names"].append(String(a["name"]))
		mods["colors"].append(String(a.get("color", "ffd34a")))
		if a.has("ability"):
			var ab: Dictionary = a["ability"].duplicate(true)
			if String(ab.get("creature", "")) == "@swarm":
				ab["creature"] = swarm_id
			mods["abilities"].append(ab)
	return mods


## What a monster asks of the defence, for the wave budgets: its effective health, weighted by its pace (a
## fast monster spends less time under the towers' fire: the same health is harder to take down) and a little
## more when it flies (summons cannot hold it). The reference pace is the Plage de Corail's monsters'.
## Monsters it calls or splits into are part of what it sends: they are counted with it (they appear with the
## wave's health level, so leaving them out made summoners far tougher than their budget said).
static func threat(m: Dictionary, monsters: Dictionary = {}) -> float:
	var own := ehp(m) * pow(maxf(float(m.get("speed", 60)), 20.0) / 46.0, 0.6) * (1.15 if m.get("flying", false) else 1.0)
	for ab in m.get("abilities", []):
		var c: Dictionary = monsters.get(String(ab.get("creature", "")), {})
		if c.is_empty():
			continue
		if String(ab["type"]) == "split":
			own += float(ab.get("count", 2)) * threat(c)
		elif String(ab["type"]) == "summon":
			var casts := clampf((70.0 if m.get("boss", false) else 24.0) / maxf(float(ab.get("every", 12)), 1.0), 0.5, 6.0)
			own += casts * float(ab.get("count", 1)) * threat(c) * 0.7
	return own


static func _group_ehp(g: Dictionary, monsters: Dictionary) -> float:
	var mods: Dictionary = g.get("mods", {})
	return threat(monsters[g["monster"]], monsters) * float(g["count"]) * float(mods.get("hp", 1.0)) * pow(float(mods.get("speed", 1.0)), 0.6)


## The waves of a stage. Each regular wave has an effective-health budget on a rising curve; the count of
## monsters follows the stage's count axis and the wave's own shape (rush, colossi...), health takes the rest.
static func waves(rng: RandomNumberGenerator, data: Dictionary, monsters: Dictionary, biome: Dictionary, stage: int,
		diff: Dictionary, arche: String, path_ids: Array, special: Dictionary) -> Array:
	var st: Dictionary = data["stage"]
	var rl := roles(biome, monsters)
	var swarm_id := String(rl["swarm"][0])
	var n_waves := int(st["waves"])
	var curve: Array = st["wave_curve"]
	# a layout with several fronts splits the defence: its waves are a little lighter, a single long road's heavier
	var ref := float(st["wave_ref_ehp"]) * float(diff["total"]) * float(special.get("budget", 1.0)) * float(data["archetypes"].get(arche, {}).get("budget", 1.0))
	var cap := int(st["monsters_per_wave_max"])
	var first_path := rng.randi() % 2
	var interval_k := float(diff["interval"])
	var gap := float(diff["gap"]) * float(special.get("gap", 1.0))
	# which regular waves carry a modifier (never the first one)
	var mod_ids: Array = []
	for id in data["wave_mods"]:
		var md: Dictionary = data["wave_mods"][id]
		if path_ids.size() < int(md.get("needs_paths", 1)):
			continue
		if md.get("roles", []) == ["flying"] and rl["flying"].is_empty():
			continue
		mod_ids.append(id)
	var mod_at := {}
	var slots_for_mods := _shuffle(rng, range(1, n_waves))
	for k in mini(clampi(1 + stage / 4, 1, 4), slots_for_mods.size()):
		mod_at[int(slots_for_mods[k])] = _weighted(rng, data["wave_mods"], mod_ids)
	var out: Array = []
	var raws: Array = []
	var budgets: Array = []
	for i in n_waves:
		var md: Dictionary = data["wave_mods"].get(String(mod_at.get(i, "")), {})
		var plan: Array = WAVE_PLAN[i % WAVE_PLAN.size()].duplicate()
		if md.has("roles"):
			var only: Array = md["roles"]
			plan = plan.filter(func(r): return r != "mini").map(func(_r): return only[rng.randi() % only.size()])
			if plan.size() < 2:
				plan.append(only[0])
		var t := float(i) / maxf(float(n_waves - 1), 1.0)
		var budget := ref * (float(curve[0]) + float(curve[1]) * pow(t, float(curve[2]))) * float(md.get("budget", 1.0))
		var base_n := (6.0 + 1.6 * float(i)) * float(diff["count"]) * float(md.get("count", 1.0)) / float(plan.size())
		var groups: Array = []
		var used := {}
		var summoners := 0
		for gi in plan.size():
			var role := String(plan[gi])
			var g := {"interval": 1.0, "delay": 0.0 if md.get("sync", false) else float(gi) * rng.randf_range(4.0, 6.0)}
			if role == "mini":
				g["monster"] = String(_pick(rng, biome["minibosses"]))
				g["count"] = clampi(1 + stage / 8, 1, 3)
				g["interval"] = 5.0 * interval_k
				g["fixed"] = true
			else:
				var pool: Array = rl[role].filter(func(id): return not used.has(id))
				if pool.is_empty():
					pool = rl[role]
				if summoners > 0:
					# one group of summoners per wave at most: another monster of the biome takes the place
					var calm: Array = pool.filter(func(id): return not _summons(monsters[id]))
					if calm.is_empty():
						calm = rl[role].filter(func(id): return not _summons(monsters[id]))
					if calm.is_empty():
						calm = (rl["line"] + rl["heavy"] + rl["swarm"]).filter(func(id): return not _summons(monsters[id]) and not used.has(id))
					if not calm.is_empty():
						pool = calm
				g["monster"] = String(_pick(rng, pool))
				g["count"] = maxi(1, int(round(base_n * float(ROLE_COUNT[role]))))
				if _summons(monsters[g["monster"]]):
					# a crowd of summoners floods the road with what they call: a handful per group, as in the campaign
					g["count"] = mini(int(g["count"]), SUMMONERS_MAX)
					g["fixed"] = true
					summoners += 1
				g["interval"] = float(ROLE_INTERVAL[role]) * interval_k * float(md.get("interval", 1.0))
			used[g["monster"]] = true
			g["path"] = _path_for(rng, arche, path_ids, role, gi, first_path)
			g["role"] = role
			var gm := {}
			if md.has("speed"):
				gm["speed"] = float(md["speed"])
			if md.has("res"):
				gm["res"] = int(md["res"])
			if md.has("bounty"):
				gm["bounty"] = float(md["bounty"])
			if not gm.is_empty():
				g["mods"] = gm
			groups.append(g)
		# elites: a few monsters of the wave carry affixes (more of them, with more affixes, as stages go by)
		var n_el := int(0.3 + 0.25 * float(stage) + 0.2 * float(i)) + int(diff["elites_add"])
		n_el = mini(int(round(float(n_el) * float(md.get("elites", 1.0)) * float(special.get("elites", 1.0)))), 8)
		var n_affix := mini(1 + (1 if stage >= 6 else 0) + (1 if stage >= 14 else 0) + int(diff["affix_add"]), 3)
		var hosts: Array = groups.filter(func(g): return String(g["role"]) != "mini" and not _summons(monsters[g["monster"]]))
		if hosts.is_empty():
			hosts = groups.filter(func(g): return String(g["role"]) != "mini")
		var packs := mini(2, n_el)
		for k in packs:
			if hosts.is_empty():
				break
			var host: Dictionary = hosts[rng.randi() % hosts.size()]
			var m: Dictionary = monsters[host["monster"]]
			var aff := _draw_affixes(rng, data, m, n_affix)
			if aff.is_empty():
				continue
			var em := mods_for(data, "affixes", aff, swarm_id if swarm_id != String(host["monster"]) else String(rl["swarm"].back()))
			for key in host.get("mods", {}):
				if key == "speed":
					em["speed"] = float(em["speed"]) * float(host["mods"]["speed"])
				elif key == "res":
					em["res"] = int(em["res"]) + int(host["mods"]["res"])
			em["elite"] = true
			em["bounty"] = 2.5 * float(host.get("mods", {}).get("bounty", 1.0))
			var count := n_el / packs + (1 if k < n_el % packs else 0)
			groups.append({"monster": host["monster"], "count": count, "interval": 2.6 * interval_k, "delay": float(host["delay"]) + rng.randf_range(1.5, 4.0),
				"path": host["path"], "role": "elite", "fixed": true, "mods": em})
		var raw := 0.0
		for g in groups:
			raw += _group_ehp(g, monsters)
		out.append({"groups": groups, "next_after": roundf((gap + 0.4 * float(i)) * 10.0) / 10.0})
		if not md.is_empty():
			out[i]["label"] = String(md["name"])
			out[i]["label_desc"] = String(md["desc"])
		raws.append(raw)
		budgets.append(budget)
	# one health level for the whole stage, then each wave's counts lean toward its own budget
	var sum_b := 0.0
	var sum_r := 0.0
	for i in n_waves:
		sum_b += float(budgets[i])
		sum_r += float(raws[i])
	var level_hp := sum_b / maxf(sum_r, 1.0)
	for i in n_waves:
		var w: Dictionary = out[i]
		var f := clampf((float(budgets[i]) / level_hp) / maxf(float(raws[i]), 1.0), 0.6, 1.6)
		var total := 0
		var raw := 0.0
		for g in w["groups"]:
			if not g.get("fixed", false):
				g["count"] = maxi(1, int(round(float(g["count"]) * f)))
			total += int(g["count"])
		if total > cap:
			for g in w["groups"]:
				if not g.get("fixed", false):
					g["count"] = maxi(1, int(float(g["count"]) * float(cap) / float(total)))
		for g in w["groups"]:
			raw += _group_ehp(g, monsters)
		w["hp_mult"] = minf(float(budgets[i]) / maxf(raw, 1.0), float(diff["hp_cap"]))
	# the boss wave: the biome's boss (with a variant from stage 2 on) and its escort
	var boss_id := String(_pick(rng, biome["bosses"]))
	var variants: Array = []
	if stage >= 2:
		var allowed: Array = []
		for id in data["boss_variants"]:
			if stage >= int(data["boss_variants"][id].get("from_stage", 2)):
				allowed.append(id)
		allowed = _shuffle(rng, allowed)
		variants = allowed.slice(0, 2 if stage >= 12 else 1)
	var bm := mods_for(data, "boss_variants", variants, swarm_id)
	var twins := false
	var escort_k := 1.0
	for id in variants:
		twins = twins or bool(data["boss_variants"][id].get("twins", false))
		escort_k *= float(data["boss_variants"][id].get("escort", 1.0))
	var n_boss := maxi(2 if twins else 1, int(special.get("bosses", 1)))
	var escort_budget := float(st.get("boss_escort_share", 1.0)) * ref * escort_k
	var escorts: Array = []
	var plan_b := ["line", "heavy", "swarm"]
	var raw_e := 0.0
	for gi in plan_b.size():
		var role := String(plan_b[gi])
		var g := {"monster": String(_pick(rng, rl[role])), "count": maxi(1, int(round(3.0 * float(diff["count"]) * escort_k * float(ROLE_COUNT[role])))),
			"interval": float(ROLE_INTERVAL[role]) * interval_k, "delay": 4.0 + float(gi) * 5.0,
			"path": _path_for(rng, arche, path_ids, role, gi, first_path), "role": role}
		escorts.append(g)
		raw_e += _group_ehp(g, monsters)
	var escort_hp := minf(escort_budget / maxf(raw_e, 1.0), float(diff["hp_cap"]))
	var boss_target := float(st["boss_hp_share"]) * ref * float(bm["hp"]) / (1.0 if not twins else 1.0)
	bm["hp"] = minf(boss_target / threat(monsters[boss_id], monsters), float(diff["hp_cap"])) / escort_hp
	bm["boss_variant"] = true
	var boss_group := {"monster": boss_id, "count": n_boss, "interval": 9.0, "delay": 0.0, "path": String(path_ids[0]), "role": "boss", "fixed": true, "mods": bm}
	var bw := {"boss": true, "groups": [boss_group] + escorts, "hp_mult": escort_hp}
	if not variants.is_empty():
		bw["label"] = " · ".join(PackedStringArray(bm["names"]))
		bw["label_desc"] = "Variante de boss"
	out.append(bw)
	return out


## Total bounty the waves would pay at the monsters' listed bounties (elite and wave bonuses included).
static func raw_bounty(wave_list: Array, monsters: Dictionary) -> float:
	var total := 0.0
	for w in wave_list:
		for g in w["groups"]:
			total += float(monsters[g["monster"]].get("bounty", 1)) * float(g["count"]) * float(g.get("mods", {}).get("bounty", 1.0))
	return total


# ------------------------------------------------------------------ the stage
## Builds the whole stage. `monsters` is DB.monsters. The result is a map dictionary Level can play; its
## "ultimate" block describes the stage (seed, biome, archetype, special, generation diagnostics).
static func build_stage(data: Dictionary, monsters: Dictionary, seed_text: String, stage: int, pacts: Array) -> Dictionary:
	var rng := rng_for(seed_text, stage, "carte")
	var biome_id := biome_for(data, seed_text, stage)
	var biome: Dictionary = data["biomes"][biome_id]
	var special_id := special_for(data, seed_text, stage)
	var special: Dictionary = data["specials"].get(special_id, {})
	var diff := difficulty(data, stage, pacts)
	var size: Array = _pick(rng, data["field_sizes"])
	var w := float(size[0])
	var h := float(size[1])
	var lay := layout(rng, data, stage, w, h, String(special.get("archetype", "")))
	var paths: Array = lay["paths"]
	var cells := road_cells(paths, w, h)
	var spacing := rng.randf_range(225.0, 275.0) * float(special.get("slot_spacing", 1.0))
	var slots := build_slots(paths, cells, w, h, spacing)
	var want_slots := 10 if special.has("slot_spacing") else 14
	for i in 4:
		if slots.size() >= want_slots:
			break
		spacing *= 0.86  # too few slabs to defend the stage: they are set closer together
		slots = build_slots(paths, cells, w, h, spacing)
	# map elements: one or two of the biome's, on a road, away from both ends
	var interactives: Array = []
	var keep_clear: Array = []
	var kinds: Array = _shuffle(rng, biome.get("interactives", []))
	for k in mini(kinds.size(), 1 + (1 if rng.randf() < 0.4 else 0)):
		var def: Dictionary = data["interactives"][String(kinds[k])].duplicate(true)
		var pid := String(paths[k % paths.size()]["id"])
		def["id"] = "%s_%d" % [kinds[k], k]
		def["at_path"] = [pid, rng.randf_range(0.38, 0.72), 0]
		interactives.append(def)
	var sc := scatter(rng, biome, paths, slots, keep_clear, w, h)
	var path_ids: Array = []
	var path_list: Array = []
	for p in paths:
		path_ids.append(String(p["id"]))
		var pts: Array = []
		for q: Vector2 in p["points"]:
			pts.append([q.x, q.y])
		path_list.append({"id": String(p["id"]), "width": 70, "points": pts})
	var wave_list := waves(rng_for(seed_text, stage, "vagues"), data, monsters, biome, stage, diff, String(lay["archetype"]), path_ids, special)
	var slot_list: Array = []
	for s: Vector2 in slots:
		slot_list.append([s.x, s.y])
	var specials_slots := {}
	if slots.size() >= 6:
		var order := _shuffle(rng, range(slots.size()))
		specials_slots[str(order[0])] = "range"
		specials_slots[str(order[1])] = "damage"
	var music := String(_pick(rng, biome["music"]))
	# the ground is one large painting per biome: each stage shows its own window of it
	var gf: Array = data["ground_field"]
	var need := Vector2((w + BLEED.x * 2.0) * DENSITY, (h + BLEED.y * 2.0) * DENSITY)
	var full := Vector2((float(gf[0]) + BLEED.x * 2.0) * DENSITY, (float(gf[1]) + BLEED.y * 2.0) * DENSITY)
	var off := Vector2(floorf(rng.randf() * maxf(full.x - need.x, 0.0)), floorf(rng.randf() * maxf(full.y - need.y, 0.0)))
	var cell_list: Array = []
	for c: Vector2i in cells:
		cell_list.append([c.x, c.y])
	var arche_def: Dictionary = data["archetypes"][lay["archetype"]]
	var title := I18n.t("Étape %d — %s") % [stage, biome["name"]]
	var raw_b := raw_bounty(wave_list, monsters)
	return {
		"id": "ultimate", "name": title, "region": I18n.t("Mode Ultime"),
		"desc": "%s. %s" % [arche_def["name"], arche_def["desc"]] + (I18n.t("  Défi « %s » : %s") % [special["name"], special["desc"]] if not special.is_empty() else ""),
		"music": music, "music_boss": music + "_boss",
		"background": "res://assets/gen/ultimate/%s_ground.png" % biome_id, "background_density": DENSITY,
		"background_origin": [-BLEED.x, -BLEED.y], "background_region": [off.x, off.y, need.x, need.y],
		"start_kamas": int(round(float(diff["kamas"]) * float(special.get("kamas", 1.0)))), "lives": int(data["stage"]["lives"]),
		"hp_mult": 1.0, "speed_mult": float(diff["speed"]) * float(special.get("speed", 1.0)),
		"bounty_mult": clampf(float(diff["bounty"]) / maxf(raw_b, 1.0), 0.05, 50.0),
		"classes": ALL_CLASSES, "field": [w, h], "paths": path_list, "slots": slot_list, "special_slots": specials_slots,
		"waves": wave_list, "item_every": 3, "critters": biome.get("critters", {}), "ambient": biome.get("ambient", {}),
		"interactives": interactives,
		"slot_tint": biome.get("slot_tint", [1.0, 1.0, 1.0]),
		"terrain": {"biome": biome_id, "road": "res://assets/gen/ultimate/%s_road.png" % biome_id, "road_tile": data["road_tile"],
			"cells": cell_list, "fringe": bool(biome.get("fringe", true)), "tint": biome.get("tint", {}),
			"decor": sc["decor"], "details": sc["details"]},
		"ultimate": {"seed": seed_text, "stage": stage, "biome": biome_id, "biome_name": String(biome["name"]),
			"archetype": String(lay["archetype"]), "archetype_name": String(arche_def["name"]),
			"special": special_id, "special_name": String(special.get("name", "")), "special_desc": String(special.get("desc", "")),
			"pacts": pacts.duplicate(), "tries": int(lay["tries"]), "fallback": bool(lay["fallback"]), "slot_spacing": spacing},
	}


# ------------------------------------------------------------------ measure against a campaign map
## A map as [wealth before the wave, strength of the wave] points: wealth is the starting kamas plus the
## bounties of the waves before; strength is UltimateGen.threat (health weighted by pace, summons included).
static func wealth_curve(m: Dictionary, monsters: Dictionary) -> Array:
	var out: Array = []
	var wealth := float(m["start_kamas"])
	for w in m["waves"]:
		var strength := 0.0
		var bounty := 0.0
		for g in w["groups"]:
			var mods: Dictionary = g.get("mods", {})
			var mon: Dictionary = monsters[g["monster"]]
			strength += threat(mon, monsters) * float(g["count"]) * float(mods.get("hp", 1.0)) * pow(float(mods.get("speed", 1.0)), 0.6)
			bounty += float(mon.get("bounty", 1)) * float(g["count"]) * float(mods.get("bounty", 1.0)) * float(m.get("bounty_mult", 1.0))
		out.append([wealth, strength * float(m.get("hp_mult", 1.0)) * float(w.get("hp_mult", 1.0)) * pow(float(m.get("speed_mult", 1.0)), 0.6)])
		wealth += bounty
	return out


## Strength the reference map sends when the player has this much wealth (linear between its waves).
static func at_wealth(curve: Array, wealth: float) -> float:
	if wealth <= float(curve[0][0]):
		return float(curve[0][1])
	for i in range(1, curve.size()):
		if wealth <= float(curve[i][0]):
			var t := (wealth - float(curve[i - 1][0])) / maxf(float(curve[i][0]) - float(curve[i - 1][0]), 1.0)
			return lerpf(float(curve[i - 1][1]), float(curve[i][1]), t)
	return float(curve.back()[1])


## How much a stage 1 sends compared with a campaign map, at equal wealth (mean over a few seeds).
static func stage1_ratio(data: Dictionary, monsters: Dictionary, campaign_map: Dictionary, seeds := 12) -> float:
	var camp := wealth_curve(campaign_map, monsters)
	var total := 0.0
	var n := 0
	for i in seeds:
		for pt in wealth_curve(build_stage(data, monsters, "REF%05d" % i, 1, []), monsters):
			total += float(pt[1]) / at_wealth(camp, float(pt[0]))
			n += 1
	return total / maxf(float(n), 1.0)


# ------------------------------------------------------------------ validation
## Checks a generated stage as a whole (EX-234): layout, slabs, scenery, map elements, waves, numbers.
## Returns the list of problems; empty when the stage is valid and playable.
static func validate(map: Dictionary, monsters: Dictionary, data: Dictionary) -> Array:
	var w := float(map["field"][0])
	var h := float(map["field"][1])
	var paths: Array = []
	for p in map["paths"]:
		var pts := PackedVector2Array()
		for xy in p["points"]:
			pts.append(Vector2(float(xy[0]), float(xy[1])))
		paths.append({"id": String(p["id"]), "points": pts})
	var out := path_problems(paths, w, h)
	var segs := unique_segments(paths)
	var slots: Array = []
	for s in map["slots"]:
		slots.append(Vector2(float(s[0]), float(s[1])))
	if slots.size() < 10:
		out.append("seulement %d dalles" % slots.size())
	for i in slots.size():
		var s: Vector2 = slots[i]
		if not slot_in_bounds(s, w, h):
			out.append("dalle hors du champ (%d, %d)" % [s.x, s.y])
		var d := path_dist(s, segs)
		var l0 := to_lattice(s)
		var near: Array = []
		for c in map.get("terrain", {}).get("cells", []):
			if absf(float(c[0]) - l0.x) < 4.0 and absf(float(c[1]) - l0.y) < 4.0:
				near.append(Vector2i(int(c[0]), int(c[1])))
		# the slab (top face and plinth) must leave a strip of ground between it and the road cells
		if d < 90.0 or (not near.is_empty() and slab_gap(s, near) < 0.2):
			out.append("dalle sur la route (%d, %d) à %d px" % [s.x, s.y, d])
		if d > 300.0:
			out.append("dalle trop loin de la route (%d, %d) à %d px" % [s.x, s.y, d])
		for j in range(i + 1, slots.size()):
			if s.distance_to(slots[j]) < 150.0:
				out.append("deux dalles se touchent (%d, %d)" % [s.x, s.y])
	# every stretch of road inside the battlefield can be reached by towers
	var samples := 0
	var covered := 0
	for sg in segs:
		var a: Vector2 = sg[0]
		var b: Vector2 = sg[1]
		for k in int(a.distance_to(b) / 120.0) + 1:
			var q := a.lerp(b, clampf(float(k) * 120.0 / maxf(a.distance_to(b), 1.0), 0.0, 1.0))
			if q.x < 200.0 or q.x > w - 200.0:
				continue
			samples += 1
			for s: Vector2 in slots:
				if s.distance_to(q) < 430.0:
					covered += 1
					break
	if samples > 0 and float(covered) / float(samples) < 0.9:
		out.append("route mal couverte par les dalles (%d %%)" % int(100.0 * covered / samples))
	var ext := unique_segments(paths, 900.0)
	var terrain: Dictionary = map.get("terrain", {})
	for d in terrain.get("decor", []):
		var p := Vector2(float(d["x"]), float(d["y"]))
		if path_dist(p, ext) < 120.0:
			out.append("décor %s sur une route (%d, %d)" % [d["t"], p.x, p.y])
		for s: Vector2 in slots:
			if s.distance_to(p) < 100.0:
				out.append("décor %s sur une dalle (%d, %d)" % [d["t"], p.x, p.y])
	for d in terrain.get("details", []):
		if path_dist(Vector2(float(d["x"]), float(d["y"])), ext) < 100.0:
			out.append("détail %s sur une route" % d["t"])
	if terrain.get("cells", []).is_empty():
		out.append("aucune cellule de route")
	var ids := {}
	for p in map["paths"]:
		ids[String(p["id"])] = true
	for it in map.get("interactives", []):
		if not ids.has(String(it.get("at_path", [""])[0])):
			out.append("élément de carte sur un chemin inconnu")
	if map["waves"].size() < 2:
		out.append("moins de deux vagues")
	if not map["waves"].back().get("boss", false):
		out.append("la dernière vague n'est pas un boss")
	var cap := float(data["stage"]["hp_mult_max"])
	for wi in map["waves"].size():
		var wv: Dictionary = map["waves"][wi]
		var n := 0
		if not is_finite(float(wv.get("hp_mult", 1.0))) or float(wv.get("hp_mult", 1.0)) <= 0.0 or float(wv.get("hp_mult", 1.0)) > cap * 1.001:
			out.append("vague %d : multiplicateur de vie hors bornes (%s)" % [wi + 1, wv.get("hp_mult")])
		for g in wv["groups"]:
			if not monsters.has(g["monster"]):
				out.append("vague %d : monstre inconnu %s" % [wi + 1, g["monster"]])
				continue
			if not ids.has(String(g["path"])):
				out.append("vague %d : chemin inconnu %s" % [wi + 1, g["path"]])
			if int(g["count"]) < 1 or float(g["interval"]) <= 0.0 or float(g["delay"]) < 0.0:
				out.append("vague %d : groupe invalide %s" % [wi + 1, g["monster"]])
			n += int(g["count"])
			var mods: Dictionary = g.get("mods", {})
			var hp := float(monsters[g["monster"]]["hp"]) * float(wv.get("hp_mult", 1.0)) * float(mods.get("hp", 1.0))
			if not is_finite(hp) or hp <= 0.0 or hp > 1.0e15:
				out.append("vague %d : points de vie hors bornes pour %s (%s)" % [wi + 1, g["monster"], hp])
			for ab in mods.get("abilities", []):
				if ab.has("creature") and not monsters.has(String(ab["creature"])):
					out.append("vague %d : créature d'affixe inconnue %s" % [wi + 1, ab["creature"]])
		if n > int(data["stage"]["monsters_per_wave_max"]) + 12:
			out.append("vague %d : %d monstres" % [wi + 1, n])
	for key in ["speed_mult", "bounty_mult", "start_kamas"]:
		if not is_finite(float(map[key])) or float(map[key]) <= 0.0:
			out.append("%s hors bornes (%s)" % [key, map[key]])
	return out
