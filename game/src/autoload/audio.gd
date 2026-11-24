extends Node
## Music with two interchangeable modes (client / HD) and crossfades; pooled sound effects.
## Volumes live on the buses only (Settings): changing them never touches the players, so the
## music is never restarted or recreated while a slider moves.

const MUSIC_CLIENT := "res://assets/gen/audio/music_client/%s.mp3"
const MUSIC_HD := "res://assets/gen/audio/music_hd/%s.ogg"
const SFX := "res://assets/gen/audio/sfx/%s.mp3"
const FADE := 1.5
const SFX_VOICES := 32

var _players: Array[AudioStreamPlayer] = []
var _active := 0
var _context := ""
var _path := ""  ## file currently playing (a context change to the same file keeps it going)
var _fade: Tween  ## the only music tween alive: a new crossfade kills the previous one
var _sfx_pool: Array[AudioStreamPlayer] = []
var _sfx_cache: Dictionary = {}
var _last_played: Dictionary = {}  ## name -> msec, avoids stacking the same sound
var _names: Dictionary = {}  ## SOMA sound name -> effects.swf file (data/sfx_map.json)
var _files: Dictionary = {}  ## lower-case file name -> real file name (exports are case-sensitive on Linux/Android)
var _lengths: Dictionary = {}  ## file name -> audible seconds (data/sfx_lengths.json, tools/audit/sfx_lengths.py)
var _deaths: Array = []  ## msec of the last death sounds (a big wave kills dozens at once)
const LONG_SOUND := 1.0  ## seconds: a longer combat sound is not started again while it still plays (EX-295)
const SAME_SOUND_MAX := 3  ## voices playing the same short combat sound at most


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	for i in 2:
		var p := AudioStreamPlayer.new()
		p.bus = "Music"
		p.volume_db = -80.0
		add_child(p)
		_players.append(p)
	for i in SFX_VOICES:
		var s := AudioStreamPlayer.new()
		s.bus = "World"
		add_child(s)
		_sfx_pool.append(s)
	Settings.music_mode_changed.connect(_on_music_mode_changed)
	var v: Variant = JSON.parse_string(FileAccess.get_file_as_string("res://data/sfx_map.json"))
	if v is Dictionary:
		_names = v.get("map", {})
	_load_events()
	var lv: Variant = JSON.parse_string(FileAccess.get_file_as_string("res://data/sfx_lengths.json"))
	if lv is Dictionary:
		_lengths = lv
	for f in ResourceLoader.list_directory(SFX.get_base_dir()):
		if f.get_extension() == "mp3":
			_files[f.get_basename().to_lower()] = f.get_basename()


func _on_music_mode_changed() -> void:
	if _context != "":
		play_context(_context, true)


func current_context() -> String:
	return _context


func _music_path(context: String) -> String:
	var ctx: Dictionary = DB.music["contexts"].get(context, {})
	if ctx.is_empty():
		return ""
	if Settings.music_mode == "hd":
		# Ogg Vorbis in the working project, MP3 in the lighter builds (browser, Android: EX-260)
		var hd := MUSIC_HD % ctx.get("hd", "")
		if ResourceLoader.exists(hd):
			return hd
		hd = hd.get_basename() + ".mp3"
		if ResourceLoader.exists(hd):
			return hd
	var client := MUSIC_CLIENT % ctx.get("client", "")
	return client if ResourceLoader.exists(client) else ""


## Plays the track mapped to a context in music.json, following the current music mode.
func play_context(context: String, force := false) -> void:
	if context == _context and not force:
		return
	var path := _music_path(context)
	if path == "":
		push_warning("Musique absente pour le contexte " + context)
		return
	_context = context
	if path == _path and _players[_active].playing:
		return
	_path = path
	var stream: AudioStream = load(path)
	if stream is AudioStreamMP3:
		(stream as AudioStreamMP3).loop = true
	elif stream is AudioStreamOggVorbis:
		(stream as AudioStreamOggVorbis).loop = true
	if _fade != null and _fade.is_valid():
		_fade.kill()
	var old := _players[_active]
	_active = 1 - _active
	var new := _players[_active]
	new.stop()
	new.stream = stream
	new.volume_db = -40.0
	new.play()
	_fade = create_tween().set_parallel(true)
	_fade.tween_property(new, "volume_db", 0.0, FADE)
	if old.playing:
		_fade.tween_property(old, "volume_db", -80.0, FADE)
	_fade.chain().tween_callback(func():
		if old != _players[_active]:
			old.stop())


