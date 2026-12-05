// Pre-commit post-step. lint-staged has already formatted, linted and restaged,
// then restored unstaged and untracked work, and it never sees deletions. So
// when any staged change can affect tsc, typecheck a private checkout of the
// index rather than the working tree.
import { spawnSync } from "node:child_process";
import { copyFileSync, mkdirSync, mkdtempSync, renameSync, rmSync, symlinkSync } from "node:fs";
import { tmpdir } from "node:os";
import { basename, dirname, join } from "node:path";

const TYPED = /\.(?:[cm]?ts|tsx)$/;

const root = spawnSync("git", ["rev-parse", "--show-toplevel"], { encoding: "utf8" }).stdout.trim();

const git = (...args) => {
  const result = spawnSync("git", args, { cwd: root, encoding: "utf8" });
  if (result.status !== 0) throw new Error(`git ${args[0]} failed: ${result.stderr}`);
  return result.stdout;
};

// --no-renames reports a rename as a deletion plus an addition.
const changed = git("diff", "--cached", "--name-only", "--no-renames", "-z")
  .split("\0")
  .filter((file) => TYPED.test(file) || basename(file) === "tsconfig.json");
if (changed.length === 0) process.exit(0);

// Worktree-local cache. tsc reads and writes a private copy inside the snapshot;
// a passing run replaces the cache by atomic rename. Missing on a fresh install.
const cache = join(root, "node_modules/.cache/tsc/staged-v1.tsbuildinfo");
const snapshot = mkdtempSync(join(tmpdir(), "staged-tsc-"));
const buildInfo = join(snapshot, ".staged.tsbuildinfo");
const bestEffort = (step) => {
  try {
    step();
  } catch {}
};
let status = 1;
try {
  git("checkout-index", "--all", `--prefix=${snapshot}/`);
  symlinkSync(join(root, "node_modules"), join(snapshot, "node_modules"), "dir");
  bestEffort(() => copyFileSync(cache, buildInfo));
  console.log(`Typechecking the staged tree (${changed.length} changed file(s))`);
  const args = ["--noEmit", "--incremental", "--tsBuildInfoFile", buildInfo];
  const tsc = spawnSync(join(snapshot, "node_modules/.bin/tsc"), args, {
    cwd: snapshot,
    stdio: "inherit",
  });
  status = tsc.status ?? 1;
  if (status === 0) {
    const temp = `${cache}.${process.pid}.tmp`;
    bestEffort(() => {
      mkdirSync(dirname(cache), { recursive: true });
      copyFileSync(buildInfo, temp);
      renameSync(temp, cache);
    });
    bestEffort(() => rmSync(temp, { force: true }));
  }
} finally {
  rmSync(snapshot, { recursive: true, force: true });
}
process.exit(status);
