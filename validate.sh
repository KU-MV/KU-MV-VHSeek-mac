#!/bin/bash
# VHSeek for Mac: check that this installation reproduces the authors' own
# published result. Run once after installing, before using your own data.
#
#   conda activate vhseek
#   bash validate.sh
#
# About 15 min. The authors' three example viruses are embedded from scratch,
# predicted with all three models, and compared against the result files the
# authors published with the paper. Nothing here uses your data.

set -euo pipefail
export PYTHONDONTWRITEBYTECODE=1

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "$HERE"

SEQ="reference/sequence"
REF="reference/expected"
OUT="output/_validate"

if ! python -c "import torch" 2>/dev/null; then
  echo "ERROR: the vhseek environment is not active." >&2
  echo "    conda activate vhseek" >&2
  echo "    bash setup.sh" >&2
  exit 1
fi

for f in "$SEQ/virus_genome.fasta" "$SEQ/virus_protein.fasta"; do
  if [ ! -f "$f" ]; then
    echo "ERROR: missing $f" >&2
    echo "See docs/VALIDATION.md for where the reference comes from." >&2
    exit 1
  fi
done

rm -rf "$OUT"
bash run.sh -g "$SEQ/virus_genome.fasta" -p "$SEQ/virus_protein.fasta" -o "$OUT"

echo
echo "========================================================================"
echo "Validation: this run against the authors' published result"
echo "========================================================================"

FAIL=0
for f in "$REF"/*; do
  B="$(basename "$f")"
  echo
  echo "--- $B"
  if [ ! -f "$OUT/result/$B" ]; then
    echo "FAIL: this run produced no $B"
    FAIL=1
    continue
  fi
  python system/lib/compare_result.py "$f" "$OUT/result/$B" || FAIL=1
done

echo
if [ "$FAIL" -eq 0 ]; then
  echo "Validation passed. This installation reproduces the authors' result."
  echo "Evidence and what it does not cover: docs/VALIDATION.md"
else
  echo "Validation FAILED. Do not use this installation on your own data yet."
  echo "See docs/SOP.md section 7 (Troubleshooting), then rerun setup.sh."
fi
exit "$FAIL"
