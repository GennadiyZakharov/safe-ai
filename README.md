# Safe-AI

Safe-AI is a small Podman-based sandbox for running AI coding tools against a
development workspace with a narrower view of the host machine.

It starts an Ubuntu container, mounts the current repository as the writable
workspace, mounts selected home-directory files and folders as read-only, and
stores AI tool configuration in persistent home directories.

## What It Does

- Runs a disposable Podman container with an automatically generated name.
- Mounts the current Git repository read-write inside the container.
- Persists Codex configuration in `~/.codex-docker`.
- Shares OpenCode configuration from `~/.config/opencode` and data from
  `~/.local/share/opencode` read-write with the container. See
  [OpenCode setup](opencode/README.md).
- Mounts selected host files and tool directories read-only.
- Exposes a local host LLM endpoint inside the container at `127.0.0.1:8100`.

## Repository Contents

- `safe-ai` - launcher script that validates the current directory and starts
  the container.
- `Dockerfile` - Ubuntu 26.04 image with common development tools installed.
- `safe-ai-entrypoint.sh` - container entrypoint that prepares the environment
  and optional local LLM proxy.
- `podman-build.sh` - builds the container image as `safe-ai`.
- `install-deps.sh` - installs Podman-related dependencies on Debian/Ubuntu
  systems.

## Requirements

- Linux host
- Podman
- Rootless Podman support
- A development workspace at `~/programming`

The image build uses your host `$USER` as the container user name, so rebuild
the image on each host account that will run the sandbox.

## Install Dependencies

On Debian or Ubuntu:

```bash
./install-deps.sh
```

The script installs:

- `podman`
- `uidmap`

### Build The Image

```bash
./podman-build.sh
```

This builds the local image `safe-ai`

The build script passes `--build-arg USER_NAME="$USER"` so the container user
matches your host user name.

## Run The Sandbox

Start from a project inside `~/programming`:

```bash
cd ~/programming/my-project
./path/to/safe-ai
```

By default, the launcher mounts only the current Git repository read-write. If
you run it from a directory that is not inside a Git repository, it mounts the
current directory instead. The container starts in the matching path under:

```bash
/home/$USER/programming
```

If you run the launcher outside `~/programming`, it exits without starting the
container.

Set `SAFE_AI_MOUNT_SCOPE=programming` when a task really needs write access to
all projects under `~/programming`:

```bash
SAFE_AI_MOUNT_SCOPE=programming ./path/to/safe-ai
```

Podman automatically assigns a unique container name, so multiple Safe-AI
sessions can run at the same time. To use a specific name for a session, set
`SAFE_AI_CONTAINER_NAME`:

```bash
SAFE_AI_CONTAINER_NAME=safe-ai-my-project ./path/to/safe-ai
```

Edit the arrays in `safe-ai` to change which host home paths are exposed
read-only (`READONLY_HOME_DIRS` and `READONLY_HOME_FILES`) or read-write
(`READWRITE_HOME_DIRS` and `READWRITE_HOME_FILES`). Writable entries use
`host-path:container-home-relative-path:mount-options`, for example:

```bash
READWRITE_HOME_DIRS+=(".my-tool:.my-tool:rw,z")
READWRITE_HOME_FILES+=(".my-toolrc:.my-toolrc:rw,z")
```

Host paths may be relative to `$HOME` or absolute; container paths are relative
to the container user's home. Missing writable directories are created;
writable files are mounted only if they already exist. The default entries
preserve the Codex and OpenCode mounts, including host XDG directory overrides.

Read-only home mounts use Podman's shared SELinux relabeling option `z` by
default. This is harmless on hosts without SELinux, such as typical Ubuntu
installations using AppArmor.

## AMD GPU Passthrough

Enable GPU compute access when starting a new sandbox **on the host**:

```bash
SAFE_AI_GPU=amd ./path/to/safe-ai
```

This passes `/dev/kfd` and `/dev/dri/renderD128` with read/write access. To
select a different render node:

