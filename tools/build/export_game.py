"""Builds distribuables du jeu (EX-258) : PC (Windows, Linux), navigateur (Web), Android.

    python tools/build/export_game.py windows          -> build/windows/RetroDefenders.exe (+ .pck, data/) et
                                                           build/release/*.zip (jeu, pack 4K : < 2 Gio chacun)
    python tools/build/export_game.py linux            -> build/linux/RetroDefenders.x86_64 (+ .pck, data/) et
                                                           build/release/*-linux.zip (EX-421 ; le pack 4K est commun)
    python tools/build/export_game.py lite              -> build/lite/ : projet allégé, importé (long la première fois)
    python tools/build/export_game.py web               -> build/web/index.html (à servir : tools/build/serve_web.py)
    python tools/build/export_game.py android           -> build/android/RetroDefenders.apk (clé de débogage ;
                                                           --release : clé de publication de l'auteur)
    python tools/build/export_game.py all
    python tools/build/export_game.py split             -> build/web découpé pour Cloudflare (fait aussi par « web »)
    python tools/build/export_game.py deploy            -> build/web publié sur retro-defenders.holy-c.men (wrangler)

Pourquoi deux projets. Le projet de travail importe ses textures en compression GPU haute qualité (BC7 et ASTC,
8 bits par pixel, mipmaps) : parfait à l'écran, mais 10,7 Go par plateforme. Le PC prend ce projet, sauf ses
atlas de personnages, de monstres et d'effets : leurs pages sortent du .pck et sont livrées à côté de l'exe
(data/), les mêmes données BC7 compressées en zstd (tools/build/pack_textures.py, src/core/tex_pack.gd) :
2,2 Go au lieu de 10,1, sans aucune perte (EX-306, D113). Le jeu de sprites 4K (characters, monsters) est un
second zip, facultatif : sans lui, le jeu prend le jeu « 1x », comme sur un écran 1440p.
Le navigateur et Android ne peuvent pas charger cela : ils partent d'un projet allégé, build/lite/, produit ici :
  - sans les sprites 4K (characters, monsters), sans les fichiers de comparaison ;
  - musique HD en MP3 160 kb/s constant (encodée depuis les sources de la collection, sans métadonnées) au lieu de
    l'Ogg Vorbis q8 du projet de travail : 58 -> 40 Mo (EX-260) ;
  - atlas de personnages, de monstres et d'effets réduits (LITE_SCALE) ; chaque atlas garde ses coordonnées
    d'origine et déclare « page_scale », que le chargeur (src/core/atlas.gd) applique : même taille à l'écran ;
  - toutes les textures en Basis Universal (mode d'import 4 ; le 3 est « VRAM non compressée ») : petits
    fichiers, transcodés à la volée vers la compression GPU de chaque appareil.
Rien n'est modifié dans game/ ; build/ est régénérable et n'est pas suivi par git.
"""
import json
import os
import re
import shutil
import subprocess
import sys
import time
from concurrent.futures import ProcessPoolExecutor
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / "tools"))
from local_paths import music_source  # noqa: E402  (D137)
GAME = ROOT / "game"
BUILD = ROOT / "build"
LITE = BUILD / "lite"
GODOT = ROOT / "tools" / "bin" / "godot" / "Godot_v4.7.2-stable_win64_console.exe"

LITE_SCALE = 0.6                                   # atlas des personnages, monstres et effets
SCALED = ("characters_1x", "monsters_1x", "fx")    # dossiers d'atlas réduits
SKIP_GEN = ("characters", "monsters", "_cmp")      # absents du projet allégé
KEEP_IMPORT = ("icons", "ui", "portraits")         # petits fichiers : gardent leur réglage d'import (sans perte)

