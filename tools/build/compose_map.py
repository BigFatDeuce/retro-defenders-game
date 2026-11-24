"""Compose a battle map background from original Dofus Retro ground tiles and decor objects.

Usage: python compose_map.py <map_id> [--debug]
Reads game/data/maps/<map_id>.json ("compose" section, paths, slots).
Writes game/assets/gen/maps/<map_id>.png (baked for 4K: TEX_DENSITY) and audit/previews/map_<id>_debug.png.
"""
from __future__ import annotations

import argparse
import json
import math
import os
import random
import sys
from concurrent.futures import ProcessPoolExecutor
from pathlib import Path

import numpy as np
from PIL import Image, ImageChops, ImageDraw

sys.path.insert(0, str(Path(__file__).resolve().parent))
import build_assets as B  # noqa: E402
import render as R  # noqa: E402
import swf as S  # noqa: E402

LAYOUT = (2560, 1440)
# Scenery painted around the 2560x1440 battlefield: windows wider or taller than 16:9 (maximized windows,
# 16:10, 21:9...) show more landscape instead of black bands. The game centres the battlefield.
BLEED = (320, 160)
FULL = (-BLEED[0], -BLEED[1], LAYOUT[0] + BLEED[0], LAYOUT[1] + BLEED[1])  # painted area, layout px
D = B.TEX_DENSITY
CELL_W = 53 * B.CHAR_SCALE
CELL_H = 27 * B.CHAR_SCALE


# ------------------------------------------------------------------ tile rendering (cached on disk)
def tile_key(sym: str, frame: int) -> str:
    return f"{sym}@{frame}"


