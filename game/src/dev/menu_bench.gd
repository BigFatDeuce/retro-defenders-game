extends Node
## Development (--menubench): what the home screen costs (EX-333). Vsync off and no frame cap, it measures the
## frame time and the GPU time of the main menu, then again with each of its effects hidden in turn, and prints
## one line "[menubench] …" per case before quitting.
##     godot --path . -- --menubench [--res=1080]

var menu: Control


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	Engine.max_fps = 0
	RenderingServer.viewport_set_measure_render_time(get_viewport().get_viewport_rid(), true)
	_run.call_deferred()


func _measure(sec: float) -> Array:
	var vp := get_viewport().get_viewport_rid()
	var gpu := 0.0
	var dt := 0.0
	var n := 0
	var t := 0.0
	while t < sec:
		await get_tree().process_frame
		var d := get_process_delta_time()
		t += d
		dt += d
		gpu += RenderingServer.viewport_get_measured_render_time_gpu(vp)
		n += 1
	return [dt / maxf(n, 1) * 1000.0, gpu / maxf(n, 1)]


func _run() -> void:
	await get_tree().create_timer(3.0, true, false, true).timeout
	var cases := [["menu", []], ["sans nuages", ["_clouds"]], ["sans fond animé", ["_bg"]], ["sans logo animé", ["_logo"]]]
	for c in cases:
		var hidden: Array = []
		for prop in c[1]:
			var n: CanvasItem = menu.get(prop)
			if n and n.visible:
				n.visible = false
				hidden.append(n)
		await _measure(0.5)
		var r: Array = await _measure(3.0)
		print("[menubench] %-16s image %.2f ms (%d i/s), GPU %.2f ms" % [c[0], r[0], roundi(1000.0 / maxf(r[0], 0.01)), r[1]])
		for n in hidden:
			n.visible = true
	get_tree().quit()
