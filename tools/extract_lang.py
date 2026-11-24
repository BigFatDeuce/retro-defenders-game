"""Evaluate Dofus Retro lang SWFs and dump their data as JSON.

Usage: python extract_lang.py <lang_swf_dir> <out_dir>
"""
import json
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).parent / "swf"))
from swf import SWF  # noqa: E402
from avm1 import Interpreter, to_json  # noqa: E402

BUILTINS = {"_global", "_root", "Object", "Array", "String", "Number", "Math", "random", "ASSetPropFlags"}


def run(path: Path):
    s = SWF(path)
    it = Interpreter()
    for fr in s.root.frames:
        for blob in fr.actions:
            it.execute(blob)
    for k, blobs in s.characters.items():
        if isinstance(k, tuple) and k[0] == "init":
            for b in blobs:
                it.execute(b)
    return {k: to_json(v) for k, v in it.globals.items() if k not in BUILTINS}


def main():
    src = Path(sys.argv[1])
    out = Path(sys.argv[2])
    out.mkdir(parents=True, exist_ok=True)
    for p in sorted(src.glob("*.swf")):
        try:
            data = run(p)
        except Exception as e:  # keep going; report
            print(f"FAIL {p.name}: {e}")
            continue
        name = p.stem.rsplit("_", 1)[0]
        (out / f"{name}.json").write_text(json.dumps(data, ensure_ascii=False, indent=1), encoding="utf-8")
        summary = ", ".join(f"{k}:{len(v) if isinstance(v, (dict, list)) else type(v).__name__}" for k, v in data.items())
        print(f"{name}: {summary[:300]}")


if __name__ == "__main__":
    main()
