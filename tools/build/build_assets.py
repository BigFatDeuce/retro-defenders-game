"""Generate Retro Defenders game assets from the Dofus Retro client.

Usage:
  python build_assets.py <step> [--only ids] [--workers N]
Steps: preview_outfits | characters | monsters | fx | icons | decor | audio | all

Inputs: game/data/*.json + extract/lang/json (decoded client data).
Outputs: game/assets/gen/** (atlases + JSON), audit/previews/*.png
"""
from __future__ import annotations

import argparse
import json
import math

import numpy as np
import os
import subprocess
import sys
from concurrent.futures import ProcessPoolExecutor
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / "tools" / "swf"))
sys.path.insert(0, str(ROOT / "tools" / "build"))

import swf as S  # noqa: E402
import render as R  # noqa: E402
from atlas import AtlasBuilder, trim  # noqa: E402
from avm1 import ASObject  # noqa: E402

sys.path.insert(0, str(ROOT / "tools"))
from local_paths import CLIENT, music_source  # noqa: E402  (D137)
CLIPS = CLIENT / "clips"
DATA = ROOT / "game" / "data"
LANG = ROOT / "extract" / "lang" / "json"
GEN = ROOT / "game" / "assets" / "gen"
PREV = ROOT / "audit" / "previews"

CHAR_SCALE = 2.4  # on-screen scale at the 2560x1440 reference layout (DESIGN_DECISIONS D13)
TEX_DENSITY = 1.5  # textures are baked for 3840x2160 (4K); the game draws them at 1/TEX_DENSITY (D17)
RENDER_SCALE = CHAR_SCALE * TEX_DENSITY
# Characters, monsters and spell effects are drawn 30 % larger than the scenery (player request: they
# read better at the battlefield's scale). They are re-rasterised at that size from the vectors, so they
# stay one texel per pixel; the decor keeps the client's proportions (CHAR_SCALE).
SPRITE_SIZE = 1.3
SPRITE_SCALE = CHAR_SCALE * SPRITE_SIZE
# Characters and monsters are baked twice, like Flash which draws its vectors at the screen's resolution:
#   1.0 -> one texel per screen pixel on 2560x1440 (and 1080p/720p, slight minification), dir "<kind>_1x"
#   1.5 -> 4K screens, dir "<kind>". The game picks the set matching the window when a map loads.
SPRITE_DENSITIES = {1.0: "_1x", 1.5: ""}
# The remastered client runs at 60 fps (preloader.swf header; DofusPreLoader sets _global.TRIPLEFRAMERATE):
# its sprites and spell clips were re-authored with tripled frames, one rendered image = one 60 Hz tick.
FPS = 60.0
CHAR_SUPERSAMPLE = 4  # characters and monsters: 4x4 supersampling (see render_anim)
FX_MAX_FRAMES = 180  # 3 s: longest spell clips (Bulle removes itself at frame 133)
ACC_FILES = ["a1", "a2", "a3", "a4", "a5", "a6", "a7", "a8", "a9", "accessories_autres"]
SLOTS = {"weapon": 0, "hat": 1, "cape": 2, "pet": 3, "shield": 4}
CHAR_ANIMS = ["static", "bonus", "hit"]  # + the cast animation of every spell the class uses (spell_catalog.json)
FX_DISTANCES = [170, 260, 380, 540, 760]  # 380 is also the probe distance  # layout px; variants for clips that compute their own geometry
FX_ANGLES = [-90, -60, -30, 0, 30, 60, 90]  # degrees, right half-plane (the game mirrors for targets on the left)


def used_spell_ids(class_key=None):
    """Dofus spell ids referenced by the towers (classes.json -> spells.json 'dofus')."""
    classes = jload(DATA / "classes.json")
    spells = jload(DATA / "spells.json")["spells"]
    out = {}
    for key, c in classes.items():
        if key.startswith("_") or (class_key and key != class_key):
            continue
        levels = list(c["levels"]) + [lv for b in ("A", "B") for lv in c["branches"][b]["levels"]]
        for lv in levels:
            for sk in [lv["attack"]] + lv.get("spells", []):
                sp = spells.get(sk, {})
                if sp.get("dofus"):
                    out.setdefault(key, set()).add(int(sp["dofus"]))
    mons = jload(DATA / "monsters.json")
    extra = set()
    for m in mons["monsters"].values():
        extra |= {int(ab["dofus_spell"]) for ab in m.get("abilities", []) if ab.get("dofus_spell")}
    extra |= {int(sm["dofus_spell"]) for sm in mons["summons"].values() if sm.get("dofus_spell")}
    extra.add(157)
    if (DATA / "heroes.json").exists():
        for h in jload(DATA / "heroes.json")["heroes"].values():
            extra |= {int(sp["dofus_spell"]) for sp in h.get("spells", []) if sp.get("dofus_spell")}
    if not class_key:
        out["_extra"] = extra
    return out


def class_cast_anims(class_key):
    cat = jload(DATA / "spell_catalog.json")["spells"]
    anims = set()
    for sid in used_spell_ids(class_key).get(class_key, set()):
        e = cat.get(str(sid), {})
        a = e.get("cast", {}).get("anim")
        if a and e["cast"].get("exists"):
            anims.add(a)
    return sorted(anims, key=lambda a: (not a[4:].isdigit(), int(a[4:]) if a[4:].isdigit() else 0, a))

_weapon_anims = None


def weapon_anim(symbol):
    """Melee animation of a weapon accessory, from the item's 'an' field (items_fr)."""
    global _weapon_anims
    if not symbol:
        return None
    if _weapon_anims is None:
        _weapon_anims = {}
        for it in jload(LANG / "items.json")["I"]["u"].values():
            if it.get("an"):
                _weapon_anims.setdefault(f"{it['t']}_{it['g']}", it["an"])
    an = _weapon_anims.get(symbol)
    return f"anim{an}" if an else None

_swf_cache: dict = {}


def jload(p):
    return json.loads(Path(p).read_text(encoding="utf-8"))


def get_swf(path):
    path = str(path)
    if path not in _swf_cache:
        _swf_cache[path] = S.SWF(path)
    return _swf_cache[path]


def sprite_library(gfx):
    lib = R.Library()
    lib.add(get_swf(CLIPS / "sprites" / f"{gfx}.swf"))
    for a in ACC_FILES:
        lib.add(get_swf(CLIPS / "sprites" / "accessories" / f"{a}.swf"))
    return lib


# ------------------------------------------------------------------ appearance
def outfit_appearance(class_def, outfit, palettes, sex=0):
    classes = jload(LANG / "classes.json")["G"]
    base = classes[str(class_def["class_id"])][f"p{sex}"]
    colors = {1: base["c1"], 2: base["c2"], 3: base["c3"]}
    pal = palettes.get(outfit.get("palette") or "", {})
    for zone, val in pal.items():
        if zone.isdigit():
            colors[int(zone)] = int(val, 16)
    for zone, val in (outfit.get("colors") or {}).items():
        if val is not None:
            colors[int(zone)] = int(val, 16) if isinstance(val, str) else val
    acc = {}
    for k, slot in SLOTS.items():
        if outfit.get(k):
            acc[slot] = outfit[k]
    return R.Appearance(colors=colors, accessories=acc)


