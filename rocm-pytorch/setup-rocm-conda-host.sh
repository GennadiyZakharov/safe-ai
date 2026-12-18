#!/usr/bin/env bash
# Host-only setup. Installs into a dedicated Conda prefix without sudo.
set -euo pipefail

if [[ -e /run/.containerenv || -e /.dockerenv ]]; then
  echo 'Run this setup on the host, outside safe-ai.' >&2
  exit 1
fi
if [[ "$EUID" -eq 0 ]]; then
  echo 'Run this setup as your normal host user, without sudo.' >&2
  exit 1
fi

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
CONDA_ROOT="${SAFE_AI_CONDA_ROOT:-$HOME/apps/miniforge3}"
ENV_PREFIX="${SAFE_AI_ROCM_ENV_PREFIX:-$CONDA_ROOT/envs/pytorch-rocm10}"
CONDA_BIN="$CONDA_ROOT/bin/conda"
MARKER="$ENV_PREFIX/.safe-ai-rocm-env"
RECIPE='python312-torch2150-rocm1020-gfx1101-v1'
INSTALL_PACKAGES=1

if [[ ! -x "$CONDA_BIN" || ! -f "$CONDA_ROOT/etc/profile.d/conda.sh" ]]; then
  echo "Conda installation not found at $CONDA_ROOT" >&2
  exit 1
fi
if [[ "$ENV_PREFIX" != /* ]]; then
  echo 'SAFE_AI_ROCM_ENV_PREFIX must be an absolute path.' >&2
  exit 1
fi
for device in /dev/kfd "${SAFE_AI_GPU_RENDER_NODE:-/dev/dri/renderD128}"; do
  if [[ ! -c "$device" || ! -r "$device" || ! -w "$device" ]]; then
    echo "Host GPU device must exist and allow your user read/write access: $device" >&2
    exit 1
  fi
done

echo "Preparing Python 3.12 and PyTorch 2.15.0 (ROCm 10.2.0, gfx1101) in $ENV_PREFIX"
echo 'The ROCm packages require multi-GB downloads and additional space for unpacking.'
echo 'This does not install or replace AMD drivers or manage containers.'

if [[ -e "$ENV_PREFIX" ]]; then
  if [[ ! -r "$MARKER" || "$(cat "$MARKER")" != "$RECIPE" ]]; then
    # Accept the matching environment created manually using AMD's recipe.
    # Inspect metadata without importing torch or changing installed packages.
    if [[ ! -f "$ENV_PREFIX/conda-meta/history" ]] || ! "$ENV_PREFIX/bin/python" -I - <<'PY'
import sys
from importlib.metadata import version
from pathlib import Path

assert sys.version_info[:2] == (3, 12), "Python 3.12 is required"
for package, expected in {
    "torch": "2.15.0+rocm10.2.0",
    "rocm-sdk-core": "10.2.0",
    "rocm-sdk-libraries": "10.2.0",
    "rocm-sdk-device-gfx1101": "10.2.0",
    "amd-torch-device-gfx1101": "2.15.0+rocm10.2.0",
}.items():
    assert version(package) == expected, f"Unexpected {package} version"
version("numpy")
assert (Path(sys.prefix) / "lib/libnuma.so.1").exists(), "libnuma is required"
PY
    then
      echo "Refusing to modify an existing environment that does not match this recipe: $ENV_PREFIX" >&2
      exit 1
    fi
    INSTALL_PACKAGES=0
    echo 'Matching existing environment detected; keeping its installed packages.'
  fi
  "$ENV_PREFIX/bin/python" -I -c 'import sys; assert sys.version_info[:2] == (3, 12)'
else
  "$CONDA_BIN" create --yes --prefix "$ENV_PREFIX" \
    --override-channels --channel conda-forge python=3.12 pip numpy libnuma
  printf '%s\n' "$RECIPE" > "$MARKER"
fi

# Use pip after Conda, with AMD's GPU-specific packages for the RX 7800 XT.
# https://rocm.docs.amd.com/projects/ai-ecosystem/en/latest/frameworks/pytorch/install.html?rocm-ver=10.2.0
if [[ "$INSTALL_PACKAGES" == 1 ]]; then
  "$ENV_PREFIX/bin/python" -I -m pip --isolated install --no-cache-dir \
    --only-binary=:all: --index-url https://stable.repo.amd.com/rocm/whl-next/ \
    'torch[device-gfx1101]==2.15.0+rocm10.2.0'
fi
"$ENV_PREFIX/bin/python" -I -m pip --isolated check

"$CONDA_BIN" list --prefix "$ENV_PREFIX" --explicit > "$ENV_PREFIX/conda-explicit.txt"
"$ENV_PREFIX/bin/python" -I -m pip --isolated freeze > "$ENV_PREFIX/pip-freeze.txt"

# Run the same small computation on the host that can later be run in safe-ai.
SAFE_AI_CONDA_ROOT="$CONDA_ROOT" SAFE_AI_ROCM_ENV_PREFIX="$ENV_PREFIX" \
  bash "$SCRIPT_DIR/with-rocm-env.sh" python "$SCRIPT_DIR/check-rocm-pytorch.py"
printf '\nEnvironment ready: %s\n' "$ENV_PREFIX"
