"""Translation tables of the game (EX-278, D102).

    python tools/build/i18n.py            builds game/i18n/<lang>.json and reports what is still missing

Sources (French, the key):
  - the interface: every text literal of the game's scripts (debug output and identifiers left out);
  - the data: the shown fields (I18n.DATA_KEYS) of the data files the game translates when it reads them.
Translations, by priority:
  1. tools/i18n/t_*.json, written by hand for the game's own texts (and to override an official name):
     {"French": ["English", "Español", "Deutsch", "Português"]};
  2. the client's official language files (extract/lang/json vs json_<lang>): classes, spells, monsters and their
     families, items and sets, areas and sub-areas; matched by the client's id, so "Bouftou" becomes "Gobball".
A key without translation stays French in game; audit/i18n_missing.json lists them per language.
"""
import json
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
GAME = ROOT / "game"
LANG = ROOT / "extract" / "lang"
MANUAL = ROOT / "tools" / "i18n"
LANGS = ["en", "es", "de", "pt"]
DATA_KEYS = {"name", "desc", "role", "title", "label", "tagline", "region", "strengths", "weaknesses", "family", "set"}
SHOWN = ["classes", "spells", "outfits", "monsters", "items", "heroes", "progression", "campaign", "ultimate", "special_waves"]
SKIP_LINE = re.compile(r"\bprint\(|push_error\(|push_warning\(|assert\(|print_rich\(")
# texts of the code that are not shown (identifiers, theme types, fonts, audio buses, animation names)
NOT_TEXT = {"World", "Music", "Events", "Master", "Heart", "Star", "Anim0", "Die", "Panel", "Button", "Label",
            "Secondary", "Primary", "Normal", "Hover", "Pressed", "Disabled", "Nunito", "Fredoka", "Segoe UI", "Arial",
            "SFX", "UI", "Retro Defenders", "Stage", "View", "Windows", "Linux", "FreeBSD", "Hud",
            "Play", "Rename", "Reset", "Delete", "Lou", "Lou la Iop", "Logo", "Tip"}
# command lines and HTTP headers written by the code (the updater's script, JavaScript calls): never shown
NOT_SHOWN = re.compile(r"^(@echo|#!|/bin/sh|command -v|while kill|unpack|restart|rm -|cp -a|\[ -d|chcp |cd |:|tasklist|mkdir |tar|del |if |robocopy|find\.exe|timeout\.exe|\(rmdir |User-Agent: |Accept: |window\.)")
sys.path.insert(0, str(ROOT / "tools" / "build"))
from i18n_wrap import literals  # noqa: E402


def code_texts() -> set:
    out = set()
    for f in sorted((GAME / "src").rglob("*.gd")):
        if "dev" in f.parts:
            continue
        src = f.read_text(encoding="utf-8")
        for a, b, text in literals(src):
            ls = src.rfind("\n", 0, a) + 1
            le = src.find("\n", a)
            line = src[ls:le if le >= 0 else len(src)]
            if SKIP_LINE.search(line) or text.startswith(("[", "--", "res://", "user://", "*.")):
                continue
            if f.name == "ultimate_gen.gd" and not re.search(r"Étape|Mode Ultime|Défi|Variante|Panoplie", text):
                continue  # the generator's own checks (logs)
            t = text.replace("\\n", "\n").replace('\\"', '"').replace("\\\\", "\\")
            if t in NOT_TEXT or "function(" in t or "@" in t or NOT_SHOWN.match(t):
                continue
            if re.search(r"[ À-ÿ×]", t) and re.search(r"[A-Za-zÀ-ÿ]{2,}", t):
                out.add(t)
            elif re.fullmatch(r"[A-ZÀ-Ý][a-zà-ÿ]{2,}[ !?.…]*", t):
                out.add(t)  # a single word shown as is: "Pause", "Options", "Retour"
    return out