PRESETS = '''[preset.0]

name="Web"
platform="Web"
runnable=true
advanced_options=false
dedicated_server=false
custom_features="lite"
export_filter="all_resources"
include_filter="*.json"
exclude_filter="src/dev/spell_preview.gd, scenes/dev/*"
export_path="../web/index.html"
patches=PackedStringArray()
encryption_include_filters=""
encryption_exclude_filters=""
seed=0
encrypt_pck=false
encrypt_directory=false
script_export_mode=2

[preset.0.options]

custom_template/debug=""
custom_template/release=""
variant/extensions_support=false
variant/thread_support=false
vram_texture_compression/for_desktop=true
vram_texture_compression/for_mobile=true
html/export_icon=true
html/custom_html_shell="res://assets/web/loading_shell.html"
html/head_include=""
html/canvas_resize_policy=2
html/focus_canvas_on_start=true
html/experimental_virtual_keyboard=false
progressive_web_app/enabled=false

[preset.1]

name="Android"
platform="Android"
runnable=true
advanced_options=false
dedicated_server=false
custom_features="lite"
export_filter="all_resources"
include_filter="*.json"
exclude_filter="src/dev/spell_preview.gd, scenes/dev/*"
export_path="../android/RetroDefenders.apk"
patches=PackedStringArray()
encryption_include_filters=""
encryption_exclude_filters=""
seed=0
encrypt_pck=false
encrypt_directory=false
script_export_mode=2

[preset.1.options]

custom_template/debug=""
custom_template/release=""
gradle_build/use_gradle_build=false
gradle_build/export_format=0
architectures/armeabi-v7a=false
architectures/arm64-v8a=true
architectures/x86=false
architectures/x86_64=false
version/code=__CODE__
version/name="__VERSION__"
package/unique_name="org.retrodefenders.game"
package/name="Retro Defenders"
package/signed=true
package/app_category=2
package/retain_data_on_uninstall=false
package/exclude_from_recents=false
package/show_in_android_tv=false
package/show_in_app_library=true
package/show_as_launcher_app=false
launcher_icons/main_192x192="res://assets/brand/icon_192.png"
launcher_icons/adaptive_foreground_432x432="res://assets/brand/icon_fg.png"
launcher_icons/adaptive_background_432x432="res://assets/brand/icon_bg.png"
launcher_icons/adaptive_monochrome_432x432="res://assets/brand/icon_mono.png"
graphics/opengl_debug=false
screen/immersive_mode=true
screen/support_small=true
screen/support_normal=true
screen/support_large=true
screen/support_xlarge=true
apk_expansion/enable=false
permissions/custom_permissions=PackedStringArray()
'''

WINDOWS_PRESET = '''[preset.0]

name="Windows Desktop"
platform="Windows Desktop"
runnable=true
advanced_options=false
dedicated_server=false
custom_features=""
export_filter="all_resources"
include_filter="*.json"
exclude_filter="WINDOWS_EXCLUDE"
export_path="../build/windows/RetroDefenders.exe"
patches=PackedStringArray()
encryption_include_filters=""
encryption_exclude_filters=""
seed=0
encrypt_pck=false
encrypt_directory=false
script_export_mode=2

[preset.0.options]

custom_template/debug=""
custom_template/release=""
debug/export_console_wrapper=1
binary_format/embed_pck=false
texture_format/s3tc_bptc=true
texture_format/etc2_astc=false
binary_format/architecture="x86_64"
codesign/enable=false
application/modify_resources=true
application/icon="res://assets/brand/icon.ico"
application/console_wrapper_icon=""
application/icon_interpolation=4
application/file_version=""
application/product_version=""
application/company_name=""
application/product_name="Retro Defenders"
application/file_description="Retro Defenders"
application/copyright=""
application/trademarks=""
application/export_angle=0
application/export_d3d12=0
application/d3d12_agility_sdk_multiarch=true
'''

# Linux x86_64 (EX-421, D141): the same project and the same pages beside the game as Windows (data/*.rdz, read by
# src/core/tex_pack.gd next to the executable); BC7 textures, read by every desktop GPU driver of Linux.
LINUX_PRESET = '''[preset.0]

name="Linux"
platform="Linux"
runnable=true
advanced_options=false
dedicated_server=false
custom_features=""
export_filter="all_resources"
include_filter="*.json"
exclude_filter="WINDOWS_EXCLUDE"
export_path="../build/linux/RetroDefenders.x86_64"
patches=PackedStringArray()
encryption_include_filters=""
encryption_exclude_filters=""
seed=0
encrypt_pck=false
encrypt_directory=false
script_export_mode=2

[preset.0.options]

custom_template/debug=""
custom_template/release=""
debug/export_console_wrapper=0
binary_format/embed_pck=false
texture_format/s3tc_bptc=true
texture_format/etc2_astc=false
binary_format/architecture="x86_64"
'''


