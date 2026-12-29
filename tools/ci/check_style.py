"""Checks that submodules/talos-style still has every type and constant of it that Iris uses. Exit code 1 if not.

    python tools/ci/check_style.py
"""
import pathlib
import re
import sys

ROOT = pathlib.Path(__file__).resolve().parents[2]
STYLE = ROOT / "submodules" / "talos-style"
ADDON = STYLE / "godot" / "addons" / "talos_style"


def main() -> int:
    needed = [ADDON / "theme.tres", ADDON / "tokens.gd", ADDON / "glass_panel.gd", STYLE / "mkdocs" / "talos_style.py",
              STYLE / "pdf" / "talos.typ", STYLE / "pdf" / "talos_pdf.py", STYLE / "pdf" / "make.py"]
    missing = [str(p.relative_to(ROOT)) for p in needed if not p.is_file()]
    if missing:
        print("missing:", ", ".join(missing))
        return 1
    theme = (ADDON / "theme.tres").read_text(encoding="utf-8")
    constants = set(re.findall(r"^const (\w+)", (ADDON / "tokens.gd").read_text(encoding="utf-8"), re.M))
    for script in sorted((ROOT / "project" / "scripts").rglob("*.gd")):
        text = script.read_text(encoding="utf-8")
        used = [f"type {t}" for t in set(re.findall(r'&"(Talos\w+)"', text)) if f"{t}/" not in theme]
        used += [f"TalosTokens.{c}" for c in set(re.findall(r"TalosTokens\.(\w+)", text)) if c not in constants]
        missing += [f"{script.relative_to(ROOT)}: {u}" for u in sorted(used)]
    variables = set(re.findall(r"(--[\w-]+):", (STYLE / "web" / "tokens.css").read_text(encoding="utf-8")))
    browse = (ROOT / "docs" / "sen" / "reference" / "browse.css").read_text(encoding="utf-8")
    variables |= set(re.findall(r"(--[\w-]+):", browse))
    missing += [f"docs/sen/reference/browse.css: {v}" for v in sorted(set(re.findall(r"var\((--[\w-]+)", browse)) - variables)]
    print("\n".join(["talos-style no longer has:", *missing]) if missing else "talos-style has all that Iris uses")
    return 1 if missing else 0


if __name__ == "__main__":
    sys.exit(main())
