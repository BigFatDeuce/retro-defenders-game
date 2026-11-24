"""Durée de chaque son du jeu (EX-295, D108) -> game/data/sfx_lengths.json (nom de fichier sans extension -> secondes).
Le jeu s'en sert pour n'utiliser que des sons courts aux morts des monstres et pour ne pas relancer un son long
avant qu'il ait fini (src/autoload/audio.gd). Durée audible : le silence de fin n'est pas compté.

    python tools/audit/sfx_lengths.py [--report]
"""
import json
import re
import subprocess
import sys
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
SFX = ROOT / "game" / "assets" / "gen" / "audio" / "sfx"


def audible(p: Path) -> float:
    # total length, minus a trailing silence (below -45 dB for 0.1 s or more) when the file ends on one
    out = subprocess.run(["ffmpeg", "-hide_banner", "-nostats", "-i", str(p), "-af", "silencedetect=n=-45dB:d=0.1",
                          "-f", "null", "-"], capture_output=True, text=True, encoding="utf-8", errors="replace").stderr
    m = re.search(r"Duration: (\d+):(\d+):([\d.]+)", out)
    total = int(m.group(1)) * 3600 + int(m.group(2)) * 60 + float(m.group(3)) if m else 0.0
    starts = [float(x) for x in re.findall(r"silence_start: ([\d.]+)", out)]
    ends = [float(x) for x in re.findall(r"silence_end: ([\d.]+)", out)]
    if starts and (len(ends) < len(starts) or ends[-1] >= total - 0.05):
        return round(max(0.05, starts[-1]), 2)
    return round(total, 2)


def main():
    files = sorted(SFX.glob("*.mp3"))
    with ThreadPoolExecutor(12) as ex:
        lengths = dict(zip((f.stem for f in files), ex.map(audible, files)))
    out = ROOT / "game" / "data" / "sfx_lengths.json"
    out.write_text(json.dumps(lengths, indent=0, ensure_ascii=False), encoding="utf-8")
    print(f"{len(lengths)} sons -> {out}")
    if "--report" in sys.argv:
        die = {k: v for k, v in lengths.items() if k.endswith("_Die")}
        print(f"morts de monstres : {len(die)}, > 0,8 s : {sum(v > 0.8 for v in die.values())}")
        for k, v in sorted(die.items(), key=lambda kv: -kv[1])[:25]:
            print(f"  {v:5.2f}  {k}")


if __name__ == "__main__":
    main()
