class_name Portrait
extends Control
## A character outfit as a crisp still (assets/gen/portraits, rendered at 3x density by
## tools/build/build_assets.py portraits), feet on the bottom centre of the control, gently breathing.
## Falls back to the battlefield atlas when the portrait was not built.

const PORTRAIT_DENSITY := 3.0  ## texels per battlefield unit of the stills (build_assets.PORTRAIT_DENSITY)
const REF_H := 530.0  ## texels from the feet to the top of the tallest outfit (assets/gen/portraits)

var outfit := ""
var breathe := true
var emotes := false  ## plays an emote of the original game now and then (preparation screen, EX-340)
var _tex: TextureRect
var _emote: FlashSprite
var _emote_keys: Array = []


static func make(p_outfit: String, height: float, p_breathe := true) -> Portrait:
	var p := Portrait.new()
	p.outfit = p_outfit
	p.breathe = p_breathe
	p.custom_minimum_size = Vector2(height * 0.55, height)
	p.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return p


func _ready() -> void:
	var path := "res://assets/gen/portraits/%s.png" % outfit
	if not ResourceLoader.exists(path):
		var fs := FlashSprite.new()
		fs.set_atlas(DB.atlas("characters", outfit))
		fs.play("static_R")
		fs.position = Vector2(custom_minimum_size.x / 2.0, custom_minimum_size.y * 0.97)
		fs.scale = Vector2.ONE * custom_minimum_size.y / 260.0
		add_child(fs)
		return
	_tex = TextureRect.new()
	_tex.texture = load(path)
	_tex.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_tex.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_tex.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_tex.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(_tex)
	resized.connect(_fit)
	_fit()
	if emotes:
		_start_emotes()
	elif breathe:
		var tw := _tex.create_tween().set_loops()
		tw.tween_property(_tex, "scale:y", 1.018, 1.4).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
		tw.tween_property(_tex, "scale:y", 1.0, 1.4).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)


func _fit() -> void:
	if _tex == null:
		return
	# the character's ground point (registration point of the still, portraits/<outfit>.json) goes to the
	# bottom centre: centring the image itself shifted asymmetric outfits (capes, weapons) off the stand
	var ts := _tex.texture.get_size()
	var o := Vector2(ts.x / 2.0, ts.y)
	var meta_path := "res://assets/gen/portraits/%s.json" % outfit
	if FileAccess.file_exists(meta_path):
		var m: Variant = JSON.parse_string(FileAccess.get_file_as_string(meta_path))
		if m is Dictionary and m.has("o"):
			o = Vector2(m["o"][0], m["o"][1])
	# one scale for every outfit (EX-143): the control's height is the tallest outfit (Écaflip 4A,
	# 526 texels with its ears); fitting each image to the control made hats and wings shrink the body
	var k := size.y / REF_H
	var w := ts * k
	_tex.set_anchors_preset(Control.PRESET_TOP_LEFT)
	_tex.position = Vector2(size.x / 2.0 - o.x * k, size.y - o.y * k)
	_tex.size = w
	_tex.pivot_offset = o * k


# ------------------------------------------------------------------ emotes (EX-340)
## The still stays on show between emotes; an emote is drawn from assets/gen/emotes/<outfit> (tools/build/
## build_assets.py emotes), on the same ground point and at the same size, then the still comes back.
func _start_emotes() -> void:
	var a := DB.atlas("emotes", outfit)
	if a == null:
		return
	for k in a.anims.keys():
		if String(k).begins_with("emote"):
			_emote_keys.append(k)
	if _emote_keys.is_empty():
		return
	_emote = FlashSprite.new()
	_emote.set_atlas(a)
	_emote.visible = false
	add_child(_emote)
	_emote.finished.connect(func(_k): _end_emote())
	_place_emote()
	resized.connect(_place_emote)
	_next_emote(1.0)


func _place_emote() -> void:
	if _emote:
		_emote.position = Vector2(size.x / 2.0, size.y)
		_emote.scale = Vector2.ONE * PORTRAIT_DENSITY * size.y / REF_H


func _next_emote(wait: float) -> void:
	await get_tree().create_timer(wait).timeout
	if not is_instance_valid(self) or not is_inside_tree() or _emote == null:
		return
	_emote.play(String(_emote_keys.pick_random()), true, false)
	_emote.visible = true
	_tex.visible = false


func _end_emote() -> void:
	_emote.visible = false
	_tex.visible = true
	_next_emote(randf_range(2.5, 5.0))

