---
status: approved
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
  - AGENTS.md
  - plan/2026-12-30-76-ollama-service.md
dependencies: []
---

# Plan: Ollama as a service, and status for processes with ports

One branch, one PR, one commit per step. The manager does every step. The PR closes
#75 and refers to #76, which closes after the release.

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

**Routine or heavy: the owner decides.** `remove` reads this status before it deletes, and
`AGENTS.md` counts the removal checks as heavy work. This plan treats the change as routine:
it can only turn "unknown" into "running", `remove` refuses both, and `remove` itself does not
change. A new test holds that. The plan review disagreed and asked for the heavy workflow
(intent, spec and plan, each approved). Approving this plan accepts the routine path.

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
| O1 a process with ports reads as running and can be stopped | new CLI tests, and a real `devenv` with Ollama: up, status, down, status; `remove` still refuses it | pre-merge |
| O2 other forms stay unknown | the existing malformed test plus two new ones | pre-merge |
| O3 a new Local AI project runs its own Ollama | `templates-check local-ai`, and the real run described in step 2 | pre-merge |
| O4 v1.3.0 is published | the release page | post-merge |

## Steps

1. `pkgs/cli.sh`, `cmd_status`: accept the optional `ports:` part and update the comment.
   `tests/stub/devenv` and `tests/cli.sh`: one port, two ports, and two malformed lines (a port
   without a number, and text after the count); and `remove` on a project with a port row exits 2
   and leaves the folder intact. `AGENTS.md`: the rule about process rows names the optional
   ports → verify that the new port tests fail with the old pattern and pass with the new one.
   Deps: none
   Traps: anything unrecognised must read as "unknown", never "running".
   Skills: none
2. `data/templates.nix`, `local-ai`: the service in, `pkgs.ollama` out, the note rewritten.
   `tests/cli.sh` and `pkgs/templates-check.nix`: the package lists they expect.
   `docs/usage.md` and `README.md`: the Local AI paragraphs. `tests/cli.sh` also checks that
   the created `devenv.nix` has `services.ollama.enable = true;` → verify with `templates-check`,
   and with a real run beside the system's Ollama: `OLLAMA_HOST` in the project's shell names
   another port than the system's; that port answers `/api/version`; after <kbd>s</kbd>'s stop
   command it no longer answers, and the system's still does.
   Deps: 1
   Traps: a preset holds only devenv option lines, and never `packages =`.
   Skills: none
3. `manifest.json`: version 1.3.0 → verify with
   `jq -e '.version == "1.3.0"' manifest.json` and `nix flake check`.
   Deps: 1, 2
   Traps: none
   Skills: none

## Post-merge

1. Tag and publish v1.3.0 on the merge commit, then close #76.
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

- 1 red: `nix build .#checks.x86_64-linux.cli` with the old pattern → exit 1, `FAIL: status: a process with ports is running`
- 1: `nix build .#checks.x86_64-linux.cli` → `cli: 123 passed, 0 failed`
- 2: `nix build .#checks.x86_64-linux.cli` → `cli: 123 passed, 0 failed`
- 2: `nix run .#templates-check local-ai` → passes with this repository's nixpkgs, and with nixpkgs 0a961f2b (devenv 2.5.0)
- 3: `jq -e '.version == "1.3.0"' manifest.json` → true
- O1: `nixarchy-devenv status --json` with real devenv 2.4.0 and 2.5.0 running Ollama → "running" while up, "stopped" after `devenv processes down`; `remove` refused while up and left `devenv.nix`
- O2: `nix build .#checks.x86_64-linux.cli` → the malformed, badports, nocomma, dangling and trailing rows read "unknown" (`cli: 125 passed, 0 failed`)
- O3: a new `local-ai` project with devenv 2.5.0 beside the system's Ollama 0.40.26 on 11434 → `devenv up -d`: the project's shell names 127.0.0.1:11435, which answers 0.40.21; after `devenv processes down` it does not answer and the system's still does

## Review triage

- codex-plan r1: 5 findings
- codex-plan r1 F1 [blocker] step 1 feeds the removal check, so it needs the heavy workflow => rejected: it can only turn "unknown" into "running", and removal refuses both; the test it asked for is in step 1, and the owner decides with the approval
- codex-plan r1 F2 the process-row rule in AGENTS.md is not updated => fixed (plan/2026-12-30-76-ollama-service.md)
- codex-plan r1 F3 the O3 check can pass against the system's Ollama => fixed (plan/2026-12-30-76-ollama-service.md)
- codex-plan r1 F4 nix flake check does not prove the version => fixed (plan/2026-12-30-76-ollama-service.md)
- codex-plan r1 F5 closing #76 at merge comes before the release => fixed (plan/2026-12-30-76-ollama-service.md)
- codex-diff r1: 1 finding
- codex-diff r1 F1 the pattern accepts ports without commas and a trailing comma => fixed (pkgs/cli.sh)
