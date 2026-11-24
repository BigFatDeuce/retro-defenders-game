"""Checks the hand translations (EX-278): same % markers in the same order in every language, and the official
names of the client (classes, spells, monsters, zones) used inside the translated sentences.

    python tools/audit/i18n_check.py [-v]
"""
import sys, json, re
from pathlib import Path
sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "build"))
sys.stdout.reconfigure(encoding="utf-8")
import i18n
hand = {}
for f in sorted(i18n.MANUAL.glob("t_*.json")):
    for k, v in json.loads(f.read_text(encoding="utf-8")).items():
        hand[k] = (f.name, v)
MARK = re.compile(r"%(?:\.\d+)?[dsf%]|%0\dd")
bad = 0
for k, (fn, v) in hand.items():
    if not isinstance(v, list) or len(v) != 4:
        print("FORMAT", fn, k); bad += 1; continue
    m = MARK.findall(k)
    for li, t in enumerate(v):
        if MARK.findall(t) != m:
            print("MARQUEURS", fn, i18n.LANGS[li], repr(k), "->", repr(t)); bad += 1
offs = {l: i18n.official(l) for l in i18n.LANGS}
# official names (2+ words or capitalised single words >= 5 letters) inside the French text
names = sorted((n for n in offs["en"] if len(n) >= 5 and n[0].isupper() and not n.startswith("“")), key=len, reverse=True)
names_set = set(names)
mismatch = 0
for k, (fn, v) in hand.items():
    if k in names_set:
        continue
    for n in names:
        if n in k and re.search(r"(?<![\wÀ-ÿ])" + re.escape(n) + r"(?![\wÀ-ÿ])", k):
            for li, l in enumerate(i18n.LANGS):
                o = offs[l].get(n, "")
                if o and o.lower() not in v[li].lower() and o != n:
                    if "-v" in sys.argv:
                        print(f"NOM {fn} {l}: «{n}» officiel «{o}» absent de : {v[li][:90]}")
                    mismatch += 1
print("erreurs de marqueurs :", bad, "· noms officiels non repris :", mismatch)
