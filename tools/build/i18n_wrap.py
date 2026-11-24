"""Wraps the formatted French texts of the interface scripts in I18n.t() (EX-278, D102).

A text that is exactly a key is translated by Godot itself when a label, a button or a tooltip shows it; a
template ("Vague %d / %d") or a piece glued to something else ("Voie " + name) is not: this tool finds those
string literals (followed by %, or on either side of a +) and wraps them, once. Debug output (print, push_error,
[tag] lines), constants and the map generator's checks are left alone.

    python tools/build/i18n_wrap.py [--dry] files…
"""
import re
import sys
from pathlib import Path

SKIP_LINE = re.compile(r"^\s*(const |static var |print|push_error|push_warning|assert|#)|\bprint\(|push_error\(|push_warning\(")
WORD = re.compile(r"[A-Za-zÀ-ÿ]{2,}")


def literals(src: str):
    """(start, end, text) of each double-quoted literal, comments and other quotes skipped."""
    i, n = 0, len(src)
    while i < n:
        c = src[i]
        if c == "#":
            j = src.find("\n", i)
            i = n if j < 0 else j
            continue
        if src.startswith('"""', i):
            j = src.find('"""', i + 3)
            i = n if j < 0 else j + 3
            continue
        if c == "'":
            j = i + 1
            while j < n and src[j] != "'":
                j += 2 if src[j] == "\\" else 1
            i = j + 1
            continue
        if c == '"':
            j = i + 1
            while j < n and src[j] != '"':
                j += 2 if src[j] == "\\" else 1
            yield i, j + 1, src[i + 1:j]
            i = j + 1
            continue
        i += 1


def wrap(path: Path, dry: bool) -> int:
    src = path.read_text(encoding="utf-8")
    out, last, count = [], 0, 0
    for a, b, text in literals(src):
        line_start = src.rfind("\n", 0, a) + 1
        line_end = src.find("\n", a)
        line = src[line_start:line_end if line_end >= 0 else len(src)]
        if SKIP_LINE.search(line) or text.startswith(("[", "--", "res://", "user://")) or not WORD.search(text):
            continue
        if not re.search(r"[ À-ÿ]", text) or "function(" in text or "@" in text:
            continue  # identifiers, file names, scripts: not text
        before = src[:a].rstrip()
        after = src[b:].lstrip(" \t")
        if before.endswith("I18n.t(") or before.endswith("tr("):
            continue
        templ = after.startswith("%") and not after.startswith("%=")
        glued = after.startswith("+") and not after.startswith("+=") or before.endswith("+")
        if not (templ or glued):
            continue
        out.append(src[last:a])
        out.append("I18n.t(%s)" % src[a:b])
        last = b
        count += 1
        if dry:
            print(f"{path.name}:{src.count(chr(10), 0, a) + 1}: {text[:80]}")
    out.append(src[last:])
    if not dry and count:
        path.write_text("".join(out), encoding="utf-8", newline="")
    return count


def main() -> None:
    dry = "--dry" in sys.argv
    total = 0
    for f in [a for a in sys.argv[1:] if not a.startswith("--")]:
        total += wrap(Path(f), dry)
    print("textes enveloppés :", total)


if __name__ == "__main__":
    main()
