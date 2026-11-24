class_name UpdateCheck
extends Control
## At start-up, a look at the GitHub releases (EX-320, D118): when a newer version is out, a letter in the
## style of the World of Twelve says so. On Windows and on Linux (EX-420) the update is downloaded from the game and
## replaces it in place: the new files are written over the old ones once the game has closed, the game restarts,
## then the downloads are deleted, so nothing piles up on the disk. On Android the button fetches the new APK (the
## system then offers to install it); in the browser the site is always the latest version (no check).
##
## Development: --updatefeed=<url of a releases JSON> and --updatedir=<folder standing for the game's>.

const REPO := "BigFatDeuce/retro-defenders-game"
const API := "https://api.github.com/repos/%s/releases?per_page=10" % REPO
const RELEASES := "https://github.com/%s/releases/latest" % REPO
const STAGING := "_update"

static var checked := false  ## once per launch
var manual := false  ## asked from the options (EX-406): it always answers, even "up to date"

var _http: HTTPRequest
var _release: Dictionary = {}
var _panel: PanelContainer
var _body: Label
var _bar: ProgressBar
var _buttons: HBoxContainer
var _downloads: Array = []  ## [url, file] still to fetch
var _dl: HTTPRequest
var _dl_total := 0
var _dl_done := 0


static func should_run() -> bool:
	if checked or OS.has_feature("web"):
		return false
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--updatefeed="):
			return true
		if a.begins_with("--") and a.trim_prefix("--").get_slice("=", 0) in ["uitest", "autoplay", "audiotest", "displaytest", "savetest",
				"ultimatetest", "resumetest", "touchtest", "padtest", "mapshots", "clickaudit", "texpackcheck", "menutour", "bench", "uiaudit", "battleshots"]:
			return false
	return OS.has_feature("template")  # exported game only: the editor is always the newest


## The options' button (EX-406): wherever the game can update itself (not the browser, always the latest).
static func can_check() -> bool:
	return not OS.has_feature("web")


static func version_key(v: String) -> Array:
	var out: Array = []
	for p in v.strip_edges().trim_prefix("v").split("."):
		out.append(int(p) if p.is_valid_int() else 0)
	while out.size() < 3:
		out.append(0)
	return out


static func newer(a: String, b: String) -> bool:  ## a > b
	var ka := version_key(a)
	var kb := version_key(b)
	for i in 3:
		if ka[i] != kb[i]:
			return ka[i] > kb[i]
	return false


static func current_version() -> String:
	return String(ProjectSettings.get_setting("application/config/version", "0.0.0"))


func _feed() -> String:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--updatefeed="):
			return a.trim_prefix("--updatefeed=")
	return API


## The folder the game runs from (where the exe and data/ are).
static func game_dir() -> String:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--updatedir="):
			return a.trim_prefix("--updatedir=")
	return OS.get_executable_path().get_base_dir()


func _ready() -> void:
	checked = true
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_cleanup_leftovers()
	_http = HTTPRequest.new()
	_http.timeout = 12.0
	add_child(_http)
	_http.request_completed.connect(_on_feed)
	var err := _http.request(_feed(), ["User-Agent: RetroDefenders-Game", "Accept: application/vnd.github+json"])
	if err != OK:
		_no_news(false)


## An update stopped half-way (game closed during the download): its files are not kept.
func _cleanup_leftovers() -> void:
	var dir := game_dir().path_join(STAGING)
	if DirAccess.dir_exists_absolute(dir) and not FileAccess.file_exists(dir.path_join("apply.bat")) \
			and not FileAccess.file_exists(dir.path_join("apply.sh")):
		_remove_tree(dir)


static func _remove_tree(dir: String) -> void:
	for f in DirAccess.get_files_at(dir):
		DirAccess.remove_absolute(dir.path_join(f))
	for d in DirAccess.get_directories_at(dir):
		_remove_tree(dir.path_join(d))
	DirAccess.remove_absolute(dir)


func _on_feed(result: int, code: int, _headers: PackedStringArray, body: PackedByteArray) -> void:
	if result != HTTPRequest.RESULT_SUCCESS or code != 200:
		print("[update] pas de réponse (%d, %d)" % [result, code])
		_no_news(false)
		return
	var data: Variant = JSON.parse_string(body.get_string_from_utf8())
	var best: Dictionary = {}
	for r in (data if data is Array else []):
		if r is Dictionary and not bool(r.get("draft", false)):
			if best.is_empty() or newer(String(r.get("tag_name", "")), String(best.get("tag_name", ""))):
				best = r
	if best.is_empty() or not newer(String(best["tag_name"]), current_version()):
		print("[update] à jour (%s)" % current_version())
		_no_news(true)
		return
	_release = best
	print("[update] nouvelle version %s (installée : %s)" % [best["tag_name"], current_version()])
	_show_letter()


