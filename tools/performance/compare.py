#!/usr/bin/env python3
"""Compares two runs of Iris' performance test (run.json of `Iris -- --performance-test`).

    compare.py <before> <now> [--only TEXT] [--json]      (a run.json, or the folder it is in)

Prints every number that changed by more than chance, by the same rule as the report (IrisPerformanceReport.compare):
3 %, 0.1 of the unit and three standard errors. Exit code 1 if something got worse, 2 if the files are not runs.
"""
import argparse
import json
import math
import os
import sys


def read(path):
    if os.path.isdir(path):
        path = os.path.join(path, "run.json")
    try:
        with open(path, encoding="utf-8") as f:
            run = json.load(f)
        if run["schema"] != "iris-performance":
            raise ValueError("another kind of file")
        return run
    except (OSError, ValueError, KeyError, TypeError) as e:
        print(f"{path} is not a run of the performance test: {e}", file=sys.stderr)
        sys.exit(2)


def compare(before, now):
    out = {}
    for key, b in now["metrics"].items():
        a = before["metrics"].get(key)
        if a is None:
            continue
        difference = b["value"] - a["value"]
        noise = 3 * math.hypot(a.get("error", 0), b.get("error", 0))
        if abs(difference) < max(0.1, 0.03 * abs(a["value"]), noise):
            continue
        out[key] = {"before": a["value"], "now": b["value"], "unit": b["unit"],
                    "change": 100 * difference / abs(a["value"]) if a["value"] else None,
                    "worse": (difference > 0) == (b["better"] == "lower")}
    return out


def main():
    p = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    p.add_argument("before")
    p.add_argument("now")
    p.add_argument("--only", default="", help="only the numbers with this in their name, such as /frame")
    p.add_argument("--json", action="store_true", help="the changes as JSON")
    args = p.parse_args()
    before, now = read(args.before), read(args.now)
    changes = {k: c for k, c in compare(before, now).items() if args.only in k}
    worse = sum(c["worse"] for c in changes.values())
    if args.json:
        print(json.dumps(changes, indent=1))
    else:
        for name in ("graphics_card", "processor", "window", "scale_3d", "tileset"):
            if before["computer"].get(name) != now["computer"].get(name):
                print(f"not the same {name.replace('_', ' ')}: {before['computer'].get(name)}, then {now['computer'].get(name)}")
        for key, c in sorted(changes.items(), key=lambda x: (not x[1]["worse"], -abs(x[1]["change"] or 1e9))):
            change = "new" if c["change"] is None else f"{c['change']:+.0f} %"
            print(f"{'worse ' if c['worse'] else 'better'}  {key:<60} {c['before']:>10.2f} -> {c['now']:>10.2f} {c['unit']:<4} {change}")
        print(f"{len(changes)} numbers changed: {worse} worse, {len(changes) - worse} better")
    return 1 if worse else 0


if __name__ == "__main__":
    sys.exit(main())
