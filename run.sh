#!/usr/bin/env bash
#
#  VHSeek host prediction pipeline
#
#  Setup:   put two files in input/
#             genome.fasta    one nucleotide sequence per virus
#                             header:  >VirusName
#             protein.fasta   one or more protein sequences per virus
#                             header:  >ProteinID VirusName
#           The virus name must be byte-identical in both files.
#           Protein IDs must be unique across the file.
#
#  Run:     conda activate vhseek
#           bash run.sh
#
#  Output:  output/<timestamp>/
#
#  Options: -g <file>   genome FASTA path
#           -p <file>   protein FASTA path
#           -o <dir>    output directory
#           -b <int>    DNA batch size (default 1; raise it if memory allows)
#           -t <float>  confidence threshold (default none; the paper uses 0.835)
#           -h          this help
#
set -euo pipefail

# keep python from leaving __pycache__ folders in the package
export PYTHONDONTWRITEBYTECODE=1

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SELF="$HERE/$(basename "${BASH_SOURCE[0]}")"   # so -h can read this file after cd
REPO="$HERE/system"       # authors' code and model weights
CWD="$PWD"                # where the user invoked us, for resolving relative args
cd "$REPO"

GENOME="$HERE/input/genome.fasta"
PROTEIN="$HERE/input/protein.fasta"
OUT=""
BS=1
THRESHOLD=""

while getopts "g:p:o:b:t:h" opt; do
  case $opt in
    g) GENOME="$OPTARG" ;;
    p) PROTEIN="$OPTARG" ;;
    o) OUT="$OPTARG" ;;
    b) BS="$OPTARG" ;;
    t) THRESHOLD="$OPTARG" ;;
    h) awk 'NR>1 && /^#/ {sub(/^# ?/,""); print; next} NR>1 {exit}' "$SELF"; exit 0 ;;
    *) echo "See -h for usage"; exit 1 ;;
  esac
done