func _asset(suffix: String) -> Dictionary:
	for a in _release.get("assets", []):
		if String(a.get("name", "")).ends_with(suffix):
			return a
	return {}


## The game's zip for this system (Windows, Linux), {} where the game cannot replace itself.
func _desktop_asset() -> Dictionary:
	match OS.get_name():
		"Windows":
			return _asset("-windows.zip")
		"Linux", "FreeBSD":
			return _asset("-linux.zip")
	return {}


## Linux: something to unpack zips with (the apply script tries them in this order); "" when there is none.
static func _linux_unzipper() -> String:
	var out: Array = []
	if OS.execute("/bin/sh", ["-c", "command -v unzip || command -v python3 || command -v bsdtar"], out) != 0:
		return ""
	return String(out[0]).strip_edges() if not out.is_empty() else ""


func _version() -> String:
	return String(_release.get("tag_name", "")).trim_prefix("v")


# ------------------------------------------------------------------ the letter
## Nothing to install: at start-up the game says nothing; asked from the options, the Tofu still answers.
func _no_news(up_to_date: bool) -> void:
	if not manual:
		queue_free()
		return
	_letter()
	if up_to_date:
		_body.text = I18n.t("Le Tofu revient bredouille : tu as déjà la dernière version de Retro Defenders (%s). Rien à installer, bonne chasse !") % current_version()
	else:
		_body.text = I18n.t("Le Tofu n'a pas trouvé son chemin jusqu'aux nouvelles (pas de connexion, ou GitHub ne répond pas). Réessaie plus tard.")
		_button(I18n.t("Page des versions"), UITheme.BLUE, func(): OS.shell_open(RELEASES))
	_button(I18n.t("Fermer"), UITheme.RIM, _close)
	_center.call_deferred()
	if "--updatemanual" in OS.get_cmdline_user_args():  # development: the answer captured, then the game quits
		await get_tree().create_timer(1.2).timeout
		get_viewport().get_texture().get_image().save_png(game_dir().get_base_dir().path_join("update_answer.png"))
		get_tree().quit()


func _show_letter() -> void:
	_letter()
	var auto := not _desktop_asset().is_empty() and (OS.get_name() == "Windows" or _linux_unzipper() != "")
	var apk := OS.has_feature("android") and not _asset("-android.apk").is_empty()
	_body.text = I18n.t("Il apporte une grande nouvelle : la version %s de Retro Defenders est sortie (tu as la %s). Les Bouftous ont été recomptés, les Crâs ont affûté leurs flèches et personne n'a touché à ton sac.") % [_version(), current_version()]
	if auto:
		_body.text += "\n\n" + I18n.t("Je peux l'installer pour toi : le jeu se fermera le temps d'un Zaap et se rouvrira à jour, ta progression intacte. L'ancienne version est remplacée, rien ne s'entasse sur ton disque.")
		_button(I18n.t("Mettre à jour"), UITheme.ORANGE, _start_download)
	elif apk:
		_button(I18n.t("Télécharger la mise à jour"), UITheme.ORANGE, func(): OS.shell_open(String(_asset("-android.apk")["browser_download_url"])); _close())
	_button(I18n.t("Voir les nouveautés"), UITheme.BLUE, func(): OS.shell_open(String(_release.get("html_url", RELEASES))))
	_button(I18n.t("Plus tard"), UITheme.RIM, _close)
	_center.call_deferred()
	Audio.event("ui_click")
	if "--updatetest" in OS.get_cmdline_user_args():  # development: the whole update without a click
		await get_tree().create_timer(1.5).timeout
		var shot := get_viewport().get_texture().get_image()
		shot.save_png(game_dir().get_base_dir().path_join("update_letter.png"))  # beside the folder the update mirrors
		_start_download()


