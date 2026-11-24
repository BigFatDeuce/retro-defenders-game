"""UI audit (EX-386): the whole interface checked on the three shapes the game is played in, at once.

    tools/.venv/Scripts/python tools/audit/ui_audit.py              # PC 16:9, phone 2400x1080 (touch), 4:3
                                                                    # (4:3 = the plain 2560x1440 layout, letterboxed)
    tools/.venv/Scripts/python tools/audit/ui_audit.py --shots      # + a capture of every scene in audit/ui_audit/<shape>
    tools/.venv/Scripts/python tools/audit/ui_audit.py pc           # one shape only (pc, phone, 43)

Each run launches the game off screen with --uiaudit (game/src/dev/ui_audit.gd): it first checks itself on a trap
page, then walks every page, window and the battle screen, and lists what goes past the window or its frame, the
buttons on top of each other, the texts cut short and the text fields whose caret would not show. To be run after
every change to the interface; exit code 0 when nothing is found.
"""
import subprocess
import sys
import time
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
GODOT = ROOT / "tools" / "bin" / "godot" / "Godot_v4.7.2-stable_win64_console.exe"
SHAPES = {
    "pc": [],
    "phone": ["--touch", "--window=2400x1080"],
    "43": ["--window=1600x1200"],
}


def run(shape: str, shots: bool) -> tuple:
    args = [str(GODOT), "--path", str(ROOT / "game"), "--position", "20000,20000", "--",
            "--background", "--testsave", "--uiaudit"] + SHAPES[shape]
    if shots:
        d = ROOT / "audit" / "ui_audit" / shape
        d.mkdir(parents=True, exist_ok=True)
        args.append(f"--shots={d}")
    t0 = time.time()
    try:
        out = subprocess.run(args, capture_output=True, text=True, encoding="utf-8", errors="replace", timeout=300).stdout
    except subprocess.TimeoutExpired:
        return shape, ["[uiaudit] ÉCHEC : délai dépassé"], False, time.time() - t0
    lines = [ln for ln in out.splitlines() if ln.startswith("[uiaudit]") or "SCRIPT ERROR" in ln]
    ok = any(ln == "[uiaudit] RESULT 0" for ln in lines) and not any("SCRIPT ERROR" in ln for ln in lines)
    return shape, lines, ok, time.time() - t0


def main() -> int:
    shots = "--shots" in sys.argv
    shapes = [a for a in sys.argv[1:] if a in SHAPES] or list(SHAPES)
    # one shape after the other: the games would share the same test save
    with ThreadPoolExecutor(1) as ex:
        results = list(ex.map(lambda s: run(s, shots), shapes))
    bad = 0
    for shape, lines, ok, dt in results:
        problems = [ln for ln in lines if not ln.startswith("[uiaudit] —") and not ln.startswith("[uiaudit] vue")
                    and not ln.startswith("[uiaudit] autotest") and not ln.startswith("[uiaudit] RESULT")]
        auto = next((ln for ln in lines if ln.startswith("[uiaudit] autotest PASS") or ln.startswith("[uiaudit] autotest FAIL")), "[uiaudit] autotest absent")
        scenes = sum(1 for ln in lines if ln.startswith("[uiaudit] —"))
        print(f"== {shape} : {'OK' if ok else 'PROBLÈMES'} ({scenes} scènes, {dt:.0f} s) — {auto.removeprefix('[uiaudit] ')}")
        for ln in problems:
            print("   ", ln.removeprefix("[uiaudit] "))
        bad += 0 if ok else 1
    return 1 if bad else 0


if __name__ == "__main__":
    sys.exit(main())
