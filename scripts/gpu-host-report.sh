#!/usr/bin/env bash
# Run on the host as your normal user. Writes a report to stdout; uses no sudo.
# Does not install software, change settings, or start/manage containers.
set -uo pipefail

if [[ -e /run/.containerenv || -e /.dockerenv ]]; then
  echo 'Run this script on the host, outside safe-ai.' >&2
  exit 1
fi

if [[ $# -gt 1 || ( $# -eq 1 && "$1" != --kernel-logs ) ]]; then
  echo "Usage: bash $0 [--kernel-logs]" >&2
  exit 2
fi

section() { printf '\n=== %s ===\n' "$1"; }
probe() {
  if command -v "$1" >/dev/null 2>&1; then
    timeout 20s "$@" 2>&1 || printf 'Command failed or timed out (status %s).\n' "$?"
  else
    printf '%s: not installed or not on PATH\n' "$1"
  fi
}

section 'Report time, host OS, kernel, user groups'
date -u --iso-8601=seconds
cat /etc/os-release
uname -srmo
id

section 'Host memory and workspace storage'
free -h
df -h . /dev/shm

section 'Podman version and runtime (information only)'
probe podman --version
probe podman info --format 'runtime={{.Host.OCIRuntime.Name}} rootless={{.Host.Security.Rootless}} cgroups={{.Host.CgroupsVersion}}'
probe crun --version

section 'Host GPU device nodes and current user access'
shopt -s nullglob
devices=(/dev/kfd /dev/dri/renderD* /dev/dri/card*)
for device in "${devices[@]}"; do
  if [[ -e "$device" ]]; then
    ls -l "$device"
    readable=no; writable=no
    [[ -r "$device" ]] && readable=yes
    [[ -w "$device" ]] && writable=yes
    printf 'Current user access: read=%s write=%s\n' "$readable" "$writable"
  else
    printf '%s: absent\n' "$device"
  fi
done

section 'PCI display devices and AMD telemetry (read only)'
for device in /sys/bus/pci/devices/*; do
  [[ -r "$device/class" ]] || continue
  device_class=$(<"$device/class")
  [[ "$device_class" == 0x03* ]] || continue
  printf '\nPCI address: %s\n' "${device##*/}"
  for field in vendor device subsystem_vendor subsystem_device revision \
    mem_info_vram_total mem_info_vis_vram_total mem_info_vram_used \
    gpu_busy_percent vbios_version current_link_speed current_link_width \
    max_link_speed max_link_width; do
    if [[ -r "$device/$field" ]]; then
      printf '%s: %s\n' "$field" "$(cat "$device/$field" 2>/dev/null)"
    fi
  done
  printf 'Driver: %s\n' "$(readlink -f "$device/driver")"
  probe lspci -Dnnk -s "${device##*/}"
  for sensor in "$device"/hwmon/hwmon*; do
    for reading in "$sensor"/name "$sensor"/temp*_label "$sensor"/temp*_input \
      "$sensor"/temp*_crit "$sensor"/power*_average "$sensor"/power*_input \
      "$sensor"/fan*_input; do
      [[ -r "$reading" ]] || continue
      printf '%s: %s\n' "${reading##*/}" "$(cat "$reading" 2>/dev/null)"
    done
  done
done
echo 'Telemetry units: temperature=milli-Celsius, power=microwatts, fan=RPM, VRAM=bytes.'

section 'KFD topology (selected properties)'
for node in /sys/class/kfd/kfd/topology/nodes/*; do
  printf '\nNode: %s\n' "${node##*/}"
  [[ ! -r "$node/name" ]] || cat "$node/name"
  if [[ -r "$node/properties" ]]; then
    awk '$1 ~ /^(gfx_target_version|vendor_id|device_id|drm_render_minor|simd_count|fw_version|sdma_fw_version)$/ {print}' "$node/properties"
  fi
done

section 'Installed ROCm tools and packages'
for tool in rocminfo amd-smi rocm-smi hipcc; do
  command -v "$tool" || true
done
if [[ -x /opt/rocm/bin/rocminfo ]]; then
  probe /opt/rocm/bin/rocminfo
elif command -v rocminfo >/dev/null 2>&1; then
  probe rocminfo
fi
if command -v dpkg-query >/dev/null 2>&1; then
  dpkg-query -W -f='${binary:Package}\t${Version}\t${db:Status-Abbrev}\n' \
    'amdgpu*' 'rocm*' 'hip*' 'hsa-rocr*' 'linux-firmware' 2>/dev/null || true
fi

section 'Host-managed Conda PyTorch and ROCm package versions'
CONDA_ROOT="${SAFE_AI_CONDA_ROOT:-$HOME/apps/miniforge3}"
ROCM_ENV_PREFIX="${SAFE_AI_ROCM_ENV_PREFIX:-$CONDA_ROOT/envs/pytorch-rocm10}"
if [[ -x "$ROCM_ENV_PREFIX/bin/python" ]]; then
  probe "$ROCM_ENV_PREFIX/bin/python" -I - <<'PY'
import sys
from importlib.metadata import PackageNotFoundError, version

print("Python:", sys.executable, sys.version.split()[0])
for package in ("torch", "rocm", "rocm-sdk-core", "rocm-sdk-libraries", "rocm-sdk-device-gfx1101"):
    try:
        print(f"{package}: {version(package)}")
    except PackageNotFoundError:
        print(f"{package}: not installed")
PY
else
  printf 'Conda environment not found: %s\n' "$ROCM_ENV_PREFIX"
fi

if [[ "${1:-}" == --kernel-logs ]]; then
  section 'GPU-related kernel messages from this boot (existing user permissions)'
  if command -v journalctl >/dev/null 2>&1; then
    journalctl -k -b --no-pager -o short-iso 2>&1 \
      | awk 'tolower($0) ~ /amdgpu|kfd|drm|gpu|ring.*timeout|pcie|aer:|ras|denied|permission|no journal|no entries|not seeing messages/ {print}'
    statuses=("${PIPESTATUS[@]}")
    if [[ "${statuses[0]}" -ne 0 ]]; then
      echo 'Kernel journal unavailable to this user; collect it separately on the host with sudo.'
    fi
  else
    echo 'journalctl is not installed.'
  fi
fi
