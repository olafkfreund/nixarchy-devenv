---
status: draft
issue: 72
tiers:
  1: "light — one option default in nixarchy, covered by its CI"
  2: "light — deletes one file and two references, covered by nix flake check and templates-check"
reviewers:
  - codex (diff)   # fresh read; the manager (Claude Code) implements both steps
files:
  - pkgs/devenv.nix
  - flake.nix
  - AGENTS.md
  - plan/2026-12-30-72-remove-devenv-repair.md
dependencies: []
---

# Plan: remove the devenv 2.4.0 repair

Two PRs, in this order: one in nixarchy, then one here. The manager does both steps.

## Why

`pkgs/devenv.nix` repairs nixpkgs' `devenv` 2.4.0, which does not compile, or hangs on its
first download. It acts on 2.4.0 only. nixpkgs now has 2.5.0, ready-built, so the
repair becomes dead code as soon as nixarchy's nixpkgs has it.

## Proposed outcome

- **O1.** nixarchy's default `devenv` is nixpkgs' own.
- **O2.** This repository has no `devenv` repair and no `lib.devenv` output.
- **O3.** Every template still passes with nixpkgs' own `devenv`.

## Design

**Start condition:** nixarchy's `main` pins a nixpkgs with `devenv` 2.5.0 or later. Its
nightly update should bring that. Until then nothing here is implemented.

**Order:** nixarchy uses `lib.devenv` as an option default. Removing the output first would
break nixarchy's next update of its `nixarchy-devenv` input.

**Rejected:**

- Leaving the repair in place: it does nothing on 2.5.0, but it stays code to maintain.
- Keeping `lib.devenv` as an alias for `pkgs.devenv`: nothing else we know of uses it.

**Risks:**

- Someone whose own nixpkgs still has `devenv` 2.4.0 loses the repair when they take the new
  nixarchy. The owner's `~/.config/nixos` was one such case on 30 December (nixpkgs
  `c4761e97`), so it needs its nixpkgs updated before, or together with, nixarchy.
- Another flake could use `lib.devenv`. We know of none.

This repository's own nixpkgs has `devenv` 2.3.1, which never needed the repair, so
`flake.lock` stays as it is. The plugin and the CLI do not change, so there is no release.

## Done when

| Outcome | Proven by | When |
|---|---|---|
| O1 nixarchy's default `devenv` is nixpkgs' own | nixarchy's CI on the PR of step 1 | pre-merge |
| O2 no repair and no `lib.devenv` here | the search in step 2 finds nothing | pre-merge |
| O3 every template passes | `templates-check` against nixarchy's nixpkgs | pre-merge |

## Steps

1. nixarchy, `modules/services/devenv.nix`, the `package` option: `default = pkgs.devenv;`, and
   delete the two-line comment about the repair → verify that the option's `drvPath` is the
   same before and after, and that nixarchy's CI passes.
   Deps: the start condition.
   Traps: the session that owns nixarchy's update PRs is told first; that repository's own
   rules apply.
   Skills: none
2. Here: delete `pkgs/devenv.nix`; in `flake.nix` delete the `lib.devenv` output with its
   comment, and the `devenv = self.lib.devenv pkgs;` argument (`callPackage` then passes
   nixpkgs' own); in `AGENTS.md` delete the follow-up for #72 → verify with the commands
   under Tests.
   Deps: 1, merged.
   Traps: `templates-check` uses up GitHub's anonymous limit of 60 calls an hour;
   `nixos-config` then fails with HTTP 403 and is run again alone.
   Skills: none

## Tests

`REV` is the nixpkgs commit nixarchy's `main` pins at that time.

```bash
grep -rn 'pkgs/devenv.nix\|lib\.devenv' flake.nix pkgs AGENTS.md README.md docs   # nothing
nix flake check
nix flake check --all-systems --no-build
nix run .#templates-check --override-input nixpkgs github:NixOS/nixpkgs/$REV --no-write-lock-file
```

## Rollback

Revert the PR here first, then the one in nixarchy.

## Deviations

None yet.

## Evidence

None yet.

## Review triage

None yet.
