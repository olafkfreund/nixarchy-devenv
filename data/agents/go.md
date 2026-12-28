
## Go

- The Go toolchain, gopls and delve come from `devenv.nix`.
- Before you call a change done: `devenv shell -- go vet ./...` and
  `devenv shell -- go test ./...`. Format with `devenv shell -- gofmt -w .`.
- Add a dependency with `devenv shell -- go get <module>`, then `go mod tidy`. Commit
  `go.mod` and `go.sum`.
