import sys
from pathlib import Path
sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "build"))
import compose_map as C
from concurrent.futures import ProcessPoolExecutor
from PIL import Image, ImageDraw, ImageFont
syms = sys.argv[2:]
with ProcessPoolExecutor(3) as ex:
    res = list(ex.map(C.job_tile, [(s, 0) for s in syms]))
f = ImageFont.truetype("C:/Windows/Fonts/segoeui.ttf", 16)
cw, ch = 300, 230
cols = 6
im = Image.new("RGB", (cw * cols, ch * ((len(syms) + cols - 1) // cols)), (40, 40, 40)); d = ImageDraw.Draw(im)
for i, (s, fr, m) in enumerate(res):
    t = Image.open(C.B.GEN / "decor" / f"{s}@0.png"); w, h = t.size; t.thumbnail((cw - 10, ch - 30))
    x, y = (i % cols) * cw, (i // cols) * ch
    im.paste(t, (x + 5, y + 25), t); d.text((x + 5, y + 3), f"{s} {w}x{h}", fill="white", font=f)
im.save(sys.argv[1]); print(sys.argv[1])
