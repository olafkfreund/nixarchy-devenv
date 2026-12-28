# Working in this project

The development environment is defined by [devenv](https://devenv.sh/) in
`devenv.nix`. Every tool comes from there, not from the machine.

## Rules

- Run commands inside the environment: `devenv shell -- <command>`. A tool that is
  "not found" outside it is not missing.
- To add a tool, change `devenv.nix`. Do not install anything globally.
- Commit `devenv.nix`, `devenv.yaml` and `devenv.lock` together.
- Never run `devenv allow`. Whether this directory activates by itself is the
  user's decision.
- Never write a secret in plain text, in a file or on a command line. Secrets live
  encrypted in `secrets/`. `secret-list` shows their names, and
  `secret-run --only NAME -- <command>` runs a command with them. Ask the user to add
  one with `secret-add NAME`.

The `devenv` MCP server in `.mcp.json` searches packages and options, and lists,
starts and stops this project's processes. The `devenv` skill in `.claude/skills/`
shows how to change the environment.
