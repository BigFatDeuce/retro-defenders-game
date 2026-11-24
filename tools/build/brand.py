"""Logo and application icons (EX-276, EX-277, D101).

    python tools/build/brand.py --remove-archer <logo with the archer>   redraws the tower top without the archer
                                                                       and writes game/assets/brand/logo.png
    python tools/build/brand.py                                        the logo's sizes and its Dofus egg (docs/brand)

The application icons are made by tools/build/app_icon.py (EX-415, D138), from the logo and the egg rebuilt here:
the egg's lower part, hidden behind "RETRO" in the logo, is rebuilt ring by ring from the visible band just above
the letters (egg_of). The round golden badge of 0.20 (badge) is kept for reference; it no longer writes the icons.
Outputs (PNG without metadata): docs/brand/ the logo at several sizes and the egg, for use elsewhere
"""
import argparse
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw, ImageFilter

ROOT = Path(__file__).resolve().parents[2]
BRAND = ROOT / "game" / "assets" / "brand"
DOCS = ROOT / "docs" / "brand"
OUT = np.array([37, 17, 7], np.float32)  # the logo's dark border


def dilate(m, r):
    out = m.copy()
    for dy in range(-int(r), int(r) + 1):
        for dx in range(-int(r), int(r) + 1):
            if dx * dx + dy * dy <= r * r:
                out = np.maximum(out, np.roll(np.roll(m, dy, 0), dx, 1))
    return out


def remove_archer(src: Path) -> Image.Image:
    """Tower top redrawn: three merlons with rounded corners, open crenels, the logo's own 7 px border."""
    orig = np.array(Image.open(src).convert("RGBA")).astype(np.float32)
    im = orig.copy()
    H, W = im.shape[:2]
    WALL = 333          # top of the wall's first course, under the crenels
    X0, X1 = 158, 412   # redrawn columns
    merlons = [
        [(170, WALL + 2), (171, 318), (206, 303), (220, 304), (221, WALL + 2)],
        [(253, WALL + 2), (253, 291), (321, 290), (321, WALL + 2)],
        [(365, WALL + 2), (366, 299), (401, 309), (403, WALL + 2)],
    ]
    ss = 4
    m4 = Image.new("L", (W * ss, H * ss), 0)
    d = ImageDraw.Draw(m4)
    for poly in merlons:
        d.polygon([(x * ss, y * ss) for x, y in poly], fill=255)
    m4 = m4.filter(ImageFilter.GaussianBlur(3 * ss)).point(lambda v: 255 if v >= 128 else 0)
    merl = np.asarray(m4.resize((W, H), Image.BOX), np.float32) / 255.0
    merl[WALL + 2:] = 0
    # everything above the wall goes (archer, bow, old border), except the flag and the leaves
    for x in range(X0, X1 + 1):
        if x < 285:
            start = 184
        elif x <= 350:
            start = 202
        else:
            y = 168
            while y < 215 and orig[y, x, 3] > 0:
                y += 1
            start = max(y + 1, 186) if y < 215 else 186
        for y in range(start, WALL):
            r, g, b, _a = orig[y, x]
            if x >= 404 and g > r + 25 and g > b + 15:
                continue
            im[y, x] = 0
    # the flag pole goes on straight down, behind the middle merlon
    row = orig[199, 284:312].copy()
    for y in range(200, 300):
        seg = im[y, 284:312]
        take = row[:, 3] > 0
        seg[take] = row[take]
    # merlons: the drawing's stones, holes filled with the stone just below
    for x in range(X0, X1 + 1):
        col = np.flatnonzero(merl[:WALL + 2, x] > 0)
        if col.size == 0:
            continue
        for y in col[::-1]:
            p = orig[y, x]
            lum = p[0] * 0.3 + p[1] * 0.59 + p[2] * 0.11
            stone = p[3] > 200 and lum > 120 and p[0] - p[2] < 95
            src_px = p if stone else im[y + 1, x]
            a = merl[y, x]
            im[y, x, :3] = src_px[:3] * a + im[y, x, :3] * (1 - a) * (im[y, x, 3] > 0)
            im[y, x, 3] = max(a * 255, im[y, x, 3] if y >= WALL else 0)
        top = col[0]
        for k in range(3):  # light upper edge, like the drawing's stones
            im[top + k, x, :3] = np.minimum(255, im[top + k, x, :3] * (1.12 - 0.04 * k))
    # even dark border around the new silhouette (merlons + wall top), over the pole's base
    solid = np.zeros((H, W), np.float32)
    solid[:, X0:X1 + 1] = merl[:, X0:X1 + 1]
    wall = orig[WALL:WALL + 12, X0:X1 + 1]
    lum = wall[..., 0] * 0.3 + wall[..., 1] * 0.59 + wall[..., 2] * 0.11
    stone_w = (wall[..., 3] > 200) & (lum > 110) & ~(wall[..., 1] > wall[..., 0] + 25)
    solid[WALL:WALL + 12, X0:X1 + 1] = np.maximum(solid[WALL:WALL + 12, X0:X1 + 1], stone_w)
    ring = np.clip((dilate(solid, 7) + dilate(solid, 8)) / 2 - solid, 0, 1)
    ring[WALL + 4:] = 0
    ring[:, :X0 - 2] = 0
    ring[:, X1 + 2:] = 0
    a = ring[..., None]
    cur = im[..., 3:4] / 255
    tot = np.maximum(cur * (1 - a) + a, 1e-6)
    im[..., :3] = (im[..., :3] * (1 - a) * cur + OUT * a) / tot
    im[..., 3:4] = (cur * (1 - a) + a) * 255
    return Image.fromarray(np.clip(im, 0, 255).astype(np.uint8), "RGBA")


