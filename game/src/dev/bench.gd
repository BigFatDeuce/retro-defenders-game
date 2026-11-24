extends Node
## Development (--bench[=seconds]): performance bench of a battle (EX-281). With --autoplay the bot builds its
## towers; the bench calls every wave as early as it may, keeps the base alive and, after a warm-up, measures
## the real frame times (vsync off, no frame cap) with what each frame costs: game code, rendering on the CPU,
## rendering on the GPU, draw calls. One line "[bench] …" then the game quits.
## The battle starts at the last waves (--bench-wave=n from the end, 8 by default) with kamas for the bot's towers
## and their upgrades, and a wave is pushed every few seconds: a crowded screen, as at the end of a hard map.
##     godot --path . -- --map=<carte> --autoplay --bench=40 [--bench-warmup=20] [--quality=low] [--res=720]

var level: Level
var warmup := 20.0
var duration := 40.0
var _t := 0.0
var _frames: Array[float] = []
var _gpu_ms := 0.0
var _cpu_render_ms := 0.0
var _draws := 0.0
var _items := 0.0
var _enemies := 0.0
var _call_t := 0.0
var from_end := 8
var every := 3.0


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--bench="):
			duration = float(a.trim_prefix("--bench="))
		elif a.begins_with("--bench-warmup="):
			warmup = float(a.trim_prefix("--bench-warmup="))
		elif a.begins_with("--bench-wave="):
			from_end = int(a.trim_prefix("--bench-wave="))
		elif a.begins_with("--bench-every="):
			every = float(a.trim_prefix("--bench-every="))
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	Engine.max_fps = 0
	RenderingServer.viewport_set_measure_render_time(get_viewport().get_viewport_rid(), true)
	_setup.call_deferred()


func _setup() -> void:
	level.add_kamas(20000)
	level.wave_index = maxi(-1, level.waves.size() - from_end - 1)
	level.start_next_wave()


func _process(delta: float) -> void:
	if level == null or not is_instance_valid(level):
		return
	_t += delta
	level.lives = maxi(level.lives, 50)  # the bench measures a full screen, not a defeat
	_call_t -= delta
	if _call_t <= 0.0:
		_call_t = every
		if level.wave_index + 1 < level.waves.size():
			level.start_next_wave()
		else:
			level.wave_index = maxi(-1, level.waves.size() - from_end - 1)  # round again
			level.start_next_wave()
	if _t < warmup:
		return
	_frames.append(delta * 1000.0)
	var vp := get_viewport().get_viewport_rid()
	_gpu_ms += RenderingServer.viewport_get_measured_render_time_gpu(vp)
	_cpu_render_ms += RenderingServer.viewport_get_measured_render_time_cpu(vp) + RenderingServer.get_frame_setup_time_cpu()
	_draws += Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME)
	_items += Performance.get_monitor(Performance.RENDER_TOTAL_OBJECTS_IN_FRAME)
	_enemies += level.enemies.size()
	if _t >= warmup + duration:
		if "--bench-probe" in OS.get_cmdline_user_args():
			set_process(false)
			_probe()
		else:
			_report()


func _avg(sec: float) -> float:
	var total := 0.0
	var n := 0
	var t := 0.0
	while t < sec:
		await get_tree().process_frame
		var d := get_process_delta_time()
		total += d
		n += 1
		t += d
	return total / maxf(n, 1) * 1000.0


func _switch(nodes: Array, on: bool) -> void:
	for n in nodes:
		if is_instance_valid(n):
			n.set_process(on)
			n.set_physics_process(on)


## --bench-probe: what each kind of node costs per frame (its _process and _physics_process paused in turn).
func _probe() -> void:
	var base := await _avg(2.0)
	var groups := {}
	for n in get_tree().root.find_children("*", "", true, false):
		var sc: Script = n.get_script()
		if n == self or sc == null:
			continue
		groups.get_or_add(sc.resource_path.get_file(), []).append(n)
	var rows := []
	for key in groups:
		var nodes: Array = groups[key]
		var gain := 0.0
		for rep in 3:  # off and on in turn: the crowd changes during the probe, the difference does not
			var on := await _avg(0.5)
			_switch(nodes, false)
			var off := await _avg(0.5)
			_switch(nodes, true)
			gain += on - off
		rows.append([gain / 3.0, key, nodes.size()])
	rows.sort_custom(func(a, b): return a[0] > b[0])
	print("[bench] base %.2f ms" % base)
	for r in rows.slice(0, 14):
		print("[bench]   %-28s %4d noeuds : %.2f ms" % [r[1], r[2], r[0]])
	get_tree().quit(0)


func _report() -> void:
	set_process(false)
	var n := maxf(_frames.size(), 1)
	var sorted := _frames.duplicate()
	sorted.sort()
	var total := 0.0
	for f in _frames:
		total += f
	var avg := total / n
	# 1 % low: the average of the slowest 1 % of frames
	var k := maxi(1, int(n * 0.01))
	var worst := 0.0
	for i in k:
		worst += sorted[sorted.size() - 1 - i]
	worst /= k
	var win := get_window().size
	print("[bench] carte=%s rendu=%dx%d qualite=%s images=%d moyenne=%.2f ms (%.0f FPS) 1%%bas=%.2f ms (%.0f FPS) | rendu CPU %.2f ms, rendu GPU %.2f ms, appels de dessin %.0f, objets dessinés %.0f, monstres %.0f, noeuds %d" % [
		level.map_id, Settings.render_size().x, Settings.render_size().y, Settings.quality_name(), _frames.size(), avg, 1000.0 / avg, worst, 1000.0 / worst,
		_cpu_render_ms / n, _gpu_ms / n, _draws / n, _items / n, _enemies / n,
		Performance.get_monitor(Performance.OBJECT_NODE_COUNT)])
	print("[bench] fenêtre %dx%d" % [win.x, win.y])
	get_tree().quit(0)