PACKED = ("characters", "characters_1x", "monsters", "monsters_1x", "fx")  # = TexPack.FOLDERS
HD_ONLY = ("characters", "monsters")                                        # second zip, facultatif
WINDOWS_EXCLUDE = ", ".join(["assets/gen/_cmp/*"] + [f"assets/gen/{d}/*.png" for d in PACKED])
GITHUB_MAX = 2 * 1024 ** 3  # taille maximale d'un fichier de release GitHub


def version():
    m = re.search(r'config/version="([^"]+)"', (GAME / "project.godot").read_text(encoding="utf-8"))
    return m.group(1) if m else "0.0.0"


def run_godot(args, cwd, log, timeout=6 * 3600):
    t0 = time.time()
    with open(log, "w", encoding="utf-8", errors="replace") as f:
        code = subprocess.run([str(GODOT)] + args, cwd=cwd, stdout=f, stderr=subprocess.STDOUT, timeout=timeout).returncode
    print(f"  godot {' '.join(args[:4])} … : code {code}, {time.time() - t0:.0f} s, journal {log}", flush=True)
    return code


def size_of(path):
    p = Path(path)
    if p.is_file():
        return p.stat().st_size
    return sum(f.stat().st_size for f in p.rglob("*") if f.is_file())


def shrink(args):
    """Réduit une page d'atlas (alpha prémultiplié pendant le filtrage : pas de liseré sombre au bord des formes)."""
    src, dst, scale = args
    from PIL import Image
    Image.MAX_IMAGE_PIXELS = None
    im = Image.open(src).convert("RGBA")
    w, h = max(1, round(im.width * scale)), max(1, round(im.height * scale))
    im = im.convert("RGBa").resize((w, h), Image.LANCZOS).convert("RGBA")
    os.makedirs(os.path.dirname(dst), exist_ok=True)
    im.save(dst, compress_level=3)
    return im.width / Image.open(src).width


def make_lite():
    """Produit (ou met à jour) le projet allégé. Les textures déjà traitées et à jour ne sont pas refaites, pour
    que Godot ne réimporte que ce qui a changé."""
    print("projet allégé :", LITE, flush=True)
    LITE.mkdir(parents=True, exist_ok=True)
    # code, données, scènes, traductions : recopiés à chaque fois (petits)
    for d in ("src", "data", "scenes", "i18n"):
        if (LITE / d).exists():
            shutil.rmtree(LITE / d)
        shutil.copytree(GAME / d, LITE / d)
    shutil.copy2(GAME / "audio_bus_layout.tres", LITE / "audio_bus_layout.tres")
    lite_project()
    jobs = []
    copied = 0
    for src in (GAME / "assets").rglob("*"):
        if not src.is_file():
            continue
        rel = src.relative_to(GAME / "assets")
        parts = rel.parts
        gen_dir = parts[1] if parts[0] == "gen" and len(parts) > 1 else ""
        if gen_dir in SKIP_GEN or (gen_dir == "audio" and "music_hd" in parts):
            continue
        dst = LITE / "assets" / rel
        if src.suffix == ".import":
            # textures : le réglage par défaut du projet allégé s'applique, sauf pour les petits fichiers nets
            is_tex = src.name.endswith(".png.import")
            if is_tex and not (gen_dir in KEEP_IMPORT or parts[0] in ("brand",)):
                continue
        elif src.suffix == ".png" and gen_dir in SCALED:
            if not dst.exists() or dst.stat().st_mtime < src.stat().st_mtime:
                jobs.append((str(src), str(dst), LITE_SCALE))
            continue
        elif src.suffix == ".json" and gen_dir in SCALED:
            d = json.loads(src.read_text(encoding="utf-8"))
            if isinstance(d, dict) and "pages" in d:
                d["page_scale"] = LITE_SCALE
            dst.parent.mkdir(parents=True, exist_ok=True)
            new = json.dumps(d, ensure_ascii=False, separators=(",", ":"))
            if not dst.exists() or dst.read_text(encoding="utf-8") != new:
                dst.write_text(new, encoding="utf-8")
            continue
        if not dst.exists() or dst.stat().st_mtime < src.stat().st_mtime or dst.stat().st_size != src.stat().st_size:
            dst.parent.mkdir(parents=True, exist_ok=True)
            shutil.copy2(src, dst)
            copied += 1
    print(f"  {copied} fichiers copiés, {len(jobs)} pages d'atlas à réduire (×{LITE_SCALE})", flush=True)
    lite_music()
    if jobs:
        t0 = time.time()
        with ProcessPoolExecutor(max(2, (os.cpu_count() or 4) - 2)) as ex:
            ratios = list(ex.map(shrink, jobs, chunksize=4))
        print(f"  pages réduites en {time.time() - t0:.0f} s (rapport réel {min(ratios):.3f} à {max(ratios):.3f})", flush=True)
    print("  import des ressources par Godot (long la première fois)…", flush=True)
    run_godot(["--headless", "--path", ".", "--import"], LITE, BUILD / "lite_import.log")
    run_godot(["--headless", "--path", ".", "--import"], LITE, BUILD / "lite_import2.log")
    print(f"  sources allégées : {size_of(LITE / 'assets') / 1e6:.0f} Mo ; importées : {size_of(LITE / '.godot' / 'imported') / 1e6:.0f} Mo", flush=True)


