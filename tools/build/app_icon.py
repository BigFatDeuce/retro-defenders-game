"""Application icons from the title screen's logo (EX-415, D138): every platform, reproducible.

    tools/.venv/Scripts/python tools/build/app_icon.py            # writes the icons + audit/icons/preview.png
    tools/.venv/Scripts/python tools/build/app_icon.py --backup   # first copies the current icons to docs/brand/archive/

Source: game/assets/brand/logo.png (the title screen's logo, 1536 px, the largest there is); for the small sizes the
logo's Dofus egg, whole, as tools/build/brand.py rebuilds it (its lower part is hidden behind "RETRO" in the logo).

Outputs (PNG / ICO without metadata), in game/assets/brand/:
  icon.png       512  rounded tile (corners 22 %): deep teal radial gradient, a warm glow the shape of the logo behind
                      it, the logo 94 % of the width (window, favicon and Apple icon of the browser build: config/icon)
  icon_192.png   192  the same tile, Android's classic icon
  icon_fg.png    432  Android adaptive foreground: transparent, no frame (the phone cuts the shape); the whole logo
                      inside the circle of radius 33 % (the 72 dp of 108 every launcher shows)
  icon_bg.png    432  Android adaptive background, a layer of its own: the gradient and the logo's glow
  icon_mono.png  432  Android 13 themed icon: white, alpha only; the logo's light areas kept, so its dark outlines
                      draw the shapes (not a solid silhouette)
  icon.ico            16 20 24 32 40 48 64 96 128 256, each size reduced on its own; under 48 px the text cannot be
                      read: the egg alone fills the tile
Same palette, proportions and sizes as Retro Survivors' icon (its tools/assets/build_appicon107.py, EX-422): the two games
sit side by side on a desktop or a phone.
Every reduction is done in premultiplied alpha (no dark fringes); sizes of 64 px and less get a light sharpening.
No repeated pattern anywhere: the gradients are smooth, dithered with seeded noise against banding.
"""
import argparse
import shutil
import sys
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw, ImageFilter

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / "tools" / "build"))
from brand import egg_of  # noqa: E402

BRAND = ROOT / "game" / "assets" / "brand"
DOCS = ROOT / "docs" / "brand"
PREVIEW = ROOT / "audit" / "icons"
ICO_SIZES = [16, 20, 24, 32, 40, 48, 64, 96, 128, 256]
SMALL = 48           # under this size, the egg alone
MASTER = 1024        # tiles are drawn at this size, then reduced
SAFE_R = 0.33        # Android: radius of the circle the whole logo fits (72/108 dp = 0.333)

# colours (Retro Survivors' icon, EX-422): a deep teal, apart from the leaves' yellow-greens; a warm glow (the orange letters)
BG_IN = np.array([34, 96, 96], np.float32)    # gradient centre
BG_OUT = np.array([6, 22, 30], np.float32)    # corners
BG_IN_EGG = np.array([22, 62, 66], np.float32)  # the egg tile's centre (small sizes): darker, the egg stands out
GLOW = (255, 196, 90)
TILE_R = 0.22        # corner radius of the tiles (fraction of the side)
LOGO_W = 0.94        # the logo's width on the big tile
EGG_W = 0.90         # the egg's size on the small tile

# what must stay visible on Android, in the logo's pixels: the two words and the egg above them
KEY_BOXES = [(300, 360, 1320, 655), (335, 675, 1305, 870)]
EGG = (777.0, 5.0, 300.0, 211.0)  # centre x, top, widest y, half width (brand.egg_of)


def save(im: Image.Image, path: Path) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    im.save(path, optimize=True)  # Pillow writes no text chunk or EXIF unless asked


def down(im: Image.Image, size, sharpen: bool | None = None) -> Image.Image:
    """Reduced in premultiplied alpha (LANCZOS); a light sharpening at 64 px and less."""
    size = (size, size) if isinstance(size, int) else size
    small = im.convert("RGBa").resize(size, Image.LANCZOS)
    if sharpen is None:
        sharpen = max(size) <= 64
    if sharpen:
        a = np.asarray(small, np.float32)
        rgb = Image.fromarray(np.clip(a[..., :3], 0, 255).astype(np.uint8), "RGB")
        al = Image.fromarray(np.clip(a[..., 3], 0, 255).astype(np.uint8), "L")
        f = ImageFilter.UnsharpMask(radius=0.7, percent=55, threshold=0)
        rgb = np.asarray(rgb.filter(f), np.float32)
        al = np.asarray(al.filter(f), np.float32)
        rgb = np.minimum(rgb, al[..., None])  # premultiplied: no colour above its alpha
        small = Image.fromarray(np.dstack([rgb, al]).astype(np.uint8), "RGBa")
    return small.convert("RGBA")


