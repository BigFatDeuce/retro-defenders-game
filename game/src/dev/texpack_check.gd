extends Node
## Development check of the PC build's packed atlas pages (EX-306): godot --path game -- --texpackcheck --texpack=<dir>
## Every page of the pack, unpacked by TexPack, must be the very texture Godot imported: same size, format,
## mipmaps and bytes (compared with the imported .ctex's image), and a battle must draw from them.

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_run.call_deferred()


func _run() -> void:
	var fails := 0
	var n := 0
	var t0 := Time.get_ticks_msec()
	if not TexPack.active():
		print("[texpack] FAIL aucun dossier de pages (--texpack=<dir>)")
		get_tree().quit(1)
		return
	for folder in TexPack.FOLDERS:
		var dir := TexPack.root().path_join(folder)
		for f in DirAccess.get_files_at(dir):
			if not f.ends_with(".rdz"):
				continue
			n += 1
			var res := "%s%s/%s.png" % [TexPack.GEN, folder, f.get_basename()]
			var img := TexPack.decode(dir.path_join(f))
			var ref := (load(res) as Texture2D).get_image() if ResourceLoader.exists(res) else null
			var ok := img != null and ref != null and img.get_size() == ref.get_size() and img.get_format() == ref.get_format() \
				and img.has_mipmaps() == ref.has_mipmaps() and img.get_data() == ref.get_data()
			if not ok:
				fails += 1
				if fails <= 10:
					print("[texpack] FAIL %s %s / %s" % [res, img.get_format() if img else -1, ref.get_format() if ref else -1])
	print("[texpack] %d pages comparées en %d ms" % [n, Time.get_ticks_msec() - t0])
	print("[texpack] RESULT %s" % ("PASS (0 écart)" if fails == 0 and n > 0 else "%d ECHEC(S)" % fails))
	get_tree().quit(0 if fails == 0 and n > 0 else 1)