def lite_project():
    """project.godot (version, réglages) et préréglages d'export du projet allégé, refaits à chaque export."""
    proj = (GAME / "project.godot").read_text(encoding="utf-8")
    # toutes les textures sans réglage propre : Basis Universal (fichier compact, compression GPU sur l'appareil)
    proj = re.sub(r'"compress/mode": \d+', '"compress/mode": 4', proj)
    proj = proj.replace('"compress/high_quality": true', '"compress/high_quality": false')
    proj = proj.replace('window/size/window_width_override=1920\n', '').replace('window/size/window_height_override=1080\n', '')
    (LITE / "project.godot").write_text(proj, encoding="utf-8")
    (LITE / "export_presets.cfg").write_text(PRESETS.replace("__VERSION__", version()).replace(
        "__CODE__", str(sum(int(x) * k for x, k in zip(version().split("."), (10000, 100, 1))))), encoding="utf-8")


def lite_music():
    """Musique HD des builds allégés (EX-260) : MP3 160 kb/s constant, sans en-tête Xing (il porte la marque de l'encodeur), encodé depuis la source de la
    collection (lue, jamais modifiée) ; à défaut depuis l'Ogg du projet. Aucune métadonnée (étiquettes, pochette,
    encodeur). Le jeu prend le .ogg s'il existe, sinon le .mp3 (src/autoload/audio.gd)."""
    music = json.loads((GAME / "data" / "music.json").read_text(encoding="utf-8"))
    out_dir = LITE / "assets" / "gen" / "audio" / "music_hd"
    out_dir.mkdir(parents=True, exist_ok=True)
    done = 0
    for t in music["hd_tracks"].values():
        src = music_source(t["source"])
        if not src.exists():
            src = GAME / "assets" / "gen" / "audio" / "music_hd" / (t["id"] + ".ogg")
        dst = out_dir / (t["id"] + ".mp3")
        if dst.exists() and dst.stat().st_mtime >= src.stat().st_mtime:
            continue
        subprocess.run(["ffmpeg", "-v", "error", "-y", "-i", str(src), "-map", "0:a", "-vn", "-map_metadata", "-1",
                        "-fflags", "+bitexact", "-flags:a", "+bitexact", "-id3v2_version", "0", "-write_xing", "0",
                        "-c:a", "libmp3lame", "-b:a", "160k", str(dst)], check=True)
        done += 1
    print(f"  musique HD : {done} piste(s) encodée(s) en MP3, {size_of(out_dir) / 1e6:.0f} Mo", flush=True)


