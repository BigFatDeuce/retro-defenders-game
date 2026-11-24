class_name Level
extends Node2D
## One battle: map, waves, economy, towers, monsters, summons and player spells.

signal kamas_changed(value: int)
signal lives_changed(value: int)
signal wave_changed(index: int, total: int)
signal wave_ready(index: int, seconds: float)
signal selection_changed(obj: Node)
signal boss_appeared(enemy: Enemy)
signal ended(won: bool, stars: int)
signal spell_cooldowns(cds: Dictionary)
signal wave_cleared(index: int, total: int)  ## every monster of a wave (not the last) is gone
signal boss_defeated(enemy: Enemy)
signal spell_cast(tower: Node, spell_key: String)  ## dev tools (spell bursts)
signal early_bonus(amount: int)  ## kamas earned by calling a wave early
signal item_dropped(item_id: String, at: Vector2)  ## a mini-boss dropped a piece of equipment
signal dofus_dropped(key: String, at: Vector2)  ## Ultimate mode: a boss dropped a Dofus (EX-319)
signal bag_changed  ## items waiting to be equipped (bag) changed
signal life_lost(at: Vector2, n: int)  ## a monster got through at `at` and took n lives (the HUD shows it, EX-423)
signal interactive_ready(it: Node)  ## a map element can be used again (reminder, EX-189)

const ISO_Y := 0.75  ## vertical squash of every range (isometric ground)
const EARLY_CALL_MAX_BONUS := 60

var map_id := ""
var map: Dictionary
var paths: Dictionary = {}  ## id -> PathLine
var time := 0.0
var kamas := 0
var lives := 20
var max_lives := 20
var wave_index := -1  ## index of the last wave started
var waves: Array = []
var monster_res_mult := 1.0  ## challenge "Dément": monsters resist 50 % more (damage taken / 1.5, EX-208)
var speed_mult := 1.0        ## map "speed_mult": every monster's pace (Ultimate stages)
var bounty_mult := 1.0       ## map "bounty_mult": kamas per monster (Ultimate stages keep a set income)
var stat_kills := 0          ## this battle's tallies (Ultimate statistics)
var stat_elites := 0
var stat_bosses := 0
var stat_leaks := 0
var placed: Dictionary = {}     ## class -> towers of it placed this battle, sold ones included (report, EX-414)
var stat_upgrades := 0          ## levels and branches bought this battle (EX-414)
var stat_sold := 0
var stat_spent := 0             ## kamas spent on towers and upgrades
var finished := false
var debug_boss_dmg: Dictionary = {}  ## class -> damage dealt to bosses (dev statistics)
var debug_attacks: Dictionary = {}  ## "class/attack spell" -> attacks started (dev statistics)
var report: Dictionary = {}  ## who did what, for the end-of-battle report (EX-365): key -> {dmg, kills}


## Counts a hit for the end-of-battle report (EX-365): a tower's class (its summons and zones included), the hero,
## or "autres" (player spells, map elements). `dmg` is what the monster really lost (not the overkill).
func record_hit(source: Node, dmg: float, killed: bool) -> void:
	var key := "autres"
	if source is Summon and is_instance_valid((source as Summon).owner_tower):
		source = (source as Summon).owner_tower
	if source is Tower:
		key = (source as Tower).class_key
	elif source is Hero:
		key = "hero"
	var r: Dictionary = report.get(key, {"dmg": 0.0, "kills": 0})
	r["dmg"] = float(r["dmg"]) + dmg
	if killed:
		r["kills"] = int(r["kills"]) + 1
	report[key] = r

var enemies: Array[Enemy] = []
var towers: Array[Tower] = []
var summons: Array[Summon] = []
var slots: Array = []

var world: Node2D  ## y-sorted actors
var path_markers: Array = []  ## PathMarker (entries and exits)
var bag: Array = []          ## item ids dropped and not equipped yet (EX-163)
var _items_seen: Array = []  ## item ids already dropped this battle (no duplicates)
var _items_equipped := 0
var _early_calls := 0  ## waves called early in this battle (achievement, EX-345)
var _carrier_for := -1       ## wave index whose mini-boss is still to spawn
var _carrier_monster := ""
var range_ring: RangeRing    ## range of the selected tower, on the ground
var hero: Hero               ## the player's hero (null when none is unlocked)
var interactives: Array = []  ## MapInteractive: clickable elements of the map (EX-167)
signal hero_xp(gained: int, levels: int)
var fx_layer: Node2D
var text_layer: Node2D
var background: Sprite2D

var _spawn_queue: Array = []  ## [time, monster, path_id, hp_mult, group mods]
var wave_size := 0  ## monsters on the field or still to come when the running wave started (HUD progress, EX-394)
var _seen_monsters := {}  ## monster ids already met in this battle (EX-396)
signal monster_first_seen(enemy: Enemy)  ## a kind of monster enters the battle for the first time (EX-396)
var _next_wave_at := -1.0
var _wave_gap := 0.0
var _wave_started_at := 0.0
var _text_pool: Array[DamageText] = []
var _spell_cd := {"dopeul": 0.0, "colere": 0.0}
var _spell_def := {
	"dopeul": {"cd": 20.0, "dur": 14.0, "count": 2},
	"colere": {"cd": 70.0, "radius": 150.0, "dmg": [110, 150], "el": "feu"},  ## Foudroiement (EX-199)
}


func _ready() -> void:
	map_id = Game.current_map if Game.current_map != "" else "astrub_fields"
	map = DB.load_map(map_id)
	if "--leavetest" in OS.get_cmdline_user_args():  # development: leave the battle after 12 s (EX-355)
		get_tree().create_timer(12.0).timeout.connect(func(): drop_checkpoint(); Game.to_menu())
	_build_scene()
	_frame_view()
	get_viewport().size_changed.connect(_frame_view)
	kamas = int(map.get("start_kamas", 300)) + int(Save.upgrade_value("start_kamas"))
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--kamas="):  # dev: test upgrades and specialisations quickly
			kamas = int(a.trim_prefix("--kamas="))
		if a.begins_with("--hpmult="):  # dev: monsters' health scaled (difficulty measures, tools/audit/campaign_difficulty.py)
			map["hp_mult"] = float(map.get("hp_mult", 1.0)) * float(a.trim_prefix("--hpmult="))
	var endless := map.has("ultimate")  # a generated stage of the Ultimate mode: its lives belong to the run
	if endless:
		Ultimate.stage_begun()
	lives = int(map.get("lives", 20)) + (0 if endless else int(Save.upgrade_value("lives")))
	speed_mult = float(map.get("speed_mult", 1.0))
	bounty_mult = float(map.get("bounty_mult", 1.0))
	var ch: Dictionary = DB.progression.get("challenges", {}).get(Game.challenge, {})
	if ch.has("lives"):
		lives = int(ch["lives"])
	monster_res_mult = float(ch.get("res_mult", 1.0))
	max_lives = maxi(lives, int(Ultimate.run.get("max_lives", lives))) if endless else lives
	waves = (map.get("waves", []) as Array).duplicate(true)  # this battle's copy: a wave may be rewritten (EX-416)
	_plan_special_wave(Save.paused_battle(_mode()) if Game.resume else {})
	_preload_atlases()
	_next_wave_at = -1.0  # Kingdom Rush rule: the battle starts when the player calls the first wave
	if Game.resume:
		Game.resume = false
		_restore(Save.paused_battle(_mode()))
	elif not endless and "--uitest" not in OS.get_cmdline_user_args():
		Save.clear_paused("campaign")  # a new campaign battle replaces the one that was waiting
	var hud := Hud.new()
	add_child(hud)
	hud.bind(self)
	if "--uitest" in OS.get_cmdline_user_args():
		var ui_test := UITest.new()
		ui_test.level = self
		add_child(ui_test)
	if "--autoplay" in OS.get_cmdline_user_args():
		var bot := AutoPlayer.new()
		bot.level = self
		add_child(bot)
	for a in OS.get_cmdline_user_args():
		if a == "--bench" or a.begins_with("--bench="):  # development: performance bench (EX-281)
			var bench: Node = load("res://src/dev/bench.gd").new()
			bench.set("level", self)
			add_child(bench)
		if a.begins_with("--battleshots="):  # development: the battle's cards and windows captured (EX-402)
			var bs: Node = load("res://src/dev/battle_shots.gd").new()
			bs.set("level", self)
			bs.set("dir", a.trim_prefix("--battleshots="))
			add_child(bs)
		if a.begins_with("--spawn="):  # development: monsters side by side in the battle, then --spawnshot=<png>
			_dev_spawn.call_deferred(a.trim_prefix("--spawn=").split(","))
	Audio.play_context(String(map.get("music", map_id)))
	emit_status.call_deferred()


