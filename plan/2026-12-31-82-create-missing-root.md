---
status: approved
issue: 82
tiers:
  1: "light — one flag in cli.sh, with new CLI tests"
  2: "light — one argument in Model.js and its caller, with new Node tests"
  3: "light — documentation text, with an existing flake check"
reviewers:
  - codex (diff)   # agent-team default for the finished diff; no plan review, every step is light with a check
files:
  - plan/2026-12-31-82-create-missing-root.md
  - pkgs/cli.sh
  - tests/cli.sh
  - Model.js
  - CreateForm.qml
  - tests/model/form.test.js
  - docs/usage.md
  - AGENTS.md
dependencies: []
---

# Plan: create the project root when it is missing

## Why

The create form fills in the first project root, `~/Source` by default. On a machine
without that folder, `new` refuses with "does not exist", so a new user's first project
fails.

## Proposed outcome

- **O1.** Creating a project in a configured root that does not exist makes the root, then the project.
- **O2.** Any other missing parent is still refused, from the panel and from the command.

## Design

`new` gets `--make-parent`: a missing parent is created with `mkdir -p`, after every
other check has passed. Without the flag nothing changes. `Model.validateForm` takes the
roots and adds the flag only when the form's folder is one of them.

Rejected: always creating the parent (a typo would make a stray folder outside every
root, and the project would not be listed), and suggesting another folder (a fresh
machine may have none of the roots).

Risk: a failed create leaves an empty root behind. It is a folder the user configured,
so it stays.

## Done when

| Outcome | Proven by | When |
|---|---|---|
| O1 a missing configured root is created | `tests/cli.sh` and `tests/model/form.test.js` | pre-merge |
| O2 other missing parents are refused | the same two | pre-merge |

## Steps

1. `pkgs/cli.sh` `cmd_new` and the help line: `--make-parent` → verify by `tests/cli.sh`
   Deps: none
   Traps: nothing may be created when a later check refuses
2. `Model.js` `validateForm(form, templates, home, roots)`, and `CreateForm.qml` passes `roots` → verify by `node --test 'tests/model/*.test.js'`
   Deps: 1
   Traps: roots are Qt sequence wrappers, so check `length`
3. `docs/usage.md`: say that the panel creates a missing project folder → verify by `nix flake check`
   Deps: 1, 2

## Tests

`bash tests/cli.sh …`, `node --test 'tests/model/*.test.js'`, `nix flake check`.

## Rollback

Revert the merge commit.

## Deviations

- Step 2: the panel sends `--make-parent` only for a configured root that the last listing
  did not find (`Model.missingRoots`), not for every configured root. Otherwise a new panel
  with an older command would fail on every create. This also changes `DevenvView.qml`,
  which passes the list to the form and is not in `files:`.
- Step 1: a failed create also removes the parent directories it made, if they are empty.
  The plan said an empty root would stay.
- Step 3: also a line in `README.md`, which `files:` missed, as AGENTS.md asks for a
  user-visible change.

## Evidence

- 1 red: `bash tests/cli.sh …` → `FAIL: new --make-parent: exit 1, wanted 0`
- 1: `nix flake check -L` → `cli: 130 passed, 0 failed`
- 2 red: `node --test tests/model/form.test.js` → `fail 1`
- 2: `nix flake check -L` → `pass 81`, `fail 0`
- 3: `nix flake check` → exit 0
- O1: the real panel in a nixarchy VM without `~/Source`: `c`, `demo-first`, `enter` → exit 0, `~/Source/demo-first/devenv.nix` exists
- O2: `tests/cli.sh` "new under missing parent" → exit 2, nothing created

## Review triage

- codex-diff r1: 3 findings
- codex-diff r1 F1 a root removed after the last listing is refused, and before the first listing every root counts as missing => rejected: the listing is refreshed while the panel is open, the refusal is clear and creates nothing, and sending the flag always would break every create with an older command
- codex-diff r1 F2 a refused argument leaves the new parent behind => fixed (pkgs/cli.sh)
- codex-diff r1 F3 the README does not mention it => fixed (README.md)