func stop_music() -> void:
	_context = ""
	_path = ""
	if _fade != null and _fade.is_valid():
		_fade.kill()
	_fade = create_tween().set_parallel(true)
	for p in _players:
		if p.playing:
			_fade.tween_property(p, "volume_db", -80.0, FADE)
	_fade.chain().tween_callback(func():
		for p in _players:
			p.stop())


## Plays an original client sound by its export name (e.g. "jet_903", "Tofu_Hit").
## Combat sounds go to the "World" bus (ducked under announcements), feedback to "Events", both under "SFX".
func sfx(name: String, volume_db := 0.0, bus := "World", fallback := "", pitch := 1.0, dedupe := true) -> void:
	if name == "":
		return
	if fallback != "" and not has_sound(name):
		name = fallback
	var now := Time.get_ticks_msec()
	if dedupe and now - int(_last_played.get(name, -1000)) < 60:
		return
	_last_played[name] = now
	var stream: AudioStream = _sfx_cache.get(name)
	if stream == null and not _sfx_cache.has(name):
		# animation cues use the client's sound names; monster sounds use their file names directly
		var path := _sfx_path(name)
		stream = load(path) if ResourceLoader.exists(path) else null
		_sfx_cache[name] = stream
	if stream == null:
		return
	if bus == "World" and not _room_for(stream, length(name)):
		return  # the same sound already fills the air: no echo of it over itself (EX-295)
	if _log_events:
		print("[sfx] %s %.2f %s" % [_sfx_path(name).get_file().get_basename(), length(name), bus])
	var voice := _free_voice(bus != "World")
	if voice == null:
		return  # combat sounds are dropped when every voice is busy, never cut
	voice.stream = stream
	voice.volume_db = volume_db
	voice.pitch_scale = pitch
	voice.bus = bus
	voice.play()


## Audible length of a sound in seconds (0 when unknown).
func length(name: String) -> float:
	return float(_lengths.get(_sfx_path(name).get_file().get_basename(), 0.0))


func _room_for(stream: AudioStream, secs: float) -> bool:
	var same := 0
	for p in _sfx_pool:
		if p.playing and p.stream == stream:
			same += 1
	return same < (1 if secs > LONG_SOUND else SAME_SOUND_MAX)


## The short cut of a sound when there is one (tools/build/short_sounds.py), else the sound itself.
func short(name: String) -> String:
	var c := String(_names.get(name.to_lower(), name)) + "_court"
	return c if has_sound(c) else name


## A monster's death (EX-295, D108): the short cut of its own death sound (tools/build/short_sounds.py), or of the
## common one; a few at a time at most, a wave dying at once is heard as a handful of pops, not a choir.
func death(name: String) -> void:
	var now := Time.get_ticks_msec()
	while not _deaths.is_empty() and now - int(_deaths[0]) > 350:
		_deaths.pop_front()
	if _deaths.size() >= 3:
		return
	_deaths.append(now)
	var short := String(_names.get(name.to_lower(), name)) + "_court"
	if not has_sound(short):
		short = String(_names.get("death", "death")) + "_court"
	sfx(short, -4.0, "World", "", randf_range(0.92, 1.08), false)


## A free voice; feedback sounds may take over the oldest combat sound rather than being lost.
func _free_voice(steal: bool) -> AudioStreamPlayer:
	var oldest: AudioStreamPlayer = null
	for p in _sfx_pool:
		if not p.playing:
			return p
		if steal and p.bus == "World" and (oldest == null or p.get_playback_position() > oldest.get_playback_position()):
			oldest = p
	if oldest:
		oldest.stop()
	return oldest


# ------------------------------------------------------------------ game events (data/sound_events.json)
var _events: Dictionary = {}
var class_flavor: Dictionary = {}
var _event_at: Dictionary = {}   ## event -> msec of the last trigger
var _last_pick: Dictionary = {}  ## variant list -> index last played (no immediate repeat)
var _jingle: AudioStreamPlayer
var _duck_tween: Tween
const DUCK_DB := -7.0
var _log_events := "--audiolog" in OS.get_cmdline_user_args()