## Development (--spawn=<id,id…> [--spawnshot=<png>]): the monsters walk in on the first path, the camera on them;
## a capture after a few seconds, then the game quits (checks a sprite's size and that nothing is cut, EX-322/324).
func _dev_spawn(ids: PackedStringArray) -> void:
	var pl: PathLine = paths.values()[0]
	# the point of the path nearest the middle of the screen
	var mid := cam_center
	var best := 0.0
	var best_d := INF
	var off := 0.0
	while off < pl.length:
		var d := pl.lane_point(off, 0).distance_to(mid)
		if d < best_d:
			best_d = d
			best = off
		off += 20.0
	if hero:
		hero.visible = false
		hero.process_mode = Node.PROCESS_MODE_DISABLED
	var out: Array = []
	for i in ids.size():
		if DB.monsters.has(ids[i]):
			var e := spawn_enemy(ids[i], pl, maxf(0.0, best - 260.0 * (ids.size() - 1) / 2.0 + i * 260.0))
			if "--spawnstill" in OS.get_cmdline_user_args():
				e.base_speed = 0.0
			e.hp = e.max_hp * 1000.0
			e.max_hp = e.hp
			out.append(e)
	var shot := ""
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--spawnshot="):
			shot = a.trim_prefix("--spawnshot=")
	if shot == "" or out.is_empty():
		return
	await get_tree().create_timer(1.0, true, false, true).timeout
	if hero:
		hero.visible = false
	for h in find_children("*", "Hud", true, false):
		h.visible = false
	var c := Vector2.ZERO
	for e in out:
		c += (e as Node2D).position / out.size()
	zoom = 1.5
	cam_center = c + Vector2(0, -60)
	_apply_camera()
	await get_tree().create_timer(0.5, true, false, true).timeout
	get_viewport().get_texture().get_image().save_png(shot)
	get_tree().quit()


## Loads, before the battle, what is sure to appear: the monsters of the waves and their spells,
## the first look of every buildable class with its basic attack, the player's spells.
## Upgrades, branches and secondary spells of a class are prefetched in the background as soon as
## its first tower is built (prefetch_class). Loading on first use froze the game up to ~150 ms.
func _preload_atlases() -> void:
	var t0 := Time.get_ticks_msec()
	var dropped := DB.begin_generation()
	DB.choose_sprite_set()
	var mons: Dictionary = DB.monsters
	for ck in Game.available_classes(map):
		var lv0: Dictionary = DB.classes.get(ck, {}).get("levels", [{}])[0]
		DB.outfit_atlas(String(lv0.get("outfit", "")))
		_load_spell_visual(DB.spell_entry(String(lv0.get("attack", ""))))
	for cid in map.get("critters", {}).get("pool", []):
		if DB.critters.has(cid):
			DB.monster_atlas(int(DB.critters[cid]["gfx"]))
	for w in waves:
		for g in w.get("groups", []):
			var m: Dictionary = mons.get(String(g["monster"]), {})
			if m.has("gfx"):
				DB.monster_atlas(int(m["gfx"]))
				for ab in m.get("abilities", []):
					_load_spell_visual(catalog_entry(int(ab.get("dofus_spell", 0))))
					if ab.get("type") == "summon" and mons.has(String(ab.get("creature", ""))):
						DB.monster_atlas(int(mons[String(ab["creature"])]["gfx"]))  # monsters summoned mid-wave
	for sid in [369, 157, 74, 1901, 1902, 1903, 1908, 1909]:  # player spells (Foudroiement, Dopeuls)
		_load_spell_visual(catalog_entry(sid))
	# the other sprite set (4K when zoomed in) loads in the background for what is sure to appear
	var other := "" if DB.sprite_set == "_1x" else "_1x"
	for ck in Game.available_classes(map):
		DB.prefetch("characters" + other, str(DB.classes.get(ck, {}).get("levels", [{}])[0].get("outfit", "")))
	for w in waves:
		for g in w.get("groups", []):
			var m2: Dictionary = mons.get(String(g["monster"]), {})
			if m2.has("gfx"):
				DB.prefetch("monsters" + other, "m%d" % int(m2["gfx"]))
	print("[level] %d atlas en cache (%d libérés) en %d ms" % [DB.cached_atlases(), dropped, Time.get_ticks_msec() - t0])


func _load_spell_visual(entry: Dictionary) -> void:
	var vis: Dictionary = entry.get("visual", {})
	if vis.get("atlas"):
		DB.fx_atlas(String(vis["atlas"]))


var _prefetched_classes: Dictionary = {}


## Background loading of everything a class may show later: outfits of every level and branch,
## spell visuals, summons and their spawn visuals.
func prefetch_class(ck: String) -> void:
	if _prefetched_classes.has(ck):
		return
	_prefetched_classes[ck] = true
	var summons: Dictionary = DB.summons
	var c: Dictionary = DB.classes.get(ck, {})
	var levels: Array = c.get("levels", []).duplicate()
	for br in ["A", "B"]:
		levels += c.get("branches", {}).get(br, {}).get("levels", [])
	for lv in levels:
		DB.prefetch("characters" + DB.sprite_set, str(lv["outfit"]))
		for sk in [lv.get("attack", "")] + lv.get("spells", []):
			DB.prefetch("fx", str(DB.spell_entry(str(sk)).get("visual", {}).get("atlas", "")))
		var sm: Dictionary = lv.get("summon", {})
		for cr in [sm.get("creature", ""), sm.get("extra", "")]:
			if summons.has(cr):
				DB.prefetch("monsters" + DB.sprite_set, "m%d" % int(summons[cr]["gfx"]))
				DB.prefetch("fx", str(catalog_entry(int(summons[cr].get("dofus_spell", 0))).get("visual", {}).get("atlas", "")))


func emit_status() -> void:
	kamas_changed.emit(kamas)
	lives_changed.emit(lives)
	wave_changed.emit(maxi(wave_index, 0), waves.size())
	wave_ready.emit(wave_index + 1, _next_wave_at - time)


const PATH_RUN_OUT := 560.0  ## off-screen road before the entry and after the exit (beyond the painted margin)
const LAYOUT := Vector2(2560, 1440)  ## the battlefield's authored size
const ZOOM_MAX := 2.0
const ZOOM_DEFAULT := 1.35       ## closer than "fit" by default: characters read better (player request)
var view_offset := Vector2.ZERO  ## screen position of the battlefield's origin
var zoom := ZOOM_DEFAULT         ## 1 = the whole battlefield fits the window
var zoom_target := ZOOM_DEFAULT
var cam_center := LAYOUT / 2.0   ## battlefield point at the centre of the screen
var field := LAYOUT               ## this map's battlefield size (map "field"; later maps are larger)
signal framing_changed


## Camera: the battlefield is shown through a zoom and a centre. At zoom 1 the 2560x1440 field fits
## the window (centred; wider/taller windows see the scenery painted around it). The player can zoom
## toward the cursor up to 2x, zoom out until the whole painted scenery fits, and pan; the view never
## leaves the painted area. The HUD anchors to the real edges and follows through world_to_screen().
func _frame_view() -> void:
	_apply_camera()


func _painted_rect() -> Rect2:
	var o: Array = map.get("background_origin", [0, 0])
	var origin := Vector2(float(o[0]), float(o[1]))
	if background and background.texture:
		return Rect2(origin, background.get_rect().size * background.scale)  # the shown region, when there is one
	return Rect2(Vector2.ZERO, field)


func zoom_min() -> float:
	var vis := get_viewport().get_visible_rect().size
	var full := _painted_rect()
	return minf(1.0, maxf(vis.x / full.size.x, vis.y / full.size.y) / view_k())


func _apply_camera(jitter := Vector2.ZERO) -> void:
	var vis := get_viewport().get_visible_rect().size
	zoom = clampf(zoom, zoom_min(), ZOOM_MAX)
	var half := vis / (2.0 * view_scale())
	var full := _painted_rect()
	cam_center.x = clampf(cam_center.x, full.position.x + half.x, full.end.x - half.x) if full.size.x > half.x * 2.0 else full.get_center().x
	cam_center.y = clampf(cam_center.y, full.position.y + half.y, full.end.y - half.y) if full.size.y > half.y * 2.0 else full.get_center().y
	view_offset = (vis / 2.0 - cam_center * view_scale()).round()
	get_viewport().canvas_transform = Transform2D(0.0, Vector2.ONE * view_scale(), 0.0, view_offset + jitter)
	_update_sprite_set()
	framing_changed.emit()


## Screen pixels of the view per battlefield pixel. On a touch screen the view is laid out smaller so the
## interface is bigger (UITheme.ui_scale, EX-285); the battlefield is divided back so zoom 1 still fits it.
func view_scale() -> float:
	return zoom * view_k()


func view_k() -> float:
	# the base size actually in use: smaller only while the view expands (Game._fit_aspect, EX-308)
	return float(get_window().content_scale_size.x) / 2560.0


func world_to_screen(p: Vector2) -> Vector2:
	return p * view_scale() + view_offset


## Zooms by `factor` keeping the battlefield point under `screen_pos` in place (smoothed in _process).
func zoom_at(screen_pos: Vector2, factor: float) -> void:
	_stop_intro()
	_zoom_anchor = screen_pos
	zoom_target = clampf(zoom_target * factor, zoom_min(), ZOOM_MAX)


func pan(screen_delta: Vector2) -> void:
	_stop_intro()
	cam_center -= screen_delta / view_scale()
	_apply_camera()


func reset_camera() -> void:
	_stop_intro()
	zoom_target = ZOOM_DEFAULT
	_zoom_anchor = Vector2(-1, -1)
	cam_center = field / 2.0


var _zoom_anchor := Vector2(-1, -1)


