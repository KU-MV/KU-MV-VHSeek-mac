#!/usr/bin/env bash
#
#  First-time setup. Pins the environment so the pipeline can run on macOS.
#
#      conda activate vhseek
#      bash setup.sh
#
#  Takes under a minute. Equivalence with the upstream repository was verified
#  once and is recorded in docs/MACOS_PORT.md section 5; it is not re-run here.
#
set -uo pipefail

export PYTHONDONTWRITEBYTECODE=1

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "$HERE"
FAIL=0
line () { echo "────────────────────────────────────────────────────────"; }
ok   () { echo "  [ok]   $*"; }
ng   () { echo "  [FAIL] $*"; FAIL=$((FAIL+1)); }

line; echo " 1. conda environment"; line
if ! python -c "import torch" 2>/dev/null; then
  echo "  [FAIL] torch not found in this python."
  echo ""
  echo "  Run this first:"
  echo "      conda activate vhseek"
  echo ""
  echo "  If the environment does not exist yet:"
  echo "      conda create -y -n vhseek python=3.12"
  echo "      conda activate vhseek"
  echo "      bash system/requirements.sh"
  exit 1
fi
ok "torch $(python -c 'import torch;print(torch.__version__)' 2>/dev/null)"

line; echo " 2. pin package versions"; line
echo "  pyarrow and numpy conflict on macOS. Pinning known-good versions."
bash system/lib/fix_env.sh 2>&1 | sed 's/^/  /'
python -c "from modelgenerator.tasks import Embed" 2>/dev/null \
  && ok "AIDO import path (nucleotide embedding)" \
  || ng "modelgenerator import failed; step 2 above did not take effect"
python -c "import esm" 2>/dev/null \
  && ok "ESM import path (protein embedding)" \
  || ng "fair-esm import failed -> pip install fair-esm"

line; echo " 3. package files"; line
for f in \
  run.sh input system/vhseek/vhseek_test.py system/vhseek/aido_embedding_generate.py \
  system/vhseek/esm_embedding_generate.py system/vhseek/vhseek_util/util.py \
  system/vhseek/vhseek_util/vhseek_model.py system/vhseek/vhseek_util/evaluation.py \
  system/example/model/vhseek system/example/model/vhseek_aido_300 system/example/model/vhseek_esm2_650 \
  system/example/data/util/index system/example/data/util/taxonomy \
  system/lib/check_input.py system/lib/summarize.py \
  system/lib/compare_result.py system/lib/install.sh \
  reference/sequence/virus_genome.fasta reference/expected/vhseek_probability ; do
  if [ -e "$f" ]; then ok "$f"; else ng "missing: $f"; fi
done
if grep -q 'num_workers=0' system/vhseek/esm_embedding_generate.py 2>/dev/null; then
  ok "macOS DataLoader patch applied"
else
  ng "macOS patch missing -> cd system && git apply ../docs/01_esm_num_workers.patch"
fi

line
if [ $FAIL -eq 0 ]; then
  echo " Setup complete."
  echo ""
  echo "   1. bash validate.sh    (once: checks this install reproduces the reference)"
  echo "   2. put your data in input/ as genome.fasta and protein.fasta"
  echo "   3. bash run.sh"
  echo "   4. open output/latest/REPORT.md"
  echo ""
  echo " Input format: docs/SOP.md section 4."
  echo " The first run downloads the foundation models, about 4.9 GB in ~/.cache."
else
  echo " $FAIL failure(s). See docs/SOP.md section 7 (Troubleshooting)."
fi
line
exit $FAIL
