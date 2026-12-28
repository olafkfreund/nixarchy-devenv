
## JavaScript and TypeScript

- Node and npm come from `devenv.nix`.
- Install with `devenv shell -- npm install`, and commit `package-lock.json`.
- Run a script from `package.json` with `devenv shell -- npm run <script>`, and the
  tests with `devenv shell -- npm test` once `package.json` defines them.
