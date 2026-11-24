"""Render labelled contact sheets of the client's assets for visual review.

Usage: python contact_sheets.py <retroclient dir> <lang json dir> <out dir> [sheet ...]
Sheets: classes, class_anims, monsters, spellfx, spellicons, hats, capes, shields, pets, weapons, grounds, objects
"""
import json
import math
import os
import sys
import xml.etree.ElementTree as ET
from collections import defaultdict
from concurrent.futures import ProcessPoolExecutor
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw, ImageFont

sys.path.insert(0, str(Path(__file__).resolve().parent.parent / "swf"))
import swf as S  # noqa: E402
import render as R  # noqa: E402

CLIENT = None
LANG = None
_swf_cache = {}
_lib_cache = {}
ACC_FILES = ["a1", "a2", "a3", "a4", "a5", "a6", "a7", "a8", "a9", "accessories_autres"]


def font(sz):
    for f in ("C:/Windows/Fonts/segoeui.ttf", "C:/Windows/Fonts/arial.ttf"):
        if os.path.exists(f):
            return ImageFont.truetype(f, sz)
    return ImageFont.load_default()


def get_swf(path):
    if path not in _swf_cache:
        _swf_cache[path] = S.SWF(path)
    return _swf_cache[path]


def acc_lib():
    if "acc" not in _lib_cache:
        lib = R.Library()
        for a in ACC_FILES:
            lib.add(get_swf(f"{CLIENT}/clips/sprites/accessories/{a}.swf"))
        _lib_cache["acc"] = lib
    return _lib_cache["acc"]


def sprite_lib(gfx):
    lib = R.Library()
    lib.add(get_swf(f"{CLIENT}/clips/sprites/{gfx}.swf"))
    for s in acc_lib().swfs:
        lib.add(s)
    return lib


def pick_frame(frames):
    """Frame with the most visible pixels (good for effects that fade in/out)."""
    best, bi = -1, 0
    for i, f in enumerate(frames):
        v = int((f[:, :, 3] > 40).sum())
        if v > best:
            best, bi = v, i
    return frames[bi]


def thumb(arr, box):
    im = Image.fromarray(arr, "RGBA")
    if im.width == 0 or im.height == 0:
        return Image.new("RGBA", (box, box))
    s = min(box / im.width, box / im.height, 1.0)
    if s < 1:
        im = im.resize((max(1, int(im.width * s)), max(1, int(im.height * s))), Image.LANCZOS)
    return im


def init(client, lang):
    global CLIENT, LANG
    CLIENT, LANG = client, lang


# ---------------- workers ----------------
def w_sprite(args):
    gfx, scale, colors, anim_pref = args
    try:
        lib = sprite_lib(gfx)
        swf_obj = lib.swfs[0]
        anim = None
        for a in anim_pref:
            if a in swf_obj.exports:
                anim = a
                break
        if anim is None:
            cands = sorted(swf_obj.exports)
            anim = cands[0] if cands else None
        if anim is None:
            return gfx, None, "no export"
        app = R.Appearance(colors=colors or {})
        ra = R.render_symbol(lib, anim, app, scale=scale, canvas_size=(700, 700), origin=(350, 520),
                             max_frames=1, supersample=2)
        fr, org, bb = R.crop_frames(ra.frames, ra.origin)
        return gfx, fr[0], anim
    except Exception as e:
        return gfx, None, f"ERR {e}"


def w_root(args):
    path, scale, max_frames = args
    try:
        s = get_swf(path)
        lib = R.Library()
        lib.add(s)
        ra = R.render_symbol(lib, (s, 0), None, scale=scale, canvas_size=(800, 800), origin=(400, 400),
                             max_frames=max_frames, supersample=1)
        fr, org, bb = R.crop_frames(ra.frames, ra.origin)
        return path, pick_frame(fr), len(fr)
    except Exception as e:
        return path, None, f"ERR {e}"


