class_name FlashSprite
extends Node2D
## Plays animations baked from the original Flash symbols.
## The node origin is the symbol origin (a character's feet, an effect's impact point).

signal frame_event(tag: String)
signal finished(anim: String)

var atlas: Atlas
var anim := ""
var frame := 0
var playing := false
var loop := false
var speed := 1.0
var flip_h := false:
	set(v):
		flip_h = v
		queue_redraw()
## Dofus drawings: "_R" anims face south-east (toward the viewer), "_L" anims face north-west (away).
## Returns the suffix for a direction (bias: how far up a move must point to show the back).
static func facing_suffix(v: Vector2, bias := 0.15) -> String:
	return "R" if v.y >= -absf(v.x) * bias else "L"


## Mirroring that makes an anim with this suffix face `v`: R is mirrored toward the west, L toward the east.
static func facing_flip(v: Vector2, suffix: String) -> bool:
	return v.x > 0.0 if suffix == "L" else v.x < 0.0


## Plays `base + "_" + suffix` facing `v`, falling back to the "_R" drawing when the clip has no "_L".
func play_facing(base: String, v: Vector2, restart := true, bias := 0.15) -> bool:
	var suffix := facing_suffix(v, bias)
	if suffix == "L" and (atlas == null or not atlas.has(base + "_L")):
		suffix = "R"
	if absf(v.x) > 0.5 or suffix == "L":
		flip_h = facing_flip(v, suffix)
	return play(base + "_" + suffix, restart)


var flash := 0.0  ## white hit-flash amount, decays (needs the hit_flash material)

var _frames: Array = []
var _events: Dictionary = {}
var _t := 0.0


func set_atlas(a: Atlas) -> void:
	atlas = a
	anim = ""
	_frames = []
	queue_redraw()


## Same animation, same frame, from another atlas of the same sprite (1x <-> 4K sets).
func swap_atlas(a: Atlas) -> void:
	if a == null or a == atlas:
		return
	var key := anim
	var f := frame
	var was_playing := playing
	var was_loop := loop
	atlas = a
	anim = ""
	_frames = []
	if key != "" and play(key, true, was_loop):
		frame = mini(f, _frames.size() - 1)
		playing = was_playing
	queue_redraw()


## Plays `key`. Returns false when the atlas has no such animation.
func play(key: String, restart := true, force_loop: Variant = null) -> bool:
	if atlas == null or not atlas.has(key):
		return false
	if key == anim and playing and not restart:
		return true
	anim = key
	var a: Dictionary = atlas.anims[key]
	_frames = a["frames"]
	_events = a["events"]
	loop = a["loop"] if force_loop == null else bool(force_loop)
	frame = 0
	_t = 0.0
	playing = true
	_emit_events(0)
	queue_redraw()
	return true


func stop_on_last() -> void:
	if not _frames.is_empty():
		frame = _frames.size() - 1
	playing = false
	queue_redraw()


func current_size() -> Vector2:
	if _frames.is_empty():
		return Vector2.ZERO
	return _frames[frame]["rect"].size / atlas.density


func _process(delta: float) -> void:
	if flash > 0.0:
		flash = maxf(0.0, flash - delta * 5.0)
		if material:
			(material as ShaderMaterial).set_shader_parameter("flash", flash)
		elif _plain:
			_apply_plain()
	if not playing or _frames.is_empty():
		return
	_t += delta * atlas.fps * speed
	while _t >= 1.0 and playing:
		_t -= 1.0
		var nf := frame + 1
		if nf >= _frames.size():
			if loop:
				nf = 0
			else:
				playing = false
				finished.emit(anim)
				break
		frame = nf
		_emit_events(frame)
		queue_redraw()


func _emit_events(fi: int) -> void:
	var key := str(fi)
	if _events.has(key):
		for tag in _events[key]:
			frame_event.emit(String(tag))


## Sharpness guard (EX-354, D130): in a debug run, a sprite drawn on screen larger than its atlas was baked for
## (texels per screen pixel under 1/1.4) reports it once per atlas: the loading screen's Tofu was enlarged x2.4
## from the 1x set and looked pixelated. A sprite that needs to be bigger needs an atlas of a higher density
## (tools/build/build_assets.py), never a bigger scale.
static var _blurry_reported: Dictionary = {}
const BLUR_LIMIT := 1.4


func _check_sharpness() -> void:
	if not OS.is_debug_build() or atlas == null or _blurry_reported.has(atlas.name):
		return
	var vp := get_viewport()
	if vp == null:
		return
	var screen_k := get_global_transform_with_canvas().get_scale().x
	var win := vp.get_window()
	if win and win.content_scale_size.x > 0:
		screen_k *= float(win.size.x) / float(win.content_scale_size.x)
	var texels := atlas.density  # page_scale already counted (Atlas.load_from)
	if absf(screen_k) > texels * BLUR_LIMIT:
		_blurry_reported[atlas.name] = true
		push_warning("[netteté] %s affiché x%.2f pour une définition x%.2f : sprite agrandi, donc flou (EX-354)" % [atlas.name, absf(screen_k), texels])


func _draw() -> void:
	if _frames.is_empty():
		return
	_check_sharpness()
	var f: Dictionary = _frames[frame]
	var tex: Texture2D = atlas.pages[f["page"]]
	var inv := 1.0 / atlas.density
	var rect: Rect2 = f["rect"]
	var origin: Vector2 = f["origin"]
	if flip_h:
		draw_set_transform(Vector2.ZERO, 0.0, Vector2(-inv, inv))
	else:
		draw_set_transform(Vector2.ZERO, 0.0, Vector2(inv, inv))
	draw_texture_rect_region(tex, Rect2(-origin, rect.size), rect)


## Gives this sprite its own hit-flash material (status tints use the same shader).
## Below the highest quality (EX-281, D103) no material: a sprite with its own material is drawn on its own,
## never batched with its neighbours. The flash and the tints then go through the sprite's colour.
func enable_effects() -> void:
	if not Settings.fx(2):
		_plain = true
		return
	var m := ShaderMaterial.new()
	m.shader = preload("res://src/render/shaders/hit_flash.gdshader")
	material = m


func set_tint(c: Color) -> void:
	_tint = c
	if material:
		(material as ShaderMaterial).set_shader_parameter("tint", c)
	elif _plain:
		_apply_plain()


var _plain := false
var _tint := Color(1, 1, 1, 0)


## The flash and the tint as a colour (light quality): close to the shader's mix, far cheaper.
func _apply_plain() -> void:
	if flash <= 0.0 and _tint.a <= 0.0:
		modulate = Color.WHITE
		return
	var m := Color.WHITE.lerp(Color(_tint.r, _tint.g, _tint.b), clampf(_tint.a * 1.6, 0.0, 1.0))
	var f := 1.0 + flash * 1.8
	modulate = Color(m.r * f, m.g * f, m.b * f, 1.0)
