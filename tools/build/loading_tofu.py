"""Loading screen of the browser version (EX-346): a Tofu runs along the download bar, chased by a Bouftou.

Cuts the two monsters' run (walk_R of game/assets/gen/loading/m1558 and m1566, the game's own sprites baked at x4)
into horizontal strips whose cells share the registration point, so the feet stay on the bar; writes them,
the logo and the Fredoka font as data URIs into game/assets/web/loading_shell.html, from the template
tools/build/web_shell.html (the export uses it as html/custom_html_shell). No metadata in the images.
The native boot scene (game/src/core/boot.gd) draws the same two sprites straight from the atlases.
"""
import base64
import io
import json
from pathlib import Path

from PIL import Image

ROOT = Path(__file__).resolve().parents[2]
GEN = ROOT / "game" / "assets" / "gen" / "loading"  # baked at x4 (build_assets.py loading): only ever shrunk (EX-354)
TEMPLATE = Path(__file__).with_name("web_shell.html")
OUT = ROOT / "game" / "assets" / "web" / "loading_shell.html"
RUNNERS = {"TOFU": (1558, 72, 1), "BOUFTOU": (1566, 112, 2)}  # gfx, cell height in CSS pixels, every n-th frame


def strip(gfx: int, step: int = 1) -> tuple[Image.Image, int, int, int, float]:
    meta = json.loads((GEN / f"m{gfx}.json").read_text(encoding="utf-8"))
    pages = [Image.open(GEN / p).convert("RGBA") for p in meta["pages"]]
    frames = meta["anims"]["walk_R"]["frames"][::step]  # half the frames of a long run: half the weight
    left = max(f["o"][0] for f in frames)
    right = max(f["r"][2] - f["o"][0] for f in frames)
    top = max(f["o"][1] for f in frames)
    bottom = max(f["r"][3] - f["o"][1] for f in frames)
    cw, ch = int(left + right + 2), int(top + max(bottom, 0) + 2)
    out = Image.new("RGBA", (cw * len(frames), ch), (0, 0, 0, 0))
    for i, f in enumerate(frames):
        x, y, w, h = f["r"]
        part = pages[f["p"]].crop((x, y, x + w, y + h))
        out.alpha_composite(part, (int(i * cw + left - f["o"][0] + 1), int(top - f["o"][1] + 1)))
    # registration point inside the cell (the monster's ground point), frame count, frame rate
    return out, len(frames), int(left + 1), int(top + 1), float(meta.get("fps", 60)) / step


def data_uri(img: Image.Image, height: int | None = None) -> str:
    """WebP (the page is downloaded before its bar can move: it must stay light), twice the CSS size for
    sharp high-density screens; a fresh image, so no metadata."""
    if height and img.height > height:
        img = img.resize((round(img.width * height / img.height), height), Image.LANCZOS)
    buf = io.BytesIO()
    clean = Image.new("RGBA", img.size)
    clean.paste(img)
    clean.save(buf, "WEBP", quality=88, method=6)
    return "data:image/webp;base64," + base64.b64encode(buf.getvalue()).decode()


def main() -> None:
    html = TEMPLATE.read_text(encoding="utf-8")
    for key, (gfx, css_h, step) in RUNNERS.items():
        img, n, ox, oy, fps = strip(gfx, step)
        k = css_h / img.height
        html = (html.replace(f"__{key}_IMG__", data_uri(img, 2 * css_h))
                .replace(f"__{key}_N__", str(n))
                .replace(f"__{key}_W__", f"{img.width / n * k:.2f}")
                .replace(f"__{key}_H__", str(css_h))
                .replace(f"__{key}_OX__", f"{ox * k:.2f}")
                .replace(f"__{key}_OY__", f"{oy * k:.2f}")
                .replace(f"__{key}_MS__", str(round(n * 1000 / fps))))  # the game's own pace (FlashSprite: atlas fps)
    logo = Image.open(ROOT / "game" / "assets" / "brand" / "logo.png").convert("RGBA")
    html = html.replace("__LOGO__", data_uri(logo, 360))
    font = (ROOT / "game" / "assets" / "fonts" / "Fredoka-Bold.ttf").read_bytes()
    html = html.replace("__FONT__", "data:font/ttf;base64," + base64.b64encode(font).decode())
    OUT.parent.mkdir(parents=True, exist_ok=True)
    OUT.write_text(html, encoding="utf-8", newline="\n")
    print(f"{OUT.relative_to(ROOT)}: {OUT.stat().st_size // 1024} KiB")


if __name__ == "__main__":
    main()
