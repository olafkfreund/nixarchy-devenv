---
status: draft
issue: 76
tiers:
  1: "standard — one parsing pattern in the CLI, with new tests against the stub"
  2: "light — one template, its two test expectations and its docs, covered by templates-check"
  3: "light — one version field, covered by the manifest check"
reviewers:
  - codex (plan)   # not every step is light
  - codex (diff)   # fresh read; the manager (Claude Code) implements every step
files:
  - pkgs/cli.sh
  - tests/cli.sh
  - tests/stub/devenv
  - data/templates.nix
  - pkgs/templates-check.nix
  - docs/usage.md
  - README.md
  - manifest.json
  - plan/2026-12-30-76-ollama-service.md
dependencies: []
---

# Plan: Ollama as a service, and status for processes with ports

One branch, one PR, one commit per step. The manager does every step. Closes #75 and #76.

## Why

- **#75, a bug today.** `devenv processes list` adds the ports to a process line, for example
  `ollama   ready restarts: 0 ports: http:11435`. `cmd_status` accepts only lines that end after
  `restarts: N`, so it reports "unknown". <kbd>s</kbd> then runs `devenv up` again and never
  stops the process. Seen with devenv 2.4.0 and 2.5.0; the source of 2.3.1 prints the same.
- **#76.** The Local AI template installs Ollama but does not run it. devenv now has
  `services.ollama`, so <kbd>s</kbd> could start and stop it. That needs #75 fixed first.

## Proposed outcome

- **O1.** A running process with ports reads as "running", and <kbd>s</kbd> stops it.
- **O2.** A line in any other form still reads as "unknown".
- **O3.** A new Local AI project runs its own Ollama with <kbd>s</kbd>, also beside a
  system-wide Ollama.
- **O4.** v1.3.0 is published with both.

## Design

**Status (#75).** The pattern accepts an optional `ports:` part, in the only form devenv
prints: `ports: name:number`, with more separated by commas. The rest stays strict.
Removal is not weakened: it is refused both for "running" and for "unknown", and its code
does not change. That is why this is routine work and not heavy.

**Template (#76).** `local-ai` gets `services.ollama.enable = true;` and loses `pkgs.ollama`
from its packages, because the service adds it. It names no model, so creating or starting a
project downloads none.

Tried beside this machine's system-wide Ollama on port 11434:

- running: the project's server took port 11435, and the project's shell used it;
- stopped: the project's shell used the system-wide Ollama, as today.

This changes a choice made in #53, where the template started no service on purpose. It
still starts none by itself: only <kbd>s</kbd> or `devenv up` does.

**The docs say:** how to start it and pull a model; that models are stored per project in
`.devenv/state`, which "Remove devenv files" keeps; how to share a model folder
(`services.ollama.modelsDir`); and how to choose a GPU build (`services.ollama.package`).

**Rejected:**

- A separate Ollama template: it would repeat Local AI, and nothing is lost by changing it.
- Listing a model to download: several gigabytes nobody asked for.
- Showing ports in the panel: useful, but not asked for.

**Risks:**

- An existing project whose lock has older devenv modules has no `services.ollama`. Only new
  projects get this template, and they lock the current modules.
- Models use disk space per project. The docs say so.

## Done when

| Outcome | Proven by | When |
|---|---|---|
| O1 a process with ports reads as running and can be stopped | new CLI tests, and a real `devenv` with Ollama: up, status, down, status | pre-merge |
| O2 other forms stay unknown | the existing malformed test plus two new ones | pre-merge |
| O3 a new Local AI project runs its own Ollama | `templates-check local-ai`, and a real run beside the system's Ollama | pre-merge |
| O4 v1.3.0 is published | the release page | post-merge |

## Steps

1. `pkgs/cli.sh`, `cmd_status`: accept the optional `ports:` part and update the comment.
   `tests/stub/devenv` and `tests/cli.sh`: one port, two ports, and two malformed lines (a port
   without a number, and text after the count) → verify that the new port tests fail with the
   old pattern and pass with the new one.
   Deps: none
   Traps: anything unrecognised must read as "unknown", never "running".
   Skills: none
2. `data/templates.nix`, `local-ai`: the service in, `pkgs.ollama` out, the note rewritten.
   `tests/cli.sh` and `pkgs/templates-check.nix`: the package lists they expect.
   `docs/usage.md` and `README.md`: the Local AI paragraphs → verify with `templates-check`
   and the real run of O3.
   Deps: 1
   Traps: a preset holds only devenv option lines, and never `packages =`.
   Skills: none
3. `manifest.json`: version 1.3.0 → verify with `nix flake check`.
   Deps: 1, 2
   Traps: none
   Skills: none

## Post-merge

1. Tag and publish v1.3.0 on the merge commit.
2. nixarchy pins this repository by commit, so it gets this when its pin moves. The owner's
   `nixos_config` also has its own pin, which step 2 of the plan for #72 removes.

## Tests

```bash
nix flake check
nix flake check --all-systems --no-build
nix run .#templates-check
```

The full `templates-check` run uses up most of GitHub's anonymous limit of 60 calls an hour.
If `nixos-config` fails with HTTP 403, run it again alone after the reset.

## Rollback

Revert the PR. Projects made from the new template keep working, because their `devenv.nix`
is their own.

## Deviations

None yet.

## Evidence

None yet.

## Review triage

None yet.
