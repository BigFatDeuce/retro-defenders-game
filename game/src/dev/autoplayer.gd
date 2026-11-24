class_name AutoPlayer
extends Node
## Development bot: plays a map on its own to test balance, crashes and visuals.
## Launch: godot --path game -- --map=astrub_fields --autoplay [--classes=cra,feca] [--shots=dir] [--speed=10] (balance runs: ×5 or ×10)
##         [--shot-every=6] [--max-shots=0] [--quit-after=0 (game seconds)]

var level: Level
var classes: Array = ["cra", "feca", "osamodas", "enutrof"]
var shots_dir := ""
var _t := 0.0
var _shot_t := 0.0
var _shot_n := 0
var _kills := 0
var _leaks := 0
var _branch_flip := false
var _log_wave := -1
var _boss_log := 0.0
var max_towers := 7
var shot_every := 6.0
var burst_spells: Array = []  ## spell keys: a burst of screenshots follows each cast
var _bursts: Dictionary = {}
var max_shots := 0
var quit_after := 0.0
var _frames := 0
var _slow := 0      ## frames > 33 ms
var _hitches := 0   ## frames > 100 ms
var _worst := 0.0
var _seen_loads := 0
var _shot_tasks: Array[int] = []
var _follow := "--follow" in OS.get_cmdline_user_args()  ## the camera follows the monsters (gameplay videos)
var _follow_frames := 0


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--classes="):
			classes = a.trim_prefix("--classes=").split(",")
		elif a.begins_with("--shots="):
			shots_dir = a.trim_prefix("--shots=")
			DirAccess.make_dir_recursive_absolute(shots_dir)
		elif a.begins_with("--burst="):
			burst_spells = a.trim_prefix("--burst=").split(",")
		elif a.begins_with("--shot-every="):
			shot_every = float(a.trim_prefix("--shot-every="))
		elif a.begins_with("--max-shots="):
			max_shots = int(a.trim_prefix("--max-shots="))
		elif a.begins_with("--quit-after="):
			quit_after = float(a.trim_prefix("--quit-after="))
		elif a.begins_with("--max-towers="):
			max_towers = int(a.trim_prefix("--max-towers="))
		elif a.begins_with("--speed="):
			# fast balance runs (×5, ×10): the physics step stays 1/60 s of game time, there are just more of them
			var k := float(a.trim_prefix("--speed="))
			Game.set_speed(k)
			Engine.physics_ticks_per_second = int(60 * k)
			Engine.max_physics_steps_per_frame = int(8 * k)
	level.ended.connect(_on_end)
	level.spell_cast.connect(_on_spell_cast)
	if "--feedback-shots" in OS.get_cmdline_user_args():
		_feedback_shots()
	print("[autoplay] map=%s classes=%s" % [level.map_id, classes])


func _process(delta: float) -> void:
	# real frame times (not game time): what the player feels as slowdowns
	var ms := delta * 1000.0
	_frames += 1
	if ms > 33.0:
		_slow += 1
	if ms > 100.0:
		_hitches += 1
		var loads := DB.atlas_load_ms.keys().slice(_seen_loads)
		print("[perf] image de %.0f ms à t=%.1fs ; atlas chargés juste avant : %s" % [ms, level.time,
			loads.map(func(k): return "%s %.0fms" % [k, DB.atlas_load_ms[k]])])
	_seen_loads = DB.atlas_load_ms.size()
	_worst = maxf(_worst, ms)
	if _follow:
		_follow_frames += 1
		if _follow_frames % 30 == 0:  # one line per second of a 30 fps movie: where the action is
			print("[follow] %d %d" % [_follow_frames / 30, level.enemies.size()])
	if _follow and not level.enemies.is_empty():
		# development (--follow, gameplay videos): the camera glides toward where most monsters are
		var sum := Vector2.ZERO
		for e in level.enemies:
			sum += e.position
		var goal := sum / level.enemies.size() + Vector2(0, -40)
		level.cam_center = level.cam_center.lerp(goal, 1.0 - exp(-1.2 * delta))
		level._apply_camera()


