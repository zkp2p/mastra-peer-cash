import { basename } from "node:path";

const LINTABLE = /\.(?:[cm]?[jt]s|[jt]sx)$/;
const TYPED = /\.(?:[cm]?ts|tsx)$/;
// Project-wide incremental check: passing files to tsc would ignore tsconfig.json.
const TYPECHECK =
  "tsc --noEmit --incremental --tsBuildInfoFile node_modules/.cache/tsc/tsconfig.tsbuildinfo";

const quote = (files) => files.map((file) => JSON.stringify(file)).join(" ");

// One task list so formatting finishes before lint and typecheck read the files.
export default {
  "*": (files) => {
    const commands = [`oxfmt --no-error-on-unmatched-pattern ${quote(files)}`];
    const lintable = files.filter((file) => LINTABLE.test(file));
    if (lintable.length > 0) commands.push(`oxlint --deny-warnings ${quote(lintable)}`);
    if (files.some((file) => TYPED.test(file) || basename(file) === "tsconfig.json")) {
      commands.push(TYPECHECK);
    }
    return commands;
  },
};
