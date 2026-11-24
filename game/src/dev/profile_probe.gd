extends Node
## Development (--profile): after a few seconds of battle, pauses the _process of each kind of node in
## turn and prints how much the frame's process time drops (finds what costs the most).

const KINDS := ["Critter", "Occluder", "AmbientFx", "PathMarker", "BuildSlot", "RangeRing", "Enemy", "Tower",
	"Summon", "FlashSprite", "ItemUI", "Hud", "LogoFx", "ScreenFx", "Level", "RallyFlag", "BossBar"]


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_run.call_deferred()


func _avg(sec: float) -> float:
	var total := 0.0
	var n := 0
	var t := 0.0
	while t < sec:
		await get_tree().process_frame
		total += Performance.get_monitor(Performance.TIME_PROCESS)
		n += 1
		t += get_process_delta_time()
	return total / maxf(n, 1) * 1000.0


func _run() -> void:
	await get_tree().create_timer(6.0, true, false, true).timeout
	var base := await _avg(1.0)
	print("[profile] base %.1f ms, tweens %d, objets %d, noeuds %d" % [base, get_tree().get_processed_tweens().size(), Performance.get_monitor(Performance.OBJECT_COUNT), Performance.get_monitor(Performance.OBJECT_NODE_COUNT)])
	var counts := {}
	for tw in get_tree().get_processed_tweens():
		var k := str(tw.get_meta("src", "?"))
		counts[k] = counts.get(k, 0) + 1
	var groups := {}
	for n in get_tree().root.find_children("*", "", true, false):
		var sc: Script = n.get_script()
		var key: String = sc.resource_path.get_file() if sc else n.get_class()
		if n == self:
			continue
		groups.get_or_add(key, []).append(n)
	for key in groups:
		var nodes: Array = groups[key]
		for n in nodes:
			n.set_process(false)
		var t := await _avg(0.6)
		for n in nodes:
			if is_instance_valid(n):
				n.set_process(true)
		if base - t > 1.5:
			print("[profile] sans %s (%d) : %.1f ms (−%.1f)" % [key, nodes.size(), t, base - t])
	print("[profile] fin")
