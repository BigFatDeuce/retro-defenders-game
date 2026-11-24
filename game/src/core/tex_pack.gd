class_name TexPack
extends RefCounted
## Atlas pages shipped beside the PC build instead of inside its .pck (EX-306, D113).
##
## The GPU-ready BC7 textures (8 bits a pixel with their mipmaps) are perfect on screen but weigh 10.7 GB: half of
## each atlas is empty space, which BC7 cannot shrink. Here the very same BC7 data, mipmaps included, is
## stored zstd-compressed (tools/build/pack_textures.py): an empty block compresses to almost nothing, so the
## pages weigh about five times less on disk and nothing changes on screen (same bytes once unpacked).
##
## Layout: <folder of the exe>/data/<atlas folder>/<page>.rdz ("--texpack=<dir>" points elsewhere, for tests).
## File: "RDZ1", u32 size of the unpacked data, then one zstd frame holding Godot's own .ctex of the page
## (52-byte header: size at 40 and 42, mipmap count at 44, image format at 48; then the image data).
## When the folder is absent (the editor, the browser, Android), everything loads the usual way.

const FOLDERS := ["characters", "characters_1x", "monsters", "monsters_1x", "fx"]
const GEN := "res://assets/gen/"

static var _root := "?"
static var _mutex := Mutex.new()
static var _tasks: Dictionary = {}   ## res path -> WorkerThreadPool task id
static var _images: Dictionary = {}  ## res path -> Image unpacked on a worker thread


static func root() -> String:
	if _root == "?":
		var dir := OS.get_executable_path().get_base_dir().path_join("data")
		for a in OS.get_cmdline_user_args():
			if a.begins_with("--texpack="):
				dir = a.trim_prefix("--texpack=")
		_root = dir if DirAccess.dir_exists_absolute(dir) else ""
	return _root


static func active() -> bool:
	return root() != ""


## The packed file standing for a page ("res://assets/gen/monsters/m1_0.png"), or "" when there is none.
static func file_for(res_path: String) -> String:
	if not active() or not res_path.begins_with(GEN):
		return ""
	var rel := res_path.trim_prefix(GEN)
	if not rel.get_slice("/", 0) in FOLDERS:
		return ""
	var f := root().path_join(rel.get_basename() + ".rdz")
	return f if FileAccess.file_exists(f) else ""


static func has(res_path: String) -> bool:
	return file_for(res_path) != ""


## A page of a packed folder that is not beside the game (the 4K pack is optional): not in the .pck either.
static func missing(res_path: String) -> bool:
	if not active() or not res_path.begins_with(GEN):
		return false
	return res_path.trim_prefix(GEN).get_slice("/", 0) in FOLDERS and not has(res_path)


static func decode(file: String) -> Image:
	var f := FileAccess.open(file, FileAccess.READ)
	if f == null or f.get_buffer(4).get_string_from_ascii() != "RDZ1":
		push_error("Texture compressée illisible : %s" % file)
		return null
	var size := f.get_32()
	var raw := f.get_buffer(f.get_length() - 8).decompress(size, FileAccess.COMPRESSION_ZSTD)
	if raw.size() != size or raw.slice(0, 4).get_string_from_ascii() != "GST2" or raw.decode_u32(36) != 0:
		push_error("Texture compressée illisible : %s" % file)
		return null
	var w := raw.decode_u16(40)
	var h := raw.decode_u16(42)
	var mips := raw.decode_u32(44)
	var fmt := raw.decode_u32(48) as Image.Format
	return Image.create_from_data(w, h, mips > 0, fmt, raw.slice(52))


## Starts unpacking a page on a worker thread (DB.prefetch); take() picks it up.
static func request(res_path: String) -> void:
	var file := file_for(res_path)
	if file == "":
		return
	_mutex.lock()
	var busy := _tasks.has(res_path) or _images.has(res_path)
	_mutex.unlock()
	if busy:
		return
	var job := func():
		var img := decode(file)
		_mutex.lock()
		_images[res_path] = img
		_mutex.unlock()
	var id := WorkerThreadPool.add_task(job, false, "texpack")
	_mutex.lock()
	_tasks[res_path] = id
	_mutex.unlock()


## The page as a texture: the one unpacked in the background if it was requested, else unpacked now.
static func take(res_path: String) -> Texture2D:
	_wait(res_path)
	_mutex.lock()
	var img: Image = _images.get(res_path)
	_images.erase(res_path)
	_mutex.unlock()
	if img == null:
		img = decode(file_for(res_path))
	return ImageTexture.create_from_image(img) if img else null


## Drops a requested page nobody took (DB.begin_generation).
static func discard(res_path: String) -> void:
	_wait(res_path)
	_mutex.lock()
	_images.erase(res_path)
	_mutex.unlock()


static func _wait(res_path: String) -> void:
	_mutex.lock()
	var id: int = _tasks.get(res_path, -1)
	_tasks.erase(res_path)
	_mutex.unlock()
	if id >= 0:
		WorkerThreadPool.wait_for_task_completion(id)


## On quitting (DB._exit_tree, EX-349, D128): every unpacking still running is waited for and what nobody took is
## dropped. A 4K page takes long to unpack; quitting in a battle left tasks running on the worker threads while the
## engine was being torn down, and the game crashed as it closed.
static func drain() -> void:
	_mutex.lock()
	var ids: Array = _tasks.values()
	_tasks.clear()
	_mutex.unlock()
	for id in ids:
		WorkerThreadPool.wait_for_task_completion(int(id))
	_mutex.lock()
	_images.clear()
	_mutex.unlock()
