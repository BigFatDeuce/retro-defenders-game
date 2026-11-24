class_name UltimateTerrain
extends Node2D
## Ground of a generated stage (EX-233): over the biome's bare ground painting (the Level's background), draws
## the road of this stage's layout, the grass fringes along its edges, the ground details, and stands the
## scenery (trees, rocks, bushes...) in the depth-sorted world.
##
## The road is the composer's: cells of the client's isometric lattice whose centre is close to a path. Here
## the cells are not painted into a picture but drawn by a shader: a small mask (one texel per cell, in lattice
## coordinates) says where the road is, and the biome's road tile (mirrored so it never shows a seam) fills
## it. Reading the mask with bilinear filtering and cutting it at one half gives the same stepped edge, with
## slightly eased corners and an antialiased outline. The fringes are the client's two edge tiles (o1_87
## above a cell, o1_86 below it), whole or cut in half, exactly as compose_map places them.

const DENSITY := 1.5
const FRINGE_UPPER := "o1_87"
const FRINGE_LOWER := "o1_86"
const ROAD_SHADER := """
shader_type canvas_item;
uniform sampler2D road_tex : repeat_enable, filter_linear_mipmap;
uniform sampler2D mask_tex : repeat_disable, filter_linear;
uniform vec2 cell = vec2(127.2, 64.8);
uniform vec2 mask_origin;
uniform vec2 mask_size;
uniform vec2 tile_size;
varying vec2 world;
void vertex() {
	world = VERTEX;
}
void fragment() {
	vec2 l = vec2(world.x / cell.x + world.y / cell.y, world.y / cell.y - world.x / cell.x);
	float m = texture(mask_tex, (l - mask_origin + 0.5) / mask_size).r;
	float aa = max(fwidth(m), 0.0008);
	float road = smoothstep(0.5 - aa, 0.5 + aa, m);
	vec2 t = world / tile_size;
	vec2 tm = abs(mod(t, 2.0) - 1.0);
	vec3 col = textureGrad(road_tex, tm, dFdx(t), dFdy(t)).rgb;
	// the road sits a little lower: the ground just outside it is slightly shaded
	float halo = smoothstep(0.12, 0.5, m) * (1.0 - road);
	COLOR = vec4(mix(vec3(0.07, 0.09, 0.03), col, road), mix(halo * 0.2, 1.0, road));
}
"""

static var _meta_cache: Dictionary = {}


## Registration point and size of a decor tile (its sidecar file, written by compose_map.job_tile).
static func tile_meta(sym: String) -> Dictionary:
	if not _meta_cache.has(sym):
		var path := "res://assets/gen/decor/%s@0.json" % sym
		var v: Variant = JSON.parse_string(FileAccess.get_file_as_string(path)) if FileAccess.file_exists(path) else null
		_meta_cache[sym] = v if v is Dictionary else {}
	return _meta_cache[sym]


static func tile_texture(sym: String) -> Texture2D:
	var path := "res://assets/gen/decor/%s@0.png" % sym
	return load(path) if ResourceLoader.exists(path) else null


## Builds the terrain of `level` from its map's "terrain" block. Returns null when the map has none.
static func build(level: Level, map: Dictionary) -> UltimateTerrain:
	var t: Dictionary = map.get("terrain", {})
	if t.is_empty():
		return null
	var node := UltimateTerrain.new()
	node.z_index = -99  # just over the ground painting (-100), under the slabs, zones and actors
	level.add_child(node)
	node._build_road(level, t)
	node._build_details(t)
	if t.get("fringe", true):
		node._build_fringes(t)
	return node


func _build_road(level: Level, t: Dictionary) -> void:
	var cells: Array = t.get("cells", [])
	if cells.is_empty():
		return
	var u0 := 1 << 30
	var v0 := 1 << 30
	var u1 := -(1 << 30)
	var v1 := -(1 << 30)
	for c in cells:
		u0 = mini(u0, int(c[0]))
		u1 = maxi(u1, int(c[0]))
		v0 = mini(v0, int(c[1]))
		v1 = maxi(v1, int(c[1]))
	# one empty texel all around, so the bilinear mask falls to zero at the border
	u0 -= 1
	v0 -= 1
	var size := Vector2i(u1 - u0 + 2, v1 - v0 + 2)
	var img := Image.create(size.x, size.y, false, Image.FORMAT_L8)
	img.fill(Color.BLACK)
	for c in cells:
		img.set_pixel(int(c[0]) - u0, int(c[1]) - v0, Color.WHITE)
	var mat := ShaderMaterial.new()
	var sh := Shader.new()
	sh.code = ROAD_SHADER
	mat.shader = sh
	mat.set_shader_parameter("mask_tex", ImageTexture.create_from_image(img))
	mat.set_shader_parameter("mask_origin", Vector2(u0, v0))
	mat.set_shader_parameter("mask_size", Vector2(size))
	var road_path := String(t.get("road", ""))
	if ResourceLoader.exists(road_path):
		mat.set_shader_parameter("road_tex", load(road_path))
	var tile: Array = t.get("road_tile", [2048, 1152])
	mat.set_shader_parameter("tile_size", Vector2(float(tile[0]), float(tile[1])) / DENSITY)
	var rect := level._painted_rect()
	var poly := Polygon2D.new()
	poly.polygon = PackedVector2Array([rect.position, Vector2(rect.end.x, rect.position.y), rect.end, Vector2(rect.position.x, rect.end.y)])
	poly.material = mat
	add_child(poly)