func _camera_step(delta: float) -> bool:
	var real := delta / maxf(Engine.time_scale, 0.01)
	var moved := false
	if absf(zoom - zoom_target) > 0.0005:
		var vis := get_viewport().get_visible_rect().size
		var anchor := _zoom_anchor if _zoom_anchor.x >= 0.0 else vis / 2.0
		var world := (anchor - view_offset) / view_scale()
		zoom = lerpf(zoom, zoom_target, 1.0 - exp(-real * 14.0))
		if absf(zoom - zoom_target) < 0.001:
			zoom = zoom_target
		cam_center = world - (anchor - vis / 2.0) / view_scale()
		moved = true
	var keys := Input.get_vector("cam_left", "cam_right", "cam_up", "cam_down")
	if keys != Vector2.ZERO:
		_stop_intro()
		cam_center += keys * 1100.0 * real / view_scale()
		moved = true
	return moved


## Above ~1.2 screen pixels per battlefield pixel (zoomed in, or 4K screens) the 4K sprites are drawn,
## below it the 1x ones: one texel per pixel either way, like Flash drawing at screen resolution.
func _update_sprite_set() -> void:
	var w := Settings.render_size()  # the resolution the game is drawn at, not the window (EX-281)
	var px := zoom * minf(float(w.x) / 2560.0, float(w.y) / 1440.0)
	var want := DB.sprite_set
	if DB.sprite_set == "_1x" and px > 1.25 and DB.has_sprite_set(""):
		want = ""
	elif DB.sprite_set == "" and px < 1.1 and DB.has_sprite_set("_1x"):
		want = "_1x"
	if want == DB.sprite_set:
		return
	DB.sprite_set = want
	print("[sprites] jeu %s (zoom %.2f)" % ["4K" if want == "" else "1x", zoom])
	for t in towers:
		if is_instance_valid(t):
			t.sprite.swap_atlas(DB.outfit_atlas(String(t.ldef["outfit"])))
	for e in enemies:
		if is_instance_valid(e):
			e.sprite.swap_atlas(DB.monster_atlas(int(e.def["gfx"])))
	for s in summons:
		if is_instance_valid(s) and s.sprite:
			s.sprite.swap_atlas(s.look_atlas())


func _exit_tree() -> void:
	get_viewport().canvas_transform = Transform2D.IDENTITY
	if Game.leave_t0 > 0:
		print("[leavetest] combat retiré de l'arbre : %d ms" % (Time.get_ticks_msec() - Game.leave_t0))


func _build_scene() -> void:
	background = Sprite2D.new()
	background.centered = false
	background.z_index = -100  # always under build slots, glyphs and traps (they use z -1)
	var fs: Array = map.get("field", [LAYOUT.x, LAYOUT.y])
	field = Vector2(float(fs[0]), float(fs[1]))
	cam_center = field / 2.0
	var bg_path := String(map.get("background", ""))
	if ResourceLoader.exists(bg_path):
		background.texture = load(bg_path)
		background.scale = Vector2.ONE / float(map.get("background_density", 1.5))
		var origin: Array = map.get("background_origin", [0, 0])
		background.position = Vector2(float(origin[0]), float(origin[1]))
		if map.has("background_region"):
			# a window of a larger painting (Ultimate biomes: one ground for every stage)
			var rg: Array = map["background_region"]
			background.region_enabled = true
			background.region_rect = Rect2(float(rg[0]), float(rg[1]), float(rg[2]), float(rg[3]))
	add_child(background)
	UltimateTerrain.build(self, map)  # the road and its fringes of a generated stage (nothing on campaign maps)
	for p in map["paths"]:
		var pts := PackedVector2Array()
		for xy in p["points"]:
			pts.append(Vector2(xy[0], xy[1]))
		# the painted road runs on past both ends (compose_map extends it 900 px): monsters walk in from
		# off screen and walk out of it instead of popping in and vanishing at the edge
		var d0 := (pts[0] - pts[1]).normalized()
		var d1 := (pts[pts.size() - 1] - pts[pts.size() - 2]).normalized()
		if not p.get("start_inside", false):
			pts.insert(0, pts[0] + d0 * PATH_RUN_OUT)
		pts.append(pts[pts.size() - 1] + d1 * PATH_RUN_OUT)
		var pl := PathLine.new(p["id"], pts, float(p.get("width", 70)))
		pl.exit_offset = pl.length - PATH_RUN_OUT - 60.0  # lives are lost here, at the battlefield's edge
		paths[p["id"]] = pl
	# subtle road markers: where monsters come in, where they leave (shared ends drawn once)
	var ends := {}
	for pid in paths:
		var pl: PathLine = paths[pid]
		for ex in [false, true]:
			var m := PathMarker.new(pl, ex, field)
			var key := "%s%d,%d" % ["x" if ex else "e", roundi(m.position.x / 40.0), roundi(m.position.y / 40.0)]
			if ends.has(key):
				m.free()
				continue
			ends[key] = true
			add_child(m)
			path_markers.append(m)
	var slot_layer := Node2D.new()
	add_child(slot_layer)
	for i in map["slots"].size():
		var xy: Array = map["slots"][i]
		var s := BuildSlot.new()
		s.position = Vector2(xy[0], xy[1])
		s.index = i
		var near := Vector2.ZERO
		var best := 1e9
		for pid in paths:
			var pl: PathLine = paths[pid]
			var q := pl.point_at(pl.closest_offset(s.position))
			if q.distance_to(s.position) < best:
				best = q.distance_to(s.position)
				near = q
		s.face_toward(near - s.position)
		var specials: Dictionary = map.get("special_slots", {})
		if specials.has(str(i)):
			s.bonus = String(specials[str(i)])
		if map.has("slot_tint"):
			# slabs take the light of the place: pale stone glared on dark ground (Sidimote), D84
			var st: Array = map["slot_tint"]
			s.modulate = Color(float(st[0]), float(st[1]), float(st[2]))
		slot_layer.add_child(s)
		slots.append(s)
	world = Node2D.new()
	world.y_sort_enabled = true
	add_child(world)
	_spawn_hero.call_deferred()
	for d in map.get("interactives", []):
		var mi := MapInteractive.new()
		mi.setup(self, d)
		add_child(mi)
		interactives.append(mi)
	range_ring = RangeRing.new()
	add_child(range_ring)
	add_child(FieldVeil.new(self))  # where monsters cannot be hit yet (EX-212)
	var amb := AmbientFx.new()
	amb.setup(self, map.get("ambient", {"pollen": 40, "leaves": 1.0, "butterflies": 3}))
	if map.has("light"):
		# the light of the place (a moonlit night, a red sanctuary): one tint over the whole battlefield, the
		# interface (its own canvas layers) keeps its colours
		var lt: Array = map["light"]
		var cm := CanvasModulate.new()
		cm.color = Color(float(lt[0]), float(lt[1]), float(lt[2]))
		add_child(cm)
	add_child(amb)
	# "extra_decor": elements added to a map after its ground was painted, standing in the world like the others
	for d in map.get("occluders", []) + map.get("extra_decor", []):
		var occ := Occluder.from_data(self, d)
		if occ:
			world.add_child(occ)
	UltimateTerrain.place_decor(self, map)
	if map.has("foreground"):
		var fg := Sprite2D.new()
		fg.centered = false
		fg.texture = load(String(map["foreground"]))
		fg.scale = background.scale
		fg.position = background.position
		fg.z_index = 20
		add_child(fg)
	fx_layer = Node2D.new()
	fx_layer.z_index = 30
	add_child(fx_layer)
	text_layer = Node2D.new()
	text_layer.z_index = 40
	add_child(text_layer)


# ------------------------------------------------------------------ loop
func _physics_process(delta: float) -> void:
	if finished:
		return
	time += delta
	for k in _spell_cd:
		_spell_cd[k] = maxf(0.0, _spell_cd[k] - delta)
	spell_cooldowns.emit(_spell_cd)
	while not _spawn_queue.is_empty() and _spawn_queue[0][0] <= time:
		var s: Array = _spawn_queue.pop_front()
		var e := spawn_enemy(s[1], paths[s[2]], 0.0, s[3], s[4])
		if _carrier_for == wave_index and s[1] == _carrier_monster and e:
			_carrier_for = -1
			e.make_carrier()
	if _next_wave_at >= 0.0 and time >= _next_wave_at:
		start_next_wave()
	if wave_index >= waves.size() - 1 and _spawn_queue.is_empty() and enemies.is_empty() and wave_index >= 0:
		_end(true)
	elif wave_index >= 0 and _cleared_wave < wave_index and _spawn_queue.is_empty() and enemies.is_empty():
		_cleared_wave = wave_index
		wave_cleared.emit(wave_index + 1, waves.size())
		Audio.event("wave_clear")


var _cleared_wave := -1
var _shake := 0.0
var _shake_strength := 0.0


## Short screen shake (boss death, heavy impacts), on top of the centred framing.
func shake(strength: float, dur: float) -> void:
	strength *= float(Settings.SHAKE_FACTOR[Settings.screen_shake])  # the player may soften or remove it (EX-311)
	if strength <= 0.0:
		return
	_shake = maxf(_shake, dur)
	_shake_strength = maxf(_shake_strength if _shake > 0.0 else 0.0, strength)


## Brief slow motion that eases back to the chosen game speed (real time, not game time).
func slowmo(factor: float, dur: float) -> void:
	Engine.time_scale = Game.speed * factor
	var tw := create_tween().set_ignore_time_scale(true)
	tw.tween_interval(dur * 0.4)
	tw.tween_method(func(v: float): Engine.time_scale = Game.speed * v, factor, 1.0, dur * 0.6)


