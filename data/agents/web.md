
## Web

- Node, npm and TypeScript come from `devenv.nix`.
- Install with `devenv shell -- npm install`, and commit `package-lock.json`.
- Format with `devenv shell -- format` (Prettier) and lint with
  `devenv shell -- lint` (ESLint, which needs an `eslint.config.js`).
- Check types with `devenv shell -- tsc --noEmit` once there is a `tsconfig.json`.
- Run the tests with `devenv shell -- npm test` once `package.json` defines them.
