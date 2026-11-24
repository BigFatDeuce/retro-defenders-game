"""Bake our own Effekseer effects (vfx/, EX-188) into image sheets the game plays in Compatibility mode.

The Effekseer Lab (vfx/godot, Forward+) plays the effect on pure black under an orthographic camera tilted like the
game's isometric view (bake/Bake.tscn); Godot's Movie Maker records every frame at a fixed rate; this script crops
the frames to a shared box, scales them and packs them into one sheet + JSON next to it. Only additive layers
survive the black key: the game draws the sheet with an additive blend (FxSheet).

Usage: python tools/build/bake_vfx.py VFX_Bell_Toll [--extent 8] [--fps 20] [--cell 512] [--lift 0]
Output: game/assets/gen/vfx/<id>.png + <id>.json  {cols, rows, frames, fps, cell, extent, origin}
"""
import argparse
import json
import math
import shutil
import subprocess
import tempfile
from pathlib import Path

import numpy as np
from PIL import Image

ROOT = Path(__file__).resolve().parents[2]
LAB = ROOT / "vfx" / "godot"
GODOT = ROOT / "tools" / "bin" / "godot" / "Godot_v4.7.2-stable_win64_console.exe"
OUT = ROOT / "game" / "assets" / "gen" / "vfx"
RENDER = 1024  # recorded window size (square)


def bake(eid: str, extent: float, fps: int, cell: int, lift: float) -> dict:
    manifest = json.loads((LAB / "vfx_manifest.json").read_text(encoding="utf-8"))
    item = next((m for m in manifest if m["id"] == eid), None)
    if item is None:
        raise SystemExit(f"{eid} absent du manifeste de l'atelier (vfx build --ids {eid})")
    frames_n = math.ceil(float(item["duration"]) * fps) + 2
    tmp = Path(tempfile.mkdtemp(prefix="bake_"))
    try:
        cmd = [str(GODOT), "--path", str(LAB), "--position", "20000,20000", "--rendering-method", "forward_plus", "--resolution", f"{RENDER}x{RENDER}",
               "--fixed-fps", str(fps), "--write-movie", str(tmp / "f.png"), "--quit-after", str(frames_n + 1),
               "res://bake/Bake.tscn", "--", f"--id={eid}", f"--extent={extent}", f"--lift={lift}"]
        subprocess.run(cmd, check=True, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, timeout=600)
        files = sorted(tmp.glob("f*.png"))[1:frames_n + 1]  # the first frame is drawn before the effect starts
        if not files:
            raise SystemExit("aucune image enregistrée (fenêtre Godot ?)")
        imgs = [np.asarray(Image.open(f).convert("RGB")) for f in files]
    finally:
        shutil.rmtree(tmp, ignore_errors=True)
    # drop the trailing black frames, keep one
    lit = [i for i, a in enumerate(imgs) if a.max() > 8]
    imgs = imgs[:min(len(imgs), (lit[-1] + 2) if lit else 1)]
    # one shared crop: the union of lit pixels over the whole effect, square, centred on the effect origin
    acc = np.zeros(imgs[0].shape[:2], bool)
    for a in imgs:
        acc |= a.max(axis=2) > 6
    ys, xs = np.nonzero(acc)
    h, w = acc.shape  # the window keeps the Lab project's size whatever --resolution says
    cx, cy = w / 2, h / 2
    half = max(abs(xs.min() - cx), abs(xs.max() - cx), abs(ys.min() - cy), abs(ys.max() - cy)) + 8 if len(xs) else cy
    half = int(half)
    box = (int(cx - half), int(cy - half), int(cx + half), int(cy + half))  # may exceed the frame: black padding
    cols = math.ceil(math.sqrt(len(imgs)))
    rows = math.ceil(len(imgs) / cols)
    sheet = Image.new("RGB", (cols * cell, rows * cell), (0, 0, 0))
    for i, a in enumerate(imgs):
        im = Image.fromarray(a).crop(box).resize((cell, cell), Image.LANCZOS)
        sheet.paste(im, ((i % cols) * cell, (i // cols) * cell))
    OUT.mkdir(parents=True, exist_ok=True)
    sheet.save(OUT / f"{eid}.png", optimize=True)  # derived media: no metadata
    # world units -> pixels of one cell; the effect origin sits at the centre of each cell
    meta = {"cols": cols, "rows": rows, "frames": len(imgs), "fps": fps, "cell": cell,
            "units_per_cell": extent * (2 * half) / min(w, h), "duration": float(item["duration"])}
    (OUT / f"{eid}.json").write_text(json.dumps(meta), encoding="utf-8")
    return meta


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("ids", nargs="+")
    ap.add_argument("--extent", type=float, default=8.0)
    ap.add_argument("--fps", type=int, default=20)
    ap.add_argument("--cell", type=int, default=384)
    ap.add_argument("--lift", type=float, default=0.0)
    a = ap.parse_args()
    for eid in a.ids:
        print(eid, bake(eid, a.extent, a.fps, a.cell, a.lift), flush=True)
    import build_assets
    build_assets.finish_import()


if __name__ == "__main__":
    main()