func _sprite(sym: String, pos: Vector2, flip: bool, tint: Color, k := 1.0) -> Sprite2D:
	var tex := tile_texture(sym)
	var meta := tile_meta(sym)
	if tex == null or meta.is_empty():
		return null
	var sp := Sprite2D.new()
	sp.texture = tex
	sp.centered = false
	var o := Vector2(float(meta["o"][0]), float(meta["o"][1]))
	if flip:
		o.x = tex.get_width() - o.x
		sp.flip_h = true
	sp.offset = -o
	sp.scale = Vector2.ONE * k / DENSITY
	sp.position = pos
	sp.modulate = tint
	return sp


func _build_details(t: Dictionary) -> void:
	var tint := _tint(t, "details")
	var list: Array = t.get("details", []).duplicate()
	list.sort_custom(func(a, b): return float(a["y"]) < float(b["y"]))
	for d in list:
		var sp := _sprite(String(d["t"]), Vector2(float(d["x"]), float(d["y"])), bool(d.get("flip", false)), tint)
		if sp:
			add_child(sp)


static func _tint(t: Dictionary, key: String) -> Color:
	var v: Array = t.get("tint", {}).get(key, [1.0, 1.0, 1.0])
	return Color(float(v[0]), float(v[1]), float(v[2]))


## Grass fringes on every edge between road and ground: over the upper edges first, then the lower ones.
func _build_fringes(t: Dictionary) -> void:
	var road := {}
	for c in t.get("cells", []):
		road[Vector2i(int(c[0]), int(c[1]))] = true
	var tint := _tint(t, "fringe")
	var keys: Array = road.keys()
	keys.sort_custom(func(a: Vector2i, b: Vector2i): return a.x + a.y < b.x + b.y)
	# lattice neighbours of cell (u, v): NW (u-1, v), NE (u, v-1), SW (u, v+1), SE (u+1, v)
	for pass_i in 2:
		var sym := FRINGE_UPPER if pass_i == 0 else FRINGE_LOWER
		var tex := tile_texture(sym)
		var meta := tile_meta(sym)
		if tex == null or meta.is_empty():
			continue
		var o := Vector2(float(meta["o"][0]), float(meta["o"][1]))
		var size := tex.get_size()
		for c: Vector2i in keys:
			var left := not road.has(c + (Vector2i(-1, 0) if pass_i == 0 else Vector2i(0, 1)))
			var right := not road.has(c + (Vector2i(0, -1) if pass_i == 0 else Vector2i(1, 0)))
			if not left and not right:
				continue
			var sp := Sprite2D.new()
			sp.texture = tex
			sp.centered = false
			sp.scale = Vector2.ONE / DENSITY
			sp.position = UltimateGen.cell_center(c)
			sp.modulate = tint
			sp.offset = -o
			if left != right:
				# half an edge overlay: the part left or right of the cell's vertical axis
				sp.region_enabled = true
				var cut := roundf(o.x)
				if left:
					sp.region_rect = Rect2(0, 0, cut, size.y)
				else:
					sp.region_rect = Rect2(cut, 0, size.x - cut, size.y)
					sp.offset = Vector2(cut - o.x, -o.y)
			add_child(sp)


## Stands the scenery in the depth-sorted world. What could hide an actor (it overlaps a road or a slab from
## in front) becomes an Occluder, see-through while something is behind it; the rest are plain sprites.
static func place_decor(level: Level, map: Dictionary) -> int:
	var t: Dictionary = map.get("terrain", {})
	var actors: Array = []  # [position, height]
	for pid in level.paths:
		var pl: PathLine = level.paths[pid]
		var s := 0.0
		while s <= pl.length:
			var p := pl.point_at(s)
			for lane in [-50.0, 0.0, 50.0]:
				actors.append([p + Vector2(lane, lane * 0.5), 110.0])
			s += 40.0
	for sl in level.slots:
		actors.append([(sl as Node2D).position, 160.0])
	var n := 0
	for d in t.get("decor", []):
		var sym := String(d["t"])
		var meta := tile_meta(sym)
		var tex := tile_texture(sym)
		if tex == null or meta.is_empty():
			continue
		var k := float(d.get("scale", 1.0))
		var flip := bool(d.get("flip", false))
		var o := Vector2(float(meta["o"][0]), float(meta["o"][1]))
		if flip:
			o.x = tex.get_width() - o.x
		var pos := Vector2(float(d["x"]), float(d["y"]))
		var rect := Rect2(pos - o * k / DENSITY, tex.get_size() * k / DENSITY)
		var hides := false
		for a in actors:
			var ap: Vector2 = a[0]
			if ap.y < pos.y - 4.0 and rect.position.x < ap.x + 30.0 and ap.x - 30.0 < rect.end.x \
					and rect.position.y < ap.y and ap.y - float(a[1]) < rect.end.y:
				hides = true
				break
		var tint := _tint(t, String(d.get("cat", "")))
		if hides:
			var occ := Occluder.from_data(level, {"t": sym, "x": pos.x, "y": pos.y, "flip": flip, "o": [o.x, o.y], "scale": k})
			if occ:
				occ.self_modulate = tint
				level.world.add_child(occ)
		else:
			var sp := Sprite2D.new()
			sp.texture = tex
			sp.centered = false
			sp.flip_h = flip
			sp.offset = -o
			sp.scale = Vector2.ONE * k / DENSITY
			sp.position = pos
			sp.self_modulate = tint
			level.world.add_child(sp)
		n += 1
	return n
