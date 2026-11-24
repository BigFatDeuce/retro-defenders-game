class_name Atlas
extends RefCounted
## Animation atlas produced by tools/build/atlas.py.
## Each frame: page index, source rect, origin (feet / impact point) inside the rect.

var name: String
var fps: float = 60.0
var density: float = 1.0  ## texels per layout pixel (1.5 = baked for 4K)
var pages: Array[Texture2D] = []
var anims: Dictionary = {}  ## key -> {frames: Array[Dictionary], events: Dictionary, loop: bool}
var meta: Dictionary = {}


static func load_from(json_path: String) -> Atlas:
	var text := FileAccess.get_file_as_string(json_path)
	if text.is_empty():
		push_error("Atlas introuvable : %s" % json_path)
		return null
	var data: Dictionary = JSON.parse_string(text)
	var a := Atlas.new()
	a.name = json_path.get_file().get_basename()
	a.meta = data
	a.fps = float(data.get("fps", 60.0))
	# "page_scale": the pages were shrunk after the atlas was built (lighter builds for browsers and phones,
	# tools/build/export_game.py). Frames keep their original coordinates in the file: they are scaled here, and
	# the density with them, so everything is drawn at the same size on screen (EX-258).
	var ps := float(data.get("page_scale", 1.0))
	a.density = float(data.get("density", 1.0)) * ps
	var dir := json_path.get_base_dir()
	for p in data["pages"]:
		var tex_path := dir.path_join(p)
		var tex: Texture2D
		if TexPack.has(tex_path):
			tex = TexPack.take(tex_path)  # the PC build's compressed pages (EX-306)
		elif TexPack.missing(tex_path):
			push_warning("Page absente (pack 4K non installé ?) : %s" % tex_path)
		elif ResourceLoader.load_threaded_get_status(tex_path) != ResourceLoader.THREAD_LOAD_INVALID_RESOURCE:
			tex = ResourceLoader.load_threaded_get(tex_path)  # requested by DB.prefetch
		else:
			tex = load(tex_path)
		a.pages.append(tex)
	for key in data["anims"]:
		var src: Dictionary = data["anims"][key]
		var frames: Array[Dictionary] = []
		for f in src["frames"]:
			var r: Array = f["r"]
			var o: Array = f["o"]
			frames.append({
				"page": int(f["p"]),
				"rect": Rect2(r[0] * ps, r[1] * ps, r[2] * ps, r[3] * ps),
				"origin": Vector2(o[0], o[1]) * ps,
			})
		a.anims[key] = {"frames": frames, "events": src.get("events", {}), "loop": bool(src.get("loop", false))}
	return a


func has(key: String) -> bool:
	return anims.has(key)


func frame_count(key: String) -> int:
	return anims[key]["frames"].size() if anims.has(key) else 0


## Seconds an animation lasts at the atlas frame rate.
func duration(key: String) -> float:
	return frame_count(key) / fps


## First frame carrying an event whose tag starts with prefix, or -1.
func first_event(key: String, prefix: String) -> int:
	if not anims.has(key):
		return -1
	var best := -1
	var ev: Dictionary = anims[key]["events"]
	for fi in ev:
		for tag in ev[fi]:
			if String(tag).begins_with(prefix):
				var n := int(fi)
				if best < 0 or n < best:
					best = n
	return best
