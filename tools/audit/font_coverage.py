"""Contrôle : tout caractère affiché par le jeu existe dans ses polices (Nunito, Fredoka) ou dans la police de
symboles (RDSymbols.ttf, tools/build/symbol_font.py). Sans cela le caractère dépend des polices du système : il
disparaît dans un navigateur et peut manquer sur Android (EX-258).

    python tools/audit/font_coverage.py      -> code 1 s'il manque un caractère
"""
import glob
import io
import os
import re
import sys
from pathlib import Path

from fontTools.ttLib import TTFont

ROOT = Path(__file__).resolve().parents[2]
FONTS = ROOT / "game" / "assets" / "fonts"


def main():
    text = set(TTFont(FONTS / "Nunito-SemiBold.ttf").getBestCmap()) & set(TTFont(FONTS / "Nunito-ExtraBold.ttf").getBestCmap())
    title = set(TTFont(FONTS / "Fredoka-SemiBold.ttf").getBestCmap()) & set(TTFont(FONTS / "Fredoka-Bold.ttf").getBestCmap())
    sym = set(TTFont(FONTS / "RDSymbols.ttf").getBestCmap())
    ok = (text & title) | sym
    miss = {}
    files = glob.glob(str(ROOT / "game" / "src" / "**" / "*.gd"), recursive=True)
    files += glob.glob(str(ROOT / "game" / "data" / "*.json")) + glob.glob(str(ROOT / "game" / "data" / "maps" / "*.json"))
    for f in files:
        txt = io.open(f, encoding="utf-8").read()
        if f.endswith(".gd"):
            # string literals only: comments may hold anything
            txt = "".join(re.findall(r'"((?:[^"\\\n]|\\.)*)"', "\n".join(l.split("  #")[0] for l in txt.splitlines() if not l.strip().startswith("#"))))
            txt = re.sub(r"\\u([0-9a-fA-F]{4})", lambda m: chr(int(m.group(1), 16)), txt)
        elif os.path.basename(f) in ("sfx_map.json", "spell_catalog.json"):
            continue
        for ch in set(txt):
            if ord(ch) > 126 and ord(ch) not in ok and not ch.isspace():
                miss.setdefault(ch, set()).add(os.path.basename(f))
    for ch, fs in sorted(miss.items()):
        print("manque %r U+%04X : %s" % (ch, ord(ch), ", ".join(sorted(fs)[:6])))
    print("polices : %d caractère(s) sans glyphe" % len(miss))
    return 1 if miss else 0


if __name__ == "__main__":
    sys.exit(main())
