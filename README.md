# nixarchy.devenv

[devenv](https://devenv.sh) environments in the [Omarchy](https://omarchy.org)
shell: a bar widget and a full-screen keyboard menu on **Super+Alt+E** that list
every devenv project under your project roots. You can enter one, edit it,
start and stop its processes, update its lock, allow or revoke it, and remove
it. You can also create a new project from templates for languages, mobile and
cloud, AI, Omarchy plugins and NixOS configurations.

Built for [nixarchy](https://olafkfreund.github.io/nixarchy/), and it works on
any Omarchy with devenv installed.
**Manual and screenshots:** <https://olafkfreund.github.io/nixarchy-devenv/>

[![Watch the 69-second showcase](docs/img/showcase-poster.jpg)](https://olafkfreund.github.io/nixarchy-devenv/img/showcase.mp4)

## What it does

- **Lists your environments.** It finds every `devenv.nix` under your project
  roots (three levels deep, without following symlinks inside a root), plus
  anything you have `devenv allow`ed elsewhere, including directories bound to
  an out-of-tree configuration with `devenv --from`. Allowed projects come
  first, then the most recently edited.
- **Enter** opens `devenv shell` in a new terminal, in the project.
  **e** opens `devenv.nix` in your editor.
- **s** starts the project's processes (`devenv up -d`) or stops them. Stop is
  never locked out, even while an update runs somewhere else.
- **g** runs `devenv update`, streaming the log into the panel.
- **a** allows or revokes automatic activation on `cd`.
- **x** removes a project in four steps, least destructive first:
  1. revoke (nothing deleted);
  2. devenv's files (keeps `.devenv/state` and your code);
  3. files and state;
  4. the whole folder (you type its name).
- **c** creates a new project from a template:

  | Group | Templates |
  | --- | --- |
  | Languages | Node.js, React, TypeScript, Python, Go, Rust, C++, Java (Gradle), Java (Maven), Kotlin, .NET, PHP, Ruby |
  | Web | Frontend web, Backend web |
  | Data & ML | Machine learning (uv, CUDA/ROCm), Jupyter |
  | AI | Local AI, AI providers |
  | Omarchy | Omarchy plugin starter |
  | NixOS | NixOS configuration starter |
  | Mobile | Flutter, Android (x86_64; allows unfree packages in its `devenv.yaml`) |
  | Cloud | AWS, GCP, and Azure infrastructure; [cloud-projects-templates](https://github.com/olafkfreund/cloud-projects-templates) also supports combined AWS, Azure, GCP, OCI, Kubernetes, Cloudflare, Hetzner and DigitalOcean projects |
  | Yours | anything in `~/.config/nixarchy-devenv/templates/` |

The same actions work from a terminal, through the `nixarchy-devenv` command
that the plugin calls:

```console
$ nixarchy-devenv help
$ nixarchy-devenv new --parent ~/Source --name api python
$ nixarchy-devenv new --agents --parent ~/Source --name web frontend   # with AGENTS.md, a skill and MCP
$ nixarchy-devenv init --allow rust          # in the current directory
$ nixarchy-devenv list --json --root ~/Source
```

On nixarchy, `nixarchy dev init <template>` is the same command.

## Install

### NixOS and nixarchy

nixarchy ships this plugin on by default (olafkfreund/nixarchy#802). On any other
Nix setup:

```nix
# flake.nix
inputs.nixarchy-devenv.url = "github:olafkfreund/nixarchy-devenv";

# NixOS or Home Manager: the command
environment.systemPackages = [ inputs.nixarchy-devenv.packages.${system}.cli ];

# nixarchy: the plugin
programs.nixarchy.plugins.devenv.src = inputs.nixarchy-devenv.packages.${system}.plugin;

# Home Manager: the key (writes ~/.config/hypr/devenv-binds.lua)
imports = [ inputs.nixarchy-devenv.homeManagerModules.default ];
programs.nixarchy-devenv.keybinding = "SUPER + ALT + E";   # the default; null for none
```

Then enable the plugin once with `omarchy plugin enable nixarchy.devenv`, and
load the key from `~/.config/hypr/bindings.lua`:

```lua
pcall(require, "hypr.devenv-binds")
```

### Without Nix

```console
$ omarchy plugin add https://github.com/olafkfreund/nixarchy-devenv
$ nix profile install github:olafkfreund/nixarchy-devenv#cli
```

`omarchy plugin add` clones the plugin and builds nothing. The panel tells you
if the `nixarchy-devenv` command is missing. For the key, copy
`devenv-binds.lua` from the plugin folder to `~/.config/hypr/`. For the Omarchy
menu row, paste `share/omarchy-menu.jsonc` into
`~/.config/omarchy/extensions/omarchy-menu.jsonc`.

### Requirements

- **`devenv`** creates, enters and runs environments. On nixarchy it is one
  line: `nixarchy-service-enable devenv && nixarchy apply`. Without it the list
  still works, and the panel says what is off.
- **`nix`** with flakes, for the cloud and NixOS configuration templates.
- **`git`**, for `git init` in new projects.
- **`wl-copy`**, for copying a path.

Every built-in preset includes an agenix-compatible encrypted-secret scaffold.
Inside the generated devenv, use `secret-add`, `secret-edit`, `secret-delete`,
`secret-list`, `secret-run`, `secret-rekey`, and `secret-user-add`; plaintext
values are never written to `devenv.nix`. Cloud generators declare and provide
the same contract externally.

The frontend and backend web presets provide a small Node/TypeScript baseline
with pinned Prettier and ESLint commands. Add the framework and package
manifest that fits the project; the templates do not choose Vite, Next, Astro,
Express, Fastify, or a database for you.

The **Local AI** preset adds Python/uv, llama.cpp, GPU/OpenCL diagnostics, PCI
inspection, and an Ollama server that <kbd>s</kbd> starts and stops. It downloads
no weights by itself and does not configure NixOS GPU drivers. The **AI
providers** preset adds Python/uv with curl and jq; add the provider SDKs your project needs with
`uv add` so their versions live in the project's `pyproject.toml`.

The **Omarchy plugin** starter creates a manifest, QML entry point, JavaScript
test, Lua binding example and `scripts/validate`. Run `omarchy plugin validate .`
on an Omarchy machine before enabling it. The **NixOS configuration** starter
creates an example flake and host/module layout with agenix wired in; replace
its example hardware and host values before running
`sudo nixos-rebuild switch --flake .#example`.

Secret policy is explicit: repository secrets are encrypted age files and
runtime values are injected only when a command runs. SOPS or devenv
SecretSpec may be used by a future template when it has a concrete provider or
application contract; templates do not generate an empty provider setup.

## Settings

These are the bar widget's settings (Setup > Plugins, or its entry in the bar
layout):

| Setting | Default | |
| --- | --- | --- |
| `projectRoots` | `~/Source:~/Projects` | Where to look, separated by `:`. New projects go in the first one, which the panel creates if it is missing. |
| `refreshIntervalSec` | `60` | How often the bar re-reads the roots. An open panel refreshes every 5 seconds. |
| `terminalEditor` | `""` | The editor `e` opens, in a terminal. Empty means `$EDITOR`, then `nvim`. |
| `hideWhenEmpty` | `false` | Hide the bar icon while there is nothing to list. |

## Safety

- **Nothing is allowed behind your back.** `devenv allow` runs only from the
  form's "Allow automatic activation" switch or the `a` key. A `devenv.nix` is
  code that runs when you enter it.
- **Removal is checked where it happens.** Right before deleting anything, the
  `nixarchy-devenv remove` command refuses unless all of these hold:
  - the path is canonical;
  - it is not `/`, your home directory, or a project root (or anything
    containing one);
  - it has its own `devenv.nix`;
  - it is the same directory that was listed, by device and inode -- not
    merely one at the same path;
  - at least one project root was passed, and every one of them resolves;
  - its processes are stopped. If that cannot be told, it refuses.

  That whole list runs twice: once up front, so a bad request is refused
  before anything slow happens, and again as the last thing before the
  delete, because asking devenv about processes and revoking the directory
  take seconds during which the target could be swapped.

  `.devenv/state`, where a service keeps its database, goes only when you
  pick "files and state". `.envrc` is never removed.
- **No shell anywhere.** Every command is an argument list, and every field and
  path is checked before it reaches one.
- **The template check is hermetic.** `nix run .#templates-check` scaffolds
  every template with a real devenv in a throwaway `HOME`, and fails if your
  own devenv allow list changes.

Cloud templates include Terraform, Kubernetes tooling, provider CLIs, lint and
security checks, provider skills, and agenix-encrypted project secrets. Inside
the generated devenv, use `secret-add`, `secret-edit`, `secret-delete`,
`secret-user-add`, `secret-rekey`, and `secret-run`. Secret values stay out of
the repository; only encrypted `secrets/*.age` files and recipient metadata
are committed.

## Development

See [AGENTS.md](AGENTS.md). In short:

```console
$ node --test 'tests/model/*.test.js'   # Model.js
$ nix flake check                   # the above, the CLI tests, manifest and repo checks
$ nix run .#templates-check         # every template against a real devenv (network)
```

The design is in `intent/`, `spec/` and `plan/`.

## License

MIT.