## Ambient creatures (EX-107): one now and then (map "critters": pool, max, every [min, max] s).
var _critter_in := 6.0
var _critters: Array = []


func _critter_director(delta: float) -> void:
	var cfg: Dictionary = map.get("critters", {})
	var pool: Array = cfg.get("pool", [])
	if pool.is_empty() or finished:
		return
	_critter_in -= delta
	if _critter_in > 0.0:
		return
	var every: Array = cfg.get("every", [20, 45])
	_critter_in = randf_range(float(every[0]), float(every[1]))
	_critters = _critters.filter(func(c): return is_instance_valid(c))
	# quality of the effects (EX-281, D103): no wandering creatures on low, half as many on medium
	var most := int(cfg.get("max", 2)) if Settings.fx(2) else (int(cfg.get("max", 2)) / 2 if Settings.fx(1) else 0)
	if _critters.size() >= most:
		return
	var c := Critter.spawn(self, String(pool.pick_random()))
	if c:
		world.add_child(c)
		_critters.append(c)


func _process(delta: float) -> void:
	_critter_director(delta)
	var moved := _camera_step(delta)
	if _shake <= 0.0:
		if moved:
			_apply_camera()
		return
	_shake -= delta / maxf(Engine.time_scale, 0.01)
	var k := _shake_strength * clampf(_shake * 4.0, 0.0, 1.0)
	_apply_camera(Vector2(randf_range(-k, k), randf_range(-k, k) * 0.6) if _shake > 0.0 else Vector2.ZERO)


const EARLY_CALL_WINDOW := 10.0  ## a wave can be called at most this many seconds ahead of schedule


func can_call_wave() -> bool:
	if wave_index + 1 >= waves.size() or finished:
		return false
	return wave_index < 0 or waiting_player or _next_wave_at - time <= EARLY_CALL_WINDOW


## Kamas the player would earn by calling the next wave right now (shown live on the wave button, EX-259).
## The full bonus holds for EARLY_CALL_HOLD seconds after the call opens (EX-268), then falls to nothing at the
## wave's own start: the player has time to react to the call's announcement without losing kamas.
const EARLY_CALL_HOLD := 2.5


func early_call_bonus() -> int:
	if wave_index < 0 or waiting_player or not can_call_wave() or _next_wave_at <= time:
		return 0
	var opened := minf(EARLY_CALL_WINDOW, _next_wave_at - _wave_started_at)  # time left when the call opened
	var k := clampf((_next_wave_at - time) / maxf(opened - EARLY_CALL_HOLD, 0.5), 0.0, 1.0)
	return int(EARLY_CALL_MAX_BONUS * k)


func start_next_wave(early := false) -> void:
	if wave_index + 1 >= waves.size():
		return
	if early and not can_call_wave():
		return
	if early and _next_wave_at > time:
		_early_calls += 1
		if _early_calls >= 5:
			Save.unlock_achievement("appels_5")
		var bonus := early_call_bonus()
		if bonus > 0:
			# shown near the top of what the camera sees (it was a fixed point of the first map: D79)
			add_kamas(bonus, cam_center + Vector2(0.0, -get_viewport().get_visible_rect().size.y * 0.3 / view_scale()))
			early_bonus.emit(bonus)
		for k in _spell_cd:  # Kingdom Rush rule: calling early shortens spell cooldowns
			_spell_cd[k] = maxf(0.0, _spell_cd[k] - (_next_wave_at - time) * 0.5)
	_take_checkpoint()
	waiting_player = false
	wave_index += 1
	_wave_started_at = time
	var w: Dictionary = waves[wave_index]
	var hp_mult := float(map.get("hp_mult", 1.0)) * float(w.get("hp_mult", 1.0)) * float(DB.progression.get("challenges", {}).get(Game.challenge, {}).get("hp_mult", 1.0))
	for g in w["groups"]:
		var t0 := time + float(g.get("delay", 0.0))
		for i in int(g.get("count", 1)):
			var pid := String(g.get("path", paths.keys()[0]))
			if pid == "random":  # a fork: each monster picks a branch (EX-168)
				pid = String(paths.keys().pick_random())
			_spawn_queue.append([t0 + i * float(g.get("interval", 1.0)), String(g["monster"]), pid, hp_mult, g.get("mods", {})])
	_spawn_queue.sort_custom(func(a, b): return a[0] < b[0])
	wave_size = monsters_left()
	# every few waves the toughest monster of the wave is a mini-boss carrying an item (EX-162)
	var carrier := item_carrier(wave_index)
	if carrier != "":
		_carrier_monster = carrier
		_carrier_for = wave_index
	var last := time if _spawn_queue.is_empty() else float(_spawn_queue.back()[0])
	_wave_gap = float(w.get("next_after", 18.0))
	_next_wave_at = (last + _wave_gap) if wave_index + 1 < waves.size() else -1.0
	wave_changed.emit(wave_index + 1, waves.size())
	wave_ready.emit(wave_index + 1, _next_wave_at - time if _next_wave_at >= 0 else -1.0)
	Audio.event("wave_start")
	if early:
		Audio.event("early_call")
	if w.get("boss", false):
		Audio.play_context(String(map.get("music_boss", map.get("music", map_id) + "_boss")))


## Special wave (EX-416, D139): once per campaign battle, one wave drawn at random (not the first two, not a boss's,
## not the last) becomes the rush of a family of monsters of the map (data/special_waves.json), announced on screen.
## Its total health and its total kamas stay the replaced wave's, so the difficulty plan does not move: the horde
## is as many of the family as that health allows (8 to 40), their health and bounty evened out by the group mods.
## A resumed battle gets the same one back (checkpoint). Development: --specialwave=<event>[@<wave>] forces it,
## --nospecialwave removes it; the measuring robot (--autoplay, --bench) and --uitest have none unless forced.
var special_wave := -1       ## index of this battle's special wave, -1 when there is none
var special_event := ""      ## its event id


func _plan_special_wave(cp: Dictionary) -> void:
	if map.has("ultimate") or DB.special_waves.is_empty():
		return  # the Ultimate mode has its own special stages
	var pool: Array = DB.special_waves.get("maps", {}).get(map_id, [])
	var events: Dictionary = DB.special_waves.get("events", {})
	pool = pool.filter(func(e): return events.has(e))
	var wi := -1
	var ev := ""
	var forced := ""
	var auto := false
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--specialwave="):
			forced = a.trim_prefix("--specialwave=")
		auto = auto or a in ["--autoplay", "--uitest", "--nospecialwave"] or a.begins_with("--bench")
	var sp: Array = cp.get("special", [])
	if sp.size() == 2 and int(sp[0]) >= 0:
		wi = int(sp[0])
		ev = String(sp[1])
	elif forced != "":
		ev = forced.get_slice("@", 0)
		wi = int(forced.get_slice("@", 1)) - 1 if "@" in forced else -1
	elif auto or pool.is_empty():
		return
	else:
		ev = String(pool.pick_random())
	if not events.has(ev):
		return
	if wi < 0:
		var cands: Array = []
		for i in range(2, waves.size() - 1):
			if not waves[i].get("boss", false):
				cands.append(i)
		if cands.is_empty():
			return
		wi = int(cands.pick_random())
	if wi < 0 or wi >= waves.size():
		return
	waves[wi] = special_wave_of(waves[wi], ev, events[ev])
	special_wave = wi
	special_event = ev
	print("[specialwave] vague %d : %s, %d monstres" % [wi + 1, ev, (waves[wi]["groups"] as Array).reduce(func(s, g): return s + int(g.get("count", 1)), 0)])


## The horde replacing `w`: same total health and kamas, the family's monsters in turn, packed tight.
static func special_wave_of(w: Dictionary, ev: String, e: Dictionary) -> Dictionary:
	var hp := 0.0
	var bounty := 0.0
	var span := 0.0
	for g in w.get("groups", []):
		var m: Dictionary = DB.monsters.get(String(g["monster"]), {})
		var k := float(g.get("mods", {}).get("hp", 1.0))
		hp += float(m.get("hp", 0)) * k * int(g.get("count", 1))
		bounty += float(m.get("bounty", 0)) * float(g.get("mods", {}).get("bounty", 1.0)) * int(g.get("count", 1))
		span = maxf(span, float(g.get("delay", 0.0)) + float(g.get("interval", 1.0)) * (int(g.get("count", 1)) - 1))
	var fam: Array = (e.get("monsters", []) as Array).filter(func(id): return DB.monsters.has(String(id)))
	if fam.is_empty() or hp <= 0.0:
		return w
	var mean_hp := 0.0
	var mean_b := 0.0
	for id in fam:
		mean_hp += float(DB.monsters[id]["hp"]) / fam.size()
		mean_b += float(DB.monsters[id].get("bounty", 1)) / fam.size()
	var n := clampi(roundi(hp / mean_hp), 8, 40)
	var hp_k := hp / (n * mean_hp)            # 1 unless the horde was capped at 8 or 40
	var b_k := bounty / maxf(n * mean_b, 1.0)  # the same kamas as the wave it replaces
	# packs of the family in turn, tighter than a normal wave: a rush, over about the same time
	var groups: Array = []
	var per := ceili(float(n) / fam.size())
	var interval := clampf(span / maxf(n, 1.0) * 0.8, 0.32, 0.75)
	var left := n
	for i in fam.size():
		var c := mini(per, left)
		if c <= 0:
			break
		left -= c
		groups.append({"monster": String(fam[i]), "count": c, "interval": interval, "delay": i * (c * interval * 0.55),
			"path": "random" if w.get("groups", [{}])[0].get("path", "") == "random" else w.get("groups", [{}])[0].get("path", ""),
			"mods": {"hp": hp_k, "bounty": b_k}})
	for g in groups:
		if String(g["path"]) == "":
			g.erase("path")
	var out := w.duplicate(true)
	out["groups"] = groups
	out["special"] = ev
	return out


