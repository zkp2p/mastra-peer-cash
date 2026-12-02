import { basename } from "node:path";

const LINTABLE = /\.(?:[cm]?[jt]s|[jt]sx)$/;
const TYPED = /\.(?:[cm]?ts|tsx)$/;

// Staged paths that make scripts/typecheck-staged.mjs typecheck the index.
export const affectsTypecheck = (file) => TYPED.test(file) || basename(file) === "tsconfig.json";

const quote = (files) => files.map((file) => JSON.stringify(file)).join(" ");

// One task list so formatting finishes before lint reads the files. tsc runs
// after lint-staged, against the index, in scripts/typecheck-staged.mjs.
export default {
  "*": (files) => {
    const commands = [`oxfmt --no-error-on-unmatched-pattern ${quote(files)}`];
    const lintable = files.filter((file) => LINTABLE.test(file));
    if (lintable.length > 0) commands.push(`oxlint --deny-warnings ${quote(lintable)}`);
    return commands;
  },
};