def render_anim(lib, symbol, app, scale, max_frames=240, params=None, canvas=(900, 900), origin=(450, 640), supersample=1):
    if params:
        orig = R.Player.__init__

        def init(self, *a, **k):
            orig(self, *a, **k)
            self.root_params = params
        R.Player.__init__ = init
    try:
        if supersample <= 1:
            return R.render_symbol(lib, symbol, app, scale=scale, canvas_size=canvas, origin=origin,
                                   max_frames=max_frames, supersample=1)
        # Supersampling: analytic AA alone anti-aliases each shape separately, so the transparent
        # background bleeds into the seams between adjacent shapes (dark fringes around every body part
        # of a character). Pass 1 measures where the animation draws, pass 2 renders that area only at
        # supersample x supersample and box-filters it down (playback is deterministic: seeded random).
        # a tall or wide creature (bosses: the Scarafeuille, the Abraknyde…) can reach the canvas edge and was
        # cut there (EX-322): the canvas grows around the origin until no frame touches an edge
        for _grow in range(4):
            probe = R.render_symbol(lib, symbol, app, scale=scale, canvas_size=canvas, origin=origin,
                                    max_frames=max_frames, supersample=1)
            x0, y0, x1, y1 = canvas[0], canvas[1], 0, 0
            for f in probe.frames:
                a = f[:, :, 3]
                rows, cols = np.where(a.max(axis=1) > 0)[0], np.where(a.max(axis=0) > 0)[0]
                if len(rows):
                    y0, y1 = min(y0, rows[0]), max(y1, rows[-1])
                    x0, x1 = min(x0, cols[0]), max(x1, cols[-1])
            if x1 < x0:
                return probe
            if x0 > 0 and y0 > 0 and x1 < canvas[0] - 1 and y1 < canvas[1] - 1:
                break
            gx = canvas[0] // 2 if (x0 == 0 or x1 >= canvas[0] - 1) else 0
            gy = canvas[1] // 2 if (y0 == 0 or y1 >= canvas[1] - 1) else 0
            canvas = (canvas[0] + 2 * gx, canvas[1] + 2 * gy)
            origin = (origin[0] + gx, origin[1] + gy)
            print(f"  {symbol} : toile agrandie à {canvas[0]}x{canvas[1]} (le dessin touchait un bord)", flush=True)
        pad = 6
        x0, y0 = int(max(0, x0 - pad)), int(max(0, y0 - pad))
        x1, y1 = int(min(canvas[0], x1 + pad + 1)), int(min(canvas[1], y1 + pad + 1))
        ra = R.render_symbol(lib, symbol, app, scale=scale, canvas_size=(x1 - x0, y1 - y0),
                             origin=(origin[0] - x0, origin[1] - y0), max_frames=len(probe.frames),
                             supersample=supersample)
        if len(ra.frames) != len(probe.frames):  # stay on the measured timeline
            return probe
        return ra
    finally:
        if params:
            R.Player.__init__ = orig