## The monster of a wave that carries an item (every few waves, its toughest one, EX-162), "" when none.
func item_carrier(wi: int) -> String:
	var every := int(map.get("item_every", 3))
	if wi < 0 or wi >= waves.size() or every <= 0 or (wi + 1) % every != 0 or waves[wi].get("boss", false):
		return ""
	var best := -1.0
	var out := ""
	for g in waves[wi]["groups"]:
		var hp := float(DB.monsters.get(String(g["monster"]), {}).get("hp", 0))
		if hp > best:
			best = hp
			out = String(g["monster"])
	return out


## Monsters still to beat: on the field and still to come out (EX-394).
func monsters_left() -> int:
	return _spawn_queue.size() + enemies.size()


## Composition of the next wave for the HUD preview: monster -> count.
func next_wave_preview() -> Dictionary:
	var out := {}
	if wave_index + 1 < waves.size():
		for g in waves[wave_index + 1]["groups"]:
			out[g["monster"]] = int(out.get(g["monster"], 0)) + int(g.get("count", 1))
	return out


## Pause between the end of a wave's spawns and the next wave (map data "next_after").
func wave_gap() -> float:
	return _wave_gap


func seconds_to_next_wave() -> float:
	if wave_index < 0 or waiting_player:
		return 0.0  # waiting for the player to start the battle (or to pick a resumed one up)
	return _next_wave_at - time if _next_wave_at >= 0.0 else -1.0


# ------------------------------------------------------------------ spawning
func spawn_enemy(monster_id: String, path: PathLine, at_offset := 0.0, hp_mult := 1.0, mods: Dictionary = {}) -> Enemy:
	var e := Enemy.new()
	world.add_child(e)
	e.setup(self, monster_id, path, hp_mult)
	e.apply_mods(mods)
	e.offset = at_offset
	e.position = path.lane_point(at_offset, e.lane)
	e.died.connect(_on_enemy_died)
	e.leaked.connect(_on_enemy_leaked)
	enemies.append(e)
	if not _seen_monsters.has(monster_id):
		_seen_monsters[monster_id] = true
		monster_first_seen.emit(e)
	if e.is_boss:
		boss_appeared.emit(e)
		Audio.event("boss_appear")
		shake(6.0, 0.3)
	return e


func spawn_summon(summon_id: String, tower: Node, rally: Vector2, from: Vector2) -> Summon:
	var s := Summon.new()
	s.position = from
	world.add_child(s)
	s.setup(self, summon_id, tower, rally, meta_mult("summon_hp", ""))
	s.tree_exited.connect(func(): summons.erase(s))
	summons.append(s)
	return s


func build_tower(slot: BuildSlot, class_key: String) -> Tower:
	var cost := int(DB.classes[class_key]["levels"][0]["cost"])
	if kamas < cost or slot.tower != null:
		return null
	spend(cost)
	stat_spent += cost
	placed[class_key] = int(placed.get(class_key, 0)) + 1
	prefetch_class(class_key)
	if get_tree().paused:
		Save.unlock_achievement("pause_tactique")  # built during the pause to think (EX-345)
	var t := Tower.new()
	world.add_child(t)
	t.setup(self, class_key, slot)
	slot.tower = t
	towers.append(t)
	t.appear()
	return t


func upgrade_tower(t: Tower, branch := "") -> bool:
	var cost := t.next_cost(branch)
	if cost < 0 or kamas < cost:
		return false
	spend(cost)
	stat_spent += cost
	stat_upgrades += 1
	t.upgrade(branch)
	return true


func sell_tower(t: Tower) -> void:
	Audio.event("tower_sell")
	Juice.ring(fx_layer, t.position, Color(1.0, 0.85, 0.3, 0.8), 70.0)
	add_kamas(t.sell_value(), t.position)
	stat_sold += 1
	t.slot.tower = null
	towers.erase(t)
	t.remove()
	selection_changed.emit(null)


func _on_enemy_died(e: Enemy, killer: Node) -> void:
	enemies.erase(e)
	stat_kills += 1
	if e.elite:
		stat_elites += 1
	if e.is_boss:
		stat_bosses += 1
		_boss_down(e)
		Save.count_boss_kill()
	add_kamas(maxi(1, int(round(float(e.def.get("bounty", 1)) * bounty_mult * e.bounty_mult * (1.0 + dofus("kamas_pct") / 100.0)))), e.position)
	if e.is_boss and map.has("ultimate"):
		_drop_dofus(e)
	if killer is Tower and (killer as Tower).item_bonus.has("kamas_pct"):
		var extra := int(round(float(e.def.get("bounty", 1)) * float(killer.item_bonus["kamas_pct"]) / 100.0))
		if extra > 0:
			add_kamas(extra, e.position + Vector2(0, -30))
	if e.carrier:
		_drop_item(e)
	for t in towers:
		t.on_kill_nearby(e)
	_kill_juice(e)
	if hero and hero.alive and (killer == hero or hero.position.distance_to(e.position) < 420.0):
		hero.kills += 1


## Kill feedback (EX-152): a puff ring and a spinning kama that hops out of the monster; kills chained
## within 1.5 s build a combo ("Combo ×5 !") with a growing pitch, a big one shakes the screen a little.
var _combo := 0
var _combo_until := 0.0


signal kill_streak(count: int)  ## a combo reached a round number (10, 20, 30...): the HUD celebrates it
signal big_kill(at: Vector2, coins: int)  ## an elite, a mini-boss or a boss fell: its kamas fly to the counter


func _kill_juice(e: Enemy) -> void:
	Juice.ring(fx_layer, e.position, Color(1.0, 0.95, 0.8, 0.7), 46.0, 0.3, 3.0)
	Juice.puff(fx_layer, e.position + Vector2(0, -40), Color(1.0, 0.95, 0.85), 6)
	_coin_hop(e.position + Vector2(0, -30))
	if e.is_boss or e.elite or e.carrier:
		big_kill.emit(e.position, 12 if e.is_boss else 6)
		if not e.is_boss:
			shake(5.0, 0.2)
			Juice.sparkles(fx_layer, e.position + Vector2(0, -50), Color("ffd34a"), 12, 60.0)
	if time > _combo_until:
		_combo = 0
	_combo += 1
	_combo_until = time + 1.5
	if _combo >= 10:
		Save.unlock_achievement("combo_10")
	if _combo >= 25:
		Save.unlock_achievement("combo_25")
	if _combo >= 3:
		var col := Color("ffd34a").lerp(Color("ff6a3a"), clampf((_combo - 3) / 10.0, 0.0, 1.0))
		Juice.float_text(text_layer, e.position + Vector2(0, -130), I18n.t("Combo ×%d !") % _combo, col, 30 + mini(_combo, 12) * 2, 60.0)
		Audio.sfx("pic", -9.0, "Events", "", 1.0 + minf(_combo * 0.06, 0.8), false)
		if _combo % 10 == 0:
			kill_streak.emit(_combo)
			Audio.event("streak")
		if _combo % 5 == 0:
			shake(4.0, 0.15)
			Juice.sparkles(fx_layer, e.position + Vector2(0, -50), col, 14, 70.0)


func _coin_hop(at: Vector2) -> void:
	var path := UITheme.SKIN + "KamaSymbol.png"
	if not ResourceLoader.exists(path):
		return
	var c := Sprite2D.new()
	c.texture = load(path)
	c.scale = Vector2.ONE * 0.5
	c.position = at
	fx_layer.add_child(c)
	var side := randf_range(-50.0, 50.0)
	var tw := c.create_tween().set_parallel(true)
	tw.tween_property(c, "position:x", at.x + side, 0.55)
	tw.tween_method(func(k: float): c.position.y = at.y - sin(k * PI) * 70.0 + k * 30.0; c.scale.x = 0.5 * absf(cos(k * 9.0)) + 0.05, 0.0, 1.0, 0.55)
	tw.chain().tween_property(c, "modulate:a", 0.0, 0.2)
	tw.chain().tween_callback(c.queue_free)


func _boss_down(e: Enemy) -> void:
	Audio.event("boss_kill")
	shake(14.0, 0.5)
	slowmo(0.3, 0.9)
	Juice.ring(fx_layer, e.position, Color(1.0, 0.85, 0.35, 0.9), 220.0, 0.7, 7.0)
	Juice.ring(fx_layer, e.position, Color(1.0, 1.0, 1.0, 0.7), 140.0, 0.5, 4.0)
	Juice.sparkles(fx_layer, e.position + Vector2(0, -60), Color("ffd34a"), 26, 90.0)
	Juice.float_text(text_layer, e.position + Vector2(0, -150), I18n.t("%s vaincu !") % String(e.def.get("display_name", e.def["name"])), Color("ffd34a"), 44, 90.0)
	boss_defeated.emit(e)


