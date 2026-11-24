class_name BuildSlot
extends Node2D
## A predefined construction spot: the top face of the client's carved stone slab (ground g1_293, a
## crown-engraved flagstone) on a low stone plinth drawn in vector, with a soft contact shadow. The
## client tile's own sides fade to black (made to sink into a void), so only its top face is kept.
## Its registration point is the centre of the top face.

const TILE := "res://assets/gen/decor/g1_293@0.png"
const TILE_ORIGIN := Vector2(299, 157)  ## registration point in the tile (decor/g1_293@0.json)
const TILE_TOP_W := 582.0               ## top face width in the tile, texels (scale reference)
const FACE_C := Vector2(301, 156)       ## top face diamond in the tile: centre and half sizes, texels
const FACE_HALF := Vector2(299, 152)
const W := 176.0                        ## top face width on the battlefield
const H := 88.0
const DEPTH := 16.0                     ## plinth height on the battlefield

const FACE_SHADER := """
shader_type canvas_item;
uniform vec2 tex_size;
uniform vec2 face_c;
uniform vec2 face_half;
uniform vec2 flip = vec2(0.0);  // mirror the face around its centre (orientation of the crown)
void fragment() {
	vec2 p = UV * tex_size;
	float d = abs(p.x - face_c.x) / face_half.x + abs(p.y - face_c.y) / face_half.y;
	vec2 q = p;
	if (flip.x > 0.5) { q.x = 2.0 * face_c.x - q.x; }
	if (flip.y > 0.5) { q.y = 2.0 * face_c.y - q.y; }
	COLOR = texture(TEXTURE, q / tex_size);
	COLOR.a *= 1.0 - smoothstep(1.0, 1.014, d);
}
"""
static var _face_material: ShaderMaterial

var index := 0
var bonus := ""  ## special slot (EX-168): "range" (+20 % portée) or "damage" (+15 % dégâts)
var tower: Node = null:
	set(v):
		tower = v
		if _rim:
			_rim.queue_redraw()
var hovered := false:
	set(v):
		if v != hovered:
			hovered = v
			if _slab:
				_slab.modulate = Color(1.18, 1.12, 0.95) if v else Color.WHITE
			if _rim:
				_rim.queue_redraw()

var _slab: Sprite2D
var _flip := Vector2.ZERO


## Turns the engraved face so the base of the crown faces `dir` (the nearest road). In the client tile
## the base faces the south-west edge; mirroring the diamond gives the three other edges (EX-145).
func face_toward(dir: Vector2) -> void:
	_flip = Vector2(1.0 if dir.x > 0.0 else 0.0, 1.0 if dir.y < 0.0 else 0.0)
	if _slab and _slab.material:
		(_slab.material as ShaderMaterial).set_shader_parameter("flip", _flip)
var _rim: Node2D
var _rune_fill: Node2D  ## the rune's coloured face: its pulse is the node's alpha, never a redraw (EX-281)
var _t := 0.0


func _ready() -> void:
	z_index = -1
	if ResourceLoader.exists(TILE):
		_slab = Sprite2D.new()
		_slab.texture = load(TILE)
		_slab.centered = false
		var k := W / TILE_TOP_W
		_slab.scale = Vector2(k, k)
		_slab.position = -TILE_ORIGIN * k
		if _face_material == null:
			var sh := Shader.new()
			sh.code = FACE_SHADER
			_face_material = ShaderMaterial.new()
			_face_material.shader = sh
			_face_material.set_shader_parameter("tex_size", _slab.texture.get_size())
			_face_material.set_shader_parameter("face_c", FACE_C)
			_face_material.set_shader_parameter("face_half", FACE_HALF)
		_slab.material = _face_material.duplicate()  # each slab has its own orientation
		(_slab.material as ShaderMaterial).set_shader_parameter("flip", _flip)
		add_child(_slab)
	# the free-spot rim is drawn above the stone face
	_rune_fill = Node2D.new()
	_rune_fill.draw.connect(_draw_rune_fill)
	add_child(_rune_fill)
	_rim = Node2D.new()
	_rim.draw.connect(_draw_rim)
	add_child(_rim)


func contains(p: Vector2) -> bool:
	var d := p - position
	return absf(d.x) / (W * 0.5) + absf(d.y) / (H * 0.5) <= 1.15


