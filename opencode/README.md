# OpenCode with llama.cpp

The installer uses the official [`@opencode/cli` npm package](https://opencode.ai/)
and [OpenCode V2's OpenAI-compatible provider](https://opencode.ai/docs/models/#compatible).
It was checked against version 2.6.6. By default, each run installs the latest
npm release. To pin it, set `OPENCODE_VERSION=2.6.6`.

Run the installer **on the host**, as your normal user, with Node.js and npm
on `PATH`:

```bash
cd ~/programming/safe-ai
bash opencode/install-opencode-llama.sh
```

It runs `npm install -g @opencode/cli` using npm's configured global prefix,
then creates `~/.config/opencode/opencode.json`. No custom launcher is needed.
Reinstalling updates the CLI while preserving an existing `opencode.json` or
`opencode.jsonc`.

Check the global installation location with `npm prefix -g`. Its `bin` directory
must be on `PATH` and visible inside safe-ai. A prefix under `~/apps` (such as
`~/apps/node`) is already covered by safe-ai's read-only mounts. Updates belong
on the host.

The safe-ai launcher creates and mounts `~/.config/opencode` read-write at the
same default configuration location inside the container. Host changes and
changes made by OpenCode inside the sandbox are shared. If `XDG_CONFIG_HOME`
is set on the host, both scripts use `$XDG_CONFIG_HOME/opencode` as the host
configuration directory; it is mounted at `~/.config/opencode` in the container.
Start a new sandbox from the host after updating `safe-ai` to apply the mount;
an image rebuild is unnecessary.

The installer connects to an existing native `llama-server`. It does not build
llama.cpp, download a model, or start a second inference server. The defaults
match this repository's `llama/server.env`: model alias `local-coder`, URL
`http://127.0.0.1:8100/v1`, and 16,384 context tokens with one server slot.
The server needs `--jinja` and a model/chat template that supports tool calls;
the existing `llama/llama-server.service` already enables `--jinja`.
The safe-ai launcher maps the default proxy target to host loopback through
pasta so it can reach this server while it listens on `127.0.0.1`. After
networking changes, start a new sandbox from the host. For connection failures,
run `bash scripts/check-local-llm-host.sh` on the host; see the root README's
Local LLM Proxy section.

Start your configured llama.cpp service on the host, then run this from your
project directory **inside safe-ai**:

```bash
opencode --standalone
```

For a single prompt:

```bash
opencode run --standalone "Explain this repository"
```

`--standalone` starts a private OpenCode server for that command. Plain
`opencode` also works and uses OpenCode's default shared background service.
OpenCode loads the global configuration automatically; project configurations
still participate in its normal configuration loading.

For a different model or server context, set these **when installing for the
first time**, or edit `~/.config/opencode/opencode.json` afterwards:

```bash
LLAMA_MODEL=my-coder LLAMA_CONTEXT_SIZE=32768 LLAMA_OUTPUT_TOKENS=8192 \
  bash opencode/install-opencode-llama.sh
```

Use the actual model ID from the server's `/v1/models` endpoint. Context must
match the context available to each server slot, and the output limit must
leave room for input. A 16K context is restrictive for large coding tasks.

Set another endpoint **when first installing**, including the `/v1` suffix:

```bash
LLAMA_BASE_URL=http://127.0.0.1:9000/v1 \
  bash opencode/install-opencode-llama.sh
```

The URL is saved directly in the config, so no launcher or endpoint environment
variable is needed at runtime. To change an existing setup, edit
`providers.llamacpp.settings.baseURL`. For a server requiring authentication,
export `LLAMA_API_KEY` and use `opencode --standalone` so its server receives
the key; the value is read from the environment rather than saved in the config.

The launcher also creates and mounts `~/.local/share/opencode` read-write,
allowing OpenCode to create its `log` directory and preserving session data
after a disposable sandbox is removed. If `XDG_DATA_HOME` is set on the host,
the source is `$XDG_DATA_HOME/opencode`; the container destination remains
`~/.local/share/opencode`. Cache and other runtime files use the container's
normal home directories.