func _on_enemy_leaked(e: Enemy) -> void:
	enemies.erase(e)
	stat_leaks += 1
	var lost := mini(lives, int(e.def.get("lives", 1)))
	lives = maxi(0, lives - int(e.def.get("lives", 1)))
	life_lost.emit(e.position, lost)
	lives_changed.emit(lives)
	Audio.event("life_lost")
	# where it got through (EX-423): a red burst, the lives it took; harder when few are left
	var red := Color("e0453a")
	Juice.ring(fx_layer, e.position, Color(red, 0.85), 130.0, 0.45, 5.0)
	Juice.puff(fx_layer, e.position + Vector2(0, -30), Color("7a1c18"), 8, 1.2)
	Juice.sparkles(fx_layer, e.position + Vector2(0, -50), red, 12, 70.0)
	Juice.float_text(text_layer, e.position + Vector2(0, -120), "−%d ♥" % lost, red, 40, 80.0)
	shake(9.0 if lives <= 5 else 6.0, 0.25)
	if lives > 0 and lives <= 3:
		slowmo(0.45, 0.6)
	if lives <= 0:
		_end(false)


# ------------------------------------------------------------------ economy
func add_kamas(n: int, at := Vector2.ZERO) -> void:
	if n <= 0:
		return
	kamas += n
	kamas_changed.emit(kamas)
	if kamas >= 2000:
		Save.unlock_achievement("kamas_2000")
	if at != Vector2.ZERO:
		Audio.event("reward_kamas")
		if Settings.show_damage_numbers:
			damage_text(at + Vector2(0, -40), n, "gold")


## The chosen hero stands on the main road, a little before its middle (EX-159).
func _spawn_hero() -> void:
	var hid := Game.chosen_hero()
	if hid == "":
		return
	var pl: PathLine = paths[paths.keys()[0]]
	var at := pl.point_at(minf(pl.exit_offset, pl.length) * 0.45)
	hero = Hero.new()
	world.add_child(hero)
	if _restore_hero_at != Vector2.INF:
		at = _restore_hero_at
	var hlv := Save.hero_level(hid)
	var hranks: Dictionary = Save.hero_record(hid)["ranks"]
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--hero-level="):
			# development: every hero measured at the same level, its spells at the matching ranks (balance, D97)
			hlv = int(a.trim_prefix("--hero-level="))
			hranks = {}
			for sp in DB.heroes[hid].get("spells", []):
				hranks[sp["id"]] = clampi(1 + (hlv - 1) / 4, 1, 3)
	hero.setup_hero(self, hid, hlv, hranks, at)
	if _restore_special_cd >= 0.0:
		hero.special_cd = _restore_special_cd
	Juice.drop_in(hero, hero.sprite, 120.0)
	_intro_camera(hero.position + Vector2(0, -50))


## Opening shot (EX-413): the battle does not start zoomed in. The camera starts close on the hero, then pulls back
## smoothly until as much of the map as the window can hold is in view (the widest zoom, the painted area centred).
## Moving the camera (wheel, drag, keys) during it hands the camera back at once; reduced motion skips it.
## Driven frame by frame with a capped step (a frame frozen by loading moves it 0.25 s at most, not to its end), still
## running under a tutorial's pause; it starts no closer than the sprites already loaded stay sharp (EX-354).
const INTRO_HOLD := 0.35   ## a beat on the hero as it lands
const INTRO_TIME := 2.0    ## the pull-back
var _intro := {}           ## from, to, z_start, z_end, t, last (µs) while the opening shot runs


func _intro_step() -> void:
	if _intro.is_empty():
		return
	var now := Time.get_ticks_usec()
	_intro["t"] = float(_intro["t"]) + minf(float(now - int(_intro["last"])) / 1e6, 0.25)
	_intro["last"] = now
	var k := clampf((float(_intro["t"]) - INTRO_HOLD) / INTRO_TIME, 0.0, 1.0)
	k = 0.5 - 0.5 * cos(PI * k)  # sine in-out
	# zoom in log space, so the pull-back feels even all the way; the centre glides with it
	zoom = exp(lerpf(log(float(_intro["z_start"])), log(float(_intro["z_end"])), k))
	zoom_target = zoom
	cam_center = (_intro["from"] as Vector2).lerp(_intro["to"], k)
	_apply_camera()
	if float(_intro["t"]) >= INTRO_HOLD + INTRO_TIME:
		_stop_intro()


func _intro_camera(from: Vector2) -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--spawn"):
			return
	var z_end := zoom_min()
	var c_end := _painted_rect().get_center()
	if Juice.calm():
		zoom = z_end
		zoom_target = z_end
		cam_center = c_end
		_apply_camera()
		return
	# as close as the sprite set in use stays one texel per pixel (no switch to the 4K set for two seconds)
	var w := Settings.render_size()
	var base := minf(float(w.x) / 2560.0, float(w.y) / 1440.0)
	var sharp := 1.2 / base if DB.sprite_set == "_1x" else ZOOM_MAX
	var z_start := clampf(minf(ZOOM_MAX * 0.95, sharp), z_end, ZOOM_MAX)
	_stop_intro()
	_intro = {"from": from, "to": c_end, "z_start": z_start, "z_end": z_end, "t": 0.0, "last": Time.get_ticks_usec()}
	# the tree's frame signal still comes under a pause (a tutorial's window), unlike _process
	get_tree().process_frame.connect(_intro_step)
	zoom = z_start
	zoom_target = z_start
	cam_center = from
	_apply_camera()
	# development (--introshots=<dir>): the opening shot captured every 0.4 s, then the game quits
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--introshots="):
			var dir := a.trim_prefix("--introshots=")
			DirAccess.make_dir_recursive_absolute(dir)
			for i in 8:
				await RenderingServer.frame_post_draw
				get_viewport().get_texture().get_image().save_png("%s/intro_%d.png" % [dir, i])
				print("[introshots] %d  %.2f s  zoom %.2f" % [i, Time.get_ticks_msec() / 1000.0, zoom])
				await get_tree().create_timer(0.4, true, false, true).timeout
			get_tree().quit()


## The player takes the camera: the opening shot stops where it is.
func _stop_intro() -> void:
	if not _intro.is_empty():
		_intro = {}
		zoom_target = zoom
	if get_tree() and get_tree().process_frame.is_connected(_intro_step):
		get_tree().process_frame.disconnect(_intro_step)


## A mini-boss died: one item from what this monster drops in the client (else from the map's monsters or the
## stat items no monster drops, EX-327).
func _drop_item(e: Enemy) -> void:
	var key := String(e.id)
	var pool: Array = []
	var map_mons := {}
	for w in waves:
		for g in w["groups"]:
			map_mons[String(g["monster"])] = true
	for pass_i in 3:
		for iid in DB.items:
			if _items_seen.has(iid):
				continue
			var dr: Array = DB.items[iid].get("droppers", [])
			if (pass_i == 0 and dr.has(key)) or (pass_i == 1 and (dr.is_empty() or dr.any(func(d): return map_mons.has(d)))) or pass_i == 2:
				pool.append(iid)
		if not pool.is_empty():
			break
	if pool.is_empty():
		return
	var iid: String = pool.pick_random()
	_items_seen.append(iid)
	Save.mark_seen("items", iid)  # the collection page shows it from now on (EX-328)
	bag.append(iid)
	item_dropped.emit(iid, e.position)
	bag_changed.emit()


func equip_item(item_id: String, t: Tower) -> bool:
	if not bag.has(item_id) or t == null or t.item != "":
		return false
	bag.erase(item_id)
	t.equip(item_id)
	_items_equipped += 1
	if _items_equipped >= 5:
		Save.unlock_achievement("objets_5")
	bag_changed.emit()
	return true


func spend(n: int) -> void:
	kamas -= n
	kamas_changed.emit(kamas)


## Permanent upgrade multipliers (star tree). 1.0 until the tree is implemented in the next phase.
## Permanent star-tree bonuses (EX-169): "damage", "range", "summon_hp" raise, "cooldown", "spell" lower.
## Ultimate mode: one stat summed over the Dofus of the run (EX-319); 0 elsewhere.
func dofus(stat: String) -> float:
	return Ultimate.dofus_stat(stat) if map.has("ultimate") else 0.0


## Damage multiplier of the Dofus (Pourpre: % Dommages, Tacheté: % final damage).
func dofus_dmg_k() -> float:
	if not map.has("ultimate"):
		return 1.0
	return (1.0 + dofus("dmg_pct") / 100.0) * (1.0 + dofus("final_pct") / 100.0)


func _drop_dofus(e: Enemy) -> void:
	var key := Ultimate.drop_dofus()
	if key == "":
		return
	if Ultimate.dofus_owned().size() >= 6:
		Save.unlock_achievement("dofus_6")
	# what depends on it at once: the towers' range, the hero's and summons' health
	for t in towers:
		t._apply_level(t.lvl, t.branch)
	var fxv: Variant = Ultimate.DOFUS[key]["fx"].get("hp_flat", 0)
	var add := float(Ultimate.dofus_owned()[key][0]) if fxv is String else float(fxv)
	if add != 0.0:
		var alive_ones: Array = summons.filter(func(s): return is_instance_valid(s) and s.alive)
		if hero and hero.alive and not alive_ones.has(hero):
			alive_ones.append(hero)
		for s in alive_ones:
			s.max_hp += add
			s.hp += add
	dofus_dropped.emit(key, e.position)