def egg_of(logo: Image.Image) -> Image.Image:
    """The Dofus egg of the logo, whole (its lower part rebuilt) with an even dark border."""
    im = np.asarray(logo.convert("RGBA")).astype(np.float32)
    CX, TOP, WY, HW, BOT = 777.0, 5.0, 300.0, 211.0, 492.0
    CUT, BLEND, STROKE = 356, 14, 11.0
    H, W = 520, im.shape[1]
    yy, xx = np.mgrid[0:H, 0:W].astype(np.float32)
    ry = np.where(yy < WY, WY - TOP, BOT - WY)
    r = np.sqrt(((xx - CX) / HW) ** 2 + ((yy - WY) / ry) ** 2)
    inside = r <= 1.0
    edge_px = (1.0 - r) * np.minimum(HW, ry)
    rgb = im[:H, :, :3].copy()
    side = (xx >= CX).astype(int)
    nb = 120
    rb = np.clip((r * nb).astype(int), 0, nb - 1)
    luma = rgb @ np.array([0.3, 0.59, 0.11], np.float32)
    band = inside & (yy >= 290) & (yy < CUT - 2) & (luma >= 105) & (edge_px >= STROKE)
    prof = np.zeros((2, nb, 3), np.float32)
    k11 = np.ones(11) / 11
    for s in (0, 1):
        for b in range(nb):
            m = band & (side == s) & (rb == b)
            prof[s, b] = rgb[m].mean(axis=0) if m.any() else np.nan
        for c in range(3):
            v = prof[s, :, c]
            ok = ~np.isnan(v)
            v = np.interp(np.arange(nb), np.flatnonzero(ok), v[ok])
            prof[s, :, c] = np.convolve(np.pad(v, 5, mode="edge"), k11, mode="valid")
    t = np.clip((xx - CX + 90) / 180, 0, 1)[..., None]
    t = t * t * (3 - 2 * t)
    gen = prof[0, rb] * (1 - t) + prof[1, rb] * t
    dark = np.clip((yy - CUT) / (BOT - CUT), 0, 1)
    gen *= 1.0 - 0.22 * dark[..., None] ** 1.4
    w = np.clip((yy - (CUT - BLEND)) / BLEND, 0, 1)[..., None]
    lower = inside & (yy >= CUT - BLEND)
    rgb[lower] = (rgb * (1 - w) + gen * w)[lower]
    s_a = np.clip(STROKE + 0.5 - edge_px, 0, 1)[..., None] * inside[..., None]
    rgb = rgb * (1 - s_a) + np.array([38, 20, 12], np.float32) * s_a
    alpha = np.clip(edge_px + 0.5, 0, 1) * 255
    egg = np.dstack([np.clip(rgb, 0, 255), alpha]).astype(np.uint8)
    x0, x1 = int(CX - HW) - 3, int(CX + HW) + 4
    return Image.fromarray(egg, "RGBA").crop((x0, 0, x1, int(BOT) + 3))


