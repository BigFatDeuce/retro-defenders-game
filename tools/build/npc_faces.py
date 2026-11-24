"""Profile icons (EX-383): the faces of non-player characters drawn by the Dofus Retro client for its dialogues
(clips/artworks/faces, the ones that are not a class's), rendered and cut into round-friendly square icons.

    tools/.venv/Scripts/python tools/build/npc_faces.py sheet      # every candidate face on a contact sheet (audit)
    tools/.venv/Scripts/python tools/build/npc_faces.py build      # the chosen ones -> game/assets/gen/profile_icons

The chosen faces and their names live in game/data/profile_icons.json ("faces": [{"id", "gfx", "name", "crop"}]);
"crop" frames the face in the rendered artwork (fractions of its width and height: x, y, size) so that it fills a
round icon. The client's files are only read.
"""
import json
import sys
from concurrent.futures import ProcessPoolExecutor
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import build_assets as B  # noqa: E402

FACES = B.CLIPS / "artworks" / "faces"
TMP = B.ROOT / "audit" / "npc_faces"
OUT = B.GEN / "profile_icons"
DATA = B.ROOT / "game" / "data" / "profile_icons.json"
SIZE = 256
ZOOM_OUT = 1.4  # the portrait taken from further away: head and shoulders, not the face alone (EX-390)


def candidates() -> list:
    """The faces of the client that are not a class's (the classes are gfx 10..121)."""
    out = []
    for p in FACES.glob("*.swf"):
        g = int(p.stem)
        if g >= 1000:
            out.append(g)
    return sorted(out)


def _render(job):
    try:
        return B.job_icon(job)
    except Exception as e:  # a few faces use a fill the SWF renderer does not know: left out
        return f"{job[0]}: {e.__class__.__name__}"


def render_all() -> None:
    TMP.mkdir(parents=True, exist_ok=True)
    jobs = [(str(FACES / f"{g}.swf"), str(TMP / f"{g}.png"), 512, True) for g in candidates() if not (TMP / f"{g}.png").exists()]
    with ProcessPoolExecutor() as ex:
        for r in ex.map(_render, jobs):
            if not str(r).endswith(".png"):
                print("non rendu :", r)


def sheet() -> None:
    from PIL import Image, ImageDraw
    render_all()
    gs = [g for g in candidates() if (TMP / f"{g}.png").exists()]
    cols = 10
    cell = 220
    im = Image.new("RGB", (cols * cell, ((len(gs) + cols - 1) // cols) * (cell + 24)), (40, 32, 26))
    d = ImageDraw.Draw(im)
    for i, g in enumerate(gs):
        f = Image.open(TMP / f"{g}.png").convert("RGBA")
        f.thumbnail((cell - 10, cell - 10))
        x, y = (i % cols) * cell, (i // cols) * (cell + 24)
        im.paste(f, (x + 5, y + 5), f)
        d.text((x + 6, y + cell + 4), str(g), fill=(255, 230, 180))
    out = B.ROOT / "audit" / "npc_faces_sheet.png"
    im.save(out)
    print(out)


def head_box(im):
    """A square around the head: the top of the figure, centred on where its opaque pixels sit in that band."""
    import numpy as np
    a = np.asarray(im)[:, :, 3] > 40
    ys, xs = np.nonzero(a)
    top, bottom = ys.min(), ys.max()
    left, right = xs.min(), xs.max()
    side = max(48, int(min(right - left, bottom - top) * 0.62))
    band = a[top:top + side]
    cols = np.nonzero(band.any(axis=0))[0]
    weights = band.sum(axis=0)[cols]
    cx = float((cols * weights).sum() / max(weights.sum(), 1))
    y0 = top - side * 0.06
    return (cx - side / 2, y0, cx + side / 2, y0 + side)


def build() -> None:
    from PIL import Image
    spec = json.loads(DATA.read_text(encoding="utf-8"))
    render_all()
    OUT.mkdir(parents=True, exist_ok=True)
    for f in spec["faces"]:
        src = Image.open(TMP / f"{f['gfx']}.png").convert("RGBA")
        w, h = src.size
        if "crop" in f:
            cx, cy, s = f["crop"]
            side = s * max(w, h)
            mx, my = cx * w, cy * h
        else:
            b = head_box(src)
            side = b[2] - b[0]
            mx, my = (b[0] + b[2]) / 2, (b[1] + b[3]) / 2
        # wider around the same head, the frame lowered a little so the extra room goes to the shoulders
        my += side * (ZOOM_OUT - 1.0) * 0.3
        side *= ZOOM_OUT
        box = (mx - side / 2, my - side / 2, mx + side / 2, my + side / 2)
        canvas = Image.new("RGBA", (round(side), round(side)), (0, 0, 0, 0))
        canvas.paste(src, (round(-box[0]), round(-box[1])), src)
        canvas = canvas.resize((SIZE, SIZE), Image.LANCZOS)
        canvas.save(OUT / f"{f['id']}.png")  # Pillow writes no metadata by default
    print("icônes de profil :", len(spec["faces"]), "->", OUT)
    # a contact sheet of the icons as they show (in a round frame) for the audit
    from PIL import ImageDraw
    cell = 140
    sheet = Image.new("RGB", (10 * cell, 3 * cell), (40, 32, 26))
    for i, f in enumerate(spec["faces"]):
        ic = Image.open(OUT / f"{f['id']}.png").resize((cell - 12, cell - 12), Image.LANCZOS)
        m = Image.new("L", ic.size, 0)
        ImageDraw.Draw(m).ellipse((0, 0, ic.size[0] - 1, ic.size[1] - 1), fill=255)
        bg = Image.new("RGBA", ic.size, (70, 55, 44, 255))
        bg.alpha_composite(ic)
        sheet.paste(bg, ((i % 10) * cell + 6, (i // 10) * cell + 6), m)
    sheet.save(B.ROOT / "audit" / "profile_icons_sheet.png")


if __name__ == "__main__":
    {"sheet": sheet, "build": build}[sys.argv[1] if len(sys.argv) > 1 else "sheet"]()
