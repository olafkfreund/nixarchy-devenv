
## Rust

- cargo, rustc, clippy and rust-analyzer come from `devenv.nix`, not from rustup.
- Before you call a change done: `devenv shell -- cargo clippy --all-targets` and
  `devenv shell -- cargo test`. Format with `devenv shell -- cargo fmt`.
- Add a dependency with `devenv shell -- cargo add <crate>`. Commit `Cargo.lock`.
