#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0
set -euo pipefail
plan=$PWD/scripts/release-plan.sh
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
cd "$tmp"
git init -q -b main
git config user.name "Release test"
git config user.email "test@example.invalid"
git commit -q --allow-empty -m initial
before=$(git rev-parse HEAD)
git switch -qc feature
mkdir -p .github/workflows
touch .github/workflows/release.yml
git add .
git commit -qm introduce
git commit -q --allow-empty -m refine
git switch -q main
git merge -q --no-ff feature -m launch
launch=$(git rev-parse HEAD)
git commit -q --allow-empty -m next
tip=$(git rev-parse HEAD)
bash "$plan" "$before" | jq -e --arg a "$launch" --arg b "$tip" '
  . == [{sha:$a, version:"0.1.1"}, {sha:$b, version:"0.1.2"}]'
bash "$plan" "$launch" | jq -e --arg b "$tip" '. == [{sha:$b, version:"0.1.2"}]'
bash "$plan" | jq -e --arg b "$tip" '. == [{sha:$b, version:"0.1.2"}]'