def w_symbol(args):
    path, sym, scale, label_dir = args
    try:
        s = get_swf(path)
        lib = R.Library()
        lib.add(s)
        pl = R.Player(lib)
        root = pl.root_instance(sym)
        if label_dir and root.is_sprite and label_dir in root.char.labels():
            pl.goto(root, label_dir)
            root.playing = False
            pl._flush_scripts()
        W = 600
        R.CURRENT_PX_PER_TWIP[0] = scale / 20 * 2
        import skia
        surf = skia.Surface(W * 2, W * 2)
        cv = surf.getCanvas()
        base = S.Matrix(scale / 20 * 2, 0, 0, scale / 20 * 2, W, W)
        R.draw_instance(cv, root, base, S.CX_IDENTITY, scale / 20 * 2)
        img = surf.makeImageSnapshot().toarray(colorType=skia.ColorType.kRGBA_8888_ColorType,
                                                alphaType=skia.AlphaType.kUnpremul_AlphaType)
        img = R._downsample(img, 2)
        fr, org, bb = R.crop_frames([img], (W // 2, W // 2))
        return sym, fr[0], ""
    except Exception as e:
        return sym, None, f"ERR {e}"


# ---------------- sheet assembly ----------------
def make_sheet(entries, out_path, box=96, cols=16, title="", bg=(52, 56, 62)):
    """entries: list of (label, rgba array or None)."""
    f = font(11)
    tf = font(18)
    lab_h = 26
    rows = max(1, math.ceil(len(entries) / cols))
    top = 34 if title else 0
    W = cols * (box + 8) + 8
    H = top + rows * (box + lab_h + 8) + 8
    sheet = Image.new("RGBA", (W, H), bg + (255,))
    d = ImageDraw.Draw(sheet)
    if title:
        d.text((10, 6), title, fill=(240, 220, 160), font=tf)
    for i, (label, arr) in enumerate(entries):
        x = 8 + (i % cols) * (box + 8)
        y = top + 8 + (i // cols) * (box + lab_h + 8)
        d.rectangle([x, y, x + box, y + box], fill=(70, 75, 82))
        if arr is not None and arr.size:
            t = thumb(arr, box)
            sheet.alpha_composite(t, (x + (box - t.width) // 2, y + box - t.height))
        else:
            d.line([x, y, x + box, y + box], fill=(120, 60, 60))
        lines = _wrap(label, 18)[:2]
        for li, ln in enumerate(lines):
            d.text((x + 2, y + box + 1 + li * 12), ln, fill=(225, 225, 225), font=f)
    sheet.convert("RGB").save(out_path, optimize=True)
    return out_path


def _wrap(s, n):
    s = str(s)
    out = []
    while s:
        out.append(s[:n])
        s = s[n:]
    return out or [""]


def load(name):
    with open(Path(LANG) / f"{name}.json", encoding="utf-8") as f:
        return json.load(f)


def run(pool, fn, jobs):
    return list(pool.map(fn, jobs, chunksize=4))


def main():
    client, lang, out = sys.argv[1], sys.argv[2], Path(sys.argv[3])
    sheets = set(sys.argv[4:]) or {"classes", "class_anims", "monsters", "spellfx", "spellicons", "hats",
                                     "capes", "shields", "pets", "weapons", "grounds", "objects"}
    init(client, lang)
    out.mkdir(parents=True, exist_ok=True)
    classes = load("classes")["G"]
    monsters = load("monsters")
    items = load("items")["I"]
    spells = load("spells")["S"]
    workers = max(2, (os.cpu_count() or 4) - 2)
    pool = ProcessPoolExecutor(max_workers=workers, initializer=init, initargs=(client, lang))
    stat_pref = ["staticR", "staticS", "staticF", "staticL", "walkR", "static", "anim0R"]

    if "classes" in sheets:
        jobs = []
        for cid in sorted(classes, key=int):
            for sex in (0, 1):
                p = classes[cid].get(f"p{sex}", {})
                jobs.append((str(int(cid) * 10 + sex), 3.0, {1: p.get("c1", -1), 2: p.get("c2", -1), 3: p.get("c3", -1)}, stat_pref))
        res = run(pool, w_sprite, jobs)
        ent = []
        for (gfx, arr, a), j in zip(res, jobs):
            cid = str(int(gfx) // 10)
            ent.append((f"{classes[cid]['sn']} {'M' if int(gfx) % 10 == 0 else 'F'} ({gfx})", arr))
        make_sheet(ent, out / "classes.png", box=150, cols=8, title="Les 12 classes — sprites originaux (couleurs par défaut)")
        print("classes done")

    if "class_anims" in sheets:
        # animation catalogue for every class (male), right-facing
        for cid in sorted(classes, key=int):
            gfx = str(int(cid) * 10)
            s = get_swf(f"{client}/clips/sprites/{gfx}.swf")
            anims = sorted((n for n in s.exports if n.endswith("R") and not n.startswith("emote")),
                           key=lambda n: (len(n), n))
            p = classes[cid].get("p0", {})
            cols = {1: p.get("c1", -1), 2: p.get("c2", -1), 3: p.get("c3", -1)}
            jobs = [(gfx, 2.5, cols, [a]) for a in anims]
            res = run(pool, w_sprite, jobs)
            ent = [(a, arr) for (g, arr, a) in res]
            make_sheet(ent, out / f"class_anims_{gfx}_{classes[cid]['sn']}.png", box=120, cols=10,
                       title=f"{classes[cid]['sn']} — animations disponibles (direction R, 1re image)")
        print("class anims done")

    if "monsters" in sheets:
        # every non-class sprite grouped by sprites.xml family
        names = {}
        sx = Path(client) / "clips/sprites/sprites.xml"
        groups = defaultdict(list)
        for t in ET.parse(sx).getroot():
            for sp in t:
                groups[t.get("name")].append((sp.get("id"), sp.get("name")))
                names[sp.get("id")] = sp.get("name")
        mon_colors = {}
        for mid, m in monsters["M"].items():
            if isinstance(m, dict) and "g" in m:
                c = m.get("colors", {})
                mon_colors.setdefault(str(m["g"]), {1: c.get("c1", -1), 2: c.get("c2", -1), 3: c.get("c3", -1)})
                names.setdefault(str(m["g"]), m.get("n"))
        existing = {p.stem for p in (Path(client) / "clips/sprites").glob("*.swf")}
        listed = {i for g in groups.values() for i, _ in g}
        groups["(non listé dans sprites.xml)"] = [(i, names.get(i, "?")) for i in sorted(existing - listed, key=lambda x: int(x) if x.isdigit() else 0)]
        jobs = []
        order = []
        for gname, lst in groups.items():
            for sid, nm in lst:
                if sid in existing:
                    jobs.append((sid, 2.0, mon_colors.get(sid, {}), stat_pref))
                    order.append((gname, sid, nm))
        res = run(pool, w_sprite, jobs)
        by_group = defaultdict(list)
        for (gname, sid, nm), (g, arr, a) in zip(order, res):
            by_group[gname].append((f"{sid} {nm}", arr))
        idx = 0
        mdir = out / "bestiaire"
        mdir.mkdir(exist_ok=True)
        for gname, ent in by_group.items():
            idx += 1
            safe = "".join(c if c.isalnum() else "_" for c in gname)[:40]
            make_sheet(ent, mdir / f"{idx:03d}_{safe}.png", box=110, cols=12, title=f"Sprites — {gname}")
        print("monsters done", len(jobs))

    if "spellfx" in sheets:
        files = sorted((Path(client) / "clips/spells").glob("*.swf"), key=lambda p: int(p.stem) if p.stem.isdigit() else 0)
        jobs = [(str(p), 1.5, 60) for p in files]
        res = run(pool, w_root, jobs)
        ent = [(f"{Path(p).stem} ({n}f)", arr) for p, arr, n in res]
        sdir = out / "sorts_effets"
        sdir.mkdir(exist_ok=True)
        for k in range(0, len(ent), 192):
            make_sheet(ent[k:k + 192], sdir / f"spellfx_{k // 192 + 1:02d}.png", box=96, cols=16,
                       title=f"Animations d'effets de sorts (clips/spells) {k + 1}-{min(len(ent), k + 192)} — image la plus visible")
        print("spellfx done")

    if "spellicons" in sheets:
        files = sorted((Path(client) / "clips/spells/icons").glob("*.swf"), key=lambda p: int(p.stem) if p.stem.isdigit() else 0)
        jobs = [(str(p), 2.0, 1) for p in files]
        res = run(pool, w_root, jobs)
        ent = [(f"{Path(p).stem} {spells.get(Path(p).stem, {}).get('n', '')}", arr) for p, arr, n in res]
        sdir = out / "sorts_icones"
        sdir.mkdir(exist_ok=True)
        for k in range(0, len(ent), 240):
            make_sheet(ent[k:k + 240], sdir / f"spellicons_{k // 240 + 1:02d}.png", box=64, cols=20,
                       title="Icônes de sorts originales")
        print("spellicons done")

    acc_types = {"hats": "16", "capes": "17", "pets": "18", "shields": "82"}
    item_names = defaultdict(list)
    for iid, it in items["u"].items():
        item_names[(str(it.get("t")), str(it.get("g")))].append(it.get("n"))
    for sheet, t in acc_types.items():
        if sheet not in sheets:
            continue
        jobs = []
        for a in ACC_FILES:
            path = f"{client}/clips/sprites/accessories/{a}.swf"
            s = get_swf(path)
            for exp in s.exports:
                if exp.startswith(t + "_"):
                    jobs.append((path, exp, 3.0, "R"))
        seen = set()
        uniq = []
        for j in sorted(jobs, key=lambda j: int(j[1].split("_")[1]) if j[1].split("_")[1].isdigit() else 0):
            if j[1] not in seen:
                seen.add(j[1])
                uniq.append(j)
        res = run(pool, w_symbol, uniq)
        ent = []
        for sym, arr, err in res:
            g = sym.split("_")[1]
            nm = item_names.get((t, g), [""])
            ent.append((f"{sym} {nm[0] if nm else ''}", arr))
        adir = out / "equipements"
        adir.mkdir(exist_ok=True)
        for k in range(0, len(ent), 240):
            make_sheet(ent[k:k + 240], adir / f"{sheet}_{k // 240 + 1:02d}.png", box=80, cols=20,
                       title=f"Équipements visibles — {sheet} (symbole type_gfx + nom d'objet)")
        print(sheet, "done", len(ent))

    if "weapons" in sheets:
        jobs = []
        for a in ACC_FILES:
            path = f"{client}/clips/sprites/accessories/{a}.swf"
            s = get_swf(path)
            for exp in s.exports:
                t = exp.split("_")[0]
                if t in {"2", "3", "4", "5", "6", "7", "8", "19", "20", "21", "22"} and "_" in exp:
                    jobs.append((path, exp, 3.0, "R"))
        seen = set()
        uniq = [j for j in jobs if not (j[1] in seen or seen.add(j[1]))]
        uniq.sort(key=lambda j: (int(j[1].split("_")[0]), int(j[1].split("_")[1]) if j[1].split("_")[1].isdigit() else 0))
        res = run(pool, w_symbol, uniq)
        tn = {k: v.get("n") for k, v in items["t"].items()}
        ent = []
        for sym, arr, err in res:
            t, g = sym.split("_")[0], sym.split("_")[1]
            nm = item_names.get((t, g), [""])
            ent.append((f"{sym} {tn.get(t, '')}: {nm[0] if nm else ''}", arr))
        adir = out / "equipements"
        adir.mkdir(exist_ok=True)
        for k in range(0, len(ent), 240):
            make_sheet(ent[k:k + 240], adir / f"weapons_{k // 240 + 1:02d}.png", box=80, cols=20,
                       title="Armes visibles (symbole type_gfx)")
        print("weapons done", len(ent))

    for sheet, prefix in (("grounds", "g"), ("objects", "o")):
        if sheet not in sheets:
            continue
        gdir = out / "decors"
        gdir.mkdir(exist_ok=True)
        files = sorted((Path(client) / "clips/gfx").glob(prefix + "*.swf"), key=lambda p: int(p.stem[1:]) if p.stem[1:].isdigit() else 0)
        for p in files:
            s = get_swf(str(p))
            syms = sorted(s.exports, key=lambda x: int(x) if x.isdigit() else 0)
            jobs = [(str(p), sym, 1.0, None) for sym in syms]
            res = run(pool, w_symbol, jobs)
            ent = [(sym, arr) for sym, arr, err in res]
            for k in range(0, len(ent), 300):
                make_sheet(ent[k:k + 300], gdir / f"{p.stem}_{k // 300 + 1:02d}.png", box=72, cols=25,
                           title=f"{p.name} — {'sols' if prefix == 'g' else 'objets de décor'} ({len(ent)} symboles)")
            print(p.name, len(ent))
    pool.shutdown()


if __name__ == "__main__":
    main()