```bash
SAFE_AI_GPU=amd SAFE_AI_GPU_RENDER_NODE=/dev/dri/renderD129 ./path/to/safe-ai
```

The launcher checks that both devices exist and your host user can read and
write them. GPU access is enabled by default; use `SAFE_AI_GPU=none` to disable
it. These launcher options require a new sandbox session; no image rebuild is needed.
They do not install ROCm, PyTorch, or a local model runtime.

The existing `--userns=keep-id` preserves access granted by host per-user device
ACLs, including the ACLs observed in `gpu-host-report.txt`. This works with the
host's current `runc` runtime. On a host granting device access only through
supplementary groups, configure per-user device ACLs on the host or use `crun`
with `--group-add=keep-groups`; the launcher does not configure either for you.
See [Podman's device and group permissions documentation](https://docs.podman.io/en/v5.7.0/markdown/podman-run.1.html#device-host-device-container-device-permissions).

Inside the new sandbox, check device visibility and permissions without
installing GPU software:

```bash
ls -l /dev/kfd /dev/dri/renderD128
python3 - <<'PY'
import os

for device in ('/dev/kfd', '/dev/dri/renderD128'):
    fd = os.open(device, os.O_RDWR | os.O_CLOEXEC)
    os.close(fd)
    print(f'{device}: opened successfully')
PY
```

Adjust the render-node path above if you selected another device. Opening the
nodes verifies device access; running compute also requires compatible GPU
libraries inside the sandbox. The GPU remains shared with host applications.

## Host-managed Conda Environment for ROCm PyTorch

Create the environment on the host under `~/apps/miniforge3/envs/pytorch-rocm10`.
The launcher already mounts `~/apps` read-only at the same absolute path in the
sandbox. Agents can run its Python and packages, while package installation and
updates remain under your control on the host. No image rebuild is needed.

This recipe matches the working environment: Python 3.12 (currently 3.12.16),
PyTorch `2.15.0+rocm10.2.0`, and ROCm SDK `10.2.0`, with AMD's `device-gfx1101`
packages for the RX 7800 XT. It follows
[AMD's PyTorch installation instructions](https://rocm.docs.amd.com/projects/ai-ecosystem/en/latest/frameworks/pytorch/install.html?rocm-ver=10.2.0).
Conda supplies Python, pip, NumPy, and `libnuma`; pip supplies PyTorch and the
ROCm libraries. The wrapper adds the environment's library directory so
`libnuma` is available inside the current base image. Development tools for
building custom HIP extensions are a separate installation.

[AMD's ROCm 10.2 compatibility matrix](https://rocm.docs.amd.com/en/docs-10.2.0/compatibility/compatibility-matrix.html)
includes this GPU and Ubuntu 26.04.1 with kernel 7.0. For Radeon, it lists AMD
GPU driver 31.60.0 or 31.70.0. Driver installation and updates belong on the
host; the environment setup script does not change them. The original
`gpu-host-report.txt` predates this environment and lists the host's system ROCm
7.1 packages, which are separate from the environment's ROCm 10.2 libraries.
The report script now also reads the Conda environment's package versions.
There is no need to install a driver in the container or bind-mount the host's
`/usr/lib` or `/opt/rocm` into it.

Run this **on the host**, as your normal user, without `sudo`:

```bash
cd ~/programming/safe-ai
set -o pipefail
bash scripts/setup-rocm-conda-host.sh 2>&1 | tee pytorch-rocm-setup.log
```

Allow space for multi-GB downloads and the unpacked packages. The setup creates
a dedicated environment, checks pip dependencies, saves `conda-explicit.txt`
and `pip-freeze.txt` inside the environment, and runs a small GPU matrix
multiplication compared with CPU results. It does not install drivers, start
containers, or download LLMs. If the matching environment was already created
manually, the script verifies its package metadata and keeps its installed
packages. It refuses to modify an unrelated existing environment. Rerunning it
can resume the pip installation in an environment created by this recipe.

After setup, run the same check **inside safe-ai**:

```bash
bash scripts/with-rocm-env.sh python scripts/check-rocm-pytorch.py
```

Run agent-written scripts with the same wrapper:

```bash
bash scripts/with-rocm-env.sh python my_gpu_script.py
```

For an interactive shell, run `bash scripts/with-rocm-env.sh bash`. The wrapper
activates Conda and sets runtime library and cache paths for its command.
PyTorch uses the `torch.cuda` API and `device="cuda"` on AMD too; the ROCm build
is identified by a nonempty `torch.version.hip`. Leave
`HSA_OVERRIDE_GFX_VERSION` unset so diagnostics use the real `gfx1101` device.
The check reports the ROCm SDK version separately from the HIP build version:
SDK `10.2.0` currently reports HIP `7.17.26434`; these component versions have
different numbering and do not indicate that the environment is using ROCm 7.
The check establishes basic compute operation, not long-term hardware stability.

Runtime caches normally go to the container's writable `~/.cache`. To preserve
them in the mounted project, prefix the wrapper command with
`XDG_CACHE_HOME="$PWD/.cache/rocm"` and keep that cache out of version control.
The read-only environment cannot be extended from inside the sandbox; add
packages from the host. `SAFE_AI_CONDA_ROOT` and `SAFE_AI_ROCM_ENV_PREFIX` can
override the paths in both scripts, but custom locations must also be exposed
inside the container at the same absolute path.

## Local LLM Proxy

By default, the entrypoint maps container-local requests from:

```bash
127.0.0.1:8100
```

to the host endpoint:

```bash
host.containers.internal:8100
```

For the default proxy target, the launcher explicitly selects rootless pasta
networking and maps `host.containers.internal` (`169.254.1.3` in this setup) to
host loopback. This reaches llama.cpp with `LLAMA_ARG_HOST=127.0.0.1`.
Podman's default host mapping reaches the host's external address instead;
it can return `Connection refused` for a loopback-only service. See the
[pasta address mapping documentation](https://passt.top/builds/latest/web/passt.1.html).

This mapping also makes other host loopback services reachable from the sandbox.
Set `SAFE_AI_HOST_LOOPBACK=0` on the host to keep Podman's normal networking.
The mapping is skipped when the LLM proxy is disabled or its target is a different
hostname. This option requires a host pasta version supporting
`--map-host-loopback` (provided by the `passt` package on Ubuntu).
Start a new sandbox from the host to apply launcher networking changes;
an image rebuild is unnecessary.

It also exports:

```bash
LOCAL_LLM_BASE_URL=http://127.0.0.1:8100
LOCAL_LLM_OPENAI_BASE_URL=http://127.0.0.1:8100/v1
```

You can override the proxy settings with environment variables:

```bash
LOCAL_LLM_PROXY_TARGET_HOST=host.containers.internal
LOCAL_LLM_PROXY_TARGET_PORT=8100
LOCAL_LLM_PROXY_LISTEN_PORT=8100
ENABLE_LOCAL_LLM_PROXY=1
```

If the proxy reports `Connection refused`, run this read-only diagnostic
**on the host** and inspect `local-llm-host.log`:

```bash
bash scripts/check-local-llm-host.sh > local-llm-host.log 2>&1
```

It checks the service, listening socket, pasta support, and HTTP endpoints.
The host must answer `http://127.0.0.1:8100/health` before the sandbox can use it.
Inside a newly started sandbox, verify the proxy with:

```bash
python3 -c 'import urllib.request; print(urllib.request.urlopen("http://127.0.0.1:8100/health", timeout=5).read().decode())'
```

## Security Model

Safe-AI is intended to reduce accidental writes to sensitive host files while
keeping the normal development workspace available.

Important limits:

- By default, only the active repository or current directory is writable by the
  container.
- If `SAFE_AI_MOUNT_SCOPE=programming` is set, anything under `~/programming`
  is writable by the container.
- Read-only mounts protect only the paths listed in `safe-ai`.
- This is not a hardened isolation boundary for running untrusted code.
- The container has normal network access unless Podman or the host blocks it.

Review the mounted paths before using this with private projects or credentials.