def export_windows():
    return export_desktop("windows")


def export_desktop(kind):
    """Windows or Linux: the working project exported, its atlas pages beside the game (data/), then the zips."""
    out = BUILD / kind
    out.mkdir(parents=True, exist_ok=True)
    preset, name, exe_name = {"windows": (WINDOWS_PRESET, "Windows Desktop", "RetroDefenders.exe"),
                              "linux": (LINUX_PRESET, "Linux", "RetroDefenders.x86_64")}[kind]
    presets = GAME / "export_presets.cfg"
    presets.write_text(preset.replace("WINDOWS_EXCLUDE", WINDOWS_EXCLUDE), encoding="utf-8")
    for old in out.glob("*.pck"):
        old.unlink()
    # the atlas pages beside the game, compressed without loss (EX-306): build/texpack, then hard links in data/
    if kind == "windows" or not (BUILD / "texpack").exists() or "--repack" in sys.argv:
        subprocess.run([sys.executable, str(ROOT / "tools" / "build" / "pack_textures.py"), str(BUILD / "texpack")], check=True)
    code = run_godot(["--headless", "--path", ".", "--export-release", name, str(out / exe_name)], GAME, BUILD / f"export_{kind}.log")
    exe = out / exe_name
    if kind == "linux":  # the Windows preset stays the project's own (the editor's export dialog)
        presets.write_text(WINDOWS_PRESET.replace("WINDOWS_EXCLUDE", WINDOWS_EXCLUDE), encoding="utf-8")
    shutil.rmtree(out / "data", ignore_errors=True)
    for f in (BUILD / "texpack").rglob("*.rdz"):
        dst = out / "data" / f.relative_to(BUILD / "texpack")
        dst.parent.mkdir(parents=True, exist_ok=True)
        try:
            os.link(f, dst)
        except OSError:
            shutil.copy2(f, dst)
    print(f"{kind} : {'OK' if exe.exists() else 'ÉCHEC'} (code {code}), {size_of(out) / 1e9:.2f} Go dans {out} "
          f"(.pck {size_of(out / 'RetroDefenders.pck') / 1e9:.2f} Go, data {size_of(out / 'data') / 1e9:.2f} Go)", flush=True)
    if exe.exists():
        release_desktop(out, kind, exe_name)
    return exe.exists()


# Linux: adds Retro Defenders to the application menu with its icon, wherever the folder was unzipped (EX-427)
LINUX_MENU_SCRIPT = """#!/bin/sh
# Adds Retro Defenders to your desktop's application menu, with its icon. Run it again if you move the folder.
dir=$(cd "$(dirname "$0")" && pwd)
apps="${XDG_DATA_HOME:-$HOME/.local/share}/applications"
mkdir -p "$apps"
cat > "$apps/retro-defenders.desktop" <<EOF
[Desktop Entry]
Type=Application
Name=Retro Defenders
Comment=A tower defense game set in the world of Dofus Retro
Exec="$dir/RetroDefenders.x86_64"
Path=$dir
Icon=$dir/RetroDefenders.png
Terminal=false
Categories=Game;StrategyGame;
StartupWMClass=Retro Defenders
EOF
chmod +x "$apps/retro-defenders.desktop"
echo "Retro Defenders added to the application menu."
"""


