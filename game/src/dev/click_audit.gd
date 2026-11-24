extends Node
## Development check (EX-302): on every campaign map, the clickable parts of the map's elements (the glowing marker
## over them and their foot) keep a clear distance from the build slabs, from the towers that stand on them and
## from each other. godot --path game -- --clickaudit [--fix]
## --fix: for an element too close, the nearest place that is clear (along its road for those placed by the road,
## around it for those placed by coordinates), its foot off the road; printed as "[clickfix] map id key value".

const GAP := 40.0  ## battlefield pixels of free ground between two clickable areas at least

var _bad := 0


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_run.call_deferred()


## Distance from a point to a slot's clickable area: its slab, and the tower that may stand on it.
func _to_slot(p: Vector2, s: BuildSlot) -> float:
	var d := p - s.position
	var slab := (absf(d.x) / (BuildSlot.W * 0.5) + absf(d.y) / (BuildSlot.H * 0.5) - 1.15) * BuildSlot.H * 0.5
	var body := Rect2(s.position + Vector2(-75, -220), Vector2(150, 260))
	var q := p.clamp(body.position, body.end)
	return minf(maxf(slab, 0.0), p.distance_to(q))


func _areas(mi: MapInteractive) -> Array:
	var out := [[mi.position + mi._marker(), 70.0]]
	if mi._decor != null:
		out.append([mi.position + Vector2(0, -40), 60.0])
	return out


## Clearance of an element if it stood at p (its marker keeps its height over the foot).
func _clear_at(level: Level, mi: MapInteractive, p: Vector2) -> float:
	var worst := INF
	var areas := [[p + mi._marker(), 70.0]]
	if mi._decor != null:
		areas.append([p + Vector2(0, -40), 60.0])
	for a in areas:
		for s in level.slots:
			worst = minf(worst, _to_slot(a[0], s) - float(a[1]))
		for other in level.interactives:
			if other != mi:
				for b in _areas(other):
					worst = minf(worst, (a[0] as Vector2).distance_to(b[0]) - float(a[1]) - float(b[1]))
	return worst


func _on_road(level: Level, p: Vector2) -> bool:
	for pid in level.paths:
		var pl: PathLine = level.paths[pid]
		if pl.point_at(pl.closest_offset(p)).distance_to(p) < 150.0:
			return true
	return false


func _fix(level: Level, mi: MapInteractive) -> void:
	var d: Dictionary = mi.data
	var full: Rect2 = level._painted_rect().grow(-150.0)
	var best = null
	var best_cost := INF
	if d.has("at_path"):
		var ap: Array = d["at_path"]
		var pl: PathLine = level.paths.get(String(ap[0]), level.paths[level.paths.keys()[0]])
		var span := minf(pl.exit_offset, pl.length)
		var sides: Array = [0.0] if mi._decor == null else []
		for k in range(60 if mi._decor == null else 120, 320, 10):
			if true:
				sides.append(float(k))
				sides.append(-float(k))
		for i in range(-40, 41):
			var share := float(ap[1]) + i * 0.005
			if share < 0.08 or share > 0.92:
				continue
			for side in sides:
				var off := span * share
				var dir := pl.direction_at(off)
				var p := pl.point_at(off) + Vector2(-dir.y, dir.x * 0.5).normalized() * float(side)
				if not full.has_point(p) or (mi._decor != null and _on_road(level, p)):
					continue
				if _clear_at(level, mi, p) < GAP + 10.0:
					continue
				var cost := absf(share - float(ap[1])) * span + absf(float(side) - float(ap[2])) * 0.7
				if cost < best_cost:
					best_cost = cost
					best = ["at_path", [String(ap[0]), snappedf(share, 0.005), int(side)]]
	elif not d.has("anchor_decor"):
		var p0 := mi.position
		for dx in range(-500, 501, 10):
			for dy in range(-500, 501, 10):
				var p := p0 + Vector2(dx, dy)
				if not full.has_point(p) or (mi._decor != null and _on_road(level, p)) or _clear_at(level, mi, p) < GAP + 10.0:
					continue
				var cost := Vector2(dx, dy).length()
				if cost < best_cost:
					best_cost = cost
					best = ["xy", [int(p.x), int(p.y)]]
	if best == null:
		print("[clickfix] %s %s aucune place" % [level.map_id, d["id"]])
	else:
		print("[clickfix] %s %s %s %s" % [level.map_id, d["id"], best[0], JSON.stringify(best[1])])


func _run() -> void:
	await get_tree().create_timer(0.5).timeout
	for m in DB.campaign.get("maps", []):
		if not m.get("playable", false):
			continue
		var id: String = m["id"]
		Game.start_map(id)
		var level: Level = null
		for f in 900:
			await get_tree().process_frame
			if Game.scene() is Level and (Game.scene() as Level).world != null and (Game.scene() as Level).map_id == id:
				level = Game.scene()
				break
		await get_tree().process_frame
		if "--fix" in OS.get_cmdline_user_args():
			for mi in level.interactives:
				var worst := INF
				for a in _areas(mi):
					for s in level.slots:
						worst = minf(worst, _to_slot(a[0], s) - float(a[1]))
				if worst < GAP:
					_fix(level, mi)
		for mi in level.interactives:
			for a in _areas(mi):
				for s in level.slots:
					var gap := _to_slot(a[0], s) - float(a[1])
					if gap < GAP:
						_bad += 1
						print("[clickaudit] %s %s : dalle (%d, %d) à %d px (marge %d)" % [id, mi.data["id"], s.position.x, s.position.y, int(gap + a[1]), int(gap)])
				for other in level.interactives:
					if other == mi:
						continue
					for b in _areas(other):
						var gap2: float = (a[0] as Vector2).distance_to(b[0]) - float(a[1]) - float(b[1])
						if gap2 < GAP:
							_bad += 1
							print("[clickaudit] %s %s : trop près de %s (marge %d)" % [id, mi.data["id"], other.data["id"], int(gap2)])
	print("[clickaudit] RESULT %s (%d problème(s))" % ["OK" if _bad == 0 else "FAIL", _bad])
	get_tree().quit()
