#!/usr/bin/env bash
# Exercise the real build graph in the disposable Actions checkout.
set -euo pipefail

source_file=Lutils/True/Main.lean
scratch="$(mktemp -d)"
cp "$source_file" "$scratch/original"
trap 'cp "$scratch/original" "$source_file"; rm -rf "$scratch"' EXIT

bazel build //:applets --execution_log_json_file="$scratch/noop.json"
jq -es 'all(.[]; (.mnemonic | startswith("Lean") | not))' "$scratch/noop.json"
bazel-bin/bin/true

# Change observable behavior. Building the entire set again must leave
# unrelated modules and links cached, and the edited binary must change.
sed -i 's/return exitOk/return exitFail/' "$source_file"
bazel build //:applets --execution_log_json_file="$scratch/edit.json"
status=0
bazel-bin/bin/true || status=$?
test "$status" -eq 1
jq -rs '.[] | [.mnemonic, .targetLabel] | @tsv' "$scratch/edit.json"
jq -es '
  map(select(.mnemonic | startswith("Lean"))) |
  any(.[]; .mnemonic == "LeanLink") and
  all(.[]; .targetLabel | endswith("//:true") or endswith("//:Lutils.True.Main"))
' "$scratch/edit.json"

cp "$scratch/original" "$source_file"
bazel build //:true
bazel-bin/bin/true
