"""Versions courtes des sons de mort et des cris d'attaque trop longs des monstres (EX-295, D108). Les morts de monstres arrivent par dizaines dans une grosse
vague : les sons de mort du client (0,8 à 4 s, celui par défaut 4,1 s) se chevauchaient en une répétition pénible.
Chaque son de mort est raccourci à son attaque : les LEN premières secondes, fondu de sortie de FADE s, sans
métadonnées, à côté de l'original : <nom>_court.mp3. Les originaux ne sont pas modifiés.

    python tools/build/short_sounds.py
"""
import json
import subprocess
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
SFX = ROOT / "game" / "assets" / "gen" / "audio" / "sfx"
LEN, FADE = 0.55, 0.22
ATTACK_LEN, ATTACK_MAX = 0.8, 1.0  # monster attack cries over ATTACK_MAX s are cut to ATTACK_LEN s


def sources():
    names = json.loads((ROOT / "game" / "data" / "sfx_map.json").read_text(encoding="utf-8"))["map"]
    lengths = json.loads((ROOT / "game" / "data" / "sfx_lengths.json").read_text(encoding="utf-8"))
    out = [(p, LEN) for p in SFX.glob("*_Die.mp3")]
    for key in ("death",):  # the death sound of monsters without their own
        out.append((SFX / f"{names[key]}.mp3", LEN))
    # monster attack cries (heard at every blow of every monster in a fight)
    out += [(p, ATTACK_LEN) for p in SFX.glob("*_Anim[0-9].mp3") if lengths.get(p.stem, 0) > ATTACK_MAX]
    return out


def shorten(job) -> str:
    src, LEN = job
    dst = src.with_name(src.stem + "_court.mp3")
    subprocess.run(["ffmpeg", "-y", "-hide_banner", "-loglevel", "error", "-i", str(src), "-t", str(LEN),
                    "-af", f"afade=t=out:st={LEN - FADE}:d={FADE}", "-map_metadata", "-1", "-fflags", "+bitexact",
                    "-c:a", "libmp3lame", "-b:a", "128k", str(dst)], check=True)
    return dst.name


def main():
    with ThreadPoolExecutor(8) as ex:
        done = list(ex.map(shorten, sources()))
    print(f"{len(done)} sons courts écrits dans {SFX}")


if __name__ == "__main__":
    main()
