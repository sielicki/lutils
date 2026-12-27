#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0
set -euo pipefail
notes=$PWD/scripts/release-notes.sh
temp=$(mktemp -d)
trap 'rm -rf "$temp"' EXIT
cp cliff.toml "$temp/"
cd "$temp"
git init -q -b main
git config user.name "Release test"
git config user.email "test@example.invalid"
git add cliff.toml
git commit -qm "legacy history"
base=$(git rev-parse HEAD)
git switch -qc feature
git commit -qs --allow-empty -m "feat(whois): follow referrals"
git commit -qs --allow-empty -m "fix: preserve order"
git commit -qs --allow-empty -m "feat(cli)!: change output"
git commit -qs --allow-empty -m "refactor: change input" -m "BREAKING CHANGE: use the new format"
git switch -q main
git merge -q --no-ff feature -m "Merge pull request #123"
bash "$notes" "$base" HEAD v0.1.1 > notes
cat notes
for text in 'v0.1.1' 'Features' 'whois' 'follow referrals' 'Fixes' 'preserve order' \
            'Breaking changes' 'change output' 'use the new format'; do
    grep -Fq "$text" notes
done
if grep -Eq 'legacy history|Merge pull request|Signed-off-by' notes; then exit 1; fi
# A one-parent commit cannot bypass the policy by claiming it is a merge.
git commit -q --allow-empty -m "Merge pull request #456"
git commit -q --allow-empty -m "docs: update usage"
if bash "$notes" "$base" HEAD; then
    echo "Expected invalid commit in the middle of the range to fail" >&2
    exit 1
fi
