---
status: approved
issue: 80
tiers:
  1: "light — documentation script, one new demo project, checked by running it"
  2: "light — captures only, checked by eye and by size"
  3: "light — documentation text, with an existing flake check"
  4: "light — one manual page in nixarchy, checked by its CI"
reviewers:
  - codex (diff)   # agent-team default for the finished diff; no plan review, every step is light with a check
files:
  - plan/2026-12-30-80-showcase-refresh.md
  - docs/capture.sh
  - docs/img/*
  - docs/index.md
  - docs/usage.md
  - README.md
dependencies: []
---

# Plan: refresh the showcase and announce v1.2–1.3

## Why

The site's captures are from 28 September. They miss **Add agent files** (v1.2.0), and the
home page says "seventeen stacks", leaves C++ out, and does not mention agent files, the
Local AI template's Ollama, or stopping a process that uses a port (v1.3.0). nixarchy's
manual misses them too, and nobody has been told.

## Proposed outcome

- **O1.** The home page shows and describes agent files, Ollama in Local AI, and starting and stopping a process that uses a port.
- **O2.** Its captures come from v1.3.0 and show only `demo-*` projects.
- **O3.** nixarchy's manual names the same three features.
- **O4.** One post in nixarchy's discussions carries the news, with screenshots that load.

## Design

- Retake `menu.png`, `form.png`, `providers.png`, `remove.png` and `rec-create`. Add
  `agents.png` (the form with the switch on) and `running.png` (a demo project whose process
  has a port, read as running).
- Keep the bound-environment captures: that feature has not changed.
- Real captures only, by AGENTS.md's procedure. The menu takes the keyboard, so **the owner
  must leave p620's keyboard alone for about ten minutes** and says when.
- The running demo is a small web server on a port. No Ollama capture: it would need a large
  download to show nothing different on screen.
- No version bump: the plugin and the command do not change.
- Rejected: posting before olafkfreund/nixarchy#2477 merges. Readers would not have the features.

**Risks:** a capture could show private project names. `capture.sh` points the list at the
demo root only, and every picture is looked at before it is committed. If `--teardown` is
missed, `shell.json` keeps the demo root; step 2 checks it.

## Done when

| Outcome | Proven by | When |
|---|---|---|
| O1 the home page covers the three features | reading the built page | pre-merge |
| O2 captures are v1.3.0 and show only demo projects | looking at every file, and `du` under 8 MB | pre-merge |
| O3 nixarchy's manual names them | its pull request is merged | post-merge |
| O4 the post is up and its pictures load | opening the post | post-merge |

## Steps

1. `docs/capture.sh`: `demo-svc` runs a web server on a declared port instead of `sleep`, and `demo-api` is made with `--agents` → verify by `--setup`, `devenv up -d`, `nixarchy-devenv status --json` reading `running`, then `--teardown`
   Deps: none
   Traps: the port must be free; teardown must stop the process
   Skills: none
2. `docs/img/`: take the captures named under Design → verify by looking at each one, `du -sh docs/img` under 8 MB, and `shell.json` identical to before
   Deps: 1, and the owner's go-ahead for the keyboard
   Traps: check `hyprctl layers -j` before every `wtype`; stop if input appears that was not sent
   Skills: none
3. `docs/index.md`, and `docs/usage.md` and `README.md` where they disagree: the three features, the new pictures, the template count and C++ → verify by `nix flake check` and reading the page
   Deps: 2
   Traps: no symlinks, no hex colours
   Skills: none
4. nixarchy, its own pull request: the "Dev environments" section of `docs/manual/plugins.md` names the three features → verify by that repository's CI
   Deps: 3
   Traps: work in a worktree under `/mnt/data/vmtest/`
   Skills: none

## Post-merge

1. Check that the site shows the new pictures.
2. When olafkfreund/nixarchy#2477 and step 4 are merged, post the text below in
   olafkfreund/nixarchy, category **Announcements**. Approving this plan approves this text.
   The pictures are linked at the merge commit, so they do not change later.

> **Dev environments: projects that brief your coding agent, and a local AI that starts with one key**
>
> The **Dev environments** panel (`Super+Alt+E`) lists every devenv project you have. Here is what is new since v1.1.
>
> **Start a project your coding agent understands**
> Turn on **Add agent files** in the create form. The new project gets an `AGENTS.md`, a `CLAUDE.md`, a devenv skill, and an `.mcp.json` for devenv's own MCP server. It works with React, Node.js, TypeScript, Frontend web, Backend web, Python, Go and Rust, and it is off unless you ask.
> *(picture: agents.png)*
>
> **Local AI runs its own Ollama**
> Press `s` in a new Local AI project to start or stop its Ollama. It takes the next free port beside a system-wide Ollama and keeps its models in the project. It downloads no model by itself.
>
> **Stop works for processes that use a port**
> Their state used to read "unknown", so `s` started them again. Now it stops them.
> *(picture: running.png)*
>
> **Try it:** press `Super+Alt+E`, then `c`. Or in a terminal:
> `nixarchy-devenv new --agents --parent ~/Source --name web react`
>
> The update is on nixarchy's `main` now and reaches you with the next release you update to. Existing projects are not changed. To add Ollama to one, put `services.ollama.enable = true;` in its `devenv.nix`.
>
> Guide and pictures: https://olafkfreund.github.io/nixarchy-devenv/ · Which template is missing? Tell us below.

## Tests

- `nix flake check` → all checks passed
- `docs/capture.sh --setup` then `--teardown` → no `devenv-demo.*` left in `~/Projects`, `shell.json` unchanged

## Rollback

Revert the pull requests. The post can be edited or deleted, but people may already have been notified.

## Deviations

- Step 2: the list is filtered on `demo` in every capture. A project outside the demo root that devenv
  has allowed is listed whatever the roots are, and the allow list was not to be touched. The
  environment counts in the captures include that hidden project.
- Step 2: the recording ends when the new project is listed. The old one went on into `devenv shell`.
- Step 3: `docs/usage.md` and `README.md` already describe the three features, so they do not change.
- Post: "lists every devenv project you have" becomes "lists the devenv projects in your source folders,
  and any you allowed elsewhere" (codex-diff r1 F1). The rest of the approved text is unchanged.

## Evidence

- 1: 2ef6da0
- 1: `nixarchy-devenv status --json …/demo-svc` with a server on port 8080 → `"state": "running"`; after `--teardown` no `devenv-demo.*` is left and `shell.json` is identical
- 2: af3de10
- 2: `du -sh docs/img` → 2.1M; every still and a frame sheet of the recording looked at
- 2: <kbd>s</kbd> pressed in the live menu on that server → HTTP 200 before, no answer 1 s after, and the row reads "no processes running"
- 3: 7537ee8
- 3: 1f15520
- O1: docs/index.md
- O2: docs/img/agents.png
- 3: `nix flake check` → all checks passed
- 4: olafkfreund/nixarchy#2478

## Review triage

- codex-diff r1: 1 finding
- codex-diff r1 F1 "every devenv project you have" is not true: only projects under the roots, three levels deep, and allowed ones => fixed (1f15520)
