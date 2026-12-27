#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0
# Assign one immutable patch number to each first-parent commit on main.
# A merge introduces one version, regardless of the number of commits in its PR.
set -euo pipefail
head=$(git rev-parse --verify 'HEAD^{commit}')
first=$(git log --first-parent --format=%H --diff-filter=A -- .github/workflows/release.yml | tail -1)
[[ $first =~ ^[0-9a-f]{40}$ ]] || { echo "Missing release history" >&2; exit 1; }
before=${1:-}
if [[ -z $before || $before =~ ^0+$ ]]; then
    commits=("$head")
else
    [[ $before =~ ^[0-9a-f]{40}$ ]]
    git merge-base --is-ancestor "$before" "$head"
    git rev-list --first-parent --reverse "$before..$head" > "$RUNNER_TEMP/commits"
    mapfile -t commits < "$RUNNER_TEMP/commits"
fi
for commit in "${commits[@]}"; do
    git merge-base --is-ancestor "$first" "$commit" || continue
    patch=$(git rev-list --count --first-parent "$first..$commit")
    jq -cn --arg sha "$commit" --arg version "0.1.$((patch + 1))" '{sha: $sha, version: $version}'
done | jq -cse 'if length > 0 then . else error("empty release plan") end'