def release_desktop(out, kind="windows", exe_name="RetroDefenders.exe"):
    """Zips pour une release GitHub (< 2 Gio chacun) : le jeu, et (une fois, commun aux deux systèmes) le pack de
    sprites 4K facultatif. Linux : l'exécutable garde son droit d'exécution dans le zip."""
    import zipfile
    rel = BUILD / "release"
    rel.mkdir(exist_ok=True)
    v = version()
    game_zip = rel / f"RetroDefenders-{v}-{kind}.zip"
    hd_zip = rel / f"RetroDefenders-{v}-pack-4K.zip"
    # in English: the release page and its downloads are in English (EX-307)
    nl = "\r\n" if kind == "windows" else "\n"
    run = ("run RetroDefenders.exe" if kind == "windows"
           else "run ./RetroDefenders.x86_64 (or double-click it; chmod +x it if your unzip tool dropped the permission);"
           " ./add-to-menu.sh puts it in your application menu with its icon")
    readme = nl.join(["Retro Defenders " + v, "", f"Unzip into a folder, then {run}. Keep the data folder next to the game.",
                      "4K screen: also unzip the 4K pack into the same folder (it adds data/characters and data/monsters).",
                      "Updates install from the game itself (Options > Version).", "",
                      "https://github.com/BigFatDeuce/retro-defenders-game", ""])
    game_zip.unlink(missing_ok=True)
    with zipfile.ZipFile(game_zip, "w", zipfile.ZIP_DEFLATED, compresslevel=6) as zf:
        zf.writestr("RetroDefenders/README.txt", readme)
        if kind == "linux":
            # the game's icon and a script that adds it to the desktop's application menu (EX-427)
            zf.write(ROOT / "game" / "assets" / "brand" / "icon.png", "RetroDefenders/RetroDefenders.png")
            info = zipfile.ZipInfo("RetroDefenders/add-to-menu.sh")
            info.external_attr = (0o100755 << 16)
            info.create_system = 3
            zf.writestr(info, LINUX_MENU_SCRIPT)
        for f in sorted(out.rglob("*")):
            if not f.is_file():
                continue
            rp = f.relative_to(out)
            if rp.parts[0] == "data" and rp.parts[1] in HD_ONLY:
                continue
            # the pages are already compressed: stored as they are
            info = zipfile.ZipInfo.from_file(f, "RetroDefenders/" + rp.as_posix())
            info.compress_type = zipfile.ZIP_STORED if f.suffix == ".rdz" else zipfile.ZIP_DEFLATED
            if rp.name == exe_name and kind == "linux":
                info.external_attr = (0o100755 << 16)  # -rwxr-xr-x
                info.create_system = 3  # Unix: the mode above is read
            with f.open("rb") as src, zf.open(info, "w", force_zip64=True) as dst:
                shutil.copyfileobj(src, dst, 1 << 20)
    if hd_zip.exists() and kind != "windows":
        print(f"  {game_zip.name} : {game_zip.stat().st_size / 1e9:.2f} Go", flush=True)
        return
    hd_zip.unlink(missing_ok=True)
    with zipfile.ZipFile(hd_zip, "w", zipfile.ZIP_STORED) as zf:
        for d in HD_ONLY:
            for f in sorted((out / "data" / d).rglob("*.rdz")):
                zf.write(f, "RetroDefenders/" + f.relative_to(out).as_posix())
    for z in (game_zip, hd_zip):
        n = z.stat().st_size
        print(f"  {z.name} : {n / 1e9:.2f} Go {'(OK pour GitHub)' if n < GITHUB_MAX else '— TROP GROS pour GitHub (2 Gio)'}", flush=True)


def export_lite(preset, rel_out):
    out = BUILD / rel_out
    out.parent.mkdir(parents=True, exist_ok=True)
    if out.exists():
        out.unlink()  # a file left by a failed export must not pass for a success
    # Android: signed with Godot's debug key (an APK to install directly). A store release needs the author's own
    # release key, set in Godot's editor settings; --release asks for it.
    mode = "--export-debug" if preset == "Android" and "--release" not in sys.argv else "--export-release"
    code = run_godot(["--headless", "--path", ".", mode, preset, str(out)], LITE, BUILD / f"export_{preset.lower()}.log")
    ok = out.exists() and code == 0
    print(f"{preset} : {'OK' if ok else 'ÉCHEC'} (code {code})" + (f", {size_of(out.parent) / 1e6:.0f} Mo dans {out.parent}" if ok else f" — voir {BUILD / ('export_' + preset.lower() + '.log')}"), flush=True)
    return ok


