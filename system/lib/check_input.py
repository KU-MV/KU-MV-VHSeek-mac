#!/usr/bin/env python3
"""Pre-flight validation of VHSeek input FASTA files.

Usage:
    python system/lib/check_input.py <genome.fasta> <protein.fasta>
    python system/lib/check_input.py <genome.fasta>            # DNA branch only
"""
import sys
sys.dont_write_bytecode = True   # importing vhseek_util must not leave __pycache__

import sys
from pathlib import Path
from collections import Counter

def _load_get_virus_name():
    """Use the upstream implementation; fall back to identical logic if absent."""
    here = Path(__file__).resolve()
    for base in [here.parent, *here.parents, Path.cwd(), *Path.cwd().parents]:
        cand = base / "vhseek" / "vhseek_util" / "util.py"
        if cand.is_file():
            sys.path.insert(0, str(cand.parent.parent))
            try:
                from vhseek_util.util import get_virus_name
                return get_virus_name
            except Exception:
                break

    def get_virus_name(fullname):
        parts = fullname.split(" ")
        if len(parts) > 1:
            return " ".join(parts[1:])
        raise ValueError("bad virus_name")

    return get_virus_name


get_virus_name = _load_get_virus_name()

DNA_OK = set("ACGTUN")
AA_OK = set("ACDEFGHIKLMNPQRSTVWYXBZJUO*")


def read_fasta(path):
    recs, name, seq = [], None, []
    with open(path) as fh:
        for line in fh:
            line = line.rstrip("\n\r")
            if line.startswith(">"):
                if name is not None:
                    recs.append((name, "".join(seq)))
                name, seq = line[1:].strip(), []
            elif line.strip():
                seq.append(line.strip())
    if name is not None:
        recs.append((name, "".join(seq)))
    return recs


def report_dupes(label, names):
    dupes = [n for n, c in Counter(names).items() if c > 1]
    if dupes:
        print(f"  [ERROR] {label}: {len(dupes)} duplicate header(s): {dupes[:5]}")
    return not dupes


def check_chars(label, recs, allowed):
    bad = []
    for name, seq in recs:
        if not seq:
            bad.append((name, "empty sequence"))
            continue
        off = sorted(set(seq.upper()) - allowed)
        if off:
            bad.append((name, f"disallowed characters {off[:6]}"))
    for name, why in bad[:5]:
        print(f"  [WARN] {label} '{name[:50]}': {why}")
    if len(bad) > 5:
        print(f"  [WARN] and {len(bad) - 5} more")
    return not bad


def main():
    if len(sys.argv) < 2:
        print(__doc__)
        sys.exit(1)

    ok = True
    gpath = sys.argv[1]
    genome = read_fasta(gpath)
    gnames = [n for n, _ in genome]
    print(f"[genome] {gpath}: {len(genome)} entries")
    lens = [len(s) for _, s in genome]
    if lens:
        print(f"  length {min(lens):,} to {max(lens):,} bp")
    # Segments of one virus deliberately share a name, so repeats are expected
    # here and are reported, not treated as an error. Only protein IDs must be
    # unique, because they key the embedding dict.
    seg = {n: gnames.count(n) for n in set(gnames) if gnames.count(n) > 1}
    for n, c in sorted(seg.items()):
        print(f"  [info] genome '{n[:60]}': {c} segments, averaged into one virus")
    ok &= check_chars("genome", genome, DNA_OK)

    if len(sys.argv) < 3:
        print("\nNo protein file given. The DNA-only branch can proceed.")
        sys.exit(0 if ok else 1)

    ppath = sys.argv[2]
    protein = read_fasta(ppath)
    print(f"\n[protein] {ppath}: {len(protein)} entries")
    ok &= report_dupes("protein", [n for n, _ in protein])
    ok &= check_chars("protein", protein, AA_OK)

    nospace = [n for n, _ in protein if " " not in n]
    if nospace:
        print(f"  [ERROR] {len(nospace)} header(s) without a space, so no virus name can be read: {nospace[:3]}")
        ok = False

    pvirus = {}
    for name, _ in protein:
        if " " in name:
            pvirus.setdefault(get_virus_name(name), []).append(name)

    print(f"\n[cross-check] {len(pvirus)} virus name(s) read from the protein file")
    for v, ids in sorted(pvirus.items()):
        print(f"  {v}: {len(ids)} protein(s)")

    gset, pset = set(gnames), set(pvirus)
    only_g, only_p = sorted(gset - pset), sorted(pset - gset)
    if only_g:
        print(f"\n  [ERROR] only in genome: {len(only_g)} -> {only_g[:5]}")
    if only_p:
        print(f"  [ERROR] only in protein: {len(only_p)} -> {only_p[:5]}")

    if not only_g and not only_p:
        print(f"\n[OK] names match exactly. The full branch (nucleotide + protein) can run.")
    else:
        print(f"\n[FAIL] names do not match. merge_embedding will fail.")
        ok = False

    sys.exit(0 if ok else 1)


if __name__ == "__main__":
    main()
