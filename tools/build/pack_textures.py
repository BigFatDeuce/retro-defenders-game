"""Pages d'atlas du build PC compressées sans perte (EX-306, D113).

    python tools/build/pack_textures.py [dossier de sortie]      (défaut : build/texpack)

Le projet importe ses atlas en BC7 (compression GPU, 8 bits par pixel, mipmaps) : parfait à l'écran, mais
10,7 Go, car la moitié de chaque atlas est du vide que le BC7 ne réduit pas. Ce script reprend les données BC7
exactes produites par l'import de Godot (game/.godot/imported/*.bptc.ctex ou *.s3tc.ctex, à jour : lancer l'import avant) et
les compresse en zstd niveau 19 : environ 2,2 Go, octet pour octet les mêmes textures une fois décompressées
(src/core/tex_pack.gd les lit au chargement). Sortie : <dossier>/<atlas>/<page>.rdz ; « RDZ1 », taille u32
des données décompressées, puis une trame zstd du .ctex entier. Incrémental : une page dont le .ctex n'a pas
changé n'est pas recompressée.
"""
import os
import re
import struct
import sys
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

import zstandard

ROOT = Path(__file__).resolve().parents[2]
GAME = ROOT / "game"
FOLDERS = ("characters", "characters_1x", "monsters", "monsters_1x", "fx")  # = TexPack.FOLDERS
LEVEL = 19


def pages():
    for folder in FOLDERS:
        for imp in sorted((GAME / "assets" / "gen" / folder).glob("*.png.import")):
            if not imp.with_suffix("").exists():
                continue  # an .import left behind by a page that no longer exists
            # BC7 (high_quality) or S3TC/DXT5: the PC's GPU format, whatever the import chose
            m = re.search(r'path\.(?:bptc|s3tc)="res://(.*?)"', imp.read_text(encoding="utf-8"))
            if not m:
                sys.exit(f"{imp} : pas d'import compressé pour PC (compress/mode=2 attendu)")
            yield folder, imp.name[:-len(".png.import")], GAME / m.group(1)


def pack(job, out):
    folder, name, ctex = job
    dst = out / folder / (name + ".rdz")
    if not ctex.exists():
        sys.exit(f"{ctex} absent : lancer l'import de Godot")
    if dst.exists() and dst.stat().st_mtime >= ctex.stat().st_mtime:
        return ctex.stat().st_size, dst.stat().st_size, False
    raw = ctex.read_bytes()
    if raw[:4] != b"GST2" or struct.unpack_from("<I", raw, 36)[0] != 0:
        sys.exit(f"{ctex} : format inattendu")
    z = zstandard.ZstdCompressor(level=LEVEL).compress(raw)
    dst.parent.mkdir(parents=True, exist_ok=True)
    tmp = dst.with_suffix(".tmp")
    tmp.write_bytes(b"RDZ1" + struct.pack("<I", len(raw)) + z)
    os.replace(tmp, dst)
    return len(raw), dst.stat().st_size, True


def main():
    out = Path(sys.argv[1]) if len(sys.argv) > 1 else ROOT / "build" / "texpack"
    jobs = list(pages())
    keep = {out / f / (n + ".rdz") for f, n, _ in jobs}
    for old in out.rglob("*.rdz") if out.exists() else []:
        if old not in keep:
            old.unlink()  # a page that no longer exists
    with ThreadPoolExecutor(os.cpu_count()) as ex:
        res = list(ex.map(lambda j: pack(j, out), jobs))
    a = sum(r[0] for r in res)
    b = sum(r[1] for r in res)
    print(f"texpack : {len(jobs)} pages ({sum(r[2] for r in res)} recompressées), BC7 {a / 1e9:.2f} Go -> {b / 1e9:.2f} Go dans {out}")


if __name__ == "__main__":
    main()
