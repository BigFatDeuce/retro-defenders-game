class_name Occluder
extends Sprite2D
## A tall map element (tree, building, wheat) that can hide an actor standing behind it: drawn in the
## y-sorted world (its position is its base) instead of the painted ground, and see-through while a
## monster, summon or tower is behind it, like the client's transparent mode (EX-108).
## Data: map "occluders" (tools/build/compose_map.py), tiles in assets/gen/decor at TEX_DENSITY.

const DENSITY := 1.5
const SEE_THROUGH := 0.42
const CHECK_EVERY := 0.08

var level: Level
var _rect: Rect2  ## battlefield rect of the image
var _target := 1.0
var _wait := 0.0


static func from_data(p_level: Level, d: Dictionary) -> Occluder:
	var path := String(d.get("file", "res://assets/gen/decor/%s@%d.png" % [d["t"], int(d.get("frame", 0))]))
	if not ResourceLoader.exists(path):
		return null
	var o := Occluder.new()
	o.level = p_level
	o.texture = load(path)
	o.centered = false
	o.flip_h = bool(d.get("flip", false))
	var k := float(d.get("scale", 1.0))  # some elements are shown smaller than their tile (corals)
	o.scale = Vector2.ONE * k / DENSITY
	var org := Vector2(d["o"][0], d["o"][1])
	o.offset = -org
	o.position = Vector2(d["x"], d["y"])
	var size: Vector2 = o.texture.get_size() * k / DENSITY
	o._rect = Rect2(o.position - org * k / DENSITY, size)
	return o


func _process(delta: float) -> void:
	_wait -= delta
	if _wait <= 0.0:
		_wait = CHECK_EVERY
		_target = SEE_THROUGH if _something_behind() else 1.0
	modulate.a = move_toward(modulate.a, _target, delta * 3.0)


func _something_behind() -> bool:
	for list in [level.enemies, level.summons, level.towers]:
		for a in list:
			if not is_instance_valid(a):
				continue
			var p: Vector2 = a.position
			if p.y >= position.y - 4.0:
				continue  # in front of the base: drawn over the element anyway
			# the actor's body (about 110 px tall, 60 wide) overlaps the element's image
			if _rect.intersects(Rect2(p.x - 30.0, p.y - 110.0, 60.0, 110.0)) and _covers(p):
				return true
	return false


## Pixel test at the actor's body (centre and head): transparent corners of the image hide nothing.
func _covers(p: Vector2) -> bool:
	var img := _image()
	if img == null:
		return true
	for probe in [p + Vector2(0, -40), p + Vector2(0, -85), p + Vector2(0, -10)]:
		var t: Vector2 = (probe - position) * DENSITY - offset
		if flip_h:
			t.x = texture.get_width() - t.x
		var xi := int(t.x)
		var yi := int(t.y)
		if xi >= 0 and yi >= 0 and xi < img.get_width() and yi < img.get_height() and img.get_pixel(xi, yi).a > 0.5:
			return true
	return false


var _img: Image
var _img_failed := false


func _image() -> Image:
	if _img == null and not _img_failed:
		_img = texture.get_image()
		if _img == null:
			_img_failed = true
		elif _img.is_compressed():
			_img.decompress()
	return _img
