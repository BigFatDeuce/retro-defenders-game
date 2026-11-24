extends Node
## Development (--battleshots=<dir>, EX-402): the battle's presentation captured in a real battle — the card of a
## special monster, the card of a boss, a tower's panel, a special wave's announcement (EX-416), the victory and the
## defeat windows — to look at them at
## every window size (--window=1280x720 …). With a bomb-throwing hero (--hero=vil_smisse, EX-417), its bombs on the
## road and its Détonateur too. Quits when done.
##     godot --path . -- --map=astrub_fields --battleshots=<dir> [--window=WxH] [--hero=id]

var level: Level
var dir := ""


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_run.call_deferred()


func _wait(sec: float) -> void:
	await get_tree().create_timer(sec, true, false, true).timeout


## Waits until the battle's clock reaches `at` (its own time, whatever the machine's speed).
func _until(at: float) -> void:
	while level.time < at:
		await get_tree().process_frame


func _shot(name: String) -> void:
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png("%s/%s.png" % [dir, name])
	print("[battleshots] ", name)


func _hud() -> Hud:
	for c in level.get_children():
		if c is Hud:
			return c
	return null


## The Roublard (EX-417): monsters held on the road by its side, its three bombs thrown at them, then its Détonateur.
## Played slowed down: a slow machine captures slower than the fuses burn.
func _roublard(pl: PathLine) -> void:
	var h := level.hero
	var off := pl.closest_offset(h.rally)
	var held: Array = []
	for i in 6:
		var e := level.spawn_enemy(["bouftou", "tofu", "larve_verte"][i % 3], pl, off + 140.0 + 28.0 * i)
		if e:
			e.apply_effects([{"type": "stun", "dur": 30.0}], null)
			held.append(e)
	await _wait(0.4)
	Engine.time_scale = 0.25
	var t0 := level.time
	for s in h.def["spells"]:
		if String(s["type"]) == "bomb":
			var spot := h._bomb_spot(600.0, 0.0)
			if spot != Vector2.INF:
				h.throw_bomb(s, spot + Vector2(randf_range(-70, 70), randf_range(-25, 25)))
	await _until(t0 + 0.22)  # mid-throw (battle time: a slow machine captures slower than it plays)
	await _shot("roublard_throw")
	await _until(t0 + 0.9)  # landed, wicks fizzing
	await _shot("roublard_bombs")
	h.special_cd = 0.0
	h.cast_special()
	await _until(t0 + 0.9 + 0.28 + 0.55 + 0.06)  # the Détonateur's blasts
	await _shot("roublard_detonate")
	await _until(t0 + 0.9 + 0.28 + 0.55 + 1.2)  # the walls of fire
	await _shot("roublard_walls")
	Engine.time_scale = 1.0
	await _wait(1.5)
	for e in held:
		if is_instance_valid(e):
			e.queue_free()


func _run() -> void:
	await _wait(1.5)
	var hud := _hud()
	level.kamas = 5000
	level.kamas_changed.emit(level.kamas)
	var pl: PathLine = level.paths.values()[0]
	# a tower or two so the field looks like a battle
	var built: Array = []
	for s in level.slots:
		if built.size() >= 4:
			break
		var t := level.build_tower(s, ["sram", "iop", "cra", "iop"][built.size()])  # two Iop: « Iop (2) » in the report
		if t:
			built.append(t)
	level.start_next_wave()
	await _wait(1.0)
	var e := level.spawn_enemy("larve_verte", pl, 400.0)
	await _wait(0.8)
	await _shot("card_monster")
	await _wait(4.5)
	level.spawn_enemy("tournesol_affame", pl, 200.0)
	await _wait(0.9)
	await _shot("card_boss")
	await _wait(6.0)
	if not built.is_empty():
		hud._select(built[0])
		await _wait(0.6)
		await _shot("tower_panel")
		hud._close_menus()
	if level.hero and level.hero.def.get("spells", []).any(func(s): return String(s["type"]) == "bomb"):
		await _roublard(pl)
	# a special wave's announcement (EX-416), the map's first event, captured as it opens, holds and leaves
	var evs: Array = DB.special_waves.get("maps", {}).get(level.map_id, [])
	if not evs.is_empty():
		hud.special_announce(String(evs[0]), true)  # held: a slow machine captures slower than it plays
		await RenderingServer.frame_post_draw  # its portraits load in its first frame; the animation starts after
		await get_tree().process_frame
		await _wait(3.0)
		await _shot("special_wave")
		var sw: Node = hud.root.find_child("SpecialWave", false, false)
		if sw:
			sw.queue_free()
		await _wait(2.5)
	var before := hud.root.get_children()
	if level.hero and level.hero.def.get("secret", false):
		level.secret_unlocked = [level.hero.hero_id]  # the reveal of the secret hero (EX-417)
	hud._on_end(true, 2)
	await _wait(2.6)
	await _shot("end_victory")
	for c in hud.root.get_children():
		if not before.has(c):
			c.visible = false
			c.queue_free()
	await _wait(0.3)
	hud._on_end(false, 0)
	await _wait(1.2)
	await _shot("end_defeat")
	if is_instance_valid(e):
		pass
	get_tree().quit()
