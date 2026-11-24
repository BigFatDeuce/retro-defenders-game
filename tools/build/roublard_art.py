"""Bombes et icônes de sorts du Roublard secret (EX-417, D140).

Le client Rétro n'a pas de classe Roublard : ses bombes et les impressions de ses icônes sont dessinées ici, dans
l'esprit des bombes du Roublard (une sphère colorée tachetée de noir, une virole sombre, une mèche qui grésille).
Les icônes reprennent le fond et le cadre des icônes de sorts du client (build_assets.spell_icon_image), comme
celles des autres héros, avec la bombe à la place du portrait.

Sorties (dans game/assets/gen, reconstruit par build_assets.py --step icons) :
    roublard/bomb_<élément>.png   bombe posée sur le terrain (256 px, sans mèche allumée : l'étincelle est animée en jeu)
    icons/spells/h<id>.png        icônes 96 px des sorts 9101 à 9104
"""
from __future__ import annotations

import math
import sys
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw, ImageFilter

ROOT = Path(__file__).resolve().parents[2]
GEN = ROOT / "game" / "assets" / "gen"

# element -> (light tone, shaded tone); the game's bombs are flat two-tone drawings, not glossy balls
BOMBS = {
    "feu": ((255, 200, 40), (236, 128, 22)),    # Explobombe: yellow over orange
    "air": ((92, 232, 168), (34, 168, 120)),    # Tornabombe: mint green
    "eau": ((112, 196, 250), (46, 124, 210)),   # Bombe à Eau: sky blue
}
# spell id -> (element of the bomb shown, icon background colour, frame colour, extra)
ICONS = {
    9101: ("feu", 0xB4452A, 0xFFFFFF, None),     # Explobombe
    9102: ("air", 0x4E8A3A, 0xFFFFFF, None),     # Tornabombe
    9103: ("eau", 0x2F5E9E, 0xFFFFFF, None),     # Bombe à Eau
    9104: ("feu", 0x6A3B8C, 0xFFE27A, "boom"),   # Détonateur (sort spécial)
}
SS = 4  # supersampling
TILT = math.radians(28)  # seen from above, like the game's isometric view
OUTLINE = (24, 22, 26)
SPOT = (62, 62, 66)
SPOT_DARK = (40, 40, 44)
BAND = (46, 46, 50)
# where the wick's tip lands in the image (fractions of its side), for the spark drawn in the game
WICK_TIP = (0.57, 0.11)
# ball centre and radius (fractions of the side); the ball is a little squashed
BX, BY, BR, SQUASH = 0.5, 0.6, 0.33, 0.93


def _spots() -> list:
    """Directions of the skulls on the ball (a soccer-ball spread): a ring round the middle, a ring higher up."""
    up = (0.0, -math.cos(TILT), math.sin(TILT))
    fw = (0.0, math.sin(TILT), math.cos(TILT))
    out = []
    for lat, n, off, size in ((0.3, 5, math.pi / 2, 0.45), (1.12, 3, math.pi / 2 + math.pi / 3, 0.26)):
        for i in range(n):
            lon = off + math.tau * i / n
            c = math.cos(lat)
            out.append(((c * math.cos(lon), c * math.sin(lon) * fw[1] + math.sin(lat) * up[1],
                         c * math.sin(lon) * fw[2] + math.sin(lat) * up[2]), size))
    return out


def _skull(x, y, sharp: float):
    """A skull drawn in a spot's frame (x right, y up, about -1..1): a round cranium and a jaw, the eyes, the nose and
    the gaps between the teeth left in the ball's colour. 1 inside, 0 outside, a soft edge for anti-aliasing."""
    def disc(cx, cy, r, ax=1.0):
        return np.clip((r - np.sqrt(((x - cx) / ax) ** 2 + (y - cy) ** 2)) * sharp, 0.0, 1.0)

    def box(x0, x1, y0, y1):
        return np.clip(np.minimum.reduce([x - x0, x1 - x, y - y0, y1 - y]) * sharp, 0.0, 1.0)

    head = np.maximum(disc(0.0, 0.22, 0.78, 1.05), box(-0.48, 0.48, -0.86, -0.05))
    eyes = np.maximum(disc(-0.33, 0.12, 0.23), disc(0.33, 0.12, 0.23))
    nose = np.clip(np.minimum.reduce([(y + 0.42) - np.abs(x) * 1.4, -0.18 - y]) * sharp, 0.0, 1.0)
    teeth = np.maximum.reduce([box(-0.2, -0.13, -0.86, -0.6), box(-0.035, 0.035, -0.86, -0.6), box(0.13, 0.2, -0.86, -0.6)])
    return np.clip(head - np.maximum.reduce([eyes, nose, teeth]), 0.0, 1.0)


