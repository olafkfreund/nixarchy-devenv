
## Python

- Python and uv come from `devenv.nix`, which also creates and enters a virtualenv.
- With a `pyproject.toml`: add a dependency with `devenv shell -- uv add <package>`,
  and commit `uv.lock`. Without one: `devenv shell -- uv pip install <package>`.
- Run code with `devenv shell -- python <file>`, and the tests with
  `devenv shell -- python -m pytest` once pytest is a dependency.
