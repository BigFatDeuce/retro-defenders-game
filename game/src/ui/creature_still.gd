class_name CreatureStill
extends Control
## A monster or hero drawn whole from its battle atlas, fitted inside the control (EX-271). The client's
## "big" icons are framed cut-outs: tall creatures (Bwork Archer, Kwak, Minotoror) lose their top in them.
## Falls back to that icon when the creature has no atlas.

var gfx := 0
var pad := 0.06
var _sprite: FlashSprite


static func make(p_gfx: int, box: Vector2) -> CreatureStill:
	var c := CreatureStill.new()
	c.gfx = p_gfx
	c.custom_minimum_size = box
	c.mouse_filter = Control.MOUSE_FILTER_IGNORE
	c.clip_contents = false
	return c


func _ready() -> void:
	var a: Atlas = DB.monster_atlas(gfx)
	var key := ""
	if a:
		for k in ["static_R", "static", "walk_R", "anim0R"]:
			if a.has(k):
				key = k
				break
		if key == "" and not a.anims.is_empty():
			key = String(a.anims.keys()[0])
	if key == "":
		var ip := "res://assets/gen/icons/big/%d.png" % gfx
		var tr := UITheme.icon_rect(load(ip) if ResourceLoader.exists(ip) else null, custom_minimum_size.y)
		tr.set_anchors_preset(Control.PRESET_FULL_RECT)
		add_child(tr)
		return
	# bounds of the animation around the creature's ground point, over all its frames (it breathes)
	var lo := Vector2(INF, INF)
	var hi := Vector2(-INF, -INF)
	for f in a.anims[key]["frames"]:
		var o: Vector2 = f["origin"] / a.density
		var s: Vector2 = (f["rect"] as Rect2).size / a.density
		lo = Vector2(minf(lo.x, -o.x), minf(lo.y, -o.y))
		hi = Vector2(maxf(hi.x, s.x - o.x), maxf(hi.y, s.y - o.y))
	_sprite = FlashSprite.new()
	_sprite.set_meta("bounds", Rect2(lo, hi - lo))
	_sprite.set_atlas(a)
	_sprite.play(key)
	add_child(_sprite)
	resized.connect(_fit)
	_fit()


func _fit() -> void:
	if _sprite == null:
		return
	var b: Rect2 = _sprite.get_meta("bounds")
	var room := size * (1.0 - 2.0 * pad)
	var k := minf(room.x / maxf(b.size.x, 1.0), room.y / maxf(b.size.y, 1.0))
	_sprite.scale = Vector2.ONE * k
	# the whole creature centred in the box
	_sprite.position = size / 2.0 - (b.position + b.size / 2.0) * k