def _ball(side: int, light, shade) -> Image.Image:
    """The body: flat light and shaded tones, dark skulls (EX-419), a dark band at the bottom, a thick outline."""
    n = side * SS
    y, x = np.mgrid[0:n, 0:n].astype(np.float32)
    r = n * BR
    sx = (x - n * BX) / r
    sy = (y - n * BY) / (r * SQUASH)
    d = np.sqrt(sx * sx + sy * sy)
    inside = d <= 1.0
    sz = np.sqrt(np.clip(1.0 - d * d, 0.0, 1.0))
    # world "up" seen from above: the band is a latitude, so it curves like the ball
    u = -sy * math.cos(TILT) + sz * math.sin(TILT)
    lam = sx * -0.5 + sy * -0.55 + sz * 0.67
    col = np.where((lam > 0.18)[..., None], np.array(light, np.float32), np.array(shade, np.float32))
    # a soft step between the two tones
    k = np.clip((lam - 0.3) * 9.0, 0.0, 1.0)[..., None]
    col = np.array(shade, np.float32) + (np.array(light, np.float32) - np.array(shade, np.float32)) * k
    spots = np.zeros((n, n), np.float32)
    up = np.array((0.0, -math.cos(TILT), math.sin(TILT)))
    for c, size in _spots():
        c = np.array(c)
        dot = sx * c[0] + sy * c[1] + sz * c[2]
        # the skull's own upright frame on the ball: "up" towards the ball's pole, "right" across
        eu = up - c * float(up @ c)
        if np.linalg.norm(eu) < 1e-3:
            eu = np.array((0.0, -1.0, 0.0)) - c * float(np.array((0.0, -1.0, 0.0)) @ c)
        eu /= np.linalg.norm(eu)
        er = np.cross(eu, c)
        er /= np.linalg.norm(er)
        s = math.sin(size)
        lx = (sx * er[0] + sy * er[1] + sz * er[2]) / s
        ly = (sx * eu[0] + sy * eu[1] + sz * eu[2]) / s
        spots = np.maximum(spots, _skull(lx, ly, 18.0 / max(s, 0.1) / max(1.0, n / 1024)) * (dot > 0.05))
    spot_col = np.array(SPOT, np.float32) + (np.array(SPOT_DARK, np.float32) - np.array(SPOT, np.float32)) * (1 - k)
    col = col * (1 - spots[..., None]) + spot_col * spots[..., None]
    band = np.clip((-0.3 - u) * 30.0, 0.0, 1.0)[..., None]
    col = col * (1 - band) + np.array(BAND, np.float32) * band
    edge = np.clip((d - (1.0 - 0.075)) * 60.0, 0.0, 1.0)[..., None]
    col = col * (1 - edge) + np.array(OUTLINE, np.float32) * edge
    alpha = np.clip((1.0 - d) * r * 0.8, 0.0, 1.0) * 255.0
    rgba = np.dstack([np.clip(col, 0, 255), alpha]).astype(np.uint8)
    rgba[~inside] = 0
    return Image.fromarray(rgba, "RGBA")