## The letter itself: a parchment over a dimmed screen, the Tofu's title, a text, a gauge, a row of buttons.
func _letter() -> void:
	var shade := ColorRect.new()
	shade.color = Color(0, 0, 0, 0.55)
	shade.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(shade)
	# the whole view, whatever the size of the page the letter is put on (it covered only a corner of the menu)
	var view := get_viewport().get_visible_rect()
	shade.global_position = view.position
	shade.size = view.size
	_panel = PanelContainer.new()
	var sb := UITheme.panel_box(Color("fbf1d8"), 0.98)
	sb.border_color = Color("8c6a3c")
	sb.set_border_width_all(4)
	sb.set_corner_radius_all(26)
	sb.set_content_margin_all(34)
	_panel.add_theme_stylebox_override("panel", sb)
	add_child(_panel)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 18)
	v.custom_minimum_size.x = 1080
	_panel.add_child(v)
	var t := UITheme.heading(I18n.t("Un Tofu messager frappe à la fenêtre !"), 40, Color("8a4b12"))
	t.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(t)
	_body = UITheme.label("", 27, Color("3a2410"))
	_body.autowrap_mode = TextServer.AUTOWRAP_WORD
	_body.custom_minimum_size.x = 1080
	v.add_child(_body)
	_bar = ProgressBar.new()
	_bar.custom_minimum_size = Vector2(1080, 30)
	_bar.visible = false
	_bar.show_percentage = false
	v.add_child(_bar)
	_buttons = HBoxContainer.new()
	_buttons.alignment = BoxContainer.ALIGNMENT_CENTER
	_buttons.add_theme_constant_override("separation", 20)
	v.add_child(_buttons)


func _button(text: String, col: Color, cb: Callable) -> Button:
	var b := UITheme.tint_button(Button.new(), col)
	b.text = text
	b.custom_minimum_size = Vector2(0, 76)
	b.add_theme_font_size_override("font_size", 28)
	b.pressed.connect(cb)
	_buttons.add_child(b)
	return b


func _center() -> void:
	_panel.reset_size()
	var view := get_viewport().get_visible_rect()
	_panel.global_position = view.position + (view.size - _panel.size) / 2.0


func _close() -> void:
	if _dl:
		_dl.cancel_request()
		_remove_tree(game_dir().path_join(STAGING))
	queue_free()


# ------------------------------------------------------------------ Windows, Linux: download, then replace on exit
func _start_download() -> void:
	var dir := game_dir().path_join(STAGING)
	DirAccess.make_dir_recursive_absolute(dir)
	_downloads = [[String(_desktop_asset()["browser_download_url"]), dir.path_join("game.zip")]]
	# the 4K pack is updated too when it is installed (its pages sit in data/characters, data/monsters)
	if DirAccess.dir_exists_absolute(game_dir().path_join("data/characters")) and not _asset("-pack-4K.zip").is_empty():
		_downloads.append([String(_asset("-pack-4K.zip")["browser_download_url"]), dir.path_join("pack.zip")])
	_dl_total = 0
	for a in _release.get("assets", []):
		for d in _downloads:
			if String(a.get("browser_download_url", "")) == d[0]:
				_dl_total += int(a.get("size", 0))
	_dl_done = 0
	for c in _buttons.get_children():
		c.queue_free()
	_button(I18n.t("Annuler"), UITheme.RIM, _close)
	_bar.visible = true
	_next_download()


func _next_download() -> void:
	if _downloads.is_empty():
		_ready_to_apply()
		return
	var d: Array = _downloads.pop_front()
	_dl = HTTPRequest.new()
	_dl.use_threads = true
	_dl.download_file = d[1]
	_dl.download_chunk_size = 1 << 20
	add_child(_dl)
	_dl.request_completed.connect(func(result: int, code: int, _h, _b):
		if result != HTTPRequest.RESULT_SUCCESS or code != 200:
			_body.text = I18n.t("Le Tofu s'est perdu en route (erreur %d). Réessaie plus tard, ou télécharge la mise à jour sur la page des versions.") % code
			_bar.visible = false
			_remove_tree(game_dir().path_join(STAGING))
			for c in _buttons.get_children():
				c.queue_free()
			_button(I18n.t("Page des versions"), UITheme.BLUE, func(): OS.shell_open(RELEASES))
			_button(I18n.t("Fermer"), UITheme.RIM, queue_free)
			_dl.queue_free()
			_dl = null
			return
		_dl_done += _dl.get_downloaded_bytes()
		_dl.queue_free()
		_dl = null
		_next_download())
	_dl.request(d[0], ["User-Agent: RetroDefenders-Game"])


func _process(_d: float) -> void:
	if _dl and _bar.visible:
		var got := _dl_done + _dl.get_downloaded_bytes()
		var total := maxi(_dl_total, 1)
		_bar.value = 100.0 * got / total
		_body.text = I18n.t("Le Tofu rapporte la mise à jour… %d %%  (%d / %d Mo)") % [roundi(100.0 * got / total), got / 1048576, total / 1048576]


