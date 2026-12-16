#!/usr/bin/env python3
"""Make duplicate protein IDs unique by appending a serial number.

    >AF017149.3 Hendra virus   (repeated 3 times)
  → >AF017149.3_p1 Hendra virus
    >AF017149.3_p2 Hendra virus
    >AF017149.3_p3 Hendra virus

The virus name (everything after the first space) and the sequence are left untouched.

Usage: python system/lib/fix_protein_ids.py <in.fasta> <out.fasta>
"""
import sys
from collections import Counter

if len(sys.argv) != 3:
    print(__doc__)
    sys.exit(1)

src, dst = sys.argv[1], sys.argv[2]

headers = []
with open(src) as fh:
    for line in fh:
        if line.startswith(">"):
            headers.append(line[1:].strip())

counts = Counter(headers)
dupes = {h for h, c in counts.items() if c > 1}
seen = Counter()

out, renamed = [], 0
with open(src) as fh:
    for line in fh:
        if line.startswith(">"):
            h = line[1:].strip()
            if h in dupes:
                seen[h] += 1
                pid, _, virus = h.partition(" ")
                h = f"{pid}_p{seen[h]} {virus}"
                renamed += 1
            out.append(">" + h + "\n")
        else:
            out.append(line)

with open(dst, "w") as fh:
    fh.writelines(out)

print(f"in  {src}: {len(headers)} headers, {len(dupes)} duplicated ID(s)")
print(f"out {dst}: serial number appended to {renamed} header(s)")