def bomb(side: int, el: str, lit: bool = False, seed: int = 3) -> Image.Image:
    """The whole bomb: ball, dark cylinder cap on top, straight wooden wick (and its spark when lit, for icons)."""
    light, shade = BOMBS[el]
    n = side * SS
    im = Image.new("RGBA", (n, n), (0, 0, 0, 0))
    sh = Image.new("RGBA", (n, n), (0, 0, 0, 0))
    ImageDraw.Draw(sh).ellipse((n * 0.2, n * 0.84, n * 0.8, n * 0.97), fill=(0, 0, 0, 80))
    im.alpha_composite(sh.filter(ImageFilter.GaussianBlur(n * 0.02)))
    im.alpha_composite(_ball(side, light, shade))
    d = ImageDraw.Draw(im)
    ow = max(2, int(n * 0.016))
    # cap: a short dark cylinder standing on the ball's top pole
    top_x = n * BX
    top_y = n * BY - n * BR * SQUASH * math.cos(TILT)
    cw, ch, cy_h = n * 0.1, n * 0.035, n * 0.06
    d.rectangle((top_x - cw, top_y - cy_h, top_x + cw, top_y), fill=(70, 70, 76))
    d.ellipse((top_x - cw, top_y - ch, top_x + cw, top_y + ch), fill=(70, 70, 76), outline=OUTLINE, width=ow)
    d.rectangle((top_x - cw + ow, top_y - cy_h, top_x + cw - ow, top_y), fill=(70, 70, 76))
    d.line((top_x - cw, top_y - cy_h, top_x - cw, top_y), fill=OUTLINE, width=ow)
    d.line((top_x + cw, top_y - cy_h, top_x + cw, top_y), fill=OUTLINE, width=ow)
    d.ellipse((top_x - cw, top_y - cy_h - ch, top_x + cw, top_y - cy_h + ch), fill=(118, 118, 126), outline=OUTLINE, width=ow)
    d.ellipse((top_x - cw * 0.45, top_y - cy_h - ch * 0.45, top_x + cw * 0.45, top_y - cy_h + ch * 0.45), fill=(36, 34, 38))
    # wick: a wooden stick, a little bent, out of the cap
    base = (top_x, top_y - cy_h)
    tip = (n * WICK_TIP[0], n * WICK_TIP[1])
    mid = ((base[0] + tip[0]) / 2 - n * 0.012, (base[1] + tip[1]) / 2)
    pts = [base, mid, tip]
    d.line(pts, fill=OUTLINE, width=int(n * 0.055), joint="curve")
    d.line(pts, fill=(150, 98, 52), width=int(n * 0.035), joint="curve")
    d.line([(p[0] - n * 0.004, p[1]) for p in pts], fill=(204, 150, 92), width=int(n * 0.012), joint="curve")
    if lit:
        tx, ty = tip
        for rad, col in ((0.08, (255, 150, 30, 120)), (0.05, (255, 214, 70, 220)), (0.025, (255, 255, 230, 255))):
            d.ellipse((tx - n * rad, ty - n * rad, tx + n * rad, ty + n * rad), fill=col)
        for i in range(8):
            a = math.tau * i / 8 + 0.2
            ln = n * (0.12 if i % 2 == 0 else 0.07)
            d.line((tx, ty, tx + math.cos(a) * ln, ty + math.sin(a) * ln), fill=(255, 236, 140, 255), width=int(n * 0.012))
    return im.resize((side, side), Image.LANCZOS)


def boom(side: int) -> Image.Image:
    """A starburst behind the Détonateur's bomb."""
    n = side * SS
    im = Image.new("RGBA", (n, n), (0, 0, 0, 0))
    d = ImageDraw.Draw(im)
    c = n / 2
    for rad, col, k in ((0.5, (255, 120, 30, 255), 12), (0.38, (255, 210, 60, 255), 12), (0.22, (255, 250, 210, 255), 10)):
        pts = []
        for i in range(k * 2):
            a = math.tau * i / (k * 2) + 0.13
            rr = n * rad * (1.0 if i % 2 == 0 else 0.62)
            pts.append((c + math.cos(a) * rr, c + math.sin(a) * rr))
        d.polygon(pts, fill=col)
    return im.resize((side, side), Image.LANCZOS)


def icon(sid: int) -> Image.Image:
    sys.path.insert(0, str(ROOT / "tools" / "build"))
    import build_assets as B
    el, bc, fc, extra = ICONS[sid]
    ip = {"b": 1, "up": -1, "bc": [bc] * 4, "fc": [fc] * 4, "pc": [0xFFFFFF] * 4}
    im = B.spell_icon_image(ip, 0, 96)
    if extra == "boom":
        bm = boom(70)
        im.alpha_composite(bm, ((96 - 70) // 2, (96 - 70) // 2))
        b = bomb(56, el, lit=False, seed=sid)
        im.alpha_composite(b, ((96 - 56) // 2 + 2, (96 - 56) // 2 + 2))
    else:
        b = bomb(66, el, lit=True, seed=sid)
        im.alpha_composite(b, ((96 - 66) // 2, (96 - 66) // 2 + 2))
    return im


def main() -> None:
    out = GEN / "roublard"
    out.mkdir(parents=True, exist_ok=True)
    for i, el in enumerate(BOMBS):
        bomb(256, el, seed=11 + i).save(out / f"bomb_{el}.png")
    (GEN / "icons" / "spells").mkdir(parents=True, exist_ok=True)
    for sid in ICONS:
        icon(sid).save(GEN / "icons" / "spells" / f"h{sid}.png")
    print("roublard : 3 bombes, %d icônes" % len(ICONS))


if __name__ == "__main__":
    main()
