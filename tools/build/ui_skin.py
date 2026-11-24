"""Interface skin from the client's own vector UI (loader.swf): buttons rendered in high definition,
for 9-slice styleboxes in Godot (game/assets/gen/ui/skin/). Also prints the palette sampled from the
client's panels, used by src/ui/ui_theme.gd.

Usage: python tools/build/ui_skin.py
"""
import json
import sys
from pathlib import Path

import numpy as np
from PIL import Image

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / "tools" / "swf"))
import render as R  # noqa: E402
import swf as S  # noqa: E402

sys.path.insert(0, str(ROOT / "tools"))
from local_paths import CLIENT  # noqa: E402  (D137)
LOADER = CLIENT / "loader.swf"
OUT = ROOT / "game" / "assets" / "gen" / "ui" / "skin"
SCALE = 4.0
PARTS = ["ButtonToggleUp", "ButtonToggleDown", "ButtonNormalUp", "ButtonNormalDown", "ButtonSpellsUp",
         "ButtonSpellsDown", "SeasonRewardBackground", "ShortcutsChatReplacementPanel", "UI_BannerTitleIcon",
         "StarBorder", "ProgressBarSemiCornerRenderer", "KamaSymbol", "Heart", "Coeur", "Star", "StarSymbol",
         "SimpleSword", "IconNeutral", "IconEarth", "IconFire", "IconWater", "IconAir", "UI_MapExplorerFlag"]


