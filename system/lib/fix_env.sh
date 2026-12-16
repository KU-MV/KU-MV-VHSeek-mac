#!/usr/bin/env bash
#
# Pin package versions so VHSeek runs in a macOS (Apple Silicon) conda
# environment, then confirm the two import paths the pipeline actually uses.
#
# Called by setup.sh, which also runs the regression check against the authors'
# published result. Standalone: bash system/lib/fix_env.sh
#
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
BAK="$ROOT/.setup"
mkdir -p "$BAK"

echo "=== 1. back up the current environment ==="
# One snapshot per environment. Without the name, running setup.sh in a second
# environment overwrites the restore point of the first.
SNAP="$BAK/env_before.${CONDA_DEFAULT_ENV:-unknown}.txt"
pip freeze > "$SNAP" 2>/dev/null
echo "saved: $SNAP  (restore with: pip install -r $SNAP)"

echo "=== 2. pin datasets / pyarrow ==="
# requirements.sh pins nothing, so pip installs datasets 5.x + pyarrow 26.
# But modelgenerator requires numpy<2, while pyarrow 21+ is built against the
# numpy>=2 ABI. datasets 4.0.0 only requires pyarrow>=15, compatible with 1.x.
pip install -q "datasets==4.0.0" "pyarrow==17.0.0"

echo "=== 3. verify ==="
python - <<'PY'
import numpy
assert numpy.__version__.startswith("1."), \
    "numpy moved to 2.x and now conflicts with modelgenerator"
print("numpy", numpy.__version__)
import pyarrow; print("pyarrow", pyarrow.__version__)
from modelgenerator.tasks import Embed; print("AIDO import path OK")
import esm; print("ESM import path OK")
PY

echo "environment pinned."