func meta_mult(stat: String, _class_key: String) -> float:
	var v := Save.upgrade_value(stat) / 100.0
	if stat == "cooldown" or stat == "spell":
		return maxf(1.0 - v, 0.4)
	return 1.0 + v


# ------------------------------------------------------------------ spatial queries
func iso_dist(a: Vector2, b: Vector2) -> float:
	var d := b - a
	return Vector2(d.x, d.y / ISO_Y).length()


## Monsters can be hit only inside the battlefield (walking in from off screen, or leaving it, they cannot).
func is_on_field(p: Vector2) -> bool:
	return Rect2(Vector2(-40, -40), field + Vector2(80, 80)).has_point(p)


func enemies_in_radius(pos: Vector2, r: float) -> Array:
	var out: Array = []
	for e in enemies:
		# monsters still walking in from off screen cannot be hit yet
		if e.alive and not e.hidden() and is_on_field(e.position) and iso_dist(pos, e.position) <= r:
			out.append(e)
	return out


func summons_in_radius(pos: Vector2, r: float) -> Array:
	var out: Array = []
	for s in summons:
		if s.alive and iso_dist(pos, s.position) <= r:
			out.append(s)
	return out


func towers_in_radius(pos: Vector2, r: float) -> Array:
	var out: Array = []
	for t in towers:
		if iso_dist(pos, t.position) <= r:
			out.append(t)
	return out


func densest_point(near: Vector2, r: float) -> Vector2:
	var best := near
	var best_n := 0
	for e in enemies_in_radius(near, r * 3.0):
		var n := enemies_in_radius(e.position, r).size()
		if n > best_n:
			best_n = n
			best = e.position
	return best


func _closest_path(pos: Vector2) -> PathLine:
	var best: PathLine = null
	var best_d := INF
	for p: PathLine in paths.values():
		var d: float = pos.distance_to(p.point_at(p.closest_offset(pos)))
		if d < best_d:
			best_d = d
			best = p
	return best


## Point on the road near `pos`, within `r` of `origin` (summon rally points).
func rally_point_for(pos: Vector2, r: float, origin := Vector2.INF) -> Vector2:
	if origin == Vector2.INF:
		origin = pos
	var p := _closest_path(pos)
	var pt := p.point_at(p.closest_offset(pos))
	if iso_dist(origin, pt) > r:
		pt = origin + (pt - origin).normalized() * r * 0.9
	return pt


## Glyphs land slightly ahead of the targeted monster on its road.
func zone_point(pos: Vector2, target: Enemy) -> Vector2:
	if is_instance_valid(target):
		return target.path.point_at(target.offset + 60.0)
	var p := _closest_path(pos)
	return p.point_at(p.closest_offset(pos))


## Traps go on the road inside the tower range, as early on the route as possible.
func trap_point(origin: Vector2, r: float) -> Vector2:
	var best := origin
	var best_off := INF
	for p: PathLine in paths.values():
		var s := 0.0
		while s < p.length:
			var pt := p.point_at(s)
			if iso_dist(origin, pt) <= r * 0.85 and s < best_off:
				best_off = s
				best = pt
				break
			s += 20.0
	return best + Vector2(randf_range(-20, 20), randf_range(-10, 10))


# ------------------------------------------------------------------ spell resolution
func apply_spell_hit(payload: Dictionary, target: Enemy) -> void:
	var sp: Dictionary = payload["spell"]
	var src: Node = payload["source"]
	var roll: Dictionary = src.roll_damage(sp, target, payload["dmg_mult"]) if src is Tower else {"dmg": Combat.roll(sp.get("dmg", [0, 0])) * payload["dmg_mult"], "crit": false}
	var el := String(sp.get("el", "neutre"))
	var dealt := 0.0
	if roll["dmg"] > 0.0:
		crit_pending = bool(roll.get("crit", false))
		dealt = target.take_damage(roll["dmg"], el, src)
		if crit_pending:
			crit_pending = false
			Audio.event("crit")
			Juice.puff(fx_layer, target.position + Vector2(0, -50), Color("ffd27a"), 4, 0.7)
	var effects: Array = sp.get("effects", [])
	if effects.any(func(e): return e.has("carry")):
		effects = effects.map(func(e): return e.merged({"carrier": src}) if e.has("carry") else e)
	if payload.has("land_entry"):  # thrown target: the clip's landing part travels with the knockback
		effects = effects.map(func(e): return e.merged({"land_entry": payload["land_entry"]}) if e.get("type") == "push" else e)
	target.apply_effects(effects, src, el, dealt)


func apply_spell_area(payload: Dictionary, center: Vector2, radius := -1.0) -> void:
	var sp: Dictionary = payload["spell"]
	var r := radius if radius > 0.0 else float(sp.get("radius", 100))
	for e in enemies_in_radius(center, r):
		apply_spell_hit(payload, e)


func apply_spell_line(payload: Dictionary, from: Vector2, dir: Vector2, length: float, width: float) -> void:
	for e in enemies:
		# same rule as enemies_in_radius: buried monsters and those outside the battlefield cannot be hit
		if not e.alive or e.hidden() or not is_on_field(e.position):
			continue
		var rel: Vector2 = e.position - from
		var along := rel.dot(dir)
		if along >= 0.0 and along <= length and absf(rel.cross(dir)) <= width * 0.5:
			apply_spell_hit(payload, e)


func spawn_zone(sp: Dictionary, source: Node, pos: Vector2, kind: String, dmg_mult := 1.0) -> void:
	var z := Zone.new()
	z.dmg_mult = dmg_mult
	z.setup(self, sp, source, pos, kind)
	z.set_meta("owner", source)
	add_child(z)
	move_child(z, background.get_index() + 1)


func count_zones(source: Node, kind: String) -> int:
	var n := 0
	for c in get_children():
		if c is Zone and c.kind == kind and c.has_meta("owner") and c.get_meta("owner") == source:
			n += 1
	return n


# ------------------------------------------------------------------ pools
## Plays the original visual of a catalogued spell (data/spell_catalog.json) and calls on_impact when it lands.
func play_spell(entry: Dictionary, from: Vector2, target_node: Node2D, aim: Vector2, on_impact: Callable,
		proj_speed := 0.0, skip_launch := false) -> void:
	if entry.is_empty():
		if on_impact.is_valid():
			on_impact.call()
		return
	var v := SpellVisual.new()
	v.entry = entry
	v.from = from
	v.target = target_node
	v.target_pos = aim
	v.on_impact = on_impact
	var kind := String(entry.get("visual", {}).get("kind", ""))
	v.speed = proj_speed if proj_speed > 0.0 else (850.0 if kind == "projectile_arc" else 1150.0)
	if skip_launch:
		v.show_parts = {"launch": false, "flight": true, "impact": true}
	fx_layer.add_child(v)
	v._begin()


func catalog_entry(dofus_id: int) -> Dictionary:
	return DB.catalog.get(str(dofus_id), {})


var crit_pending := false  ## the hit being resolved is a critical one: its number pops (EX-253)


## A hero's special spell landed: the tally of what it caught.
func special_impact(at: Vector2, col: Color, touched: int) -> void:
	if touched > 0:
		Juice.float_text(text_layer, at + Vector2(0, -40), I18n.t("%d touché" if touched <= 1 else "%d touchés") % touched, col.lightened(0.3), 28, 40.0)


func damage_text(pos: Vector2, value: float, kind: String) -> void:
	if not Settings.show_damage_numbers or value < 1.0:
		return
	var t: DamageText = null
	for c in _text_pool:
		if not c.visible:
			t = c
			break
	if t == null:
		if _text_pool.size() >= 80:
			return
		t = DamageText.new()
		text_layer.add_child(t)
		_text_pool.append(t)
	t.start(pos, value, kind, crit_pending and kind != "gold" and kind != "heal")


# ------------------------------------------------------------------ player spells
func spell_ready(id: String) -> bool:
	return _spell_cd.get(id, 0.0) <= 0.0


func spell_cooldown_ratio(id: String) -> float:
	return _spell_cd[id] / float(_spell_def[id]["cd"])


func cast_player_spell(id: String, pos: Vector2) -> bool:
	if not spell_ready(id) or finished:
		return false
	if DB.progression.get("challenges", {}).get(Game.challenge, {}).get("no_player_spells", false):
		return false
	match id:
		"dopeul":
			var p := rally_point_for(pos, 1e6)
			var ids := _dopeul_ids()
			for i in int(_spell_def["dopeul"]["count"]):
				var s := spawn_summon(ids[i % ids.size()], null, p + Vector2(-30 + 60 * i, 6 * i), p + Vector2(-30 + 60 * i, 6 * i))
				s.lifetime = float(_spell_def["dopeul"]["dur"])
		"colere":
			# Foudroiement (client spell 369, fire): lightning strikes the area; damage when the clip lands
			var sp := {"dmg": _spell_def["colere"]["dmg"], "el": "feu", "effects": [{"type": "stun", "dur": 1.0}]}
			play_spell(catalog_entry(369), pos, null, pos, func():
				apply_spell_area({"spell": sp, "source": self, "dmg_mult": meta_mult("spell", "")}, pos, _spell_def["colere"]["radius"]))
	_spell_cd[id] = float(_spell_def[id]["cd"]) * meta_mult("spell", "")
	return true


