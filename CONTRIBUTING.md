<!-- SPDX-License-Identifier: Apache-2.0 -->
# Contributing to lutils

Follow the [project workflow](AGENTS.md) and sign off each commit with
`git commit -s`. Use [Conventional Commits 1.0.0](https://www.conventionalcommits.org/en/v1.0.0/)
for new commits. Write an informative subject that can stand on its own
in the release notes.

```text
feat(whois): follow server referrals
fix(diff3): preserve empty input in edit scripts
perf(build): keep Lean elaborators out of standalone commands
docs: describe static archive installation
```

Use `feat` for features and `fix` for bug fixes. Other useful types include
`perf`, `refactor`, `test`, `docs`, `build`, `ci`, `chore` and `revert`.
The scope in parentheses is optional. Leave a blank line before the body
or trailers. Mark incompatible changes with `!` before the colon or a
`BREAKING CHANGE:` footer explaining how to migrate. For example,

```text
feat(cli)!: change the default output format

BREAKING CHANGE: pass --plain to request the previous format.
```

GitHub Actions checks each new non-merge commit on pull requests and
pushes to `main`. A conventional PR title alone cannot cover unformatted
commits. Keep the commits when merging. Git-generated merge messages are
excluded using the parent count. Existing history stays intact.

[git-cliff](https://git-cliff.org/) groups the changes and highlights
breaking changes using [cliff.toml](cliff.toml). Commit type determines
how a change is described. The release workflow keeps its stable patch
numbering policy. To preview the same range as a PR, use git-cliff 2.14.2
and run `bash scripts/release-notes.sh origin/main HEAD` with full history.