# Arguments may be relative to where the user ran this, but we have cd'd into
# system/, so resolve them against CWD before use.
abspath () { case "$1" in /*) echo "$1" ;; *) echo "$CWD/$1" ;; esac; }
GENOME="$(abspath "$GENOME")"
PROTEIN="$(abspath "$PROTEIN")"

# Check the inputs before creating anything, so a trivial mistake leaves no
# empty run folder behind.
HAS_G=0; HAS_P=0
if [ -s "$GENOME" ];  then HAS_G=1; fi
if [ -s "$PROTEIN" ]; then HAS_P=1; fi
if [ $HAS_G -eq 0 ] && [ $HAS_P -eq 0 ]; then
  echo "ABORTED: no input files." >&2
  echo "  $GENOME" >&2
  echo "  $PROTEIN" >&2
  echo "  At least one is required. See -h for the format." >&2
  exit 1
fi

if [ -z "$OUT" ]; then OUT="$HERE/output/$(date '+%Y%m%d_%H%M%S')"; else OUT="$(abspath "$OUT")"; fi
RES="$OUT/result"
WORK="$OUT/.work"          # scratch, removed at the end
EMB="$WORK/embedding"
mkdir -p "$RES" "$EMB"
# Remove the scratch folder however the run ends, including Ctrl-C
trap 'rm -rf "$WORK"' EXIT
LOG="$OUT/run.log"; : > "$LOG"

say () { echo "$*" | tee -a "$LOG"; }
hdr () { { echo; echo "──── $* ────"; } | tee -a "$LOG"; }
die () { say ""; say "ABORTED: $*"; say "log: $LOG"; exit 1; }

hdr "0. Preflight"

python -c "import torch" 2>/dev/null || die "torch not found in this python. Run: conda activate vhseek"

if   [ $HAS_G -eq 1 ] && [ $HAS_P -eq 1 ]; then MODE=full
elif [ $HAS_G -eq 1 ];                      then MODE=dna
else                                             MODE=protein
fi

# Models to predict with: every branch the input supports
MODEL_LIST=""
if [ "$MODE" = full ]; then MODEL_LIST="vhseek"; fi
if [ $HAS_G -eq 1 ]; then MODEL_LIST="$MODEL_LIST vhseek_aido_300"; fi
if [ $HAS_P -eq 1 ]; then MODEL_LIST="$MODEL_LIST vhseek_esm2_650"; fi
MODEL_LIST="${MODEL_LIST# }"

say "branch    : $MODE"
if [ $HAS_G -eq 1 ]; then say "genome    : $GENOME"; fi
if [ $HAS_P -eq 1 ]; then say "protein   : $PROTEIN"; fi
say "models    : $MODEL_LIST"
say "output    : $OUT"
say "batch     : $BS"
say "threshold : ${THRESHOLD:-none (top 10 reported)}"

for m in $MODEL_LIST; do
  [ -e "example/model/$m" ] || die "missing model: example/model/$m  (run this from the package root)"
done
for f in example/data/util/index example/data/util/taxonomy; do
  [ -e "$f" ] || die "missing package resource: $f  (run this from the package root)"
done

hdr "1. Validate input"

if [ "$MODE" = full ]; then
  python "$HERE/system/lib/check_input.py" "$GENOME" "$PROTEIN" 2>&1 | tee -a "$LOG" \
    || die "input format error. See the messages above.
  For duplicate protein IDs:  python system/lib/fix_protein_ids.py <in> <out>"
elif [ "$MODE" = dna ]; then
  python "$HERE/system/lib/check_input.py" "$GENOME" 2>&1 | tee -a "$LOG" || die "genome FASTA format error"
else
  say "protein-only branch; name cross-check skipped"
fi

if [ $HAS_G -eq 1 ]; then
  hdr "2. Nucleotide embedding (AIDO.DNA 300M)"
  say "First run downloads AIDO.DNA 300M. Time scales with total genome length."
  python vhseek/aido_embedding_generate.py \
    -f "$GENOME" -ve "$EMB/virus_aido_300.pkl" -bs "$BS" 2>&1 | tee -a "$LOG" \
    || die "nucleotide embedding failed.
  Ended in 'killed' means out of memory. Lower it with -b 1 (currently $BS).
  For a pyarrow / numpy error:  bash setup.sh"
fi

if [ $HAS_P -eq 1 ]; then
  hdr "3. Protein embedding (ESM2 650M)"
  say "First run downloads ESM2 650M."
  python vhseek/esm_embedding_generate.py \
    -f "$PROTEIN" \
    -pe "$EMB/virus_protein_esm2_650.pkl" \
    -ve "$EMB/virus_esm2_650.pkl" 2>&1 | tee -a "$LOG" \
    || die "protein embedding failed.
  'Can't get local object' is the macOS multiprocessing issue:
  git apply docs/01_esm_num_workers.patch"
fi

case $MODE in
  full)
    hdr "4. Merge embeddings"
    python - "$EMB" <<'PY' 2>&1 | tee -a "$LOG" || die "merge failed. The virus names in the two FASTA files may differ."
import sys
sys.path.append('./vhseek')
from vhseek.vhseek_util.util import merge_embedding
emb = sys.argv[1]
merge_embedding(f"{emb}/virus_aido_300.pkl", f"{emb}/virus_esm2_650.pkl", f"{emb}/virus.pkl")
PY
    ;;
esac

hdr "5. Host prediction"
# bash 3.2 (macOS default) expands an empty array badly under set -u, so use a string
TH_ARG=""
if [ -n "$THRESHOLD" ]; then TH_ARG="-th $THRESHOLD"; fi

# Every applicable branch is predicted, so each model gets its own output pair.
# Output filenames are prefixed with the model name. The full branch comes first
# because it is the primary result.
PAIRS=""
if [ "$MODE" = full ]; then PAIRS="example/model/vhseek|$EMB/virus.pkl"; fi
if [ $HAS_G -eq 1 ]; then PAIRS="$PAIRS
example/model/vhseek_aido_300|$EMB/virus_aido_300.pkl"; fi
if [ $HAS_P -eq 1 ]; then PAIRS="$PAIRS
example/model/vhseek_esm2_650|$EMB/virus_esm2_650.pkl"; fi

echo "$PAIRS" | while IFS='|' read -r M E; do
  if [ -z "$M" ]; then continue; fi
  say ""
  say "model $M"
  python ./vhseek/vhseek_test.py \
    -m "$M" -ep "$E" \
    -lip 'example/data/util/index' \
    -ltp 'example/data/util/taxonomy' \
    -tip 'example/data/util/index' \
    $TH_ARG -op "$RES" 2>&1 | grep -v "FutureWarning\|weights_only\|model.load_state" | tee -a "$LOG"
done
if [ ! -d "$RES" ] || [ -z "$(ls -A "$RES" 2>/dev/null)" ]; then die "prediction failed"; fi

hdr "6. Results"

# The report is Markdown so it opens as a formatted document; the same content
# is printed to the terminal as plain text for anyone reading it there.
REP="$OUT/REPORT.md"
{
  echo "# VHSeek host prediction report"
  echo
  echo "| | |"
  echo "|---|---|"
  echo "| run at | $(date '+%Y-%m-%d %H:%M:%S') |"
  echo "| genome in | \`${GENOME:-(none)}\` |"
  echo "| protein in | \`${PROTEIN:-(none)}\` |"
  echo "| branch | $MODE |"
  echo "| method | VHSeek (Liu et al., Nat Commun 2026), macOS port |"
} > "$REP"

# Same order as the prediction loop, so the primary result comes first. Each
# block is titled in plain words, because the model names alone do not say
# which one is the combined model. The reading notes print once, at the end.
LAST=$(echo "$PAIRS" | grep -c '|')
I=0
echo "$PAIRS" | while IFS='|' read -r M E; do
  if [ -z "$M" ]; then continue; fi
  I=$((I+1))
  B=$(basename "$M")
  case "$B" in
    vhseek)          T="PRIMARY RESULT -- combined model (protein 1280 + nucleotide 1024)" ;;
    vhseek_aido_300) T="cross-check -- nucleotide only (AIDO.DNA 300M)" ;;
    vhseek_esm2_650) T="cross-check -- protein only (ESM2 650M)" ;;
    *)               T="$B" ;;
  esac
  F=""
  if [ "$I" -eq "$LAST" ]; then F="--footer"; fi
  f="$RES/${B}_label_transfer"
  if [ -f "$f" ]; then
    say ""
    python "$HERE/system/lib/summarize.py" "$f" --title="$T
file: result/${B}_label_transfer" $F 2>&1 | tee -a "$LOG"
    python "$HERE/system/lib/summarize.py" "$f" --title="$T
file: \`result/${B}_label_transfer\`" $F --markdown >> "$REP"
  fi
done

# Anyone quoting these numbers in a manuscript needs the citation with them.
{
  echo
  echo "## Citation"
  echo
  echo "Liu, W., Wang, Y., Fuhrman, J.A. et al. VHSeek: biology foundation"
  echo "model-based virus representations revealing virus host associations."
  echo "*Nat Commun* (2026). https://doi.org/10.1038/s41467-026-79392-x"
} >> "$REP"

# 'latest' shortcut: only for a real analysis run in the default output dir,
# never for an internal folder whose name starts with an underscore
LATEST=""
case "$OUT" in
  "$HERE/output/_"*) ;;
  "$HERE/output/"*)
    ln -sfn "$(basename "$OUT")" "$HERE/output/latest" 2>/dev/null && LATEST="$HERE/output/latest"
    ;;
esac

say ""
say "FINAL RESULT : $REP"
if [ -n "$LATEST" ]; then say "  latest     : $LATEST"; fi
say "  run log    : $LOG"