func _perf_line() -> String:
	var line := "[perf] %d images, %d > 33 ms, %d > 100 ms, pire %.0f ms, FPS %d, objets %d, VRAM textures %d Mo" % [
		_frames, _slow, _hitches, _worst, Engine.get_frames_per_second(),
		Performance.get_monitor(Performance.OBJECT_NODE_COUNT),
		Performance.get_monitor(Performance.RENDER_TEXTURE_MEM_USED) / 1048576.0]
	line += " | process %.1f ms, physique %.1f ms, appels de dessin %d, objets dessinés %d" % [
		Performance.get_monitor(Performance.TIME_PROCESS) * 1000.0, Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS) * 1000.0,
		Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME), Performance.get_monitor(Performance.RENDER_TOTAL_OBJECTS_IN_FRAME)]
	_frames = 0
	_slow = 0
	_hitches = 0
	_worst = 0.0
	return line


func _physics_process(delta: float) -> void:
	if level.finished:
		return
	_t += delta
	for e in level.enemies:
		if not e.died.is_connected(_on_kill):
			e.died.connect(_on_kill)
			e.leaked.connect(_on_leak)
	if _t > 0.5:
		_t = 0.0
		_think()
	if level.wave_index != _log_wave:
		_log_wave = level.wave_index
		print(_perf_line())
		print("[autoplay] wave %d/%d  kamas=%d lives=%d towers=%d kills=%d leaks=%d t=%.0fs" % [
			level.wave_index + 1, level.waves.size(), level.kamas, level.lives, level.towers.size(), _kills, _leaks, level.time])
	_boss_log -= delta
	if _boss_log <= 0.0:
		_boss_log = 8.0
		for e in level.enemies:
			if e.is_boss:
				var near := level.towers_in_radius(e.position, 700.0).size()
				print("[autoplay] boss hp=%d/%d prog=%.2f enemies=%d towers_near=%d blocked=%s" % [e.hp, e.max_hp, e.path_progress(), level.enemies.size(), near, e.blocked_by != null])
	if shots_dir != "":
		_shot_t += delta
		if _shot_t > shot_every and not level.enemies.is_empty() and (max_shots <= 0 or _shot_n < max_shots):
			_shot_t = 0.0
			_screenshot()
	if quit_after > 0.0 and level.time > quit_after:
		quit_after = 0.0
		print("[autoplay] arrêt demandé à %.0fs" % level.time)
		_quit(0)


func _think() -> void:
	# items: equip each new one on the first damage dealer without an item
	for iid in level.bag.duplicate():
		for t in level.towers:
			if t.item == "":
				level.equip_item(iid, t)
				print("[autoplay] objet %s -> %s" % [DB.items[iid]["name"], t.class_key])
				break
	# 1. build on free slots, cycling classes (a handful of towers, then invest in upgrades)
	# on maps with several paths, each new tower goes to the path that has the fewest towers near it
	# (filling slots in order left a whole path undefended)
	if level.towers.size() < max_towers:
		var key: String = classes[level.towers.size() % classes.size()]
		var best_slot: Node2D = null
		var best_score := 1e9
		for s in level.slots:
			if s.tower != null:
				continue
			var near_path := ""
			var near_d := 1e9
			for pid in level.paths:
				var pl: PathLine = level.paths[pid]
				var d: float = pl.point_at(pl.closest_offset(s.position)).distance_to(s.position)
				if d < near_d:
					near_d = d
					near_path = pid
			var guards := 0
			for t in level.towers:
				var pl2: PathLine = level.paths[near_path]
				if pl2.point_at(pl2.closest_offset(t.position)).distance_to(t.position) < 260.0:
					guards += 1
			var pl3: PathLine = level.paths[near_path]
			var score := guards * 1000.0 + pl3.closest_offset(s.position) * 0.1  # early on the path first
			if score < best_score:
				best_score = score
				best_slot = s
		if best_slot and level.build_tower(best_slot, key):
			return
	# 2. upgrade by priority: damage dealers first, then the rest (a player focuses, the bot should too)
	var order := ["cra", "iop", "enutrof", "feca", "osamodas"]
	var best: Tower = null
	for t in level.towers:
		if t.lvl >= 4:
			continue
		if best == null:
			best = t
			continue
		var pt := order.find(t.class_key)
		var pb := order.find(best.class_key)
		if (pt if pt >= 0 else 99) < (pb if pb >= 0 else 99) or (pt == pb and t.lvl < best.lvl):
			best = t
	if best:
		var b := ""
		if best.lvl == 2:
			b = "B" if best.class_key == "cra" else ("A" if _branch_flip else "B")
			_branch_flip = not _branch_flip
		elif best.lvl == 3:
			b = best.branch
		level.upgrade_tower(best, b)
	# 2a. map elements: harvest as soon as ready (from the first wave on), the others when monsters crowd near them
	for mi in level.interactives:
		if not mi.is_ready():
			continue
		var kind := String(mi.data["type"])
		if kind == "harvest":
			mi.activate()
			print("[autoplay] élément %s" % mi.data["name"])
		elif kind == "stun_all" and level.enemies.size() >= 10:
			mi.activate()
			print("[autoplay] élément %s" % mi.data["name"])
		elif kind != "harvest" and kind != "stun_all" and mi.touched().size() >= 3:
			mi.activate()
			print("[autoplay] élément %s" % mi.data["name"])
	# 2b. level-5 masteries when the kamas allow it
	for t in level.towers:
		for k in t.skill_keys():
			if t.next_skill_cost(k) > 0 and level.kamas >= t.next_skill_cost(k) + 60:
				t.learn_skill(k)
	# 3. Dopeuls and celestial strike on the leading monster
	if not level.enemies.is_empty():
		var lead: Enemy = level.enemies[0]
		for e in level.enemies:
			if e.offset > lead.offset:
				lead = e
		if level.spell_ready("colere") and lead.path_progress() > 0.5:
			level.cast_player_spell("colere", lead.position)
		if level.spell_ready("dopeul") and lead.path_progress() > 0.65:
			level.cast_player_spell("dopeul", lead.position)
	# 4. focus bosses with half of the towers, as a player would
	var boss_up := level.enemies.any(func(e): return e.is_boss)
	for i in level.towers.size():
		level.towers[i].target_mode = "strongest" if boss_up and i % 2 == 0 else "first"
	# 5. call waves early when the field is clear
	if level.wave_index < 0 or (level.enemies.is_empty() and level.seconds_to_next_wave() > 2.0):
		level.start_next_wave(true)