def main():
    s = S.SWF(LOADER.read_bytes())
    lib = R.Library()
    lib.add(s)
    OUT.mkdir(parents=True, exist_ok=True)
    meta = {}
    for name in PARTS:
        if name not in s.exports:
            print("absent :", name)
            continue
        ra = R.render_symbol(lib, name, None, scale=SCALE, canvas_size=(1600, 900), origin=(300, 300), max_frames=1,
                             supersample=4)
        fr, _, _ = R.crop_frames(ra.frames, ra.origin, pad=2)
        im = Image.fromarray(fr[0], "RGBA")
        im.save(OUT / f"{name}.png")
        a = np.asarray(im)
        opaque = a[a[:, :, 3] > 250][:, :3]
        mean = opaque.mean(axis=0).astype(int).tolist() if len(opaque) else None
        centre = a[a.shape[0] // 2, a.shape[1] // 2].tolist()
        meta[name] = {"size": list(im.size), "mean": mean, "centre": centre}
        print(name, im.size, "moyenne", mean, "centre", centre)
    (OUT / "skin.json").write_text(json.dumps(meta, indent=1), encoding="utf-8")


if __name__ == "__main__":
    main()


# ------------------------------------------------------------------ modern buttons (procedural, Dofus palette)
def rounded_button(w, h, radius, top, bottom, border, highlight=None, inner_shadow=False, shadow=True, ss=4):
    """Rounded rectangle with a vertical gradient, a 2 px border, an optional top highlight, an optional
    inner shadow (pressed state) and a soft drop shadow, supersampled then reduced."""
    W, H, r = w * ss, h * ss, radius * ss
    sh = 6 * ss if shadow else 0
    yy, xx = np.mgrid[0:H + sh, 0:W].astype(float)

    def sdf(x, y, x0, y0, x1, y1, rad):  # signed distance to a rounded rectangle
        cx, cy = (x0 + x1) / 2, (y0 + y1) / 2
        qx = np.abs(x - cx) - ((x1 - x0) / 2 - rad)
        qy = np.abs(y - cy) - ((y1 - y0) / 2 - rad)
        return np.hypot(np.maximum(qx, 0), np.maximum(qy, 0)) + np.minimum(np.maximum(qx, qy), 0) - rad

    body = sdf(xx, yy, 0, 0, W, H, r)
    inside = np.clip(0.5 - body, 0, 1)
    t = np.clip(yy / H, 0, 1)[..., None]
    col = np.array(top, float) * (1 - t) + np.array(bottom, float) * t
    out = np.zeros((H + sh, W, 4))
    if shadow:
        s = sdf(xx, yy, 0, 3 * ss, W, H + 3 * ss, r)
        a = np.clip(1 - (s + 4 * ss) / (8 * ss), 0, 1) * 0.35
        out[..., 3] = a
    bw = 2 * ss
    edge = np.clip(0.5 - np.abs(body + bw / 2) + bw / 2, 0, 1)
    rgb = col.copy()
    if highlight is not None:
        hl = sdf(xx, yy, bw, bw, W - bw, H * 0.55, max(r - bw, 1))
        band = np.clip(0.5 - hl, 0, 1) * np.clip((H * 0.55 - yy) / (H * 0.5), 0, 1)
        rgb = rgb + (np.array(highlight[:3], float) - rgb) * (band[..., None] * highlight[3])
    if inner_shadow:
        k = np.clip(1 - yy / (H * 0.35), 0, 1)[..., None] * 0.35
        rgb = rgb * (1 - k)
    rgb = rgb * (1 - edge[..., None]) + np.array(border, float) * edge[..., None]
    a_body = inside
    out[..., :3] = rgb
    out[..., 3] = np.maximum(out[..., 3] * (1 - a_body), a_body)
    img = Image.fromarray(np.clip(out, 0, 255).astype(np.uint8) if False else out.astype(np.float32).clip(0, 255).astype(np.uint8), "RGBA")
    img = Image.fromarray((np.concatenate([out[..., :3], out[..., 3:4] * 255], axis=2)).clip(0, 255).astype(np.uint8), "RGBA")
    return img.resize((w, h + (6 if shadow else 0)), Image.LANCZOS)


def modern_buttons():
    # 0.6: flatter pills (Dofus Unity), primary orange and secondary dark bronze
    v2 = {
        "PrimaryNormal": dict(top=(255, 158, 70), bottom=(236, 104, 18), border=(170, 72, 10), highlight=(255, 236, 210, 0.28)),
        "PrimaryHover": dict(top=(255, 178, 98), bottom=(246, 120, 30), border=(190, 86, 16), highlight=(255, 244, 228, 0.38)),
        "PrimaryPressed": dict(top=(204, 86, 14), bottom=(226, 104, 22), border=(140, 56, 8), inner_shadow=True),
        "PrimaryDisabled": dict(top=(92, 82, 72), bottom=(74, 66, 58), border=(60, 52, 44)),
        "SecondaryNormal": dict(top=(58, 47, 37), bottom=(40, 32, 25), border=(140, 108, 62), highlight=(255, 230, 190, 0.08)),
        "SecondaryHover": dict(top=(76, 62, 48), bottom=(52, 42, 32), border=(222, 170, 92), highlight=(255, 230, 190, 0.12)),
        "SecondaryPressed": dict(top=(30, 24, 19), bottom=(44, 36, 28), border=(170, 128, 70), inner_shadow=True),
        "SecondaryDisabled": dict(top=(44, 38, 33), bottom=(36, 31, 27), border=(70, 60, 50)),
    }
    for name, kw in v2.items():
        img = rounded_button(96, 64, 22, **kw)
        img.save(OUT / f"{name}.png")
        print(name, img.size)
    states = {
        "ModernNormal": dict(top=(255, 146, 58), bottom=(232, 92, 10), border=(150, 58, 6), highlight=(255, 244, 228, 0.55)),
        "ModernHover": dict(top=(255, 166, 86), bottom=(242, 108, 22), border=(160, 64, 8), highlight=(255, 248, 236, 0.65)),
        "ModernPressed": dict(top=(196, 78, 12), bottom=(222, 98, 18), border=(130, 48, 6), inner_shadow=True),
        "ModernDisabled": dict(top=(196, 188, 166), bottom=(168, 160, 138), border=(120, 112, 94), highlight=(255, 255, 255, 0.25)),
    }
    for name, kw in states.items():
        img = rounded_button(96, 64, 18, **kw)
        img.save(OUT / f"{name}.png")
        print(name, img.size)


if __name__ == "__main__" and "--modern" in sys.argv:
    OUT.mkdir(parents=True, exist_ok=True)
    modern_buttons()
