"""Decode each class's spell list from the local Retro lang data.

Writes audit/class_spells.json and audit/class_spells.md (human-readable).
Usage: python class_spells.py <lang json dir> <out dir>
"""
import json
import re
import sys
from pathlib import Path

ELEMENT_OF_EFFECT = {
    91: "eau (vol)", 92: "terre (vol)", 93: "air (vol)", 94: "feu (vol)", 95: "neutre (vol)",
    96: "eau", 97: "terre", 98: "air", 99: "feu", 100: "neutre",
}

# Spell level array layout in Retro lang (index: meaning)
LEVEL_FIELDS = ["effects", "crit_effects", "ap", "range_min", "range_max", "crit_rate", "fail_rate",
                "linear", "line_of_sight", "free_cell", "boostable_range", "class_id?", "max_per_turn",
                "max_per_target", "cooldown", "zones", "states_required", "states_forbidden",
                "min_player_level", "fail_ends_turn", "id"]


def effect_text(E, eff):
    eid, a, b, c, turns, chance, extra = (eff + [None] * 7)[:7]
    tpl = E.get(str(eid), {}).get("d", f"effet {eid}")
    vals = {"1": a, "2": b, "3": c}

    def rep(m):
        expr = m.group(0)
        # templates look like "#1{~1~2 à }#2 (dommages Feu)"
        return expr
    txt = tpl
    # Resolve Dofus templates: #1{~1~2 à }#2  -> "a à b" (or "a" when b is null)
    txt = re.sub(r"#1\{~1~2 ([^}]*)\}#2", lambda m: f"{a} {m.group(1)}{b}" if b not in (None, 0) else f"{a}", txt)
    txt = re.sub(r"#(\d)", lambda m: str(vals.get(m.group(1)) if vals.get(m.group(1)) is not None else ""), txt)
    txt = re.sub(r"\{[^}]*\}", "", txt)
    if turns:
        txt += f" ({turns} tours)"
    if chance:
        txt += f" [{chance}%]"
    return txt.strip()


def main():
    lang = Path(sys.argv[1])
    out = Path(sys.argv[2])
    L = lambda n: json.loads((lang / f"{n}.json").read_text(encoding="utf-8"))
    classes = L("classes")["G"]
    spells = L("spells")["S"]
    E = L("effects")["E"]
    result = {}
    md = ["# Sorts des 12 classes — données locales Dofus Rétro (lang FR)\n",
          "Valeurs au niveau 5 du sort (niveau 6 si disponible pour les sorts de classe de haut niveau). "
          "Source : `spells_fr.swf` du CDN officiel du client, décodé par `tools/extract_lang.py`.\n"]
    for cid in sorted(classes, key=int):
        c = classes[cid]
        entry = {"id": int(cid), "name": c["sn"], "long_name": c.get("ln"), "short_desc": c.get("sd"),
                 "colors_male": c.get("p0"), "colors_female": c.get("p1"), "spells": []}
        md.append(f"\n## {c['sn']} — {c.get('ln', '')}\n\n_{c.get('sd', '')}_\n")
        md.append("| id | Sort | AP | Portée | Relance | Zone | Effets (niv. 5) | Éléments |\n|---|---|---|---|---|---|---|---|")
        for sid in c.get("s", []):
            sp = spells.get(str(sid))
            if not sp:
                continue
            lvl = sp.get("l5") or sp.get("l1")
            info = {"id": sid, "name": sp.get("n"), "desc": sp.get("d")}
            if lvl:
                fields = dict(zip(LEVEL_FIELDS, lvl))
                effs = fields["effects"] or []
                info.update(ap=fields["ap"], range=[fields["range_min"], fields["range_max"]],
                            cooldown=fields["cooldown"], zones=fields["zones"],
                            line_of_sight=fields["line_of_sight"], linear=fields["linear"],
                            effects=[effect_text(E, e) for e in effs],
                            effect_ids=[e[0] for e in effs],
                            elements=sorted({ELEMENT_OF_EFFECT[e[0]] for e in effs if e[0] in ELEMENT_OF_EFFECT}))
                md.append(f"| {sid} | **{sp.get('n')}** | {fields['ap']} | {fields['range_min']}-{fields['range_max']} | "
                          f"{fields['cooldown']} | `{fields['zones']}` | {'; '.join(info['effects'])} | {', '.join(info['elements'])} |")
            entry["spells"].append(info)
        result[c["sn"]] = entry
    (out / "class_spells.json").write_text(json.dumps(result, ensure_ascii=False, indent=1), encoding="utf-8")
    (out / "class_spells.md").write_text("\n".join(md) + "\n", encoding="utf-8")
    print("ok", {k: len(v["spells"]) for k, v in result.items()})


if __name__ == "__main__":
    main()