func _load_events() -> void:
	var v: Variant = JSON.parse_string(FileAccess.get_file_as_string("res://data/sound_events.json"))
	if v is Dictionary:
		_events = v.get("events", {})
		class_flavor = v.get("class_flavor", {})
	_jingle = AudioStreamPlayer.new()
	_jingle.bus = "Music"
	add_child(_jingle)


## Plays a game event: random variant, pitch variation, timed layers, cooldown, ducking of combat sounds.
## `sound` replaces the variants (e.g. a class signature for "tower_class").
func event(name: String, sound := "") -> void:
	var ev: Dictionary = _events.get(name, {})
	if ev.is_empty():
		push_warning("Événement sonore inconnu : " + name)
		return
	var now := Time.get_ticks_msec()
	if now - int(_event_at.get(name, -100000)) < float(ev.get("cooldown", 0.0)) * 1000.0:
		return
	_event_at[name] = now
	if _log_events:
		print("[son] %s %s" % [name, sound])
	var bus := String(ev.get("bus", "Events"))
	_layer(sound if sound != "" else _pick(name, ev.get("sounds", [])), ev, bus, 0.0)
	var li := 0
	for layer in ev.get("layers", []):
		li += 1
		for i in int(layer.get("repeat", 1)):
			var d := float(layer.get("delay", 0.0)) + i * float(layer.get("spread", 0.0)) * randf_range(0.7, 1.3)
			_layer(_pick("%s#%d" % [name, li], layer.get("sounds", [])), layer, String(layer.get("bus", bus)), d)
	if ev.has("duck"):
		duck(float(ev["duck"]))


func _pick(key: String, variants: Array) -> String:
	if variants.is_empty():
		return ""
	var i := randi() % variants.size()
	if variants.size() > 1 and i == int(_last_pick.get(key, -1)):
		i = (i + 1 + randi() % (variants.size() - 1)) % variants.size()
	_last_pick[key] = i
	return String(variants[i])


func _layer(snd: String, spec: Dictionary, bus: String, delay: float) -> void:
	var pr: Array = spec.get("pitch", [1.0, 1.0])
	var pitch := randf_range(float(pr[0]), float(pr[1]))
	var vol := float(spec.get("db", 0.0))
	var play := func():
		if snd.begins_with("jingle:"):
			_play_jingle(snd.trim_prefix("jingle:"), vol)
		else:
			sfx(snd, vol, bus, "", pitch, false)
	if delay > 0.0:
		get_tree().create_timer(delay, true, false, true).timeout.connect(play)
	else:
		play.call()


## End-of-battle jingle (victory / defeat), over a silenced music.
func _play_jingle(name: String, vol: float) -> void:
	var path := "res://assets/gen/audio/jingles/%s.ogg" % name
	if not ResourceLoader.exists(path):
		return
	stop_music()
	_jingle.stream = load(path)
	_jingle.volume_db = vol
	_jingle.play()


## Lowers combat sounds (bus "World") for `hold` seconds so an announcement reads clearly.
## The user's SFX volume is untouched: the dip is an Amplify effect on the sub-bus.
func duck(hold: float) -> void:
	var idx := AudioServer.get_bus_index("World")
	if idx < 0 or AudioServer.get_bus_effect_count(idx) == 0:
		return
	var amp := AudioServer.get_bus_effect(idx, 0) as AudioEffectAmplify
	if _duck_tween != null and _duck_tween.is_valid():
		_duck_tween.kill()
	_duck_tween = create_tween()
	_duck_tween.tween_property(amp, "volume_db", DUCK_DB, 0.08)
	_duck_tween.tween_interval(hold)
	_duck_tween.tween_property(amp, "volume_db", 0.0, 0.5)


func _sfx_path(name: String) -> String:
	var file := String(_names.get(name.to_lower(), name))
	return SFX % String(_files.get(file.to_lower(), file))


func has_sound(name: String) -> bool:
	return ResourceLoader.exists(_sfx_path(name))


func ui(name: String) -> void:
	sfx(name, 0.0, "UI")


func is_jingle_playing() -> bool:
	return _jingle != null and _jingle.playing
