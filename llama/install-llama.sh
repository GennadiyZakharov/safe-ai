#!/usr/bin/env bash
# Install/update official prebuilt llama.cpp binaries for Linux x86_64.
set -euo pipefail

# Configuration
# Stable v1.2.0 uses binary build b13368. Update VERSION to the build linked by a stable release.
# Stable releases: https://github.com/ggml-org/llama.cpp/releases/latest
# Pinned release: https://github.com/ggml-org/llama.cpp/releases/tag/v1.2.0
# Binary build: https://github.com/ggml-org/llama.cpp/releases/tag/b13368
VERSION="b13368"
TARGET="${1:-$HOME/apps/llama}"
REPO="ggml-org/llama.cpp"
API="https://api.github.com/repos/$REPO"
SUFFIX="bin-ubuntu-vulkan-x64.tar.gz"

die() {
    echo "Error: $*" >&2
    exit 1
}

# Check environment
[[ "$(uname -s)" == Linux ]] || die "Linux is required."
[[ "$(uname -m)" == x86_64 ]] || die "x86_64 is required."
[[ "$EUID" -ne 0 ]] || die "Run without sudo."

for cmd in curl jq tar sha256sum; do
    command -v "$cmd" >/dev/null || die "$cmd is required."
done

mkdir -p "$TARGET/releases"
TARGET=$(realpath "$TARGET")

# Retrieve release metadata
echo "Checking llama.cpp release: $VERSION"

if [[ "$VERSION" == latest ]]; then
    endpoint="$API/releases/latest"
else
    endpoint="$API/releases/tags/$VERSION"
fi

release=$(curl -fsSL --retry 3 "$endpoint")
tag=$(jq -er '.tag_name' <<< "$release")
filename="llama-${tag}-${SUFFIX}"

# Find the Vulkan archive
asset=$(jq -ce --arg name "$filename" \
    '.assets[] | select(.name == $name)' <<< "$release") \
    || die "Archive not found: $filename"

url=$(jq -er '.browser_download_url' <<< "$asset")
digest=$(jq -er '.digest' <<< "$asset")

[[ "$digest" =~ ^sha256:[0-9a-f]{64}$ ]] \
    || die "Missing or invalid SHA-256 digest."

checksum="${digest#sha256:}"
destination="$TARGET/releases/${tag}-${checksum:0:12}"

# Download and install if not already present
if [[ ! -x "$destination/bin/llama-server" ]]; then
    work=$(mktemp -d "$TARGET/.download-XXXXXX")
    trap 'rm -rf -- "$work"' EXIT

    echo "Downloading $filename..."
    curl -fL --retry 3 "$url" -o "$work/llama.tar.gz"

    echo "Verifying SHA-256..."
    printf '%s  %s\n' "$checksum" "$work/llama.tar.gz" \
        | sha256sum --check -

    echo "Extracting archive..."
    mkdir -p "$work/unpacked" "$work/install"

    tar -xzf "$work/llama.tar.gz" \
        --no-same-owner --no-same-permissions \
        -C "$work/unpacked"

    # Locate binaries regardless of the archive's directory structure.
    server=$(find "$work/unpacked" -type f \
        -name llama-server -print -quit)

    [[ -n "$server" ]] || die "llama-server not found."

    binary_dir=$(dirname "$server")
    [[ -x "$binary_dir/llama-cli" ]] \
        || die "llama-cli not found."

    # Keep bundled shared libraries alongside the executables.
    mv "$binary_dir" "$work/install/bin"

    echo "Validating binaries..."
    "$work/install/bin/llama-server" --version
    "$work/install/bin/llama-cli" --version
    "$work/install/bin/llama-server" --list-devices

    mv -T "$work/install" "$destination"
else
    echo "Release $tag is already installed."
fi

# Activate the selected release.
ln -sfnT "$destination" "$TARGET/current"
ln -sfnT current/bin "$TARGET/bin"

for name in llama-server llama-cli llama-bench llama-quantize; do
    ln -sfnT "current/bin/$name" "$TARGET/$name"
done

echo
echo "Installed llama.cpp $tag"
echo "Server: $TARGET/bin/llama-server"
echo "Previous releases: $TARGET/releases"
