# FIMLoom.nvim

Local-first inline code completion for Neovim.

FIMLoom sends bounded code before and after the cursor to an Ollama or
llama.cpp endpoint, then previews the result as non-editing ghost text. It is
designed for local inference: no account, API key, cloud service, telemetry, or
automatic model download is required.

**Nix users:** FIMLoom is now available in Nixpkgs as
`pkgs.vimPlugins.fimloom-nvim` ([Nixpkgs PR #606594 — merged](https://github.com/NixOS/nixpkgs/pull/606594#event-40500137993)).
The native Nixvim module is still awaiting upstream acceptance
([Nixvim PR #4603 — open](https://github.com/nix-community/nixvim/pull/4603)).
For now, we recommend installing the [Nixpkgs package](#nixpkgs-recommended-for-nix-users)
and loading it in your Neovim configuration.

> [!IMPORTANT]
> FIMLoom is an early project. The `v0.1.x` API focuses on one job—fast,
> cancellable fill-in-the-middle completion—and intentionally excludes chat,
> agents, repository indexing, and cloud providers.

## Features

- Ollama and llama.cpp provider adapters with configurable endpoints and ports.
- Model selection in Neovim configuration.
- Debounced, asynchronous completion through `curl` and `vim.system()`.
- UTF-8-safe, byte-bounded prefix and suffix context.
- Single-line and multiline extmark previews that do not modify the buffer.
- Matching typed prefixes progressively consume ghost text instead of discarding it.
- Trailing blank-line cleanup and a dedicated configurable grey suggestion highlight.
- Cancellation and stale-response rejection whenever editing state changes.
- Codeium-style `<Tab>` acceptance with conflict-aware dismiss and manual mappings.
- Optional argv-only server startup with readiness polling.
- Ownership-aware shutdown: FIMLoom stops only processes it started.
- `:FIMLoom` controls, `:checkhealth fimloom`, and privacy-filtered diagnostics.
- No runtime Lua dependencies.

## How it works

1. An Insert-mode change first consumes a matching visible suggestion prefix;
   otherwise it starts or resets a short debounce timer.
2. FIMLoom cancels older work and captures bounded text around the cursor.
3. The selected provider converts that context into a native FIM request.
4. `curl` performs the request asynchronously.
5. The response is ignored unless the buffer, window, changed tick, and cursor
   still match the original request.
6. Valid text appears through extmarks and is inserted only when accepted.

The initial release uses non-streaming requests. The editor remains responsive,
but the complete suggestion appears after the local model finishes generating.

## Requirements

- Neovim 0.10 or newer.
- `curl` available in `$PATH`.
- One local inference server:
  - [Ollama](https://ollama.com/), or
  - [`llama-server`](https://github.com/ggml-org/llama.cpp/tree/master/tools/server)
    from llama.cpp.
- A code model that supports fill-in-the-middle generation.
- Linux or macOS for managed-process guarantees in `v0.1.0`.

FIM-capable base/code-completion models generally produce better inline
suggestions than chat or instruction-only models. Model size, quantization,
context size, and hardware determine latency and quality.

## Installation

### lazy.nvim

```lua
{
  "AnkurAlpha/fimloom.nvim",
  event = "InsertEnter",
  cmd = "FIMLoom",
  main = "fimloom",
  opts = {
    provider = "ollama",
    model = "qwen2.5-coder:7b-fimloom",
  },
}
```

`opts` is passed to `require("fimloom").setup(opts)` by lazy.nvim. The `cmd`
trigger lets `:FIMLoom ...` load the plugin before the first Insert-mode entry.

### Local development checkout

```lua
{
  dir = "/absolute/path/to/fimloom.nvim",
  event = "InsertEnter",
  cmd = "FIMLoom",
  main = "fimloom",
  opts = {
    provider = "ollama",
    model = "qwen2.5-coder:7b-fimloom",
  },
}
```

When the plugin is lazy-loaded, run `:FIMLoom status` or enter Insert mode
before using `:checkhealth fimloom`.

### Nixpkgs (recommended for Nix users)

FIMLoom is packaged in upstream Nixpkgs as `vimPlugins.fimloom-nvim` and is
available on `nixos-unstable`. Older stable channels or pinned Nixpkgs revisions
may not yet contain it. To build just the package from the unstable branch:

```sh
nix build 'github:NixOS/nixpkgs/nixos-unstable#vimPlugins.fimloom-nvim' --no-link
```

If your Nixpkgs revision already includes FIMLoom, use the package directly
instead of adding the FIMLoom overlay or fetching the source yourself. While the
native Nixvim module is pending, add it to your existing Nixvim configuration
as follows (inside the `programs.nixvim` scope for Home Manager or NixOS):

```nix
{ pkgs, ... }: {
  extraPlugins = [ pkgs.vimPlugins.fimloom-nvim ];
  extraPackages = [ pkgs.curl ];
  extraConfigLua = ''
    require("fimloom").setup({
      provider = "ollama",
      endpoint = "http://127.0.0.1:11434",
      model = "qwen2.5-coder:7b-fimloom",
      server = { auto_start = false },
    })
  '';
}
```

This does not require the pending upstream `plugins.fimloom` module. In a
regular Home Manager Neovim configuration, add the same package to
`programs.neovim.plugins` and call `setup()` in your Lua configuration.

If your pinned Nixpkgs revision predates the package, use the standalone
FIMLoom flake package or overlay described below rather than updating your
entire system just for the plugin. The independently maintained Nixvim module
exported by FIMLoom is also available as an opt-in alternative. Enable only one
installation/setup path.

Ollama or llama.cpp and the model are managed separately; follow the
[recommended model](#recommended-model) and [Ollama quick start](#ollama-quick-start)
sections below.

### Nix overlay

For Nixpkgs revisions that predate the upstream package, the flake exports
`overlays.default`, which adds
`pkgs.vimPlugins.fimloom-nvim` while preserving the existing `vimPlugins`
entries. The package currently targets `x86_64-linux`.

For a standalone Nixvim flake, use the inputs and system from the example
below and import Nixpkgs with the overlay in the `outputs` let binding

```nix
pkgs = import nixvim.inputs.nixpkgs {
  inherit system;
  overlays = [ inputs.fimloom.overlays.default ];
};
```

In the Nixvim `modules` list, use a module like the following in place of
the manual FIMLoom module. It uses the same `pkgs` instance and calls setup once.

```nix
{ pkgs, ... }: {
  extraPlugins = [ pkgs.vimPlugins.fimloom-nvim ];
  extraPackages = [ pkgs.curl ];
  extraConfigLua = ''
    require("fimloom").setup({ server = { auto_start = false } })
  '';
}
```

The overlay only provides the plugin package. See the backend instructions
below for the separately managed server and model. You can also import
`inputs.fimloom.nixvimModules.default` directly as described below, without
using the overlay. Enable only one setup path.

Run `nix flake check --print-build-logs` in the FIMLoom checkout to build
the overlay smoke check. It checks the existing plugin set and runs the
packaged-plugin smoke test without a server or model.

### Nixvim with the FIMLoom flake

FIMLoom exports `packages.x86_64-linux.default` and `fimloom-nvim` from its own
flake. The following standalone Nixvim example uses the default package. The
pinned inputs and module pattern were used for the NIX-41 smoke test on
x86_64-linux. Put the two files in a new directory to try them without changing
your working configuration.

Create `flake.nix`

```nix
{
  inputs.fimloom.url = "github:AnkurAlpha/fimloom.nvim/b60f05f16be4dff5a86ac599014f7be2a19cb7a1";
  inputs.nixvim.url = "github:nix-community/nixvim/a147e2f72d833e2b5f3e02201828678b8f988435";

  outputs = inputs@{ nixvim, ... }:
    let
      system = "x86_64-linux";
      pkgs = import nixvim.inputs.nixpkgs { inherit system; };
      evaluated = nixvim.lib.evalNixvim {
        inherit system;
        modules = [
          { nixpkgs.pkgs = pkgs; }
          (import ./fimloom-nixvim.nix { inherit (inputs) fimloom; })
        ];
      };
    in {
      packages.${system}.default = evaluated.config.build.package;
    };
}
```

Create `fimloom-nixvim.nix` beside it

```nix
{ fimloom }:
{ pkgs, ... }:
let
  system = pkgs.stdenv.hostPlatform.system;
in {
  extraPlugins = [ (fimloom.packages.${system}.default or
    (throw "FIMLoom does not export a package for ${system}")) ];
  extraPackages = [ pkgs.curl ];
  extraConfigLua = ''
    require("fimloom").setup({
      server = { auto_start = false },
    })
  '';
}
```

`inputs@{ ... }` binds the flake inputs in `outputs`. The import passes
`fimloom` to the outer function, which returns a Nixvim module. Nixvim supplies
`pkgs` to that module. `extraPlugins`, `extraPackages`, and `extraConfigLua`
belong in the Nixvim module scope. This example calls `setup()` once. If your
existing configuration already sets up FIMLoom, remove that setup before
enabling this example.

From the new directory, build and launch the generated configuration

```sh
nix flake lock
nix build .#default --no-link --print-build-logs
nvim_path=$(nix build .#default --no-link --print-out-paths)
"$nvim_path/bin/nvim"
```

In Neovim, use `:FIMLoom status` and `:checkhealth fimloom`. The smoke test
verified setup, the command, curl and a single runtime module. Without a
configured backend and model, health may report errors.

#### Connect a backend

The plugin, inference server and model are separate. Installing the plugin
does not install or start a server or download a model. Follow the model
download and checksum instructions below. For the tested llama.cpp route,
start `llama-server` in a separate terminal with the GGUF file

```sh
nix shell nixpkgs#llama-cpp --command llama-server \
  --model "$HOME/.local/share/fimloom/models/qwen2.5-coder-7b-q4_k_m.gguf" \
  --host 127.0.0.1 --port 9012 --ctx-size 4096 --n-gpu-layers 0 --no-warmup
```

After the server reports ready, replace the existing `extraConfigLua` block
with the following and rebuild. The longer timeout and small generation limit
were used for the CPU completion test. Press F8 in Insert mode to request a
completion, then Tab to accept the suggestion.

```nix
  extraConfigLua = ''
    require("fimloom").setup({
      provider = "llamacpp",
      endpoint = "http://127.0.0.1:9012",
      model = "qwen2.5-coder-7b-q4_k_m.gguf",
      server = { auto_start = false },
      transport = { request_timeout_ms = 180000 },
      completion = { auto_trigger = false, generation = { max_tokens = 32 } },
    })
    vim.keymap.set("i", "<F8>", function() require("fimloom").complete() end)
  '';
```

For llama.cpp, `--model` takes the GGUF file path and the running server
loads that file. The FIMLoom `model` value here is the name used in the test.
For Ollama, `model` must be the installed Ollama model name, such as
`qwen2.5-coder:7b-fimloom` after creating it with the Modelfile below.
Set `provider = "ollama"` and use the Ollama endpoint, normally
`http://127.0.0.1:11434`. Keep `server.auto_start = false` when using an
already-running server.

The NIX-42 live test used llama.cpp 9190 with the Qwen2.5-Coder-7B Q4_K_M
GGUF on CPU. The live settings were tested in the generated Neovim session.
Rebuild after changing the module to make them persistent.

## Recommended model

The recommended model is `qwen2.5-coder-7b-q4_k_m.gguf`, a Q4_K_M GGUF
quantization of the [Qwen2.5-Coder-7B base model](https://huggingface.co/Qwen/Qwen2.5-Coder-7B).
The examples below use the [Nerve4 community conversion](https://huggingface.co/nerve4/Qwen2.5-Coder-7B-GGUF),
which supports fill-in-the-middle code completion. It is the base model, not
the instruction-tuned model.

FIMLoom never downloads models automatically. Download this GGUF once for use
with either provider:

```sh
model_dir="$HOME/.local/share/fimloom/models"
model="$model_dir/qwen2.5-coder-7b-q4_k_m.gguf"
expected_sha="c1096c17c7f49aff6f82ec4b1ff36b87a52893a4a37e2cf644019e192930dcab"

mkdir -p "$model_dir"
if curl --fail --location --continue-at - \
  --output "$model.part" \
  https://huggingface.co/nerve4/Qwen2.5-Coder-7B-GGUF/resolve/main/qwen2.5-coder-7b-q4_k_m.gguf; then
  if command -v sha256sum >/dev/null 2>&1; then
    printf '%s  %s\n' "$expected_sha" "$model.part" | sha256sum -c - && mv "$model.part" "$model"
  else
    printf '%s  %s\n' "$expected_sha" "$model.part" | shasum -a 256 -c - && mv "$model.part" "$model"
  fi
fi
```

The file is about 4.36 GiB. Its published SHA-256 is checked before the partial
download is promoted. If verification fails, remove the `.part` file and retry.
If you already have the GGUF, place it at this path or adjust the examples.

## Ollama quick start

After downloading the recommended GGUF above, start Ollama if it is not already
running (for example, run `ollama serve` in another terminal). Create an Ollama
Modelfile beside the GGUF. The template supplies Qwen's fill-in-the-middle
tokens in the correct order:

```sh
model_dir="$HOME/.local/share/fimloom/models"
cat > "$model_dir/Qwen2.5-Coder-7B-FIM.Modelfile" <<'EOF'
FROM ./qwen2.5-coder-7b-q4_k_m.gguf

TEMPLATE """{{ if .Suffix }}<|fim_prefix|>{{ .Prompt }}<|fim_suffix|>{{ .Suffix }}<|fim_middle|>{{ else }}{{ .Prompt }}{{ end }}"""

PARAMETER num_ctx 8192
PARAMETER stop "<|endoftext|>"
PARAMETER stop "<|fim_prefix|>"
PARAMETER stop "<|fim_suffix|>"
PARAMETER stop "<|fim_middle|>"
PARAMETER stop "<|fim_pad|>"
PARAMETER stop "<|repo_name|>"
PARAMETER stop "<|file_sep|>"
PARAMETER stop "<|im_end|>"
EOF

ollama create qwen2.5-coder:7b-fimloom -f "$model_dir/Qwen2.5-Coder-7B-FIM.Modelfile"
```

The model name `qwen2.5-coder:7b-fimloom` is local and can be changed as long
as `opts.model` matches.
Ollama stores an imported model layer in its own model store; the original GGUF
can also be used directly by llama.cpp.

Then configure FIMLoom to use an existing Ollama service:

```lua
{
  "AnkurAlpha/fimloom.nvim",
  event = "InsertEnter",
  cmd = "FIMLoom",
  main = "fimloom",
  opts = {
    provider = "ollama",
    endpoint = "http://127.0.0.1:11434",
    model = "qwen2.5-coder:7b-fimloom",
    server = {
      auto_start = false,
    },
  },
}
```

If Ollama is not already managed by your operating system or desktop app,
FIMLoom can start it:

```lua
opts = {
  provider = "ollama",
  endpoint = "http://127.0.0.1:11434",
  model = "qwen2.5-coder:7b-fimloom",
  server = {
    auto_start = true,
    auto_stop = true,
    command = { "ollama", "serve" },
  },
}
```

FIMLoom probes `GET /api/tags` first. If the configured service is already
healthy, it is treated as external and will not be stopped. Any HTTP response
also proves that the endpoint is already occupied; this includes llama.cpp's
temporary `503` response while its model is loading. FIMLoom waits for that
existing service to become ready instead of starting a second process. Only an
unreachable endpoint can trigger the configured command, which is then polled
until ready.

When an Ollama completion is requested, FIMLoom first asks Ollama to load the
configured model using an empty request. The load continues while typing
replaces older completion requests; after it finishes, only the latest valid
context is sent. This also works after Ollama unloads an idle model. The first
suggestion can take longer while model weights are loaded. The empty request
contains the model name but no editor text and uses a timeout of at least 120
seconds. Ollama must already have the model installed; FIMLoom does not download
models or stop an externally managed server.

Ollama completion requests set `think = false` so reasoning text cannot become
inline code. The model must still expose fill-in-the-middle support through an
Ollama template containing `{{ .Suffix }}`.

Adding FIM tokens or a suffix-aware template does not train a general model to
perform infilling. Choose a model whose documentation explicitly reports FIM
support; the Qwen template exposes the FIM behavior already present in its
weights.

## llama.cpp quick start

Build or install `llama-server`, then download the recommended GGUF above. The
configuration below uses that file directly:

```lua
{
  "AnkurAlpha/fimloom.nvim",
  event = "InsertEnter",
  cmd = "FIMLoom",
  main = "fimloom",
  opts = {
    provider = "llamacpp",
    endpoint = "http://127.0.0.1:8012",
    model = vim.fn.expand(
      "~/.local/share/fimloom/models/qwen2.5-coder-7b-q4_k_m.gguf"
    ),
    server = {
      auto_start = true,
      auto_stop = true,
      startup_timeout_ms = 60000,
      command = function(config)
        return {
          "llama-server",
          "--model",
          config.model,
          "--host",
          "127.0.0.1",
          "--port",
          "8012",
          "--ctx-size",
          "8192",
          "--n-gpu-layers",
          "999",
          "--no-warmup",
        }
      end,
    },
  },
}
```

The endpoint and `--port` must match. Qwen2.5-Coder uses the default
prefix-suffix-middle infill order, so do not add `--spm-infill` for this model.
Other models may require a different order; check their model cards. Adjust
GPU-layer and context arguments for the available hardware.
While llama.cpp is loading its model, `/health` may return HTTP 503; FIMLoom
recognizes that as an existing server and waits without launching another
process on the same port.

### Multiple Neovim sessions and idle GPU release

FIMLoom `v0.1.x` does not coordinate ownership between separate Neovim
processes. With `auto_stop = true`, the instance that started llama.cpp stops
it when that editor exits, even when another editor is still using it. For a
shared llama.cpp server, detach the process and let llama.cpp unload idle model
weights:

```sh
llama-server --help 2>&1 | rg -- "--sleep-idle-seconds"
```

When that option is available, change the server portion of the configuration
above as follows:

```lua
server = {
  auto_start = true,
  auto_stop = false,
  startup_timeout_ms = 60000,
  command = function(config)
    return {
      "llama-server",
      "--model", config.model,
      "--host", "127.0.0.1",
      "--port", "8012",
      "--ctx-size", "8192",
      "--n-gpu-layers", "999",
      "--no-warmup",
      "--sleep-idle-seconds", "300",
    }
  end,
}
```

Closing one Neovim instance will then leave the shared server available. After
five minutes without inference, llama.cpp unloads the model weights while the
server process remains alive. The next completion reloads the model and is
therefore slower. Some backends may retain a small GPU allocation while the
server sleeps; terminate the server to release everything. While its owning
editor is open, use `:FIMLoom stop`; after that editor exits, terminate the
specific `llama-server` process externally when needed.

For a server started outside Neovim, omit `command` and keep
`server.auto_start = false`. The configured `model` path is then diagnostic
metadata; the external llama.cpp server decides which model is actually loaded.

## First completion

1. Start Neovim and make sure the plugin has loaded.
2. Run `:checkhealth fimloom`.
3. Open a normal, modifiable source-code buffer.
4. Enter Insert mode and type, or press `<M-\>` for a manual request.
5. Press `<Tab>` to accept visible ghost text or `<C-]>` to dismiss it.

Some terminals do not transmit `<M-\>` distinctly. Configure another manual
mapping if it does not reach Neovim.

## Configuration

The complete default configuration is shown below. `endpoint` is selected from
the provider when omitted: `http://127.0.0.1:11434` for Ollama and
`http://127.0.0.1:8012` for llama.cpp. `model` and `server.command` default to
`nil`.

```lua
require("fimloom").setup({
  enabled = true,
  provider = "ollama",
  endpoint = nil,
  model = nil,

  completion = {
    mode = "fim",
    auto_trigger = true,
    debounce_ms = 180,
    trim_trailing_blank_lines = true,
    preserve_matching_prefix = true,
    context = {
      max_prefix_bytes = 12000,
      max_suffix_bytes = 4000,
      filetypes = {
        allow = {},
        deny = {},
      },
    },
    generation = {
      max_tokens = 128,
      temperature = 0.2,
    },
    preview = {
      max_bytes = 16 * 1024,
      max_lines = 100,
    },
  },

  ui = {
    suggestion = {
      fg = "#808080",
      ctermfg = 244,
      italic = false,
    },
    suggestion_hl = nil,
  },

  transport = {
    connect_timeout_ms = 1000,
    request_timeout_ms = 15000,
    max_response_bytes = 1024 * 1024,
  },

  server = {
    auto_start = false,
    auto_stop = true,
    command = nil,
    startup_timeout_ms = 30000,
    startup_poll_interval_ms = 250,
  },

  log = {
    level = "warn",
    max_entries = 200,
    file = false,
    max_file_bytes = 512 * 1024,
    notify = true,
    notify_cooldown_ms = 5000,
  },

  keymaps = {
    accept = "<Tab>",
    dismiss = "<C-]>",
    manual = "<M-\\>",
  },
})
```

### Configuration reference

| Option | Meaning |
| --- | --- |
| `enabled` | Start completion and lifecycle handling during setup. |
| `provider` | Built-in adapter: `"ollama"` or `"llamacpp"`. |
| `endpoint` | HTTP(S) base URL. Custom ports are preserved. Queries, fragments, whitespace, and embedded credentials are rejected. |
| `model` | Ollama model name, or llama.cpp model metadata/path used by a startup command. Ollama requires it before completion. |
| `completion.mode` | Only `"fim"` is supported in `v0.1.0`. |
| `completion.auto_trigger` | Schedule completion after Insert-mode text changes. |
| `completion.debounce_ms` | Delay after typing before a request starts; `0` disables the delay. |
| `completion.trim_trailing_blank_lines` | Remove every trailing whitespace-only output line before rendering and acceptance. Enabled by default. |
| `completion.preserve_matching_prefix` | Consume exact inserted prefixes from visible ghost text instead of requesting again. Enabled by default. |
| `completion.context.max_prefix_bytes` | Maximum UTF-8-safe bytes captured before the cursor. |
| `completion.context.max_suffix_bytes` | Maximum UTF-8-safe bytes captured after the cursor. |
| `completion.context.filetypes.allow` | If non-empty, only these exact Neovim filetypes are eligible. |
| `completion.context.filetypes.deny` | Exact Neovim filetypes to exclude. Deny wins over allow. |
| `completion.generation.max_tokens` | Provider generation limit (`num_predict` or `n_predict`). |
| `completion.generation.temperature` | Sampling temperature from `0` to `2`. |
| `completion.preview.max_bytes` | Maximum UTF-8-safe completion bytes displayed. |
| `completion.preview.max_lines` | Maximum completion lines displayed. |
| `ui.suggestion.fg` | GUI foreground for the dedicated `FIMLoomSuggestion` group when no group already exists. |
| `ui.suggestion.ctermfg` | Terminal-color fallback for `FIMLoomSuggestion`. |
| `ui.suggestion.italic` | Whether the plugin-provided suggestion highlight is italic. |
| `ui.suggestion_hl` | Optional highlight group to link `FIMLoomSuggestion` to; when set, this takes precedence over `ui.suggestion`. |
| `transport.connect_timeout_ms` | `curl` connection timeout. |
| `transport.request_timeout_ms` | Whole-request timeout. Ollama model preloads use at least 120 seconds. |
| `transport.max_response_bytes` | Maximum accepted HTTP response size. |
| `server.auto_start` | Start `server.command` only when the initial health probe gets no HTTP response. Requires a command when true. |
| `server.auto_stop` | Stop an owned server on normal `VimLeavePre`; false starts the job detached. |
| `server.command` | Non-empty argv list, a function returning one, or `nil`. Shell strings are rejected. |
| `server.startup_timeout_ms` | Hard readiness deadline after an owned process starts. |
| `server.startup_poll_interval_ms` | Delay between asynchronous health probes while starting. |
| `log.level` | `"off"`, `"error"`, `"warn"`, `"info"`, or `"debug"`. |
| `log.max_entries` | Maximum privacy-filtered entries retained in memory. |
| `log.file` | `false`, `true` for Neovim's log directory, or a custom path. |
| `log.max_file_bytes` | Bound for the optional JSONL diagnostic file. |
| `log.notify` | Show automatic failure notifications. Manual command results still display. |
| `log.notify_cooldown_ms` | Per-failure-key cooldown for automatic notifications. |
| `keymaps.accept` | Insert-mode accept mapping, or `false`. |
| `keymaps.dismiss` | Insert-mode dismiss mapping, or `false`. |
| `keymaps.manual` | Insert-mode manual request mapping, or `false`. |

Configuration is deep-copied and validated during `setup()`. User-owned tables
are not mutated. A dynamic `server.command` receives a defensive copy of the
resolved configuration and is validated when invoked.

### Suggestion cleanup and matching-prefix typing

With `trim_trailing_blank_lines = true`, FIMLoom normalizes line endings and
removes all trailing lines containing only spaces or tabs, including the empty
line represented by a final newline. It does not trim the final content line or
alter blank lines inside the completion, so code indentation, strings,
comments, and Markdown layout remain intact. The sanitized text is stored once,
and the renderer and accept action use that same value.

With `preserve_matching_prefix = true`, an insertion is consumed only when it
is a byte-exact prefix of the visible suggestion and the buffer change is a
single verified insertion at the suggestion anchor. Single characters,
multi-character paste, UTF-8 text, newlines, and indentation are supported.
Backspace, cursor movement, undo, buffer changes, popup-menu edits, or any
mismatch clear the old suggestion; normal debounced completion then resumes
when appropriate. Typing the whole suggestion clears it without inserting a
duplicate.

### Suggestion highlight

Ghost text always renders with `FIMLoomSuggestion`. By default the group uses a
neutral `#808080` foreground, terminal color `244`, no background, and no
italic styling. To choose another grey in configuration:

```lua
ui = {
  suggestion = {
    fg = "#707070",
    ctermfg = 242,
    italic = true,
  },
}
```

To follow an existing colorscheme group instead:

```lua
ui = {
  suggestion_hl = "Comment",
}
```

Precedence is: an already defined manual `FIMLoomSuggestion` group wins;
otherwise `ui.suggestion_hl` wins over `ui.suggestion`; otherwise the neutral
default is used. FIMLoom checks whether the group is empty before applying its
definition, so it does not replace an explicit user or colorscheme definition.
A `ColorScheme` autocmd restores the configured/default definition only if the
group was cleared. A manual override can therefore be placed before or after
setup:

```lua
vim.api.nvim_set_hl(0, "FIMLoomSuggestion", {
  fg = "#707070",
  italic = true,
})
```

### Filetype filtering

```lua
completion = {
  context = {
    filetypes = {
      allow = { "lua", "go", "rust" },
      deny = { "gitcommit" },
    },
  },
}
```

FIMLoom also rejects unmodifiable, readonly, binary, unloaded, and special
`buftype` buffers.

### Disable default mappings

```lua
keymaps = {
  accept = false,
  dismiss = false,
  manual = false,
}
```

Like Codeium, FIMLoom installs its configured accept mapping unconditionally.
The default `<Tab>` therefore takes ownership while FIMLoom is enabled, accepts
visible ghost text first, and otherwise passes through a literal Tab. This
intentionally replaces any earlier mapping on that key. Set
`keymaps.accept = false` and integrate `require("fimloom").accept()` into your
own mapping if you need snippet or completion-framework priority. Dismiss and
manual mappings remain conflict-aware and are installed only when their exact
keys are free. Automatic requests also pause while Neovim's popup menu is
visible.

## Commands

FIMLoom registers one command with completion:

| Command | Action |
| --- | --- |
| `:FIMLoom complete` | Request a completion immediately. |
| `:FIMLoom accept` | Accept the visible suggestion. |
| `:FIMLoom dismiss` | Cancel pending work and clear the suggestion. |
| `:FIMLoom enable` | Enable completion and lifecycle handling after setup. |
| `:FIMLoom disable` | Disable completion, cancel work, and stop owned server work. |
| `:FIMLoom toggle` | Toggle enabled state. |
| `:FIMLoom start` | Probe readiness and start the configured server if needed. |
| `:FIMLoom stop` | Stop only server work owned by this Neovim instance. |
| `:FIMLoom status` | Show concise, privacy-safe runtime status. |

## Lua API

```lua
local fimloom = require("fimloom")

fimloom.setup(options)
fimloom.enable()
fimloom.disable()
fimloom.toggle()
fimloom.complete()
fimloom.accept()
fimloom.dismiss()
fimloom.start()
fimloom.stop()

local configured = fimloom.is_configured()
local enabled = fimloom.is_enabled()
local resolved = fimloom.get_config()
local status = fimloom.status()
```

Returned configuration and status values are defensive/privacy-safe data. The
public status reports server output byte counts, not captured output contents.

## Server ownership and shutdown

FIMLoom distinguishes a pre-existing service from a process it starts:

| Situation | Ownership | Shutdown behavior |
| --- | --- | --- |
| Endpoint responds before startup, including a temporary HTTP error | External/unowned | Never stopped by FIMLoom. |
| Endpoint is unhealthy and FIMLoom starts `server.command` | Owned | Stopped on normal exit when `auto_stop = true`. |
| `auto_stop = false` | Owned while Neovim runs; process is detached | Left running on exit. |
| Startup fails or readiness times out | Owned work is cancelled | Started job is stopped and failure is recorded. |

`:FIMLoom stop` never sends a stop signal to a pre-existing server. Disabling
or reconfiguring the plugin tears down work owned by the current instance.

Normal cleanup uses Neovim job control and `VimLeavePre`. Cleanup cannot be
guaranteed after `SIGKILL`, a Neovim crash, kernel failure, or power loss.
`v0.1.x` also has no shared lease between multiple Neovim processes. If several
editors should share one server, run it externally and set `auto_start = false`,
or use the detached llama.cpp idle-sleep recipe documented above.

## Privacy and diagnostics

For built-in providers, completion requests contain bounded prefix/suffix text
and generation parameters. They are sent only to `endpoint`. A loopback URL
keeps that HTTP traffic on the machine; a non-loopback URL sends buffer context
to another host and produces a health warning.

FIMLoom provides:

- no telemetry, accounts, authentication, or cloud provider;
- no repository indexing or cross-file context in `v0.1.0`;
- no automatic model downloads;
- bounded requests and responses;
- redaction of source-bearing diagnostic fields such as `prefix`, `suffix`,
  `prompt`, `body`, `response`, and `text`;
- persistent logging disabled by default;
- bounded JSONL logging when explicitly enabled.

Enable a local diagnostic file temporarily:

```lua
log = {
  level = "debug",
  file = true,
}
```

Run `:FIMLoom status` to see safe state metadata and `:checkhealth fimloom` for
actionable checks. Persistent logs may still contain endpoint, provider, model,
process, and error metadata, so review them before sharing.

## Troubleshooting

### Nix and Nixvim

Start in Neovim with `:FIMLoom status` and `:checkhealth fimloom`.

| Symptom | Check |
| --- | --- |
| curl missing | Run `:echo executable('curl')` and `:echo exepath('curl')` in Neovim. A result of `0` means Neovim cannot execute it. With the independent module enabled, curl is added to `extraPackages`. For a manual setup, add `pkgs.curl` to Nixvim's `extraPackages`, rebuild and launch the generated Neovim. |
| `:FIMLoom` is unknown or setup has not run | Confirm the plugin is in `extraPlugins` or `plugins.fimloom.enable = true` is set in the Nixvim module scope. With lazy.nvim, load the plugin first. Once loaded, run `:lua print(require("fimloom").is_configured())`. If false, check the generated configuration for one `setup()` call or enable the independent module. Inspect `:messages` for Lua errors. |
| Server unreachable | Compare `opts.endpoint` or `settings.endpoint` with the server's listening host and port. Probe Ollama with `curl -fsS http://127.0.0.1:11434/api/tags` or llama.cpp with `curl -fsS http://127.0.0.1:8012/health`, substituting your port. A llama.cpp 503 can mean the model is still loading. A connection failure concerns the backend; a loaded plugin can still report it. |
| Model or FIM errors | For Ollama, run `ollama list` and use the exact installed name. The Qwen Modelfile in the Ollama quick start supplies a suffix-aware FIM template. For llama.cpp, verify the server's `--model` points to the intended readable GGUF and the endpoint exposes `/infill`. Qwen2.5-Coder uses the default FIM order; Mellum needs `--spm-infill`. See the provider quick starts above. |
| Managed executable missing | Check `:echo executable('llama-server')` or the executable named in `server.command[1]` in Neovim. Use a non-empty argv list and an executable Nix store path or add the server package to `extraPackages`. Match the command's port to `endpoint`. The plugin does not install the server or model. |
| Nixvim/Nixpkgs mismatch | Check `nix flake metadata --no-update-lock-file` in your configuration and inspect the locked Nixvim and Nixpkgs revisions. The module uses Nixvim's Lua serializer. Compare with the pinned Nixvim check below and pass the intended `pkgs` through `nixpkgs.pkgs` in standalone Nixvim. Review lock changes before updating inputs. |
| File missing from a Git flake | Run `git status --short --untracked-files=all` and `git ls-files -- path/to/file.nix`. Git flakes omit untracked files. After reviewing the file, use `git add --intent-to-add -- path/to/file.nix` to make it visible for a local build. |

A passing flake check builds the packaged-plugin smoke test with a mocked
health probe. It does not establish that a real model can complete code.
To test that separately, start the intended backend, configure its endpoint
and model, open a normal code buffer and request a completion in Insert mode.
Check the visible suggestion and acceptance mapping. A working package can
still report an unavailable backend.

Developer checks from the FIMLoom repository root

```sh
nix flake check --print-build-logs --no-update-lock-file
nix build .#default --no-link --print-build-logs --no-update-lock-file
stylua --check lua plugin tests
nvim --headless --clean -u tests/minimal_init.lua -l tests/run.lua
git diff --check
```

For the pinned Nixvim module check, run

```sh
nix build --impure --no-link --print-build-logs --expr 'import ./nix/nixvim-checks.nix {
  nixvim = builtins.getFlake "github:nix-community/nixvim/a147e2f72d833e2b5f3e02201828678b8f988435";
}'
```

Start with:

```vim
:FIMLoom status
:checkhealth fimloom
```

| Symptom | Check |
| --- | --- |
| `:FIMLoom` is unknown | With lazy.nvim, enter Insert mode or run `:Lazy load fimloom.nvim`; include `cmd = "FIMLoom"` in the spec. |
| `curl` health error | Install `curl` and confirm it is in the environment used to start Neovim. |
| Endpoint is unreachable | Confirm the host/port, start the server, and test its native health endpoint. |
| Ollama model missing | Run `ollama list`, recreate the local model using the Ollama quick start if needed, and match `opts.model`. |
| Ollama says the model does not support insert | Use a genuine FIM model and a suffix-aware manifest; see the Ollama quick start. |
| llama.cpp returns 404 | Use `llama-server`'s native base URL and ensure its `/health` and `/infill` endpoints are enabled. |
| llama.cpp produces poor infills | Check the model's FIM token order. Qwen uses the default; some models, such as Mellum, require `--spm-infill`. |
| Startup executable missing | Correct the first item in `server.command` or install the executable. |
| Startup times out | Increase `server.startup_timeout_ms` and inspect server diagnostics outside FIMLoom. |
| No automatic suggestion | Confirm `auto_trigger`, buffer suitability, filetype filters, Insert mode, and that the popup menu is closed. |
| Manual key does nothing | Your terminal may not encode `<M-\>`; choose another `keymaps.manual`. |
| `<Tab>` does not accept | Run `:verbose imap <Tab>` and confirm it says `FIMLoom: accept inline suggestion`. If another plugin owns it, make FIMLoom load later or configure another accept key. |
| Suggestion disappears while typing | Exact prefix typing is preserved by default. A mismatch, backspace, cursor move, popup-menu edit, undo, external edit, buffer change, or Insert-mode exit intentionally invalidates it. |
| Remote endpoint warning | Use `127.0.0.1`, `localhost`, or `[::1]` if context must remain on the local machine. |

Native probes useful outside Neovim:

```sh
curl http://127.0.0.1:11434/api/tags
curl http://127.0.0.1:8012/health
```

### Independent Nixvim module

FIMLoom exports `nixvimModules.default` from this flake. It is maintained
here independently of any module that may be added to upstream Nixvim.

The module provides these options under `plugins.fimloom`.

| Option | Default | Purpose |
| --- | --- | --- |
| `enable` | `false` | Enable the plugin, curl and one setup call. |
| `settings` | `{}` | Attribute set passed to FIMLoom's Lua `setup()`. |
| `package` | `pkgs.callPackage ./package.nix {}` in the module | Override the plugin derivation. |

For standalone Nixvim, add the module to the `modules` list passed to
`nixvim.lib.evalNixvim`. This fragment assumes `inputs`, `system` and `pkgs`
are bound as in the standalone flake example above.

```nix
modules = [
  inputs.fimloom.nixvimModules.default
  {
    nixpkgs.pkgs = pkgs;
    plugins.fimloom = {
      enable = true;
      settings = {
        completion.debounce_ms = 321;
        completion.context.filetypes.allow = [ "lua" "nix" ];
        server.auto_start = false;
      };
    };
  }
];
```

For Home Manager or the NixOS Nixvim integration, put the import and
`plugins.fimloom` options inside `programs.nixvim`. Pass `inputs` to the
enclosing module through the relevant module system's special arguments.

To override the package, set `plugins.fimloom.package` to a plugin derivation.
The package-override test in `nix/nixvim-checks.nix` uses this derivation:

```nix
# In nix/nixvim-checks.nix, relative to nix/
defaultPackage = pkgs.callPackage ./package.nix { };
overridePackage = defaultPackage.overrideAttrs (_: {
  pname = "fimloom-test-override";
});
```

The override case passes that derivation to the module as follows:

```nix
plugins.fimloom = {
  enable = true;
  package = overridePackage;
};
```

In your configuration, use your own plugin derivation for that option.

The module adds `pkgs.curl` to `extraPackages` and serializes `settings` into
one `extraConfigLua` setup call. Do not also add FIMLoom through
`extraPlugins` or another setup call. The server and model are managed
separately. See the backend instructions above for model and endpoint setup.

The check below targets Nixvim 26.05 at
`a147e2f72d833e2b5f3e02201828678b8f988435`. It builds and launches disabled,
enabled, settings and package-override cases with a mocked health probe.
The settings test also supplies a dummy command with `auto_start = false`.
Run from the repository root on x86_64-linux.

```bash
nix build --impure --no-link --print-build-logs --expr 'import ./nix/nixvim-checks.nix {
  nixvim = builtins.getFlake "github:nix-community/nixvim/a147e2f72d833e2b5f3e02201828678b8f988435";
}'
```

The manual `extraPlugins` and `extraConfigLua` approach remains available.
Add curl through `extraPackages` if using that approach.

## Development

Requirements: Neovim 0.10+, `curl`, and
[StyLua](https://github.com/JohnnyMorganz/StyLua).

```sh
stylua lua plugin tests
stylua --check lua plugin tests
git diff --check
nvim --headless --clean -u tests/minimal_init.lua -l tests/run.lua
```

Validate the native help file:

```sh
nvim --headless --clean -u tests/minimal_init.lua \
  -c "helptags doc" \
  -c "silent help fimloom" \
  -c "quitall"
rm -f doc/tags
```

The automated suite uses a loopback fixture and does not download or run an
LLM. Before a release, manually test both providers, existing and managed server
ownership, cancellation after typing, buffer switching, multiline acceptance,
and normal-exit cleanup.

See [CONTRIBUTING.md](CONTRIBUTING.md) for contribution rules and
[CHANGELOG.md](CHANGELOG.md) for release notes.

## Current limitations

- Non-streaming suggestions only.
- Current-buffer context only.
- One suggestion at a time.
- No chat, agent, refactoring, or repository-editing workflow.
- No `nvim-cmp` or `blink.cmp` integration.
- No Windows process-lifecycle guarantee.
- No crash-proof or multi-Neovim ownership lease.

The planned follow-ups include streaming, explicit chat-model fallback,
nearby-buffer/repository context, partial acceptance, completion-framework
integrations, per-filetype models, and stronger shared-server coordination.

## Acknowledgements

- [codeium.el](https://github.com/Exafunction/codeium.el) for completion-client
  architecture ideas.
- [Neovim](https://neovim.io/doc/) and
  [lazy.nvim](https://lazy.folke.io/spec) documentation.
- [Ollama](https://docs.ollama.com/api/generate) and
  [llama.cpp](https://github.com/ggml-org/llama.cpp/blob/master/tools/server/README.md)
  for local inference APIs.

FIMLoom is an original implementation. “Copilot” is used only as a familiar
feature comparison and is not part of the project name or identity.

## License

[MIT](LICENSE) © Ankur Kumar.
