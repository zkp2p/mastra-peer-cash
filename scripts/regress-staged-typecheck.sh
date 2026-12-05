#!/usr/bin/env bash
# Proves the installed pre-commit hook typechecks the staged tree: it rejects
# staged edits, deletions and renames that break imports even when unstaged or
# untracked work would hide the error, and it keeps local-only work intact.
# Runs in a disposable clone of HEAD; the source checkout is only read.
# Usage: scripts/regress-staged-typecheck.sh [repo]
set -euo pipefail
unset $(git rev-parse --local-env-vars)

src=$(git -C "${1:-$(dirname "$0")/..}" rev-parse --show-toplevel)
state() {
  git -C "$1" --no-optional-locks rev-parse HEAD
  git -C "$1" --no-optional-locks ls-files --stage -z | sha256sum
  git -C "$1" --no-optional-locks diff --binary | sha256sum
  git -C "$1" --no-optional-locks ls-files --others --exclude-standard -z | sha256sum
}
src_before=$(state "$src")

work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
mkdir "$work/tmp"
export TMPDIR="$work/tmp"
export GIT_AUTHOR_NAME=regression GIT_AUTHOR_EMAIL=regression@example.invalid
export GIT_COMMITTER_NAME=regression GIT_COMMITTER_EMAIL=regression@example.invalid