func _on_kill(_e, _k) -> void:
	_kills += 1


func _on_leak(e) -> void:
	_leaks += 1
	# which monsters get through, and by which path: what a balance run needs to know
	if is_instance_valid(e):
		print("[autoplay] leak %s (%s) wave %d" % [e.id, e.path.id if e.path else "?", level.wave_index + 1])


## Screenshots timed on game events (game feel review) and a camera zoom check.
func _feedback_shots() -> void:
	var once := {}
	var burst := func(tag: String, delays: Array):
		if once.has(tag) or shots_dir == "":
			return
		once[tag] = true
		for d in delays:
			get_tree().create_timer(d, false).timeout.connect(func(): _screenshot("%s_%.2f" % [tag, d]))
	level.wave_changed.connect(func(i, _n): if i in [1, 5]: burst.call("vague_debut_%d" % i, [0.25, 0.7]))
	level.wave_cleared.connect(func(i, _n): burst.call("vague_fin_%d" % i, [0.3, 0.8]))
	level.boss_defeated.connect(func(_e): burst.call("boss_vaincu", [0.1, 0.4, 0.9]))
	level.life_lost.connect(func(_at, _n): burst.call("vie_perdue", [0.08, 0.3, 0.55, 0.9]))  # EX-423
	get_tree().node_added.connect(func(n: Node):
		if n is Tower:
			burst.call("construction", [0.05, 0.18, 0.32, 0.6]))
	# targeting lens: Colère céleste aimed at the first monster on the path, then cast (ripple)
	get_tree().create_timer(28.0, false).timeout.connect(func():
		var hud: Hud = level.get_children().filter(func(c): return c is Hud)[0]
		var e: Node2D = level.enemies[0] if not level.enemies.is_empty() else null
		var at: Vector2 = e.position if e else level.paths.values()[0].points[1]
		var screen := level.world_to_screen(at)
		get_viewport().warp_mouse(get_viewport().get_final_transform() * screen)
		hud._targeting = "colere"
		get_tree().create_timer(0.7, false).timeout.connect(func():
			_screenshot("lentille")
			if level.cast_player_spell("colere", at):
				hud._ripple(screen)
			hud._targeting = ""
			get_tree().create_timer(0.25, false).timeout.connect(func(): _screenshot("lentille_onde"))))
	get_tree().create_timer(40.0, false).timeout.connect(func():
		var t: Node2D = level.towers[0] if not level.towers.is_empty() else null
		if t:
			level.zoom_target = 2.0
			level.zoom = 2.0
			level.cam_center = t.position + Vector2(0, -60)
			level._apply_camera()
			get_tree().create_timer(0.6, false).timeout.connect(func():
				_screenshot("zoom_x2")
				level.zoom_target = level.zoom_min()
				level.zoom = level.zoom_min()
				level._apply_camera()
				get_tree().create_timer(0.5, false).timeout.connect(func():
					_screenshot("zoom_min")
					level.reset_camera()
					level.zoom = 1.0
					level._apply_camera())))