func _ready_to_apply() -> void:
	if OS.get_name() != "Windows":
		_ready_to_apply_linux()
		return
	var dir := game_dir().path_join(STAGING)
	var exe := OS.get_executable_path().get_file()
	var bat := dir.path_join("apply.bat")
	var f := FileAccess.open(bat, FileAccess.WRITE)
	# 1. wait for the game to close  2. unpack the zips (Windows' own tar)  3. mirror the new files over the
	# game folder (files of the old version that are gone are removed)  4. restart, delete the downloads
	# Windows' own tools by their full path: a Git or MSYS folder early in the PATH brings a tar that cannot
	# read zips and a find that is not the one expected
	var w := "%SystemRoot%\\System32\\"
	var pid := OS.get_process_id()
	var lines := [
		"@echo off",
		"chcp 65001 >nul",
		"cd /d \"%~dp0\"",
		":wait",
		w + "tasklist.exe /FI \"PID eq %d\" 2>nul | " % pid + w + "find.exe \"%d\" >nul && (" % pid + w + "timeout.exe /t 1 /nobreak >nul & goto wait)",
		"mkdir new 2>nul",
		w + "tar.exe -xf game.zip -C new || goto fail",
		"del game.zip",
		"if exist pack.zip (" + w + "tar.exe -xf pack.zip -C new || goto fail)",
		"if exist pack.zip del pack.zip",
		w + "robocopy.exe \"new\\RetroDefenders\" \"..\" /MIR /XD \"%s\" /R:5 /W:1 /NFL /NDL /NJH /NJS /NP >nul" % dir.replace("/", "\\"),
		"if errorlevel 8 goto fail",
		"cd ..",
		"if exist \"%s\" start \"\" \"%s\"" % [exe, exe],
		"(rmdir /s /q \"%s\") & exit /b 0" % STAGING,
		":fail",
		"cd /d \"%~dp0..\"",
		"if exist \"%s\" start \"\" \"%s\"" % [exe, exe],
		"(rmdir /s /q \"%s\") & exit /b 1" % STAGING,
	]
	f.store_string("\r\n".join(PackedStringArray(lines)) + "\r\n")
	f.close()
	_apply_soon(dir, "cmd.exe", ["/c", bat.replace("/", "\\")])


## Linux (EX-420): a shell script waits for the game to close, unpacks the zips (unzip, else Python's zipfile, else
## bsdtar), puts the new files in place of the old ones (data/ and the .pck replaced whole, nothing old left in
## them), keeps the executable runnable, restarts the game and deletes the downloads. Whatever fails, the game
## restarts as it was.
func _ready_to_apply_linux() -> void:
	var dir := game_dir().path_join(STAGING)
	var exe := OS.get_executable_path().get_file()
	var sh := dir.path_join("apply.sh")
	var pid := OS.get_process_id()
	var lines := [
		"#!/bin/sh",
		"cd \"$(dirname \"$0\")\" || exit 1",
		"while kill -0 %d 2>/dev/null; do sleep 1; done" % pid,
		"unpack() { unzip -oq \"$1\" -d new 2>/dev/null || python3 -m zipfile -e \"$1\" new 2>/dev/null || bsdtar -xf \"$1\" -C new; }",
		"restart() { cd .. && chmod +x \"./%s\" 2>/dev/null; rm -rf \"%s\"; nohup \"./%s\" >/dev/null 2>&1 & exit \"$1\"; }" % [exe, STAGING, exe],
		"mkdir -p new",
		"unpack game.zip || restart 1",
		"rm -f game.zip",
		"if [ -f pack.zip ]; then unpack pack.zip || restart 1; rm -f pack.zip; fi",
		"[ -d new/RetroDefenders ] || restart 1",
		"rm -rf ../data ../*.pck",
		"cp -a new/RetroDefenders/. .. || restart 1",
		"restart 0",
	]
	var f := FileAccess.open(sh, FileAccess.WRITE)
	f.store_string("\n".join(PackedStringArray(lines)) + "\n")
	f.close()
	_apply_soon(dir, "/bin/sh", [sh])


## Everything downloaded: a moment to read the message, then the game closes and the script installs it (EX-334: one
## click is enough); "Plus tard" still cancels it.
func _apply_soon(dir: String, program: String, args: Array) -> void:
	_bar.value = 100.0
	_body.text = I18n.t("Tout est prêt ! Le jeu va se fermer, s'installer à jour et se rouvrir tout seul. Le temps de dire « Tofu ».")
	for c in _buttons.get_children():
		c.queue_free()
	# one click is enough (EX-334): once the download is complete, the game closes, installs and restarts by itself
	# after a short moment to read the message; "Plus tard" still cancels it
	var cancelled := [false]
	_button(I18n.t("Plus tard"), UITheme.RIM, func():
		cancelled[0] = true
		_remove_tree(dir)
		queue_free())
	await get_tree().create_timer(2.5).timeout
	if cancelled[0] or not is_inside_tree():
		return
	OS.create_process(program, PackedStringArray(args), false)
	get_tree().quit()
