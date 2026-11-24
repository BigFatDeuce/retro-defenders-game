class_name FxSheet
extends Sprite2D
## Plays one of our own effects made in the Effekseer workshop (vfx/, EX-188) and baked into a sheet on black by
## tools/build/bake_vfx.py: additive blend (black adds nothing), one frame per cell at the baked rate, centred on
## the effect's origin, freed at the end. Client effects never go through here.

const DIR := "res://assets/gen/vfx/%s"

var _fps := 20.0
var _t := 0.0
var _frames := 1
static var _meta_cache: Dictionary = {}


const PX_PER_UNIT := 85.0  ## the Lab's dummy (about 1.8 units) stands as tall as a tower


## px_per_unit: on-screen pixels per world unit of the workshop (PX_PER_UNIT keeps the characters' scale).
static func play(parent: Node, id: String, at: Vector2, px_per_unit := PX_PER_UNIT, speed := 1.0) -> FxSheet:
	var meta := _meta(id)
	var png := DIR % (id + ".png")
	if meta.is_empty() or not ResourceLoader.exists(png):
		return null
	var s := FxSheet.new()
	s.texture = load(png)
	s.hframes = int(meta["cols"])
	s.vframes = int(meta["rows"])
	s._frames = int(meta["frames"])
	s._fps = float(meta["fps"]) * speed
	s.scale = Vector2.ONE * float(meta["units_per_cell"]) * px_per_unit / float(meta["cell"])
	s.position = at
	s.z_index = 40
	var m := CanvasItemMaterial.new()
	m.blend_mode = CanvasItemMaterial.BLEND_MODE_ADD
	s.material = m
	parent.add_child(s)
	return s


static func _meta(id: String) -> Dictionary:
	if not _meta_cache.has(id):
		var v: Variant = JSON.parse_string(FileAccess.get_file_as_string(DIR % (id + ".json"))) if FileAccess.file_exists(DIR % (id + ".json")) else null
		_meta_cache[id] = v if v is Dictionary else {}
	return _meta_cache[id]


func _process(delta: float) -> void:
	_t += delta
	var f := int(_t * _fps)
	if f >= _frames:
		queue_free()
		return
	frame = f