def background(n: int, c0=BG_IN, cy=0.42, seed=7) -> np.ndarray:
    """Radial teal gradient as float RGB (n, n, 3), dithered against banding, never tiled."""
    yy, xx = np.mgrid[0:n, 0:n].astype(np.float32) / (n - 1)
    d = np.clip(np.hypot(xx - 0.5, (yy - cy) * 1.05) / 0.72, 0, 1)[..., None] ** 1.3
    rgb = c0 * (1 - d) + BG_OUT * d
    rgb += (np.random.default_rng(seed).random((n, n, 1)).astype(np.float32) - 0.5) * 2.0
    return np.clip(rgb, 0, 255)


def glow(art: Image.Image, n: int, at, strength=0.85, blur=0.06) -> Image.Image:
    """A soft warm light the shape of the art, behind it."""
    a = Image.new("L", (n, n))
    a.paste(art.getchannel("A"), at)
    a = a.filter(ImageFilter.GaussianBlur(n * blur))
    g = Image.new("RGBA", (n, n), GLOW + (0,))
    g.putalpha(a.point(lambda v: int(min(255, v * strength))))
    return g


def rounded_mask(n: int, radius: float, ss: int = 4) -> np.ndarray:
    m = Image.new("L", (n * ss, n * ss), 0)
    ImageDraw.Draw(m).rounded_rectangle((0, 0, n * ss - 1, n * ss - 1), radius=radius * ss, fill=255)
    return np.asarray(m.resize((n, n), Image.BOX), np.float32) / 255.0