def job_tile(args):
    sym, frame = args
    out = B.GEN / "decor" / f"{sym}@{frame}.png"
    meta = out.with_suffix(".json")
    if out.exists() and meta.exists():
        return sym, frame, json.loads(meta.read_text())
    stem, s_id = sym.split("_", 1)
    # "<tuile>-b" : la même tuile ancrée à son pied. Certains éléments du client (colonnes, obélisques, pans de
    # mur) ont leur point d'ancrage en haut de l'image : posés tels quels, leur base tombe bien plus bas que prévu
    rebase = s_id.endswith("-b")
    if rebase:
        s_id = s_id[:-2]
    swf_obj = B.get_swf(B.CLIPS / "gfx" / f"{stem}.swf")
    lib = R.Library()
    lib.add(swf_obj)
    pl = R.Player(lib)
    root = pl.root_instance(s_id)
    if frame > 0 and root.is_sprite:
        pl.goto(root, frame + 1)
        root.playing = False
        pl._flush_scripts()
    import skia
    px = B.RENDER_SCALE / 20.0
    ss = 2
    R.CURRENT_PX_PER_TWIP[0] = px * ss
    # the element is drawn around the centre of a square canvas. A canvas of 2400 px cut everything taller
    # than 1200 px above its foot (giant bamboos, dead trees, towers: flat tops, EX-249): when the drawing
    # reaches an edge, it is drawn again on a canvas twice as large
    for W in (2400, 4800, 7200):
        surf = skia.Surface(W * ss, W * ss)
        cv = surf.getCanvas()
        cv.clear(skia.ColorTRANSPARENT)  # raster surfaces are not zeroed
        R.draw_instance(cv, root, S.Matrix(px * ss, 0, 0, px * ss, W, W), S.CX_IDENTITY, px * ss)
        img = surf.makeImageSnapshot().toarray(colorType=skia.ColorType.kRGBA_8888_ColorType,
                                                alphaType=skia.AlphaType.kUnpremul_AlphaType)
        del surf, cv
        img = R._downsample(img, ss)
        al = img[:, :, 3]
        if not (al[:3].any() or al[-3:].any() or al[:, :3].any() or al[:, -3:].any()):
            break
    fr, org, _ = R.crop_frames([img], (W // 2, W // 2), pad=1)
    out.parent.mkdir(parents=True, exist_ok=True)
    Image.fromarray(fr[0], "RGBA").save(out)
    if rebase:
        org = (fr[0].shape[1] / 2.0, fr[0].shape[0] * 0.95)
    m = {"o": [float(org[0]), float(org[1])], "frames": root.frame_count}
    meta.write_text(json.dumps(m))
    return sym, frame, m


def frame_counts(symbols):
    out = {}
    for sym in symbols:
        stem, s_id = sym.split("_", 1)
        swf_obj = B.get_swf(B.CLIPS / "gfx" / f"{stem}.swf")
        c = swf_obj.characters.get(swf_obj.exports.get(s_id))
        out[sym] = c.frame_count if isinstance(c, S.Sprite) else 1
    return out


BG_DETAIL_MAX = 40.0  # native px: solid fills smaller than this in a full-map background are under-layer details


def strip_background_details(root, max_px: float) -> list:
    """A client full-map background is an under-layer: in game the map's ground cells and objects cover it.
    Its small solid-colour fills (dots, bubbles, highlights, eyes) were drawn to peek out between those
    cells and read as stray artefacts once the background is shown whole. Keep textures (bitmap and
    gradient fills) and large shapes; drop small solid fills. Returns what was removed (for the inventory)."""
    import copy
    removed = []
    for d, ch in list(root.children.items()):
        shape = ch.char
        if not isinstance(shape, S.Shape) or shape.is_morph:
            continue
        keep = []
        for fs, contours in shape.fills:
            pts = [(seg[1], seg[2]) for c in contours for seg in c] + [(seg[-2], seg[-1]) for c in contours for seg in c]
            if fs.kind == 0 and pts:
                w = (max(p[0] for p in pts) - min(p[0] for p in pts)) / 20.0
                h = (max(p[1] for p in pts) - min(p[1] for p in pts)) / 20.0
                if max(w, h) < max_px:
                    removed.append({"forme": ch.cid, "couleur": list(fs.color), "taille": [round(w), round(h)]})
                    continue
            keep.append((fs, contours))
        if len(keep) != len(shape.fills):
            clean = copy.copy(shape)
            clean.fills = keep
            ch.char = clean
    return removed


BG_BITMAP_PX = 2.2  # canvas px per texel of a ground painting (was ~5 when stretched over the map)


def retile_bitmaps(root, swf_obj, canvas_px_per_twip: float, texel_px: float) -> list:
    """The client's full-map backgrounds are bitmap paintings (g1_222 grass: 994x620, seamless;
    g1_253 dirt: 760x455, not seamless) drawn at about 1:1 in the client. Covering a 4K map with one
    stretched copy blurred them ~5x. Repeat them instead at `texel_px` canvas px per texel; a painting
    that does not tile is mirrored 2x2 into a seamless tile first."""
    import copy
    import numpy as np
    done = []
    for d, ch in list(root.children.items()):
        shape = ch.char
        if not isinstance(shape, S.Shape) or shape.is_morph:
            continue
        inst_scale = math.hypot(ch.matrix.a, ch.matrix.b) if ch.matrix else 1.0
        fills = []
        changed = False
        for fs, contours in shape.fills:
            if fs.kind in (0x40, 0x41, 0x42, 0x43):
                pil = swf_obj.bitmap_image(fs.bitmap_id)
                if pil is not None:
                    # the paintings carry a light 1-3 px JPEG rim: cut it before repeating
                    pil = pil.convert("RGBA").crop((3, 3, pil.width - 3, pil.height - 3))
                    a = np.asarray(pil.convert("RGB"), float)
                    seamless = np.abs(a[:, 0] - a[:, -1]).mean() < 6 and np.abs(a[0] - a[-1]).mean() < 6
                    texel_twips = texel_px / (canvas_px_per_twip * inst_scale)
                    w, h = pil.size
                    tile = pil
                    if not seamless:
                        tile = Image.new("RGBA", (w * 2, h * 2))
                        tile.paste(pil, (0, 0))
                        tile.paste(pil.transpose(Image.FLIP_LEFT_RIGHT), (w, 0))
                        tile.paste(pil.transpose(Image.FLIP_TOP_BOTTOM), (0, h))
                        tile.paste(pil.transpose(Image.ROTATE_180), (w, h))
                    import skia
                    arr = np.ascontiguousarray(np.asarray(tile))
                    R._img_cache[(id(swf_obj), fs.bitmap_id)] = skia.Image.fromarray(
                        arr, colorType=skia.ColorType.kRGBA_8888_ColorType, alphaType=skia.AlphaType.kUnpremul_AlphaType)
                    m = fs.matrix
                    fs = copy.copy(fs)
                    fs.kind = 0x40  # repeating, smoothed
                    fs.matrix = S.Matrix(texel_twips, 0.0, 0.0, texel_twips, m.tx, m.ty)
                    changed = True
                    done.append({"bitmap": fs.bitmap_id, "taille": list(pil.size), "raccord": "natif" if seamless else "miroir"})
                    if os.environ.get("RD_DEBUG"):
                        print("DBG retile", fs.bitmap_id, pil.size, "seamless", seamless, "kind", hex(fs.kind), "texel_twips %.3f" % texel_twips, "inst", inst_scale, "swf", id(swf_obj))
            fills.append((fs, contours))
        if changed:
            clean = copy.copy(shape)
            clean.fills = fills
            ch.char = clean
    return done


def render_background(sym: str, W: int, H: int, exclude=(), detail_max: float = BG_DETAIL_MAX, report=None,
                      texel_px: float = BG_BITMAP_PX) -> Image.Image:
    """Render a full-map background symbol (g1/g2 'backgroundNum' art) scaled to cover the canvas.
    `exclude`: character ids of sub-elements left out. In the client these backgrounds are mostly hidden
    under the map's ground tiles and objects; some of their details (eyes peeking out, small critters)
    only make sense under a bush and look like stray fragments once the background is shown in full."""
    import skia
    stem, s_id = sym.split("_", 1)
    swf_obj = B.get_swf(B.CLIPS / "gfx" / f"{stem}.swf")
    lib = R.Library()
    lib.add(swf_obj)
    pl = R.Player(lib)
    root = pl.root_instance(s_id)
    for d, ch in list(root.children.items()):
        if ch.cid in set(exclude):
            root.children.pop(d)
    removed = strip_background_details(root, detail_max) if detail_max > 0 else []
    if report is not None:
        report.extend(removed)
    # measure the art at a small scale, then scale it so it covers the whole battlefield
    probe = 0.25
    R.CURRENT_PX_PER_TWIP[0] = probe / 20
    surf = skia.Surface(1200, 900)
    surf.getCanvas().clear(skia.ColorTRANSPARENT)  # raster surfaces are not zeroed: garbage skewed the measure
    R.draw_instance(surf.getCanvas(), root, S.Matrix(probe / 20, 0, 0, probe / 20, 600, 450), S.CX_IDENTITY, probe / 20)
    a = surf.makeImageSnapshot().toarray(colorType=skia.ColorType.kRGBA_8888_ColorType)
    ys, xs = np.where(a[:, :, 3] > 200)
    bw, bh = (xs.max() - xs.min()) / probe, (ys.max() - ys.min()) / probe
    cx, cy = ((xs.max() + xs.min()) / 2 - 600) / probe, ((ys.max() + ys.min()) / 2 - 450) / probe
    scale = max(W / bw, H / bh) * 1.01
    px = scale / 20
    retile_bitmaps(root, swf_obj, px, texel_px)
    R.CURRENT_PX_PER_TWIP[0] = px
    surf = skia.Surface(W, H)
    surf.getCanvas().clear(skia.ColorTRANSPARENT)
    R.draw_instance(surf.getCanvas(), root, S.Matrix(px, 0, 0, px, W / 2 - cx * scale, H / 2 - cy * scale), S.CX_IDENTITY, px)
    a = surf.makeImageSnapshot().toarray(colorType=skia.ColorType.kRGBA_8888_ColorType,
                                          alphaType=skia.AlphaType.kUnpremul_AlphaType)
    print("background", sym, "scale", round(scale, 2))
    # explicit copy: the array may still reference the surface's memory, which is released with it
    return Image.fromarray(np.array(a, copy=True), "RGBA")


# ------------------------------------------------------------------ geometry
def in_poly(x, y, poly):
    inside = False
    for (x0, y0), (x1, y1) in zip(poly, poly[1:] + poly[:1]):
        if (y0 > y) != (y1 > y) and x < x0 + (y - y0) * (x1 - x0) / (y1 - y0):
            inside = not inside
    return inside


def seg_dist(p, a, b):
    ab = (b[0] - a[0], b[1] - a[1])
    t = max(0.0, min(1.0, ((p[0] - a[0]) * ab[0] + (p[1] - a[1]) * ab[1]) / max(ab[0] ** 2 + ab[1] ** 2, 1e-6)))
    q = (a[0] + ab[0] * t, a[1] + ab[1] * t)
    return math.hypot(p[0] - q[0], p[1] - q[1])


def path_dist(p, paths):
    return min(seg_dist(p, pts[i], pts[i + 1]) for pts in paths for i in range(len(pts) - 1))


def value_noise(w, h, cell, rng):
    gw, gh = w // cell + 2, h // cell + 2
    g = rng.random((gh, gw))
    ys, xs = np.mgrid[0:h, 0:w]
    fx, fy = xs / cell, ys / cell
    x0, y0 = fx.astype(int), fy.astype(int)
    tx, ty = fx - x0, fy - y0
    tx, ty = tx * tx * (3 - 2 * tx), ty * ty * (3 - 2 * ty)
    a = g[y0, x0] * (1 - tx) + g[y0, x0 + 1] * tx
    b = g[y0 + 1, x0] * (1 - tx) + g[y0 + 1, x0 + 1] * tx
    return a * (1 - ty) + b * ty


def auto_slots(paths, offset, spacing):
    """Build slots on both sides of every road segment, kept clear of all roads and of each other."""
    cands = []
    for pts in paths:
        for i in range(len(pts) - 1):
            a, b = pts[i], pts[i + 1]
            L = math.dist(a, b)
            nx, ny = -(b[1] - a[1]) / L, (b[0] - a[0]) / L
            k = max(1, int(L / 300))
            for j in range(k):
                t = (j + 0.5) / k
                x, y = a[0] + (b[0] - a[0]) * t, a[1] + (b[1] - a[1]) * t
                for side in (-1, 1):
                    cands.append((x + nx * offset * side, y + ny * offset * side * 0.8))
    out = []
    for x, y in cands:
        if not (140 < x < LAYOUT[0] - 120 and 190 < y < LAYOUT[1] - 120):
            continue
        if x < 330 and y > LAYOUT[1] - 260:  # keep the spell bar clear
            continue
        if path_dist((x, y), paths) < offset * 0.78:
            continue
        if all(math.hypot(x - ox, y - oy) >= spacing for ox, oy in out):
            out.append((x, y))
    return out


# ------------------------------------------------------------------ composition
OCC = 8  # layout px per occupancy cell

# The build slab drawn by the game over the map (game/src/battle/build_slot.gd: tile g1_293, 604x417 texels,
# anchor 299,157, top face 582 texels shown 176 px wide). Its box relative to the slot, layout px.
SLAB_K = 176.0 / 582.0
SLAB_BOX = (-299 * SLAB_K, -157 * SLAB_K, (604 - 299) * SLAB_K, (417 - 157) * SLAB_K)
SLAB_MARGIN = 14.0


def slab_boxes(slots):
    return [(sx + SLAB_BOX[0] - SLAB_MARGIN, sy + SLAB_BOX[1] - SLAB_MARGIN,
             sx + SLAB_BOX[2] + SLAB_MARGIN, sy + SLAB_BOX[3] + SLAB_MARGIN) for sx, sy in slots]


def tile_box(meta, size, x, y, flip=False):
    """Screen box (layout px) of a rendered tile placed at x, y."""
    w, h = size
    ox, oy = meta["o"]
    if flip:
        ox = w - ox
    return (x - ox / D, y - oy / D, x + (w - ox) / D, y + (h - oy) / D)


def boxes_overlap(a, b):
    return a[0] < b[2] and b[0] < a[2] and a[1] < b[3] and b[1] < a[3]


def decor_occupancy(decor, workers):
    """Boolean grid (LAYOUT / OCC) of the opaque pixels of the hand-placed decor, slightly dilated."""
    from PIL import ImageFilter
    need = sorted({(p[2], p[3]) for p in decor})
    with ProcessPoolExecutor(workers) as ex:
        metas = {(s, f): mm for s, f, mm in ex.map(job_tile, need)}
    mask = Image.new("L", ((FULL[2] - FULL[0]) // OCC + 1, (FULL[3] - FULL[1]) // OCC + 1), 0)
    for layer, ys, sym, frame, x, y, flip, cat in decor:
        im = Image.open(B.GEN / "decor" / f"{sym}@{frame}.png").getchannel("A")
        o = metas[(sym, frame)]["o"]
        if flip[0]:
            im = im.transpose(Image.FLIP_LEFT_RIGHT)
            o = [im.width - o[0], o[1]]
        k = 1.0 / (D * OCC)
        small = im.resize((max(1, int(im.width * k)), max(1, int(im.height * k))), Image.BILINEAR)
        small = small.point(lambda v: 255 if v > 90 else 0)
        mask.paste(255, (int((x - FULL[0] - o[0] / D) / OCC), int((y - FULL[1] - o[1] / D) / OCC)), small)
    mask = mask.filter(ImageFilter.MaxFilter(5))
    return np.array(mask) > 0


def write_inventory(map_id, m, c, inventory, bg_removed=()):
    """Every element of the composed map: id, image, position, layer, category, screen box (layout px).
    Flags what usually betrays an assembly error: tiny fragments, elements outside the screen,
    vegetation or rocks whose base lies inside a building."""
    decor = [e for e in inventory if e["categorie"] == "decor"]
    for e in inventory:
        flags = []
        b = e["boite"]
        w, h = b[2] - b[0], b[3] - b[1]
        if e["categorie"] in ("decor", "trees", "bushes", "rocks") and w * h < 900:
            flags.append("fragment ? (%dx%d)" % (w, h))
        if b[2] < FULL[0] or b[0] > FULL[2] or b[3] < FULL[1] or b[1] > FULL[3]:
            flags.append("hors écran")
        if e["categorie"] in ("trees", "bushes", "rocks"):
            for d in decor:
                db = d["boite"]
                if db[0] + 20 < e["x"] < db[2] - 20 and d["y"] - 0.5 * (db[3] - db[1]) < e["y"] < db[3] - 10                         and (db[2] - db[0]) > 300:
                    flags.append("dans la boîte de " + d["id"])
        if flags:
            e["alertes"] = flags
    out = B.ROOT / "audit" / "maps" / f"{map_id}_inventaire.json"
    out.parent.mkdir(parents=True, exist_ok=True)
    counts = {}
    for e in inventory:
        counts[e["categorie"]] = counts.get(e["categorie"], 0) + 1
    out.write_text(json.dumps({"carte": map_id, "fond": c.get("background"),
                               "fond_exclus": c.get("background_exclude", []),
                               "fond_details_retires": len(bg_removed),
                               "fond_details": sorted({(r["forme"], tuple(r["couleur"])) for r in bg_removed}),
                               "compte": counts, "alertes": sum(1 for e in inventory if "alertes" in e),
                               "elements": inventory}, ensure_ascii=False, indent=1), encoding="utf-8")
    print("inventaire:", out, counts, "alertes:", sum(1 for e in inventory if "alertes" in e))


def _alpha_hits(sym, frame, flip, x, y, box, meta=None):
    """Opaque pixels of a placed tile inside a layout-px box."""
    im = Image.open(B.GEN / "decor" / f"{sym}@{frame}.png")
    meta = meta or json.loads((B.GEN / "decor" / f"{sym}@{frame}.json").read_text())
    tb = tile_box(meta, im.size, x, y, flip)
    if not boxes_overlap(tb, box):
        return 0
    a = np.asarray(im)[:, :, 3]
    if flip:
        a = a[:, ::-1]
    x0, y0 = int((box[0] - tb[0]) * D), int((box[1] - tb[1]) * D)
    x1, y1 = int((box[2] - tb[0]) * D), int((box[3] - tb[1]) * D)
    sub = a[max(0, y0):max(0, y1), max(0, x0):max(0, x1)]
    return int((sub > 40).sum())


def ground_dist(p, paths):
    """Distance to the nearest road measured on the ground: the iso view halves vertical distances."""
    best = 1e9
    for pts in paths:
        for i in range(len(pts) - 1):
            a, b = pts[i], pts[i + 1]
            best = min(best, seg_dist((p[0], p[1] * 2), (a[0], a[1] * 2), (b[0], b[1] * 2)))
    return best


SLOT_DIST_TOL = 12.0  # ground px: every slab stands at the same distance from the road (EX-104)


def clear_slots_of_decor(slots, decor, paths, workers, spacing=230, rivers=(), seas=()):
    """A build slot whose slab would cover a hand-placed element (pixel test) moves to the nearest free
    spot at the same ground distance from the road (all slabs keep the standard distance), away from the
    other slots and the screen edges; the decoration is never sacrificed for a slot."""
    with ProcessPoolExecutor(workers) as ex:
        list(ex.map(job_tile, sorted({(d["t"], d.get("frame", 0)) for d in decor})))
    out = []

    def hits(px, py):
        box = slab_boxes([(px, py)])[0]
        return sum(_alpha_hits(d["t"], d.get("frame", 0), d.get("flip", False), d["x"], d["y"], box) for d in decor)

    for n, (sx, sy) in enumerate(slots):
        others = out + list(slots[n + 1:])
        if hits(sx, sy) == 0 and river_dist((sx, sy), rivers) >= 110 and not in_sea((sx, sy), seas, 100):
            out.append((sx, sy))
            continue
        d0 = ground_dist((sx, sy), paths)
        best = None
        for r in range(10, 701, 10):
            for k in range(48):
                a = k * math.pi / 24
                px, py = sx + math.cos(a) * r, sy + math.sin(a) * r * 0.5
                if not (140 < px < LAYOUT[0] - 120 and 190 < py < LAYOUT[1] - 120):
                    continue
                if px < 330 and py > LAYOUT[1] - 260:
                    continue
                if abs(ground_dist((px, py), paths) - d0) > SLOT_DIST_TOL:
                    continue
                if any(math.hypot(px - ox, py - oy) < spacing * 0.75 for ox, oy in others):
                    continue
                if river_dist((px, py), rivers) < 110 or in_sea((px, py), seas, 100):
                    continue
                if hits(px, py) > 0:
                    continue
                best = (px, py)
                break
            if best:
                break
        print("emplacement %s déplacé vers %s (il recouvrait un décor)" % ((round(sx), round(sy)), best and (round(best[0]), round(best[1]))))
        if best:
            out.append(best)
    return out


def low_pass(img, cell_px):
    """Keeps a painting's colours and broad light (box-averaged over cell_px, smooth bicubic return) and
    drops its grain: the client's ground paintings, repeated at 2.2x their resolution, turned into a
    blurry mush with JPEG blotches at 1:1; the grain is redrawn in vector by texture_ground (EX-131)."""
    w, h = img.size
    small = img.resize((max(2, int(w / cell_px)), max(2, int(h / cell_px))), Image.BOX)
    return small.resize((w, h), Image.BICUBIC)


def texture_ground(canvas, road_mask, road_paths, rng, ox, oy, grass_mask=None, road_grain=True):
    """Vector material over the flat grass and road (EX-109): soft light/shade variations, little
    pebbles and faint wheel ruts on the road, short grass blades and a contact shade along the road
    edges on the meadow. Drawn with Skia straight into the opaque canvas, in the client's flat style."""
    import skia
    from PIL import ImageFilter
    W, H = canvas.size
    arr = np.array(canvas.convert("RGBA"))
    road = np.asarray(road_mask, dtype=np.float32) / 255.0
    nrng = np.random.default_rng(rng.randrange(1 << 30))

    def noise(cell):
        g = value_noise(max(2, W // 16), max(2, H // 16), max(2, cell // 16), nrng)
        return np.asarray(Image.fromarray((g * 255).astype(np.uint8)).resize((W, H), Image.BICUBIC), dtype=np.float32) / 255.0

    n = noise(int(220 * D)) * 0.65 + noise(int(60 * D)) * 0.35
    # meadow: +-6 % light, a touch warmer where lighter; road: +-9 %
    k = 1.0 + (n - 0.5) * 2.0 * (0.06 * (1.0 - road) + 0.09 * road)
    rgb = arr[:, :, :3].astype(np.float32) * k[:, :, None]
    rgb[:, :, 0] += (n - 0.5) * 10.0 * (1.0 - road)
    # contact shade: grass just outside the road is slightly darker (the road sits a little lower)
    halo = np.asarray(road_mask.filter(ImageFilter.GaussianBlur(10 * D)), dtype=np.float32) / 255.0
    rgb *= (1.0 - 0.10 * np.clip(halo - road, 0.0, 1.0) * 2.0)[:, :, None]
    arr[:, :, :3] = np.clip(rgb, 0, 255).astype(np.uint8)
    arr = np.ascontiguousarray(arr)

    surf = skia.Surface(arr, colorType=skia.kRGBA_8888_ColorType, alphaType=skia.kPremul_AlphaType)
    cv = surf.getCanvas()
    paint = skia.Paint(AntiAlias=True)

    # wheel ruts: two faint broken lines following each road
    rut = skia.Paint(AntiAlias=True, Style=skia.Paint.kStroke_Style, StrokeWidth=5 * D,
                     StrokeCap=skia.Paint.kRound_Cap, Color=skia.Color4f(0.32, 0.22, 0.12, 0.16).toColor())
    rut.setPathEffect(skia.DashPathEffect.Make([70 * D, 26 * D, 30 * D, 40 * D], rng.uniform(0, 100)))
    for pts in road_paths:
        for side in (-1, 1):
            path = skia.Path()
            for i, (x, y) in enumerate(pts):
                a0 = pts[max(i - 1, 0)]
                a1 = pts[min(i + 1, len(pts) - 1)]
                dx, dy = a1[0] - a0[0], a1[1] - a0[1]
                L = math.hypot(dx, dy) or 1.0
                nx, ny = -dy / L, dx / L
                px, py = (x + nx * 20 * side) * D + ox, (y + ny * 10 * side) * D + oy
                path.moveTo(px, py) if i == 0 else path.lineTo(px, py)
            cv.drawPath(path, rut)

    def on_road(x, y):
        xi, yi = int(x), int(y)
        return road_grain and 0 <= xi < W and 0 <= yi < H and road[yi, xi] > 0.9

    # pebbles: a light stone, its shade and a highlight
    for _ in range(int(W * H / (D * D) / 9000)):
        x, y = rng.uniform(0, W), rng.uniform(0, H)
        if not on_road(x, y):
            continue
        rx = rng.uniform(2.5, 6.5) * D
        ry = rx * rng.uniform(0.5, 0.7)
        tone = rng.uniform(0.72, 0.9)
        paint.setColor(skia.Color4f(0.25, 0.17, 0.09, 0.35).toColor())
        cv.drawOval(skia.Rect(x - rx, y - ry + ry * 0.5, x + rx, y + ry + ry * 0.5), paint)
        paint.setColor(skia.Color4f(tone, tone * 0.9, tone * 0.74, 0.95).toColor())
        cv.drawOval(skia.Rect(x - rx, y - ry, x + rx, y + ry), paint)
        paint.setColor(skia.Color4f(1, 0.97, 0.88, 0.55).toColor())
        cv.drawOval(skia.Rect(x - rx * 0.55, y - ry * 0.8, x + rx * 0.15, y - ry * 0.1), paint)

    def blob(cx, cy, r, color):
        """Smooth irregular flat shape (iso-flattened), the client's cel-shaded ground patches."""
        n = 9
        pts = []
        for k in range(n):
            ang = k * math.tau / n
            rr = r * rng.uniform(0.7, 1.15)
            pts.append((cx + math.cos(ang) * rr, cy + math.sin(ang) * rr * 0.5))
        path = skia.Path()
        mid = lambda p0, p1: ((p0[0] + p1[0]) / 2, (p0[1] + p1[1]) / 2)
        path.moveTo(*mid(pts[-1], pts[0]))
        for k in range(n):
            m = mid(pts[k], pts[(k + 1) % n])
            path.quadTo(pts[k][0], pts[k][1], m[0], m[1])
        path.close()
        paint.setColor(color.toColor())
        cv.drawPath(path, paint)

    gm = np.asarray(grass_mask, dtype=np.float32) / 255.0 if grass_mask is not None else None

    def on_grass(x, y):
        xi, yi = int(x), int(y)
        if not (0 <= xi < W and 0 <= yi < H):
            return False
        if gm is not None:
            return gm[yi, xi] > 0.9
        return road[yi, xi] < 0.05 and halo[yi, xi] < 0.5

    area = W * H / (D * D)
    # flat light/shade patches: the paintings' mid-frequency texture is gone (low-pass), these give the
    # ground its painted variation back with clean edges (EX-131)
    for _ in range(int(area / 26000)):
        x, y = rng.uniform(0, W), rng.uniform(0, H)
        if on_grass(x, y):
            light = rng.random() < 0.5
            blob(x, y, rng.uniform(40, 110) * D, skia.Color4f(0.95, 1.0, 0.6, 0.07) if light else skia.Color4f(0.1, 0.3, 0.05, 0.06))
        elif on_road(x, y):
            light = rng.random() < 0.45
            blob(x, y, rng.uniform(25, 60) * D, skia.Color4f(1.0, 0.9, 0.7, 0.08) if light else skia.Color4f(0.25, 0.15, 0.07, 0.08))
    # road grain: crisp specks and short cracks
    for _ in range(int(area / 700)):
        x, y = rng.uniform(0, W), rng.uniform(0, H)
        if not on_road(x, y):
            continue
        light = rng.random() < 0.4
        paint.setColor((skia.Color4f(0.93, 0.83, 0.64, 0.55) if light else skia.Color4f(0.27, 0.18, 0.1, 0.4)).toColor())
        r = rng.uniform(0.8, 1.8) * D
        cv.drawOval(skia.Rect(x - r, y - r * 0.6, x + r, y + r * 0.6), paint)
    crack = skia.Paint(AntiAlias=True, Style=skia.Paint.kStroke_Style, StrokeCap=skia.Paint.kRound_Cap,
                       StrokeWidth=1.4 * D, Color=skia.Color4f(0.25, 0.16, 0.08, 0.32).toColor())
    for _ in range(int(area / 14000)):
        x, y = rng.uniform(0, W), rng.uniform(0, H)
        if not on_road(x, y):
            continue
        path = skia.Path()
        path.moveTo(x, y)
        for k in range(rng.choice((2, 3))):
            x += rng.uniform(-9, 9) * D
            y += rng.uniform(-4, 4) * D
            path.lineTo(x, y)
        cv.drawPath(path, crack)
    # meadow flowers: tiny three-dot clovers, white, yellow and pink, sparse
    for _ in range(int(area / 9000)):
        x, y = rng.uniform(0, W), rng.uniform(0, H)
        if not on_grass(x, y):
            continue
        col = rng.choice([skia.Color4f(1, 1, 0.94, 0.85), skia.Color4f(1, 0.88, 0.3, 0.85), skia.Color4f(1, 0.75, 0.85, 0.8)])
        paint.setColor(col.toColor())
        for k in range(3):
            ang = k * math.tau / 3 + 0.3
            cv.drawCircle(x + math.cos(ang) * 1.8 * D, y + math.sin(ang) * 1.0 * D, 1.4 * D, paint)
        paint.setColor(skia.Color4f(0.95, 0.7, 0.2, 0.9).toColor())
        cv.drawCircle(x, y, 0.8 * D, paint)

    # grass blades: small tufts of two or three curved strokes, three greens
    blade = skia.Paint(AntiAlias=True, Style=skia.Paint.kStroke_Style, StrokeCap=skia.Paint.kRound_Cap)
    for _ in range(int(W * H / (D * D) / 1100)):
        x, y = rng.uniform(0, W), rng.uniform(0, H)
        if (gm is not None and not on_grass(x, y)) or on_road(x, y) or (gm is None and 0 <= int(y) < H and 0 <= int(x) < W and halo[int(y), int(x)] > 0.5):
            continue
        tone = rng.random()
        c = (skia.Color4f(0.18, 0.36, 0.08, 0.42) if tone < 0.5 else
             skia.Color4f(0.36, 0.58, 0.12, 0.45) if tone < 0.75 else skia.Color4f(0.82, 0.93, 0.42, 0.45))
        blade.setColor(c.toColor())
        blade.setStrokeWidth(rng.uniform(1.6, 2.4) * D)
        for j in range(rng.choice((2, 3, 3))):
            h = rng.uniform(6, 12) * D
            lean = rng.uniform(-0.6, 0.6) + (j - 1) * 0.45
            path = skia.Path()
            bx = x + (j - 1) * 2.2 * D
            path.moveTo(bx, y)
            path.quadTo(bx + lean * h * 0.2, y - h * 0.6, bx + lean * h * 0.6, y - h)
            cv.drawPath(path, blade)
    del surf
    return Image.fromarray(arr, "RGBA")


def road_cells(road_paths, road_half):
    """Centres of the isometric road cells (same rule as the painted road)."""
    out = []
    r0, r1 = int(FULL[1] / (CELL_H / 2)) - 4, int(FULL[3] / (CELL_H / 2)) + 6
    c0, c1 = int(FULL[0] / CELL_W) - 3, int(FULL[2] / CELL_W) + 4
    for r in range(r0, r1):
        for col in range(c0, c1):
            x, y = col * CELL_W + (CELL_W / 2 if r % 2 else 0), r * CELL_H / 2
            if path_dist((x, y), road_paths) < road_half:
                out.append((x, y))
    return out


def to_iso(x, y):
    """Screen -> isometric ground axes, in cells: the iso diamonds (road cells, slab top) become squares."""
    return x / CELL_W + y / CELL_H, y / CELL_H - x / CELL_W


SLAB_HALF_ISO = 0.71   # slab top face (180 x 92 px) half side, iso units
CELL_HALF_ISO = 0.51   # painted road cell half side (diamonds drawn at 1.02)
SLOT_GAP_ISO = 0.32    # wanted edge-to-edge grass gap between a slab and the road (EX-120), ~40 px


SLAB_DEPTH_PX = 20.0  # plinth + contact shadow below the top face (game/src/battle/build_slot.gd DEPTH)


def slab_gap(x, y, cells_iso):
    """Edge-to-edge distance between the visible slab (top face and the plinth below it) and the road.
    Measuring the top face alone left the slabs north of a road visually closer to it than the others:
    their plinth faces the road."""
    return min(_square_gap(x, y, cells_iso), _square_gap(x, y + SLAB_DEPTH_PX, cells_iso))


def _square_gap(x, y, cells_iso):
    """Edge-to-edge distance (iso units, Euclidean on the ground) between a slab top at x, y and the road
    (negative when they overlap). cells_iso: (n, 2) array of road cell centres in iso units."""
    u, v = to_iso(x, y)
    s = SLAB_HALF_ISO + CELL_HALF_ISO
    du = np.abs(u - cells_iso[:, 0]) - s
    dv = np.abs(v - cells_iso[:, 1]) - s
    out = np.hypot(np.maximum(du, 0.0), np.maximum(dv, 0.0))
    inside = (du <= 0) & (dv <= 0)
    out = np.where(inside, np.maximum(du, dv), out)
    return float(out.min())


def faces_road_side(x, y, cells_iso, gap):
    """True when the nearest road is a straight edge facing the slab (a parallel strip of grass), not a
    corner seen diagonally: a slab off a bend looked farther from the road than the others."""
    return _faces(x, y, cells_iso, gap) or _faces(x, y + SLAB_DEPTH_PX, cells_iso, gap)


def _faces(x, y, cells_iso, gap):
    u, v = to_iso(x, y)
    s = SLAB_HALF_ISO + CELL_HALF_ISO
    du = np.abs(u - cells_iso[:, 0]) - s
    dv = np.abs(v - cells_iso[:, 1]) - s
    side = np.where(np.minimum(du, dv) <= 0.0, np.maximum(du, dv), 1e9)
    return float(side.min()) <= gap + 0.04


def standardize_slots(slots, cells, decor, spacing, tol=0.015, rivers=(), seas=(), fields=()):
    """Every slab at the same edge gap from the road (EX-120): each slot moves to the nearest position
    whose gap is SLOT_GAP_ISO +- tol, off the hand-placed decor and away from the other slots."""
    cells_iso = np.array([to_iso(x, y) for x, y in cells])

    def hits(px, py):
        box = slab_boxes([(px, py)])[0]
        return sum(_alpha_hits(d["t"], d.get("frame", 0), d.get("flip", False), d["x"], d["y"], box) for d in decor)

    out = []
    for n, (sx, sy) in enumerate(slots):
        others = out + list(slots[n + 1:])
        best = None
        for r in range(0, 401, 6):
            ring = [(sx, sy)] if r == 0 else [(sx + math.cos(k * math.pi / 30) * r, sy + math.sin(k * math.pi / 30) * r * 0.5) for k in range(60)]
            ring.sort(key=lambda p: abs(slab_gap(p[0], p[1], cells_iso) - SLOT_GAP_ISO))
            for px, py in ring:
                g = slab_gap(px, py, cells_iso)
                if abs(g - SLOT_GAP_ISO) > tol:
                    break
                if not faces_road_side(px, py, cells_iso, g):
                    continue
                if river_dist((px, py), rivers) < 110 or in_sea((px, py), seas, 100):
                    continue
                if not (140 < px < LAYOUT[0] - 120 and 190 < py < LAYOUT[1] - 120):
                    continue
                if px < 330 and py > LAYOUT[1] - 260:
                    continue
                if any(math.hypot(px - ox, py - oy) < spacing * 0.75 for ox, oy in others):
                    continue
                if hits(px, py) > 0:
                    continue
                if any(abs(px - fd["x"]) / (fd["w"] + 110) + abs(py - fd["y"]) / (fd["h"] + 120) <= 1.0 for fd in fields):
                    continue
                best = (px, py)
                break
            if best:
                break
        if best is None:
            print("emplacement %s : aucune position à l'écart standard, retiré" % ((round(sx), round(sy)),))
            continue
        out.append(best)
    for x, y in out:
        print("dalle (%d, %d) écart %.3f" % (x, y, slab_gap(x, y, cells_iso)))
    return out


def _cell_mask(cells, center, W, H, ox, oy, k=0.51):
    mask = Image.new("L", (W, H), 0)
    md = ImageDraw.Draw(mask)
    hw, hh = CELL_W * D * k, CELL_H * D * k
    for (r, col) in cells:
        x, y = center(r, col)
        x, y = x * D + ox, y * D + oy
        md.polygon([(x, y - hh), (x + hw, y), (x, y + hh), (x - hw, y)], fill=255)
    return mask


def paint_paved(grass_canvas, c, road, grass_cells, center, rng, W, H, ox, oy):
    """Tainéla's ground (EX-134): pale cream flagstones laid along the isometric axes, irregular islands
    of grass (whole cells, stepped edges like the client's maps), and the road in opus incertum (beige
    irregular stones in light mortar). Colours from the client's paintings (g1_106 paving, g1_222 grass,
    low-passed); every joint and stone is vector."""
    import skia
    pave = low_pass(render_background(c.get("pave_fill", "g1_106"), W, H), 48 * D)
    gmask = _cell_mask(grass_cells, center, W, H, ox, oy)
    rmask = _cell_mask(road, center, W, H, ox, oy)
    arr = np.ascontiguousarray(np.array(pave.convert("RGBA")))
    g = np.asarray(gmask) > 127
    rd = np.asarray(rmask) > 127
    surf = skia.Surface(arr, colorType=skia.kRGBA_8888_ColorType, alphaType=skia.kPremul_AlphaType)
    cv = surf.getCanvas()
    joints = c.get("pave_joints", True)
    # large flagstones (1.5 cells) along both isometric axes: a dark joint with a light bevel beside it
    joint = skia.Paint(AntiAlias=True, Style=skia.Paint.kStroke_Style, StrokeWidth=1.8 * D,
                       Color=skia.Color4f(0.52, 0.44, 0.33, 0.30).toColor())
    bevel = skia.Paint(AntiAlias=True, Style=skia.Paint.kStroke_Style, StrokeWidth=1.4 * D,
                       Color=skia.Color4f(1.0, 0.98, 0.92, 0.45).toColor())
    step = CELL_W * D * 1.5
    for k in (range(-80, 120) if joints else ()):
        for sign in (1, -1):
            x0 = k * step + (CELL_W * D * 0.5 if sign < 0 else 0.0)
            for pnt, dx in ((joint, 0.0), (bevel, 2.2 * D)):
                path = skia.Path()
                path.moveTo(x0 + dx, 0)
                path.lineTo(x0 + dx + sign * H * 2.0 * (CELL_W / CELL_H) / 2.0, H)
                cv.drawPath(path, pnt)
    tint = skia.Paint(AntiAlias=True)
    for _ in range(int(W * H / (D * D) / 9000) if joints else 0):
        x, y = rng.uniform(0, W), rng.uniform(0, H)
        xi, yi = int(x), int(y)
        if g[yi, xi] or rd[yi, xi]:
            continue
        w, h = CELL_W * D * 0.37, CELL_H * D * 0.37
        tone = rng.choice([skia.Color4f(1, 0.97, 0.9, 0.35), skia.Color4f(0.75, 0.66, 0.5, 0.18), skia.Color4f(0.62, 0.68, 0.45, 0.16)])
        tint.setColor(tone.toColor())
        path = skia.Path()
        path.moveTo(x, y - h); path.lineTo(x + w, y); path.lineTo(x, y + h); path.lineTo(x - w, y); path.close()
        cv.drawPath(path, tint)
    # grass islands over the paving (after the joints: the flagstone grid must not show through)
    ga = (np.asarray(gmask, dtype=np.float32) / 255.0)[:, :, None]
    gr = np.asarray(grass_canvas.convert("RGBA"), dtype=np.float32)
    arr[:, :, :3] = (arr[:, :, :3] * (1 - ga) + gr[:, :, :3] * ga).astype(np.uint8)
    # opus incertum on the road: light mortar, then irregular beige stones
    rlayer = np.zeros_like(arr)
    if c.get("road_style") == "dirt":
        # a packed-earth track (beach paths): the client's dirt painting, colour only, grain in vector
        rlayer[:] = np.asarray(low_pass(render_background(c.get("road_fill", "g1_253"), W, H), 40 * D).convert("RGBA"))
    rsurf = skia.Surface(rlayer, colorType=skia.kRGBA_8888_ColorType, alphaType=skia.kPremul_AlphaType)
    rc = rsurf.getCanvas()
    if c.get("road_style") != "dirt":
        rc.clear(skia.Color4f(0.93, 0.88, 0.78, 1.0).toColor())
    stone = skia.Paint(AntiAlias=True)
    edge = skia.Paint(AntiAlias=True, Style=skia.Paint.kStroke_Style, StrokeWidth=1.2 * D,
                      Color=skia.Color4f(0.55, 0.45, 0.32, 0.45).toColor())
    sp = 17 * D
    ys = np.arange(0, H + sp, sp * 0.5)
    for j, yy in enumerate(ys if c.get("road_style") != "dirt" else []):
        for xx in np.arange(-sp, W + sp, sp):
            cx = xx + (sp / 2 if j % 2 else 0) + rng.uniform(-3, 3) * D
            cy = yy + rng.uniform(-1.5, 1.5) * D
            xi, yi = int(min(max(cx, 0), W - 1)), int(min(max(cy, 0), H - 1))
            if not rd[yi, xi]:
                continue
            n = rng.choice((5, 6, 6, 7))
            rr = sp * rng.uniform(0.42, 0.55)
            path = skia.Path()
            for k in range(n):
                a = k * math.tau / n + rng.uniform(-0.25, 0.25)
                px, py = cx + math.cos(a) * rr * rng.uniform(0.8, 1.1), cy + math.sin(a) * rr * 0.55 * rng.uniform(0.8, 1.1)
                path.moveTo(px, py) if k == 0 else path.lineTo(px, py)
            path.close()
            v = rng.uniform(0.0, 1.0)
            stone.setColor(skia.Color4f(0.80 - 0.10 * v, 0.70 - 0.10 * v, 0.55 - 0.08 * v, 1.0).toColor())
            rc.drawPath(path, stone)
            rc.drawPath(path, edge)
    del rsurf
    rl = rlayer.astype(np.float32)
    if c.get("road_tint"):
        # a darker road where the paving around it is pale (Kitsounes: light stones on light flagstones, EX-315)
        rl[:, :, :3] *= np.array(c["road_tint"], dtype=np.float32)
    a = (np.asarray(rmask, dtype=np.float32) / 255.0)[:, :, None]
    arr[:, :, :3] = (arr[:, :, :3] * (1 - a) + rl[:, :, :3] * a).astype(np.uint8)
    del surf
    out = Image.fromarray(arr, "RGBA")
    # grass grain only on the islands, road grain only on the road (texture_ground with explicit masks)
    return texture_ground(out, rmask, [], rng, ox, oy, grass_mask=gmask, road_grain=c.get("road_style") == "dirt")


def draw_river(canvas, river, ox, oy):
    """A small river in the client's flat style (EX-132, Tainéla's mill stream): earthy banks, two
    blues, a light current line and short foam dashes. river: {"points": [[x, y]...], "width": px}."""
    import skia
    arr = np.ascontiguousarray(np.array(canvas.convert("RGBA")))
    surf = skia.Surface(arr, colorType=skia.kRGBA_8888_ColorType, alphaType=skia.kPremul_AlphaType)
    cv = surf.getCanvas()
    pts = [((x * D + ox), (y * D + oy)) for x, y in river["points"]]
    path = skia.Path()
    path.moveTo(*pts[0])
    for i in range(1, len(pts) - 1):  # smooth: quadratic through the midpoints
        mx, my = (pts[i][0] + pts[i + 1][0]) / 2, (pts[i][1] + pts[i + 1][1]) / 2
        path.quadTo(pts[i][0], pts[i][1], mx, my)
    path.lineTo(*pts[-1])
    w = float(river.get("width", 110)) * D

    def stroke(width, color, dash=None):
        pt = skia.Paint(AntiAlias=True, Style=skia.Paint.kStroke_Style, StrokeWidth=width,
                        StrokeCap=skia.Paint.kRound_Cap, StrokeJoin=skia.Paint.kRound_Join, Color=color.toColor())
        if dash:
            pt.setPathEffect(skia.DashPathEffect.Make(dash, 0))
        cv.drawPath(path, pt)

    rng = random.Random(int(river.get("seed", 7)))
    stroke(w + 26 * D, skia.Color4f(0.25, 0.34, 0.12, 0.25))   # damp grass
    stroke(w + 12 * D, skia.Color4f(0.50, 0.42, 0.28, 1.0))    # earth bank
    stroke(w + 4 * D, skia.Color4f(0.66, 0.58, 0.42, 1.0))     # sand rim
    stroke(w, skia.Color4f(0.24, 0.45, 0.55, 1.0))             # deep water
    stroke(w * 0.7, skia.Color4f(0.31, 0.55, 0.63, 1.0))
    stroke(w * 0.3, skia.Color4f(0.42, 0.66, 0.72, 0.7))       # lit middle
    # stones along both banks and soft reflections (no stripes)
    meas = skia.PathMeasure(path, False)
    L = meas.getLength()
    st = skia.Paint(AntiAlias=True)
    for _ in range(int(L / (14 * D))):
        d = rng.uniform(0, L)
        pos, tan = meas.getPosTan(d)
        nx, ny = -tan.y(), tan.x()
        side = rng.choice((-1, 1))
        off = (w / 2 + rng.uniform(-2, 6) * D) * side
        cx, cy = pos.x() + nx * off, pos.y() + ny * off
        r = rng.uniform(2.5, 6) * D
        v = rng.uniform(0.6, 0.85)
        st.setColor(skia.Color4f(0.2, 0.18, 0.12, 0.35).toColor())
        cv.drawOval(skia.Rect(cx - r, cy - r * 0.55 + r * 0.3, cx + r, cy + r * 0.55 + r * 0.3), st)
        st.setColor(skia.Color4f(v, v * 0.97, v * 0.9, 1.0).toColor())
        cv.drawOval(skia.Rect(cx - r, cy - r * 0.55, cx + r, cy + r * 0.55), st)
    refl = skia.Paint(AntiAlias=True, Style=skia.Paint.kStroke_Style, StrokeCap=skia.Paint.kRound_Cap,
                      StrokeWidth=2.2 * D, Color=skia.Color4f(0.85, 0.95, 1.0, 0.28).toColor())
    for _ in range(int(L / (40 * D))):
        d = rng.uniform(0, L - 30 * D)
        p0, t0 = meas.getPosTan(d)
        nx, ny = -t0.y(), t0.x()
        off = rng.uniform(-0.25, 0.25) * w
        seg = rng.uniform(10, 26) * D
        pa = (p0.x() + nx * off, p0.y() + ny * off)
        cv.drawLine(pa[0], pa[1], pa[0] + t0.x() * seg, pa[1] + t0.y() * seg, refl)
    del surf
    return Image.fromarray(arr, "RGBA")


def draw_sea(canvas, sea, ox, oy):
    """Sea along a map edge (EX-154): wet sand band, turquoise shallows getting deeper offshore, a
    foam line along the shore and a few light ripples. sea: {"points": [[x, y]...]} closed polygon."""
    import skia
    arr = np.ascontiguousarray(np.array(canvas.convert("RGBA")))
    surf = skia.Surface(arr, colorType=skia.kRGBA_8888_ColorType, alphaType=skia.kPremul_AlphaType)
    cv = surf.getCanvas()
    pts = [(x * D + ox, y * D + oy) for x, y in sea["points"]]
    path = skia.Path()
    path.moveTo(*pts[0])
    for i in range(1, len(pts)):
        a, b = pts[i - 1], pts[i]
        path.quadTo(a[0], a[1], (a[0] + b[0]) / 2, (a[1] + b[1]) / 2)
    path.close()
    rng = random.Random(int(sea.get("seed", 5)))
    for w, col in ((46 * D, skia.Color4f(0.62, 0.55, 0.40, 0.55)), (26 * D, skia.Color4f(0.55, 0.50, 0.38, 0.6))):
        cv.drawPath(path, skia.Paint(AntiAlias=True, Style=skia.Paint.kStroke_Style, StrokeWidth=w, Color=col.toColor(),
                                     StrokeJoin=skia.Paint.kRound_Join))
    cv.drawPath(path, skia.Paint(AntiAlias=True, Color=skia.Color4f(0.33, 0.72, 0.74, 1.0).toColor()))
    # deeper water offshore: the same shape shrunk toward its far side, several times
    far = sea.get("deep", [pts[0][0], pts[0][1]])
    fx, fy = far[0] * D + ox, far[1] * D + oy
    for k, col in ((0.75, skia.Color4f(0.27, 0.62, 0.70, 0.7)), (0.5, skia.Color4f(0.20, 0.50, 0.64, 0.75)), (0.28, skia.Color4f(0.15, 0.40, 0.58, 0.8))):
        m = skia.Matrix()
        m.setScale(k, k, fx, fy)
        p2 = skia.Path(path)
        p2.transform(m)
        cv.drawPath(p2, skia.Paint(AntiAlias=True, Color=col.toColor(), MaskFilter=skia.MaskFilter.MakeBlur(skia.kNormal_BlurStyle, 30 * D)))
    foam = skia.Paint(AntiAlias=True, Style=skia.Paint.kStroke_Style, StrokeWidth=4 * D, StrokeCap=skia.Paint.kRound_Cap,
                      Color=skia.Color4f(1, 1, 1, 0.75).toColor())
    foam.setPathEffect(skia.DashPathEffect.Make([60 * D, 14 * D, 25 * D, 20 * D], 0))
    cv.drawPath(path, foam)
    rip = skia.Paint(AntiAlias=True, Style=skia.Paint.kStroke_Style, StrokeWidth=2.4 * D, StrokeCap=skia.Paint.kRound_Cap,
                     Color=skia.Color4f(0.85, 0.97, 1.0, 0.35).toColor())
    xs = [p[0] for p in pts]
    ys = [p[1] for p in pts]
    for _ in range(int(len(pts) * 25)):
        x, y = rng.uniform(min(xs), max(xs)), rng.uniform(min(ys), max(ys))
        if path.contains(x, y) and path.contains(x + 30 * D, y):
            cv.drawLine(x, y, x + rng.uniform(14, 34) * D, y - rng.uniform(2, 6) * D, rip)
    del surf
    return Image.fromarray(arr, "RGBA")


def in_sea(p, seas, margin=0.0):
    for sea in seas:
        poly = sea["points"]
        x, y = p
        inside = False
        j = len(poly) - 1
        for i in range(len(poly)):
            xi, yi = poly[i]
            xj, yj = poly[j]
            if (yi > y) != (yj > y) and x < (xj - xi) * (y - yi) / (yj - yi + 1e-9) + xi:
                inside = not inside
            j = i
        if inside:
            return True
        if margin > 0 and min(seg_dist(p, poly[i - 1], poly[i]) for i in range(len(poly))) < margin:
            return True
    return False


def river_dist(p, rivers):
    return min((path_dist(p, [r["points"]]) - float(r.get("width", 110)) / 2 for r in rivers), default=1e9)


def set_field(w: int, h: int):
    """Battlefield size of the map being composed (EX-147: later maps are larger). Every placement rule
    reads LAYOUT/FULL at call time; the worker processes never use them."""
    global LAYOUT, FULL
    LAYOUT = (int(w), int(h))
    FULL = (-BLEED[0], -BLEED[1], LAYOUT[0] + BLEED[0], LAYOUT[1] + BLEED[1])


RUN_OUT = 560.0  # Level.PATH_RUN_OUT


def interactive_position(m: dict, it: dict):
    """Where the game puts an interactive element (map_interactive.gd setup): "x"/"y", or "at_path" [path id,
    fraction of the way to the exit, side offset]; None when it hangs on something else (anchor_decor)."""
    if "at_path" in it:
        pid, frac, side = it["at_path"]
        pa = next((p for p in m["paths"] if p["id"] == pid), m["paths"][0])
        pts = [tuple(map(float, q)) for q in pa["points"]]

        def unit(a, b):
            n = math.hypot(a[0] - b[0], a[1] - b[1]) or 1.0
            return ((a[0] - b[0]) / n, (a[1] - b[1]) / n)
        d0, d1 = unit(pts[0], pts[1]), unit(pts[-1], pts[-2])
        if not pa.get("start_inside", False):
            pts.insert(0, (pts[0][0] + d0[0] * RUN_OUT, pts[0][1] + d0[1] * RUN_OUT))
        pts.append((pts[-1][0] + d1[0] * RUN_OUT, pts[-1][1] + d1[1] * RUN_OUT))
        segs = [math.hypot(b[0] - a[0], b[1] - a[1]) for a, b in zip(pts, pts[1:])]
        length = sum(segs)
        off = min(length - RUN_OUT - 60.0, length) * float(frac)
        for (a, b), sl in zip(zip(pts, pts[1:]), segs):
            if off <= sl or sl == segs[-1]:
                t = off / sl if sl else 0.0
                x, y = a[0] + (b[0] - a[0]) * t, a[1] + (b[1] - a[1]) * t
                dx, dy = (b[0] - a[0]) / (sl or 1), (b[1] - a[1]) / (sl or 1)
                nx, ny = -dy, dx * 0.5
                n = math.hypot(nx, ny) or 1.0
                return (x + nx / n * float(side), y + ny / n * float(side))
            off -= sl
    if "x" in it and "y" in it:
        return (float(it["x"]), float(it["y"]))
    return None


def compose(map_id: str, debug: bool, workers: int):
    m = json.loads((B.DATA / "maps" / f"{map_id}.json").read_text(encoding="utf-8"))
    c = m["compose"]
    set_field(*m.get("field", (2560, 1440)))
    rng = random.Random(c.get("seed", 1))
    nrng = np.random.default_rng(c.get("seed", 1))
    paths = [[tuple(p) for p in pa["points"]] for pa in m["paths"]]
    # a path that starts inside the map (out of a cave, a door...) is not extended through the margin
    starts_inside = [bool(pa.get("start_inside", False)) for pa in m["paths"]]
    # the road keeps going past the entry and the exit, through the scenery margin
    road_paths = []
    for pi, pts in enumerate(paths):
        ext = list(pts)
        for a, b, at in ((pts[0], pts[1], 0), (pts[-1], pts[-2], None)):
            if at == 0 and starts_inside[pi]:
                continue
            dx, dy = a[0] - b[0], a[1] - b[1]
            n = math.hypot(dx, dy) or 1.0
            far = (a[0] + dx / n * 900, a[1] + dy / n * 900)
            ext.insert(0, far) if at == 0 else ext.append(far)
        road_paths.append(ext)
    slots = [tuple(s) for s in m["slots"]]
    noise = value_noise(LAYOUT[0] // 8, LAYOUT[1] // 8, 40, nrng)

    families = c["path"] + c.get("splotches", []) + c.get("tufts", []) + c.get("details", []) + list(c.get("fringe", {"a": "o1_86", "b": "o1_87"}).values())
    for v in c["scatter"].values():
        families += v
    families += [d["t"] for d in c["decor"]]
    counts = frame_counts(sorted(set(families)))

    if m.get("slots") == "auto" or c.get("auto_slots"):
        slots = auto_slots(paths, c.get("slot_offset", 165), c.get("slot_spacing", 230))
        slots = clear_slots_of_decor(slots, c["decor"], paths, workers, c.get("slot_spacing", 230), c.get("rivers", []), c.get("seas", []))
        slots = standardize_slots(slots, road_cells(road_paths, c.get("road_half", 92)), c["decor"], c.get("slot_spacing", 230),
                                  rivers=c.get("rivers", []), seas=c.get("seas", []), fields=c.get("fields", []))
        m["slots"] = [[round(x), round(y)] for x, y in slots]
        (B.DATA / "maps" / f"{map_id}.json").write_text(json.dumps(m, ensure_ascii=False, indent=1), encoding="utf-8", newline="\n")
        print("slots:", m["slots"])

    # every tile that may be scattered is rendered first: its real image box decides where it can go
    scatter_syms = sorted({s for v in c["scatter"].values() for s in v} | set(c.get("details", [])) |
                          {d["t"] for d in c["decor"]})
    with ProcessPoolExecutor(workers) as ex:
        tmeta = {sym: mm for sym, _, mm in ex.map(job_tile, [(s_, 0) for s_ in scatter_syms])}
    tsize = {sym: Image.open(B.GEN / "decor" / f"{sym}@0.png").size for sym in scatter_syms}
    slabs = slab_boxes(slots)
    slab_conflicts = []

    def on_slab(sym, x, y, flip=False):
        """True when the tile's image would touch a build slab (the slab is drawn over the map and
        would cut it, whether the tile stands in front of the slab or behind it)."""
        if sym not in tmeta:
            return False
        box = tile_box(tmeta[sym], tsize[sym], x, y, flip)
        return any(boxes_overlap(box, sb) for sb in slabs)

    placements = []  # (layer, y_sort, sym, frame, x, y, flip, category) ; flip = (mirror, half), half in None|"L"|"R"

    # 1. road cells on the isometric grid (the client's 53x27 cells), like a real Dofus map
    road_half = c.get("road_half", 92)
    road = set()
    r0, r1 = int(FULL[1] / (CELL_H / 2)) - 4, int(FULL[3] / (CELL_H / 2)) + 6
    c0, c1 = int(FULL[0] / CELL_W) - 3, int(FULL[2] / CELL_W) + 4

    def center(r, col):
        return (col * CELL_W + (CELL_W / 2 if r % 2 else 0), r * CELL_H / 2)

    for r in range(r0, r1):
        for col in range(c0, c1):
            if path_dist(center(r, col), road_paths) < road_half:
                road.add((r, col))

    def neighbours(r, col):
        # staggered rows: odd rows are shifted half a cell to the right
        sh = 1 if r % 2 else 0
        return {"NW": (r - 1, col - 1 + sh), "NE": (r - 1, col + sh), "SW": (r + 1, col - 1 + sh), "SE": (r + 1, col + sh)}

    if not c.get("road_fill"):
        for (r, col) in road:
            x, y = center(r, col)
            sym = rng.choice(c["path"])
            placements.append((1, y, sym, 0, x, y, (rng.random() < 0.5, None), "route"))
    elif c.get("path_rate"):
        # paved road with gaps: the cobble cells cover most of the dirt, the rest shows where the
        # meadow took the pavement back (Tainéla, "la nature reprend ses droits sur les pavés")
        for (r, col) in road:
            if rng.random() < float(c["path_rate"]):
                x, y = center(r, col)
                placements.append((1, y, rng.choice(c["path"]), 0, x, y, (rng.random() < 0.5, None), "paves"))
    # paved mode (Tainéla): the ground is pale flagstones; grass grows in irregular islands of cells,
    # never on the road; the grass fringes are then drawn on the paving around each island
    paved = c.get("ground") == "paved"
    grass_cells = set()
    if paved:
        gn = value_noise(c1 - c0 + 4, r1 - r0 + 4, int(c.get("grass_cell", 4)), nrng)
        thr = float(c.get("grass_threshold", 0.55))
        for r in range(r0, r1):
            for col in range(c0, c1):
                if (r, col) in road:
                    continue
                cx, cy = center(r, col)
                # a band of pale paving always lines the road (as in the client's Tainéla)
                if path_dist((cx, cy), road_paths) < road_half + float(c.get("grass_road_clear", 40)):
                    continue
                if gn[r - r0, col - c0] > thr and not in_sea((cx, cy), c.get("seas", []), 60):
                    grass_cells.add((r, col))
        edge_cells = set()
        for (r, col) in grass_cells:
            for v in neighbours(r, col).values():
                if v not in grass_cells:
                    edge_cells.add(v)
        fringe_set = {cell for cell in edge_cells}  # paving cells touching grass
        fringe_road = lambda cell: cell not in grass_cells
    else:
        fringe_set = road
        fringe_road = lambda cell: cell in road
    # grass fringes on every edge between paving/road and grass (lower V, upper inverted V, halves)
    fr = c.get("fringe", {"lower": "o1_86", "upper": "o1_87"})
    for (r, col) in fringe_set:
        x, y = center(r, col)
        nb = {k: not fringe_road(v) for k, v in neighbours(r, col).items()}
        for pair in ("upper", "lower"):
            sym = fr[pair]
            left, right = ("NW", "NE") if pair == "upper" else ("SW", "SE")
            layer = 3 if pair == "lower" else 2
            if nb[left] and nb[right]:
                placements.append((layer, y, sym, 0, x, y, (False, None), "bordure_" + pair))
            elif nb[left]:
                placements.append((layer, y, sym, 0, x, y, (False, "L"), "bordure_" + pair))
            elif nb[right]:
                placements.append((layer, y, sym, 0, x, y, (False, "R"), "bordure_" + pair))

    # 1b. cultivated plots (Scarafeuilles: wheat, oats, barley...): rows of the client's cereal plants,
    # one per cell inside a diamond plot, kept off the road; painted with the ground (layer 4)
    field_cells = set()
    for fd in c.get("fields", []):
        fx, fy, rw, rh = fd["x"], fd["y"], fd["w"], fd["h"]
        for r in range(r0, r1):
            for col in range(c0, c1):
                x, y = center(r, col)
                if abs(x - fx) / rw + abs(y - fy) / rh > 1.0 or (r, col) in road:
                    continue
                if path_dist((x, y), road_paths) < road_half + 70:
                    continue
                field_cells.add((r, col))
                placements.append((4, y, fd["t"], int(fd.get("frame", 0)), x + rng.uniform(-4, 4), y + rng.uniform(-2, 2),
                                   (rng.random() < 0.5, None, float(fd.get("scale", 1.0))), "cereale"))

    # 2. organic details: dirt splotches bleeding onto the grass, tufts overlapping the edges
    for (r, col) in road:
        x, y = center(r, col)
        edge = any(v not in road for v in neighbours(r, col).values())
        if edge and c.get("splotches") and rng.random() < c.get("splotch_rate", 0.35):
            sym = rng.choice(c["splotches"])
            placements.append((2, y, sym, 0, x + rng.uniform(-50, 50), y + rng.uniform(-20, 20), (rng.random() < 0.5, None), "tache_terre"))
        if edge and c.get("tufts") and rng.random() < 0.3:
            sym = rng.choice(c["tufts"])
            placements.append((4, y, sym, 0, x + rng.uniform(-45, 45), y + rng.uniform(-18, 18), (rng.random() < 0.5, None), "touffe"))
    # "no_scatter": polygons (layout px) kept free of scattered details, trees, bushes and rocks: cliff faces
    # and the void under a plateau's edge (EX-215)
    no_scatter = [list(map(tuple, poly)) for poly in c.get("no_scatter", [])]
    for _ in range(int(c.get("meadow_details", 0) * LAYOUT[0] * LAYOUT[1] / (2560 * 1440))):
        x, y = rng.uniform(FULL[0], FULL[2]), rng.uniform(FULL[1], FULL[3])
        if any(in_poly(x, y, poly) for poly in no_scatter):
            continue
        if path_dist((x, y), road_paths) > road_half + 60 and c.get("details") and river_dist((x, y), c.get("rivers", [])) > 30 and not in_sea((x, y), c.get("seas", []), 30):
            sym = rng.choice(c["details"])
            if on_slab(sym, x, y):
                continue
            placements.append((2, y, sym, 0, x, y, (rng.random() < 0.5, None), "detail_prairie"))

    # 3. hand-placed decor and scattered vegetation (kept off the road and the build slots)
    taken = [(s[0], s[1], 150) for s in slots]

    def free(x, y, clear_road, rad):
        if path_dist((x, y), road_paths) < clear_road:
            return False
        if river_dist((x, y), c.get("rivers", [])) < 40:
            return False
        if in_sea((x, y), c.get("seas", []), 30):
            return False
        if any(abs(x - fd["x"]) / (fd["w"] + 40) + abs(y - fd["y"]) / (fd["h"] + 20) <= 1.0 for fd in c.get("fields", [])):
            return False
        if any(abs(x - sx) < 150 and 0 < y - sy < 260 for sx, sy in slots):
            return False
        return all(math.hypot(x - tx, y - ty) > max(rad, tr) for tx, ty, tr in taken)

    on_road = []
    for d in c["decor"]:
        # nothing is ever placed on a road (hand-placed rocks, props...): dropped and reported; cliff faces and
        # their lip are not on the battlefield's ground
        if d.get("role") not in ("cliff", "lip") and path_dist((d["x"], d["y"]), road_paths) < road_half + 30:
            on_road.append(f'{d["t"]}@({d["x"]},{d["y"]})')
            continue
        # tall objects rise well above their base point: keep slots clear of their silhouette too
        if any(math.hypot(d["x"] - sx, d["y"] - sy) < 130 or (abs(d["x"] - sx) < 170 and 0 < d["y"] - sy < 300)
               for sx, sy in slots):
            continue  # build slots win over decoration
        sym = d["t"]
        if any(_alpha_hits(sym, d.get("frame", 0), d.get("flip", False), d["x"], d["y"], sb) > 0 for sb in slabs):
            slab_conflicts.append({"id": sym, "x": d["x"], "y": d["y"]})
            continue  # a hand-placed element over a slab is dropped and reported
        taken.append((d["x"], d["y"], 140))
        # "scale": the client's big structures (bell tower, stone circle, ramparts) are drawn at the
        # characters' scale and would cover a third of a tower-defense map; landmarks are shrunk to fit
        # "sort": drawing order when it must differ from the foot line (cliff faces along a "/" diagonal, EX-215)
        # "role": "cliff" faces under a plateau edge, "lip" grass along that edge (EX-215); plain decor otherwise
        placements.append((5, d.get("sort", d["y"]), sym, d.get("frame", 0), d["x"], d["y"], (d.get("flip", False), None, float(d.get("scale", 1.0))), d.get("role", "decor")))
    # real silhouettes of the hand-placed decor: vegetation and rocks never take root inside a building
    occ = decor_occupancy([p for p in placements if p[0] == 5], workers)

    def on_decor(x, y, rad):
        for dx in (-0.35 * rad, 0.0, 0.35 * rad):
            mx, my = int((x + dx - FULL[0]) / OCC), int((y - FULL[1]) / OCC)
            if 0 <= my < occ.shape[0] and 0 <= mx < occ.shape[1] and occ[my, mx]:
                return True
        return False

    budgets = {k: tuple(v) for k, v in c.get("budgets", {"trees": [26, 240, 130], "bushes": [36, 150, 60], "rocks": [8, 170, 80]}).items()}
    # densities are authored for the 2560x1440 battlefield: a larger map gets proportionally more
    area = (FULL[2] - FULL[0]) * (FULL[3] - FULL[1]) / (2560 * 1440)
    for kind, (count, clear, rad) in budgets.items():
        count = int(round(count * area))  # same density over the scenery margin
        syms = c["scatter"].get(kind, [])
        placed = tries = 0
        while placed < count and tries < count * 60 and syms:
            tries += 1
            x, y = rng.uniform(FULL[0] - 40, FULL[2] + 40), rng.uniform(FULL[1] + 40, FULL[3] + 60)
            # trees cluster toward the map borders, Kingdom Rush style framing
            if kind == "trees":
                edge = min(x, LAYOUT[0] - x, y * 1.6, (LAYOUT[1] - y) * 1.6)
                if edge > 420 and rng.random() < 0.85:
                    continue
            flip = rng.random() < 0.5
            sym = rng.choice(syms)
            if not free(x, y, clear, rad) or on_decor(x, y, rad) or on_slab(sym, x, y, flip):
                continue
            if any(in_poly(x, y, poly) for poly in no_scatter):
                continue
            taken.append((x, y, rad))
            placements.append((5, y, sym, 0, x, y, (flip, None), kind))
            placed += 1

    # render every needed tile once
    need = sorted({(p[2], p[3]) for p in placements})
    with ProcessPoolExecutor(workers) as ex:
        metas = {(s, f): mm for s, f, mm in ex.map(job_tile, need)}
    cache = {}

    def tile(sym, frame, flip):
        key = (sym, frame, flip)
        if key not in cache:
            mirror, half = flip[0], flip[1]
            sc = flip[2] if len(flip) > 2 else 1.0
            im = Image.open(B.GEN / "decor" / f"{sym}@{frame}.png").convert("RGBA")
            o = list(metas[(sym, frame)]["o"])
            if sc != 1.0:
                im = im.resize((max(1, round(im.width * sc)), max(1, round(im.height * sc))), Image.LANCZOS)
                o = [o[0] * sc, o[1] * sc]
            if mirror:
                im = im.transpose(Image.FLIP_LEFT_RIGHT)
                o = [im.width - o[0], o[1]]
            if half:
                # keep only the left or right half of an edge overlay (split on the cell's vertical axis)
                cut = int(round(o[0]))
                arr = np.array(im)
                if half == "L":
                    arr[:, cut:, 3] = 0
                else:
                    arr[:, :cut, 3] = 0
                im = Image.fromarray(arr, "RGBA")
            cache[key] = (im, o)
        return cache[key]

    W, H = int((FULL[2] - FULL[0]) * D), int((FULL[3] - FULL[1]) * D)
    OX, OY = -FULL[0] * D, -FULL[1] * D  # canvas px of the battlefield origin
    bg_removed = []
    canvas = render_background(c["background"], W, H, c.get("background_exclude", []),
                               float(c.get("background_detail_max", BG_DETAIL_MAX)), bg_removed) if c.get("background") else Image.new("RGBA", (W, H), (62, 92, 40, 255))
    if c.get("background") and c.get("ground_vector", True):
        canvas = low_pass(canvas, 48 * D)
    if c.get("grass_tint"):
        # drier or lusher meadows per zone (Scarafeuilles: sun-dried olive grass)
        ga = np.asarray(canvas.convert("RGBA"), dtype=np.float32)
        ga[:, :, :3] *= np.array(c["grass_tint"], dtype=np.float32)
        canvas = Image.fromarray(np.clip(ga, 0, 255).astype(np.uint8), "RGBA")
    if paved:
        canvas = paint_paved(canvas, c, road, grass_cells, center, rng, W, H, OX, OY)
    elif c.get("road_fill"):
        # seamless road: a dirt background texture masked to the road cells (stepped isometric edge, no inner grid)
        dirt = render_background(c["road_fill"], W, H)
        if c.get("ground_vector", True):
            dirt = low_pass(dirt, 40 * D)
        mask = Image.new("L", (W, H), 0)
        md = ImageDraw.Draw(mask)
        hw, hh = CELL_W * D * 0.51, CELL_H * D * 0.51
        for (r, col) in road:
            x, y = center(r, col)
            x, y = x * D + OX, y * D + OY
            md.polygon([(x, y - hh), (x + hw, y), (x, y + hh), (x - hw, y)], fill=255)
        canvas.paste(dirt, (0, 0), mask)
        if os.environ.get("RD_DEBUG"):
            _d = np.asarray(dirt)
            print("DBG terre opaque %.1f%% noir %.1f%%" % ((_d[:, :, 3] > 200).mean() * 100, (_d[:, :, :3].sum(axis=2) < 30).mean() * 100))
            _c = np.asarray(canvas)
            print("DBG canevas noir %.2f%%" % ((_c[:, :, :3].sum(axis=2) < 30).mean() * 100))
        # dirt splotches vary the road's surface; they are wider than the road itself, so they are
        # clipped to it and painted under the grass fringes (unclipped they smeared over the grass
        # and cut the fringe line)
        stains = Image.new("RGBA", (W, H), (0, 0, 0, 0))
        for layer, ys, sym, frame, x, y, flip, cat in placements:
            if cat != "tache_terre":
                continue
            im, o = tile(sym, frame, flip)
            px, py = int(round(x * D + OX - o[0])), int(round(y * D + OY - o[1]))
            if 0 <= px < W and 0 <= py < H:
                stains.alpha_composite(im, (px, py))
            else:
                tmp = Image.new("RGBA", (W, H), (0, 0, 0, 0))
                tmp.paste(im, (px, py), im)
                stains.alpha_composite(tmp)
        a = np.array(stains)
        a[:, :, 3] = (a[:, :, 3].astype(np.uint16) * np.array(mask, dtype=np.uint16) // 255).astype(np.uint8)
        canvas.alpha_composite(Image.fromarray(a, "RGBA"))
        if c.get("ground_texture", True):
            canvas = texture_ground(canvas, mask, road_paths, rng, OX, OY)
    for rv in c.get("rivers", []):
        canvas = draw_river(canvas, rv, OX, OY)
    for sea in c.get("seas", []):
        canvas = draw_sea(canvas, sea, OX, OY)
    # where actors stand: along the roads (monsters, summons) and on the build slots (towers, ~150 px tall)
    actor_pts = []
    for pts in road_paths:
        for i in range(len(pts) - 1):
            a0, a1 = pts[i], pts[i + 1]
            L = math.dist(a0, a1)
            for k in range(int(L / 24) + 1):
                t = k * 24 / max(L, 1)
                bx, by = a0[0] + (a1[0] - a0[0]) * t, a0[1] + (a1[1] - a0[1]) * t
                for lane in (-50, 0, 50):
                    actor_pts.append((bx + lane, by + lane * 0.5, 110.0))
    for sx, sy in slots:
        actor_pts.append((sx, sy, 160.0))

    def occludes(box, base_y):
        """True when an actor standing behind the element (above its base) would be hidden by its image."""
        for ax, ay, ah in actor_pts:
            if ay >= base_y - 4:
                continue
            if box[0] < ax + 30 and ax - 30 < box[2] and box[1] < ay and ay - ah < box[3]:
                return True
        return False

    ordered = sorted(placements, key=lambda p: (p[0], p[1]))

    # a ground detail standing in front of a tree or a rock (its foot lower on screen) that overlaps the foot of
    # that element is painted after it, with the standing elements: mushrooms at the foot of a tree were painted
    # under its trunk and its tuft although they stand nearer (EX-378)
    def _box(pl):
        _, _, sym_, fr_, x_, y_, fl_, _ = pl
        im_, o_ = tile(sym_, fr_, fl_)
        px_, py_ = x_ * D + OX - o_[0], y_ * D + OY - o_[1]
        return ((px_ - OX) / D, (py_ - OY) / D, (px_ - OX + im_.width) / D, (py_ - OY + im_.height) / D)

    tall = [(pl[5], _box(pl)) for pl in ordered if pl[0] == 5 and pl[6][1] is None]
    lifted = set()
    for i, pl in enumerate(ordered):
        if pl[7] != "detail_prairie":
            continue
        bx = _box(pl)
        for ty, tb in tall:
            foot = tb[3] - (tb[3] - tb[1]) * 0.3  # the lower 30 % of the standing element: its foot, its tuft
            if pl[5] > ty and bx[0] < tb[2] and tb[0] < bx[2] and bx[1] < tb[3] and foot < bx[3]:
                lifted.add(i)
                break
    if lifted:
        ordered = [pl for _, pl in sorted(enumerate(ordered),
                   key=lambda e: (5, e[1][5]) if e[0] in lifted else (e[1][0], e[1][1]))]

    # which standing elements go to the y-sorted world: the occluders, then (closure) every element
    # standing lower on screen whose image overlaps one of them -- painted in the ground it would be
    # drawn behind the world sprite although it stands in front of it (EX-150)
    def lbox_of(pl):
        _, _, sym_, fr_, x_, y_, fl_, _ = pl
        im_, o_ = tile(sym_, fr_, fl_)
        px_, py_ = x_ * D + OX - o_[0], y_ * D + OY - o_[1]
        return ((px_ - OX) / D, (py_ - OY) / D, (px_ - OX + im_.width) / D, (py_ - OY + im_.height) / D)

    # cliff faces and their grassy lip belong to the painted ground, never to the y-sorted world
    standing = [i for i, pl in enumerate(ordered) if pl[0] == 5 and pl[6][1] is None and pl[7] not in ("cliff", "lip")]
    boxes = {i: lbox_of(ordered[i]) for i in standing}
    world = {i for i in standing if occludes(boxes[i], ordered[i][5])}

    def overlap(a, b, k=0.12):
        wa, ha = (a[2] - a[0]) * k, (a[3] - a[1]) * k
        return a[0] + wa < b[2] and b[0] < a[2] - wa and a[1] + ha < b[3] and b[1] < a[3] - ha

    # the objects of the map's interactive elements (altar, scarecrow, bell...) stand in the y-sorted world too:
    # a painted element lower on screen that overlaps one would be drawn behind it (EX-272, D99)
    fixed = []
    for it in m.get("interactives", []):
        pos = interactive_position(m, it)
        if "decor" not in it or pos is None:
            continue
        mp = B.GEN / "decor" / f"{it['decor']}@0.json"
        ip = B.GEN / "decor" / f"{it['decor']}@0.png"
        if not mp.exists() or not ip.exists():
            continue
        o_ = json.loads(mp.read_text(encoding="utf-8"))["o"]
        with Image.open(ip) as im_:
            w_, h_ = im_.size
        k_ = float(it.get("decor_scale", 1.0)) / D
        x_, y_ = pos
        fixed.append(((x_ - o_[0] * k_, y_ - o_[1] * k_, x_ + (w_ - o_[0]) * k_, y_ + (h_ - o_[1]) * k_), y_))
    world |= {i for i in standing if any(ordered[i][5] > fy and overlap(boxes[i], fb) for fb, fy in fixed)}

    grew = True
    while grew:
        grew = False
        for i in standing:
            if i in world:
                continue
            if any(ordered[i][5] > ordered[j][5] and overlap(boxes[i], boxes[j]) for j in world):
                world.add(i)
                grew = True

    # "tint": colour multipliers per category (bordure_upper, detail_prairie, bushes...): the client's grass
    # fringes and tufts are bright green, a dry moor needs them withered
    tints = {k: np.array(v, dtype=np.float32) for k, v in c.get("tint", {}).items()}
    tint_cache = {}

    def tinted(im, sym, frame, flip, cat):
        key = (sym, frame, flip, cat)
        if key not in tint_cache:
            a = np.asarray(im, dtype=np.float32).copy()
            a[:, :, :3] = np.clip(a[:, :, :3] * tints[cat], 0, 255)
            tint_cache[key] = Image.fromarray(a.astype(np.uint8), "RGBA")
        return tint_cache[key]

    occluders = []
    obstacles = []  # [x0, y0, x1, y1, base_y] of every standing element (critters avoid them)
    inventory = []
    # plateau edge (EX-215): once everything is drawn, the plateau's own ground is painted back over the tops of
    # the cliff faces, so their separate grassy caps vanish under one continuous edge; the lip comes after
    edge = c.get("plateau_edge")
    ground_base = canvas.copy() if edge else None
    cliff_alpha = Image.new("L", (W, H), 0) if edge else None
    for idx, (layer, ys, sym, frame, x, y, flip, cat) in enumerate(ordered):
        if cat == "tache_terre" and c.get("road_fill"):
            continue  # painted above, clipped to the road
        if cat == "lip" and edge:
            continue  # drawn once the plateau edge is cut
        im, o = tile(sym, frame, flip)
        if cat in tints:
            im = tinted(im, sym, frame, flip, cat)
        px, py = int(round(x * D + OX - o[0])), int(round(y * D + OY - o[1]))
        if px > W or py > H or px + im.width < 0 or py + im.height < 0:
            continue
        lbox = ((px - OX) / D, (py - OY) / D, (px - OX + im.width) / D, (py - OY + im.height) / D)
        if layer == 5:
            obstacles.append([round(v) for v in lbox] + [round(y)])
        if idx in world:
            # drawn by the game in the y-sorted world instead of the painted ground, so it can turn
            # see-through when something walks behind it (EX-108)
            occ = {"t": sym, "frame": frame, "x": round(x, 1), "y": round(y, 1), "flip": bool(flip[0]),
                   "o": [round(o[0], 2), round(o[1], 2)], "size": [im.width, im.height]}
            if len(flip) > 2 and flip[2] != 1.0:
                # scaled landmark: its own image (the origin stored above is already the flipped one)
                name = f"{sym}@{frame}_s{round(flip[2] * 100)}"
                (im.transpose(Image.FLIP_LEFT_RIGHT) if flip[0] else im).save(B.GEN / "decor" / f"{name}.png")
                occ["file"] = f"res://assets/gen/decor/{name}.png"
            occluders.append(occ)
            inventory.append({"categorie": cat, "id": sym, "image": frame, "calque": "monde (occultant)", "x": round(x, 1), "y": round(y, 1),
                              "miroir": bool(flip[0]), "moitie": None, "boite": [round(v) for v in lbox]})
            continue
        canvas.alpha_composite(im, (max(0, px), max(0, py)),
                               (max(0, -px), max(0, -py), im.width, im.height))
        if cat == "cliff" and edge:
            a_ = im.getchannel("A").crop((max(0, -px), max(0, -py), im.width, im.height))
            cliff_alpha.paste(255, (max(0, px), max(0, py)), a_)
        inventory.append({"categorie": cat, "id": sym, "image": frame, "calque": layer, "x": round(x, 1), "y": round(y, 1),
                          "miroir": bool(flip[0]), "moitie": flip[1],
                          "boite": [round((px - OX) / D), round((py - OY) / D), round((px - OX + im.width) / D),
                                    round((py - OY + im.height) / D)]})
    if edge:
        plateau = Image.new("L", (W, H), 0)
        # the cut runs through the faces' mossy caps on a slightly wavering line: what stays under the plateau's
        # grass is one continuous band of moss and flowers, as on the client's cliffs
        lip, wob = float(c.get("edge_lip", 4)), random.Random(int(c.get("seed", 0)) + 7)
        pts = []
        for (xa, ya), (xb, yb) in zip(edge, edge[1:]):
            n = max(1, int(abs(xb - xa) / 14))
            for i in range(n):
                t = i / n
                pts.append(((xa + (xb - xa) * t) * D + OX, (ya + (yb - ya) * t + lip + wob.uniform(-3, 3)) * D + OY))
        pts.append((edge[-1][0] * D + OX, (edge[-1][1] + lip) * D + OY))
        ImageDraw.Draw(plateau).polygon(pts + [(pts[-1][0], -10), (pts[0][0], -10)], fill=255)
        cut = ImageChops.multiply(plateau, cliff_alpha.point(lambda v: 255 if v > 8 else 0))
        canvas.paste(ground_base, (0, 0), cut)
        for (layer, ys, sym, frame, x, y, flip, cat) in ordered:
            if cat != "lip":
                continue
            im, o = tile(sym, frame, flip)
            px, py = int(round(x * D + OX - o[0])), int(round(y * D + OY - o[1]))
            if px > W or py > H or px + im.width < 0 or py + im.height < 0:
                continue
            canvas.alpha_composite(im, (max(0, px), max(0, py)), (max(0, -px), max(0, -py), im.width, im.height))
    out = B.GEN / "maps" / f"{map_id}.png"
    out.parent.mkdir(parents=True, exist_ok=True)
    canvas.convert("RGB").save(out, optimize=True)
    m["background_origin"] = [FULL[0], FULL[1]]  # layout position of the image's top-left corner
    m["occluders"] = occluders
    m["obstacles"] = obstacles
    print("occultants (sprites du monde):", len(occluders))
    (B.DATA / "maps" / f"{map_id}.json").write_text(json.dumps(m, ensure_ascii=False, indent=1), encoding="utf-8", newline="\n")
    print("map:", out, canvas.size, len(placements), "placements")
    write_inventory(map_id, m, c, inventory, bg_removed)
    if slab_conflicts:
        print("décor placé à la main retiré (sur une dalle de construction) :", slab_conflicts)
    if on_road:
        print("décor placé à la main retiré (sur la route) :", on_road)

    if debug:
        dbg = canvas.crop((int(OX), int(OY), int(OX + LAYOUT[0] * D), int(OY + LAYOUT[1] * D))).resize((LAYOUT[0] // 2, LAYOUT[1] // 2), Image.LANCZOS)
        dr = ImageDraw.Draw(dbg)
        for pts in paths:
            dr.line([(p[0] / 2, p[1] / 2) for p in pts], fill=(255, 40, 40), width=3)
        for i, s in enumerate(slots):
            dr.ellipse([s[0] / 2 - 18, s[1] / 2 - 9, s[0] / 2 + 18, s[1] / 2 + 9], outline=(255, 230, 60), width=3)
            dr.text((s[0] / 2 - 4, s[1] / 2 - 7), str(i), fill=(255, 255, 255))
            dd = path_dist(s, paths)
            if dd < 110:
                dr.text((s[0] / 2 + 20, s[1] / 2), f"TROP PRES {dd:.0f}", fill=(255, 80, 80))
        p = B.PREV / f"map_{map_id}_debug.png"
        dbg.save(p)
        print("debug:", p)


if __name__ == "__main__":
    ap = argparse.ArgumentParser()
    ap.add_argument("map_id")
    ap.add_argument("--debug", action="store_true")
    ap.add_argument("--workers", type=int, default=12)
    a = ap.parse_args()
    compose(a.map_id, a.debug, a.workers)
