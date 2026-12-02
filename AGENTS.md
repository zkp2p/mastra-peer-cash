# Agent guide

## Gates

- The `Required` CI check must be green before merge. A failed or cancelled CI job fails `Required` and blocks the merge.
- Trust CI results for the state of the repo. Do not assume local results match.
- `bun install` installs a husky pre-commit hook. lint-staged runs on staged files only: oxfmt writes and restages formatting, and oxlint fails on any warning. Then, when any staged change (including a deletion or rename) touches TypeScript or `tsconfig.json`, `tsc --noEmit --incremental` runs on a temporary checkout of the index. `scripts/regress-staged-typecheck.sh` proves this in a disposable clone.
- An untracked file can satisfy a local import, but `Required` checks a clean checkout, so commit or delete it.
- Do not bypass the hook with `--no-verify`. Fix the failure instead.
- Prefer lint and type checks. Add unit tests only for real logic such as parsing, amounts, serialization or error mapping. Do not add tests that only check that a mock was called or that a mocked response was passed through.
