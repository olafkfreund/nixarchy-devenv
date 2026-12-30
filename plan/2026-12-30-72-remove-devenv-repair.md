---
status: approved
issue: 72
tiers:
  1: "light — one option default in nixarchy, covered by its CI"
  2: "light — deletes one overlay line and one outdated pin in nixos_config, covered by a build"
  3: "light — deletes one file and two references, covered by nix flake check and templates-check"
reviewers:
  - codex (diff)   # fresh read; the manager (Claude Code) implements every step
files:
  - pkgs/devenv.nix
  - flake.nix
  - AGENTS.md
  - plan/2026-12-30-72-remove-devenv-repair.md
dependencies: []
---

# Plan: remove the devenv 2.4.0 repair

Three PRs, in this order: nixarchy, the owner's `nixos_config`, then here. The manager does
every step.

## Why

`pkgs/devenv.nix` repairs nixpkgs' `devenv` 2.4.0, which does not compile, or hangs on its
first download. It acts on 2.4.0 only. nixpkgs now has 2.5.0, ready-built, so the
repair becomes dead code as soon as nixarchy's nixpkgs has it.

## Proposed outcome

- **O1.** nixarchy and `nixos_config` use nixpkgs' own `devenv`.
- **O2.** This repository has no `devenv` repair and no `lib.devenv` output.
- **O3.** Every template still passes with nixpkgs' own `devenv`.

## Design

**Start condition:** nixarchy's `main` pins a nixpkgs with `devenv` 2.5.0 or later. Its
daily update should bring that. Step 2 also needs `nixos_config` on such a nixpkgs.
Until then nothing here is implemented.

**Order:** `lib.devenv` has two users, and removing it first would break their next update
of this input:

- nixarchy, `modules/services/devenv.nix`: the default of the `package` option;
- `nixos_config`, `overlays/default.nix`: an overlay that replaces `devenv`.

**Rejected:**

- Leaving the repair in place: it does nothing on 2.5.0, but it stays code to maintain.
- Keeping `lib.devenv` as an alias for `pkgs.devenv`: both known users move off it.

**Risks:**

- Someone whose own nixpkgs still has `devenv` 2.4.0 loses the repair when they take the new
  nixarchy. `nixos_config` was still on such a nixpkgs on 30 December (`c4761e97`); its own
  overlay covers it until step 2.
- Another flake could use `lib.devenv`. A GitHub code search found only the two above.

This repository's own nixpkgs has `devenv` 2.3.1, which never needed the repair, so
`flake.lock` stays as it is. The plugin and the CLI do not change, so there is no release.

## Done when

| Outcome | Proven by | When |
|---|---|---|
| O1 nixarchy and `nixos_config` use nixpkgs' own `devenv` | the checks of steps 1 and 2 | pre-merge |
| O2 no repair and no `lib.devenv` here | the search in step 3 finds nothing | pre-merge |
| O3 every template passes | `templates-check` against nixarchy's nixpkgs | pre-merge |

## Steps

1. nixarchy, `modules/services/devenv.nix`, the `package` option: `default = pkgs.devenv;`, and
   delete the two-line comment about the repair → verify that the option's `drvPath` is the
   same before and after, and that nixarchy's CI passes, with its coexistence `devenv`
   fixture (a user's own wrapper) among the checks.
   Deps: the start condition.
   Traps: the session that owns nixarchy's update PRs is told first; that repository's own
   rules apply.
   Skills: none
2. `nixos_config`: delete the `devenv` overlay in `overlays/default.nix` with its comment, and
   in `flake.nix` the `nixarchy-devenv` pin (`17124b5d`, two lines). The pin's own comment
   says to remove it once nixarchy pins that commit or later, which it now does; until then
   the pin keeps v1.2.0 of the plugin off these machines → verify that `devenv`'s `drvPath`
   is the same before and after, and that p620's system builds.
   Deps: 1 merged, and nixpkgs there on `devenv` 2.5.0.
   Traps: that repository's own workflow applies. No deploy is part of this plan; p510
   needs the owner's OK before any build or deploy.
   Skills: none
3. Here: delete `pkgs/devenv.nix`; in `flake.nix` delete the `lib.devenv` output with its
   comment, and the `devenv = self.lib.devenv pkgs;` argument (`callPackage` then passes
   nixpkgs' own); in `AGENTS.md` delete the follow-up for #72 → verify with the commands
   under Tests.
   Deps: 1 and 2, merged.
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

Revert the PR here first, then the ones in `nixos_config` and nixarchy.

## Deviations

- Step 1 also undid what #2447 had added to reach the repair: the import with `inputs` in
  `modules/services/default.nix` and the `_file` line.
- Step 2: `nixos_config` follows nixarchy's `edge`, not `main`. Removing the pin therefore does
  not bring a newer plugin by itself; that comes when `edge` takes it from `main`.

## Evidence

- 1: `nix eval …services.devenv.package.default.drvPath` on nixarchy's reference system → the same before and after; merged as olafkfreund/nixarchy#2466
- 2: `cmp` of the derivations of p620, razer and p510 before and after → only the `nixos-version` label and what refers to it differ, `devenv` is the same; merged as olafkfreund/nixos_config#4006
- 3: `nix flake check` and `nix flake check --all-systems --no-build` → exit 0
- O1: steps 1 and 2 above → both use nixpkgs' own `devenv`
- O2: `grep -rn 'pkgs/devenv.nix\|lib\.devenv' flake.nix pkgs AGENTS.md README.md docs` → nothing found
- O3: `nix run .#templates-check` with nixpkgs 0a961f2b (nixarchy's main) → all 27 templates scaffold and evaluate, allow list unchanged

## Review triage

- codex-diff r1: 0 findings