git clone --quiet --no-hardlinks --no-checkout "$src" "$work/repo"
cd "$work/repo"
git checkout --quiet --detach "$(git -C "$src" rev-parse HEAD)"
git config commit.gpgsign false
# Link installed packages one by one so caches written here stay in the clone.
mkdir node_modules
for entry in "$src"/node_modules/* "$src"/node_modules/.bin; do ln -s "$entry" node_modules/; done
node_modules/.bin/husky >/dev/null # the hook install step `bun install` runs via prepare

fail() { echo "FAIL: $*" >&2; exit 1; }
reset() { git reset --quiet --hard && git clean --quiet -fd; }
commit() { git commit --quiet -m "$1" >"$work/out" 2>&1; }
accept() { commit "$1" || { cat "$work/out"; fail "$1: hook rejected the commit"; }; }
check_tmp() { ! compgen -G "$TMPDIR/staged-tsc-*" >/dev/null || fail "temp snapshot left behind"; }
masked() { node_modules/.bin/tsc --noEmit >/dev/null || fail "mask setup: worktree tsc should pass"; }
# expect_rejected <name> <expected tsc error text>
expect_rejected() {
  local before
  before=$(state .)
  if commit "$1"; then cat "$work/out"; fail "$1: hook accepted the commit"; fi
  grep -qF "$2" "$work/out" || { cat "$work/out"; fail "$1: expected '$2'"; }
  [ "$(state .)" = "$before" ] || fail "$1: index or worktree changed"
  check_tmp
  echo "ok - rejected: $1"
  reset
}
missing_client="error TS2307: Cannot find module './client.js'"

# Positive: source edits commit despite an unfinished unstaged config.
cp lint-staged.config.mjs "$work/config"
printf '\nexport const draft = {\n' >>lint-staged.config.mjs
cp lint-staged.config.mjs "$work/unstaged-config"
for run in cold warm; do
  printf '// %s\n' "$run" >>src/schemas.ts
  git add src/schemas.ts
  start=$(date +%s%N)
  accept "normal edit ($run)"
  echo "ok - normal source commit ($run) in $((($(date +%s%N) - start) / 1000000)) ms"
done
cmp -s lint-staged.config.mjs "$work/unstaged-config" || fail "unstaged config was changed"
git show HEAD:lint-staged.config.mjs | cmp -s - "$work/config" || fail "unstaged config was committed"
cp "$work/config" lint-staged.config.mjs
grep -q "Typechecking the staged tree" "$work/out" || fail "staged typecheck did not run"
[ -f node_modules/.cache/tsc/staged-v1.tsbuildinfo ] || fail "buildInfo cache not persisted"
! compgen -G "node_modules/.cache/tsc/*.tmp" >/dev/null || fail "buildInfo temp file left behind"
check_tmp

# Negative: a staged edit needs an export that only an unstaged edit adds.
printf 'import { extra } from "./serialize.js";\nexport const probe = extra;\n' >>src/tools.ts
git add src/tools.ts
printf 'export const extra = 1;\n' >>src/serialize.ts
masked
expect_rejected "staged edit masked by unstaged export" "has no exported member 'extra'"

# Negative: only the deletion is staged. The file stays on disk untracked and
# a tracked importer has an unstaged edit, so a worktree tsc would pass.
git rm --cached --quiet src/client.ts
printf '// unstaged importer edit\n' >>src/tools.ts
masked
expect_rejected "delete src/client.ts (masked by untracked copy)" "$missing_client"

# Negative: a rename is a deletion plus an addition.
git mv src/client.ts src/peer-client.ts
expect_rejected "rename src/client.ts" "$missing_client"

# Negative: multiple deletions, one with an awkward name, files gone from disk.
odd="src/odd name's.ts"
printf 'export const odd = 1;\n' >"$odd"
git add -- "$odd"
accept "add odd file"
git rm --quiet -- src/client.ts "$odd"
printf '// unstaged importer edit\n' >>src/tools.ts
expect_rejected "delete src/client.ts and an odd filename" "$missing_client"

# Positive: untracking a doc that has local-only edits, next to a staged TS
# change, commits and leaves the doc's contents on disk.
git rm --cached --quiet README.md
printf 'local-only line\n' >>README.md
cp README.md "$work/readme"
printf '// doc case\n' >>src/schemas.ts
git add src/schemas.ts
accept "untrack README.md with a staged TS change"
cmp -s README.md "$work/readme" || fail "README.md local contents lost"
! git cat-file -e HEAD:README.md 2>/dev/null || fail "README.md still committed"
check_tmp
echo "ok - untracked doc keeps local-only contents"
reset

# Positive: a safe deletion with a partially staged file commits, and only the
# staged half lands.
git rm --quiet -- "$odd"
printf '// staged\n' >>src/schemas.ts
git add src/schemas.ts
printf '// unstaged\n' >>src/schemas.ts
accept "delete odd file"
git show HEAD:src/schemas.ts >"$work/committed"
grep -qx '// staged' "$work/committed" || fail "staged half missing"
! grep -qx '// unstaged' "$work/committed" || fail "unstaged half committed"
[ "$(tail -n 1 src/schemas.ts)" = "// unstaged" ] || fail "unstaged half lost"
check_tmp
echo "ok - safe deletion with partially staged file"

# Positive: a staged file whose name has a double quote and a space is
# formatted in the index, while unstaged and untracked work stays local.
quoted='src/say "hi" there.ts'
printf 'export const hi   =   "hi"\n' >"$quoted"
git add -- "$quoted"
printf '// unstaged\n' >>src/schemas.ts
printf 'untracked\n' >notes.txt
accept "add quoted filename"
[ "$(git show "HEAD:$quoted")" = 'export const hi = "hi";' ] || fail "formatting missing from the index"
[ "$(tail -n 1 src/schemas.ts)" = "// unstaged" ] || fail "unstaged edit lost"
! git show HEAD:src/schemas.ts | grep -qx '// unstaged' || fail "unstaged edit committed"
[ -f notes.txt ] && ! git cat-file -e HEAD:notes.txt 2>/dev/null || fail "untracked file not left local"
echo "ok - quoted filename formatted in the index, local work kept"
reset

# Negative: oxlint sees the same filename and fails on a warning.
printf 'debugger;\n' >>"$quoted"
git add -- "$quoted"
before=$(state .)
if commit "lint quoted filename"; then cat "$work/out"; fail "lint warning accepted"; fi
grep -qF 'eslint(no-debugger)' "$work/out" || { cat "$work/out"; fail "oxlint did not report the warning"; }
[ "$(state .)" = "$before" ] || fail "lint failure changed index or worktree"
echo "ok - rejected: lint warning in quoted filename"
reset

[ "$(state "$src")" = "$src_before" ] || fail "source checkout changed"
echo "ok - source checkout unchanged"
