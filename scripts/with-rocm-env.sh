#!/usr/bin/env bash
# Run a command in the host-managed environment, including from inside safe-ai.
set -eo pipefail

if [[ $# -eq 0 ]]; then
  echo "Usage: bash $0 COMMAND [ARG ...]" >&2
  exit 2
fi
CONDA_ROOT="${SAFE_AI_CONDA_ROOT:-$HOME/apps/miniforge3}"
ROCM_ENV_PREFIX="${SAFE_AI_ROCM_ENV_PREFIX:-$CONDA_ROOT/envs/pytorch-rocm10}"
if [[ ! -f "$CONDA_ROOT/etc/profile.d/conda.sh" || ! -x "$ROCM_ENV_PREFIX/bin/python" ]]; then
  echo "Environment missing: $ROCM_ENV_PREFIX. Run setup-rocm-conda-host.sh on the host first." >&2
  exit 1
fi

source "$CONDA_ROOT/etc/profile.d/conda.sh"
conda activate "$ROCM_ENV_PREFIX"
set -u

# Supply libnuma from the environment; it is absent from the current base image.
# Scope this search path to the command, rather than changing the whole shell.
export LD_LIBRARY_PATH="$ROCM_ENV_PREFIX/lib${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}"
export PYTHONNOUSERSITE=1
export PYTHONDONTWRITEBYTECODE=1
# Keep runtime caches outside the read-only environment prefix.
export XDG_CACHE_HOME="${XDG_CACHE_HOME:-$HOME/.cache}"
export TORCHINDUCTOR_CACHE_DIR="${TORCHINDUCTOR_CACHE_DIR:-$XDG_CACHE_HOME/torch/inductor}"
export TRITON_CACHE_DIR="${TRITON_CACHE_DIR:-$XDG_CACHE_HOME/triton}"

exec "$@"
