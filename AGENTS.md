<!-- SPDX-License-Identifier: Apache-2.0 -->
# Working on lutils

## Small changes

- Start each independent task from the latest `origin/main` in its own
  sibling worktree. Give each worktree its own branch. Keep unrelated local
  edits in their original checkout.
- Keep one logical improvement per PR. Use small signed-off commits and
  include a regression case for each behavior change.
- Follow [Conventional Commits](CONTRIBUTING.md) for every new non-merge
  commit. Write the subject for readers of the generated release notes.
- Coordinate concurrent edits to shared Lean modules, the test corpus and
  the CI applet list. Base dependent changes on the merged prerequisite.

## Validation

Use GitHub Actions for builds and tests. Laptop work should be limited to
editing, source review and Git operations. Inspect the staged diff and
run `git diff --cached --check` before committing.

- Put reference-backed cases in `tests/implemented_cases.py` or the relevant
  existing matrix. Exercise status, output and filesystem effects as applicable.
- CI runs every corpus case. Check the Actions log for the new cases and
  remove any resolved entries from `tests/known-failures.txt`. Keep known
  differences visible. Add focused checks for behavior outside the corpus.
- For new applets, update the README status. Keep `tests/STATUS.md` generated
  by the full report tool.
- With authorization to publish, push the task branch and open a PR against
  `main`. Inspect failures in the Actions logs and push fixes to the same PR.
  Never weaken checks to get a passing result.
- Before an authorized merge, review the diff and verify that the passing
  check belongs to the current head. Preserve individual commits. Remove
  only clean task worktrees after their branches have merged.

See [tests/README.md](tests/README.md) for the scope of the Linux checks
and standalone Bazel targets.