# Cloudflare Pages (EX-263, D95) refuses any file over 25 MiB: the engine (.wasm) and the game's data (.pck) are cut
# into parts, and a small script put before the engine's loader answers its fetch() of the whole file with a stream
# of the parts, read in order with a few downloads ahead. Godot sees one file, of the size it expects (progress bar
# included); the game itself is unchanged. tools/build/serve_web.py serves the cut build the same way.
PART_SIZE = 24 * 1024 * 1024
SPLIT_SHIM = """<script>
// Retro Defenders: big files are published in parts under 25 MiB (Cloudflare Pages); fetch() puts them back together.
(function () {
\tconst SPLIT = %s;
\tconst AHEAD = 3;
\tconst nativeFetch = window.fetch.bind(window);
\twindow.fetch = function (input, init) {
\t\tconst url = typeof input === 'string' ? input : (input && input.url) || String(input);
\t\tconst clean = url.split('#')[0].split('?')[0];
\t\tconst entry = SPLIT[clean.substring(clean.lastIndexOf('/') + 1)];
\t\tif (!entry) {
\t\t\treturn nativeFetch(input, init);
\t\t}
\t\tconst base = clean.substring(0, clean.lastIndexOf('/') + 1);
\t\tconst pending = [];
\t\tlet next = 0;
\t\tconst ask = () => {
\t\t\twhile (next < entry.parts.length && pending.length < AHEAD) {
\t\t\t\tpending.push(nativeFetch(base + entry.parts[next++], init).then((r) => {
\t\t\t\t\tif (!r.ok) throw new Error('part ' + r.url + ': HTTP ' + r.status);
\t\t\t\t\treturn r;
\t\t\t\t}));
\t\t\t}
\t\t};
\t\tconst body = new ReadableStream({
\t\t\tasync pull(ctl) {
\t\t\t\task();
\t\t\t\tif (pending.length === 0) { ctl.close(); return; }
\t\t\t\ttry {
\t\t\t\t\tconst r = await pending.shift();
\t\t\t\t\task();
\t\t\t\t\tconst reader = r.body.getReader();
\t\t\t\t\tfor (;;) {
\t\t\t\t\t\tconst { done, value } = await reader.read();
\t\t\t\t\t\tif (done) break;
\t\t\t\t\t\tctl.enqueue(value);
\t\t\t\t\t}
\t\t\t\t} catch (e) {
\t\t\t\t\tctl.error(e);
\t\t\t\t}
\t\t\t},
\t\t});
\t\treturn Promise.resolve(new Response(body, { status: 200, headers: { 'Content-Type': entry.type, 'Content-Length': String(entry.size) } }));
\t};
})();
</script>
"""


RES_SHIM = """<script>
// Retro Defenders: the game is drawn at the chosen resolution, 720p or 1080p (1080p by default), and stretched to the
// window (EX-283, D103). The engine sizes its canvas as the window times the pixel density it reads
// (canvas_resize_policy 2): that density is capped here so the canvas is never taller than the choice, nor sharper
// than the screen. The game calls rdSetResolution() when the player changes it in the options; the engine follows on
// its next frame.
(function () {
	const KEY = 'rd_resolution';
	let res = 1080;
	try { const v = parseInt(localStorage.getItem(KEY), 10); if (v === 720 || v === 1080) res = v; } catch (e) {}
	const own = Object.getOwnPropertyDescriptor(window, 'devicePixelRatio') || Object.getOwnPropertyDescriptor(Window.prototype, 'devicePixelRatio');
	if (!own || !own.get) return;
	const real = () => own.get.call(window) || 1;
	try {
		Object.defineProperty(window, 'devicePixelRatio', {
			configurable: true,
			get: () => Math.min(real(), res / Math.max(1, window.innerHeight)),
		});
	} catch (e) { return; }
	window.rdSetResolution = function (v) {
		if (v !== 720 && v !== 1080) return;
		res = v;
		try { localStorage.setItem(KEY, String(v)); } catch (e) {}
	};
})();
</script>
"""


