#!/usr/bin/env python3
"""Compare a VHSeek result file against a reference.

Usage: python compare_result.py <reference> <produced> [tolerance]

Handles both output formats and tells them apart by their first line:
  label_transfer   [virus][rank] headers, then host<TAB>score
  probability      virus<TAB>host<TAB>score

Byte-identity is not the test. Embeddings are float32 and differ in the last
bits between machines, so the check is that every virus keeps the same
top-ranked host at every rank and that no score moves by more than the
tolerance (default 0.01).

Rows whose score rounds to 0.000 are counted separately and not treated as a
difference, because the top-K filter tests the value before rounding.
MACOS_PORT.md section 4 has the mechanism.
"""
import re
import sys
from collections import defaultdict

sys.dont_write_bytecode = True

LEVELS = ["infraspecies", "species", "genus", "family", "order", "class", "phylum"]
ZERO = 0.0005  # anything below this prints as 0.000


def load(path):
    """-> {virus: {rank: [(host, score), ...]}}; flat files use rank 'all'."""
    data = defaultdict(lambda: defaultdict(list))
    name = level = None
    for line in open(path):
        line = line.rstrip("\n")
        if not line.strip():
            continue
        m = re.match(r"\[(.+)\]\[(\w+)\]$", line)
        if m:
            name, level = m.group(1), m.group(2)
            data[name].setdefault(level, [])
            continue
        parts = line.split("\t")
        if len(parts) == 3:  # probability: virus, host, score
            data[parts[0]].setdefault("all", []).append((parts[1], float(parts[2])))
        elif len(parts) == 2 and name:  # label_transfer body line
            data[name][level].append((parts[0], float(parts[1])))
    return data


def ranks_of(d):
    seen = {lv for v in d.values() for lv in v}
    return [lv for lv in LEVELS if lv in seen] + sorted(seen - set(LEVELS))


def main():
    if len(sys.argv) < 3:
        print(__doc__)
        sys.exit(2)
    ref_path, got_path = sys.argv[1], sys.argv[2]
    tol = float(sys.argv[3]) if len(sys.argv) > 3 else 0.01

    ref, got = load(ref_path), load(got_path)
    problems, zero_only = [], []

    for n in sorted(set(ref) - set(got)):
        problems.append(f"missing from this run: {n}")
    for n in sorted(set(got) - set(ref)):
        problems.append(f"not in the reference: {n}")

    worst, worst_at = 0.0, ""
    for virus in sorted(set(ref) & set(got)):
        for lv in ranks_of(ref) + ["all"]:
            r = ref[virus].get(lv)
            g = got[virus].get(lv)
            if r is None and g is None:
                continue
            r, g = r or [], g or []

            r_top = r[0][0] if r else None
            g_top = g[0][0] if g else None
            if r_top != g_top:
                problems.append(
                    f"{virus} [{lv}]: top host {r_top or 'none'} -> {g_top or 'none'}"
                )

            rd = dict(r)
            for host, score in g:
                if host not in rd:
                    # an entry the reference omits: fine only if it is a zero row
                    if score < ZERO:
                        zero_only.append(f"{virus} [{lv}] {host} {score:.3f}")
                    else:
                        problems.append(f"{virus} [{lv}] {host} {score:.3f}: not in reference")
                    continue
                d = abs(score - rd[host])
                if d > worst:
                    worst, worst_at = d, f"{virus} [{lv}] {host}"
                if d > tol:
                    problems.append(f"{virus} [{lv}] {host}: {rd[host]:.3f} -> {score:.3f}")
            for host in rd:
                if host not in dict(g):
                    problems.append(f"{virus} [{lv}] {host}: missing from this run")

    print(f"viruses compared    : {len(set(ref) & set(got))}")
    print(f"largest score shift : {worst:.4f}" + (f"  ({worst_at})" if worst_at else ""))
    print(f"tolerance           : {tol}")
    if zero_only:
        print(f"extra 0.000 rows    : {len(zero_only)} (rounding filter, not a difference)")

    if problems:
        print(f"\nFAIL: {len(problems)} difference(s)")
        for p in problems[:40]:
            print(f"  - {p}")
        if len(problems) > 40:
            print(f"  ... and {len(problems) - 40} more")
        sys.exit(1)

    print("\nPASS: same top host at every rank, all scores within tolerance")


if __name__ == "__main__":
    main()
