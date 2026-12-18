#!/bin/bash
# VHSeek for Mac: install the packages inference needs, into the active
# conda environment.
#
#   conda create -y -n vhseek python=3.12
#   conda activate vhseek
#   bash system/lib/install.sh
#
# The authors' own requirements.sh is kept unchanged at system/requirements.sh
# for reference. It installs 23 packages, including two built from git sources
# that assume an NVIDIA GPU and are never imported on the inference path.
#
# What is installed here: the import closure of the inference modules, plus the
# two version pins those modules need transitively. Both pins were found by
# installing into an empty environment and watching what broke, not by reading
# the dependency metadata, which does not declare either. See docs/MACOS_PORT.md.
#
# torch is pinned as well, for a different reason: not because anything breaks
# without it, but so that a later install reproduces the numbers recorded in
# docs/VALIDATION.md. That pin falls back if the version is unavailable.

set -uo pipefail

ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
ok=0; fail=0
say () { printf '%s\n' "$*"; }
step () { printf '\n[%s] %s\n' "$1" "$2"; }

if ! python -c "import sys; sys.exit(0)" 2>/dev/null; then
  say "ERROR: no python on PATH. Activate the environment first:" >&2
  say "    conda activate vhseek" >&2
  exit 1
fi

PYV="$(python -c 'import sys;print("%d.%d"%sys.version_info[:2])')"
ENVNAME="${CONDA_DEFAULT_ENV:-(none)}"
say "environment : $ENVNAME"
say "python      : $PYV"
if [ "$ENVNAME" = "base" ] || [ "$ENVNAME" = "(none)" ]; then
  say ""
  say "ERROR: refusing to install into '$ENVNAME'." >&2
  say "Create and activate a dedicated environment first:" >&2
  say "    conda create -y -n vhseek python=3.12" >&2
  say "    conda activate vhseek" >&2
  exit 1
fi
if [ "$PYV" != "3.12" ]; then
  say "WARNING: the authors document Python 3.12.5. This is $PYV."
fi

# PyTorch publishes no macOS build for Intel after 2.2.2, so an Intel Mac cannot
# run this. A shell opened under Rosetta on an Apple Silicon Mac also reports
# x86_64, which is a fixable situation rather than an unsupported machine, so the
# two are told apart by the CPU name before anything is refused.
ARCH="$(uname -m)"
if [ "$ARCH" != "arm64" ]; then
  CPU="$(sysctl -n machdep.cpu.brand_string 2>/dev/null || echo unknown)"
  say ""
  case "$CPU" in
    Apple*)
      say "ERROR: this shell reports '$ARCH' on $CPU." >&2
      say "That is a Rosetta (Intel) shell on an Apple Silicon Mac. The conda" >&2
      say "environment is the usual cause: it was created from an Intel conda." >&2
      say "Open a normal Terminal window, check that 'uname -m' prints arm64," >&2
      say "then create the environment again from an arm64 conda." >&2
      ;;
    *)
      say "ERROR: this machine reports '$ARCH' ($CPU)." >&2
      say "An Apple Silicon Mac is required. PyTorch publishes no macOS build" >&2
      say "for Intel after version 2.2.2, so the install below has nothing to" >&2
      say "fetch. Run the upstream tool on a Linux machine instead." >&2
      ;;
  esac
  exit 1
fi

step 1 "PyTorch"
# Pinned to the version every check in docs/VALIDATION.md was run against, so an
# install done months from now reproduces those numbers rather than whatever pip
# resolves that day. If the pin is unavailable for this machine (a future Python,
# say), the install falls back to the current release and says so; validate.sh is
# then the check that matters.
TORCH_PIN="2.15.0"
if pip install -q "torch==$TORCH_PIN" 2>/dev/null; then
  say "  torch $TORCH_PIN (the validated version)"
else
  say "  torch==$TORCH_PIN is not available for this machine."
  say "  Falling back to the current release. Run 'bash validate.sh' afterwards"
  say "  and treat a failure there as significant rather than cosmetic."
  pip install -q torch || fail=$((fail+1))
fi

step 2 "Sequence models and support libraries"
# fair-esm: ESM2 protein embeddings. logzero: the loggers the authors' modules use.
pip install -q fair-esm logzero "numpy<2" scipy scikit-learn || fail=$((fail+1))

step 3 "modelgenerator (AIDO.DNA)"
say "  this is the long one, several minutes"
pip install -q modelgenerator || fail=$((fail+1))

step 4 "Pin docstring-inheritance"
# modelgenerator/utils/kwargs_doc.py imports
# docstring_inheritance.docstring_inheritors, a submodule that later releases
# moved. pip resolves a newer version, so the pin has to be forced after
# modelgenerator is in place. Same pin as the authors' requirements.sh.
pip install -q --force-reinstall "docstring-inheritance==2.2.2" || fail=$((fail+1))

step 5 "Pin datasets and pyarrow"
# pyarrow 26 is built against the numpy 2 ABI but does not declare it, while
# modelgenerator requires numpy<2. pip cannot see the conflict.
bash "$ROOT/system/lib/fix_env.sh" >/dev/null 2>&1 || fail=$((fail+1))

step 6 "Verify the imports inference actually makes"
for mod in torch esm logzero numpy scipy sklearn; do
  if python -c "import $mod" 2>/dev/null; then
    say "  [ok]   $mod"; ok=$((ok+1))
  else
    say "  [FAIL] $mod"; fail=$((fail+1))
  fi
done

# The one import that pulls in modelgenerator's heavy tree. If this is the only
# failure, the message below names the usual cause.
if python -c "from modelgenerator.tasks import Embed" 2>/tmp/vhseek_mg.log; then
  say "  [ok]   modelgenerator.tasks.Embed"; ok=$((ok+1))
else
  say "  [FAIL] modelgenerator.tasks.Embed"
  fail=$((fail+1))
  say ""
  say "  The error was:"
  sed 's/^/    /' /tmp/vhseek_mg.log | tail -5
  say ""
  say "  If it names docstring_inheritance, step 4 did not take. Retry it:"
  say "    pip install --force-reinstall \"docstring-inheritance==2.2.2\""
  say ""
  say "  If it names openfold or dllogger, those come from the authors'"
  say "  requirements.sh, are not declared as dependencies, and are not used on"
  say "  the inference path. Report the message rather than installing them."
fi
rm -f /tmp/vhseek_mg.log

say ""
say "pinned versions:"
python - <<'PYV' 2>/dev/null || true
from importlib.metadata import version, PackageNotFoundError
# dist name on the left, import name on the right where they differ
for dist, mod in (("numpy", "numpy"), ("pyarrow", "pyarrow"),
                  ("datasets", "datasets"),
                  ("docstring-inheritance", "docstring_inheritance"),
                  ("torch", "torch")):
    try:
        v = version(dist)          # works without a __version__ attribute
    except PackageNotFoundError:
        v = "not installed"
    try:
        __import__(mod)
    except Exception as e:
        v += "  (import fails: %s)" % type(e).__name__
    print("  %-22s %s" % (dist, v))
PYV

say ""
if [ "$fail" -eq 0 ]; then
  say "Install complete: $ok of $ok imports available."
  say "Next: bash setup.sh"
else
  say "$fail step(s) failed. Nothing above this line was skipped silently."
fi
exit "$fail"