def split_web(out_dir: Path) -> None:
    """Cuts the files over PART_SIZE into parts and adds the fetch() shim to index.html (EX-263)."""
    html = out_dir / "index.html"
    split = {}
    for f in sorted(out_dir.iterdir()):
        if f.is_file() and f.stat().st_size > PART_SIZE and f.suffix in (".pck", ".wasm"):
            parts = []
            with f.open("rb") as src:
                while True:
                    chunk = src.read(PART_SIZE)
                    if not chunk:
                        break
                    name = f"{f.name}.part{len(parts):03d}"
                    (out_dir / name).write_bytes(chunk)
                    parts.append(name)
            split[f.name] = {"size": f.stat().st_size, "parts": parts,
                             "type": "application/wasm" if f.suffix == ".wasm" else "application/octet-stream"}
            f.unlink()
            print(f"  {f.name} : {split[f.name]['size'] / 1e6:.0f} Mo en {len(parts)} morceaux", flush=True)
    if split:
        text = html.read_text(encoding="utf-8")
        shim = SPLIT_SHIM % json.dumps(split)
        tag = '<script src="index.js"></script>'
        assert tag in text, "index.html : chargeur index.js introuvable"
        html.write_text(text.replace(tag, shim + "\t\t" + tag, 1), encoding="utf-8")
    text = html.read_text(encoding="utf-8")
    if "rdSetResolution" not in text:  # the resolution of the browser version (EX-283)
        tag = '<script src="index.js"></script>'
        assert tag in text, "index.html : chargeur index.js introuvable"
        html.write_text(text.replace(tag, RES_SHIM + "		" + tag, 1), encoding="utf-8")
    # Cloudflare Pages: no cache for the page, long cache for the parts (their names change with the build's content)
    (out_dir / "_headers").write_text("/index.html\n  Cache-Control: no-cache\n/\n  Cache-Control: no-cache\n"
                                      "/*.part*\n  Content-Type: application/octet-stream\n", encoding="utf-8")
    big = [f.name for f in out_dir.iterdir() if f.is_file() and f.stat().st_size > 25 * 1024 * 1024]
    print("  aucun fichier au-dessus de 25 Mio" if not big else f"  TROP GROS : {big}", flush=True)


def main():
    what = sys.argv[1] if len(sys.argv) > 1 else "all"
    BUILD.mkdir(exist_ok=True)
    if what == "split":  # an existing build/web cut for Cloudflare Pages without exporting again
        split_web(BUILD / "web")
        return
    if what == "deploy":  # build/web published on Cloudflare (Worker of static files, D95)
        big = [p.name for p in (BUILD / "web").iterdir() if p.is_file() and p.stat().st_size > 25 * 1024 * 1024]
        if big:
            sys.exit("trop gros pour Cloudflare (25 Mio) : " + ", ".join(big) + " — lancer d'abord « split »")
        npx = shutil.which("npx") or "npx"
        sys.exit(subprocess.run([npx, "--yes", "wrangler@4", "deploy", "-c",
                                 str(ROOT / "tools" / "build" / "cloudflare" / "wrangler.jsonc")]).returncode)
    if what in ("windows", "all"):
        export_windows()
    if what in ("linux", "all"):
        export_desktop("linux")
    if what in ("lite", "all") or (what in ("web", "android") and not (LITE / ".godot" / "imported").exists()) or "--refresh" in sys.argv:
        make_lite()
    elif what in ("web", "android"):
        # code and data always follow the working project
        for d in ("src", "data", "scenes", "i18n"):
            shutil.rmtree(LITE / d, ignore_errors=True)
            shutil.copytree(GAME / d, LITE / d)
        lite_project()
        lite_music()
        run_godot(["--headless", "--path", ".", "--import"], LITE, BUILD / "lite_import_update.log")
    if what in ("web", "all"):
        # the loading screen (a Tofu chased by a Bouftou, EX-346), rebuilt from the game's sprites
        subprocess.run([sys.executable, str(ROOT / "tools" / "build" / "loading_tofu.py")], check=True)
        if (GAME / "assets" / "web").exists():
            shutil.copytree(GAME / "assets" / "web", LITE / "assets" / "web", dirs_exist_ok=True)
        for old in (BUILD / "web").glob("*.part*") if (BUILD / "web").exists() else []:
            old.unlink()
        if export_lite("Web", "web/index.html"):
            split_web(BUILD / "web")
    if what in ("android", "all"):
        export_lite("Android", "android/RetroDefenders.apk")


if __name__ == "__main__":
    main()
