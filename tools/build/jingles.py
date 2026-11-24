"""Victory / defeat jingles for the end of a battle, copied from the user's Ankama collection.

The client has no end-of-fight jingle (its musics are places and fights). The Dofus 2 game rip of the
collection holds two short cues, told apart by their melodic contour (tools: ffmpeg + numpy FFT):
  Track 36 (4.3 s)  bouncy fanfare climbing to ~990 Hz        -> victory
  Track 37 (3.3 s)  steadily falling line, 773 Hz -> 171 Hz   -> defeat ("wah-wah")
The sources are read only; copies are Ogg Vorbis without any metadata (D14 rules).

Usage: python tools/build/jingles.py
"""
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / "tools"))
from local_paths import MUSIC  # noqa: E402  (D137)
SRC = MUSIC / "Dofus 2 (Gamerip)"
OUT = ROOT / "game" / "assets" / "gen" / "audio" / "jingles"
JINGLES = {"victory": "Track 36", "defeat": "Track 37"}  # extension selon la collection (.mkv, .mp3…)
CLEAN = ["-map_metadata", "-1", "-map_chapters", "-1", "-fflags", "+bitexact", "-flags:a", "+bitexact",
         "-metadata:s:a:0", "encoder="]


def main():
    OUT.mkdir(parents=True, exist_ok=True)
    for name, src in JINGLES.items():
        found = sorted(SRC.glob(src + ".*"))
        if not found:
            print("absent :", SRC / src)
            continue
        p = found[0]
        dst = OUT / f"{name}.ogg"
        subprocess.run(["ffmpeg", "-hide_banner", "-loglevel", "error", "-y", "-i", str(p), "-vn", "-ac", "2",
                        "-ar", "44100", "-c:a", "libvorbis", "-q:a", "6", *CLEAN, str(dst)], check=True)
        print(name, "<-", src, dst.stat().st_size, "octets")


if __name__ == "__main__":
    main()
