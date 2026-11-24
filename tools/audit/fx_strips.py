"""Filmstrips of spell effects (8 frames each) for a class block, rendered caster->target."""
import sys, glob
from pathlib import Path
from concurrent.futures import ProcessPoolExecutor
sys.path.insert(0, str(Path(__file__).resolve().parent.parent / "swf"))
import swf as S, render as R
from avm1 import ASObject
from PIL import Image, ImageDraw, ImageFont
sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
from local_paths import CLIENT  # noqa: E402  (D137)
C = str(CLIENT / "clips" / "spells") + "/"

def one(n):
    try:
        s = S.SWF(C + n + '.swf'); lib = R.Library(); lib.add(s)
        orig = R.Player.__init__
        def init(self, *a, **k):
            orig(self, *a, **k)
            self.root_params = {'cellFrom': ASObject(x=0.0, y=0.0), 'cellTo': ASObject(x=220.0, y=0.0), 'angle': 0.0, 'level': 5.0}
        R.Player.__init__ = init
        ra = R.render_symbol(lib, (s, 0), None, scale=1.0, canvas_size=(520, 300), origin=(140, 170), max_frames=72)
        R.Player.__init__ = orig
        fr = ra.frames
        imp = [e[0] for e in ra.events if e[1] == 'impact']
        sel = [fr[min(len(fr) - 1, int(i * len(fr) / 8))] for i in range(8)]
        return n, sel, len(fr), imp[:1], [e[2] for e in ra.events if e[1] == 'sound'][:2]
    except Exception as e:
        return n, None, 0, [], [str(e)[:40]]

if __name__ == '__main__':
    block = int(sys.argv[1]); out = sys.argv[2]
    ids = sorted({Path(p).stem for p in glob.glob(C + '*.swf') if Path(p).stem.isdigit() and int(Path(p).stem) // 100 == block}, key=int)
    with ProcessPoolExecutor(12) as ex:
        res = list(ex.map(one, ids))
    fw, fh = 260, 150
    f = ImageFont.truetype('C:/Windows/Fonts/segoeui.ttf', 14)
    im = Image.new('RGB', (fw * 8 + 150, fh * len(res)), (46, 50, 56)); d = ImageDraw.Draw(im)
    for i, (n, sel, nf, imp, snd) in enumerate(res):
        d.text((6, i * fh + 6), f"{n}\n{nf}f imp {imp}\n{snd}", fill=(240, 220, 160), font=f)
        if sel:
            for k, a in enumerate(sel):
                t = Image.fromarray(a, 'RGBA').resize((fw, fh), Image.LANCZOS)
                im.paste(t, (150 + k * fw, i * fh), t)
        d.line([(0, (i + 1) * fh - 1), (im.width, (i + 1) * fh - 1)], fill=(80, 80, 80))
    im.save(out)
