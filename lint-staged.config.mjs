// Static commands, so lint-staged appends each staged path as its own argument.
// One task list so formatting finishes before lint reads the files; oxlint skips
// files it cannot lint. tsc runs after lint-staged, against the index, in
// scripts/typecheck-staged.mjs.
export default {
  "*": [
    "oxfmt --no-error-on-unmatched-pattern",
    "oxlint --deny-warnings --no-error-on-unmatched-pattern",
  ],
};
