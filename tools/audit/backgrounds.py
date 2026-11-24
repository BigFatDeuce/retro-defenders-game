"""Thumbnails of the full-map background symbols (g1/g2), rendered at low scale."""
import sys
from pathlib import Path
from concurrent.futures import ProcessPoolExecutor
sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "swf"))
import swf as S, render as R
from PIL import Image, ImageDraw, ImageFont
import skia
sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
from local_paths import CLIENT  # noqa: E402  (D137)
C = str(CLIENT / "clips" / "gfx") + "/"

def thumb(args):
    f, sym, scale = args
    s = S.SWF(C + f + ".swf"); lib = R.Library(); lib.add(s)
    pl = R.Player(lib); root = pl.root_instance(sym)
    W, H = int(1400 * scale), int(900 * scale)
    px = scale / 20
    R.CURRENT_PX_PER_TWIP[0] = px
    surf = skia.Surface(W, H); cv = surf.getCanvas(); cv.clear(skia.ColorTRANSPARENT)
    R.draw_instance(cv, root, S.Matrix(px, 0, 0, px, W / 2, H / 2), S.CX_IDENTITY, px)
    a = surf.makeImageSnapshot().toarray(colorType=skia.ColorType.kRGBA_8888_ColorType, alphaType=skia.AlphaType.kUnpremul_AlphaType)
    fr, _, _ = R.crop_frames([a], (W // 2, H // 2), pad=0)
    return f + "_" + sym, fr[0]

if __name__ == "__main__":
    out = sys.argv[1]; items = [a.split("_") for a in sys.argv[2:]]
    with ProcessPoolExecutor(3) as ex:
        res = list(ex.map(thumb, [(f, s, float(__import__("os").environ.get("TS", "0.32"))) for f, s in items]))
    fnt = ImageFont.truetype("C:/Windows/Fonts/segoeui.ttf", 16)
    cw, ch, cols = 340, 230, 6
    im = Image.new("RGB", (cw * cols, ch * ((len(res) + cols - 1) // cols)), (30, 30, 30)); d = ImageDraw.Draw(im)
    for i, (k, a) in enumerate(res):
        t = Image.fromarray(a, "RGBA"); t.thumbnail((cw - 8, ch - 26))
        x, y = (i % cols) * cw, (i // cols) * ch
        im.paste(t, (x + 4, y + 22), t); d.text((x + 4, y + 2), k, fill="white", font=fnt)
    im.save(out); print(out)
