# AGENTS.md

Instructions for any AI agent working in this repository: Claude Code, Codex, Copilot,
Gemini or others. `CLAUDE.md` points here. This file is the single source. When
anything disagrees with it, this file wins.

## What this repository is

`nixarchy.devenv` is an [Omarchy](https://omarchy.org/) shell plugin written in
Quickshell QML. It manages [devenv](https://devenv.sh/) environments through two
surfaces:

- **a bar widget**, whose popup sits under the glyph (`Panel.qml`);
- **a full-screen keyboard menu** (`Menu.qml`), on `SUPER + ALT + E`.

It lists the devenv environments it finds under your project roots and can:

- create a new project from a template (language presets, mobile, cloud, or yours);
- enter an environment in a terminal, and edit its `devenv.nix`;
- start its processes detached, and stop them;
- update its lock;
- allow or revoke automatic activation;
- remove it, in consent tiers (see Rules).

It can also run a user-wide `devenv gc`, labelled as such.

Update, create and process output stream into the panel.

The repository also owns the **template catalogue** (`data/templates.nix`) and the
**`nixarchy-devenv` CLI** that the plugin calls. nixarchy's `nixarchy dev …`
dispatches to that CLI. nixarchy keeps only the shell hook and the cache
(`modules/services/devenv.nix` there).

`flake.nix` packages the plugin, the CLI and a Home Manager module for NixOS and
nixarchy. The user guide is [`docs/usage.md`](docs/usage.md). The design is in
`intent/`, `spec/` and `plan/`.

## Installing, configuring and using it

For an agent asked to set this up or use it on someone's machine. The rest of this
file is about changing the code. The full guide is [`docs/usage.md`](docs/usage.md).

### Install

There are three pieces: the plugin folder, the `nixarchy-devenv` command, and the key.
Check what is already there first:

```bash
omarchy plugin list                 # is nixarchy.devenv there, and enabled?
command -v nixarchy-devenv devenv   # the command, and devenv itself
```

- **nixarchy:** the plugin, command, key and menu row are on by default. Only devenv
  may be missing: `nixarchy-service-enable devenv && nixarchy apply`.
- **Another NixOS or Home Manager setup:** add the flake input
  `github:olafkfreund/nixarchy-devenv`, then:
  - put `packages.<system>.cli` in `environment.systemPackages` or `home.packages`;
  - import `homeManagerModules.default` for the key. Set it with
    `programs.nixarchy-devenv.keybinding` (default `"SUPER + ALT + E"`, `null` for none);
  - add the plugin folder with `omarchy plugin add`, as below.
    (`programs.nixarchy.plugins.devenv.src` exists only on nixarchy.)
- **Without a Nix configuration:**
  ```bash
  omarchy plugin add https://github.com/olafkfreund/nixarchy-devenv
  nix profile install github:olafkfreund/nixarchy-devenv#cli
  cp ~/.config/omarchy/plugins/nixarchy.devenv/devenv-binds.lua ~/.config/hypr/
  ```

If `omarchy plugin list` shows it as disabled, run
`omarchy plugin enable nixarchy.devenv` once. Off nixarchy, also load the key by adding
this to `~/.config/hypr/bindings.lua` (`pcall`, never a bare `require`):

```lua
pcall(require, "hypr.devenv-binds")
```

Verify with `nixarchy-devenv help`, then open the menu once and run
`omarchy-shell shell call nixarchy.devenv status ''`, which prints the dependencies,
roots, counts and last error. `unknown` means the menu is not loaded: the plugin is
disabled, or the menu has not been opened since the shell started. The command must be
on the **shell's** PATH, not only the terminal's.

### Configure

The user sets these in Setup > Plugins. They are stored on the `nixarchy.devenv` entry
under `.bar.layout` in `~/.config/omarchy/shell.json`; back that file up before
editing it.

| Setting | Default | Meaning |
| --- | --- | --- |
| `projectRoots` | `~/Source:~/Projects` | Folders to search, separated by `:`. New projects go in the first. |
| `refreshIntervalSec` | `60` | How often the bar re-reads the roots. |
| `terminalEditor` | `""` | The editor `e` opens. Empty means `$EDITOR`, then `nvim`. |
| `hideWhenEmpty` | `false` | Hide the bar icon when there is nothing to list. |

Personal templates go in `~/.config/nixarchy-devenv/templates/<id>/`, each with a
`template.json` (`"version": 1`) and a `devenv.nix`.

### Use

The user presses `SUPER + ALT + E`, and `?` there lists every key. An agent uses the
command:

```bash
nixarchy-devenv help                                       # template ids and usage
nixarchy-devenv new --parent ~/Source --name api python    # create ~/Source/api
nixarchy-devenv new --agents --parent ~/Source --name web react  # plus agent files
nixarchy-devenv init rust                                  # scaffold the current directory
nixarchy-devenv list --json --root ~/Source                # environments and warnings
nixarchy-devenv status --json ~/Source/api                 # one project's processes
```

Inside a project, use devenv directly: `devenv shell -- <command>`, `devenv up -d`,
`devenv processes down`, `devenv update`.

- Pass `--allow`, or run `devenv allow`, only when the user asks for automatic
  activation: a `devenv.nix` is code that runs on `cd`.
- Leave removal to the user, in the panel (`x`), unless they ask for it. If
  `nixarchy-devenv remove` refuses, report why; never fall back to `rm -rf`.
- Exit codes: 0 ok, 1 usage, 2 refused, 3 missing dependency, 4 a command it ran failed.

## Layout

| Path | Owns |
| --- | --- |
| `Model.js` | All logic: parsing CLI JSON, rows, validation, and every command's argv. Pure `.pragma library` with no QML, tested under Node. |
| `qmldir` | Declares `DevenvState` a singleton, so the bar and the menu share one instance. |
| `DevenvState.qml` | Data, polling, the operation lock, the stream log, and every `Process`. |
| `DevenvView.qml` | Interaction: modes (list / form / log), cursor, filter, confirmations, keys. Shared by both surfaces. |
| `EnvList.qml`, `CreateForm.qml`, `LogView.qml`, `ShortcutSheet.qml` | Drawing pieces used by the view. |
| `Panel.qml` | The bar widget host: glyph, `KeyboardPanel` popup, and IPC target `nixarchy.devenv.bar`. |
| `Menu.qml` | The full-screen menu host (manifest kind `menu`). |
| `manifest.json` | Plugin id `nixarchy.devenv`, kinds `menu` + `bar-widget`, settings schema. No `keepLoaded`: the view loads on first open. |
| `data/templates.nix` | The template catalogue: `preset` entries (devenv option lines) and `generator` entries (pinned template sources such as cloud-projects-templates, with declared capabilities). Option names are read from devenv's source; see its header. |
| `data/agents/` | The texts `new --agents` writes: `common.md` plus one file per stack (a preset's `agents` field names it), `skill.md` and `mcp.json`. Name only commands the preset provides. |
| `pkgs/cli.sh` | The `nixarchy-devenv` command: `templates`, `init`, `new`, `list`, `status`, `remove`. Everything that reads or changes a project directory is here, and removal's safety checks run here, right before deleting. It moved from nixarchy's `pkgs/dev-init.nix`. |
| `pkgs/cli.nix` | Builds the command: the template index (`share/templates.json`) and one indented `share/presets/<id>.nix` per preset, then `writeShellApplication` over `cli.sh` (shellcheck runs at build). |
| `pkgs/templates-check.nix` | `nix run .#templates-check [id…]`: every template against a real devenv, under `env -i` with a throwaway `HOME`/`XDG_*`, failing if the invoker's allow list changes. |
| `devenv-binds.lua` | The key, loaded from `~/.config/hypr/bindings.lua` with `pcall(require, "hypr.devenv-binds")`. |
| `flake.nix` | The package (an explicit `files` list, copied as real files), the CLI, `homeManagerModules.default` (the name microvm uses), `checks`, and the `templates-check` runner. |
| `share/omarchy-menu.jsonc` | The Omarchy menu row for users who are not on nixarchy. |
| `tests/` | Node tests for `Model.js` (`tests/model/`, on `node:test`), and `tests/cli.sh`, which runs the command against stub `devenv` and `nix` (`tests/stub/`) on a PATH built from symlinked tools, so it can never reach the real ones. |
| `docs/` | The GitHub Pages site (`docs/index.md`, `docs/usage.md`) and `capture.sh`. |
| `intent/`, `spec/`, `plan/` | Design artifacts for each task. See Workflow. |

## Commands

```bash
node --test 'tests/model/*.test.js'           # Model tests
bash tests/cli.sh "$(nix build .#cli --print-out-paths)/bin/nixarchy-devenv"   # CLI tests
nix flake check                                # both, + manifest, entry points, no symlinks, no pacman/yay, no hex colours
nix flake check --all-systems --no-build       # aarch64 evaluates
nix run .#templates-check                      # scaffold every preset with a real devenv and evaluate it (needs network)
nix build                                      # the plugin folder (.#plugin), exactly as nixarchy links it
omarchy plugin validate "$(readlink -f result)"
```

To see the repo the way `omarchy plugin add` would, validate a fresh clone rather than
the working tree. The `result` link that `nix build` leaves behind is a symlink, so
validating `.` fails once you have built:

```bash
d=$(mktemp -d) && git clone -q . "$d/p" && rm -rf "$d/p/.git" && omarchy plugin validate "$d/p"
```

## Verifying live (on a nixarchy desktop)

1. **Install a copy.** A symlinked checkout does not reload on `rescanPlugins`.
   ```bash
   rm -rf ~/.config/omarchy/plugins/nixarchy.devenv
   cp -rL result ~/.config/omarchy/plugins/nixarchy.devenv
   chmod -R u+w ~/.config/omarchy/plugins/nixarchy.devenv
   ```
   The command must be on the **shell's** PATH (read it from
   `/proc/<quickshell pid>/environ`); `~/.local/bin` usually is, so a symlink
   to `nix build .#cli -o <gcroot>` works. Then `omarchy-shell shell
   rescanPlugins` and enable it once: `omarchy plugin enable nixarchy.devenv`.
2. **Restart the shell** with `omarchy-restart-shell`, then wait until
   `omarchy-shell shell ping` answers. A real copy is usually picked up by
   `rescanPlugins` alone, so try that before restarting someone's desktop.

   **"omarchy-shell is not responding" does not mean the shell is down.** While
   it reloads plugins its IPC socket stops answering for a few seconds, and in
   that window `omarchy-shell shell ping`, `omarchy plugin enable` and
   `omarchy plugin disable` all print that, and `omarchy-restart-shell` prints
   "Omarchy shell did not become ready after restart" — with the process alive
   and the bar on screen throughout. Believing it costs the user their session
   for no reason.

   Ask the process, not the socket:
   ```bash
   qs list --all                 # the PID and how long it has been running
   hyprctl layers -j             # omarchy-bar present means the bar is drawn
   ```
   Only if both of those say it is gone has anything actually failed. Wait a few
   seconds and ping again before concluding anything.
3. **Check the log for errors.** Get the instance from `qs list --all`, then run
   `qs log -i <instance>`.
4. **Open each surface:**
   - the menu: `omarchy-shell shell toggle nixarchy.devenv '{}'`, or
     `'{"create":true}'` to open straight into the form;
   - the popup: `omarchy shell nixarchy.devenv.bar open`.
5. **Confirm what is up** with `hyprctl layers -j`. The menu's namespace is
   `nixarchy-devenv-menu`. In a script, read it into a variable and test that;
   `hyprctl layers -j | grep -q` under `pipefail` SIGPIPEs `hyprctl` and reads
   as "closed" while the menu is on screen. That false reading is what #6 was.
6. **Test environments:** create them under a `mktemp -d` root inside an
   existing project root (so no setting changes), name them `t1`, `t2` and so
   on, and remove them from the plugin when done. Never point a removal test
   at a real project.
7. **Drive keys only while nobody else is typing.** The menu takes the
   keyboard exclusively: a person typing elsewhere types into the form. Check
   `hyprctl layers -j` for `nixarchy-devenv-menu` before every `wtype`, and stop
   the moment the screen shows input you did not send.

## Retaking the captures

Real captures only, and never of anything but the plugin, `demo-*` environments
under a throwaway root, and the wallpaper. Follow the procedure in
nixarchy-distrobox's AGENTS.md ("Retaking the captures"), with these changes:

- `docs/capture.sh --setup` creates the `demo-*` projects and adds that root to
  `projectRoots` for the session.
- `--teardown` removes them and restores `shell.json`.
- Check `hyprctl layers -j` for `omarchy-keyboard-panel` or `nixarchy-devenv-menu`
  before every `wtype`.
- `docs/img/` must stay under 8 MB. It ships inside every `omarchy plugin add`
  clone.

## Rules

Each rule records a real failure or a hard constraint. The first group comes from
the sibling plugins (distrobox, microvm, podman):

- **No symlinks anywhere in the repository.** `omarchy plugin add` clones this repo
  *as* the plugin folder, and `omarchy-plugin-validate` refuses any symlink inside
  it. That is why `CLAUDE.md` imports `AGENTS.md` instead of linking to it.
- **No hardcoded colours.** Use `Color.*`, `Style.*` and `Border.*` tokens, so themes
  switch cleanly. `nix flake check` fails on `"#rrggbb"`.
- **No `pacman` or `yay`**, not even in comments. nixarchy fails the rebuild on them.
- **A new runtime file goes in the `files` list in `flake.nix`**, or it is not in
  the package.
- **`gc` is not a legal QML method name**: it is the engine's own garbage
  collector (the plugin failed to load until `runGc`).
- **Run external commands by name from `PATH`.** Never wrap or bundle them. A
  missing command fails silently inside a QML `Process`, so document it as a
  requirement. `devenv` especially: it bundles its own Nix, and a machine that
  never asked for it must not get that closure through this plugin.
- **Argv arrays only, never `sh -c`.** Every command is built in `Model.js` as an
  array, and returns `null` on invalid input. The working directory is set with
  `env -C DIR` in the argv: `omarchy-launch-tui` goes through `setsid`,
  `uwsm-app` and `xdg-terminal-exec`, and nothing promises a cwd survives that.
- **Settings types are what Setup renders:** boolean, enum, integer, path,
  string. There is no list type, so `projectRoots` is a `:`-separated string.
- **Roots are resolved, rows are canonical.** `list` walks roots with `find -H`
  (a symlinked root is followed, nothing below it is) and reports `roots` and
  `rootMap`. Compare canonical with canonical; `rootMap` is for display, and
  for `missingRoots`, which asks only whether a configured root was found.
- **`devenv processes list` prints progress next to the table** when run by a
  program. Only `name status restarts: N` rows are processes, with
  ` ports: name:number, …` after the count when a process has ports; anything
  else is `unknown`, never `running`.
- **One mutation at a time, via the singleton.** Create, update, up/down, gc, allow,
  revoke and delete are refused while another mutation runs, from either surface.
  Listing never locks.
- **Lists read through a QObject `var` property are Qt sequence wrappers, not JS
  arrays.** Check `length`, not `Array.isArray`.
- **The bar widget loads with the shell; the menu loads on its first open.**
  Every `open()` resets the view and then focuses whatever belongs to the *final*
  mode, via `Qt.callLater`. It never touches the stream or the log.
- **Nothing polls while every surface is closed.** The bar's slow poll for the
  glyph is the only exception.
- **Logic goes in `Model.js`, with a Node test.** Keep QML to drawing and wiring.
- **A user-visible change updates `docs/usage.md` and the README in the same PR.**

These rules are specific to devenv:

- **A preset is exactly a set of devenv option lines.** No nixarchy vocabulary, no
  `let`, no imports, and no `packages =`: `devenv init` already writes
  `packages`, and a second one is
  `error: attribute 'packages' already defined`. Take option names from devenv's
  `src/modules`, not from memory. A preset may also carry `yaml` (plain
  `devenv.yaml` keys, appended to devenv init's file, never overwriting it, and
  refused rather than duplicating a top-level key), `systems`, and `agents` (separate
  files, never lines in `devenv.nix`). A preset with
  `yaml` must say `devenv.yaml` in its note, or the catalogue does not build.
  `templates-check` must pass for every preset before release. It is not pure, so `nix flake check` cannot run it for you.
- **The plugin never evaluates Nix to draw.** Templates come from the JSON index
  built into the package. The environment list comes from `nixarchy-devenv list
  --json`. That command scans the configured roots without following symlinks,
  and uses devenv's `allowed` file only as a hint. Entries whose directory is
  gone are hidden, never removed from devenv's database. A state we cannot
  verify (template origin, process state) is shown as "custom" or "unknown",
  never guessed.
- **Consent stays with the user.** `devenv allow` runs only from the create form's
  "Allow automatic activation" toggle or the explicit allow action. Never pre-seed
  it, never allow a directory as a side effect, and never re-run allow over an
  existing allow: that can reset saved profile choices.
- **Removal is tiered, and bounded where it executes.**
  - Revoke is the ordinary action.
  - "Remove devenv files" deletes `devenv.nix`, `devenv.yaml` and
    `devenv.lock`, plus `.devenv/` **except `.devenv/state`** (databases live
    there).
  - Destroying state, or the folder, is a separate action with its own
    confirmation that names the full path.
  - The CLI, not `Model.js`, performs the authoritative checks just before it
    deletes: canonical path, no symlink escape, not `$HOME`, not `/`, not a
    project root or an ancestor of one, still the same directory that was
    listed (device **and inode**, passed as `--ident DEV:INO` -- a device
    number alone names the filesystem, not the directory), and no processes
    running or in an unknown state.
  - Those checks live in `verify_target` and run **twice**: once when the
    command starts, and again as the last statement before the delete. The
    status call and `devenv revoke` in between take seconds, and that is the
    window. Nothing may be inserted between the second call and the `rm`.
  - `remove` requires at least one `--root`, refuses an empty one, and refuses
    a root it cannot resolve. `Model.js` never builds a removal argv with no
    roots: the guard is the CLI's, and it must not be called disarmed.
  - `.envrc` is never removed: this tool writes none, so none can be ours.
  - Every refusal has a filesystem test, and `Model.js` pre-checks have Node
    tests.
- **Agent files only go into a directory `new` has just made.** `init` refuses
  `--agents`, so there is nothing to overwrite and no symlink to follow. Keep it that
  way, or give `init` its own guards and tests first.
- **Create needs an absent destination.** The GUI creates a new directory and
  refuses one that exists. The CLI's current-directory `init` keeps
  `nixarchy dev init`'s contract: it refuses an existing `devenv.nix` and prints
  the preset lines for pasting by hand.
- **Process runs never hold the mutation lock.** `up` is `devenv up --detach`, and
  the lock covers only its startup. Stop is always available.
- **`templates-check` is hermetic.** It isolates `HOME`, `XDG_*` and `DEVENV_*`, and
  asserts the invoking user's `allowed` file is unchanged. The runner it replaces
  in nixarchy isolated only `HOME` and filled the real allow list.
- **Catalogue entries declare capabilities.** A `generator` entry (such as
  cloud-projects-templates) states which form toggles it honours, and it is
  pinned to a revision.
- **Form fields are allowlisted.** Project names and parent paths are validated in
  `Model.validateForm`. Any new field needs its own rule and a hostile-input test
  row.

## Workflow

Any task that is tracked as an issue, or that touches more than one file, starts
with an approved plan. Its files are named with the slug
`YYYY-MM-DD-<issue>-<slug>`. Typos, lock bumps and one-line config changes are
exempt.

**Routine work** takes one file and one approval:

1. `plan/<slug>.md`, committed as `status: draft`: why, the outcome, the design,
   the steps with their checks, and the rollback. Stop for the owner's review.
2. Implement only once the plan is `status: approved`.

**Heavy work** takes three files, each approved before the next is written. Work is
heavy when any step touches security, secrets, money, a migration, concurrency or
deployment, or when no reliable check covers something that must not break. Here
that includes the removal checks and the consent rules.

1. `intent/<slug>.md` (why), committed as `status: draft`. Stop.
2. `spec/<slug>.md` (what). Stop.
3. `plan/<slug>.md` (how, self-contained). Stop.
4. Implement only once the plan is `status: approved`.

For both:

- Never approve an artifact yourself.
- Record each approval as its own commit, for example
  `docs(plan): approve <slug> (#N)`.
- Make one commit per plan step, and cite the step.
- If the work deviates from the plan, update `plan/` in the same commit as the
  code.
- The PR links the task's artifacts and closes the issue, or only refers to it when
  an outcome can be checked only after the merge. Review compares the diff to
  `plan/`.

Branches are named `feat|fix|docs/<issue>-<slug>`. Commit subjects use Conventional
Commits (`feat:`, `fix:`, `docs:`, `build:`, `ci:`, `refactor:`), each with the
issue number.

## Known follow-ups

- None.

Prune this list when an item lands. Items stayed here after shipping before, and a
roadmap nobody prunes starts describing the past.