## The rim and the rune are drawn once (and again on hover or when a tower comes or goes); their pulse is the
## alpha of their node. Redrawn every frame, the 37 slots of a map cost 0.4 ms a frame (EX-281, D103).
func _process(delta: float) -> void:
	_t += delta
	var still := not Settings.fx(1)
	if bonus != "":
		_rune_fill.modulate.a = 0.8 if still else (0.18 + 0.12 * (0.5 + 0.5 * sin(_t * 2.0 + float(index)))) / 0.3
	if tower == null and not hovered:
		_rim.modulate.a = 0.75 if still else (0.3 + 0.3 * (0.5 + 0.5 * sin(_t * 2.6))) / 0.6
	else:
		_rim.modulate.a = 1.0


func _face_half() -> Vector2:
	return FACE_HALF * (W / TILE_TOP_W)


## Plinth: contact shadow on the grass, then the two visible sides in warm stone (light from the left).
func _draw() -> void:
	var h := _face_half()
	var dp := DEPTH
	for i in 2:
		var g := 14.0 + 10.0 * i
		draw_colored_polygon(PackedVector2Array([Vector2(0, -h.y + dp), Vector2(h.x + g, dp + 4), Vector2(0, h.y + dp + g * 0.55 + 4), Vector2(-h.x - g, dp + 4)]),
			Color(0.05, 0.08, 0.02, 0.16 - 0.07 * i))
	var lt := Color8(184, 168, 124)
	var lb := Color8(150, 132, 94)
	var rt := Color8(156, 139, 99)
	var rb := Color8(122, 106, 74)
	draw_polygon(PackedVector2Array([Vector2(-h.x, 0), Vector2(0, h.y), Vector2(0, h.y + dp), Vector2(-h.x, dp)]),
		PackedColorArray([lt, lt, lb, lb]))
	draw_polygon(PackedVector2Array([Vector2(0, h.y), Vector2(h.x, 0), Vector2(h.x, dp), Vector2(0, h.y + dp)]),
		PackedColorArray([rt, rt, rb, rb]))
	# mortar joints and a lit front edge
	for x in [-h.x * 0.5, h.x * 0.5]:
		var y0 := h.y * (1.0 - absf(x) / h.x)
		draw_line(Vector2(x, y0 + 1), Vector2(x, y0 + dp - 1), Color(0.3, 0.24, 0.14, 0.35), 1.5, true)
	draw_polyline(PackedVector2Array([Vector2(-h.x, 0), Vector2(0, h.y), Vector2(h.x, 0)]), Color(1.0, 0.95, 0.8, 0.55), 2.0, true)
	draw_polyline(PackedVector2Array([Vector2(-h.x, dp), Vector2(0, h.y + dp), Vector2(h.x, dp)]), Color(0.25, 0.2, 0.12, 0.45), 1.5, true)


func _draw_rune() -> void:
	if bonus == "":
		return
	var col := Color("6fb7ff") if bonus == "range" else Color("ff7a4a")
	var h := _face_half() * 0.55
	_rim.draw_polyline(PackedVector2Array([Vector2(0, -h.y), Vector2(h.x, 0), Vector2(0, h.y), Vector2(-h.x, 0), Vector2(0, -h.y)]), Color(col, 0.85), 2.5, true)
	var font := UITheme.font(true)
	var glyph := "◎" if bonus == "range" else "✶"
	_rim.draw_string(font, Vector2(-9, 9), glyph, HORIZONTAL_ALIGNMENT_LEFT, -1, 24, Color(col.lightened(0.3), 0.95))


func _draw_rune_fill() -> void:
	if bonus == "":
		return
	var col := Color("6fb7ff") if bonus == "range" else Color("ff7a4a")
	var h := _face_half() * 0.55
	_rune_fill.draw_colored_polygon(PackedVector2Array([Vector2(0, -h.y), Vector2(h.x, 0), Vector2(0, h.y), Vector2(-h.x, 0)]), Color(col, 0.3))


func _draw_rim() -> void:
	_draw_rune()
	if tower != null:
		return
	# free spot: a soft golden rim pulsing on the top face (brighter under the pointer); drawn at the pulse's
	# peak, the node's alpha follows the pulse
	var h := _face_half() * 0.86
	var pts := PackedVector2Array([Vector2(0, -h.y), Vector2(h.x, 0), Vector2(0, h.y), Vector2(-h.x, 0), Vector2(0, -h.y)])
	var a := 0.9 if hovered else 0.6
	_rim.draw_polyline(pts, Color(1.0, 0.86, 0.4, a), 3.0 if hovered else 2.0, true)
	if hovered:
		_rim.draw_colored_polygon(pts.slice(0, 4), Color(1.0, 0.9, 0.5, 0.2))
