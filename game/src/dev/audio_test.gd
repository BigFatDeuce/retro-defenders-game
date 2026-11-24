extends Node
## Audio regression test (--audiotest): sliders during music, many effects at once, fast music
## transitions, options menu open/close, zero volume, music mode switch, saving.
## Prints one PASS/FAIL line per scenario, then quits (exit code 1 on failure).

var _fails := 0
var _watch_player: AudioStreamPlayer
var _watch_stream: AudioStream
var _watch_pos := 0.0
var _restarts := 0


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_run.call_deferred()


func _check(name: String, ok: bool, detail := "") -> void:
	print("[audiotest] %s %s %s" % ["PASS" if ok else "FAIL", name, detail])
	if not ok:
		_fails += 1


func _wait(sec: float) -> void:
	await get_tree().create_timer(sec, true, false, true).timeout


func _music_player() -> AudioStreamPlayer:
	return Audio._players[Audio._active]


func _start_watch() -> void:
	_watch_player = _music_player()
	_watch_stream = _watch_player.stream
	_watch_pos = _watch_player.get_playback_position()
	_restarts = 0


## The music must keep the same player and stream and its position must keep moving forward.
func _watch_step() -> void:
	var p := _music_player()
	var pos := p.get_playback_position()
	var length := p.stream.get_length() if p.stream != null else 0.0
	var wrapped := length > 0.0 and _watch_pos > length - 1.0 and pos < 1.0
	if p != _watch_player or p.stream != _watch_stream or not p.playing or (pos + 0.08 < _watch_pos and not wrapped):
		_restarts += 1
	_watch_pos = pos


func _bus_db(bus: String) -> float:
	return AudioServer.get_bus_volume_db(AudioServer.get_bus_index(bus))


func _run() -> void:
	await _wait(1.0)
	var contexts: Array = DB.music["contexts"].keys()
	Audio.play_context("menu")
	await _wait(2.0)
	_check("musique du menu en cours", _music_player().playing and Audio.current_context() == "menu")

	# 1. sliders moved continuously while the music plays
	_start_watch()
	var bad_db := 0
	for i in 240:
		for bus in ["Master", "Music", "SFX", "UI"]:
			var v := 0.5 + 0.5 * sin(i * 0.21 + bus.length())
			Settings.set_volume(bus, v)
			if absf(_bus_db(bus) - Settings.slider_to_db(v)) > 0.01 and v > 0.001:
				bad_db += 1
		await get_tree().process_frame
		_watch_step()
	_check("sliders : musique jamais relancée", _restarts == 0, "(%d interruptions)" % _restarts)
	_check("sliders : volume appliqué en temps réel", bad_db == 0, "(%d écarts)" % bad_db)

	# 2. zero mutes the bus, then comes back without touching the music
	Settings.set_volume("Music", 0.0)
	var idx := AudioServer.get_bus_index("Music")
	var muted := AudioServer.is_bus_mute(idx)
	await _wait(0.3)
	Settings.set_volume("Music", 0.5)
	_check("volume 0 = bus coupé, 0,5 = -12 dB", muted and not AudioServer.is_bus_mute(idx)
		and absf(_bus_db("Music") - (-12.04)) < 0.1, "(%.2f dB)" % _bus_db("Music"))
	_check("volume 0 : musique toujours en lecture", _music_player().playing)

	# 3. many effects at once (heavy fight) while the SFX slider moves
	_start_watch()
	var names: Array = Audio._names.keys()
	names.shuffle()
	var busy_max := 0
	for i in 120:
		for k in 4:
			Audio.sfx(String(names[(i * 4 + k) % names.size()]), -6.0)
		Settings.set_volume("SFX", 0.3 + 0.6 * absf(sin(i * 0.1)))
		var busy := 0
		for p in Audio._sfx_pool:
			if p.playing:
				busy += 1
		busy_max = maxi(busy_max, busy)
		await get_tree().process_frame
		_watch_step()
	_check("effets en masse : musique intacte", _restarts == 0, "(%d voix max simultanées)" % busy_max)

	# 4. fast transitions: three contexts within one crossfade; the last one must win and keep playing
	var picks: Array = []
	for c in contexts:
		var path := Audio._music_path(String(c))
		if path != "" and not picks.any(func(x): return Audio._music_path(String(x)) == path):
			picks.append(c)
		if picks.size() == 3:
			break
	for c in picks:
		Audio.play_context(String(c))
		await _wait(0.25)
	await _wait(Audio.FADE + 0.6)
	var other: AudioStreamPlayer = Audio._players[1 - Audio._active]
	_check("transitions rapides : dernière musique en lecture", _music_player().playing
		and Audio.current_context() == String(picks[-1]) and absf(_music_player().volume_db) < 0.5,
		"(%s, %.1f dB)" % [Audio.current_context(), _music_player().volume_db])
	_check("transitions rapides : l'ancienne est arrêtée", not other.playing)

	# 5. options menu opened and closed during music, sliders dragged through the real controls
	_start_watch()
	var menu := OptionsMenu.open(Game.scene())
	await _wait(0.3)
	var sliders := menu.find_children("*", "HSlider", true, false)
	for i in 60:
		for s in sliders:
			(s as HSlider).value = 0.4 + 0.4 * absf(sin(i * 0.15))
		await get_tree().process_frame
		_watch_step()
	menu.queue_free()
	await _wait(0.3)
	_watch_step()
	_check("menu options : musique continue", _restarts == 0 and sliders.size() == 4, "(%d sliders)" % sliders.size())

	# 6. saving: the file holds the last values once the sliders settle
	await _wait(Settings.SAVE_DELAY + 0.3)
	var cfg := ConfigFile.new()
	var saved_ok := cfg.load(Settings.save_path()) == OK
	for bus in Settings.BUSES:
		saved_ok = saved_ok and absf(float(cfg.get_value("audio", bus, -1.0)) - float(Settings.volume[bus])) < 0.001
	_check("sauvegarde des volumes", saved_ok)

	# 7. music mode switch: crossfade to the other version of the same context
	var before := Audio._path
	Settings.set_music_mode("hd" if Settings.music_mode == "client" else "client")
	await _wait(Audio.FADE + 0.5)
	_check("changement de mode musical", _music_player().playing and Audio.current_context() == String(picks[-1]),
		"(%s -> %s)" % [before.get_file(), Audio._path.get_file()])
	Settings.set_music_mode("hd" if Settings.music_mode == "client" else "client")

	for bus in ["Master", "Music", "SFX", "UI"]:
		Settings.set_volume(bus, {"Master": 0.9, "Music": 0.7, "SFX": 0.85, "UI": 0.8}[bus])
	Settings.save()
	print("[audiotest] %s" % ("OK" if _fails == 0 else "%d ECHEC(S)" % _fails))
	get_tree().quit(1 if _fails > 0 else 0)