def tile(n: int, art: Image.Image, frac: float, art_cy: float = 0.5, c0=BG_IN, bg_cy=0.42, glow_k=0.85,
         glow_blur=0.06) -> Image.Image:
    """A rounded square tile: gradient, the art's glow, the art `frac` of the side (width, or height if taller)."""
    k = min(frac * n / art.width, frac * n / art.height)
    w, h = max(1, round(art.width * k)), max(1, round(art.height * k))
    a = down(art, (w, h), sharpen=False)
    at = ((n - w) // 2, round(n * art_cy - h / 2))
    img = Image.fromarray(np.dstack([background(n, c0, bg_cy), np.full((n, n), 255.0)]).astype(np.uint8), "RGBA")
    img.alpha_composite(glow(a, n, at, glow_k, glow_blur))
    img.alpha_composite(a, at)
    out = np.asarray(img, np.float32)
    out[..., 3] = rounded_mask(n, n * TILE_R) * 255
    return Image.fromarray(out.astype(np.uint8), "RGBA")


def key_points(logo: Image.Image) -> np.ndarray:
    """Opaque pixels of the key elements (the words, the egg's visible top), as (x, y) points."""
    a = np.asarray(logo, np.float32)[..., 3]
    keep = np.zeros(a.shape, bool)
    for x0, y0, x1, y1 in KEY_BOXES:
        keep[y0:y1, x0:x1] = True
    cx, top, wy, hw = EGG
    yy, xx = np.mgrid[0:a.shape[0], 0:a.shape[1]].astype(np.float32)
    keep |= (((xx - cx) / hw) ** 2 + ((yy - wy) / (wy - top)) ** 2 <= 1.0) & (yy < 360)
    ys, xs = np.nonzero(keep & (a > 128))
    return np.stack([xs, ys], 1).astype(np.float32)[::7]


def enclosing_circle(pts: np.ndarray):
    """Smallest circle around the points (a fine search around the box centre is plenty here)."""
    lo, hi = pts.min(0), pts.max(0)
    best = None
    c0 = (lo + hi) / 2
    for step in (24.0, 6.0, 1.5):
        cands = [c0 + np.array([dx, dy]) * step for dx in range(-8, 9) for dy in range(-8, 9)]
        for c in cands:
            r = float(np.sqrt(((pts - c) ** 2).sum(1)).max())
            if best is None or r < best[1]:
                best = (c, r)
        c0 = best[0]
    return best


def adaptive(logo: Image.Image, n: int = 432, ss: int = 4):
    """Android adaptive layers: foreground (logo only, transparent), background, monochrome. The whole logo inside the
    safe circle, like Retro Survivors' (nothing of it is ever cut by a launcher's mask)."""
    al = np.asarray(logo.getchannel("A")) > 64
    ys, xs = np.nonzero(al)
    c = np.array([(xs.min() + xs.max()) / 2, (ys.min() + ys.max()) / 2], np.float32)
    r = float(np.sqrt((xs - c[0]) ** 2 + (ys - c[1]) ** 2).max())
    big = n * ss
    k = SAFE_R * big / r  # logo pixels -> canvas pixels
    w, h = round(logo.width * k), round(logo.height * k)
    a = logo.convert("RGBa").resize((w, h), Image.LANCZOS).convert("RGBA")
    at = (round(big / 2 - c[0] * k), round(big / 2 - c[1] * k))
    fg = Image.new("RGBA", (big, big))
    fg.alpha_composite(a, at)  # the edges (tower, spear, leaves) may be cut: the key elements are in the circle
    fg_n = down(fg, n, sharpen=False)
    bg_big = Image.fromarray(np.dstack([background(big, cy=0.5), np.full((big, big), 255.0)]).astype(np.uint8), "RGBA")
    bg_big.alpha_composite(glow(a, big, at, 0.8))
    bg_n = down(bg_big, n, sharpen=False).convert("RGB").convert("RGBA")
    # monochrome: white, alpha from the logo's lightness (its dark outlines become the gaps that draw the shapes)
    px = np.asarray(fg_n, np.float32)
    lum = (px[..., :3] @ np.array([0.299, 0.587, 0.114], np.float32)) / 255.0
    s = np.clip((lum - 0.24) / (0.52 - 0.24), 0, 1)
    s = s * s * (3 - 2 * s)
    mono_a = px[..., 3] * s
    mono = Image.fromarray(np.dstack([np.full((n, n, 3), 255.0), mono_a]).astype(np.uint8), "RGBA")
    return fg_n, bg_n, mono, (c, r, k / ss, (at[0] / ss, at[1] / ss))


def mask_shape(n: int, shape: str) -> np.ndarray:
    yy, xx = np.mgrid[0:n, 0:n].astype(np.float32) + 0.5
    u, v = (xx - n / 2) / (n / 2), (yy - n / 2) / (n / 2)
    if shape == "circle":
        d = np.hypot(u, v)
    elif shape == "squircle":
        d = (np.abs(u) ** 4 + np.abs(v) ** 4) ** 0.25
    else:  # rounded square
        return rounded_mask(n, n * 0.2)
    return np.clip((1.0 - d) * n / 2 + 0.5, 0, 1)


def launcher(fg: Image.Image, bg: Image.Image, n: int, shape: str) -> Image.Image:
    """What a launcher shows: the 108 dp layers, the inner 72 dp... scaled to n, cut to its shape."""
    full = bg.copy()
    full.alpha_composite(fg)
    # the launcher draws the 108 dp square with ~18 dp around cut off by the mask's own size (inner 72 dp + margin)
    crop = round(full.width * (18 / 108) * 0.7)  # most launchers show a little more than the 72 dp safe circle
    full = full.crop((crop, crop, full.width - crop, full.height - crop))
    im = down(full, n, sharpen=n <= 64)
    a = np.asarray(im, np.float32)
    a[..., 3] *= mask_shape(n, shape)
    return Image.fromarray(a.astype(np.uint8), "RGBA")


def themed(mono: Image.Image, n: int, bgc=(40, 56, 82), fgc=(207, 225, 255)) -> Image.Image:
    """Android 13 themed icon: the monochrome layer tinted by the wallpaper's colours, in a circle."""
    crop = round(mono.width * (18 / 108) * 0.7)
    m = mono.crop((crop, crop, mono.width - crop, mono.height - crop))
    m = down(m, n)
    a = np.asarray(m, np.float32)[..., 3:] / 255.0
    rgb = np.array(bgc, np.float32) * (1 - a) + np.array(fgc, np.float32) * a
    out = np.dstack([rgb, mask_shape(n, "circle") * 255])
    return Image.fromarray(out.astype(np.uint8), "RGBA")


def preview(tile_master, small_tiles, fg, bg, mono, path: Path) -> None:
    """One sheet, 1920 x 1080 at most, to check everything at once."""
    from PIL import ImageFont
    W, H = 1920, 1080
    sheet = Image.new("RGBA", (W, H), (44, 38, 58, 255))
    d = ImageDraw.Draw(sheet)
    try:
        font = ImageFont.truetype(str(ROOT / "game" / "assets" / "fonts" / "Nunito-SemiBold.ttf"), 22)
    except OSError:
        font = ImageFont.load_default()

    def label(x, y, text, col=(236, 232, 240)):
        d.text((x, y), text, fill=col, font=font)

    x = 40
    for shape, name in (("circle", "cercle"), ("squircle", "squircle"), ("rounded", "carré arrondi")):
        sheet.alpha_composite(launcher(fg, bg, 240, shape), (x, 36))
        label(x, 286, name)
        x += 280
    sheet.alpha_composite(themed(mono, 240), (x, 36))
    label(x, 286, "thème Android 13")
    x += 290
    for shape in ("circle", "squircle"):
        sheet.alpha_composite(launcher(fg, bg, 140, shape), (x, 86))
        x += 160
    label(x - 320, 286, "taille téléphone (140 px)")
    # the tile and every size of the .ico, on dark then on light
    y = 340
    sheet.alpha_composite(down(tile_master, 300, sharpen=False), (40, y))
    label(40, y + 306, "icon.png (fenêtre, navigateur)")
    sheet.alpha_composite(small_tiles[192], (380, y + 54))
    label(380, y + 306, "Android 192")
    x = 620
    for s in sorted(ICO_SIZES, reverse=True):
        sheet.alpha_composite(small_tiles[s], (x, y + 300 - s))
        label(x, y + 306, str(s))
        x += s + (26 if s > 40 else 20)
    y = 720
    d.rectangle((0, y, W, H), fill=(234, 234, 240, 255))
    x = 40
    for s in sorted(ICO_SIZES, reverse=True):
        sheet.alpha_composite(small_tiles[s], (x, y + 290 - s))
        label(x, y + 300, str(s), (60, 56, 70))
        x += s + (26 if s > 40 else 20)
    # the smallest at x4 (nearest neighbour) to judge their pixels
    x += 30
    for s in (32, 24, 16):
        z = small_tiles[s].resize((s * 4, s * 4), Image.NEAREST)
        sheet.alpha_composite(z, (x, y + 290 - s * 4))
        label(x, y + 300, f"{s} x4", (60, 56, 70))
        x += s * 4 + 24
    save(sheet.convert("RGB"), path)


def backup() -> None:
    dst = DOCS / "archive"
    dst.mkdir(parents=True, exist_ok=True)
    for f in list(BRAND.glob("icon*.png")) + list(BRAND.glob("icon*.ico")) + list(DOCS.glob("icon*")):
        if f.is_file() and not (dst / f.name).exists():
            shutil.copy2(f, dst / (("assets_" if f.parent == BRAND else "") + f.name))
    print("anciennes icônes copiées dans", dst.relative_to(ROOT))


def main() -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument("--backup", action="store_true", help="copy the current icons to docs/brand/archive/ first")
    if ap.parse_args().backup:
        backup()
    logo = Image.open(BRAND / "logo.png").convert("RGBA")
    egg = egg_of(logo)
    big = tile(MASTER, logo, LOGO_W)
    small_egg = tile(MASTER, egg, EGG_W, art_cy=0.53, c0=BG_IN_EGG, bg_cy=0.5, glow_k=1.0, glow_blur=0.04)
    sizes = sorted(set(ICO_SIZES + [192, 512]))
    tiles = {s: down(small_egg if s < SMALL else big, s) for s in sizes}
    save(tiles[512], BRAND / "icon.png")
    save(tiles[192], BRAND / "icon_192.png")
    # .ico: every size given as its own image (Pillow writes the matching one, it does not resize them)
    tiles[256].save(BRAND / "icon.ico", format="ICO", sizes=[(s, s) for s in ICO_SIZES],
                    append_images=[tiles[s] for s in ICO_SIZES if s != 256])
    with Image.open(BRAND / "icon.ico") as ico:
        for s in ICO_SIZES:
            ico.size = (s, s)
            got = np.asarray(ico.convert("RGBA"), np.int16)
            want = np.asarray(tiles[s], np.int16)
            assert got.shape == want.shape and np.abs(got - want).max() <= 1, f"ICO {s}: not the image given"
    fg, bg, mono, (c, r, k, at) = adaptive(logo)
    save(fg, BRAND / "icon_fg.png")
    save(bg, BRAND / "icon_bg.png")
    save(mono, BRAND / "icon_mono.png")
    # deliverables for use elsewhere
    save(big, DOCS / "icon_1024.png")
    for s in (512, 256, 128, 64, 48, 32, 16):
        save(tiles[s], DOCS / f"icon_{s}.png")
    shutil.copy2(BRAND / "icon.ico", DOCS / "icon.ico")
    preview(big, tiles, fg, bg, mono, PREVIEW / "preview.png")
    print(f"Android : logo entier dans un cercle de {r * k:.0f} px sur 432 (rayon {r * k / 432:.1%}, limite 33,3 %)")
    print("icônes écrites dans", BRAND.relative_to(ROOT), "; planche :", (PREVIEW / "preview.png").relative_to(ROOT))


if __name__ == "__main__":
    main()