def data_texts() -> set:
    out = set()

    def walk(v, k=None):
        if isinstance(v, dict):
            for kk, vv in v.items():
                walk(vv, kk)
        elif isinstance(v, list):
            for x in v:
                walk(x, k)
        elif isinstance(v, str) and k in DATA_KEYS and re.search(r"[A-Za-zÀ-ÿ]", v):
            out.add(v)

    for name in SHOWN:
        walk(json.loads((GAME / "data" / f"{name}.json").read_text(encoding="utf-8")))
    for f in sorted((GAME / "data" / "maps").glob("*.json")):
        walk(json.loads(f.read_text(encoding="utf-8")))
    return out


def _lang_file(lang: str, name: str) -> dict:
    p = LANG / "json" / f"{name}.json" if lang == "fr" else LANG / f"json_{lang}" / f"{name}_{lang}.json"
    return json.loads(p.read_text(encoding="utf-8"))


def official(lang: str) -> dict:
    """French name -> official name in `lang`, by the client's ids."""
    pairs = []

    def table(name, path, field="n"):
        fr, tr = _lang_file("fr", name), _lang_file(lang, name)
        for key in path:
            fr, tr = fr.get(key, {}), tr.get(key, {})
        for i, v in fr.items():
            w = tr.get(i)
            if isinstance(v, dict) and isinstance(w, dict) and isinstance(v.get(field), str) and isinstance(w.get(field), str):
                pairs.append((v[field], w[field]))
            elif isinstance(v, str) and isinstance(w, str):
                pairs.append((v, w))

    table("monsters", ["M"])
    table("monsters", ["MR"])
    table("monsters", ["MSR"])
    table("spells", ["S"])
    table("classes", ["G"], "sn")
    table("items", ["I", "u"])
    table("items", ["I", "u"], "d")
    table("itemsets", ["IS"])
    table("maps", ["MA", "a"])
    table("maps", ["MA", "sa"])
    table("maps", ["MA", "sua"])
    out = {}
    for fr, tr in pairs:
        fr, tr = fr.strip(), tr.strip()
        if fr and tr and fr not in out:
            out[fr] = tr
    return out


def main() -> int:
    sys.stdout.reconfigure(encoding="utf-8")
    sources = code_texts() | data_texts()
    (MANUAL).mkdir(parents=True, exist_ok=True)
    (MANUAL / "sources.json").write_text(json.dumps(sorted(sources), ensure_ascii=False, indent=0), encoding="utf-8")
    missing = {}
    # hand translations: tools/i18n/t_*.json, {"French": ["English", "Español", "Deutsch", "Português"]}
    hand = {}
    for f in sorted(MANUAL.glob("t_*.json")):
        for k, v in json.loads(f.read_text(encoding="utf-8")).items():
            if k in hand and hand[k] != v:
                print(f"traduction en double, {f.name} l'emporte : {k}")
            hand[k] = v
    unused = sorted(k for k in hand if k not in sources)
    if unused:
        print(f"{len(unused)} traduction(s) sans texte source (texte changé ?) :", unused[:12])
    for li, lang in enumerate(LANGS):
        off = official(lang)
        man = {k: v[li] for k, v in hand.items() if isinstance(v, list) and len(v) == len(LANGS) and v[li]}
        table = {}
        for s in sorted(sources):
            if s in man:
                table[s] = man[s]
            elif s in off:
                table[s] = off[s]
        # official names also reach texts glued at run time ("Panoplie du Bouftou" in a template, a family...)
        miss = sorted(s for s in sources if s not in table)
        missing[lang] = miss
        out = GAME / "i18n" / f"{lang}.json"
        out.parent.mkdir(parents=True, exist_ok=True)
        out.write_text(json.dumps(table, ensure_ascii=False, indent=0, sort_keys=True), encoding="utf-8")
        n_off = sum(1 for s in table if s not in man)
        print(f"{lang}: {len(table)} / {len(sources)} traduits ({n_off} officiels, {len(table) - n_off} à la main), {len(miss)} manquants")
    (ROOT / "audit" / "i18n_missing.json").write_text(json.dumps(missing, ensure_ascii=False, indent=1), encoding="utf-8")
    return 0


if __name__ == "__main__":
    sys.exit(main())