def badge(egg: Image.Image, n: int = 1024, ring: bool = True, egg_h: float = 0.723) -> Image.Image:
    yy, xx = np.mgrid[0:n, 0:n].astype(np.float32) + 0.5
    d = np.hypot(xx - n / 2, yy - n / 2)
    img = np.zeros((n, n, 4), np.float32)
    u = n / 1024

    def disc(r):
        return np.clip(r * u - d + 0.5, 0, 1)

    def over(rgb, a):
        a = a[..., None]
        img[..., :3] = img[..., :3] * (1 - a) + np.asarray(rgb, np.float32) * a
        img[..., 3:] = img[..., 3:] * (1 - a) + 255 * a

    R = 500
    field_r = R - 76
    if ring:
        over((34, 18, 10), disc(R))
        t = ((yy - (n / 2 - R * u)) / (2 * R * u))[..., None]
        over(np.array([255, 214, 92]) * (1 - t) + np.array([196, 116, 28]) * t, disc(R - 14))
        over((34, 18, 10), disc(R - 66))
    else:
        field_r = n / u  # full square (Android adaptive background)
    g = np.clip(d / ((R - 72) * u), 0, 1)[..., None]
    lift = np.clip(1 - (yy - 200 * u) / (700 * u), 0, 1)[..., None]
    field = np.array([44, 104, 70]) * (1 - g) + np.array([16, 48, 32]) * g + lift * np.array([16, 30, 14])
    over(field, disc(field_r))
    im = Image.fromarray(np.clip(img, 0, 255).astype(np.uint8), "RGBA")
    if egg is None:
        return im
    eh = round(n * egg_h)
    ew = round(egg.width * eh / egg.height)
    e = egg.resize((ew, eh), Image.LANCZOS)
    ex, ey = (n - ew) // 2, (n - eh) // 2 + round(n * 0.008)
    sh = Image.new("L", (n, n), 0)
    sh.paste(e.getchannel("A").point(lambda v: v * 0.55), (ex + round(10 * u), ey + round(22 * u)))
    sh = sh.filter(ImageFilter.GaussianBlur(18 * u))
    shadow = Image.new("RGBA", (n, n), (6, 18, 10, 255))
    shadow.putalpha(Image.fromarray((np.asarray(sh, np.float32) * disc(field_r) if ring else np.asarray(sh, np.float32)).astype(np.uint8)))
    im.alpha_composite(shadow)
    im.alpha_composite(e, (ex, ey))
    return im


def save(im: Image.Image, path: Path) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    im.save(path, optimize=True)  # Pillow writes no text chunk or EXIF unless asked


def main() -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument("--remove-archer", type=Path, help="logo with the archer: tower top redrawn without him")
    a = ap.parse_args()
    if a.remove_archer:
        save(remove_archer(a.remove_archer), BRAND / "logo.png")
    logo = Image.open(BRAND / "logo.png").convert("RGBA")
    egg = egg_of(logo)
    save(logo, DOCS / "logo.png")
    for w in (1024, 512, 256):
        save(logo.resize((w, round(logo.height * w / logo.width)), Image.LANCZOS), DOCS / f"logo_{w}.png")
    save(egg, DOCS / "dofus_egg.png")
    print("logo et œuf écrits dans", DOCS.relative_to(ROOT), "; les icônes : tools/build/app_icon.py")


if __name__ == "__main__":
    main()
