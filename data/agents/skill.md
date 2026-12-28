---
name: devenv
description: Change this project's development environment. Use when a tool, language, script, service or background process has to be added, removed or configured in devenv.nix.
---

# Changing the devenv environment

1. Look the name up; do not guess it. With the `devenv` MCP server, use
   `search_packages` and `search_options`. Without it, run `devenv search <name>`.
2. Edit `devenv.nix`. Extend the attributes that are there: a second `packages =` is
   an error.
3. Check that it evaluates with `devenv info`, then try it with
   `devenv shell -- <command>`.

| To add | In `devenv.nix` |
| --- | --- |
| A tool | an entry in the `packages` list, such as `pkgs.jq` |
| A project command | `scripts.<name>.exec = "…";` |
| A background process | `processes.<name>.exec = "…";` |
| A database or another service | `services.<name>.enable = true;` |
| A language | `languages.<name>.enable = true;` |

Start the processes with `devenv up --detach` and stop them with
`devenv processes down`.

`devenv.yaml` holds the inputs. After changing it, run `devenv update` and commit
`devenv.lock`. Do not run `devenv allow`: that is the user's decision.