## Dopeuls of the classes the player has built (most built first); Iop/Féca by default.
func _dopeul_ids() -> Array:
	var count := {}
	for t in towers:
		var id := "dopeul_" + t.class_key
		if DB.summons.has(id):
			count[id] = int(count.get(id, 0)) + 1
	var ids := count.keys()
	ids.sort_custom(func(a, b): return count[a] > count[b])
	if ids.is_empty():
		ids = ["dopeul_iop", "dopeul_feca"]
	return ids


# ------------------------------------------------------------------ pause and resume (EX-255)
## A battle left through the pause menu is picked up at the start of the wave that was running: kamas, lives,
## towers (level, path, masteries, item, target, rally point), bag, spell cooldowns. The checkpoint is taken in
## memory each time a wave starts; it is written to the save only when the player leaves (or closes the game).
var _checkpoint: Dictionary = {}
var waiting_player := false          ## a resumed battle waits for the player to call its wave
var _restore_hero_at := Vector2.INF


func _mode() -> String:
	return "ultimate" if map.has("ultimate") else "campaign"


func _take_checkpoint() -> void:
	var ts: Array = []
	for t in towers:
		if not is_instance_valid(t):
			continue
		ts.append({"slot": t.slot.index, "class": t.class_key, "lvl": t.lvl, "branch": t.branch, "invested": t.invested, "item": t.item,
			"target": t.target_mode, "rally": [t._rally.x, t._rally.y], "skills": t.skill_ranks.duplicate()})
	_checkpoint = {"map": map_id, "wave": wave_index + 1, "kamas": kamas, "lives": lives, "max_lives": max_lives, "towers": ts,
		"bag": bag.duplicate(), "items_seen": _items_seen.duplicate(), "items_equipped": _items_equipped,
		"spell_cd": _spell_cd.duplicate(), "team": Game.available_classes(map), "hero": Game.chosen_hero(), "challenge": Game.challenge,
		"hero_at": [hero.rally.x, hero.rally.y] if hero else [], "special_cd": hero.special_cd if hero else 0.0,
		"stats": [stat_kills, stat_elites, stat_bosses, stat_leaks], "placed": placed.duplicate(),
		"stats2": [stat_upgrades, stat_sold, stat_spent], "special": [special_wave, special_event]}
	if map.has("ultimate"):
		_checkpoint["seed"] = String(map["ultimate"]["seed"])
		_checkpoint["stage"] = int(map["ultimate"]["stage"])


## True when leaving now keeps something to come back to.
func can_resume_later() -> bool:
	return not _checkpoint.is_empty() and not finished


## Writes the checkpoint: the player leaves and will come back (pause menu, game closed during a battle).
func save_checkpoint() -> void:
	if can_resume_later() and "--uitest" not in OS.get_cmdline_user_args():
		Save.set_paused(_mode(), _checkpoint)


func drop_checkpoint() -> void:
	_checkpoint = {}
	Save.clear_paused(_mode())


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST or what == NOTIFICATION_APPLICATION_PAUSED:
		save_checkpoint()
		Save.flush()


func _restore(cp: Dictionary) -> void:
	if cp.is_empty() or String(cp.get("map", "")) != map_id:
		return
	kamas = int(cp.get("kamas", kamas))
	lives = int(cp.get("lives", lives))
	max_lives = int(cp.get("max_lives", max_lives))
	wave_index = clampi(int(cp.get("wave", 0)) - 1, -1, waves.size() - 2)
	_cleared_wave = wave_index
	waiting_player = wave_index >= 0
	for d in cp.get("towers", []):
		var si := int(d.get("slot", -1))
		var ck := String(d.get("class", ""))
		if si < 0 or si >= slots.size() or not DB.classes.has(ck) or slots[si].tower != null:
			continue
		prefetch_class(ck)
		var t := Tower.new()
		world.add_child(t)
		t.setup(self, ck, slots[si])
		slots[si].tower = t
		towers.append(t)
		var lv := clampi(int(d.get("lvl", 0)), 0, 4)
		var br := String(d.get("branch", ""))
		if lv >= 3 and not DB.classes[ck]["branches"].has(br):
			lv = 2
			br = ""
		if lv > 0:
			t._apply_level(lv, br)
		for k in d.get("skills", {}):
			t.skill_ranks[String(k)] = int(d["skills"][k])
		var iid := String(d.get("item", ""))
		if iid != "" and DB.items.has(iid):
			t.equip(iid)
		t.invested = int(d.get("invested", t.invested))
		if Tower.TARGET_MODES.has(String(d.get("target", ""))):
			t.target_mode = String(d["target"])
		var r: Array = d.get("rally", [])
		if r.size() == 2:
			t.set_rally(Vector2(float(r[0]), float(r[1])))
	bag = []
	for iid in cp.get("bag", []):
		if DB.items.has(String(iid)):
			bag.append(String(iid))
	_items_seen = (cp.get("items_seen", []) as Array).duplicate()
	_items_equipped = int(cp.get("items_equipped", 0))
	for k in cp.get("spell_cd", {}):
		if _spell_cd.has(k):
			_spell_cd[k] = float(cp["spell_cd"][k])
	var st: Array = cp.get("stats", [])
	if st.size() == 4:
		stat_kills = int(st[0])
		stat_elites = int(st[1])
		stat_bosses = int(st[2])
		stat_leaks = int(st[3])
	var s2: Array = cp.get("stats2", [])
	if s2.size() == 3:
		stat_upgrades = int(s2[0])
		stat_sold = int(s2[1])
		stat_spent = int(s2[2])
	placed = {}
	for k in cp.get("placed", {}):
		placed[String(k)] = int(cp["placed"][k])
	if placed.is_empty():  # a checkpoint from before 0.50: the towers standing at least
		for d in cp.get("towers", []):
			placed[String(d["class"])] = int(placed.get(String(d["class"]), 0)) + 1
	var ha: Array = cp.get("hero_at", [])
	if ha.size() == 2:
		_restore_hero_at = Vector2(float(ha[0]), float(ha[1]))
	_restore_special_cd = float(cp.get("special_cd", -1.0))
	_checkpoint = cp.duplicate(true)
	bag_changed.emit.call_deferred()
	print("[level] partie reprise : vague %d, %d tours, %d kamas, %d vies" % [wave_index + 2, towers.size(), kamas, lives])


var _restore_special_cd := -1.0


# ------------------------------------------------------------------ end
var ultimate_result: Dictionary = {}  ## what Ultimate.stage_result returned (end screen of a stage)
var ultimate_unlocked := false        ## this victory has just opened the Ultimate mode
var secret_unlocked: Array = []       ## secret heroes this victory has just revealed (EX-417)


func _end(won: bool) -> void:
	if finished:
		return
	finished = true
	drop_checkpoint()  # a battle that ended has nothing left to resume
	var stars := 0
	if won:
		# thresholds relative to the lives the battle started with: a heroic win (1 life) is worth 3 stars (EX-209)
		var share := float(lives) / maxf(float(max_lives), 1.0)
		stars = 3 if share >= 0.9 else (2 if share >= 0.3 else 1)
		Audio.event("victory")
		# the victory music takes over once the jingle has played
		# (not if the player has already left the battle: the menu music must not be replaced)
		get_tree().create_timer(4.6, true, false, true).timeout.connect(func():
			if is_instance_valid(self) and is_inside_tree():
				Audio.play_context("victory"))
	else:
		Audio.event("defeat")
	if map.has("ultimate"):
		# a stage of the Ultimate mode: its own records, no campaign star or achievement (EX-237)
		ultimate_result = Ultimate.stage_result(self, won)
		if hero:
			var uxp := roundi((hero.kills * 4 + (60 if won else 0)) * (1.0 + dofus("xp_pct") / 100.0))  # Dofus Cawotte
			hero_xp.emit(uxp, Save.add_hero_xp(hero.hero_id, uxp))
		ended.emit(won, 0)
		return
	var secrets_before: Array = DB.heroes.keys().filter(func(h): return DB.heroes[h].get("secret", false) and not Save.hero_unlocked(h))
	Save.record_result(map_id, won, lives, stars)
	if won:
		secret_unlocked = secrets_before.filter(func(h): return Save.hero_unlocked(h))
	if won and Ultimate.check_unlock():
		ultimate_unlocked = true
	if won:
		Save.unlock_achievement("premiere_victoire")
		if lives >= max_lives:
			Save.unlock_achievement("sans_fuite")
		if Game.challenge != "":
			Save.record_challenge(map_id, Game.challenge)
			Save.unlock_achievement("heroique_1" if Game.challenge == "heroique" else "fer_1")
		if Save.total_stars() >= 15:
			Save.unlock_achievement("etoiles_15")
		Save.check_campaign_achievements(towers.map(func(t): return t.class_key) + Game.team)
	if hero:
		var xp := hero.kills * 4 + stars * 40 + (60 if won else 0)
		hero_xp.emit(xp, Save.add_hero_xp(hero.hero_id, xp))
	ended.emit(won, stars)
