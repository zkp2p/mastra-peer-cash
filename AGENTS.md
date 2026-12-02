# Agent guide

## Gates

- The `Required` CI check must be green before merge. A failed or cancelled CI job fails `Required` and blocks the merge.
- Trust CI results for the state of the repo. Do not assume local results match.
- `bun install` installs a husky pre-commit hook. It runs lint-staged on staged files only: oxfmt writes and restages formatting, oxlint fails on any warning, and `tsc --noEmit --incremental` runs when TypeScript or `tsconfig.json` is staged.
- Do not bypass the hook with `--no-verify`. Fix the failure instead.
- Prefer lint and type checks. Add unit tests only for real logic such as parsing, amounts, serialization or error mapping. Do not add tests that only check that a mock was called or that a mocked response was passed through.