func _on_spell_cast(t: Node, key: String) -> void:
	if shots_dir == "" or not burst_spells.has(key) or int(_bursts.get(key, 0)) >= 2:
		return
	_bursts[key] = int(_bursts.get(key, 0)) + 1
	var n: int = _bursts[key]
	for d in [0.12, 0.35, 0.6, 0.9, 1.3]:
		get_tree().create_timer(d, false).timeout.connect(func():
			var p: Vector2 = (t as Node2D).position + level.view_offset
			var sc := get_viewport().get_visible_rect().size
			var px := Vector2(get_viewport().size) / sc
			_screenshot("%s_%d_%.2f_at_%d_%d" % [key, n, d, int(p.x * px.x), int(p.y * px.y)]))


func _screenshot(label := "") -> void:
	if DisplayServer.get_name() == "headless":
		return
	var img := get_viewport().get_texture().get_image()
	var path := "%s/%s.png" % [shots_dir, label] if label != "" else "%s/shot_%03d.png" % [shots_dir, _shot_n]
	# PNG encoding on a worker thread: saving on the main thread froze the game ~145 ms per shot
	_shot_tasks.append(WorkerThreadPool.add_task(func(): img.save_png(path)))
	_shot_n += 1


func _on_end(won: bool, stars: int) -> void:
	print("[autoplay] boss damage by class: %s" % level.debug_boss_dmg)
	print("[autoplay] attacks by class: %s  (game time %.0fs)" % [level.debug_attacks, level.time])
	var lv := {}
	for t in level.towers:
		lv[t.class_key + str(t.lvl) + t.branch] = int(lv.get(t.class_key + str(t.lvl) + t.branch, 0)) + 1
	print("[autoplay] towers: %s" % lv)
	print("[autoplay] END won=%s stars=%d lives=%d kills=%d leaks=%d kamas=%d time=%.0fs" % [won, stars, level.lives, _kills, _leaks, level.kamas, level.time])
	if shots_dir != "":
		_screenshot()
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--endshot="):  # capture of the end screen (checked by eye)
			await get_tree().create_timer(3.0, true, false, true).timeout
			await RenderingServer.frame_post_draw
			get_viewport().get_texture().get_image().save_png(a.trim_prefix("--endshot=").replace(".png", "_%d.png" % int(level.map.get("ultimate", {}).get("stage", 0))))
	# Ultimate mode: --chain=N plays N stages in a row through the real stage-to-stage flow (long-session check)
	if won and level.map.has("ultimate") and Ultimate.dev_chain > 1:
		Ultimate.dev_chain -= 1
		print("[autoplay] étape suivante (%d restantes) : nœuds=%d, atlas en cache=%d, mémoire statique=%.0f Mo, textures=%.0f Mo" % [Ultimate.dev_chain,
			Performance.get_monitor(Performance.OBJECT_NODE_COUNT), DB.cached_atlases(), Performance.get_monitor(Performance.MEMORY_STATIC) / 1048576.0,
			Performance.get_monitor(Performance.RENDER_TEXTURE_MEM_USED) / 1048576.0])
		get_tree().create_timer(1.0, true, false, true).timeout.connect(Ultimate.next_stage)
		return
	get_tree().create_timer(1.0, true, false, true).timeout.connect(func(): _quit(0 if won else 2))


func _quit(code: int) -> void:
	for id in _shot_tasks:
		WorkerThreadPool.wait_for_task_completion(id)
	_shot_tasks.clear()
	get_tree().quit(code)
