#!/usr/bin/env bash
# Install the official OpenCode V2 CLI and configure an existing llama.cpp server.
# Run on the host; npm's global prefix must be visible inside safe-ai.
# Verified against OpenCode 2.6.6: https://opencode.ai/docs/models/#compatible
set -euo pipefail

usage() {
    cat <<'HELP'
Usage: bash opencode/install-opencode-llama.sh

Install/update @opencode/cli in npm's default global prefix (no sudo).
Create ~/.config/opencode/opencode.json (respects XDG_CONFIG_HOME).
Requires Node.js and npm. llama-server must be installed and started separately.

Environment variables:
  OPENCODE_VERSION          npm version to install (default: latest)
  LLAMA_MODEL               llama-server model ID/alias (default: local-coder)
  LLAMA_BASE_URL            OpenAI-compatible URL (default: http://127.0.0.1:8100/v1)
  LLAMA_CONTEXT_SIZE        Server context per slot (default: 16384)
  LLAMA_OUTPUT_TOKENS       Maximum response tokens (default: 4096)

For an authenticated server, export LLAMA_API_KEY before launching.
Existing opencode.json or opencode.jsonc is preserved; edit it to change settings.
HELP
}

die() {
    echo "Error: $*" >&2
    exit 1
}

if [[ "${1:-}" == --help || "${1:-}" == -h ]]; then
    usage
    exit 0
fi
[[ $# -eq 0 ]] || die "No installation directory is needed; use --help."
[[ "$EUID" -ne 0 ]] || die "Run as your normal user, without sudo."

CONFIG_DIR="${XDG_CONFIG_HOME:-$HOME/.config}/opencode"
OPENCODE_VERSION="${OPENCODE_VERSION:-latest}"
LLAMA_MODEL="${LLAMA_MODEL:-local-coder}"
LLAMA_BASE_URL="${LLAMA_BASE_URL:-http://127.0.0.1:8100/v1}"
LLAMA_CONTEXT_SIZE="${LLAMA_CONTEXT_SIZE:-16384}"
LLAMA_OUTPUT_TOKENS="${LLAMA_OUTPUT_TOKENS:-4096}"

for cmd in node npm; do
    command -v "$cmd" >/dev/null || die "$cmd is required. Install Node.js and npm first."
done
[[ "$OPENCODE_VERSION" == latest || "$OPENCODE_VERSION" =~ ^2\.[0-9]+\.[0-9]+$ ]] \
    || die "OPENCODE_VERSION must be 'latest' or a V2 release such as 2.6.6."

# Validate before downloading packages. Use Node for proper JSON escaping as well.
node - "$LLAMA_MODEL" "$LLAMA_CONTEXT_SIZE" "$LLAMA_OUTPUT_TOKENS" "$LLAMA_BASE_URL" <<'JS'
const [model, context, output, baseURL] = process.argv.slice(2);
if (!model || /[#\r\n]/.test(model)) {
    console.error('Error: LLAMA_MODEL must be a nonempty model ID without # or newlines.');
    process.exit(1);
}
if (![context, output].every(value => /^[1-9][0-9]*$/.test(value) && Number.isSafeInteger(Number(value))) ||
    Number(output) >= Number(context)) {
    console.error('Error: Token limits must be positive integers, with output smaller than context.');
    process.exit(1);
}
try {
    if (!['http:', 'https:'].includes(new URL(baseURL).protocol)) throw new Error();
} catch {
    console.error('Error: LLAMA_BASE_URL must be an HTTP or HTTPS URL, including the API path.');
    process.exit(1);
}
JS

NPM_PREFIX=$(npm prefix --global)

echo "Installing OpenCode ($OPENCODE_VERSION) into npm's global prefix: $NPM_PREFIX"
# The official package selects a native binary for the CPU and operating system.
# Its postinstall script and optional platform dependencies are required.
npm install --global --include=optional \
    --ignore-scripts=false --no-audit --no-fund "@opencode/cli@$OPENCODE_VERSION"
"$NPM_PREFIX/bin/opencode" --version

mkdir -p -- "$CONFIG_DIR"
CONFIG_FILE="$CONFIG_DIR/opencode.json"
if [[ -e "$CONFIG_FILE" || -e "$CONFIG_DIR/opencode.jsonc" ]]; then
    [[ -e "$CONFIG_FILE" ]] || CONFIG_FILE="$CONFIG_DIR/opencode.jsonc"
    echo "Keeping existing configuration: $CONFIG_FILE"
else
    node - "$CONFIG_FILE" "$LLAMA_MODEL" "$LLAMA_CONTEXT_SIZE" "$LLAMA_OUTPUT_TOKENS" "$LLAMA_BASE_URL" <<'JS'
const fs = require('node:fs');
const [file, model, context, output, baseURL] = process.argv.slice(2);
const selection = `llamacpp/${model}`;
const config = {
    $schema: 'https://opencode.ai/config.json',
    model: selection,
    agents: { title: { model: selection } },
    providers: {
        llamacpp: {
            name: 'llama.cpp',
            package: '@opencode/ai/providers/openai-compatible',
            settings: {
                baseURL: baseURL.replace(/\/+$/, ''),
                apiKey: '{env:LLAMA_API_KEY}',
            },
            compatibility: { maxTokensField: 'max_tokens' },
            models: {
                [model]: {
                    modelID: model,
                    name: model,
                    capabilities: { tools: true, input: ['text'], output: ['text'] },
                    limit: { context: Number(context), output: Number(output) },
                },
            },
        },
    },
};
fs.writeFileSync(file, JSON.stringify(config, null, 2) + '\n', { flag: 'wx' });
JS
fi

echo
echo "Installed. Start your native llama-server separately with --jinja and a tool-capable model."
echo "Configuration: $CONFIG_FILE"
echo "Defaults match llama/server.env: local-coder, context 16384, one server slot."
echo "Ensure $NPM_PREFIX/bin is on PATH and visible inside safe-ai."
echo "From your project directory, run: opencode --standalone"
echo "Session data uses OpenCode's normal writable home directories."
