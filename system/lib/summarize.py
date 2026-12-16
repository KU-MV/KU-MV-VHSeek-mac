#!/usr/bin/env python3
"""Summarize vhseek_label_transfer as a per-rank table.

Usage: python summarize.py <vhseek_label_transfer> [topN]
                           [--title=TEXT] [--footer] [--markdown]
"""
import re
import sys
from collections import defaultdict

LEVELS = ["infraspecies", "species", "genus", "family", "order", "class", "phylum"]

HOW_TO_READ = [
    "species is the most specific answer; if empty, look at the ranks above",
    "scores are uncalibrated confidence, not probabilities; 1.000 means >= 0.9995",
    "upper ranks are the max propagated up, so they add little on their own",
    "scores do not sum to 1; several hosts can score high at once (zoonotic pattern)",
]


def load(path):
    data = defaultdict(lambda: defaultdict(list))
    name = level = None
    for line in open(path):
        line = line.rstrip("\n")
        m = re.match(r"\[(.+)\]\[(\w+)\]$", line)
        if m:
            name, level = m.group(1), m.group(2)
            data[name].setdefault(level, [])
        elif line.strip() and name:
            parts = line.split("\t")
            if len(parts) == 2:
                data[name][level].append((parts[0], float(parts[1])))
    return data


def top(levels, lv):
    """Highest-scoring host at one rank."""
    hits = levels.get(lv) or []
    if not hits:
        return "none"
    host, score = hits[0]
    return f"{host} {score:.3f}"


def as_text(data, title, topn, footer):
    print(f"\n{'=' * 72}")
    if title:
        print(title)
    print(f"{len(data)} viruses")
    print("=" * 72)

    for virus, levels in data.items():
        print(f"\n{virus}")
        empty = True
        for lv in LEVELS:
            hits = levels.get(lv) or []
            if hits:
                empty = False
                txt = "   |   ".join(f"{h} {s:.3f}" for h, s in hits[:topn])
                print(f"  {lv:<8} {txt}")
        if empty:
            print("  (no candidate above the threshold)")

    if not footer:
        return
    print(f"\n{'=' * 72}")
    print("How to read this")
    for line in HOW_TO_READ:
        print(f"  - {line}")
    print("=" * 72)


def as_markdown(data, title, topn, footer):
    # title arrives as one or two lines: a heading, then the source file
    lines = (title or "Result").split("\n")
    heading = lines[0].replace(" -- ", ": ")
    source = lines[1] if len(lines) > 1 else ""

    print(f"\n## {heading}\n")
    if source:
        print(f"{source} | {len(data)} viruses\n")
    else:
        print(f"{len(data)} viruses\n")

    print("| Virus | Top species | Top genus | Top family | Top order |")
    print("|---|---|---|---|---|")
    for virus, levels in data.items():
        cells = [top(levels, lv) for lv in ("species", "genus", "family", "order")]
        print(f"| {virus} | " + " | ".join(cells) + " |")

    print("\n<details>")
    print("<summary>Full ranking, all ranks</summary>\n")
    for virus, levels in data.items():
        print(f"**{virus}**\n")
        empty = True
        for lv in LEVELS:
            hits = levels.get(lv) or []
            if hits:
                empty = False
                txt = " | ".join(f"{h} {s:.3f}" for h, s in hits[:topn])
                print(f"- `{lv}` {txt}")
        if empty:
            print("- no candidate above the threshold")
        print()
    print("</details>")

    if not footer:
        return
    print("\n## How to read this\n")
    for line in HOW_TO_READ:
        print(f"- {line}")


def main():
    if len(sys.argv) < 2:
        print(__doc__)
        sys.exit(1)
    args = [a for a in sys.argv[1:] if not a.startswith("--")]
    flags = {a for a in sys.argv[1:] if a.startswith("--")}
    path = args[0]
    topn = int(args[1]) if len(args) > 1 else 3
    title = next((f.split("=", 1)[1] for f in flags if f.startswith("--title=")), None)
    footer = "--footer" in flags

    data = load(path)
    if not data:
        print("Empty result. The threshold may be too high, or there is no prediction.")
        return

    if "--markdown" in flags:
        as_markdown(data, title, topn, footer)
    else:
        as_text(data, title, topn, footer)


if __name__ == "__main__":
    main()