# ------------------------------------------------------------------ jobs
def job_character(args):
    class_key, outfit_id, density = args if len(args) == 3 else (*args, TEX_DENSITY)
    out_dir = GEN / ("characters" + SPRITE_DENSITIES[density])
    scale = SPRITE_SCALE * density
    canvas = int(1300 * SPRITE_SIZE * density / TEX_DENSITY)
    classes = jload(DATA / "classes.json")
    outfits = jload(DATA / "outfits.json")
    cdef = classes[class_key]
    outfit = outfits["outfits"][outfit_id]
    app = outfit_appearance(cdef, outfit, outfits["element_palettes"])
    app.hidden = set(cdef.get("render_hide", []))
    lib = sprite_library(cdef["gfx"])
    swf_obj = lib.swfs[0]
    ab = AtlasBuilder(outfit_id, out_dir, scale, FPS, density=density)
    wanim = weapon_anim(outfit.get("weapon"))
    anims = CHAR_ANIMS + class_cast_anims(class_key) + ([wanim] if wanim else [])
    anims = list(dict.fromkeys(anims))
    for anim in anims:
        for d in ("R", "L"):
            sym = anim + d
            if sym not in swf_obj.exports:
                continue
            ra = render_anim(lib, sym, app, scale, canvas=(canvas, canvas),
                             origin=(canvas // 2, int(canvas * 0.73)), supersample=CHAR_SUPERSAMPLE)
            loop = anim == "static"
            ab.add_anim(f"{anim}_{d}", ra.frames, ra.origin, ra.events, loop)
    meta = ab.save()
    meta["weapon_anim"] = wanim
    meta["set"] = outfit.get("set")
    (out_dir / f"{outfit_id}.json").write_text(json.dumps(meta, ensure_ascii=False, separators=(",", ":")),
                                               encoding="utf-8")
    return f"{outfit_id} x{density}"


def job_preview(args):
    class_key, outfit_id, anim = args
    classes = jload(DATA / "classes.json")
    outfits = jload(DATA / "outfits.json")
    cdef = classes[class_key]
    app = outfit_appearance(cdef, outfits["outfits"][outfit_id], outfits["element_palettes"])
    lib = sprite_library(cdef["gfx"])
    ra = render_anim(lib, anim, app, RENDER_SCALE, max_frames=40, canvas=(1300, 1300), origin=(650, 950))
    fr, org, _ = R.crop_frames(ra.frames, ra.origin)
    k = min(len(fr) - 1, int(len(fr) * 0.55))
    missing = [e[2] for e in ra.events if e[1] == "missing_accessory"]
    return outfit_id, fr[0], fr[k], missing


def class_outfits():
    classes = jload(DATA / "classes.json")
    out = []
    for key, c in classes.items():
        if key.startswith("_"):
            continue
        ids = [lv["outfit"] for lv in c["levels"]]
        for b in ("A", "B"):
            ids += [lv["outfit"] for lv in c["branches"][b]["levels"]]
        out += [(key, o) for o in ids]
    return out


PORTRAIT_DENSITY = 3.0  # menu portraits (preparation screen, tower panel) are shown up to 3x the battlefield size


def job_portrait(args):
    """One still of an outfit (static_R) rendered from the vectors at 3x density: the preparation screen
    and the tower panel show characters large, an upscaled battlefield atlas looked pixelated (EX-123)."""
    class_key, outfit_id = args
    from PIL import Image
    classes = jload(DATA / "classes.json")
    outfits = jload(DATA / "outfits.json")
    cdef = classes[class_key]
    app = outfit_appearance(cdef, outfits["outfits"][outfit_id], outfits["element_palettes"])
    app.hidden = set(cdef.get("render_hide", []))
    lib = sprite_library(cdef["gfx"])
    canvas = int(1300 * SPRITE_SIZE * PORTRAIT_DENSITY / TEX_DENSITY)
    ra = render_anim(lib, "staticR", app, SPRITE_SCALE * PORTRAIT_DENSITY, max_frames=1, canvas=(canvas, canvas),
                     origin=(canvas // 2, int(canvas * 0.73)), supersample=CHAR_SUPERSAMPLE)
    fr, org, _ = R.crop_frames(ra.frames[:1], ra.origin, pad=2)
    out = GEN / "portraits" / f"{outfit_id}.png"
    out.parent.mkdir(parents=True, exist_ok=True)
    Image.fromarray(fr[0], "RGBA").save(out, optimize=True)
    out.with_suffix(".json").write_text(json.dumps({"o": [float(org[0]), float(org[1])], "density": PORTRAIT_DENSITY}))
    return outfit_id


def step_portraits(workers, only):
    jobs = [j for j in class_outfits() if not only or j[0] in only or j[1] in only]
    with ProcessPoolExecutor(workers) as ex:
        for o in ex.map(job_portrait, jobs):
            print("portrait", o, flush=True)


def step_preview_outfits(workers, only):
    from PIL import Image, ImageDraw, ImageFont
    jobs = [(k, o, "staticR") for k, o in class_outfits() if not only or k in only or o in only]
    all_outfits = jload(DATA / "outfits.json")["outfits"]
    for k, o in class_outfits():
        wa = weapon_anim(all_outfits[o].get("weapon"))
        if wa and (not only or k in only):
            jobs.append((k, o, wa + "R"))
    with ProcessPoolExecutor(workers) as ex:
        res = list(ex.map(job_preview, jobs))
    outfits = jload(DATA / "outfits.json")["outfits"]
    f = ImageFont.truetype("C:/Windows/Fonts/segoeui.ttf", 13)
    order = ["_0", "_1", "_2", "_3A", "_4A", "_3B", "_4B"]
    stat = {o: (a, b, m) for (o, a, b, m), j in zip(res, jobs) if j[2] == "staticR"}
    att = {o: b for (o, a, b, m), j in zip(res, jobs) if j[2] != "staticR"}
    keys = sorted({o.rsplit("_", 1)[0] for o in stat}, key=lambda x: x)
    cw, ch = 200, 250
    im = Image.new("RGB", (120 + cw * len(order), ch * len(keys)), (48, 52, 58))
    d = ImageDraw.Draw(im)
    for r, k in enumerate(keys):
        d.text((8, r * ch + 8), k, fill=(240, 220, 160), font=f)
        for c, suf in enumerate(order):
            oid = k + suf
            if oid not in stat:
                continue
            a, b, miss = stat[oid]
            t = Image.fromarray(a, "RGBA")
            t.thumbnail((cw - 20, ch - 50))
            x = 120 + c * cw
            im.paste(t, (x + (cw - t.width) // 2, r * ch + ch - 38 - t.height), t)
            label = f"{oid}  {(outfits[oid].get('set') or 'base')[:30]}"
            d.text((x + 4, r * ch + ch - 36), label, fill=(230, 230, 230), font=f)
            if miss:
                d.text((x + 4, r * ch + ch - 20), "MANQUANT " + ",".join(miss), fill=(255, 90, 90), font=f)
            if oid in att:
                t2 = Image.fromarray(att[oid], "RGBA")
                t2.thumbnail((80, 90))
                im.paste(t2, (x + cw - 82, r * ch + 4), t2)
    PREV.mkdir(parents=True, exist_ok=True)
    out = PREV / ("outfits.png" if not only else f"outfits_{'_'.join(only)}.png")
    im.save(out)
    print("preview:", out)


def step_characters(workers, only):
    first = ["cra", "feca", "osamodas", "enutrof"]  # prototype classes first
    jobs = [(k, o, d) for k, o in class_outfits() if not only or k in only or o in only for d in SPRITE_DENSITIES]
    jobs = [j for j in jobs if not (GEN / ("characters" + SPRITE_DENSITIES[j[2]]) / f"{j[1]}.json").exists()]
    jobs.sort(key=lambda j: (j[0] not in first, first.index(j[0]) if j[0] in first else 0))
    with ProcessPoolExecutor(workers) as ex:
        for oid in ex.map(job_character, jobs):
            print("character", oid, flush=True)


# ------------------------------------------------------------------ monsters
MON_ANIMS = [("walk", "R"), ("walk", "L"), ("static", "R"), ("hit", "R"), ("die", "R"), ("anim0", "R"), ("anim0", "L")]


def job_monster(args):
    gfx, colors, mult, density, src = args
    scale = SPRITE_SCALE * density * mult
    lib = R.Library()
    # "gfx_src": several creatures share one client sprite under different colours (the demons of
    # Qu'Tan): each gets its own atlas number ("gfx") drawn from the same sprite
    lib.add(get_swf(CLIPS / "sprites" / f"{src}.swf"))
    swf_obj = lib.swfs[0]
    app = R.Appearance(colors={int(k): v for k, v in (colors or {}).items()})
    # a creature drawn larger in the game (boss scale, heroes) is rasterised at that size: the atlas
    # declares the extra density so its on-screen size is unchanged, only sharper (EX-196)
    ab = AtlasBuilder(f"m{gfx}", GEN / ("monsters" + SPRITE_DENSITIES[density]), scale, FPS, density=density * mult)
    canvas = (int(1600 * SPRITE_SIZE * density * mult / TEX_DENSITY), int(1400 * SPRITE_SIZE * density * mult / TEX_DENSITY))
    for anim, d in MON_ANIMS:
        sym = anim + d
        if sym not in swf_obj.exports:
            alt = [s for s in swf_obj.exports if s.startswith(anim) and s.endswith(d)]
            if not alt:
                continue
            sym = alt[0]
        ra = render_anim(lib, sym, app, scale, max_frames=240, canvas=canvas,
                         origin=(canvas[0] // 2, int(canvas[1] * 0.714)), supersample=CHAR_SUPERSAMPLE)
        ab.add_anim(f"{anim}_{d}", ra.frames, ra.origin, ra.events, anim in ("walk", "static"))
    ab.save()
    return f"m{gfx} x{density}"


LOADING_RUNNERS = (1558, 1566)  # the Tofu and the Bouftou of the loading screen (EX-346, EX-354)
LOADING_DENSITY = 4.0  # drawn up to x2.4 on a 2560-wide layout, x1.5 more on a 4K screen: never enlarged


def job_loading(gfx):
    """The run (walk_R) of a loading-screen runner, at a density above any size it is shown at (EX-354)."""
    density = LOADING_DENSITY
    scale = SPRITE_SCALE * density
    lib = R.Library()
    lib.add(get_swf(CLIPS / "sprites" / f"{gfx}.swf"))
    ab = AtlasBuilder(f"m{gfx}", GEN / "loading", scale, FPS, density=density)
    canvas = (int(1600 * SPRITE_SIZE * density / TEX_DENSITY), int(1400 * SPRITE_SIZE * density / TEX_DENSITY))
    ra = render_anim(lib, "walkR", R.Appearance(colors={}), scale, max_frames=240, canvas=canvas,
                     origin=(canvas[0] // 2, int(canvas[1] * 0.714)), supersample=CHAR_SUPERSAMPLE)
    ab.add_anim("walk_R", ra.frames, ra.origin, ra.events, True)
    ab.save()
    return f"m{gfx} x{density} {len(ra.frames)} images"


def step_loading(workers, only):
    (GEN / "loading").mkdir(parents=True, exist_ok=True)
    with ProcessPoolExecutor(workers) as ex:
        for g in ex.map(job_loading, LOADING_RUNNERS):
            print("loading", g, flush=True)


def step_monsters(workers, only):
    mons = jload(DATA / "monsters.json")
    seen = {}

    def want(d, shown):
        """Keeps the largest on-screen scale among every creature using this gfx (capped at 2)."""
        mult = min(2.0, max(float(d.get("render_scale", 1.0)), shown))
        mult = round(mult * 20) / 20 if mult > 1.05 else 1.0
        prev = seen.get(d["gfx"])
        if prev is None or mult > prev[2]:
            seen[d["gfx"]] = (d["gfx"], d.get("colors") or (prev[1] if prev else None), mult, d.get("gfx_src", d["gfx"]))

    for mid, m in mons["monsters"].items():
        if only and mid not in only and str(m["gfx"]) not in only:
            continue
        want(m, float(m.get("scale", 1.0)))
    for s in mons.get("summons", {}).values():
        if not only or s["id"] in only:
            want(s, float(s.get("scale", 1.0)))
    heroes_p = DATA / "heroes.json"
    for hid, h in (jload(heroes_p)["heroes"].items() if heroes_p.exists() else []):  # heroes (EX-159)
        if not only or hid in only or str(h["gfx"]) in only:
            want(h, float(h.get("scale", 1.3)) * 1.3)  # hero.gd draws heroes 1.3x their scale (HERO_SCALE)
    for cid, s in mons.get("critters", {}).items():  # ambient creatures (EX-107)
        if not only or cid in only or str(s["gfx"]) in only:
            want(s, float(s.get("scale", 1.0)))
    print("échelles de rendu :", {g: v[2] for g, v in seen.items() if v[2] > 1.0}, flush=True)
    jobs = [(v[0], v[1], v[2], d, v[3]) for v in seen.values() for d in SPRITE_DENSITIES]
    with ProcessPoolExecutor(workers) as ex:
        for g in ex.map(job_monster, jobs):
            print("monster", g, flush=True)


# ------------------------------------------------------------------ doubles (EX-256)
def double_outfits():
    """Outfits of the tower levels that summon a "double": the Double wears what its Sram wears."""
    classes = jload(DATA / "classes.json")
    out = []
    for key, c in classes.items():
        if key.startswith("_"):
            continue
        levels = list(c["levels"])
        for b in ("A", "B"):
            levels += c["branches"][b]["levels"]
        for lv in levels:
            sm = lv.get("summon", {})
            if "double" in (sm.get("creature"), sm.get("extra")):
                out.append((key, lv["outfit"]))
    return out


def job_double(args):
    """The class sprite dressed like the outfit (hat, cape, colours), with the animations of a creature that
    walks, fights and falls: atlas monsters*/double_<outfit>."""
    class_key, outfit_id, density = args
    classes = jload(DATA / "classes.json")
    outfits = jload(DATA / "outfits.json")
    cdef = classes[class_key]
    app = outfit_appearance(cdef, outfits["outfits"][outfit_id], outfits["element_palettes"])
    app.hidden = set(cdef.get("render_hide", []))
    lib = sprite_library(cdef["gfx"])
    swf_obj = lib.swfs[0]
    scale = SPRITE_SCALE * density
    ab = AtlasBuilder(f"double_{outfit_id}", GEN / ("monsters" + SPRITE_DENSITIES[density]), scale, FPS, density=density)
    canvas = (int(1600 * SPRITE_SIZE * density / TEX_DENSITY), int(1400 * SPRITE_SIZE * density / TEX_DENSITY))
    for anim, d in MON_ANIMS:
        sym = anim + d
        if sym not in swf_obj.exports:
            alt = [s for s in swf_obj.exports if s.startswith(anim) and s.endswith(d)]
            if not alt:
                continue
            sym = alt[0]
        ra = render_anim(lib, sym, app, scale, max_frames=240, canvas=canvas,
                         origin=(canvas[0] // 2, int(canvas[1] * 0.714)), supersample=CHAR_SUPERSAMPLE)
        ab.add_anim(f"{anim}_{d}", ra.frames, ra.origin, ra.events, anim in ("walk", "static"))
    ab.save()
    return f"double_{outfit_id} x{density}"


def step_doubles(workers, only):
    jobs = [(k, o, d) for k, o in double_outfits() if not only or k in only or o in only for d in SPRITE_DENSITIES]
    with ProcessPoolExecutor(workers) as ex:
        for g in ex.map(job_double, jobs):
            print("double", g, flush=True)


# ------------------------------------------------------------------ spell FX
def job_fx(args):
    key, fx = args
    # "sprite" + "symbol": an effect drawn inside a creature's clip (the Flamme's own flames, EX-385)
    path = CLIPS / "sprites" / f"{fx['sprite']}.swf" if "sprite" in fx else CLIPS / "spells" / f"{fx['swf']}.swf"
    s = get_swf(path)
    lib = R.Library()
    lib.add(s)
    scale = RENDER_SCALE * fx.get("scale", 1.0)
    mode = fx.get("mode", "point")
    level = float(fx.get("level", 5))

    def params(dx):
        return {"cellFrom": ASObject(x=0.0, y=0.0), "cellTo": ASObject(x=float(dx), y=0.0),
                "angle": 0.0, "level": level}

    sym = fx["symbol"] if "symbol" in fx else (s, 0)
    app = R.Appearance(colors={}) if "symbol" in fx else None
    ra = render_anim(lib, sym, app, scale, max_frames=fx.get("max_frames", 90), params=params(0),
                     canvas=(1800, 1500), origin=(900, 900))
    frames = ra.frames
    if fx.get("fire_ramp"):
        # pale shapes the client colours when it shows them: a fire ramp, red-orange edges to a yellow heart
        import numpy as np
        out = []
        for f in frames:
            g = f.astype(np.float32)
            lum = (g[:, :, :3].mean(axis=2) / 255.0)[:, :, None]
            t = np.clip((lum - 0.55) / 0.45, 0.0, 1.0)
            edge = np.array([235, 70, 15], np.float32)
            heart = np.array([255, 226, 110], np.float32)
            g[:, :, :3] = edge + (heart - edge) * t
            out.append(g.astype(np.uint8))
        frames = out
    while len(frames) > 1 and frames[-1][:, :, 3].max() == 0:
        frames = frames[:-1]
    impact = next((e[0] for e in ra.events if e[1] == "impact"), None)
    first = int(fx.get("first_frame", 0))  # a part of the clip only (e.g. its flames without the burst, EX-385)
    if first:
        frames = frames[first:]
        ra.events = [(e[0] - first,) + tuple(e[1:]) for e in ra.events if e[0] >= first]
    ab = AtlasBuilder(key, GEN / "fx", scale, fx.get("fps", FPS))
    if mode == "point":
        ab.add_anim("play", frames, ra.origin, ra.events, fx.get("loop", False))
    elif mode == "carried":
        cut = impact if impact else max(1, len(frames) // 3)
        ab.add_anim("travel", frames[:cut] or frames[:1], ra.origin, [], True)
        ab.add_anim("impact", frames[cut:] or frames[-1:], ra.origin,
                    [(e[0] - cut, e[1], e[2]) for e in ra.events if e[0] >= cut], False)
    elif mode in ("missile", "impact_only"):
        cut = impact if impact else 0
        ab.add_anim("impact", frames[cut:] or frames[-1:], ra.origin,
                    [(e[0] - cut, e[1], e[2]) for e in ra.events if e[0] >= cut], False)
        if mode == "missile":
            # Fly the clip over a known distance and grab the projectile mid-flight.
            dist = fx.get("dist", 360)
            rb = render_anim(lib, (s, 0), None, scale, max_frames=(impact or 20) + 2, params=params(dist / scale),
                             canvas=(int(dist * 1.6) + 400, 700), origin=(200, 400))
            k = max(1, int((impact or len(rb.frames)) * 0.5))
            f = rb.frames[min(k, len(rb.frames) - 1)]
            x0 = int(200 + dist * 0.2)
            x1 = int(200 + dist * 0.85)
            band = f[:, x0:x1]
            import numpy as np
            cols = np.where(band[:, :, 3].max(axis=0) > 8)[0]
            rows = np.where(band[:, :, 3].max(axis=1) > 8)[0]
            if len(cols):
                crop = band[rows[0]:rows[-1] + 1, cols[0]:cols[-1] + 1]
                # origin at the tip (rightmost point) so the missile hits with its head
                o = (float(crop.shape[1] - 1), float(crop.shape[0] / 2))
                ab.add_anim("travel", [crop], (0, 0), [], True)
                ab.anims["travel"]["refs"] = [(ab.anims["travel"]["refs"][0][0], o)]
    ab.save()
    return key


def step_fx(workers, only):
    fxs = jload(DATA / "fx.json")["fx"]
    jobs = [(k, v) for k, v in fxs.items() if not only or k in only]
    with ProcessPoolExecutor(workers) as ex:
        for k in ex.map(job_fx, jobs):
            print("fx", k, flush=True)


# ------------------------------------------------------------------ spell visuals from the catalogue
def _last_visible(frames):
    n = len(frames)
    while n > 1 and frames[n - 1][:, :, 3].max() == 0:
        n -= 1
    return n


# Observed in the clips: "move" is the projectile the client carries; "shoot" is attached where it lands
# (explosion of Flèche Explosive, dirt of Remblai, crows scattering for Corbeau, shovel planted for Lancer de Pelle).
PART_ROLES = {"shoot": "impact", "move": "flight", "duplicate": "segment", "effet": "impact"}


def client_parts(swf_obj):
    """Exported symbols that no script of the clip attaches itself: the client attaches them
    (shoot = departure on the caster, move = projectile in flight, duplicate = beam segment, effet = impact)."""
    blobs = []
    for c in [swf_obj.root] + list(swf_obj.characters.values()):  # root instances carry clip events too
        if isinstance(c, S.Sprite):
            for fr in c.frames:
                blobs += fr.actions
                for op in fr.ops:
                    if isinstance(op, S.PlaceOp) and op.clip_actions:
                        blobs += [x for _, x in op.clip_actions]
    strings = set()
    for blob in blobs:
        pool = []
        try:
            for _, op, args, _ in S.decode_actions(blob):
                if op == 0x88:
                    pool = S.parse_constant_pool(args)
                    strings.update(pool)
                elif op == 0x96:
                    strings.update(v for v in S.parse_push(args, pool) if isinstance(v, str))
        except (ValueError, IndexError):
            continue
    return [n for n in swf_obj.exports if n not in strings and not n.startswith("[")]


def _spellfx_render(args):
    """Render one variant of a spell clip. Frames are trimmed as they are captured (big canvases)."""
    swf_id, key, part, dist, ang, loop_max = args
    s = get_swf(CLIPS / "spells" / f"{swf_id}.swf")
    lib = R.Library()
    lib.add(s)
    # target vector in atlas px (layout px x density); the clip receives it in client px
    tx = dist * math.cos(math.radians(ang)) * TEX_DENSITY
    ty = dist * math.sin(math.radians(ang)) * TEX_DENSITY
    k = SPRITE_SCALE * TEX_DENSITY
    prm = {"cellFrom": ASObject(x=0.0, y=0.0), "cellTo": ASObject(x=tx / k, y=ty / k), "angle": float(ang),
           "level": 5.0}
    mx, my, mb = int(700 * SPRITE_SIZE), int(950 * SPRITE_SIZE), int(550 * SPRITE_SIZE)
    ox, oy = mx + int(max(0.0, -tx)), my + int(max(0.0, -ty))
    canvas = (ox + int(max(0.0, tx)) + mx, oy + int(max(0.0, ty)) + mb)
    orig = R.Player.__init__

    def init(self, *a, **kw):
        orig(self, *a, **kw)
        self.root_params = prm
    R.Player.__init__ = init
    try:
        ra = R.render_symbol(lib, (s, 0), None, scale=SPRITE_SCALE * TEX_DENSITY, canvas_size=canvas, origin=(ox, oy),
                             max_frames=loop_max, attach=part, frame_hook=lambda img, o: trim(img, o))
    finally:
        R.Player.__init__ = orig
    frames = ra.frames
    n = len(frames)
    while n > 1 and frames[n - 1][0].shape[:2] == (1, 1) and frames[n - 1][0].max() == 0:
        n -= 1
    ends = bool(n < len(frames) or (ra.ended_at is not None))
    ev = [e for e in ra.events if e[0] < n]
    info = {"frames": n, "impact_frame": next((e[0] for e in ev if e[1] == "impact"), None),
            "first_sound_frame": next((e[0] for e in ev if e[1] == "sound"), None), "ends": ends,
            "sounds": sorted({e[2] for e in ev if e[1] == "sound"}),
            "role": PART_ROLES.get(part or "", "play"), "empty": bool(n <= 1 and frames[0][0].max() == 0)}
    if dist:
        info["target"] = [round(tx / TEX_DENSITY, 1), round(ty / TEX_DENSITY, 1)]  # layout px
    return swf_id, key, frames[:n], ev, info


def _spellfx_jobs(swf_id, kind, reads_cells):
    """The variants a clip needs. Clips that read cellFrom/cellTo compute their own geometry (rise above
    the caster, jet toward the target, burst on it): they are baked for a grid of target directions and
    distances, never rotated afterwards (that would tilt their vertical parts)."""
    s = get_swf(CLIPS / "spells" / f"{swf_id}.swf")
    jobs = []
    root_has_content = any(isinstance(op, S.PlaceOp) for f in s.root.frames for op in f.ops)
    geometry = root_has_content and kind == "from_caster" and reads_cells
    if root_has_content:
        if geometry:
            jobs += [(swf_id, k, None, d, ang, FX_MAX_FRAMES) for k, d, ang in PROBES]
        else:
            jobs.append((swf_id, "play", None, 0, 0, FX_MAX_FRAMES))
    parts = client_parts(s)
    for part in parts:
        if part in PART_ROLES:
            jobs.append((swf_id, part, part, 0, 0, 120 if part == "move" else FX_MAX_FRAMES))
    return jobs, parts, geometry


PROBES = [("a0_d380", 380, 0), ("a90_d380", 380, 90)]
PROBE_DOWN = 8  # mask resolution: atlas px per cell
PROBE_DILATE = 2  # cells: tolerance for thin shapes (whips, lightning) and random jitter


def _probe_mask(frames, shift=(0.0, 0.0), rotate_about=None):
    """Alpha masks of every frame painted on a common canvas centred on the clip origin (atlas px / PROBE_DOWN).
    shift translates the content; rotate_about=(px, py) turns it by +90 deg (the 0 deg probe onto the 90 deg one)."""
    from PIL import Image
    size = 800
    out = []
    for img, o in frames:
        m = Image.new("L", (size, size), 0)
        if img.shape[0] > 1 and img[:, :, 3].max() > 16:
            a = Image.fromarray(img[:, :, 3]).point(lambda v: 255 if v > 16 else 0)
            a = a.resize((max(1, a.width // PROBE_DOWN), max(1, a.height // PROBE_DOWN)))
            x = size / 2 + (-o[0] + shift[0]) / PROBE_DOWN
            y = size / 2 + (-o[1] + shift[1]) / PROBE_DOWN
            m.paste(a, (int(x), int(y)), a)
            if rotate_about is not None:
                cx = size / 2 + rotate_about[0] / PROBE_DOWN
                cy = size / 2 + rotate_about[1] / PROBE_DOWN
                m = m.rotate(-90, center=(cx, cy))  # PIL turns counter-clockwise as displayed: -90 = clockwise = +90 deg (y down)
        arr = np.array(m) > 0
        for _ in range(PROBE_DILATE):
            d = arr.copy()
            d[1:] |= arr[:-1]
            d[:-1] |= arr[1:]
            d[:, 1:] |= arr[:, :-1]
            d[:, :-1] |= arr[:, 1:]
            arr = d
        out.append(arr)
    return out


def _iou(ma, mb):
    inter = union = 0
    for a, b in zip(ma, mb):
        inter += int(np.logical_and(a, b).sum())
        union += int(np.logical_or(a, b).sum())
    return inter / union if union else 1.0


def classify_geometry(fa, fb):
    """How a clip that reads cellFrom/cellTo depends on the target, from two probes (0 deg and 90 deg, 380 px):
    fixed (ignores it), target (moves with it), rotate (turns around a pivot above the caster) or grid."""
    k = TEX_DENSITY
    ta, tb = (380 * k, 0.0), (0.0, 380 * k)
    if len(fa) != len(fb):
        return {"mode": "grid", "score": 0.0}
    mb = _probe_mask(fb)
    scores = {"fixed": _iou(_probe_mask(fa), mb),
              "target": _iou(_probe_mask(fa, (tb[0] - ta[0], tb[1] - ta[1])), mb)}
    best_h, best_rot = 0.0, 0.0
    for h in range(0, 161, 10):  # pivot height above the caster's cell, layout px
        sc = _iou(_probe_mask(fa, rotate_about=(0.0, -h * k)), mb)
        if sc > best_rot:
            best_h, best_rot = float(h), sc
    scores["rotate"] = best_rot
    mode = max(scores, key=scores.get)
    if scores[mode] < 0.62:  # random parts (whip waves, lightning) keep real matches below 1
        mode = "grid"
    return {"mode": mode, "pivot": best_h, "scores": {m: round(v, 3) for m, v in scores.items()}}


def step_spellfx(workers, only):
    """Render every effect clip referenced by the catalogue for the spells the towers use; record timings."""
    cat_path = DATA / "spell_catalog.json"
    cat = jload(cat_path)
    used = used_spell_ids()
    wanted = set()
    for key, ids in used.items():
        if only and key not in only and key != "_extra":
            continue
        wanted |= {str(i) for i in ids}
    clips = {}
    for sid in wanted:
        v = cat["spells"].get(sid, {}).get("visual", {})
        if v.get("swf"):
            clips[v["swf"]] = (v["swf"], v["kind"], bool(v.get("clip_reads_cells")))
    jobs, results, geometric = [], {}, set()
    for swf_id, kind, reads in clips.values():
        j, parts, geo = _spellfx_jobs(swf_id, kind, reads)
        jobs += j
        results[swf_id] = {"_parts": parts}
        if geo:
            geometric.add(swf_id)
    builders = {swf_id: AtlasBuilder(f"spell_{swf_id}", GEN / "fx", SPRITE_SCALE * TEX_DENSITY, FPS) for swf_id in clips}
    probes = {}
    with ProcessPoolExecutor(workers) as ex:
        for swf_id, key, frames, ev, info in ex.map(_spellfx_render, jobs):
            if swf_id in geometric and key in dict((p[0], p) for p in PROBES):
                probes.setdefault(swf_id, {})[key] = (frames, ev, info)
                continue
            builders[swf_id].add_anim(key, frames, (0, 0), ev, key == "move")
            results[swf_id][key] = info
        # geometry: keep only the variants the clip's behaviour needs
        more = []
        for swf_id in sorted(geometric):
            pr = probes[swf_id]
            geo = classify_geometry(pr["a0_d380"][0], pr["a90_d380"][0])
            results[swf_id]["_geometry"] = geo
            print("géométrie", swf_id, geo, flush=True)
            keep = ["a0_d380"]
            if geo["mode"] == "rotate":
                more += [(swf_id, f"a0_d{d}", None, d, 0, FX_MAX_FRAMES) for d in FX_DISTANCES if d != 380]
            elif geo["mode"] == "grid":
                keep.append("a90_d380")
                more += [(swf_id, f"a{a}_d{d}", None, d, a, FX_MAX_FRAMES) for a in FX_ANGLES for d in FX_DISTANCES
                         if f"a{a}_d{d}" not in ("a0_d380", "a90_d380")]
            for key in keep:
                frames, ev, info = pr[key]
                builders[swf_id].add_anim(key, frames, (0, 0), ev, False)
                results[swf_id][key] = info
        for swf_id, key, frames, ev, info in ex.map(_spellfx_render, more):
            builders[swf_id].add_anim(key, frames, (0, 0), ev, False)
            results[swf_id][key] = info
    for b in builders.values():
        b.save()
    for sid, e in cat["spells"].items():
        v = e.get("visual", {})
        if v.get("swf") in results:
            e["timing"] = {"fps": FPS, "variants": results[v["swf"]]}
    # caster launch frame: first sound cue of the cast animation (the gesture), measured on the base outfit
    classes = jload(DATA / "classes.json")
    for sid, e in cat["spells"].items():
        if sid not in wanted or not e.get("cast", {}).get("anim") or e.get("class") not in classes:
            continue
        outfit = classes[e["class"]]["levels"][0]["outfit"]
        ap = GEN / "characters" / f"{outfit}.json"
        if not ap.exists():
            continue
        meta = jload(ap)["anims"].get(e["cast"]["anim"] + "_R")
        if not meta:
            continue
        n = len(meta["frames"])
        snd = sorted(int(k) for k, tags in meta["events"].items() if any(t.startswith("sound:") for t in tags))
        e["cast"]["frames"] = n
        e["cast"]["launch_frame"] = snd[0] if snd else int(n * 0.45)
        e["cast"]["launch_source"] = "premier signal sonore de l'animation" if snd else "45 % de l'animation (aucun signal)"
    cat_path.write_text(json.dumps(cat, ensure_ascii=False, indent=1), encoding="utf-8")
    print("spellfx", len(results), "clips ;", len(wanted), "sorts utilisés")


# ------------------------------------------------------------------ icons
def job_icon(args):
    src, out, size = args[:3]
    centered = len(args) > 3 and args[3]
    s = get_swf(src)
    lib = R.Library()
    lib.add(s)
    # monster artworks are drawn around their registration point (mostly above and left of it): a
    # canvas starting at the origin kept nothing of them (1x1 empty portraits)
    side = 2400 if centered else 1400
    for _grow in range(4):
        ra = R.render_symbol(lib, (s, 0), None, scale=6.0 if centered else 8.0, canvas_size=(side, side),
                             origin=(side // 2, side // 2) if centered else (0, 0), max_frames=1, supersample=1)
        a = ra.frames[0][:, :, 3]
        # a big artwork (Ougaould, Palmifleurs, Corailleurs…) reached the canvas edge and was cut (EX-322)
        if not centered or not (a[0].any() or a[-1].any() or a[:, 0].any() or a[:, -1].any()):
            break
        side *= 2
    fr, _, _ = R.crop_frames(ra.frames, ra.origin, pad=0)
    from PIL import Image
    im = Image.fromarray(fr[0], "RGBA")
    im.thumbnail((size, size), Image.LANCZOS)
    Path(out).parent.mkdir(parents=True, exist_ok=True)
    im.save(out)
    return out


def _tinted(path, colors):
    """The client's Color.setRGB on the named parts of an icon clip: each part becomes one flat colour."""
    s = S.SWF(path)
    for fr in s.root.frames:
        for op in fr.ops:
            if isinstance(op, S.PlaceOp) and op.name in colors and colors[op.name] is not None:
                c = int(colors[op.name])
                op.cxform = S.CXForm(0, 0, 0, 1, (c >> 16) & 255, (c >> 8) & 255, c & 255, 0)
    return s


def spell_icon_image(ip, variant, size):
    """A spell icon as the client composes it (EX-198): background clip (icons/back/<b>) whose
    _spellBackground and _spellFrame take the spell's colours, then the white print (icons/up/<up>)
    tinted too. ip: the spell's "i" lang entry {b, up, bc, fc, pc}; variant: colour set (0 = classic)."""
    from PIL import Image
    k = 8.0
    side = int(40 * k)
    out = Image.new("RGBA", (side, side), (0, 0, 0, 0))
    layers = [(CLIPS / "spells" / "icons" / "back" / f"{ip.get('b', 1)}.swf",
               {"_spellBackground": ip["bc"][variant], "_spellFrame": ip["fc"][variant]})]
    if int(ip.get("up", -1)) > 0:
        layers.append((CLIPS / "spells" / "icons" / "up" / f"{ip['up']}.swf", {"_spellPrint": ip["pc"][variant]}))
    for path, cols in layers:
        if not path.exists():
            continue
        s = _tinted(str(path), cols)
        lib = R.Library()
        lib.add(s)
        ra = R.render_symbol(lib, (s, 0), None, scale=k, canvas_size=(side, side), origin=(0, 0),
                             max_frames=1, supersample=1)
        out.alpha_composite(Image.fromarray(ra.frames[0], "RGBA"))
    return out.resize((size, size), Image.LANCZOS)


def job_spell_icon(args):
    ip, out, size, portrait = args
    from PIL import Image
    Path(out).parent.mkdir(parents=True, exist_ok=True)
    im = spell_icon_image(ip, 0, size)
    if portrait and Path(portrait).exists():
        # hero spells have no print in the client: the hero's own artwork sits in the medallion
        face = Image.open(portrait).convert("RGBA")
        face.thumbnail((int(size * 0.62), int(size * 0.62)), Image.LANCZOS)
        im.alpha_composite(face, ((size - face.width) // 2, (size - face.height) // 2))
    im.save(out)
    return out


def step_icons(workers, only):
    spells = jload(DATA / "spells.json")["spells"]
    jobs = []
    # spell icons composed like the client: coloured background + frame + print (EX-198)
    lang = jload(LANG / "spells.json")["S"]
    by_up = {}
    for sid, e in lang.items():
        if isinstance(e, dict) and isinstance(e.get("i"), dict):
            by_up.setdefault(int(e["i"].get("up", -1)), e["i"])
    icon_jobs = []
    wanted = {int(sp["icon"]): lang.get(str(sp.get("dofus")), {}).get("i") for sp in spells.values() if sp.get("icon")}
    # HUD player spells (EX-199): Invocation de Dopeul (spell 1901, print 408), Foudroiement (369, print 209)
    wanted[408] = lang["1901"]["i"]
    wanted[209] = lang["369"]["i"]
    for up, ip in wanted.items():
        ip = ip if ip and int(ip.get("up", -1)) == up else by_up.get(up)
        if ip:
            icon_jobs.append((ip, str(GEN / "icons" / "spells" / f"{up}.png"), 96, None))
    if (DATA / "heroes.json").exists():
        for h in jload(DATA / "heroes.json")["heroes"].values():
            # its spells and its special spell (EX-325; "icon_spell": a client spell lending only its icon)
            for sp in h.get("spells", []) + ([h["special"]] if h.get("special") else []):
                sid = sp.get("icon_spell", sp.get("dofus_spell"))
                ip = lang.get(str(sid), {}).get("i")
                if ip:
                    icon_jobs.append((ip, str(GEN / "icons" / "spells" / f"h{sid}.png"), 96,
                                      str(GEN / "icons" / "big" / f"{h['gfx']}.png")))
    with ProcessPoolExecutor(workers) as ex:
        print("icônes de sorts", sum(1 for _ in ex.map(job_spell_icon, icon_jobs)), flush=True)
    for i in range(1, 13):
        jobs.append((str(CLIPS / "artworks" / "symbols" / f"{i}.swf"), str(GEN / "icons" / "classes" / f"{i}.png"), 160))
    classes = jload(DATA / "classes.json")
    for key, c in classes.items():
        if key.startswith("_"):
            continue
        g = c["gfx"]
        for kind, size in (("mini", 128), ("faces", 256)):
            p = CLIPS / "artworks" / kind / f"{g}.swf"
            if p.exists():
                jobs.append((str(p), str(GEN / "icons" / kind / f"{g}.png"), size))
    mons = dict(jload(DATA / "monsters.json")["monsters"])
    if (DATA / "heroes.json").exists():
        mons.update({"hero_" + k: v for k, v in jload(DATA / "heroes.json")["heroes"].items()})
    for m in mons.values():
        p = CLIPS / "artworks" / "big" / f"{m.get('gfx_src', m['gfx'])}.swf"
        if p.exists():
            jobs.append((str(p), str(GEN / "icons" / "big" / f"{m['gfx']}.png"), 512, True))
    jobs = list({j[1]: j for j in jobs if Path(j[0]).exists()}.values())
    with ProcessPoolExecutor(workers) as ex:
        n = sum(1 for _ in ex.map(job_icon, jobs))
    print("icons", n)
    import roublard_art  # the secret Roublard's bombs and spell icons, drawn (EX-417)
    roublard_art.main()


# ------------------------------------------------------------------ decor (map tiles)
def job_decor(args):
    file_stem, sym, scale = args
    from PIL import Image
    s = get_swf(CLIPS / "gfx" / f"{file_stem}.swf")
    lib = R.Library()
    lib.add(s)
    import skia
    pl = R.Player(lib)
    root = pl.root_instance(sym)
    W = 2400
    px = scale / 20.0
    R.CURRENT_PX_PER_TWIP[0] = px * 2
    surf = skia.Surface(W * 2, W * 2)
    cv = surf.getCanvas()
    cv.clear(skia.ColorTRANSPARENT)  # raster surfaces are not zeroed
    base = S.Matrix(px * 2, 0, 0, px * 2, W, W)
    R.draw_instance(cv, root, base, S.CX_IDENTITY, px * 2)
    img = surf.makeImageSnapshot().toarray(colorType=skia.ColorType.kRGBA_8888_ColorType,
                                            alphaType=skia.AlphaType.kUnpremul_AlphaType)
    img = R._downsample(img, 2)
    fr, org, bb = R.crop_frames([img], (W // 2, W // 2), pad=1)
    out = GEN / "decor" / f"{file_stem}_{sym}.png"
    out.parent.mkdir(parents=True, exist_ok=True)
    Image.fromarray(fr[0], "RGBA").save(out, optimize=True)
    return f"{file_stem}_{sym}", [float(org[0]), float(org[1])], list(fr[0].shape[1::-1])


def step_decor(workers, only):
    """Render every decor/ground symbol referenced by the maps (game/data/maps/*.json)."""
    need = set()
    for mp in (DATA / "maps").glob("*.json"):
        m = jload(mp)
        for layer in ("ground", "decor"):
            for item in m.get(layer, []):
                need.add(item["t"])
        for t in m.get("palette", []):
            need.add(t)
    if only:
        need |= set(only)
    idx_path = GEN / "decor" / "index.json"
    index = jload(idx_path) if idx_path.exists() else {}
    jobs = []
    for t in sorted(need):
        stem, sym = t.split("_", 1)
        if t not in index:
            jobs.append((stem, sym, RENDER_SCALE))
    with ProcessPoolExecutor(workers) as ex:
        for key, org, size in ex.map(job_decor, jobs):
            index[key] = {"o": org, "s": size}
    idx_path.parent.mkdir(parents=True, exist_ok=True)
    idx_path.write_text(json.dumps(index, separators=(",", ":")), encoding="utf-8")
    print("decor", len(jobs), "new,", len(index), "total")


# ------------------------------------------------------------------ audio
def ffmpeg(args):
    subprocess.run(["ffmpeg", "-v", "error", "-y"] + args, check=True)


CLEAN = ["-map_metadata", "-1", "-fflags", "+bitexact", "-flags:a", "+bitexact"]  # no tags, no encoder stamp


def job_audio(args):
    src, dst, kind = args
    Path(dst).parent.mkdir(parents=True, exist_ok=True)
    try:
        if kind == "copy_mp3":
            # extracted client MP3s: re-mux without any metadata (no re-encode)
            try:
                ffmpeg(["-i", src, "-map", "0:a"] + CLEAN + ["-c:a", "copy", "-write_xing", "0", dst])
            except subprocess.CalledProcessError:
                # a few client sounds have damaged frames: re-encode them cleanly
                ffmpeg(["-err_detect", "ignore_err", "-i", src, "-map", "0:a"] + CLEAN + ["-c:a", "libmp3lame", "-q:a", "2", dst])
        else:
            # HD sources: FLAC/MP3 -> Ogg Vorbis q8, strip tags & cover art
            ffmpeg(["-i", src, "-map", "0:a", "-vn"] + CLEAN + ["-metadata:s:a:0", "encoder=", "-c:a", "libvorbis", "-q:a", "8", dst])
    except subprocess.CalledProcessError as e:
        Path(dst).unlink(missing_ok=True)
        return f"FAILED {Path(src).name}: {e.returncode}"
    return dst


def step_audio(workers, only):
    music = jload(DATA / "music.json")
    raw = ROOT / "extract" / "audio" / "client_raw"
    jobs = []
    for f in (raw / "musics").glob("*.mp3"):
        jobs.append((str(f), str(GEN / "audio" / "music_client" / f.name), "copy_mp3"))
    for track in music["hd_tracks"].values():
        src = music_source(track["source"])
        if src.exists():
            jobs.append((str(src), str(GEN / "audio" / "music_hd" / (track["id"] + ".ogg")), "ogg"))
        else:
            print("HD source missing:", src)
    sfx = set(jload(DATA / "sfx.json")["include"]) if (DATA / "sfx.json").exists() else None
    for f in (raw / "effects").glob("*.mp3"):
        if sfx is None or f.stem in sfx:
            jobs.append((str(f), str(GEN / "audio" / "sfx" / f.name), "copy_mp3"))
    jobs = [j for j in jobs if not Path(j[1]).exists()]
    with ProcessPoolExecutor(workers) as ex:
        res = list(ex.map(job_audio, jobs))
    bad = [r for r in res if r.startswith("FAILED")]
    print("audio", len(res) - len(bad), "files;", len(bad), "unreadable:", bad[:10])


# Emotes of the original game played by the character on show in the preparation screen (EX-340): wave, applaud,
# flute, fart, anger, greet, champion. Level-1 outfit of each class only, facing right, at a density between
# the battlefield's and the portraits' (the character is shown about 330 px tall).
EMOTES = ["emote2", "emote3", "emote7", "emote8", "emote4", "emote9", "emote21"]
EMOTE_DENSITY = 2.0


def job_emotes(args):
    class_key, outfit_id = args
    density = EMOTE_DENSITY
    out_dir = GEN / "emotes"
    scale = SPRITE_SCALE * density
    canvas = int(1300 * SPRITE_SIZE * density / TEX_DENSITY)
    classes = jload(DATA / "classes.json")
    outfits = jload(DATA / "outfits.json")
    cdef = classes[class_key]
    app = outfit_appearance(cdef, outfits["outfits"][outfit_id], outfits["element_palettes"])
    app.hidden = set(cdef.get("render_hide", []))
    lib = sprite_library(cdef["gfx"])
    swf_obj = lib.swfs[0]
    ab = AtlasBuilder(outfit_id, out_dir, scale, FPS, density=density)
    done = []
    for anim in ["static"] + EMOTES:
        sym = anim + "R"
        if sym not in swf_obj.exports:
            continue
        ra = render_anim(lib, sym, app, scale, canvas=(canvas, canvas),
                         origin=(canvas // 2, int(canvas * 0.73)), supersample=CHAR_SUPERSAMPLE)
        ab.add_anim(f"{anim}_R", ra.frames, ra.origin, ra.events, anim == "static")
        done.append(f"{anim}:{len(ra.frames)}")
    meta = ab.save()
    (out_dir / f"{outfit_id}.json").write_text(json.dumps(meta, ensure_ascii=False, separators=(",", ":")), encoding="utf-8")
    return f"{outfit_id} " + " ".join(done)


def step_emotes(workers, only):
    classes = jload(DATA / "classes.json")
    jobs = [(k, c["levels"][0]["outfit"]) for k, c in classes.items()
            if not k.startswith("_") and (not only or k in only)]
    (GEN / "emotes").mkdir(parents=True, exist_ok=True)
    with ProcessPoolExecutor(workers) as ex:
        for o in ex.map(job_emotes, jobs):
            print("emotes", o, flush=True)


STEPS = {
    "preview_outfits": step_preview_outfits,
    "portraits": step_portraits,
    "emotes": step_emotes,
    "loading": step_loading,
    "characters": step_characters,
    "monsters": step_monsters,
    "fx": step_fx,
    "spellfx": step_spellfx,
    "icons": step_icons,
    "decor": step_decor,
    "doubles": step_doubles,
    "audio": step_audio,
}


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("step")
    ap.add_argument("--only", nargs="*", default=[])
    ap.add_argument("--workers", type=int, default=max(2, (os.cpu_count() or 4) - 2))
    a = ap.parse_args()
    steps = list(STEPS) if a.step == "all" else [a.step]
    for st in steps:
        if st == "preview_outfits" and a.step == "all":
            continue
        STEPS[st](a.workers, set(a.only))
    finish_import()


def finish_import():
    """New PNGs get Godot's default (VRAM-compressed) import, which the Compatibility renderer draws as
    white squares: import them, apply our import profiles (import_settings.py), import again."""
    godot = ROOT / "tools" / "bin" / "godot" / "Godot_v4.7.2-stable_win64_console.exe"
    if not godot.exists():
        print("Godot introuvable : lancer import_settings.py puis réimporter à la main", flush=True)
        return
    run = lambda: subprocess.run([str(godot), "--headless", "--import"], cwd=ROOT / "game",
                                 stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, timeout=900)
    run()
    import import_settings
    import_settings.main()
    run()


if __name__ == "__main__":
    main()
